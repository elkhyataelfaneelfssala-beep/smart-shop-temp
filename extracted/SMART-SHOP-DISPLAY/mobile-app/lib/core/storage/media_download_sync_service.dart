import 'media_download_manifest_client.dart';
import 'media_download_models.dart';
import 'media_download_sync_coordinator.dart';
import 'media_http_transport.dart';

/// Injectable complete-manifest fetch operation. The caller controls the client.
typedef MediaManifestFetchCompleteOperation = Future<MediaDownloadManifest>
    Function({MediaHttpCancellationToken? cancellationToken});

/// Injectable synchronization operation. The caller controls storage/downloads.
typedef MediaManifestSynchronizationOperation = Future<MediaDownloadSyncResult>
    Function(
  List<MediaDownloadDescriptor> descriptors, {
  MediaHttpCancellationToken? cancellationToken,
});

enum MediaDownloadSyncServiceStatus {
  completed,
  busy,
  manifestFetchFailed,
  synchronizationFailed,
  cancelled,
}

/// Sanitized orchestration result. It retains the validated manifest and the
/// coordinator's URL-safe aggregate result; it never retains thrown objects.
class MediaDownloadSyncServiceResult {
  const MediaDownloadSyncServiceResult._({
    required this.status,
    this.syncResult,
    this.fetchFailure,
    this.manifest,
  });

  final MediaDownloadSyncServiceStatus status;
  final MediaDownloadSyncResult? syncResult;
  final MediaManifestFetchFailure? fetchFailure;
  final MediaDownloadManifest? manifest;

  bool get isBusy => status == MediaDownloadSyncServiceStatus.busy;
  bool get isSuccess => status == MediaDownloadSyncServiceStatus.completed;

  @override
  String toString() =>
      'MediaDownloadSyncServiceResult(status: ${status.name}, '
      'fetchFailure: ${fetchFailure?.name ?? 'none'}, '
      'manifest: ${manifest == null ? 'none' : '<metadata>'}, '
      'syncResult: ${syncResult == null ? 'none' : '<summary>'})';
}

/// Serializes complete-manifest fetch + media synchronization as one operation.
///
/// A concurrent request is rejected immediately as [busy]; it never queues or
/// starts another manifest request. The same cancellation token is passed to
/// both injected operations. Temporary URLs, headers and original exceptions
/// are deliberately excluded from every returned result.
class MediaDownloadSyncService {
  MediaDownloadSyncService({
    required MediaManifestFetchCompleteOperation fetchComplete,
    required MediaManifestSynchronizationOperation synchronizeManifest,
  })  : _fetchComplete = fetchComplete,
        _synchronizeManifest = synchronizeManifest;

  final MediaManifestFetchCompleteOperation _fetchComplete;
  final MediaManifestSynchronizationOperation _synchronizeManifest;

  bool _isRunning = false;

  bool get isRunning => _isRunning;

  Future<MediaDownloadSyncServiceResult> synchronize({
    MediaHttpCancellationToken? cancellationToken,
  }) {
    if (_isRunning) {
      return Future<MediaDownloadSyncServiceResult>.value(
        const MediaDownloadSyncServiceResult._(
          status: MediaDownloadSyncServiceStatus.busy,
        ),
      );
    }

    _isRunning = true;
    return _run(cancellationToken ?? MediaHttpCancellationToken()).whenComplete(
      () => _isRunning = false,
    );
  }

  Future<MediaDownloadSyncServiceResult> _run(
    MediaHttpCancellationToken token,
  ) async {
    late final MediaDownloadManifest manifest;
    try {
      manifest = await _fetchComplete(cancellationToken: token);
    } on MediaManifestFetchException catch (error) {
      if (token.isCancelled ||
          error.failure == MediaManifestFetchFailure.cancelled) {
        return const MediaDownloadSyncServiceResult._(
          status: MediaDownloadSyncServiceStatus.cancelled,
        );
      }
      return MediaDownloadSyncServiceResult._(
        status: MediaDownloadSyncServiceStatus.manifestFetchFailed,
        fetchFailure: error.failure,
      );
    } catch (_) {
      if (token.isCancelled) {
        return const MediaDownloadSyncServiceResult._(
          status: MediaDownloadSyncServiceStatus.cancelled,
        );
      }
      // The client normally sanitizes failures. Keep this boundary safe even
      // when an injected fetch implementation throws an arbitrary exception.
      return const MediaDownloadSyncServiceResult._(
        status: MediaDownloadSyncServiceStatus.manifestFetchFailed,
        fetchFailure: MediaManifestFetchFailure.transport,
      );
    }

    if (token.isCancelled) {
      return MediaDownloadSyncServiceResult._(
        status: MediaDownloadSyncServiceStatus.cancelled,
        manifest: manifest,
      );
    }

    try {
      final result = await _synchronizeManifest(
        manifest.items,
        cancellationToken: token,
      );
      final status = result.cancelled
          ? MediaDownloadSyncServiceStatus.cancelled
          : result.failedCount == 0
              ? MediaDownloadSyncServiceStatus.completed
              : MediaDownloadSyncServiceStatus.synchronizationFailed;
      return MediaDownloadSyncServiceResult._(
        status: status,
        syncResult: result,
        manifest: manifest,
      );
    } catch (_) {
      if (token.isCancelled) {
        return MediaDownloadSyncServiceResult._(
          status: MediaDownloadSyncServiceStatus.cancelled,
          manifest: manifest,
        );
      }
      return MediaDownloadSyncServiceResult._(
        status: MediaDownloadSyncServiceStatus.synchronizationFailed,
        manifest: manifest,
      );
    }
  }

  @override
  String toString() => 'MediaDownloadSyncService(<redacted>)';
}
