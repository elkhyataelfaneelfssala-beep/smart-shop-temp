import '../storage/storage_errors.dart';
import '../storage/storage_models.dart';
import 'playback_plan.dart';

/// The outcome of loading an active playlist for visual playback.
enum ActivePlaylistPlaybackStatus {
  ready,
  noActivePlaylist,
  emptyPlaylist,
  noVisualItems,
}

/// A normalized playback plan and the common root of its local media files.
class ActivePlaylistPlaybackResult {
  const ActivePlaylistPlaybackResult({
    required this.status,
    required this.items,
    this.baseDirectory,
  });

  final ActivePlaylistPlaybackStatus status;
  final String? baseDirectory;
  final List<PlaybackPlanItem> items;
}

/// Loads an active playlist and converts its resolved files into a safe plan.
class ActivePlaylistPlaybackLoader {
  ActivePlaylistPlaybackLoader(this._fetchActivePlaylist);

  final Future<MediaActivePlaylist?> Function({
    required String ownerId,
    required String screenId,
  }) _fetchActivePlaylist;

  static const String _pathMarkerPrefix = '/media-cache/v1/owners/';

  Future<ActivePlaylistPlaybackResult> load({
    required String ownerId,
    required String screenId,
  }) async {
    final playlist = await _fetchActivePlaylist(
      ownerId: ownerId,
      screenId: screenId,
    );

    if (playlist == null) {
      return const ActivePlaylistPlaybackResult(
        status: ActivePlaylistPlaybackStatus.noActivePlaylist,
        items: [],
      );
    }

    if (playlist.items.isEmpty) {
      return const ActivePlaylistPlaybackResult(
        status: ActivePlaylistPlaybackStatus.emptyPlaylist,
        items: [],
      );
    }

    final visualItems = playlist.items.where(_isVisual).toList();
    if (visualItems.isEmpty) {
      return const ActivePlaylistPlaybackResult(
        status: ActivePlaylistPlaybackStatus.noVisualItems,
        items: [],
      );
    }

    String? commonBaseDirectory;
    final normalizedItems = <MediaResolvedPlaylistItem>[];

    for (final item in visualItems) {
      final normalized = _normalizeItemPath(
        item: item,
        ownerId: playlist.ownerId,
      );
      if (commonBaseDirectory == null) {
        commonBaseDirectory = normalized.baseDirectory;
      } else if (commonBaseDirectory != normalized.baseDirectory) {
        _throwInvalidPath();
      }

      normalizedItems.add(
        MediaResolvedPlaylistItem(
          assetId: item.assetId,
          position: item.position,
          isRequired: item.isRequired,
          mimeType: item.mimeType,
          filePath: normalized.relativePath,
          state: item.state,
          durationOverrideMs: item.durationOverrideMs,
        ),
      );
    }

    final plan = buildPlaybackPlan(normalizedItems);
    return ActivePlaylistPlaybackResult(
      status: ActivePlaylistPlaybackStatus.ready,
      baseDirectory: commonBaseDirectory,
      items: plan,
    );
  }

  static bool _isVisual(MediaResolvedPlaylistItem item) =>
      item.mimeType.startsWith('image/') ||
      item.mimeType.startsWith('video/');

  static _NormalizedPath _normalizeItemPath({
    required MediaResolvedPlaylistItem item,
    required String ownerId,
  }) {
    final filePath = item.filePath;
    final marker = '$_pathMarkerPrefix$ownerId/';
    final markerIndex = filePath.indexOf(marker);

    if (!filePath.startsWith('/') ||
        markerIndex < 0 ||
        filePath.lastIndexOf(marker) != markerIndex) {
      _throwInvalidPath();
    }

    final baseDirectory = filePath.substring(0, markerIndex);
    final relativePath = filePath.substring(markerIndex + 1);
    final segments = relativePath.split('/');

    if (baseDirectory.isEmpty ||
        relativePath.isEmpty ||
        !relativePath.startsWith('media-cache/v1/owners/') ||
        segments.any((segment) => segment == '..' || segment.isEmpty)) {
      _throwInvalidPath();
    }

    return _NormalizedPath(
      baseDirectory: baseDirectory,
      relativePath: relativePath,
    );
  }

  static Never _throwInvalidPath() {
    throw const MediaStorageException(
      code: MediaStorageErrorCode.protocolViolation,
      message: 'Active playlist contains an invalid media path.',
    );
  }
}

class _NormalizedPath {
  const _NormalizedPath({
    required this.baseDirectory,
    required this.relativePath,
  });

  final String baseDirectory;
  final String relativePath;
}
