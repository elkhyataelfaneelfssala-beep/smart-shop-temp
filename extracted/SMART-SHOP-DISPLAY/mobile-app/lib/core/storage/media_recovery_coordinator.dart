import 'media_storage_service.dart';
import 'storage_errors.dart';
import 'storage_models.dart';

/// Startup gate for reconciling interrupted media writes before normal use.
enum MediaRecoveryState {
  recoveryRequired,
  recovering,
  ready,
  degraded,
  blocked,
}

/// Outcome of one owner-scoped startup recovery pass.
class MediaRecoveryReport {
  const MediaRecoveryReport({
    required this.state,
    required this.examinedCandidates,
    required this.removedIncompleteWrites,
    required this.preservedCandidates,
    required this.failures,
  });

  final MediaRecoveryState state;
  final int examinedCandidates;
  final int removedIncompleteWrites;
  final int preservedCandidates;
  final List<MediaRecoveryFailure> failures;
}

class MediaRecoveryFailure {
  const MediaRecoveryFailure({
    required this.candidateId,
    required this.code,
  });

  final String candidateId;
  final MediaStorageErrorCode code;
}

/// Performs conservative startup reconciliation through the storage service.
///
/// Only candidates explicitly classified as incomplete writes are eligible
/// for staging cleanup. Unknown residue, blobs, temporary files, and metadata
/// mismatches are preserved for a future native/database-aware recovery pass.
class MediaRecoveryCoordinator {
  MediaRecoveryCoordinator(this._storage);

  final MediaStorageService _storage;

  MediaRecoveryState _state = MediaRecoveryState.recoveryRequired;
  Future<MediaRecoveryReport>? _inFlight;

  MediaRecoveryState get state => _state;

  /// Concurrent startup callers share one recovery pass.
  Future<MediaRecoveryReport> runStartupRecovery() {
    final current = _inFlight;
    if (current != null) return current;

    _state = MediaRecoveryState.recovering;
    final future = _recover();
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
  }

  Future<MediaRecoveryReport> _recover() async {
    final failures = <MediaRecoveryFailure>[];
    var examined = 0;
    var removed = 0;
    var preserved = 0;

    try {
      final info = await _storage.resolveStorageInfo();
      if (!info.rootAvailable) {
        _state = MediaRecoveryState.blocked;
        return MediaRecoveryReport(
          state: _state,
          examinedCandidates: 0,
          removedIncompleteWrites: 0,
          preservedCandidates: 0,
          failures: const [
            MediaRecoveryFailure(
              candidateId: 'storage-root',
              code: MediaStorageErrorCode.databaseUnavailable,
            ),
          ],
        );
      }

      final candidates = await _storage.listRecoveryCandidates();
      examined = candidates.length;

      for (final candidate in candidates) {
        if (candidate.kind != MediaRecoveryCandidateKind.incompleteWrite) {
          // Never infer that a path or blob is safe to delete from its name.
          preserved++;
          continue;
        }

        try {
          // For this candidate kind the port contract uses candidateId as the
          // opaque write handle. No filesystem path is accepted or constructed.
          await _storage.removeStaging(candidate.candidateId);
          removed++;
        } on MediaStorageException catch (error) {
          // A disappeared session is already reconciled; other errors remain
          // visible and keep startup degraded rather than claiming success.
          if (error.code == MediaStorageErrorCode.sessionNotFound) {
            removed++;
          } else {
            failures.add(MediaRecoveryFailure(
              candidateId: candidate.candidateId,
              code: error.code,
            ));
          }
        } catch (_) {
          failures.add(MediaRecoveryFailure(
            candidateId: candidate.candidateId,
            code: MediaStorageErrorCode.unknown,
          ));
        }
      }

      _state = failures.isNotEmpty || preserved > 0
          ? MediaRecoveryState.degraded
          : MediaRecoveryState.ready;
    } on MediaStorageException catch (error) {
      failures.add(MediaRecoveryFailure(
        candidateId: 'startup',
        code: error.code,
      ));
      _state = MediaRecoveryState.blocked;
    } catch (_) {
      failures.add(const MediaRecoveryFailure(
        candidateId: 'startup',
        code: MediaStorageErrorCode.unknown,
      ));
      _state = MediaRecoveryState.blocked;
    }

    return MediaRecoveryReport(
      state: _state,
      examinedCandidates: examined,
      removedIncompleteWrites: removed,
      preservedCandidates: preserved,
      failures: List.unmodifiable(failures),
    );
  }
}
