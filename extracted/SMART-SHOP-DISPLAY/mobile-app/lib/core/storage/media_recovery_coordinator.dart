import 'media_storage_service.dart';
import 'storage_models.dart';

/// Startup gate for the native media Recovery workflow.
enum MediaRecoveryState {
  recoveryRequired,
  recovering,
  ready,
  degraded,
  blocked,
}

/// Coordinates exactly one native Recovery run for concurrent startup callers.
class MediaRecoveryCoordinator {
  MediaRecoveryCoordinator(this._storage);

  static const int minimumOrphanBlobAgeMillis =
      24 * 60 * 60 * 1000;

  final MediaStorageService _storage;

  MediaRecoveryState _state = MediaRecoveryState.recoveryRequired;
  Future<MediaRecoveryRunReport>? _inFlight;

  MediaRecoveryState get state => _state;

  /// Concurrent startup callers share the same native Recovery invocation.
  Future<MediaRecoveryRunReport> runStartupRecovery() {
    final current = _inFlight;
    if (current != null) return current;

    _state = MediaRecoveryState.recovering;
    late final Future<MediaRecoveryRunReport> shared;
    shared = _runRecovery().whenComplete(() {
      if (identical(_inFlight, shared)) {
        _inFlight = null;
      }
    });
    _inFlight = shared;
    return shared;
  }

  Future<MediaRecoveryRunReport> _runRecovery() async {
    try {
      final report = await _storage.runRecovery(
        minimumOrphanBlobAgeMillis: minimumOrphanBlobAgeMillis,
      );
      _state = report.allStepsSucceeded
          ? MediaRecoveryState.ready
          : MediaRecoveryState.degraded;
      return report;
    } catch (_) {
      _state = MediaRecoveryState.blocked;
      rethrow;
    }
  }
}
