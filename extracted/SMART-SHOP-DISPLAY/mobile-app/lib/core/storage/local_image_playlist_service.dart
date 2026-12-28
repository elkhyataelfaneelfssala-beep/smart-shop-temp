import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'storage_models.dart';

typedef LocalImageImport = Future<List<String>> Function({
  required String ownerId,
});

typedef LocalImagePlaylistActivation = Future<MediaActivatedPlaylist> Function({
  required String ownerId,
  required String screenId,
  required String playlistId,
  required int revision,
  required String manifestSha256,
  required DateTime generatedAt,
  DateTime? expiresAt,
  required List<MediaPlaylistItem> items,
});

/// Imports local images and atomically creates and activates their playlist.
class LocalImagePlaylistService {
  LocalImagePlaylistService({
    required LocalImageImport importImages,
    required LocalImagePlaylistActivation createAndActivatePlaylist,
    DateTime Function()? clock,
  })  : _importImages = importImages,
        _createAndActivatePlaylist = createAndActivatePlaylist,
        _clock = clock ?? DateTime.now;

  final LocalImageImport _importImages;
  final LocalImagePlaylistActivation _createAndActivatePlaylist;
  final DateTime Function() _clock;

  /// Imports once, removes duplicate asset IDs, then creates and activates once.
  ///
  /// Returns null when the picker is cancelled or no images are imported.
  Future<MediaActivatedPlaylist?> importAndActivate({
    required String ownerId,
    required String screenId,
  }) async {
    final importedAssetIds = await _importImages(ownerId: ownerId);
    if (importedAssetIds.isEmpty) return null;

    final uniqueAssetIds = <String>[];
    final seenAssetIds = <String>{};
    for (final assetId in importedAssetIds) {
      if (seenAssetIds.add(assetId)) uniqueAssetIds.add(assetId);
    }

    if (uniqueAssetIds.length > 100) {
      throw StateError(
        'A playlist can contain no more than 100 unique images.',
      );
    }

    final canonicalManifest = <String>[
      ownerId,
      screenId,
      ...uniqueAssetIds,
    ].join('\n');
    final manifestSha256 =
        sha256.convert(utf8.encode(canonicalManifest)).toString();
    final playlistId = 'local_${manifestSha256.substring(0, 24)}';
    final generatedAt = _clock().toUtc();
    final revision =
        generatedAt.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;

    final items = <MediaPlaylistItem>[
      for (var position = 0; position < uniqueAssetIds.length; position++)
        MediaPlaylistItem(
          assetId: uniqueAssetIds[position],
          position: position,
          isRequired: true,
          durationOverrideMs: null,
        ),
    ];

    return _createAndActivatePlaylist(
      ownerId: ownerId,
      screenId: screenId,
      playlistId: playlistId,
      revision: revision,
      manifestSha256: manifestSha256,
      generatedAt: generatedAt,
      expiresAt: null,
      items: items,
    );
  }
}
