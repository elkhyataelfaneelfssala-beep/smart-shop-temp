import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_recovery_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_storage_service.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

import 'fakes/fake_media_storage_adapter.dart';

MediaRecoveryRunReport recoveryReport({required bool allStepsSucceeded}) {
  final writeCleanup = allStepsSucceeded
      ? MediaRecoveryStepReport(
          succeeded: true,
          report: MediaRecoverySessionCleanupReport(
            incompleteStagingFilesDeleted: 1,
            incompleteSessionRowsDeleted: 1,
            committedStagingFilesDeleted: 0,
            incompleteSessionRowsRetained: 0,
            failedCount: 0,
            isClean: true,
          ),
        )
      : MediaRecoveryStepReport<MediaRecoverySessionCleanupReport>(
          succeeded: false,
          failure: 'write session cleanup failed',
        );

  return MediaRecoveryRunReport(
    allStepsSucceeded: allStepsSucceeded,
    writeSessionCleanup: writeCleanup,
    orphanBlobCleanup: MediaRecoveryStepReport(
      succeeded: true,
      report: MediaRecoveryOrphanBlobCleanupReport(
        deletedCount: 2,
        retainedForAgeCount: 1,
        registeredPreserved: 3,
        failedCount: 0,
      ),
    ),
    missingAssetMarking: MediaRecoveryStepReport(
      succeeded: true,
      report: MediaRecoveryMissingAssetMarkingReport(
        newlyMarkedCount: 1,
        alreadyMarkedCount: 0,
        totalMissingCount: 1,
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

void main() {
  group('MediaRecoveryCoordinator', () {
    test('runs native Recovery once with a 24-hour orphan age', () async {
      final report = recoveryReport(allStepsSucceeded: true);
      final fake = FakeMediaStorageAdapter(recoveryReport: report);
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      expect(coordinator.state, MediaRecoveryState.recoveryRequired);
      final result = await coordinator.runStartupRecovery();

      expect(identical(result, report), isTrue);
      expect(fake.recoveryCallCount, 1);
      expect(
        fake.lastMinimumOrphanBlobAgeMillis,
        24 * 60 * 60 * 1000,
      );
      expect(result.allStepsSucceeded, isTrue);
      expect(coordinator.state, MediaRecoveryState.ready);
    });

    test('marks state degraded when any native Recovery step failed',
        () async {
      final report = recoveryReport(allStepsSucceeded: false);
      final fake = FakeMediaStorageAdapter(recoveryReport: report);
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      final result = await coordinator.runStartupRecovery();

      expect(identical(result, report), isTrue);
      expect(result.allStepsSucceeded, isFalse);
      expect(coordinator.state, MediaRecoveryState.degraded);
      expect(fake.recoveryCallCount, 1);
    });

    test('concurrent startup callers share the same Recovery future',
        () async {
      final report = recoveryReport(allStepsSucceeded: true);
      final completer = Completer<MediaRecoveryRunReport>();
      final fake = _DeferredRecoveryFake(completer);
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      final first = coordinator.runStartupRecovery();
      final second = coordinator.runStartupRecovery();

      expect(identical(first, second), isTrue);
      expect(fake.recoveryCallCount, 1);
      expect(coordinator.state, MediaRecoveryState.recovering);

      completer.complete(report);
      final results = await Future.wait([first, second]);

      expect(identical(results[0], results[1]), isTrue);
      expect(fake.lastMinimumOrphanBlobAgeMillis, 86400000);
      expect(coordinator.state, MediaRecoveryState.ready);
    });

    test('a later call starts a new run after the previous run completes',
        () async {
      final fake = FakeMediaStorageAdapter(
        recoveryReport: recoveryReport(allStepsSucceeded: true),
      );
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      await coordinator.runStartupRecovery();
      await coordinator.runStartupRecovery();

      expect(fake.recoveryCallCount, 2);
      expect(coordinator.state, MediaRecoveryState.ready);
    });

    test('blocks startup and rethrows when native Recovery throws', () async {
      final fake = _ThrowingRecoveryFake();
      final coordinator = MediaRecoveryCoordinator(MediaStorageService(fake));

      await expectLater(
        coordinator.runStartupRecovery(),
        throwsA(isA<StateError>()),
      );

      expect(fake.recoveryCallCount, 1);
      expect(coordinator.state, MediaRecoveryState.blocked);
    });
  });
}

class _DeferredRecoveryFake extends FakeMediaStorageAdapter {
  _DeferredRecoveryFake(this.completer);

  final Completer<MediaRecoveryRunReport> completer;

  @override
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) {
    recoveryCallCount++;
    lastMinimumOrphanBlobAgeMillis = minimumOrphanBlobAgeMillis;
    return completer.future;
  }
}

class _ThrowingRecoveryFake extends FakeMediaStorageAdapter {
  int recoveryCallCount = 0;

  @override
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) async {
    recoveryCallCount++;
    throw StateError('simulated native recovery failure');
  }
}
