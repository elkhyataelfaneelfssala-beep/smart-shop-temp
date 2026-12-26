import 'media_recovery_coordinator.dart';
import 'media_storage_port.dart';
import 'media_storage_service.dart';
import 'method_channel_media_storage_adapter.dart';

/// Builds the media-storage dependency graph and starts startup recovery.
///
/// Production instances use [MethodChannelMediaStorageAdapter]. Tests may
/// inject any [MediaStoragePort] implementation through [port].
class MediaStorageBootstrap {
  MediaStorageBootstrap({MediaStoragePort? port})
      : service = MediaStorageService(
          port ?? MethodChannelMediaStorageAdapter(),
        ) {
    coordinator = MediaRecoveryCoordinator(service);
  }

  /// Storage facade used by application features.
  final MediaStorageService service;

  /// Startup recovery state and coordination.
  late final MediaRecoveryCoordinator coordinator;

  Future<void>? _recoveryTask;

  /// Starts startup recovery immediately without requiring the caller to wait.
  ///
  /// Concurrent calls share the same task. Once it finishes, a later explicit
  /// call may start a new cycle. Recovery errors are contained here after the
  /// coordinator records the [MediaRecoveryState.blocked] state.
  Future<void> startRecovery() {
    final current = _recoveryTask;
    if (current != null) return current;

    final task = _runRecoverySafely();
    _recoveryTask = task;
    return task;
  }

  Future<void> _runRecoverySafely() async {
    try {
      await coordinator.runStartupRecovery();
    } catch (_) {
      // The coordinator has already transitioned to blocked. Startup
      // recovery must never leak an asynchronous exception to the UI zone.
    } finally {
      _recoveryTask = null;
    }
  }
}
