import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_storage_service.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

import 'fakes/fake_media_storage_adapter.dart';

void main() {
  const digest =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  final createdAt = DateTime.utc(2026, 12, 25);

  MediaRecoveryRunReport recoveryReport() {
    return MediaRecoveryRunReport(
      allStepsSucceeded: true,
      writeSessionCleanup: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoverySessionCleanupReport(
          incompleteStagingFilesDeleted: 0,
          incompleteSessionRowsDeleted: 0,
          committedStagingFilesDeleted: 0,
          incompleteSessionRowsRetained: 0,
          failedCount: 0,
          isClean: true,
        ),
      ),
      orphanBlobCleanup: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoveryOrphanBlobCleanupReport(
          deletedCount: 0,
          retainedForAgeCount: 0,
          registeredPreserved: 0,
          failedCount: 0,
        ),
      ),
      missingAssetMarking: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoveryMissingAssetMarkingReport(
          newlyMarkedCount: 0,
          alreadyMarkedCount: 0,
          totalMissingCount: 0,
        ),
      ),
      finalAudit: MediaRecoveryStepReport(
        succeeded: true,
        report: MediaRecoveryAuditReport(
          incompleteWritesWithStaging: 0,
          publishedBlobsNotRegistered: 0,
          registeredAssetsWithMissingFile: 0,
          committedSessionsWithStaging: 0,
          isClean: true,
        ),
      ),
    );
  }

  MediaWriteRequest request({
    String ownerId = 'owner-a',
    String assetId = 'asset-a',
    String sha = digest,
  }) =>
      MediaWriteRequest(
        ownerId: ownerId,
        assetId: assetId,
        expectedSha256: sha,
        expectedBytes: 4,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );

  MediaAssetDescriptor asset({
    String ownerId = 'owner-a',
    String assetId = 'asset-a',
    String sha = digest,
    MediaAssetState state = MediaAssetState.verified,
    String mimeType = 'image/jpeg',
    String extension = 'jpg',
    int? durationMs,
  }) =>
      MediaAssetDescriptor(
        assetId: assetId,
        ownerId: ownerId,
        sha256: sha,
        mimeType: mimeType,
        extension: extension,
        byteSize: 4,
        relativePath: 'blobs/aa/$digest.$extension',
        state: state,
        createdAt: createdAt,
        durationMs: durationMs,
      );

  MediaWriteRequest videoRequest() => MediaWriteRequest(
        ownerId: 'owner-a',
        assetId: 'asset-a',
        expectedSha256: digest,
        expectedBytes: 4,
        mimeType: 'video/mp4',
        extension: 'mp4',
      );

  MediaAssetDescriptor videoAsset(int durationMs) => asset(
        mimeType: 'video/mp4',
        extension: 'mp4',
        durationMs: durationMs,
      );

  group('MediaStorageService', () {
    test('stores ordered chunks and exposes committed metadata', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: request(),
        chunks: [Uint8List.fromList([1, 2]), Uint8List.fromList([3, 4])],
        asset: asset(),
      );

      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
      expect((await service.getAssetInfo('asset-a'))?.ownerId, 'owner-a');
      expect((await service.openAsset('owner-a', 'asset-a')).byteSize, 4);
    });

    test('rejects descriptor mismatch before opening a write session', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: request(),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: asset(ownerId: 'owner-b'),
        ),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.invalidMetadata,
          ),
        ),
      );
      expect(fake.stagedWriteCount, 0);
    });

    test('cleans staging when payload is shorter than declared', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: request(),
          chunks: [Uint8List.fromList([1, 2])],
          asset: asset(),
        ),
        throwsA(isA<MediaStorageException>()),
      );
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('cleans staging when verified digest does not match', () async {
      final fake = FakeMediaStorageAdapter(
        verifiedSha256Override:
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      );
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: request(),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: asset(),
        ),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.integrityCheckFailed,
          ),
        ),
      );
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('accepts video duration differences within the 1000 ms tolerance', () async {
      final fake = FakeMediaStorageAdapter(verifiedDurationMsOverride: 12000);
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: videoRequest(),
        chunks: [Uint8List.fromList([1, 2, 3, 4])],
        asset: videoAsset(13000),
      );

      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
    });

    test('rejects video duration differences outside tolerance and cleans staging', () async {
      final fake = FakeMediaStorageAdapter(verifiedDurationMsOverride: 11999);
      final service = MediaStorageService(fake);

      await expectLater(
        service.storeMedia(
          request: videoRequest(),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: videoAsset(13000),
        ),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.integrityCheckFailed,
        )),
      );
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 0);
    });

    test('rejects declared or extracted video duration above 55000 and cleans staging', () async {
      // The descriptor constructor rejects an over-limit declared duration
      // before the service can create a staging session.
      expect(() => videoAsset(55001), throwsArgumentError);

      for (final declaredDuration in [54000, 55000]) {
        final fake = FakeMediaStorageAdapter(
          verifiedDurationMsOverride: 55001,
        );
        final service = MediaStorageService(fake);

        await expectLater(
          service.storeMedia(
            request: videoRequest(),
            chunks: [Uint8List.fromList([1, 2, 3, 4])],
            asset: videoAsset(declaredDuration),
          ),
          throwsA(isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.integrityCheckFailed,
          )),
        );
        expect(fake.stagedWriteCount, 0);
        expect(fake.committedAssetCount, 0);
      }
    });

    test('keeps image verification duration null on both sides', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: request(),
        chunks: [Uint8List.fromList([1, 2, 3, 4])],
        asset: asset(),
      );

      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
    });

    test('does not allow one owner descriptor to match another owner request',
        () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);

      await service.storeMedia(
        request: request(ownerId: 'owner-a', assetId: 'shared-id'),
        chunks: [Uint8List.fromList([1, 2, 3, 4])],
        asset: asset(ownerId: 'owner-a', assetId: 'shared-id'),
      );
      expect((await service.getAssetInfo('shared-id'))?.ownerId, 'owner-a');

      await expectLater(
        service.storeMedia(
          request: request(ownerId: 'owner-b', assetId: 'shared-id'),
          chunks: [Uint8List.fromList([1, 2, 3, 4])],
          asset: asset(ownerId: 'owner-b', assetId: 'shared-id'),
        ),
        throwsA(isA<MediaStorageException>()),
      );
      expect((await service.getAssetInfo('shared-id'))?.ownerId, 'owner-a');
    });

    test('listAssets returns only the requested owner records', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset(ownerId: 'owner-a', assetId: 'asset-a'));
      fake.seedAssetForTest(asset(ownerId: 'owner-b', assetId: 'asset-b'));

      expect(
        (await service.listAssets('owner-a')).map((value) => value.assetId),
        ['asset-a'],
      );
      expect(await service.listAssets('owner-missing'), isEmpty);
    });

    test('resolveAsset returns metadata and path only for the owner', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset());
      fake.seedAssetForTest(asset(ownerId: 'owner-b', assetId: 'foreign'));
      fake.seedAssetForTest(
        asset(assetId: 'broken', state: MediaAssetState.error),
      );

      final resolved = await service.resolveAsset('owner-a', 'asset-a');
      expect(resolved.asset.assetId, 'asset-a');
      expect(resolved.filePath, '/fake/asset-a');

      await expectLater(
        service.resolveAsset('owner-a', 'missing'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetNotFound,
        )),
      );
      await expectLater(
        service.resolveAsset('owner-a', 'foreign'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetOwnerMismatch,
        )),
      );
      await expectLater(
        service.resolveAsset('owner-a', 'broken'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetInErrorState,
        )),
      );
    });

    test('returns deletion outcome for the requested owner', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset());

      final result = await service.deleteInactiveAsset('owner-a', 'asset-a');
      expect(result.assetDeleted, isTrue);
      expect(result.blobDeleted, isTrue);
      expect(result.blobStillReferenced, isFalse);
      expect(result.fileDeleted, isTrue);
      expect(result.filePendingRecovery, isFalse);
      expect(fake.committedAssetCount, 0);
    });

    test('rejects deletion through a different owner scope', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset());

      await expectLater(
        service.deleteInactiveAsset('owner-b', 'asset-a'),
        throwsA(isA<MediaStorageException>().having(
          (error) => error.code,
          'code',
          MediaStorageErrorCode.assetOwnerMismatch,
        )),
      );
      expect(fake.committedAssetCount, 1);
    });

    test('protects active assets from deletion', () async {
      final fake = FakeMediaStorageAdapter();
      final service = MediaStorageService(fake);
      fake.seedAssetForTest(asset(state: MediaAssetState.active));

      await expectLater(
        service.deleteInactiveAsset('owner-a', 'asset-a'),
        throwsA(
          isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.assetInUse,
          ),
        ),
      );
      expect(fake.committedAssetCount, 1);
    });

    test('forwards Recovery report and minimum orphan age unchanged', () async {
      final report = recoveryReport();
      final fake = FakeMediaStorageAdapter(recoveryReport: report);
      final service = MediaStorageService(fake);

      final result = await service.runRecovery(
        minimumOrphanBlobAgeMillis: 86400000,
      );

      expect(identical(result, report), isTrue);
      expect(fake.recoveryCallCount, 1);
      expect(fake.lastMinimumOrphanBlobAgeMillis, 86400000);
    });

    test('rejects a negative minimum orphan age before calling the port', () {
      final fake = FakeMediaStorageAdapter(recoveryReport: recoveryReport());
      final service = MediaStorageService(fake);

      expect(
        () => service.runRecovery(minimumOrphanBlobAgeMillis: -1),
        throwsArgumentError,
      );
      expect(fake.recoveryCallCount, 0);
    });

    test('rejects missing assets when opening', () async {
      final service = MediaStorageService(FakeMediaStorageAdapter());
      await expectLater(
        service.openAsset('owner-a', 'missing'),
        throwsA(isA<MediaStorageException>()),
      );
    });
  });
}
