import 'package:flutter_test/flutter_test.dart';

import '../lib/core/display/active_playlist_playback_loader.dart';
import '../lib/core/display/playback_plan.dart';
import '../lib/core/storage/storage_errors.dart';
import '../lib/core/storage/storage_models.dart';

const _ownerId = 'owner-a';
const _screenId = 'screen-a';
const _root = '/data/user/0/app/files';

MediaActivePlaylist _playlist(
  List<MediaResolvedPlaylistItem> items, {
  String ownerId = _ownerId,
}) {
  final now = DateTime.utc(2026, 12, 28);
  return MediaActivePlaylist(
    ownerId: ownerId,
    screenId: _screenId,
    playlistId: 'playlist-a',
    revision: 1,
    manifestSha256: List.filled(64, 'a').join(),
    state: 'ACTIVE',
    generatedAt: now,
    createdAt: now,
    activatedAt: now,
    items: items,
  );
}

MediaResolvedPlaylistItem _item({
  required String assetId,
  required int position,
  required String mimeType,
  required String filePath,
  int? durationOverrideMs,
}) {
  return MediaResolvedPlaylistItem(
    assetId: assetId,
    position: position,
    isRequired: true,
    mimeType: mimeType,
    filePath: filePath,
    state: MediaAssetState.verified,
    durationOverrideMs: durationOverrideMs,
  );
}

ActivePlaylistPlaybackLoader _loader(MediaActivePlaylist? playlist) =>
    ActivePlaylistPlaybackLoader(
      ({required ownerId, required screenId}) async => playlist,
    );

void main() {
  group('ActivePlaylistPlaybackLoader', () {
    test('returns noActivePlaylist when fetch returns null', () async {
      final result = await _loader(null).load(
        ownerId: _ownerId,
        screenId: _screenId,
      );

      expect(result.status, ActivePlaylistPlaybackStatus.noActivePlaylist);
      expect(result.baseDirectory, isNull);
      expect(result.items, isEmpty);
    });

    test('returns emptyPlaylist for an active playlist without items', () async {
      final result = await _loader(_playlist([])).load(
        ownerId: _ownerId,
        screenId: _screenId,
      );

      expect(result.status, ActivePlaylistPlaybackStatus.emptyPlaylist);
      expect(result.items, isEmpty);
    });

    test('returns noVisualItems for audio-only playlists', () async {
      final playlist = _playlist([
        _item(
          assetId: 'audio-a',
          position: 0,
          mimeType: 'audio/mpeg',
          filePath: 'unused-audio-path',
        ),
      ]);

      final result = await _loader(playlist).load(
        ownerId: _ownerId,
        screenId: _screenId,
      );

      expect(result.status, ActivePlaylistPlaybackStatus.noVisualItems);
      expect(result.baseDirectory, isNull);
      expect(result.items, isEmpty);
    });

    test('normalizes image and video paths and preserves order', () async {
      final playlist = _playlist([
        _item(
          assetId: 'image-a',
          position: 0,
          mimeType: 'image/jpeg',
          filePath:
              '$_root/media-cache/v1/owners/$_ownerId/blobs/aa/image.jpg',
        ),
        _item(
          assetId: 'video-a',
          position: 1,
          mimeType: 'video/mp4',
          filePath:
              '$_root/media-cache/v1/owners/$_ownerId/blobs/bb/video.mp4',
          durationOverrideMs: 42000,
        ),
      ]);

      final result = await _loader(playlist).load(
        ownerId: _ownerId,
        screenId: _screenId,
      );

      expect(result.status, ActivePlaylistPlaybackStatus.ready);
      expect(result.baseDirectory, _root);
      expect(
        result.items.map((item) => item.filePath).toList(),
        [
          'media-cache/v1/owners/$_ownerId/blobs/aa/image.jpg',
          'media-cache/v1/owners/$_ownerId/blobs/bb/video.mp4',
        ],
      );
      expect(
        result.items.map((item) => item.position).toList(),
        [0, 1],
      );
      expect(result.items[0].mediaType, PlaybackMediaType.image);
      expect(result.items[0].durationMs, 10000);
      expect(result.items[1].mediaType, PlaybackMediaType.video);
      expect(result.items[1].durationMs, 42000);
    });

    test('rejects different absolute roots', () async {
      final playlist = _playlist([
        _item(
          assetId: 'image-a',
          position: 0,
          mimeType: 'image/png',
          filePath:
              '$_root/media-cache/v1/owners/$_ownerId/blobs/aa/image.png',
        ),
        _item(
          assetId: 'image-b',
          position: 1,
          mimeType: 'image/png',
          filePath:
              '/other/root/media-cache/v1/owners/$_ownerId/blobs/bb/image.png',
        ),
      ]);

      await _expectProtocolViolation(playlist);
    });

    test('rejects an owner id in the path that differs from the playlist',
        () async {
      final playlist = _playlist([
        _item(
          assetId: 'image-a',
          position: 0,
          mimeType: 'image/jpeg',
          filePath:
              '$_root/media-cache/v1/owners/other-owner/blobs/aa/image.jpg',
        ),
      ]);

      await _expectProtocolViolation(playlist);
    });

    test('rejects paths without the required marker', () async {
      final playlist = _playlist([
        _item(
          assetId: 'image-a',
          position: 0,
          mimeType: 'image/jpeg',
          filePath: '$_root/cache/image.jpg',
        ),
      ]);

      await _expectProtocolViolation(playlist);
    });

    test('rejects parent traversal segments', () async {
      final playlist = _playlist([
        _item(
          assetId: 'image-a',
          position: 0,
          mimeType: 'image/jpeg',
          filePath:
              '$_root/media-cache/v1/owners/$_ownerId/../outside/image.jpg',
        ),
      ]);

      await _expectProtocolViolation(playlist);
    });

    test('rethrows the exact fetch error without wrapping it', () async {
      final error = StateError('fetch failed');
      final loader = ActivePlaylistPlaybackLoader(
        ({required ownerId, required screenId}) async => throw error,
      );

      await expectLater(
        loader.load(ownerId: _ownerId, screenId: _screenId),
        throwsA(same(error)),
      );
    });
  });
}

Future<void> _expectProtocolViolation(MediaActivePlaylist playlist) async {
  final loader = _loader(playlist);

  await expectLater(
    loader.load(ownerId: _ownerId, screenId: _screenId),
    throwsA(
      isA<MediaStorageException>()
          .having((error) => error.code, 'code',
              MediaStorageErrorCode.protocolViolation)
          .having((error) => error.message, 'message',
              'Active playlist contains an invalid media path.'),
    ),
  );
}
