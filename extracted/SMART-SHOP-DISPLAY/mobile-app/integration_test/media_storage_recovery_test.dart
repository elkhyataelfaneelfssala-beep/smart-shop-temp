import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:smart_shop_display/core/storage/media_recovery_coordinator.dart';
import 'package:smart_shop_display/core/storage/media_storage_bootstrap.dart';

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
}
