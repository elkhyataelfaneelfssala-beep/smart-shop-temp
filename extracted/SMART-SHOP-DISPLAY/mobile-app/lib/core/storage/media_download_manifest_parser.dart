import 'dart:convert';

import 'media_download_models.dart';

/// Parses version 1 media manifests into validated download descriptors.
///
/// The parser performs no network access and never includes a source URL or
/// query parameter in an error message or string representation.
class MediaDownloadManifestParser {
  const MediaDownloadManifestParser({DateTime Function()? clock})
      : _clock = clock;

  final DateTime Function()? _clock;

  static const int supportedVersion = 1;
  static const int maximumItems = 100;

  List<MediaDownloadDescriptor> parse(String manifestJson) {
    late final Object? decoded;
    try {
      decoded = jsonDecode(manifestJson);
    } on FormatException {
      throw const FormatException('Media manifest is not valid JSON.');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Media manifest must be a JSON object.');
    }

    final version = decoded['version'];
    if (version is! int || version != supportedVersion) {
      throw const FormatException('Unsupported media manifest version.');
    }

    final generatedAtValue = decoded['generatedAt'];
    if (generatedAtValue is! String) {
      throw const FormatException('Media manifest generatedAt must be a UTC timestamp.');
    }

    if (!generatedAtValue.endsWith('Z')) {
      throw const FormatException('Media manifest generatedAt must use UTC.');
    }

    late final DateTime generatedAt;
    try {
      generatedAt = DateTime.parse(generatedAtValue);
    } on FormatException {
      throw const FormatException('Media manifest generatedAt is invalid.');
    }
    if (!generatedAt.isUtc) {
      throw const FormatException('Media manifest generatedAt must use UTC.');
    }

    final itemsValue = decoded['items'];
    if (itemsValue is! List<dynamic>) {
      throw const FormatException('Media manifest items must be a list.');
    }
    if (itemsValue.length > maximumItems) {
      throw const FormatException('Media manifest contains too many items.');
    }

    final now = (_clock ?? DateTime.now)().toUtc();
    final seenAssetIds = <String>{};
    String? commonOwnerScope;
    final descriptors = <MediaDownloadDescriptor>[];

    for (final item in itemsValue) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Media manifest item must be an object.');
      }

      // Read only the descriptor's established field names. Unknown manifest
      // keys are intentionally ignored for forward-compatible extensions.
      final assetId = item['assetId'];
      final ownerScope = item['ownerScope'];
      final sourceUri = item['sourceUri'];
      final expectedBytes = item['expectedBytes'];
      final sha256 = item['sha256'];
      final mimeType = item['mimeType'];
      final extension = item['extension'];
      final expiresAtValue = item['expiresAt'];
      final durationMs = item['durationMs'];

      if (assetId is! String ||
          ownerScope is! String ||
          sourceUri is! String ||
          expectedBytes is! int ||
          sha256 is! String ||
          mimeType is! String ||
          extension is! String ||
          expiresAtValue is! String ||
          (durationMs != null && durationMs is! int)) {
        throw const FormatException('Media manifest item is missing a required field or has an invalid field type.');
      }

      if (!seenAssetIds.add(assetId)) {
        throw const FormatException('Media manifest contains a duplicate assetId.');
      }
      if (commonOwnerScope == null) {
        commonOwnerScope = ownerScope;
      } else if (commonOwnerScope != ownerScope) {
        throw const FormatException('Media manifest items must share one ownerScope.');
      }

      if (!expiresAtValue.endsWith('Z')) {
        throw const FormatException('Media manifest item expiresAt must use UTC.');
      }

      late final DateTime expiresAt;
      try {
        expiresAt = DateTime.parse(expiresAtValue);
      } on FormatException {
        throw const FormatException('Media manifest item expiresAt is invalid.');
      }
      if (!expiresAt.isUtc) {
        throw const FormatException('Media manifest item expiresAt must use UTC.');
      }
      if (!now.isBefore(expiresAt)) {
        throw const FormatException('Media manifest contains an expired item.');
      }

      try {
        descriptors.add(MediaDownloadDescriptor(
          sourceUri: Uri.parse(sourceUri),
          assetId: assetId,
          ownerScope: ownerScope,
          expectedBytes: expectedBytes,
          sha256: sha256,
          mimeType: mimeType,
          extension: extension,
          expiresAt: expiresAt,
          durationMs: durationMs,
        ));
      } on ArgumentError {
        // Descriptor validation owns URL scheme, size, digest, MIME,
        // extension, and duration policy. Do not leak its input values.
        throw const FormatException('Media manifest item failed descriptor validation.');
      } on FormatException {
        throw const FormatException('Media manifest item contains an invalid source URI.');
      }
    }

    return List<MediaDownloadDescriptor>.unmodifiable(descriptors);
  }

  @override
  String toString() => 'MediaDownloadManifestParser(<redacted>)';
}
