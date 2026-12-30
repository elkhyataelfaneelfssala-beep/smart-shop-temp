import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Stores product images inside the application's private documents directory.
class ProductImageStorage {
  ProductImageStorage({Future<Directory> Function()? documentsDirectory})
      : _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectory;

  Future<String> saveImage(Uint8List bytes) async {
    if (bytes.isEmpty) throw const FormatException('Empty product image');
    final extension = _imageExtension(bytes);
    final documents = await _documentsDirectory();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}product_images',
    );
    await directory.create(recursive: true);
    final fileName = 'product_${DateTime.now().microsecondsSinceEpoch}.$extension';
    final destination = File(
      '${directory.path}${Platform.pathSeparator}$fileName',
    );
    final temporary = File('${destination.path}.pending');
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(destination.path);
      return destination.path;
    } catch (_) {
      if (await temporary.exists()) await temporary.delete();
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }

  String _imageExtension(Uint8List bytes) {
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length >= png.length &&
        List.generate(png.length, (index) => bytes[index])
            .asMap()
            .entries
            .every((entry) => entry.value == png[entry.key])) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
      return 'webp';
    }
    throw const FormatException('Unsupported product image');
  }

  Future<void> deleteImage(String? path) async {
    if (path == null || path.trim().isEmpty) return;
    final documents = await _documentsDirectory();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}product_images',
    );
    final normalizedDirectory = directory.absolute.path;
    final file = File(path).absolute;
    if (!file.path.startsWith(
      '$normalizedDirectory${Platform.pathSeparator}',
    )) {
      throw const FormatException('Product image is outside app storage');
    }
    if (await file.exists()) await file.delete();
  }
}
