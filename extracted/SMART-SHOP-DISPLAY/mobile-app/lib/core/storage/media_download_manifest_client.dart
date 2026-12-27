import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'dart:typed_data';

import 'media_download_manifest_parser.dart';
import 'media_download_models.dart';
import 'media_http_transport.dart';

/// Ephemeral credentials for one manifest request.
///
/// The client obtains this value for each fetch and does not retain it.
class MediaManifestRequest {
  MediaManifestRequest({
    required this.manifestUri,
    required Map<String, String> headers,
  }) : headers = Map<String, String>.unmodifiable(headers);

  final Uri manifestUri;
  final Map<String, String> headers;

  @override
  String toString() => 'MediaManifestRequest(<redacted>)';
}

/// Supplies the temporary manifest URL and authentication headers on demand.
typedef MediaManifestRequestProvider = Future<MediaManifestRequest> Function();

enum MediaManifestFetchFailure {
  requestProvider,
  invalidManifestUri,
  transport,
  httpStatus,
  responseTooLarge,
  cancelled,
  invalidUtf8,
  invalidManifest,
}

/// Sanitized failure. It deliberately stores no URL, headers, or original
/// exception, so credentials cannot escape through error rendering.
class MediaManifestFetchException implements Exception {
  const MediaManifestFetchException(
    this.failure, {
    this.statusCode,
  });

  final MediaManifestFetchFailure failure;
  final int? statusCode;

  @override
  String toString() {
    final status = statusCode;
    return status == null
        ? 'MediaManifestFetchException(${failure.name})'
        : 'MediaManifestFetchException(${failure.name}, statusCode: $status)';
  }
}

/// Fetches and parses a prepared manifest URL. This class does not discover
/// manifest URLs, retry requests, or perform any UI or storage operations.
class MediaDownloadManifestClient {
  const MediaDownloadManifestClient({
    required MediaManifestRequestProvider requestProvider,
    required MediaHttpTransport transport,
    required MediaDownloadManifestParser parser,
  })  : _requestProvider = requestProvider,
        _transport = transport,
        _parser = parser;

  static const int maximumManifestBytes = 1024 * 1024;

  final MediaManifestRequestProvider _requestProvider;
  final MediaHttpTransport _transport;
  final MediaDownloadManifestParser _parser;

  Future<List<MediaDownloadDescriptor>> fetch({
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    final token = cancellationToken ?? MediaHttpCancellationToken();
    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }

    late final MediaManifestRequest request;
    try {
      request = await _requestProvider();
    } catch (_) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.requestProvider,
      );
    }

    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }

    final uri = request.manifestUri;
    if (uri.scheme.toLowerCase() != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidManifestUri,
      );
    }

    late final MediaHttpResponse response;
    try {
      response = await _transport.get(
        uri,
        headers: request.headers,
        cancellationToken: token,
      );
    } catch (_) {
      if (token.isCancelled) {
        throw const MediaManifestFetchException(
          MediaManifestFetchFailure.cancelled,
        );
      }
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.transport,
      );
    }

    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }
    if (response.statusCode != 200) {
      throw MediaManifestFetchException(
        MediaManifestFetchFailure.httpStatus,
        statusCode: response.statusCode,
      );
    }

    final bytes = await _readBoundedBody(response.body, token);
    late final String manifestJson;
    try {
      manifestJson = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidUtf8,
      );
    }

    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }

    try {
      return _parser.parse(manifestJson);
    } on FormatException {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidManifest,
      );
    } catch (_) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidManifest,
      );
    }
  }

  /// Fetches and validates the complete manifest, including its original
  /// response-byte digest. The legacy [fetch] operation remains unchanged.
  Future<MediaDownloadManifest> fetchComplete({
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    final token = cancellationToken ?? MediaHttpCancellationToken();
    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }

    late final MediaManifestRequest request;
    try {
      request = await _requestProvider();
    } catch (_) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.requestProvider,
      );
    }

    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }

    final uri = request.manifestUri;
    if (uri.scheme.toLowerCase() != 'https' ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidManifestUri,
      );
    }

    late final MediaHttpResponse response;
    try {
      response = await _transport.get(
        uri,
        headers: request.headers,
        cancellationToken: token,
      );
    } catch (_) {
      if (token.isCancelled) {
        throw const MediaManifestFetchException(
          MediaManifestFetchFailure.cancelled,
        );
      }
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.transport,
      );
    }

    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }
    if (response.statusCode != 200) {
      throw MediaManifestFetchException(
        MediaManifestFetchFailure.httpStatus,
        statusCode: response.statusCode,
      );
    }

    final bytes = await _readBoundedBody(response.body, token);
    final manifestSha256 = sha256.convert(bytes).toString();
    late final String manifestJson;
    try {
      manifestJson = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidUtf8,
      );
    }

    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }

    try {
      return _parser.parseComplete(
        manifestJson,
        manifestSha256: manifestSha256,
      );
    } on FormatException {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidManifest,
      );
    } catch (_) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.invalidManifest,
      );
    }
  }

  Future<Uint8List> _readBoundedBody(
    Stream<List<int>> body,
    MediaHttpCancellationToken token,
  ) async {
    if (token.isCancelled) {
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.cancelled,
      );
    }

    final builder = BytesBuilder(copy: false);
    final completed = Completer<void>();
    var totalBytes = 0;
    late final StreamSubscription<List<int>> subscription;

    void completeError(MediaManifestFetchException error) {
      if (!completed.isCompleted) completed.completeError(error);
    }

    subscription = body.listen(
      (chunk) {
        if (completed.isCompleted) return;
        totalBytes += chunk.length;
        if (totalBytes > maximumManifestBytes) {
          subscription.cancel();
          completeError(const MediaManifestFetchException(
            MediaManifestFetchFailure.responseTooLarge,
          ));
          return;
        }
        builder.add(chunk);
      },
      onError: (Object _, StackTrace __) {
        completeError(const MediaManifestFetchException(
          MediaManifestFetchFailure.transport,
        ));
      },
      onDone: () {
        if (!completed.isCompleted) completed.complete();
      },
      cancelOnError: true,
    );

    token.whenCancelled.then((_) {
      if (!completed.isCompleted) {
        subscription.cancel();
        completeError(const MediaManifestFetchException(
          MediaManifestFetchFailure.cancelled,
        ));
      }
    });

    try {
      await completed.future;
      if (token.isCancelled) {
        throw const MediaManifestFetchException(
          MediaManifestFetchFailure.cancelled,
        );
      }
      return builder.takeBytes();
    } on MediaManifestFetchException {
      rethrow;
    } catch (_) {
      if (token.isCancelled) {
        throw const MediaManifestFetchException(
          MediaManifestFetchFailure.cancelled,
        );
      }
      throw const MediaManifestFetchException(
        MediaManifestFetchFailure.transport,
      );
    } finally {
      await subscription.cancel();
    }
  }

  @override
  String toString() => 'MediaDownloadManifestClient(<redacted>)';
}
