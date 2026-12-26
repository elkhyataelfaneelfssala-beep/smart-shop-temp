import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  final createdAt = DateTime.utc(2026, 12, 25);
  const validSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  group('MediaStorageInfo', () {
    test('accepts valid capacity values', () {
      final info = MediaStorageInfo(
        rootAvailable: true,
        totalBytes: 1000,
        usedBytes: 400,
        availableBytes: 600,
      );

      expect(info.rootAvailable, isTrue);
      expect(info.usedBytes, 400);
      expect(info.availableBytes, 600);
    });

    test('rejects negative or impossible capacity values', () {
      expect(
        () => MediaStorageInfo(
          rootAvailable: true,
          totalBytes: 100,
          usedBytes: -1,
          availableBytes: 101,
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaStorageInfo(
          rootAvailable: true,
          totalBytes: 100,
          usedBytes: 80,
          availableBytes: 80,
        ),
        throwsArgumentError,
      );
    });
  });

  group('MediaAssetDescriptor', () {
    MediaAssetDescriptor validAsset({
      String? path,
      String mimeType = 'image/jpeg',
      String extension = 'jpg',
      int byteSize = 2048,
      int? durationMs,
      DateTime? expiresAt,
      int? widthPx,
      int? heightPx,
      DateTime? verifiedAt,
      DateTime? lastAccessedAt,
    }) {
      return MediaAssetDescriptor(
        assetId: 'asset-1',
        ownerId: 'owner-1',
        sha256: validSha,
        mimeType: mimeType,
        extension: extension,
        byteSize: byteSize,
        relativePath: path ?? 'blobs/aa/$validSha.jpg',
        state: MediaAssetState.staged,
        createdAt: createdAt,
        expiresAt: expiresAt,
        durationMs: durationMs,
        widthPx: widthPx,
        heightPx: heightPx,
        verifiedAt: verifiedAt,
        lastAccessedAt: lastAccessedAt,
      );
    }

    test('accepts valid image metadata', () {
      final asset = validAsset();
      expect(asset.assetId, 'asset-1');
      expect(asset.state, MediaAssetState.staged);
      expect(asset.relativePath, startsWith('blobs/'));
    });

    test('rejects malformed hash, unsafe path, and oversized payload', () {
      expect(
        () => MediaAssetDescriptor(
          assetId: 'asset-1',
          ownerId: 'owner-1',
          sha256: 'not-a-hash',
          mimeType: 'image/jpeg',
          extension: 'jpg',
          byteSize: 10,
          relativePath: 'blobs/file.jpg',
          state: MediaAssetState.staged,
          createdAt: createdAt,
        ),
        throwsArgumentError,
      );
      expect(
        () => validAsset(path: '../outside.jpg'),
        throwsArgumentError,
      );
      expect(
        () => validAsset(byteSize: MediaAssetDescriptor.maxMediaBytes + 1),
        throwsArgumentError,
      );
    });

    test('rejects unsupported MIME type and excessive video duration', () {
      expect(
        () => validAsset(mimeType: 'application/octet-stream'),
        throwsArgumentError,
      );
      expect(
        () => validAsset(
          mimeType: 'video/mp4',
          extension: 'mp4',
          durationMs: MediaAssetDescriptor.maxVideoDurationMs + 1,
        ),
        throwsArgumentError,
      );
    });

    test('accepts channel dimensions and nullable timestamps', () {
      final verifiedAt = DateTime.utc(2026, 12, 25, 1, 2, 3);
      final lastAccessedAt = DateTime.utc(2026, 12, 25, 2, 3, 4);
      final asset = validAsset(
        widthPx: 1920,
        heightPx: 1080,
        verifiedAt: verifiedAt,
        lastAccessedAt: lastAccessedAt,
      );
      expect(asset.widthPx, 1920);
      expect(asset.heightPx, 1080);
      expect(asset.verifiedAt, verifiedAt);
      expect(asset.lastAccessedAt, lastAccessedAt);
      expect(validAsset().verifiedAt, isNull);
      expect(validAsset().lastAccessedAt, isNull);
    });

    test('rejects incomplete or non-positive dimensions', () {
      expect(() => validAsset(widthPx: 1920), throwsArgumentError);
      expect(() => validAsset(widthPx: 0, heightPx: 1080), throwsArgumentError);
      expect(() => validAsset(widthPx: 1920, heightPx: -1), throwsArgumentError);
    });

    test('rejects expiry at or before creation time', () {
      expect(
        () => validAsset(expiresAt: createdAt),
        throwsArgumentError,
      );
    });
  });

  group('MediaAssetDeletionResult', () {
    test('stores all native deletion outcome flags', () {
      const result = MediaAssetDeletionResult(
        assetDeleted: true,
        blobDeleted: false,
        blobStillReferenced: true,
        fileDeleted: false,
        filePendingRecovery: true,
      );
      expect(result.assetDeleted, isTrue);
      expect(result.blobDeleted, isFalse);
      expect(result.blobStillReferenced, isTrue);
      expect(result.fileDeleted, isFalse);
      expect(result.filePendingRecovery, isTrue);
    });
  });

  group('MediaWriteRequest', () {
    test('accepts a valid staged write request', () {
      final request = MediaWriteRequest(
        ownerId: 'owner-1',
        assetId: 'asset-1',
        expectedSha256: validSha,
        expectedBytes: 512,
        mimeType: 'image/png',
        extension: 'png',
      );

      expect(request.expectedBytes, 512);
      expect(request.mimeType, 'image/png');
    });

    test('rejects invalid digest and zero byte count', () {
      expect(
        () => MediaWriteRequest(
          ownerId: 'owner-1',
          assetId: 'asset-1',
          expectedSha256: 'bad',
          expectedBytes: 10,
          mimeType: 'image/png',
          extension: 'png',
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaWriteRequest(
          ownerId: 'owner-1',
          assetId: 'asset-1',
          expectedSha256: validSha,
          expectedBytes: 0,
          mimeType: 'image/png',
          extension: 'png',
        ),
        throwsArgumentError,
      );
    });
  });


  group('MediaRecoveryRunReport', () {
    MediaRecoveryRunReport validRun({
      bool allSucceeded = true,
      bool stepSucceeded = true,
    }) {
      return MediaRecoveryRunReport(
        allStepsSucceeded: allSucceeded,
        writeSessionCleanup: MediaRecoveryStepReport(
          succeeded: stepSucceeded,
          report: stepSucceeded
              ? MediaRecoverySessionCleanupReport(
                  incompleteStagingFilesDeleted: 1,
                  incompleteSessionRowsDeleted: 2,
                  committedStagingFilesDeleted: 3,
                  incompleteSessionRowsRetained: 0,
                  failedCount: 0,
                  isClean: true,
                )
              : null,
          failure: stepSucceeded ? null : 'cleanup failed',
        ),
        orphanBlobCleanup: MediaRecoveryStepReport(
          succeeded: stepSucceeded,
          report: stepSucceeded
              ? MediaRecoveryOrphanBlobCleanupReport(
                  deletedCount: 4,
                  retainedForAgeCount: 5,
                  registeredPreserved: 6,
                  failedCount: 0,
                )
              : null,
          failure: stepSucceeded ? null : 'orphan cleanup failed',
        ),
        missingAssetMarking: MediaRecoveryStepReport(
          succeeded: stepSucceeded,
          report: stepSucceeded
              ? MediaRecoveryMissingAssetMarkingReport(
                  newlyMarkedCount: 7,
                  alreadyMarkedCount: 8,
                  totalMissingCount: 15,
                )
              : null,
          failure: stepSucceeded ? null : 'asset marking failed',
        ),
        finalAudit: MediaRecoveryStepReport(
          succeeded: stepSucceeded,
          report: stepSucceeded
              ? MediaRecoveryAuditReport(
                  incompleteWritesWithStaging: 0,
                  publishedBlobsNotRegistered: 0,
                  registeredAssetsWithMissingFile: 0,
                  committedSessionsWithStaging: 0,
                  isClean: true,
                )
              : null,
          failure: stepSucceeded ? null : 'audit failed',
        ),
      );
    }

    test('stores four typed steps and counter-only reports', () {
      final run = validRun();
      expect(run.allStepsSucceeded, isTrue);
      expect(run.writeSessionCleanup.report!.incompleteStagingFilesDeleted, 1);
      expect(run.writeSessionCleanup.report!.incompleteSessionRowsDeleted, 2);
      expect(run.writeSessionCleanup.report!.committedStagingFilesDeleted, 3);
      expect(run.writeSessionCleanup.report!.incompleteSessionRowsRetained, 0);
      expect(run.writeSessionCleanup.report!.failedCount, 0);
      expect(run.writeSessionCleanup.report!.isClean, isTrue);
      expect(run.orphanBlobCleanup.report!.deletedCount, 4);
      expect(run.orphanBlobCleanup.report!.retainedForAgeCount, 5);
      expect(run.orphanBlobCleanup.report!.registeredPreserved, 6);
      expect(run.orphanBlobCleanup.report!.failedCount, 0);
      expect(run.missingAssetMarking.report!.newlyMarkedCount, 7);
      expect(run.missingAssetMarking.report!.alreadyMarkedCount, 8);
      expect(run.missingAssetMarking.report!.totalMissingCount, 15);
      expect(run.finalAudit.report!.incompleteWritesWithStaging, 0);
      expect(run.finalAudit.report!.publishedBlobsNotRegistered, 0);
      expect(run.finalAudit.report!.registeredAssetsWithMissingFile, 0);
      expect(run.finalAudit.report!.committedSessionsWithStaging, 0);
      expect(run.finalAudit.report!.isClean, isTrue);
    });

    test('rejects negative counters in every report', () {
      expect(
        () => MediaRecoverySessionCleanupReport(
          incompleteStagingFilesDeleted: -1,
          incompleteSessionRowsDeleted: 0,
          committedStagingFilesDeleted: 0,
          incompleteSessionRowsRetained: 0,
          failedCount: 0,
          isClean: false,
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaRecoveryOrphanBlobCleanupReport(
          deletedCount: 0,
          retainedForAgeCount: -1,
          registeredPreserved: 0,
          failedCount: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaRecoveryMissingAssetMarkingReport(
          newlyMarkedCount: 0,
          alreadyMarkedCount: -1,
          totalMissingCount: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaRecoveryAuditReport(
          incompleteWritesWithStaging: 0,
          publishedBlobsNotRegistered: 0,
          registeredAssetsWithMissingFile: -1,
          committedSessionsWithStaging: 0,
          isClean: false,
        ),
        throwsArgumentError,
      );
    });

    test('requires missing total to equal newly plus already marked', () {
      expect(
        () => MediaRecoveryMissingAssetMarkingReport(
          newlyMarkedCount: 2,
          alreadyMarkedCount: 3,
          totalMissingCount: 4,
        ),
        throwsArgumentError,
      );
    });

    test('step success requires report and absence of failure', () {
      expect(
        () => MediaRecoveryStepReport<MediaRecoveryAuditReport>(
          succeeded: true,
          report: null,
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaRecoveryStepReport<MediaRecoveryAuditReport>(
          succeeded: true,
          failure: 'unexpected failure',
          report: MediaRecoveryAuditReport(
            incompleteWritesWithStaging: 0,
            publishedBlobsNotRegistered: 0,
            registeredAssetsWithMissingFile: 0,
            committedSessionsWithStaging: 0,
            isClean: true,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaRecoveryStepReport<MediaRecoveryAuditReport>(
          succeeded: false,
          report: MediaRecoveryAuditReport(
            incompleteWritesWithStaging: 0,
            publishedBlobsNotRegistered: 0,
            registeredAssetsWithMissingFile: 0,
            committedSessionsWithStaging: 0,
            isClean: true,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => MediaRecoveryStepReport<MediaRecoveryAuditReport>(
          succeeded: false,
          failure: 'audit failed',
        ),
        returnsNormally,
      );
    });

    test('overall success must match all four step outcomes', () {
      expect(() => validRun(allSucceeded: false), throwsArgumentError);
      expect(
        () => MediaRecoveryRunReport(
          allStepsSucceeded: false,
          writeSessionCleanup: MediaRecoveryStepReport(
            succeeded: false,
            failure: 'cleanup failed',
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
        ),
        returnsNormally,
      );
    });
  });

  group('MediaStorageException', () {
    test('exposes stable code and retryability', () {
      const error = MediaStorageException(
        code: MediaStorageErrorCode.busy,
        message: 'Storage is busy.',
        isRetryable: true,
      );

      expect(error.code, MediaStorageErrorCode.busy);
      expect(error.isRetryable, isTrue);
      expect(error.toString(), contains('busy'));
    });
  });
}
