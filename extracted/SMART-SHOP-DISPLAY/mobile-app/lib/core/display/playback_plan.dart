import '../storage/storage_models.dart';

/// The visual media kinds supported by the display playback plan.
enum PlaybackMediaType {
  image,
  video,
}

/// One visual item ready for local playback.
class PlaybackPlanItem {
  const PlaybackPlanItem({
    required this.assetId,
    required this.position,
    required this.mediaType,
    required this.filePath,
    required this.durationMs,
  });

  final String assetId;
  final int position;
  final PlaybackMediaType mediaType;
  final String filePath;

  /// A null video duration means playback continues until the video ends.
  final int? durationMs;
}

/// Builds visual playback items in the exact order supplied by the playlist.
///
/// Audio assets are intentionally omitted. An unknown MIME type is rejected
/// without including the local file path in the error.
List<PlaybackPlanItem> buildPlaybackPlan(
  Iterable<MediaResolvedPlaylistItem> items,
) {
  final plan = <PlaybackPlanItem>[];

  for (final item in items) {
    late final PlaybackMediaType mediaType;
    late final int? durationMs;

    switch (item.mimeType) {
      case 'image/jpeg':
      case 'image/png':
      case 'image/webp':
        mediaType = PlaybackMediaType.image;
        durationMs = item.durationOverrideMs ?? 10000;
      case 'video/mp4':
      case 'video/webm':
        mediaType = PlaybackMediaType.video;
        durationMs = item.durationOverrideMs;
      case 'audio/mpeg':
      case 'audio/mp4':
        continue;
      default:
        throw UnsupportedError(
          'Unsupported display MIME type: ${item.mimeType}.',
        );
    }

    plan.add(
      PlaybackPlanItem(
        assetId: item.assetId,
        position: item.position,
        mediaType: mediaType,
        filePath: item.filePath,
        durationMs: durationMs,
      ),
    );
  }

  return List<PlaybackPlanItem>.unmodifiable(plan);
}
