import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_download_models.dart';
import 'package:smart_shop_display/core/storage/media_download_service.dart';
import 'package:smart_shop_display/core/storage/media_download_sync_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_http_transport.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

const _shaA =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _shaB =
    'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _secretUrl = 'https://cdn.example.test/media?token=sync-secret';

MediaDownloadDescriptor _descriptor({
  String assetId = 'asset-a',
  String sha256 = _shaA,
  int expectedBytes = 100,
}) =>
    MediaDownloadDescriptor(
      sourceUri: Uri.parse(_secretUrl),
      assetId: assetId,
      ownerScope: 'owner-a',
      expectedBytes: expectedBytes,
      sha256: sha256,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      expiresAt: DateTime.utc(2027, 1, 1),
    );

ResolvedMediaAsset _resolved(MediaDownloadDescriptor descriptor) {
  final asset = MediaAssetDescriptor(
    assetId: descriptor.assetId,
    ownerId: descriptor.ownerScope,
    sha256: descriptor.sha256,
    mimeType: descriptor.mimeType,
    extension: descriptor.extension,
    byteSize: descriptor.expectedBytes,
    relativePath: 'blobs/aa/${descriptor.sha256}.jpg',
    state: MediaAssetState.verified,
    createdAt: DateTime.utc(2026, 12, 27),
    expiresAt: descriptor.expiresAt,
  );
  return ResolvedMediaAsset(
    asset: asset,
    filePath: '/private/media/${descriptor.assetId}.jpg',
  );
}

class _Harness {
  _Harness({
    required this.lookup,
    required this.download,
  }) {
    coordinator = MediaDownloadSyncCoordinator(
      findExisting: lookup,
      downloadItem: download,
    );
  }

  final MediaDownloadAssetLookup lookup;
  final MediaDownloadItemOperation download;
  late final MediaDownloadSyncCoordinator coordinator;
}

void main() {
  group('MediaDownloadSyncCoordinator', () {
    test('skips every item when SHA-256 and byte size already match', () async {
      final first = _descriptor(assetId: 'asset-a');
      final second = _descriptor(assetId: 'asset-b', sha256: _shaB);
      var downloadCalls = 0;
      final harness = _Harness(
        lookup: (ownerId, assetId) async {
          expect(ownerId, 'owner-a');
          return MediaDownloadExistingAsset(
            sha256: assetId == 'asset-a' ? _shaA : _shaB,
            byteSize: 100,
          );
        },
        download: (descriptor, {cancellationToken}) async {
          downloadCalls++;
          return _resolved(descriptor);
        },
      );

      final result = await harness.coordinator.synchronize([first, second]);

      expect(result.downloadedCount, 0);
      expect(result.skippedCount, 2);
      expect(result.failedCount, 0);
      expect(downloadCalls, 0);
    });

    test('downloads an item that does not exist', () async {
      final descriptor = _descriptor();
      var downloadCalls = 0;
      final harness = _Harness(
        lookup: (ownerId, assetId) async => null,
        download: (item, {cancellationToken}) async {
          downloadCalls++;
          return _resolved(item);
        },
      );

      final result = await harness.coordinator.synchronize([descriptor]);

      expect(downloadCalls, 1);
      expect(result.downloadedCount, 1);
      expect(result.skippedCount, 0);
      expect(result.failedCount, 0);
    });

    test('redownloads an existing item with a different SHA-256', () async {
      final descriptor = _descriptor();
      var downloadCalls = 0;
      final harness = _Harness(
        lookup: (ownerId, assetId) async =>
            const MediaDownloadExistingAsset(sha256: _shaB, byteSize: 100),
        download: (item, {cancellationToken}) async {
          downloadCalls++;
          return _resolved(item);
        },
      );

      final result = await harness.coordinator.synchronize([descriptor]);

      expect(downloadCalls, 1);
      expect(result.downloadedCount, 1);
      expect(result.skippedCount, 0);
      expect(result.failedCount, 0);
    });

    test('records one item failure and continues with later items', () async {
      final first = _descriptor(assetId: 'asset-fails');
      final second = _descriptor(assetId: 'asset-succeeds', sha256: _shaB);
      final attempted = <String>[];
      final harness = _Harness(
        lookup: (ownerId, assetId) async => null,
        download: (item, {cancellationToken}) async {
          attempted.add(item.assetId);
          if (item.assetId == 'asset-fails') {
            throw StateError('private URL: $_secretUrl');
          }
          return _resolved(item);
        },
      );

      final result = await harness.coordinator.synchronize([first, second]);

      expect(attempted, ['asset-fails', 'asset-succeeds']);
      expect(result.downloadedCount, 1);
      expect(result.failedCount, 1);
      expect(result.failures.single.assetId, 'asset-fails');
      expect(
        result.failures.single.reason,
        MediaDownloadSyncFailureReason.downloadFailed,
      );
    });

    test('cancellation after the first item prevents starting the second',
        () async {
      final first = _descriptor(assetId: 'asset-first');
      final second = _descriptor(assetId: 'asset-second', sha256: _shaB);
      final token = MediaHttpCancellationToken();
      final attempted = <String>[];
      final harness = _Harness(
        lookup: (ownerId, assetId) async => null,
        download: (item, {cancellationToken}) async {
          attempted.add(item.assetId);
          cancellationToken!.cancel();
          return _resolved(item);
        },
      );

      final result = await harness.coordinator.synchronize(
        [first, second],
        cancellationToken: token,
      );

      expect(attempted, ['asset-first']);
      expect(result.downloadedCount, 1);
      expect(result.cancelled, isTrue);
      expect(result.failedCount, 0);
    });

    test('result and failures never expose temporary URLs or query values',
        () async {
      final descriptor = _descriptor();
      final harness = _Harness(
        lookup: (ownerId, assetId) async => null,
        download: (item, {cancellationToken}) async {
          throw StateError('transport leaked $_secretUrl');
        },
      );

      final result = await harness.coordinator.synchronize([descriptor]);
      final rendered = '$result ${result.failures}';

      expect(rendered, isNot(contains(_secretUrl)));
      expect(rendered, isNot(contains('sync-secret')));
      expect(rendered, isNot(contains('cdn.example.test')));
      expect(harness.coordinator.toString(), isNot(contains('cdn.example.test')));
      expect(result.failures.single.assetId, descriptor.assetId);
    });

    test('re-downloads when existing byte size differs', () async {
      final descriptor = _descriptor();
      var downloadCalls = 0;
      final harness = _Harness(
        lookup: (ownerId, assetId) async =>
            const MediaDownloadExistingAsset(sha256: _shaA, byteSize: 99),
        download: (item, {cancellationToken}) async {
          downloadCalls++;
          return _resolved(item);
        },
      );

      final result = await harness.coordinator.synchronize([descriptor]);

      expect(downloadCalls, 1);
      expect(result.downloadedCount, 1);
      expect(result.skippedCount, 0);
    });
  });
}
