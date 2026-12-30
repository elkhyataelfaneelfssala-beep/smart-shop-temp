import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smart_shop_display/core/storage/media_recovery_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_storage_bootstrap.dart';
import 'package:smart_shop_display/core/storage/storage_errors.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'runs native media recovery through the real Android method channel',
    (tester) async {
      // Use the production adapter; do not inject a fake MediaStoragePort.
      final bootstrap = MediaStorageBootstrap();

      // startRecovery synchronously registers the coordinator's in-flight run.
      // Joining it immediately captures the report from that same native call.
      final startupTask = bootstrap.startRecovery();
      final report = await bootstrap.coordinator.runStartupRecovery();
      await startupTask;

      expect(bootstrap.coordinator.state, MediaRecoveryState.ready);
      expect(report.allStepsSucceeded, isTrue);
      expect(report.writeSessionCleanup.succeeded, isTrue);
      expect(report.orphanBlobCleanup.succeeded, isTrue);
      expect(report.missingAssetMarking.succeeded, isTrue);
      expect(report.finalAudit.succeeded, isTrue);
    },
  );

  testWidgets(
    'writes, resolves, and deletes an asset through the production storage service',
    (tester) async {
      // The default bootstrap uses the real platform adapter, never a fake.
      final bootstrap = MediaStorageBootstrap();
      final service = bootstrap.service;
      final nonce =
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
      final ownerId = 'it-$nonce';
      final assetId = 'integration-asset-$nonce';
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
      const sha256 =
          '32461d5bd1773012acef0ba15636752949bd7c2ce50f9172159d9f56cf0dd9af';
      final now = DateTime.now().toUtc();

      final request = MediaWriteRequest(
        ownerId: ownerId,
        assetId: assetId,
        expectedSha256: sha256,
        expectedBytes: bytes.length,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );
      final asset = MediaAssetDescriptor(
        assetId: assetId,
        ownerId: ownerId,
        sha256: sha256,
        mimeType: 'image/jpeg',
        extension: 'jpg',
        byteSize: bytes.length,
        relativePath: 'integration/$ownerId/$assetId.jpg',
        state: MediaAssetState.verified,
        createdAt: now,
        verifiedAt: now,
      );

      // storeMedia executes beginWrite -> appendChunk -> verifyWrite -> commitAsset.
      await service.storeMedia(
        request: request,
        chunks: [bytes],
        asset: asset,
      );

      final listedBeforeDelete = await service.listAssets(ownerId);
      expect(
        listedBeforeDelete.map((item) => item.assetId),
        contains(assetId),
      );

      final resolved = await service.resolveAsset(ownerId, assetId);
      expect(resolved.asset.assetId, assetId);
      expect(resolved.asset.ownerId, ownerId);
      expect(resolved.filePath, isNotEmpty);

      final deletion = await service.deleteInactiveAsset(ownerId, assetId);
      expect(
        deletion.assetDeleted,
        isTrue,
        reason: 'deleteInactiveAsset did not delete the test asset: '
            'assetDeleted=${deletion.assetDeleted}, '
            'blobDeleted=${deletion.blobDeleted}, '
            'blobStillReferenced=${deletion.blobStillReferenced}, '
            'fileDeleted=${deletion.fileDeleted}, '
            'filePendingRecovery=${deletion.filePendingRecovery}. '
            'The service contract permits deletion only when the asset is '
            'inactive and is not protected by a playlist, write session, '
            'or active playback lease.',
      );

      final listedAfterDelete = await service.listAssets(ownerId);
      expect(
        listedAfterDelete.map((item) => item.assetId),
        isNot(contains(assetId)),
      );
    },
  );

  testWidgets(
    'keeps an asset undeletable while a read lease is open',
    (tester) async {
      // Use the production bootstrap and native storage channel end to end.
      final bootstrap = MediaStorageBootstrap();
      final service = bootstrap.service;
      final nonce =
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
      final ownerId = 'it-read-lease-$nonce';
      final assetId = 'integration-read-lease-asset-$nonce';
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
      const sha256 =
          '32461d5bd1773012acef0ba15636752949bd7c2ce50f9172159d9f56cf0dd9af';
      final now = DateTime.now().toUtc();

      final request = MediaWriteRequest(
        ownerId: ownerId,
        assetId: assetId,
        expectedSha256: sha256,
        expectedBytes: bytes.length,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );
      final asset = MediaAssetDescriptor(
        assetId: assetId,
        ownerId: ownerId,
        sha256: sha256,
        mimeType: 'image/jpeg',
        extension: 'jpg',
        byteSize: bytes.length,
        relativePath: 'integration/$ownerId/$assetId.jpg',
        state: MediaAssetState.verified,
        createdAt: now,
        verifiedAt: now,
      );

      await service.storeMedia(
        request: request,
        chunks: [bytes],
        asset: asset,
      );

      final initialAssets = await service.listAssets(ownerId);
      expect(initialAssets.map((item) => item.assetId), contains(assetId));

      final readLease = await service.openAsset(ownerId, assetId);
      try {
        await expectLater(
          service.deleteInactiveAsset(ownerId, assetId),
          throwsA(isA<MediaStorageException>().having(
            (error) => error.code,
            'code',
            MediaStorageErrorCode.assetInUse,
          )),
        );

        final assetsWhileLeased = await service.listAssets(ownerId);
        expect(
          assetsWhileLeased.map((item) => item.assetId),
          contains(assetId),
          reason: 'A failed deletion must leave the leased asset registered.',
        );
      } finally {
        await service.closeAsset(readLease.handle);
      }

      final deletion = await service.deleteInactiveAsset(ownerId, assetId);
      expect(
        deletion.assetDeleted,
        isTrue,
        reason: 'Asset deletion should succeed after its read lease is closed.',
      );

      final finalAssets = await service.listAssets(ownerId);
      expect(
        finalAssets.map((item) => item.assetId),
        isNot(contains(assetId)),
      );
    },
  );

}
