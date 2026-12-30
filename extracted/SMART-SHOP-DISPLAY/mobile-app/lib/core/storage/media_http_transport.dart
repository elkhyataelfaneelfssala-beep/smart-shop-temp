import 'dart:async';
import 'dart:io';

/// Cancellation handle shared by a download request and its response stream.
class MediaHttpCancellationToken {
  final Completer<void> _cancelled = Completer<void>();
  final List<void Function()> _callbacks = [];

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (_cancelled.isCompleted) return;
    _cancelled.complete();
    for (final callback in List<void Function()>.of(_callbacks)) {
      callback();
    }
    _callbacks.clear();
  }

  void _onCancel(void Function() callback) {
    if (isCancelled) {
      callback();
    } else {
      _callbacks.add(callback);
    }
  }

  void _removeOnCancel(void Function() callback) {
    _callbacks.remove(callback);
  }
}

/// Safe HTTP response metadata and a cancellable byte stream.
class MediaHttpResponse {
  MediaHttpResponse({
    required this.statusCode,
    required Map<String, String> headers,
    required this.body,
  }) : headers = Map<String, String>.unmodifiable(headers);

  final int statusCode;

  /// Contains only non-sensitive response headers selected by the transport.
  final Map<String, String> headers;
  final Stream<List<int>> body;

  @override
  String toString() =>
      'MediaHttpResponse(statusCode: $statusCode, headers: <safe>, body: <stream>)';
}

/// Injectable transport contract. Implementations must not expose credentials,
/// source URLs, or query parameters in errors or string representations.
abstract interface class MediaHttpTransport {
  Future<MediaHttpResponse> get(
    Uri source, {
    Map<String, String> headers = const {},
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
    MediaHttpCancellationToken? cancellationToken,
  });
}

/// dart:io implementation with explicit, HTTPS-only redirect handling.
class HttpClientMediaHttpTransport implements MediaHttpTransport {
  HttpClientMediaHttpTransport({HttpClient? client}) : _client = client ?? HttpClient();

  static const int maxRedirects = 5;
  static const Set<int> _redirectStatusCodes = {301, 302, 303, 307, 308};
  static const Set<String> _safeResponseHeaders = {
    HttpHeaders.contentTypeHeader,
    HttpHeaders.contentLengthHeader,
    HttpHeaders.etagHeader,
    HttpHeaders.lastModifiedHeader,
    HttpHeaders.cacheControlHeader,
    HttpHeaders.expiresHeader,
    HttpHeaders.acceptRangesHeader,
  };
  static const Set<String> _sensitiveRequestHeaders = {
    'authorization',
    'proxy-authorization',
    'cookie',
    'cookie2',
    'x-api-key',
  };

  final HttpClient _client;

  @override
  Future<MediaHttpResponse> get(
    Uri source, {
    Map<String, String> headers = const {},
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    final token = cancellationToken ?? MediaHttpCancellationToken();
    if (!_isHttps(source)) {
      throw const HttpException('Media download requires HTTPS.');
    }
    if (connectionTimeout <= Duration.zero || idleTimeout <= Duration.zero) {
      throw const HttpException('Media transport timeouts must be positive.');
    }
    if (token.isCancelled) {
      throw const HttpException('Media download was cancelled.');
    }

    var currentUri = source;
    var currentHeaders = Map<String, String>.of(headers);
    var redirects = 0;

    while (true) {
      if (token.isCancelled) {
        throw const HttpException('Media download was cancelled.');
      }

      late HttpClientRequest request;
      try {
        request = await _client.openUrl('GET', currentUri)
            .timeout(connectionTimeout);
      } on TimeoutException {
        throw const HttpException('Media connection timed out.');
      } catch (_) {
        throw const HttpException('Media request failed.');
      }

      void abortRequest() {
        request.abort(const HttpException('Media download was cancelled.'));
      }

      token._onCancel(abortRequest);
      request.followRedirects = false;
      late HttpClientResponse response;
      try {
        for (final entry in currentHeaders.entries) {
          request.headers.set(entry.key, entry.value);
        }
        response = await request.close().timeout(connectionTimeout);
      } on TimeoutException {
        request.abort();
        throw const HttpException('Media connection timed out.');
      } catch (_) {
        request.abort();
        if (token.isCancelled) {
          throw const HttpException('Media download was cancelled.');
        }
        throw const HttpException('Media request failed.');
      } finally {
        token._removeOnCancel(abortRequest);
      }

      if (_redirectStatusCodes.contains(response.statusCode)) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>();
        if (location == null || location.isEmpty) {
          throw const HttpException('Media server returned an invalid redirect.');
        }
        if (redirects >= maxRedirects) {
          throw const HttpException('Media server exceeded the redirect limit.');
        }

        final nextUri = currentUri.resolve(location);
        if (!_isHttps(nextUri)) {
          throw const HttpException('Media redirect must remain HTTPS.');
        }
        if (!_sameOrigin(currentUri, nextUri)) {
          currentHeaders = Map<String, String>.fromEntries(
            currentHeaders.entries.where(
              (entry) => !_sensitiveRequestHeaders.contains(entry.key.toLowerCase()),
            ),
          );
        }
        currentUri = nextUri;
        redirects++;
        continue;
      }

      final safeHeaders = <String, String>{};
      for (final name in _safeResponseHeaders) {
        final value = response.headers.value(name);
        if (value != null) safeHeaders[name.toLowerCase()] = value;
      }
      return MediaHttpResponse(
        statusCode: response.statusCode,
        headers: safeHeaders,
        body: _guardResponseStream(
          response,
          token: token,
          idleTimeout: idleTimeout,
        ),
      );
    }
  }

  static bool _isHttps(Uri uri) =>
      uri.scheme.toLowerCase() == 'https' &&
      uri.hasAuthority &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;

  static bool _sameOrigin(Uri left, Uri right) =>
      left.scheme.toLowerCase() == right.scheme.toLowerCase() &&
      left.host.toLowerCase() == right.host.toLowerCase() &&
      left.port == right.port;

  static Stream<List<int>> _guardResponseStream(
    HttpClientResponse response, {
    required MediaHttpCancellationToken token,
    required Duration idleTimeout,
  }) {
    late StreamController<List<int>> controller;
    StreamSubscription<List<int>>? subscription;

    void cancelBody() {
      subscription?.cancel();
      if (!controller.isClosed) {
        controller.addError(const HttpException('Media download was cancelled.'));
        controller.close();
      }
    }

    controller = StreamController<List<int>>(
      onListen: () {
        if (token.isCancelled) {
          cancelBody();
          return;
        }
        token._onCancel(cancelBody);
        subscription = response
            .timeout(
              idleTimeout,
              onTimeout: (sink) {
                sink.addError(const HttpException('Media response stream timed out.'));
                sink.close();
              },
            )
            .listen(
              controller.add,
              onError: (Object error, StackTrace stack) {
                if (!controller.isClosed) {
                  controller.addError(const HttpException('Media response stream failed.'));
                }
              },
              onDone: () {
                token._removeOnCancel(cancelBody);
                if (!controller.isClosed) controller.close();
              },
              cancelOnError: true,
            );
      },
      onCancel: () {
        token._removeOnCancel(cancelBody);
        return subscription?.cancel();
      },
    );
    return controller.stream;
  }

  void close({bool force = false}) => _client.close(force: force);

  @override
  String toString() => 'HttpClientMediaHttpTransport(<redacted>)';
}
