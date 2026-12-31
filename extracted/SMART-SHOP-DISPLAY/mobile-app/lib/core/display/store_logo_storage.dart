import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

/// Persists only cropped logo bytes in the app-private documents directory.
class StoreLogoStorage {
  StoreLogoStorage({Future<Directory> Function()? documentsDirectory})
      : _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectory;

  /// Decodes gallery bytes and re-encodes them as a canonical PNG before crop.
  /// This normalizes source formats and prevents decoder-specific channel data
  /// from being passed through the crop widget.
  Future<Uint8List> normalizeImage(Uint8List bytes) async {
    if (bytes.isEmpty) throw const FormatException('Empty logo image');
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      try {
        final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null || png.lengthInBytes == 0) {
          throw const FormatException('Unable to normalize logo image');
        }
        return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<Uint8List> readLogo(String path) async {
    final documents = await _documentsDirectory();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}store_logo',
    );
    final normalizedDirectory = directory.absolute.path;
    final file = File(path).absolute;
    if (!file.path.startsWith(
      '$normalizedDirectory${Platform.pathSeparator}',
    )) {
      throw const FormatException('Logo path is outside app storage');
    }
    final bytes = await file.readAsBytes();
    return normalizeImage(bytes);
  }

  Future<String> saveCroppedLogo(Uint8List bytes) async {
    if (bytes.isEmpty) throw const FormatException('Empty logo image');
    final normalizedBytes = await normalizeImage(bytes);
    final documents = await _documentsDirectory();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}store_logo',
    );
    await directory.create(recursive: true);
    final extension = _imageExtension(normalizedBytes);
    final fileName = 'logo_${DateTime.now().microsecondsSinceEpoch}.$extension';
    final destination = File(
      '${directory.path}${Platform.pathSeparator}$fileName',
    );
    final temporary = File('${destination.path}.pending');
    try {
      await temporary.writeAsBytes(normalizedBytes, flush: true);
      await temporary.rename(destination.path);
      return destination.path;
    } catch (_) {
      if (await temporary.exists()) await temporary.delete();
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }

  String _imageExtension(Uint8List bytes) {
    const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= pngSignature.length &&
        List.generate(pngSignature.length, (index) => bytes[index])
            .asMap()
            .entries
            .every((entry) => entry.value == pngSignature[entry.key])) {
      return 'png';
    }
    if (bytes.length >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 &&
        bytes[2] == 0xff) {
      return 'jpg';
    }
    throw const FormatException('Unsupported cropped logo format');
  }

  Future<void> deleteLogo(String? path) async {
    if (path == null || path.trim().isEmpty) return;
    final documents = await _documentsDirectory();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}store_logo',
    );
    final normalizedDirectory = directory.absolute.path;
    final file = File(path).absolute;
    if (!file.path.startsWith(
      '$normalizedDirectory${Platform.pathSeparator}',
    )) {
      throw const FormatException('Logo path is outside app storage');
    }
    if (await file.exists()) await file.delete();
  }
}
