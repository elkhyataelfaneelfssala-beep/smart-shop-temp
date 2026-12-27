import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_models.dart';
import 'package:smart_shop_display/core/storage/media_download_service.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

const _sha =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _secretUri =
    'https://cdn.example.test/private/blob?token=temporary-secret';

MediaDownloadDescriptor _descriptor({
  String sha256 = _sha,
  int expectedBytes = 4,
}) =>
    MediaDownloadDescriptor(
      sourceUri: Uri.parse(_secretUri),
      assetId: 'asset-a',
      ownerScope: 'owner-a',
      expectedBytes: expectedBytes,
      sha256: sha256,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      expiresAt: DateTime.utc(2027, 1, 1),
    );

MediaAssetDescriptor _asset({
  String ownerId = 'owner-a',
  String assetId = 'asset-a',
  String sha256 = _sha,
  String relativePath = 'media-cache/v1/owners/owner-a/blobs/aa/actual.jpg',
}) =>
    MediaAssetDescriptor(
      assetId: assetId,
      ownerId: ownerId,
      sha256: sha256,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      byteSize: 4,
      relativePath: relativePath,
      state: MediaAssetState.verified,
      createdAt: DateTime.utc(2026, 12, 27),
    );

class _FakeTransport implements MediaHttpTransport {
  _FakeTransport(this.responses);

  final List<Object> responses;
  int calls = 0;

  @override
  Future<MediaHttpResponse> get(
    Uri source, {
    Map<String, String> headers = const {},
    Duration connectionTimeout = const Duration(seconds: 15),
    Duration idleTimeout = const Duration(seconds: 30),
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    calls++;
    final result = responses[calls - 1];
    if (result is Object && result is! MediaHttpResponse) {
      throw result;
    }
    return result as MediaHttpResponse;
  }
}

class _FakeStorage implements MediaDownloadStorage {
  _FakeStorage({
    this.storeFailure,
    this.resolveFailure,
    this.resolvedAsset,
  });

  final Object? storeFailure;
  final Object? resolveFailure;
  final MediaAssetDescriptor? resolvedAsset;
  int storeCalls = 0;
  int resolveCalls = 0;
  MediaWriteRequest? lastRequest;
  MediaAssetDescriptor? inputAsset;
  final List<int> receivedBytes = [];

  @override
  Future<void> storeMediaStream({
    required MediaWriteRequest request,
    required Stream<Uint8List> stream,
    required MediaAssetDescriptor asset,
  }) async {
    storeCalls++;
    lastRequest = request;
    inputAsset = asset;
    final failure = storeFailure;
    if (failure != null) throw failure;
    await for (final chunk in stream) {
      receivedBytes.addAll(chunk);
    }
  }

  @override
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) async {
    resolveCalls++;
    final failure = resolveFailure;
    if (failure != null) throw failure;
    return ResolvedMediaAsset(
      asset: resolvedAsset ?? _asset(ownerId: ownerId, assetId: assetId),
      filePath: '/private/actual-file',
    );
  }
}

MediaHttpResponse _ok([Stream<List<int>>? body]) => MediaHttpResponse(
      statusCode: 200,
      headers: const {'content-type': 'image/jpeg'},
      body: body ?? Stream<List<int>>.value([1, 2, 3, 4]),
    );

MediaHttpResponse _status(int status) => MediaHttpResponse(
      statusCode: status,
      headers: const {},
      body: const Stream<List<int>>.empty(),
    );

MediaDownloadService _service(
  _FakeTransport transport,
  _FakeStorage storage, {
  DateTime Function()? clock,
  Future<void> Function(Duration)? delay,
}) =>
    MediaDownloadService(
      transport: transport,
      storage: storage,
      clock: clock ?? () => DateTime.utc(2026, 12, 27),
      retryDelay: delay ?? (_) async {},
    );

