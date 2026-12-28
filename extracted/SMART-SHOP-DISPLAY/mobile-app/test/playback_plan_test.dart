import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/display/playback_plan.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';

MediaResolvedPlaylistItem _item({
  required String assetId,
  required int position,
  required String mimeType,
  int? durationOverrideMs,
  String filePath = '/private/media/file',
}) {
  return MediaResolvedPlaylistItem(
    assetId: assetId,
    position: position,
    isRequired: true,
    durationOverrideMs: durationOverrideMs,
    mimeType: mimeType,
    filePath: filePath,
    state: MediaAssetState.verified,
  );
}

class _UnsupportedMimeItem implements MediaResolvedPlaylistItem {
  @override
  final String assetId = 'unsupported-asset';

  @override
  final int position = 0;

  @override
  final bool isRequired = true;

  @override
  final int? durationOverrideMs;

  @override
  final String mimeType = 'application/octet-stream';

  @override
  final String filePath = '/private/secret/path';

  @override
  final MediaAssetState state = MediaAssetState.verified;

  _UnsupportedMimeItem() : durationOverrideMs = null;
}

void main() {
  group('buildPlaybackPlan', () {
    test('uses an explicit duration for an image', () {
      final plan = buildPlaybackPlan([
        _item(
          assetId: 'image-1',
          position: 0,
          mimeType: 'image/jpeg',
          durationOverrideMs: 4500,
        ),
      ]);

      expect(plan, hasLength(1));
      expect(plan.single.mediaType, PlaybackMediaType.image);
      expect(plan.single.durationMs, 4500);
      expect(plan.single.assetId, 'image-1');
    });

    test('defaults an image without a duration to 10000 ms', () {
      final plan = buildPlaybackPlan([
        _item(assetId: 'image-1', position: 0, mimeType: 'image/png'),
      ]);

      expect(plan.single.durationMs, 10000);
    });

    test('leaves a video duration null when no override is supplied', () {
      final plan = buildPlaybackPlan([
        _item(assetId: 'video-1', position: 0, mimeType: 'video/mp4'),
      ]);

      expect(plan.single.mediaType, PlaybackMediaType.video);
      expect(plan.single.durationMs, isNull);
    });

    test('uses an explicit duration for a video', () {
      final plan = buildPlaybackPlan([
        _item(
          assetId: 'video-1',
          position: 0,
          mimeType: 'video/webm',
          durationOverrideMs: 12000,
        ),
      ]);

      expect(plan.single.mediaType, PlaybackMediaType.video);
      expect(plan.single.durationMs, 12000);
    });

    test('skips audio assets without failing', () {
      final plan = buildPlaybackPlan([
        _item(assetId: 'audio-1', position: 0, mimeType: 'audio/mpeg'),
        _item(assetId: 'audio-2', position: 1, mimeType: 'audio/mp4'),
        _item(assetId: 'image-1', position: 2, mimeType: 'image/webp'),
      ]);

      expect(plan, hasLength(1));
      expect(plan.single.assetId, 'image-1');
    });

    test('returns an empty plan when every item is audio', () {
      final plan = buildPlaybackPlan([
        _item(assetId: 'audio-1', position: 0, mimeType: 'audio/mpeg'),
        _item(assetId: 'audio-2', position: 1, mimeType: 'audio/mp4'),
      ]);

      expect(plan, isEmpty);
    });

    test('rejects an unsupported MIME type without exposing its file path', () {
      try {
        buildPlaybackPlan([_UnsupportedMimeItem()]);
        fail('Expected an UnsupportedError.');
      } on UnsupportedError catch (error) {
        expect(error.message, contains('application/octet-stream'));
        expect(error.message, isNot(contains('/private/secret/path')));
      }
    });

    test('preserves the supplied item order without sorting positions', () {
      final plan = buildPlaybackPlan([
        _item(assetId: 'third', position: 2, mimeType: 'image/jpeg'),
        _item(assetId: 'first', position: 0, mimeType: 'video/mp4'),
        _item(assetId: 'second', position: 1, mimeType: 'image/png'),
      ]);

      expect(
        plan.map((item) => item.assetId).toList(),
        ['third', 'first', 'second'],
      );
      expect(
        plan.map((item) => item.position).toList(),
        [2, 0, 1],
      );
    });

    test('returns an empty plan for an empty playlist', () {
      expect(buildPlaybackPlan(const <MediaResolvedPlaylistItem>[]), isEmpty);
    });
  });
}
