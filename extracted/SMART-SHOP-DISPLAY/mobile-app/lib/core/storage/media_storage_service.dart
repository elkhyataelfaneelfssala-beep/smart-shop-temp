import 'dart:typed_data';

import 'media_storage_port.dart';
import 'storage_errors.dart';
import 'storage_models.dart';

/// Coordinates validated media writes through a [MediaStoragePort].
///
/// Integrity hashing, durable writes, and atomic publication remain the
/// responsibility of the concrete storage adapter.
class MediaStorageService {
  const MediaStorageService(this._port);

  final MediaStoragePort _port;

  Future<MediaStorageInfo> resolveStorageInfo() =>
      _port.resolveStorageInfo();

  /// Maximum payload passed to one native append operation.
  static const int maxStreamAppendChunkBytes = 256 * 1024;

  /// Streams bytes into the existing staged-write protocol.
  ///
  /// Incoming events may be larger than the native append limit; they are
  /// split without buffering the complete payload. A failed stream or write
  /// triggers best-effort staging cleanup while preserving the original error.
  Future<void> storeMediaStream({
    required MediaWriteRequest request,
    required Stream<Uint8List> stream,
    required MediaAssetDescriptor asset,
  }) async {
    _validateAssetMatchesRequest(request, asset);
    if (request.expectedBytes > MediaAssetDescriptor.maxMediaBytes ||
        request.expectedBytes <= 0) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.invalidMetadata,
        message: 'Media byte size is outside the supported range.',
      );
    }

    String? handle;
    try {
      handle = await _port.beginWrite(request);
      var offset = 0;

      await for (final incoming in stream) {
        var sourceOffset = 0;
        while (sourceOffset < incoming.length) {
          final remainingDeclared = request.expectedBytes - offset;
          final remainingMaximum = MediaAssetDescriptor.maxMediaBytes - offset;
          if (remainingDeclared <= 0 || remainingMaximum <= 0) {
            throw const MediaStorageException(
              code: MediaStorageErrorCode.invalidMetadata,
              message: 'Media payload exceeds its declared byte size.',
            );
          }

          final appendLength = [
            maxStreamAppendChunkBytes,
            incoming.length - sourceOffset,
            remainingDeclared,
            remainingMaximum,
          ].reduce((left, right) => left < right ? left : right);
          if (appendLength <= 0) {
            throw const MediaStorageException(
              code: MediaStorageErrorCode.invalidMetadata,
              message: 'Media payload exceeds its declared byte size.',
            );
          }

          final chunk = Uint8List.sublistView(
            incoming,
            sourceOffset,
            sourceOffset + appendLength,
          );
          await _port.appendChunk(handle, chunk, offset: offset);
          sourceOffset += appendLength;
          offset += appendLength;

          if (sourceOffset < incoming.length &&
              offset >= request.expectedBytes) {
            throw const MediaStorageException(
              code: MediaStorageErrorCode.invalidMetadata,
              message: 'Media payload exceeds its declared byte size.',
            );
          }
        }
      }

      if (offset != request.expectedBytes) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.invalidMetadata,
          message: 'Media payload does not match its declared byte size.',
        );
      }

      final verified = await _port.verifyWrite(handle);
      final isVideo = request.mimeType == 'video/mp4' ||
          request.mimeType == 'video/webm';
      final isImage = request.mimeType == 'image/jpeg' ||
          request.mimeType == 'image/png' ||
          request.mimeType == 'image/webp';
      final durationMatches = isVideo
          ? verified.durationMs != null &&
              asset.durationMs != null &&
              verified.durationMs! > 0 &&
              asset.durationMs! > 0 &&
              verified.durationMs! <= MediaAssetDescriptor.maxVideoDurationMs &&
              asset.durationMs! <= MediaAssetDescriptor.maxVideoDurationMs &&
              (verified.durationMs! - asset.durationMs!).abs() <= 1000
          : isImage
              ? verified.durationMs == null && asset.durationMs == null
              : verified.durationMs == asset.durationMs;
      if (verified.sha256.toLowerCase() !=
              request.expectedSha256.toLowerCase() ||
          verified.byteSize != request.expectedBytes ||
          verified.mimeType != request.mimeType ||
          verified.sha256.toLowerCase() != asset.sha256.toLowerCase() ||
          verified.byteSize != asset.byteSize ||
          verified.mimeType != asset.mimeType ||
          !durationMatches) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.integrityCheckFailed,
          message: 'Verified media does not match the requested asset metadata.',
        );
      }

      await _port.commitAsset(handle, asset);
      handle = null;
    } catch (_) {
      if (handle != null) {
        try {
          await _port.removeStaging(handle);
        } catch (_) {
          // Preserve the original stream, write, verification, or commit error.
        }
      }
      rethrow;
    }
  }

  /// Writes chunks in order, verifies the staged payload, then commits it.
  ///
  /// The descriptor must match the request and be in the verified state.
  /// A failed operation triggers best-effort staging cleanup while preserving
  /// the original error.
  Future<void> storeMedia({
    required MediaWriteRequest request,
    required Iterable<Uint8List> chunks,
    required MediaAssetDescriptor asset,
  }) async {
    _validateAssetMatchesRequest(request, asset);

    String? handle;
    try {
      handle = await _port.beginWrite(request);
      var offset = 0;
      for (final chunk in chunks) {
        if (chunk.isEmpty) continue;
        if (chunk.length > request.expectedBytes - offset) {
          throw const MediaStorageException(
            code: MediaStorageErrorCode.invalidMetadata,
            message: 'Media payload exceeds its declared byte size.',
          );
        }
        await _port.appendChunk(handle, chunk, offset: offset);
        offset += chunk.length;
      }

      if (offset != request.expectedBytes) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.invalidMetadata,
          message: 'Media payload does not match its declared byte size.',
        );
      }

      final verified = await _port.verifyWrite(handle);
      final isVideo = request.mimeType == 'video/mp4' ||
          request.mimeType == 'video/webm';
      final isImage = request.mimeType == 'image/jpeg' ||
          request.mimeType == 'image/png' ||
          request.mimeType == 'image/webp';
      final durationMatches = isVideo
          ? verified.durationMs != null &&
              asset.durationMs != null &&
              verified.durationMs! > 0 &&
              asset.durationMs! > 0 &&
              verified.durationMs! <= MediaAssetDescriptor.maxVideoDurationMs &&
              asset.durationMs! <= MediaAssetDescriptor.maxVideoDurationMs &&
              (verified.durationMs! - asset.durationMs!).abs() <= 1000
          : isImage
              ? verified.durationMs == null && asset.durationMs == null
              : verified.durationMs == asset.durationMs;
      if (verified.sha256.toLowerCase() !=
              request.expectedSha256.toLowerCase() ||
          verified.byteSize != request.expectedBytes ||
          verified.mimeType != request.mimeType ||
          verified.sha256.toLowerCase() != asset.sha256.toLowerCase() ||
          verified.byteSize != asset.byteSize ||
          verified.mimeType != asset.mimeType ||
          !durationMatches) {
        throw const MediaStorageException(
          code: MediaStorageErrorCode.integrityCheckFailed,
          message: 'Verified media does not match the requested asset metadata.',
        );
      }

      await _port.commitAsset(handle, asset);
      handle = null;
    } catch (_) {
      if (handle != null) {
        try {
          await _port.removeStaging(handle);
        } catch (_) {
          // Preserve the original write, verification, or commit failure.
        }
      }
      rethrow;
    }
  }

  Future<List<MediaAssetDescriptor>> listAssets(String ownerId) =>
      _port.listAssets(ownerId);

  Future<ResolvedMediaAsset> resolveAsset(String ownerId, String assetId) =>
      _port.resolveAsset(ownerId, assetId);

  Future<MediaActivePlaylist?> getActivePlaylist({
    required String ownerId,
    required String screenId,
  }) {
    if (ownerId.trim().isEmpty) {
      throw ArgumentError.value(ownerId, 'ownerId', 'Must not be empty.');
    }
    if (screenId.trim().isEmpty) {
      throw ArgumentError.value(screenId, 'screenId', 'Must not be empty.');
    }
    return _port.getActivePlaylist(ownerId: ownerId, screenId: screenId);
  }

  Future<void> deactivateActivePlaylist({
    required String ownerId,
    required String screenId,
  }) {
    if (ownerId.trim().isEmpty) {
      throw ArgumentError.value(ownerId, 'ownerId', 'Must not be empty.');
    }
    if (screenId.trim().isEmpty) {
      throw ArgumentError.value(screenId, 'screenId', 'Must not be empty.');
    }
    return _port.deactivateActivePlaylist(ownerId: ownerId, screenId: screenId);
  }

  Future<MediaReadHandle> openAsset(String ownerId, String assetId) =>
      _port.openAsset(ownerId, assetId);

  Future<void> closeAsset(String readHandle) =>
      _port.closeAsset(readHandle);

  Future<MediaAssetDescriptor?> getAssetInfo(String assetId) =>
      _port.getAssetInfo(assetId);

  Future<MediaAssetDeletionResult> deleteInactiveAsset(
    String ownerId,
    String assetId,
  ) =>
      _port.deleteInactiveAsset(ownerId, assetId);

  Future<MediaRecoveryRunReport> runRecovery({
    required int minimumOrphanBlobAgeMillis,
  }) {
    if (minimumOrphanBlobAgeMillis < 0) {
      throw ArgumentError.value(
        minimumOrphanBlobAgeMillis,
        'minimumOrphanBlobAgeMillis',
        'Must not be negative.',
      );
    }
    return _port.runRecovery(
      minimumOrphanBlobAgeMillis: minimumOrphanBlobAgeMillis,
    );
  }

  Future<MediaActivatedPlaylist> createAndActivatePlaylist({
    required String ownerId,
    required String screenId,
    required String playlistId,
    required int revision,
    required String manifestSha256,
    required DateTime generatedAt,
    DateTime? expiresAt,
    required List<MediaPlaylistItem> items,
  }) {
    if (ownerId.trim().isEmpty) {
      throw ArgumentError.value(ownerId, 'ownerId', 'Must not be empty.');
    }
    if (screenId.trim().isEmpty) {
      throw ArgumentError.value(screenId, 'screenId', 'Must not be empty.');
    }
    if (playlistId.trim().isEmpty) {
      throw ArgumentError.value(playlistId, 'playlistId', 'Must not be empty.');
    }
    if (revision <= 0) {
      throw ArgumentError.value(revision, 'revision', 'Must be positive.');
    }
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(manifestSha256)) {
      throw ArgumentError.value(
        manifestSha256,
        'manifestSha256',
        'Must be a 64-character hexadecimal SHA-256 digest.',
      );
    }
    if (expiresAt != null && !expiresAt.isAfter(generatedAt)) {
      throw ArgumentError.value(
        expiresAt,
        'expiresAt',
        'Must be later than generatedAt.',
      );
    }
    if (items.isEmpty || items.length > 100) {
      throw ArgumentError.value(
        items.length,
        'items',
        'Must contain 1 to 100 items.',
      );
    }

    final assetIds = <String>{};
    final positions = <int>{};
    for (final item in items) {
      if (!assetIds.add(item.assetId)) {
        throw ArgumentError.value(
          item.assetId,
          'items.assetId',
          'Must not be duplicated.',
        );
      }
      if (item.position < 0) {
        throw ArgumentError.value(
          item.position,
          'items.position',
          'Must not be negative.',
        );
      }
      if (!positions.add(item.position)) {
        throw ArgumentError.value(
          item.position,
          'items.position',
          'Must not be duplicated.',
        );
      }
      final duration = item.durationOverrideMs;
      if (duration != null && duration <= 0) {
        throw ArgumentError.value(
          duration,
          'items.durationOverrideMs',
          'Must be positive when supplied.',
        );
      }
    }

    return _port.createAndActivatePlaylist(
      ownerId: ownerId,
      screenId: screenId,
      playlistId: playlistId,
      revision: revision,
      manifestSha256: manifestSha256,
      generatedAt: generatedAt,
      expiresAt: expiresAt,
      items: items,
    );
  }

  Future<void> removeStaging(String writeHandle) =>
      _port.removeStaging(writeHandle);

  void _validateAssetMatchesRequest(
    MediaWriteRequest request,
    MediaAssetDescriptor asset,
  ) {
    if (asset.ownerId != request.ownerId ||
        asset.assetId != request.assetId ||
        asset.sha256.toLowerCase() != request.expectedSha256.toLowerCase() ||
        asset.byteSize != request.expectedBytes ||
        asset.mimeType != request.mimeType ||
        asset.extension.toLowerCase() != request.extension.toLowerCase() ||
        asset.state != MediaAssetState.verified) {
      throw const MediaStorageException(
        code: MediaStorageErrorCode.invalidMetadata,
        message: 'Asset descriptor does not match the verified write request.',
      );
    }
  }
}
