import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Persists only cropped logo bytes in the app-private documents directory.
class StoreLogoStorage {
  StoreLogoStorage({Future<Directory> Function()? documentsDirectory})
      : _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectory;

  Future<String> saveCroppedLogo(Uint8List bytes) async {
    if (bytes.isEmpty) throw const FormatException('Empty logo image');
    final documents = await _documentsDirectory();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}store_logo',
    );
    await directory.create(recursive: true);
    final extension = _imageExtension(bytes);
    final fileName = 'logo_${DateTime.now().microsecondsSinceEpoch}.$extension';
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
