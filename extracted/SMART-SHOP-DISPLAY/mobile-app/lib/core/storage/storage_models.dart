import 'dart:typed_data';

/// Lifecycle states shared by the mobile media cache contract.
enum MediaAssetState {
  staged,
  downloading,
  verified,
  active,
  expired,
  error,
}

enum MediaRecoveryCandidateKind {
  stagingFile,
  temporaryFile,
  orphanedBlob,
  incompleteWrite,
  metadataMismatch,
}

/// A snapshot of the app-private storage capacity.
class MediaStorageInfo {
  MediaStorageInfo({
    required this.rootAvailable,
    required this.totalBytes,
    required this.usedBytes,
    required this.availableBytes,
  }) {
    if (totalBytes < 0 || usedBytes < 0 || availableBytes < 0) {
      throw ArgumentError('Storage byte counts cannot be negative.');
    }
    if (usedBytes > totalBytes ||
        availableBytes > totalBytes - usedBytes) {
      throw ArgumentError('Storage byte counts exceed total capacity.');
    }
  }

  final bool rootAvailable;
  final int totalBytes;
  final int usedBytes;
  final int availableBytes;
}

/// Metadata for a media asset. Payload bytes remain outside SQLite.
class MediaAssetDescriptor {
  MediaAssetDescriptor({
    required this.assetId,
    required this.ownerId,
    required this.sha256,
    required this.mimeType,
    required this.extension,
    required this.byteSize,
    required this.relativePath,
    required this.state,
    required this.createdAt,
    this.expiresAt,
    this.durationMs,
    this.widthPx,
    this.heightPx,
    this.verifiedAt,
    this.lastAccessedAt,
  }) {
    if (assetId.trim().isEmpty || ownerId.trim().isEmpty) {
      throw ArgumentError('Asset and owner identifiers are required.');
    }
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256)) {
      throw ArgumentError('sha256 must contain exactly 64 hexadecimal characters.');
    }
    if (byteSize <= 0 || byteSize > maxMediaBytes) {
      throw ArgumentError('Media byte size is outside the supported range.');
    }
    if (!isSupportedMimeType(mimeType)) {
      throw ArgumentError('Unsupported media MIME type.');
    }
    if (!isSupportedExtension(extension)) {
      throw ArgumentError('Unsupported media extension.');
    }
    if (!_isSafeRelativePath(relativePath)) {
      throw ArgumentError('Media path must be a safe relative path.');
    }
    if (durationMs != null &&
        (durationMs! < 0 ||
            (mimeType.startsWith('video/') && durationMs! > maxVideoDurationMs))) {
      throw ArgumentError('Media duration is outside the supported range.');
    }
    if ((widthPx == null) != (heightPx == null) ||
        (widthPx != null && (widthPx! <= 0 || heightPx! <= 0))) {
      throw ArgumentError('Media dimensions must be supplied together as positive values.');
    }
    if (expiresAt != null && !expiresAt!.isAfter(createdAt)) {
      throw ArgumentError('Expiry must be later than creation time.');
    }
  }

  static const int maxMediaBytes = 100 * 1024 * 1024;
  static const int maxVideoDurationMs = 55000;

  /// Unified MIME/extension pairs; extensions omit the leading dot in Dart metadata.
  static const Map<String, Set<String>> supportedFormats = {
    'image/jpeg': {'jpg', 'jpeg'},
    'image/png': {'png'},
    'image/webp': {'webp'},
    'video/mp4': {'mp4'},
    'audio/mpeg': {'mp3'},
    'audio/mp4': {'m4a'},
    'video/webm': {'webm'},
  };

  static bool isSupportedMimeType(String value) =>
      supportedFormats.containsKey(value);

  static bool isSupportedExtension(String value) =>
      supportedFormats.values.any((extensions) => extensions.contains(value.toLowerCase()));

  static bool _isSafeRelativePath(String value) {
    final windowsSeparator = String.fromCharCode(92);
    if (value.isEmpty ||
        value.startsWith('/') ||
        value.startsWith(windowsSeparator)) {
      return false;
    }
    if (value.contains(windowsSeparator) || value.contains(':')) return false;
    final segments = value.split('/');
    return segments.every(
      (segment) => segment.isNotEmpty && segment != '.' && segment != '..',
    );
  }

  final String assetId;
  final String ownerId;
  final String sha256;
  final String mimeType;
  final String extension;
  final int byteSize;

  /// Opaque, owner-scoped relative path; never an absolute device path.
  final String relativePath;

  final MediaAssetState state;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final int? durationMs;
  final int? widthPx;
  final int? heightPx;
  final DateTime? verifiedAt;
  final DateTime? lastAccessedAt;
}

/// Result of deleting an asset and reconciling its underlying blob file.
class MediaAssetDeletionResult {
  const MediaAssetDeletionResult({
    required this.assetDeleted,
    required this.blobDeleted,
    required this.blobStillReferenced,
    required this.fileDeleted,
    required this.filePendingRecovery,
  });

  final bool assetDeleted;
  final bool blobDeleted;
  final bool blobStillReferenced;
  final bool fileDeleted;
  final bool filePendingRecovery;
}

/// Resolved asset metadata plus its verified existing local file path.
class ResolvedMediaAsset {
  const ResolvedMediaAsset({required this.asset, required this.filePath});

  final MediaAssetDescriptor asset;
  final String filePath;
}

/// Parameters required to begin an app-private staged write.
class MediaWriteRequest {
  MediaWriteRequest({
    required this.ownerId,
    required this.assetId,
    required this.expectedSha256,
    required this.expectedBytes,
    required this.mimeType,
    required this.extension,
  }) {
    if (ownerId.trim().isEmpty || assetId.trim().isEmpty) {
      throw ArgumentError('Owner and asset identifiers are required.');
    }
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expectedSha256)) {
      throw ArgumentError('Expected SHA-256 is invalid.');
    }
    if (expectedBytes <= 0 ||
        expectedBytes > MediaAssetDescriptor.maxMediaBytes) {
      throw ArgumentError('Expected byte size is outside the supported range.');
    }
    if (!MediaAssetDescriptor.isSupportedMimeType(mimeType) ||
        !MediaAssetDescriptor.isSupportedExtension(extension)) {
      throw ArgumentError('Unsupported media type.');
    }
  }

  final String ownerId;
  final String assetId;
  final String expectedSha256;
  final int expectedBytes;
  final String mimeType;
  final String extension;
}

/// Result returned only after the staged payload has been verified.
class VerifiedMediaWrite {
  const VerifiedMediaWrite({
    required this.sha256,
    required this.byteSize,
    required this.mimeType,
    this.durationMs,
  });

  final String sha256;
  final int byteSize;
  final String mimeType;
  final int? durationMs;
}

/// Opaque handle to a readable asset; does not expose an absolute path.
class MediaReadHandle {
  const MediaReadHandle({
    required this.handle,
    required this.byteSize,
    required this.mimeType,
  });

  final String handle;
  final int byteSize;
  final String mimeType;
}

/// Filesystem item that requires startup reconciliation.
class MediaRecoveryCandidate {
  const MediaRecoveryCandidate({
    required this.candidateId,
    required this.kind,
    required this.relativePath,
    this.assetId,
  });

  final String candidateId;
  final MediaRecoveryCandidateKind kind;
  final String relativePath;
  final String? assetId;
}

/// A chunk type alias keeps the port signature explicit and typed.
typedef MediaBytes = Uint8List;
