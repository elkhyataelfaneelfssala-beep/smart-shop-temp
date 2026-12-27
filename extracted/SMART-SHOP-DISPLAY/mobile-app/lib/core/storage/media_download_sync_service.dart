import 'media_download_manifest_client.dart';
import 'media_download_models.dart';
import 'media_download_sync_coordinator.dart';
import 'media_http_transport.dart';

/// Injectable manifest fetch operation. The caller controls the network client.
typedef MediaManifestFetchOperation = Future<List<MediaDownloadDescriptor>>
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

/// Sanitized orchestration result. It retains only classified failures and the
/// coordinator's URL-safe aggregate result; it never retains thrown objects.
class MediaDownloadSyncServiceResult {
  const MediaDownloadSyncServiceResult._({
    required this.status,
    this.syncResult,
    this.fetchFailure,
  });

  final MediaDownloadSyncServiceStatus status;
  final MediaDownloadSyncResult? syncResult;
  final MediaManifestFetchFailure? fetchFailure;

  bool get isBusy => status == MediaDownloadSyncServiceStatus.busy;
  bool get isSuccess => status == MediaDownloadSyncServiceStatus.completed;

  @override
  String toString() =>
      'MediaDownloadSyncServiceResult(status: ${status.name}, '
      'fetchFailure: ${fetchFailure?.name ?? 'none'}, '
      'syncResult: ${syncResult == null ? 'none' : '<summary>'})';
}

/// Serializes manifest fetch + media synchronization as one operation.
///
/// A concurrent request is rejected immediately as [busy]; it never queues or
/// starts another manifest request. The same cancellation token is passed to
/// both injected operations. Temporary URLs, headers and original exceptions
/// are deliberately excluded from every returned result.
class MediaDownloadSyncService {
  MediaDownloadSyncService({
    required MediaManifestFetchOperation fetchManifest,
    required MediaManifestSynchronizationOperation synchronizeManifest,
  })  : _fetchManifest = fetchManifest,
        _synchronizeManifest = synchronizeManifest;

  final MediaManifestFetchOperation _fetchManifest;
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
    late final List<MediaDownloadDescriptor> descriptors;
    try {
      descriptors = await _fetchManifest(cancellationToken: token);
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
      return const MediaDownloadSyncServiceResult._(
        status: MediaDownloadSyncServiceStatus.cancelled,
      );
    }

    try {
      final result = await _synchronizeManifest(
        descriptors,
        cancellationToken: token,
      );
      return MediaDownloadSyncServiceResult._(
        status: result.cancelled
            ? MediaDownloadSyncServiceStatus.cancelled
            : MediaDownloadSyncServiceStatus.completed,
        syncResult: result,
      );
    } catch (_) {
      if (token.isCancelled) {
        return const MediaDownloadSyncServiceResult._(
          status: MediaDownloadSyncServiceStatus.cancelled,
        );
      }
      return const MediaDownloadSyncServiceResult._(
        status: MediaDownloadSyncServiceStatus.synchronizationFailed,
      );
    }
  }

  @override
  String toString() => 'MediaDownloadSyncService(<redacted>)';
}
