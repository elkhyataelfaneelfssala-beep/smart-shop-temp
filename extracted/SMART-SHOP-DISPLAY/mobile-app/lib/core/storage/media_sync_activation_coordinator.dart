import 'media_download_sync_service.dart';
import 'media_download_models.dart';
import 'media_http_transport.dart';
import 'media_storage_service.dart';
import 'storage_models.dart';

/// Injectable synchronization operation with the same inputs as the service.
typedef MediaSyncActivationSynchronizationOperation =
    Future<MediaDownloadSyncServiceResult> Function({
  MediaHttpCancellationToken? cancellationToken,
});

/// Injectable activation operation with the exact storage-service signature.
typedef MediaSyncActivationOperation = Future<MediaActivatedPlaylist> Function({
  required String ownerId,
  required String screenId,
  required String playlistId,
  required int revision,
  required String manifestSha256,
  required DateTime generatedAt,
  DateTime? expiresAt,
  required List<MediaPlaylistItem> items,
});

enum MediaSyncActivationStatus {
  activated,
  synchronizationNotCompleted,
  manifestOwnerScopeMismatch,
  activationFailed,
}

/// Retains the synchronization result and, when applicable, activation output
/// or the original activation exception.
class MediaSyncActivationCoordinatorResult {
  const MediaSyncActivationCoordinatorResult({
    required this.status,
    required this.synchronizationResult,
    this.activatedPlaylist,
    this.activationError,
  });

  final MediaSyncActivationStatus status;
  final MediaDownloadSyncServiceResult synchronizationResult;
  final MediaActivatedPlaylist? activatedPlaylist;
  final Object? activationError;

  @override
  String toString() =>
      'MediaSyncActivationCoordinatorResult(status: ${status.name}, '
      'activatedPlaylist: ${activatedPlaylist == null ? 'none' : '<metadata>'}, '
      'activationError: ${activationError == null ? 'none' : '<redacted>'})';
}

/// Runs media synchronization first, then activates exactly that manifest.
class MediaSyncActivationCoordinator {
  const MediaSyncActivationCoordinator({
    required MediaSyncActivationSynchronizationOperation synchronize,
    required MediaSyncActivationOperation activate,
  })  : _synchronize = synchronize,
        _activate = activate;

  final MediaSyncActivationSynchronizationOperation _synchronize;
  final MediaSyncActivationOperation _activate;

  Future<MediaSyncActivationCoordinatorResult> run({
    MediaHttpCancellationToken? cancellationToken,
  }) async {
    final synchronizationResult =
        await _synchronize(cancellationToken: cancellationToken);
    final manifest = synchronizationResult.manifest;

    if (synchronizationResult.status !=
            MediaDownloadSyncServiceStatus.completed ||
        manifest == null) {
      return MediaSyncActivationCoordinatorResult(
        status: MediaSyncActivationStatus.synchronizationNotCompleted,
        synchronizationResult: synchronizationResult,
      );
    }

    if (manifest.items.isEmpty) {
      return MediaSyncActivationCoordinatorResult(
        status: MediaSyncActivationStatus.manifestOwnerScopeMismatch,
        synchronizationResult: synchronizationResult,
      );
    }

    final ownerId = manifest.items.first.ownerScope;
    if (manifest.items.any((item) => item.ownerScope != ownerId)) {
      return MediaSyncActivationCoordinatorResult(
        status: MediaSyncActivationStatus.manifestOwnerScopeMismatch,
        synchronizationResult: synchronizationResult,
      );
    }

    final playlistItems = <MediaPlaylistItem>[
      for (var index = 0; index < manifest.items.length; index++)
        MediaPlaylistItem(
          assetId: manifest.items[index].assetId,
          position: index,
          isRequired: manifest.items[index].isRequired,
          durationOverrideMs: manifest.items[index].displayDurationMs,
        ),
    ];

    try {
      final activated = await _activate(
        ownerId: ownerId,
        screenId: manifest.screenId,
        playlistId: manifest.playlistId,
        revision: manifest.revision,
        manifestSha256: manifest.manifestSha256,
        generatedAt: manifest.generatedAt,
        expiresAt: manifest.expiresAt,
        items: playlistItems,
      );
      return MediaSyncActivationCoordinatorResult(
        status: MediaSyncActivationStatus.activated,
        synchronizationResult: synchronizationResult,
        activatedPlaylist: activated,
      );
    } catch (error) {
      return MediaSyncActivationCoordinatorResult(
        status: MediaSyncActivationStatus.activationFailed,
        synchronizationResult: synchronizationResult,
        activationError: error,
      );
    }
  }

  @override
  String toString() => 'MediaSyncActivationCoordinator(<redacted>)';
}
