import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/storage/media_recovery_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_storage_bootstrap.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

import 'fakes/fake_media_storage_adapter.dart';

MediaRecoveryRunReport _report({required bool allSucceeded}) {
  return MediaRecoveryRunReport(
    allStepsSucceeded: allSucceeded,
    writeSessionCleanup: allSucceeded
        ? MediaRecoveryStepReport(
            succeeded: true,
            report: MediaRecoverySessionCleanupReport(
              incompleteStagingFilesDeleted: 0,
              incompleteSessionRowsDeleted: 0,
              committedStagingFilesDeleted: 0,
              incompleteSessionRowsRetained: 0,
              failedCount: 0,
              isClean: true,
            ),
          )
        : MediaRecoveryStepReport<MediaRecoverySessionCleanupReport>(
            succeeded: false,
            failure: 'stepFailed',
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

void main() {
  group('MediaStorageBootstrap', () {
    test('successful recovery reaches ready', () async {
      final port = FakeMediaStorageAdapter(
        recoveryReport: _report(allSucceeded: true),
      );
      final bootstrap = MediaStorageBootstrap(port: port);

      await bootstrap.startRecovery();

      expect(bootstrap.service, isNotNull);
      expect(bootstrap.coordinator.state, MediaRecoveryState.ready);
      expect(port.recoveryCallCount, 1);
    });

    test('a failed recovery step reaches degraded', () async {
      final port = FakeMediaStorageAdapter(
        recoveryReport: _report(allSucceeded: false),
      );
      final bootstrap = MediaStorageBootstrap(port: port);

      await bootstrap.startRecovery();

      expect(bootstrap.coordinator.state, MediaRecoveryState.degraded);
      expect(port.recoveryCallCount, 1);
    });

    test('a thrown recovery error is contained and state reaches blocked',
        () async {
      final port = _ThrowingRecoveryPort();
      final bootstrap = MediaStorageBootstrap(port: port);

      await expectLater(bootstrap.startRecovery(), completes);

      expect(bootstrap.coordinator.state, MediaRecoveryState.blocked);
      expect(port.recoveryCallCount, 1);
    });

    test('concurrent calls share one in-flight recovery cycle', () async {
      final port = _DeferredRecoveryPort();
      final bootstrap = MediaStorageBootstrap(port: port);

      final first = bootstrap.startRecovery();
      final second = bootstrap.startRecovery();

      expect(identical(first, second), isTrue);
      expect(port.recoveryCallCount, 1);
      expect(bootstrap.coordinator.state, MediaRecoveryState.recovering);

      port.completer.complete(_report(allSucceeded: true));
      await Future.wait([first, second]);

      expect(port.recoveryCallCount, 1);
      expect(bootstrap.coordinator.state, MediaRecoveryState.ready);
    });
  });
}

class _ThrowingRecoveryPort extends FakeMediaStorageAdapter {
  @override
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) async {
    recoveryCallCount++;
    throw StateError('simulated recovery failure');
  }
}

class _DeferredRecoveryPort extends FakeMediaStorageAdapter {
  final Completer<MediaRecoveryRunReport> completer =
      Completer<MediaRecoveryRunReport>();

  @override
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) {
    recoveryCallCount++;
    lastMinimumOrphanBlobAgeMillis = minimumOrphanBlobAgeMillis;
    return completer.future;
  }
}
