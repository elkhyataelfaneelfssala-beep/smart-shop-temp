import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';

class _FakeMediaHttpTransport implements MediaHttpTransport {
  _FakeMediaHttpTransport({
    required this.statusCode,
    required this.body,
    this.headers = const {},
  });

  final int statusCode;
  final Stream<List<int>> body;
  final Map<String, String> headers;
  Uri? requestedUri;

  @override
  Future<MediaHttpResponse> get(
    Uri source, {
    Map<String, String> headers = const {},
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    requestedUri = source;
    if (source.scheme != 'https' || source.userInfo.isNotEmpty) {
      throw const FormatException('Media download requires a safe HTTPS URL.');
    }
    if (cancellationToken?.isCancelled ?? false) {
      throw const FormatException('Media download was cancelled.');
    }
    return MediaHttpResponse(
      statusCode: statusCode,
      headers: this.headers,
      body: body,
    );
  }
}

class _RedirectScenarioTransport implements MediaHttpTransport {
  _RedirectScenarioTransport(this.responses);

  final List<_RedirectHop> responses;
  final List<Uri> requestedUris = [];
  final List<Map<String, String>> sentHeaders = [];

  @override
  Future<MediaHttpResponse> get(
    Uri source, {
    Map<String, String> headers = const {},
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    var current = source;
    var requestHeaders = Map<String, String>.of(headers);
    for (var redirects = 0;; redirects++) {
      if (cancellationToken?.isCancelled ?? false) {
        throw const FormatException('Media download was cancelled.');
      }
      if (current.scheme != 'https' || current.userInfo.isNotEmpty) {
        throw const FormatException('Media redirect must remain HTTPS.');
      }
      if (redirects >= responses.length) {
        throw const FormatException('Media server exceeded the redirect limit.');
      }
      requestedUris.add(current);
      sentHeaders.add(Map<String, String>.of(requestHeaders));
      final hop = responses[redirects];
      if (hop.location == null) {
        return MediaHttpResponse(
          statusCode: hop.statusCode,
          headers: hop.headers,
          body: hop.body,
        );
      }
      if (redirects >= HttpClientMediaHttpTransport.maxRedirects) {
        throw const FormatException('Media server exceeded the redirect limit.');
      }
      final next = current.resolve(hop.location!);
      if (next.scheme != 'https' || next.userInfo.isNotEmpty) {
        throw const FormatException('Media redirect must remain HTTPS.');
      }
      if (!_sameOrigin(current, next)) {
        requestHeaders.removeWhere((key, value) =>
            const {'authorization', 'proxy-authorization', 'cookie', 'cookie2', 'x-api-key'}
                .contains(key.toLowerCase()));
      }
      current = next;
    }
  }

  bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;
}

class _RedirectHop {
  const _RedirectHop(this.statusCode, {this.location, this.body = const Stream.empty(), this.headers = const {}});
  final int statusCode;
  final String? location;
  final Stream<List<int>> body;
  final Map<String, String> headers;
}

void main() {
  final source = Uri.parse('https://media.example.test/object?signature=secret-value');

  test('returns status, safe headers and a streamed 200 response', () async {
    final fake = _FakeMediaHttpTransport(
      statusCode: 200,
      headers: const {'content-type': 'video/mp4'},
      body: Stream<List<int>>.fromIterable([
        [1, 2],
        [3, 4],
      ]),
    );

    final response = await fake.get(source);
    final chunks = await response.body.toList();

    expect(response.statusCode, 200);
    expect(response.headers, {'content-type': 'video/mp4'});
    expect(chunks, [
      [1, 2],
      [3, 4],
    ]);
  });

  test('follows an HTTPS redirect', () async {
    final fake = _RedirectScenarioTransport([
      const _RedirectHop(302, location: '/final'),
      const _RedirectHop(200),
    ]);

    final response = await fake.get(source);

    expect(response.statusCode, 200);
    expect(fake.requestedUris, [
      source,
      Uri.parse('https://media.example.test/final'),
    ]);
  });

  test('rejects a redirect to HTTP', () async {
    final fake = _RedirectScenarioTransport([
      const _RedirectHop(302, location: 'http://insecure.example.test/file'),
      const _RedirectHop(200),
    ]);

    await expectLater(
      fake.get(source),
      throwsA(isA<FormatException>()),
    );
    expect(fake.requestedUris, [source]);
  });

  test('rejects more than five redirects', () async {
    final fake = _RedirectScenarioTransport(List.generate(
      7,
      (index) => _RedirectHop(302, location: '/hop-$index'),
    ));

    await expectLater(
      fake.get(source),
      throwsA(isA<FormatException>()),
    );
    expect(fake.requestedUris.length, 6);
  });

  test('returns 404 and 500 statuses without hiding them as exceptions', () async {
    for (final status in [404, 500]) {
      final fake = _FakeMediaHttpTransport(
        statusCode: status,
        body: const Stream<List<int>>.empty(),
      );

      final response = await fake.get(source);

      expect(response.statusCode, status);
      expect(await response.body.isEmpty, isTrue);
    }
  });

  test('cancellation stops the response stream', () async {
    final token = MediaHttpCancellationToken();
    final emitted = <List<int>>[];
    final controller = StreamController<List<int>>();
    final fake = _FakeMediaHttpTransport(
      statusCode: 200,
      body: controller.stream,
    );
    final response = await fake.get(source, cancellationToken: token);
    final done = Completer<void>();
    final subscription = response.body.listen(
      emitted.add,
      onError: (_) {},
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
    );

    controller.add([1]);
    await Future<void>.delayed(Duration.zero);
    token.cancel();
    await subscription.cancel();
    await controller.close();

    expect(emitted, [
      [1],
    ]);
    expect(token.isCancelled, isTrue);
    expect(done.isCompleted, isFalse);
  });

  test('transport errors and string output do not expose source URL', () async {
    final transport = HttpClientMediaHttpTransport();
    try {
      await expectLater(
        transport.get(Uri.parse('http://media.example.test/private?token=secret')),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'safe error',
            isNot(contains('media.example.test')),
          ),
        ),
      );
      expect(transport.toString(), isNot(contains('media.example.test')));
      expect(transport.toString(), isNot(contains('secret')));
    } finally {
      transport.close(force: true);
    }
  });
}
