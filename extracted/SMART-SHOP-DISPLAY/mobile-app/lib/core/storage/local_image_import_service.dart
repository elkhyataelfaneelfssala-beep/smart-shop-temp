import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image_picker/image_picker.dart';

import 'storage_models.dart';

typedef LocalImagePicker = Future<List<LocalImageFile>> Function();

typedef LocalImageStoreMediaStream = Future<void> Function({
  required MediaWriteRequest request,
  required Stream<Uint8List> stream,
  required MediaAssetDescriptor asset,
});

/// A picker-independent representation of a selected image.
class LocalImageFile {
  const LocalImageFile({
    required this.name,
    required this.byteSize,
    required this.openRead,
  });

  final String name;
  final int byteSize;
  final Stream<Uint8List> Function() openRead;
}

/// Imports local JPEG, PNG, and WebP images into the media cache.
class LocalImageImportService {
  LocalImageImportService({
    LocalImagePicker? pickImages,
    LocalImageStoreMediaStream? storeMediaStream,
    DateTime Function()? clock,
  })  : _pickImages = pickImages ?? _pickImagesFromGallery,
        _storeMediaStream = storeMediaStream,
        _clock = clock ?? DateTime.now;

  static const int maxImageBytes = 20 * 1024 * 1024;

  final LocalImagePicker _pickImages;
  final LocalImageStoreMediaStream? _storeMediaStream;
  final DateTime Function() _clock;

  static Future<List<LocalImageFile>> _pickImagesFromGallery() async {
    final selected = await ImagePicker().pickMultiImage();
    final files = <LocalImageFile>[];
    for (final file in selected) {
      files.add(
        LocalImageFile(
          name: file.name,
          byteSize: await file.length(),
          openRead: () => file.openRead().map(
                (chunk) => Uint8List.fromList(chunk),
              ),
        ),
      );
    }
    return files;
  }

  /// Returns imported asset IDs in selection order; cancellation stores none.
  Future<List<String>> importImages({required String ownerId}) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(ownerId)) {
      throw ArgumentError.value(ownerId, 'ownerId', 'Must be a safe identifier.');
    }

    final selected = await _pickImages();
    if (selected.isEmpty) return const <String>[];

    final store = _storeMediaStream;
    if (store == null) {
      throw StateError('A media storage callback must be provided.');
    }

    final importedAssetIds = <String>[];
    for (final file in selected) {
      if (file.byteSize <= 0 || file.byteSize > maxImageBytes) {
        throw const FormatException(
          'Selected image size is outside the supported range.',
        );
      }

      final inspected = await _inspectImage(file);
      final assetId = 'asset_${inspected.sha256.substring(0, 32)}';
      final createdAt = _clock().toUtc();
      final relativePath =
          'blobs/${inspected.sha256.substring(0, 2)}/'
          '${inspected.sha256}.${inspected.extension}';

      final request = MediaWriteRequest(
        ownerId: ownerId,
        assetId: assetId,
        expectedSha256: inspected.sha256,
        expectedBytes: inspected.byteSize,
        mimeType: inspected.mimeType,
        extension: inspected.extension,
      );
      final asset = MediaAssetDescriptor(
        assetId: assetId,
        ownerId: ownerId,
        sha256: inspected.sha256,
        mimeType: inspected.mimeType,
        extension: inspected.extension,
        byteSize: inspected.byteSize,
        relativePath: relativePath,
        state: MediaAssetState.verified,
        createdAt: createdAt,
      );

      await store(
        request: request,
        stream: file.openRead(),
        asset: asset,
      );
      importedAssetIds.add(assetId);
    }

    return List<String>.unmodifiable(importedAssetIds);
  }

  Future<_InspectedImage> _inspectImage(LocalImageFile file) async {
    final digestSink = _DigestSink();
    final digestInput = sha256.startChunkedConversion(digestSink);
    final prefix = <int>[];
    var byteSize = 0;

    await for (final chunk in file.openRead()) {
      if (chunk.isEmpty) continue;
      byteSize += chunk.length;
      if (byteSize > maxImageBytes || byteSize > file.byteSize) {
        throw const FormatException(
          'Selected image data exceeds its declared size.',
        );
      }
      if (prefix.length < 12) {
        prefix.addAll(chunk.take(12 - prefix.length));
      }
      digestInput.add(chunk);
    }
    digestInput.close();

    if (byteSize != file.byteSize || byteSize == 0) {
      throw const FormatException(
        'Selected image data does not match its declared size.',
      );
    }

    final format = _detectFormat(prefix);
    if (format == null) {
      throw const FormatException('Selected file is not a supported image.');
    }

    return _InspectedImage(
      sha256: digestSink.digest.toString(),
      byteSize: byteSize,
      mimeType: format.$1,
      extension: format.$2,
    );
  }

  (String, String)? _detectFormat(List<int> bytes) {
    const jpeg = <int>[0xff, 0xd8, 0xff];
    const png = <int>[
      0x89,
      0x50,
      0x4e,
      0x47,
      0x0d,
      0x0a,
      0x1a,
      0x0a,
    ];

    if (bytes.length >= jpeg.length &&
        bytes[0] == jpeg[0] &&
        bytes[1] == jpeg[1] &&
        bytes[2] == jpeg[2]) {
      return ('image/jpeg', 'jpg');
    }
    if (bytes.length >= png.length) {
      var matches = true;
      for (var index = 0; index < png.length; index++) {
        if (bytes[index] != png[index]) matches = false;
      }
      if (matches) return ('image/png', 'png');
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return ('image/webp', 'webp');
    }
    return null;
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? _digest;

  @override
  void add(Digest value) {
    _digest = value;
  }

  @override
  void close() {}

  Digest get digest {
    final value = _digest;
    if (value == null) throw StateError('SHA-256 digest was not produced.');
    return value;
  }
}

class _InspectedImage {
  const _InspectedImage({
    required this.sha256,
    required this.byteSize,
    required this.mimeType,
    required this.extension,
  });

  final String sha256;
  final int byteSize;
  final String mimeType;
  final String extension;
}
