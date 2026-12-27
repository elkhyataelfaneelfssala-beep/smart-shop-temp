import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_models.dart';
import 'package:smart_shop_display/core/storage/media_download_service.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';
import 'package:smart_shop_display/core/storage/media_storage_download_adapter.dart';
import 'package:smart_shop_display/core/storage/media_storage_port.dart';
import 'package:smart_shop_display/core/storage/media_storage_service.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

const _sha =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

MediaWriteRequest _request() => MediaWriteRequest(
      ownerId: 'owner-a',
      assetId: 'asset-a',
      expectedSha256: _sha,
      expectedBytes: 4,
      mimeType: 'image/jpeg',
      extension: 'jpg',
    );

MediaAssetDescriptor _asset() => MediaAssetDescriptor(
      assetId: 'asset-a',
      ownerId: 'owner-a',
      sha256: _sha,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      byteSize: 4,
      relativePath: 'blobs/aa/$_sha.jpg',
      state: MediaAssetState.verified,
      createdAt: DateTime.utc(2026, 12, 27),
    );

ResolvedMediaAsset _resolved() => ResolvedMediaAsset(
      asset: _asset(),
      filePath: '/private/media/asset-a.jpg',
    );

/// The adapter tests override the two service operations under test; all
/// unrelated port calls intentionally remain unused.
class _UnusedPort implements MediaStoragePort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingStorageService extends MediaStorageService {
  _RecordingStorageService() : super(const _UnusedPort());

  MediaWriteRequest? receivedRequest;
  Stream<Uint8List>? receivedStream;
  MediaAssetDescriptor? receivedAsset;
  String? resolvedOwnerId;
  String? resolvedAssetId;
  Object? storeError;
  Object? resolveError;
  ResolvedMediaAsset resolved = _resolved();
  final List<int> bytes = [];

  @override
  Future<void> storeMediaStream({
    required MediaWriteRequest request,
    required Stream<Uint8List> stream,
    required MediaAssetDescriptor asset,
  }) async {
    receivedRequest = request;
    receivedStream = stream;
    receivedAsset = asset;
    final error = storeError;
    if (error != null) return Future<void>.error(error);
    await for (final chunk in stream) {
      bytes.addAll(chunk);
    }
  }

  @override
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) {
    resolvedOwnerId = ownerId;
    resolvedAssetId = assetId;
    final error = resolveError;
    if (error != null) return Future<ResolvedMediaAsset>.error(error);
    return Future<ResolvedMediaAsset>.value(resolved);
  }
}

class _OneResponseTransport implements MediaHttpTransport {
  _OneResponseTransport(this.response);

  final MediaHttpResponse response;
  int calls = 0;
  Uri? requestedUri;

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
    return response;
  }
}

MediaDownloadDescriptor _downloadDescriptor() => MediaDownloadDescriptor(
      sourceUri: Uri.parse('https://cdn.example.test/media?token=secret'),
      assetId: 'asset-a',
      ownerScope: 'owner-a',
      expectedBytes: 4,
      sha256: _sha,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      expiresAt: DateTime.utc(2027, 1, 1),
    );

void main() {
  group('MediaStorageServiceDownloadAdapter', () {
    test('forwards the exact request, stream, asset, and resolve arguments',
        () async {
      final service = _RecordingStorageService();
      final adapter = MediaStorageServiceDownloadAdapter(service);
      final request = _request();
      final asset = _asset();
      final stream = Stream<Uint8List>.value(Uint8List.fromList([1, 2, 3, 4]));

      await adapter.storeMediaStream(
        request: request,
        stream: stream,
        asset: asset,
      );
      final result = await adapter.resolveAsset('owner-exact', 'asset-exact');

      expect(identical(service.receivedRequest, request), isTrue);
      expect(identical(service.receivedStream, stream), isTrue);
      expect(identical(service.receivedAsset, asset), isTrue);
      expect(service.resolvedOwnerId, 'owner-exact');
      expect(service.resolvedAssetId, 'asset-exact');
      expect(identical(result, service.resolved), isTrue);
      expect(service.bytes, [1, 2, 3, 4]);
    });

    test('forwards storage errors unchanged without wrapping', () async {
      final service = _RecordingStorageService();
      final adapter = MediaStorageServiceDownloadAdapter(service);
      final storeError = StateError('exact store failure');
      final resolveError = ArgumentError('exact resolve failure');
      service.storeError = storeError;
      service.resolveError = resolveError;

      await expectLater(
        adapter.storeMediaStream(
          request: _request(),
          stream: const Stream<Uint8List>.empty(),
          asset: _asset(),
        ),
        throwsA(same(storeError)),
      );
      await expectLater(
        adapter.resolveAsset('owner-a', 'asset-a'),
        throwsA(same(resolveError)),
      );
    });

    test('composition factory uses injected transport on first attempt',
        () async {
      final service = _RecordingStorageService();
      final transport = _OneResponseTransport(
        MediaHttpResponse(
          statusCode: 200,
          headers: const {'content-type': 'image/jpeg'},
          body: Stream<List<int>>.value([1, 2, 3, 4]),
        ),
      );
      final downloader = createMediaDownloadService(
        storageService: service,
        transport: transport,
        clock: () => DateTime.utc(2026, 12, 27),
        retryDelay: (_) async {},
      );

      final result = await downloader.download(_downloadDescriptor());

      expect(transport.calls, 1);
      expect(transport.requestedUri!.host, 'cdn.example.test');
      expect(service.bytes, [1, 2, 3, 4]);
      expect(service.resolvedOwnerId, 'owner-a');
      expect(service.resolvedAssetId, 'asset-a');
      expect(identical(result, service.resolved), isTrue);
    });
  });
}
