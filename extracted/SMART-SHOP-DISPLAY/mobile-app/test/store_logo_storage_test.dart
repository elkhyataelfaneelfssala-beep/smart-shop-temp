import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../lib/core/display/store_logo_storage.dart';

void main() {
  late Directory temporaryDirectory;
  late StoreLogoStorage storage;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('store-logo-');
    storage = StoreLogoStorage(
      documentsDirectory: () async => temporaryDirectory,
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('saves cropped bytes in private documents subdirectory', () async {
    final bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2]);
    final path = await storage.saveCroppedLogo(bytes);
    final saved = File(path);

    expect(path, startsWith('${temporaryDirectory.path}${Platform.pathSeparator}store_logo'));
    expect(await saved.readAsBytes(), bytes);
    expect(path, endsWith('.png'));
  });

  test('deletes only a logo stored in its private directory', () async {
    final path = await storage.saveCroppedLogo(Uint8List.fromList([1, 2, 3]));
    await storage.deleteLogo(path);
    expect(await File(path).exists(), isFalse);
  });

  test('does not delete a file outside the logo directory', () async {
    final outside = File('${temporaryDirectory.path}${Platform.pathSeparator}keep.png');
    await outside.writeAsBytes([1]);
    await expectLater(storage.deleteLogo(outside.path), throwsFormatException);
    expect(await outside.exists(), isTrue);
  });

  test('rejects empty crop output', () async {
    await expectLater(
      storage.saveCroppedLogo(Uint8List(0)),
      throwsFormatException,
    );
  });
}
