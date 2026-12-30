import 'dart:typed_data';

import 'storage_models.dart';

/// Platform-neutral contract implemented by native Android and iOS adapters.
///
/// Implementations must use app-private storage, owner-scoped metadata,
/// safe relative paths, verified writes, and atomic publication. Opaque
/// handles are used instead of exposing absolute filesystem paths.
abstract interface class MediaStoragePort {
  /// Returns capacity and availability for the app-private media root.
  Future<MediaStorageInfo> resolveStorageInfo();

  /// Creates a staged write and returns an opaque write handle.
  Future<String> beginWrite(MediaWriteRequest request);

  /// Appends a chunk at [offset]. Implementations must reject unexpected
  /// offsets and writes that exceed the declared byte count.
  Future<void> appendChunk(
    String writeHandle,
    Uint8List bytes, {
    required int offset,
  });

  /// Verifies size, MIME/signature, and SHA-256 before publication.
  Future<VerifiedMediaWrite> verifyWrite(String writeHandle);

  /// Atomically publishes a verified staged payload and registers metadata.
  /// The supplied descriptor must match the verified write result.
  Future<void> commitAsset(
    String writeHandle,
    MediaAssetDescriptor asset,
  );

  /// Lists metadata for one owner only; never returns another owner's assets.
  Future<List<MediaAssetDescriptor>> listAssets(String ownerId);

  /// Resolves one owner-scoped asset and its existing local file path.
  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId);

  /// Opens a registered, verified asset and returns an opaque read handle.
  Future<MediaReadHandle> openAsset(String ownerId, String assetId);

  /// Releases a previously acquired opaque read lease; repeated close is safe.
  Future<void> closeAsset(String readHandle);

  /// Returns metadata for an asset, or null when it is not registered.
  Future<MediaAssetDescriptor?> getAssetInfo(String assetId);

  /// Deletes only an inactive asset that is not referenced by a protected
  /// playlist, write session, or active playback lease.
  Future<MediaAssetDeletionResult> deleteInactiveAsset(
    String ownerId,
    String assetId,
  );

  /// Runs the native recovery workflow using the minimum orphan-blob age.
  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  });

  /// Reads the persisted active playlist and resolves each item to a local file.
  Future<MediaActivePlaylist?> getActivePlaylist({
    required String ownerId,
    required String screenId,
  });

  /// Retires the current active playlist, leaving no active playlist for the screen.
  Future<void> deactivateActivePlaylist({
    required String ownerId,
    required String screenId,
  });

  /// Atomically creates and activates an owner-scoped display playlist.
  Future<MediaActivatedPlaylist> createAndActivatePlaylist({
    required String ownerId,
    required String screenId,
    required String playlistId,
    required int revision,
    required String manifestSha256,
    required DateTime generatedAt,
    DateTime? expiresAt,
    required List<MediaPlaylistItem> items,
  });

  /// Removes an abandoned staging entry after recovery has classified it.
  Future<void> removeStaging(String writeHandle);
}
