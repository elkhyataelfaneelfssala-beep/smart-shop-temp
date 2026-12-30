/// Ephemeral metadata for one media download.
///
/// This model is intentionally separate from [MediaAssetDescriptor]:
/// [sourceUri] is a short-lived transport detail and must never be copied into
/// a persistent asset, playlist, or cache record.
class MediaDownloadDescriptor {
  MediaDownloadDescriptor({
    required this.sourceUri,
    required this.assetId,
    required this.ownerScope,
    required this.expectedBytes,
    required this.sha256,
    required this.mimeType,
    required this.extension,
    required this.expiresAt,
    this.durationMs,
    this.isRequired = true,
    this.displayDurationMs,
  }) {
    if (sourceUri.scheme.toLowerCase() != 'https' ||
        !sourceUri.hasAuthority ||
        sourceUri.host.isEmpty ||
        sourceUri.authority.contains('@')) {
      throw ArgumentError('Download source must be an HTTPS URL without embedded user information.');
    }
    if (assetId.trim().isEmpty || ownerScope.trim().isEmpty) {
      throw ArgumentError('Asset identifier and owner scope are required.');
    }
    if (expectedBytes <= 0 || expectedBytes > maxDownloadBytes) {
      throw ArgumentError('Expected download size is outside the supported range.');
    }
    if (!RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256)) {
      throw ArgumentError('Download SHA-256 must contain exactly 64 hexadecimal characters.');
    }

    final allowedExtensions = supportedFormats[mimeType];
    if (allowedExtensions == null) {
      throw ArgumentError('Unsupported download MIME type.');
    }
    if (!allowedExtensions.contains(extension.toLowerCase())) {
      throw ArgumentError('Download extension does not match its MIME type.');
    }

    if (mimeType == 'video/mp4') {
      if (durationMs == null ||
          durationMs! <= 0 ||
          durationMs! > maxVideoDurationMs) {
        throw ArgumentError('Video duration is outside the supported range.');
      }
    } else if (durationMs != null) {
      throw ArgumentError('Duration is only valid for video downloads.');
    }

    if (displayDurationMs != null &&
        (displayDurationMs! < minDisplayDurationMs ||
            displayDurationMs! > maxDisplayDurationMs)) {
      throw ArgumentError('Display duration is outside the supported range.');
    }
  }

  static const int maxDownloadBytes = 100 * 1024 * 1024;
  static const int maxVideoDurationMs = 55000;
  static const int minDisplayDurationMs = 1000;
  static const int maxDisplayDurationMs = 60000;

  /// Exactly the six MIME types approved by the media manifest.
  /// WebM is intentionally excluded.
  static const Map<String, Set<String>> supportedFormats = {
    'image/jpeg': {'jpg', 'jpeg'},
    'image/png': {'png'},
    'image/webp': {'webp'},
    'video/mp4': {'mp4'},
    'audio/mpeg': {'mp3'},
    'audio/mp4': {'m4a'},
  };

  /// Temporary HTTPS source. Never persist this value in a durable model.
  final Uri sourceUri;

  final String assetId;

  /// Opaque owner namespace; callers must not infer or parse its contents.
  final String ownerScope;

  final int expectedBytes;
  final String sha256;
  final String mimeType;
  final String extension;
  final int? durationMs;
  final DateTime expiresAt;
  final bool isRequired;
  final int? displayDurationMs;

  /// Deliberately excludes the source URI, including its query parameters.
  @override
  String toString() => 'MediaDownloadDescriptor(<redacted>)';
}

/// Immutable, validated metadata for one complete media manifest.
class MediaDownloadManifest {
  MediaDownloadManifest({
    required this.screenId,
    required this.playlistId,
    required this.revision,
    required this.generatedAt,
    this.expiresAt,
    required this.manifestSha256,
    required List<MediaDownloadDescriptor> items,
  }) : items = List<MediaDownloadDescriptor>.unmodifiable(items) {
    if (screenId.trim().isEmpty || playlistId.trim().isEmpty) {
      throw ArgumentError('Screen and playlist identifiers are required.');
    }
    if (revision <= 0) {
      throw ArgumentError('Manifest revision must be positive.');
    }
    if (expiresAt != null && !expiresAt!.isAfter(generatedAt)) {
      throw ArgumentError('Manifest expiry must be later than generatedAt.');
    }
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(manifestSha256)) {
      throw ArgumentError('Manifest SHA-256 must contain 64 lowercase hexadecimal characters.');
    }
    if (this.items.isEmpty || this.items.length > maxItems) {
      throw ArgumentError('Manifest must contain between 1 and 100 items.');
    }

    final assetIds = <String>{};
    String? commonOwnerScope;
    for (final item in this.items) {
      if (!assetIds.add(item.assetId)) {
        throw ArgumentError('Manifest contains a duplicate asset identifier.');
      }
      commonOwnerScope ??= item.ownerScope;
      if (item.ownerScope != commonOwnerScope) {
        throw ArgumentError('All manifest items must have the same owner scope.');
      }
    }
  }

  static const int maxItems = 100;

  final String screenId;
  final String playlistId;
  final int revision;
  final DateTime generatedAt;
  final DateTime? expiresAt;
  final String manifestSha256;
  final List<MediaDownloadDescriptor> items;
}
