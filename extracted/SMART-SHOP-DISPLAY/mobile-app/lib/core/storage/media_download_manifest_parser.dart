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

  /// Parses the complete display manifest, including playlist identity and
  /// the digest of the original manifest payload.
  MediaDownloadManifest parseComplete(
    String manifestJson,
    String manifestSha256,
  ) {
    late final Object? decoded;
    try {
      decoded = jsonDecode(manifestJson);
    } on FormatException {
      throw const FormatException('Media manifest is not valid JSON.');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Media manifest must be a JSON object.');
    }

    const allowedKeys = {
      'screenId',
      'playlistId',
      'revision',
      'generatedAt',
      'expiresAt',
      'items',
    };
    if (decoded.keys.any((key) => !allowedKeys.contains(key))) {
      throw const FormatException('Media manifest contains an unknown field.');
    }

    final screenId = decoded['screenId'];
    final playlistId = decoded['playlistId'];
    final revision = decoded['revision'];
    final generatedAtValue = decoded['generatedAt'];
    final manifestExpiresAtValue = decoded['expiresAt'];
    final itemsValue = decoded['items'];

    if (screenId is! String ||
        playlistId is! String ||
        revision is! int ||
        generatedAtValue is! String ||
        (manifestExpiresAtValue != null &&
            manifestExpiresAtValue is! String) ||
        itemsValue is! List<dynamic>) {
      throw const FormatException(
        'Media manifest is missing a required field or has an invalid field type.',
      );
    }

    DateTime parseUtcTimestamp(String value, String fieldName) {
      if (!value.endsWith('Z')) {
        throw FormatException('Media manifest $fieldName must use UTC.');
      }
      late final DateTime parsed;
      try {
        parsed = DateTime.parse(value);
      } on FormatException {
        throw FormatException('Media manifest $fieldName is invalid.');
      }
      if (!parsed.isUtc) {
        throw FormatException('Media manifest $fieldName must use UTC.');
      }
      return parsed;
    }

    final generatedAt = parseUtcTimestamp(generatedAtValue, 'generatedAt');
    final manifestExpiresAt = manifestExpiresAtValue == null
        ? null
        : parseUtcTimestamp(manifestExpiresAtValue, 'expiresAt');

    if (itemsValue.isEmpty) {
      throw const FormatException('Media manifest must contain at least one item.');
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
      const allowedItemKeys = {
        'assetId',
        'ownerScope',
        'sourceUri',
        'expectedBytes',
        'sha256',
        'mimeType',
        'extension',
        'expiresAt',
        'durationMs',
        'isRequired',
        'displayDurationMs',
      };
      if (item.keys.any((key) => !allowedItemKeys.contains(key))) {
        throw const FormatException('Media manifest item contains an unknown field.');
      }

      final assetId = item['assetId'];
      final ownerScope = item['ownerScope'];
      final sourceUri = item['sourceUri'];
      final expectedBytes = item['expectedBytes'];
      final sha256 = item['sha256'];
      final mimeType = item['mimeType'];
      final extension = item['extension'];
      final expiresAtValue = item['expiresAt'];
      final durationMs = item['durationMs'];
      final isRequired = item['isRequired'];
      final displayDurationMs = item['displayDurationMs'];

      if (assetId is! String ||
          ownerScope is! String ||
          sourceUri is! String ||
          expectedBytes is! int ||
          sha256 is! String ||
          mimeType is! String ||
          extension is! String ||
          expiresAtValue is! String ||
          (durationMs != null && durationMs is! int) ||
          (isRequired != null && isRequired is! bool) ||
          (displayDurationMs != null && displayDurationMs is! int)) {
        throw const FormatException(
          'Media manifest item is missing a required field or has an invalid field type.',
        );
      }
      if (!RegExp(r'^[A-Za-z0-9_-]{1,160}$').hasMatch(assetId)) {
        throw const FormatException('Media manifest item assetId is invalid.');
      }
      if (!seenAssetIds.add(assetId)) {
        throw const FormatException('Media manifest contains a duplicate assetId.');
      }
      if (commonOwnerScope == null) {
        commonOwnerScope = ownerScope;
      } else if (commonOwnerScope != ownerScope) {
        throw const FormatException('Media manifest items must share one ownerScope.');
      }

      final expiresAt = parseUtcTimestamp(expiresAtValue, 'item expiresAt');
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
          isRequired: isRequired ?? true,
          displayDurationMs: displayDurationMs,
        ));
      } on ArgumentError {
        throw const FormatException('Media manifest item failed descriptor validation.');
      } on FormatException {
        throw const FormatException('Media manifest item contains an invalid source URI.');
      }
    }

    try {
      return MediaDownloadManifest(
        screenId: screenId,
        playlistId: playlistId,
        revision: revision,
        generatedAt: generatedAt,
        expiresAt: manifestExpiresAt,
        manifestSha256: manifestSha256,
        items: descriptors,
      );
    } on ArgumentError {
      throw const FormatException('Media manifest failed complete manifest validation.');
    }
  }


  /// Parses a complete manifest while preserving [parse]'s legacy behavior.
  MediaDownloadManifest parseComplete(
    String manifestJson, {
    required String manifestSha256,
  }) {
    late final Object? decoded;
    try {
      decoded = jsonDecode(manifestJson);
    } on FormatException {
      throw const FormatException('Media manifest is not valid JSON.');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Media manifest must be a JSON object.');
    }

    const allowedManifestKeys = {
      'screenId',
      'playlistId',
      'revision',
      'generatedAt',
      'expiresAt',
      'items',
    };
    if (decoded.keys.any((key) => !allowedManifestKeys.contains(key))) {
      throw const FormatException('Media manifest contains an unknown field.');
    }

    final screenId = decoded['screenId'];
    final playlistId = decoded['playlistId'];
    final revision = decoded['revision'];
    final generatedAtValue = decoded['generatedAt'];
    final expiresAtValue = decoded['expiresAt'];
    final itemsValue = decoded['items'];
    if (screenId is! String ||
        playlistId is! String ||
        revision is! int ||
        generatedAtValue is! String ||
        (expiresAtValue != null && expiresAtValue is! String) ||
        itemsValue is! List<dynamic>) {
      throw const FormatException(
        'Media manifest is missing a required field or has an invalid field type.',
      );
    }

    DateTime parseUtcTimestamp(String value, String field) {
      if (!value.endsWith('Z')) {
        throw FormatException('Media manifest $field must use UTC.');
      }
      try {
        final parsed = DateTime.parse(value);
        if (!parsed.isUtc) {
          throw FormatException('Media manifest $field must use UTC.');
        }
        return parsed;
      } on FormatException {
        throw FormatException('Media manifest $field is invalid.');
      }
    }

    final generatedAt = parseUtcTimestamp(generatedAtValue, 'generatedAt');
    final manifestExpiresAt = expiresAtValue == null
        ? null
        : parseUtcTimestamp(expiresAtValue as String, 'expiresAt');

    if (itemsValue.isEmpty) {
      throw const FormatException('Media manifest must contain at least one item.');
    }
    if (itemsValue.length > maximumItems) {
      throw const FormatException('Media manifest contains too many items.');
    }

    const allowedItemKeys = {
      'assetId',
      'ownerScope',
      'sourceUri',
      'expectedBytes',
      'sha256',
      'mimeType',
      'extension',
      'expiresAt',
      'durationMs',
      'isRequired',
      'displayDurationMs',
    };
    final now = (_clock ?? DateTime.now)().toUtc();
    final descriptors = <MediaDownloadDescriptor>[];

    for (final item in itemsValue) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Media manifest item must be an object.');
      }
      if (item.keys.any((key) => !allowedItemKeys.contains(key))) {
        throw const FormatException('Media manifest item contains an unknown field.');
      }

      final assetId = item['assetId'];
      final ownerScope = item['ownerScope'];
      final sourceUri = item['sourceUri'];
      final expectedBytes = item['expectedBytes'];
      final sha256 = item['sha256'];
      final mimeType = item['mimeType'];
      final extension = item['extension'];
      final itemExpiresAtValue = item['expiresAt'];
      final durationMs = item['durationMs'];
      final isRequired = item['isRequired'];
      final displayDurationMs = item['displayDurationMs'];

      if (assetId is! String ||
          ownerScope is! String ||
          sourceUri is! String ||
          expectedBytes is! int ||
          sha256 is! String ||
          mimeType is! String ||
          extension is! String ||
          itemExpiresAtValue is! String ||
          (durationMs != null && durationMs is! int) ||
          (isRequired != null && isRequired is! bool) ||
          (displayDurationMs != null && displayDurationMs is! int)) {
        throw const FormatException(
          'Media manifest item is missing a required field or has an invalid field type.',
        );
      }
      if (!RegExp(r'^[A-Za-z0-9_-]{1,160}
}
).hasMatch(assetId)) {
        throw const FormatException('Media manifest item assetId is invalid.');
      }

      final itemExpiresAt = parseUtcTimestamp(itemExpiresAtValue, 'item expiresAt');
      if (!now.isBefore(itemExpiresAt)) {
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
          expiresAt: itemExpiresAt,
          durationMs: durationMs as int?,
          isRequired: isRequired as bool? ?? true,
          displayDurationMs: displayDurationMs as int?,
        ));
      } on ArgumentError {
        throw const FormatException('Media manifest item failed descriptor validation.');
      } on FormatException {
        throw const FormatException('Media manifest item contains an invalid source URI.');
      }
    }

    try {
      return MediaDownloadManifest(
        screenId: screenId,
        playlistId: playlistId,
        revision: revision,
        generatedAt: generatedAt,
        expiresAt: manifestExpiresAt,
        manifestSha256: manifestSha256,
        items: descriptors,
      );
    } on ArgumentError {
      throw const FormatException('Media manifest failed complete manifest validation.');
    }
  }

  @override
  String toString() => 'MediaDownloadManifestParser(<redacted>)';
}
