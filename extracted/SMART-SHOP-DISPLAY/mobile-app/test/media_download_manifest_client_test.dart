import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_manifest_client.dart';
import 'package:smart_shop_display/core/storage/media_download_manifest_parser.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';

const _manifestUrl = 'https://manifest.example.test/list?temporary=manifest-secret';
const _authorization = 'Bearer private-auth-secret';
const _sha =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

String _validManifest() => jsonEncode({
      'version': 1,
      'generatedAt': '2026-12-27T12:00:00Z',
      'items': [
        {
          'assetId': 'asset-image',
          'ownerScope': 'owner-a',
          'sourceUri': 'https://cdn.example.test/image?temporary=image-secret',
          'expectedBytes': 128,
          'sha256': _sha,
          'mimeType': 'image/jpeg',
          'extension': 'jpg',
          'expiresAt': '2027-01-01T00:00:00Z',
        },
      ],
    });

class _FakeTransport implements MediaHttpTransport {
  _FakeTransport(this.response);

  final MediaHttpResponse response;
  int calls = 0;
  Uri? requestedUri;
  Map<String, String>? requestedHeaders;

  @override
  Future<MediaHttpResponse> get(
    Uri source, {
    Map<String, String> headers = const {},
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    calls++;
    requestedUri = source;
    requestedHeaders = Map<String, String>.of(headers);
    return response;
  }
}

MediaDownloadManifestClient _client({
  required MediaHttpTransport transport,
  Uri? uri,
  Map<String, String>? headers,
}) =>
    MediaDownloadManifestClient(
      requestProvider: () async => MediaManifestRequest(
        manifestUri: uri ?? Uri.parse(_manifestUrl),
        headers: headers ?? const {'Authorization': _authorization},
      ),
      transport: transport,
      parser: MediaDownloadManifestParser(
        clock: () => DateTime.utc(2026, 12, 27, 12),
      ),
    );

MediaHttpResponse _response(
  int status, {
  required Stream<List<int>> body,
}) =>
    MediaHttpResponse(statusCode: status, headers: const {}, body: body);

Stream<List<int>> _bytes(String value) =>
    Stream<List<int>>.value(utf8.encode(value));


String _validCompleteManifest() => jsonEncode({
      'screenId': 'screen-main',
      'playlistId': 'playlist-spring',
      'revision': 7,
      'generatedAt': '2026-12-27T12:00:00Z',
      'expiresAt': '2027-01-02T00:00:00Z',
      'items': [
        {
          'assetId': 'asset-first',
          'ownerScope': 'owner-a',
          'sourceUri': 'https://cdn.example.test/first?temporary=first-secret',
          'expectedBytes': 128,
          'sha256': _sha,
          'mimeType': 'image/jpeg',
          'extension': 'jpg',
          'expiresAt': '2027-01-01T00:00:00Z',
          'isRequired': false,
          'displayDurationMs': 4500,
        },
        {
          'assetId': 'asset-second',
          'ownerScope': 'owner-a',
          'sourceUri': 'https://cdn.example.test/second?temporary=second-secret',
          'expectedBytes': 256,
          'sha256': _sha,
          'mimeType': 'image/png',
          'extension': 'png',
          'expiresAt': '2027-01-01T00:00:00Z',
        },
      ],
    });

void main() {
  group('MediaDownloadManifestClient', () {
    test('fetches HTTP 200 and returns parsed descriptors', () async {
      final transport = _FakeTransport(
        _response(200, body: _bytes(_validManifest())),
      );

      final descriptors = await _client(transport: transport).fetch();

      expect(transport.calls, 1);
      expect(transport.requestedUri, Uri.parse(_manifestUrl));
      expect(transport.requestedHeaders?['Authorization'], _authorization);
      expect(descriptors, hasLength(1));
      expect(descriptors.single.assetId, 'asset-image');
      expect(descriptors.single.ownerScope, 'owner-a');
    });

    test('classifies 401 without retrying', () async {
      final transport = _FakeTransport(
        _response(401, body: const Stream<List<int>>.empty()),
      );

      await expectLater(
        _client(transport: transport).fetch(),
        throwsA(
          isA<MediaManifestFetchException>()
              .having((error) => error.failure,
                  'failure', MediaManifestFetchFailure.httpStatus)
              .having((error) => error.statusCode, 'statusCode', 401),
        ),
      );
      expect(transport.calls, 1);
    });

    test('classifies 500 without retrying', () async {
      final transport = _FakeTransport(
        _response(500, body: const Stream<List<int>>.empty()),
      );

      await expectLater(
        _client(transport: transport).fetch(),
        throwsA(
          isA<MediaManifestFetchException>()
              .having((error) => error.failure,
                  'failure', MediaManifestFetchFailure.httpStatus)
              .having((error) => error.statusCode, 'statusCode', 500),
        ),
      );
      expect(transport.calls, 1);
    });

    test('rejects a body larger than one MiB', () async {
      var cancelled = false;
      late final StreamController<List<int>> bodyController;
      bodyController = StreamController<List<int>>(
        onListen: () {
          bodyController.add(List<int>.filled(1024 * 1024, 65));
          bodyController.add([66]);
          bodyController.add([67]);
        },
      );
      bodyController.onCancel = () {
        cancelled = true;
      };
      final body = bodyController.stream;
      final transport = _FakeTransport(_response(200, body: body));

      await expectLater(
        _client(transport: transport).fetch(),
        throwsA(
          isA<MediaManifestFetchException>().having(
            (error) => error.failure,
            'failure',
            MediaManifestFetchFailure.responseTooLarge,
          ),
        ),
      );
      expect(cancelled, isTrue);
    });

    test('rejects malformed UTF-8 bytes', () async {
      final transport = _FakeTransport(
        _response(200, body: Stream<List<int>>.value([0xC3, 0x28])),
      );

      await expectLater(
        _client(transport: transport).fetch(),
        throwsA(
          isA<MediaManifestFetchException>().having(
            (error) => error.failure,
            'failure',
            MediaManifestFetchFailure.invalidUtf8,
          ),
        ),
      );
    });

    test('rejects malformed JSON through the existing parser', () async {
      final transport = _FakeTransport(
        _response(200, body: _bytes('{not-json')),
      );

      await expectLater(
        _client(transport: transport).fetch(),
        throwsA(
          isA<MediaManifestFetchException>().having(
            (error) => error.failure,
            'failure',
            MediaManifestFetchFailure.invalidManifest,
          ),
        ),
      );
    });

    test('cancellation during body reading stops the read', () async {
      final controller = StreamController<List<int>>();
      var bodyCancelled = false;
      controller.onCancel = () {
        bodyCancelled = true;
      };
      final transport = _FakeTransport(
        _response(200, body: controller.stream),
      );
      final token = MediaHttpCancellationToken();
      final future = _client(transport: transport).fetch(
        cancellationToken: token,
      );

      await Future<void>.delayed(Duration.zero);
      controller.add(utf8.encode(_validManifest()));
      token.cancel();

      await expectLater(
        future,
        throwsA(
          isA<MediaManifestFetchException>().having(
            (error) => error.failure,
            'failure',
            MediaManifestFetchFailure.cancelled,
          ),
        ),
      );
      expect(bodyCancelled, isTrue);
      await controller.close();
    });

    test('errors and string representations hide URL and credentials',
        () async {
      final transport = _FakeTransport(
        _response(403, body: const Stream<List<int>>.empty()),
      );
      final client = _client(transport: transport);

      Object? caught;
      try {
        await client.fetch();
      } catch (error) {
        caught = error;
      }

      final rendered = '$caught ${client.toString()}';
      expect(caught, isA<MediaManifestFetchException>());
      expect(rendered, isNot(contains(_manifestUrl)));
      expect(rendered, isNot(contains('manifest-secret')));
      expect(rendered, isNot(contains(_authorization)));
      expect(rendered, isNot(contains('private-auth-secret')));
      expect(rendered, isNot(contains('manifest.example.test')));
    });

    test('fetchComplete returns complete manifest metadata and ordered items',
        () async {
      final manifestText = _validCompleteManifest();
      final rawResponseBytes = utf8.encode(manifestText);
      final transport = _FakeTransport(
        _response(200, body: Stream<List<int>>.value(rawResponseBytes)),
      );

      final manifest = await _client(transport: transport).fetchComplete();

      expect(transport.calls, 1);
      expect(manifest.screenId, 'screen-main');
      expect(manifest.playlistId, 'playlist-spring');
      expect(manifest.revision, 7);
      expect(manifest.generatedAt, DateTime.utc(2026, 12, 27, 12));
      expect(manifest.expiresAt, DateTime.utc(2027, 1, 2));
      expect(manifest.items, hasLength(2));
      expect(
        manifest.items.map((item) => item.assetId).toList(),
        ['asset-first', 'asset-second'],
      );
      expect(manifest.items.first.isRequired, isFalse);
      expect(manifest.items.first.displayDurationMs, 4500);
      expect(manifest.items.last.isRequired, isTrue);
    });

    test('fetchComplete hashes the original response bytes', () async {
      final manifestText = _validCompleteManifest();
      final originalResponseBytes = utf8.encode(manifestText);
      final expectedDigest = sha256.convert(originalResponseBytes).toString();
      final transport = _FakeTransport(
        _response(
          200,
          body: Stream<List<int>>.value(originalResponseBytes),
        ),
      );

      final manifest = await _client(transport: transport).fetchComplete();

      expect(manifest.manifestSha256, expectedDigest);
      expect(manifest.manifestSha256, hasLength(64));
      expect(
        manifest.manifestSha256,
        matches(RegExp(r'^[a-f0-9]{64}
      final transport = _FakeTransport(
        _response(200, body: _bytes(_validManifest())),
      );
      final client = _client(
        transport: transport,
        uri: Uri.parse('http://manifest.example.test/list'),
      );

      await expectLater(
        client.fetch(),
        throwsA(
          isA<MediaManifestFetchException>().having(
            (error) => error.failure,
            'failure',
            MediaManifestFetchFailure.invalidManifestUri,
          ),
        ),
      );
      expect(transport.calls, 0);
    });
  });
}
)),
      );
    });

    test('fetchComplete rejects an invalid manifest without a result',
        () async {
      final invalidManifest = jsonEncode({
        'screenId': 'screen-main',
        'playlistId': 'playlist-spring',
        'revision': 7,
        'generatedAt': '2026-12-27T12:00:00Z',
        'items': <Object>[],
      });
      final transport = _FakeTransport(
        _response(200, body: _bytes(invalidManifest)),
      );

      await expectLater(
        _client(transport: transport).fetchComplete(),
        throwsA(
          isA<MediaManifestFetchException>().having(
            (error) => error.failure,
            'failure',
            MediaManifestFetchFailure.invalidManifest,
          ),
        ),
      );
      expect(transport.calls, 1);
    });

    test('rejects non-HTTPS manifest URLs before transport', () async {
      final transport = _FakeTransport(
        _response(200, body: _bytes(_validManifest())),
      );
      final client = _client(
        transport: transport,
        uri: Uri.parse('http://manifest.example.test/list'),
      );

      await expectLater(
        client.fetch(),
        throwsA(
          isA<MediaManifestFetchException>().having(
            (error) => error.failure,
            'failure',
            MediaManifestFetchFailure.invalidManifestUri,
          ),
        ),
      );
      expect(transport.calls, 0);
    });
  });
}
