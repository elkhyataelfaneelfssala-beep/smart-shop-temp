import 'media_download_models.dart';
import 'media_download_service.dart';
import 'media_http_transport.dart';
import 'storage_models.dart';

/// Minimal metadata needed to decide whether an existing asset can be reused.
class MediaDownloadExistingAsset {
  const MediaDownloadExistingAsset({
    required this.sha256,
    required this.byteSize,
  });

  final String sha256;
  final int byteSize;

  @override
  String toString() => 'MediaDownloadExistingAsset(<metadata>)';
}

/// Injectable lookup. Return null when the owner-scoped asset does not exist.
typedef MediaDownloadAssetLookup = Future<MediaDownloadExistingAsset?> Function(
  String ownerId,
  String assetId,
);

/// Injectable single-item downloader. The cancellation token is shared with
/// the coordinator so cancellation can stop the active transfer as well.
typedef MediaDownloadItemOperation = Future<ResolvedMediaAsset> Function(
  MediaDownloadDescriptor descriptor, {
  MediaHttpCancellationToken? cancellationToken,
});

enum MediaDownloadSyncFailureReason {
  cancelled,
  expired,
  httpStatus,
  transport,
  integrityOrStorage,
  postPublish,
  lookupFailed,
  downloadFailed,
}

/// A safe failure record. It intentionally retains neither the descriptor nor
/// the thrown exception, so temporary source URLs cannot escape in results.
class MediaDownloadSyncItemFailure {
  const MediaDownloadSyncItemFailure({
    required this.assetId,
    required this.reason,
  });

  final String assetId;
  final MediaDownloadSyncFailureReason reason;

  @override
  String toString() =>
      'MediaDownloadSyncItemFailure(assetId: $assetId, reason: ${reason.name})';
}

/// Aggregate counters and safe identifiers only; no descriptor or URL is kept.
class MediaDownloadSyncResult {
  MediaDownloadSyncResult({
    required this.downloadedCount,
    required this.skippedCount,
    required List<MediaDownloadSyncItemFailure> failures,
    required this.cancelled,
  }) : failures = List<MediaDownloadSyncItemFailure>.unmodifiable(failures) {
    if (downloadedCount < 0 || skippedCount < 0) {
      throw ArgumentError('Media sync counters cannot be negative.');
    }
  }

  final int downloadedCount;
  final int skippedCount;
  final List<MediaDownloadSyncItemFailure> failures;
  final bool cancelled;

  int get failedCount => failures.length;

  @override
  String toString() =>
      'MediaDownloadSyncResult(downloaded: $downloadedCount, '
      'skipped: $skippedCount, failed: $failedCount, cancelled: $cancelled)';
}

/// Processes a prepared manifest sequentially. This class performs no network
/// request for a manifest; only the injected per-item operation may download.
class MediaDownloadSyncCoordinator {
  const MediaDownloadSyncCoordinator({
    required MediaDownloadAssetLookup findExisting,
    required MediaDownloadItemOperation downloadItem,
  })  : _findExisting = findExisting,
        _downloadItem = downloadItem;

  final MediaDownloadAssetLookup _findExisting;
  final MediaDownloadItemOperation _downloadItem;

  Future<MediaDownloadSyncResult> synchronize(
    List<MediaDownloadDescriptor> descriptors, {
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    final token = cancellationToken ?? MediaHttpCancellationToken();
    var downloaded = 0;
    var skipped = 0;
    final failures = <MediaDownloadSyncItemFailure>[];

    for (final descriptor in descriptors) {
      if (token.isCancelled) break;

      MediaDownloadExistingAsset? existing;
      try {
        existing = await _findExisting(
          descriptor.ownerScope,
          descriptor.assetId,
        );
      } catch (_) {
        if (token.isCancelled) break;
        failures.add(MediaDownloadSyncItemFailure(
          assetId: descriptor.assetId,
          reason: MediaDownloadSyncFailureReason.lookupFailed,
        ));
        continue;
      }

      if (token.isCancelled) break;

      if (existing != null &&
          existing.sha256.toLowerCase() == descriptor.sha256.toLowerCase() &&
          existing.byteSize == descriptor.expectedBytes) {
        skipped++;
        continue;
      }

      if (token.isCancelled) break;
      try {
        await _downloadItem(descriptor, cancellationToken: token);
        downloaded++;
      } catch (error) {
        failures.add(MediaDownloadSyncItemFailure(
          assetId: descriptor.assetId,
          reason: _classifyFailure(error, token),
        ));
      }
    }

    return MediaDownloadSyncResult(
      downloadedCount: downloaded,
      skippedCount: skipped,
      failures: failures,
      cancelled: token.isCancelled,
    );
  }

  static MediaDownloadSyncFailureReason _classifyFailure(
    Object error,
    MediaHttpCancellationToken token,
  ) {
    if (token.isCancelled) return MediaDownloadSyncFailureReason.cancelled;
    if (error is MediaDownloadException) {
      switch (error.failure) {
        case MediaDownloadFailure.cancelled:
          return MediaDownloadSyncFailureReason.cancelled;
        case MediaDownloadFailure.expired:
          return MediaDownloadSyncFailureReason.expired;
        case MediaDownloadFailure.httpStatus:
          return MediaDownloadSyncFailureReason.httpStatus;
        case MediaDownloadFailure.transport:
          return MediaDownloadSyncFailureReason.transport;
        case MediaDownloadFailure.integrityOrStorage:
          return MediaDownloadSyncFailureReason.integrityOrStorage;
        case MediaDownloadFailure.postPublish:
          return MediaDownloadSyncFailureReason.postPublish;
      }
    }
    return MediaDownloadSyncFailureReason.downloadFailed;
  }

  @override
  String toString() => 'MediaDownloadSyncCoordinator(<redacted>)';
}
