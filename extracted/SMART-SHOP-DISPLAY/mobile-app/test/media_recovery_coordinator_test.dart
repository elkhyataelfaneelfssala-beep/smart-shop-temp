import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_recovery_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_storage_service.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

import 'fakes/fake_media_storage_adapter.dart';

void main() {
  const digest =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  final createdAt = DateTime.utc(2026, 12, 25);

  MediaWriteRequest writeRequest({String assetId = 'interrupted-asset'}) =>
      MediaWriteRequest(
        ownerId: 'owner-a',
        assetId: assetId,
        expectedSha256: digest,
        expectedBytes: 4,
        mimeType: 'image/jpeg',
        extension: 'jpg',
      );

  MediaAssetDescriptor activeAsset() => MediaAssetDescriptor(
        assetId: 'known-good',
        ownerId: 'owner-a',
        sha256: digest,
        mimeType: 'image/jpeg',
        extension: 'jpg',
        byteSize: 4,
        relativePath: 'blobs/aa/$digest.jpg',
        state: MediaAssetState.active,
        createdAt: createdAt,
      );

  group('MediaRecoveryCoordinator', () {
    test('removes interrupted staging and preserves committed active assets',
        () async {
      final fake = FakeMediaStorageAdapter();
      fake.seedAssetForTest(activeAsset());
      final interruptedHandle = await fake.beginWrite(writeRequest());
      await fake.appendChunk(
        interruptedHandle,
        [1, 2].toUint8List(),
        offset: 0,
      );
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      expect(coordinator.state, MediaRecoveryState.recoveryRequired);
      final report = await coordinator.runStartupRecovery();

      expect(report.state, MediaRecoveryState.ready);
      expect(report.examinedCandidates, 1);
      expect(report.removedIncompleteWrites, 1);
      expect(report.preservedCandidates, 0);
      expect(report.failures, isEmpty);
      expect(fake.stagedWriteCount, 0);
      expect(fake.committedAssetCount, 1);
      expect((await fake.getAssetInfo('known-good'))?.state,
          MediaAssetState.active);
      expect(coordinator.state, MediaRecoveryState.ready);
    });

    test('is idempotent when startup recovery is repeated', () async {
      final fake = FakeMediaStorageAdapter();
      final handle = await fake.beginWrite(writeRequest());
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      final first = await coordinator.runStartupRecovery();
      final second = await coordinator.runStartupRecovery();

      expect(first.state, MediaRecoveryState.ready);
      expect(first.removedIncompleteWrites, 1);
      expect(second.state, MediaRecoveryState.ready);
      expect(second.examinedCandidates, 0);
      expect(second.removedIncompleteWrites, 0);
      expect(fake.stagedWriteCount, 0);
      expect(handle, startsWith('fake-write-'));
    });

    test('blocks startup and leaves staged data untouched when root is absent',
        () async {
      final fake = FakeMediaStorageAdapter(
        storageInfo: () => MediaStorageInfo(
          rootAvailable: false,
          totalBytes: 1000,
          usedBytes: 100,
          availableBytes: 900,
        ),
      );
      await fake.beginWrite(writeRequest());
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      final report = await coordinator.runStartupRecovery();

      expect(report.state, MediaRecoveryState.blocked);
      expect(report.examinedCandidates, 0);
      expect(report.removedIncompleteWrites, 0);
      expect(fake.stagedWriteCount, 1);
      expect(coordinator.state, MediaRecoveryState.blocked);
    });

    test('concurrent startup calls share the same recovery pass', () async {
      final fake = FakeMediaStorageAdapter();
      await fake.beginWrite(writeRequest());
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      final firstFuture = coordinator.runStartupRecovery();
      final secondFuture = coordinator.runStartupRecovery();
      final reports = await Future.wait([firstFuture, secondFuture]);

      expect(identical(reports[0], reports[1]), isTrue);
      expect(reports.first.examinedCandidates, 1);
      expect(reports.first.removedIncompleteWrites, 1);
      expect(fake.stagedWriteCount, 0);
    });
  });
}

extension on List<int> {
  List<int> toUint8List() => this;
}