void main() {
  group('MediaDownloadService', () {
    test('returns resolveAsset result, never the temporary descriptor', () async {
      final transport = _FakeTransport([_ok()]);
      final published = _asset(
        relativePath: 'media-cache/v1/owners/owner-a/blobs/aa/published.jpg',
      );
      final storage = _FakeStorage(resolvedAsset: published);

      final result = await _service(transport, storage).download(_descriptor());

      expect(identical(result.asset, published), isTrue);
      expect(result.filePath, '/private/actual-file');
      expect(result.asset.relativePath, published.relativePath);
      expect(storage.inputAsset, isNot(same(published)));
      expect(storage.inputAsset!.state, MediaAssetState.verified);
      expect(storage.inputAsset!.relativePath, 'blobs/aa/$_sha.jpg');
      expect(storage.lastRequest!.ownerId, 'owner-a');
      expect(storage.lastRequest!.assetId, 'asset-a');
      expect(storage.resolveCalls, 1);
      expect(storage.receivedBytes, [1, 2, 3, 4]);
    });

    test('succeeds after two transient transport failures', () async {
      final transport = _FakeTransport([
        const SocketException('temporary network interruption'),
        TimeoutException('temporary timeout'),
        _ok(),
      ]);
      final storage = _FakeStorage();
      var delays = 0;

      final result = await _service(
        transport,
        storage,
        delay: (_) async => delays++,
      ).download(_descriptor());

      expect(result.asset.assetId, 'asset-a');
      expect(transport.calls, 3);
      expect(delays, 2);
      expect(storage.storeCalls, 1);
    });

    test('stops after three transient failures', () async {
      final transport = _FakeTransport([
        const SocketException('network one'),
        TimeoutException('timeout two'),
        const SocketException('network three'),
      ]);
      final storage = _FakeStorage();
      var delays = 0;

      await expectLater(
        _service(transport, storage, delay: (_) async => delays++)
            .download(_descriptor()),
        throwsA(isA<MediaDownloadException>().having(
          (error) => error.failure,
          'failure',
          MediaDownloadFailure.transport,
        )),
      );

      expect(transport.calls, 3);
      expect(delays, 2);
      expect(storage.storeCalls, 0);
    });

    test('does not retry HTTP 404', () async {
      final transport = _FakeTransport([_status(404), _ok()]);
      final storage = _FakeStorage();

      await expectLater(
        _service(transport, storage).download(_descriptor()),
        throwsA(isA<MediaDownloadException>().having(
          (error) => error.failure,
          'failure',
          MediaDownloadFailure.httpStatus,
        )),
      );

      expect(transport.calls, 1);
      expect(storage.storeCalls, 0);
    });

    test('does not retry a SHA verification failure', () async {
      final transport = _FakeTransport([_ok(), _ok()]);
      final storage = _FakeStorage(
        storeFailure: StateError('SHA-256 integrity mismatch'),
      );

      await expectLater(
        _service(transport, storage).download(_descriptor()),
        throwsA(isA<MediaDownloadException>().having(
          (error) => error.failure,
          'failure',
          MediaDownloadFailure.integrityOrStorage,
        )),
      );

      expect(transport.calls, 1);
      expect(storage.storeCalls, 1);
      expect(storage.resolveCalls, 0);
    });

    test('cancellation during response stream stops transfer without retry',
        () async {
      final token = MediaHttpCancellationToken();
      final firstChunk = Completer<void>();
      final transport = _FakeTransport([
        _ok(() async* {
          yield [1, 2];
          firstChunk.complete();
          await token.whenCancelled;
          yield [3, 4];
        }()),
        _ok(),
      ]);
      final storage = _FakeStorage();

      final pending = _service(transport, storage).download(
        _descriptor(),
        cancellationToken: token,
      );
      await firstChunk.future;
      token.cancel();

      await expectLater(
        pending,
        throwsA(isA<MediaDownloadException>().having(
          (error) => error.failure,
          'failure',
          MediaDownloadFailure.cancelled,
        )),
      );

      expect(transport.calls, 1);
      expect(storage.storeCalls, 1);
      expect(storage.resolveCalls, 0);
      expect(storage.receivedBytes, [1, 2]);
    });

    test('resolveAsset failure after publication is final and not retried',
        () async {
      final transport = _FakeTransport([_ok(), _ok()]);
      final storage = _FakeStorage(
        resolveFailure: StateError('metadata lookup unavailable'),
      );

      await expectLater(
        _service(transport, storage).download(_descriptor()),
        throwsA(isA<MediaDownloadException>().having(
          (error) => error.failure,
          'failure',
          MediaDownloadFailure.postPublish,
        )),
      );

      expect(transport.calls, 1);
      expect(storage.storeCalls, 1);
      expect(storage.resolveCalls, 1);
    });

    test('does not retry mismatched resolved metadata after publication',
        () async {
      final transport = _FakeTransport([_ok(), _ok()]);
      final storage = _FakeStorage(
        resolvedAsset: _asset(ownerId: 'different-owner'),
      );

      await expectLater(
        _service(transport, storage).download(_descriptor()),
        throwsA(isA<MediaDownloadException>().having(
          (error) => error.failure,
          'failure',
          MediaDownloadFailure.postPublish,
        )),
      );

      expect(transport.calls, 1);
      expect(storage.storeCalls, 1);
      expect(storage.resolveCalls, 1);
    });

    test('sanitizes errors and string representations from temporary URL',
        () async {
      final transport = _FakeTransport([
        const SocketException('request failed'),
      ]);
      final storage = _FakeStorage();

      Object? caught;
      try {
        await _service(transport, storage).download(_descriptor());
      } catch (error) {
        caught = error;
      }

      expect(caught, isA<MediaDownloadException>());
      expect(caught.toString(), isNot(contains(_secretUri)));
      expect(caught.toString(), isNot(contains('temporary-secret')));
      expect(caught.toString(), isNot(contains('cdn.example.test')));
      expect(_service(transport, storage).toString(),
          isNot(contains('cdn.example.test')));
    });
  });
}
