import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../lib/core/storage/product_image_storage.dart';

void main() {
  late Directory temporaryDirectory;
  late ProductImageStorage storage;

  const png = <int>[
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
    0x89, 0x00, 0x00, 0x00, 0x0b, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9c, 0x63, 0x60, 0x00, 0x02, 0x00,
    0x00, 0x05, 0x00, 0x01, 0xa5, 0xf6, 0x45, 0x40,
    0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44,
    0xae, 0x42, 0x60, 0x82,
  ];

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp('product-images-');
    storage = ProductImageStorage(documentsDirectory: () async => temporaryDirectory);
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('copies each image into private documents storage and keeps it readable', () async {
    final paths = <String>[];
    for (var index = 0; index < 4; index++) {
      paths.add(await storage.saveImage(Uint8List.fromList(png)));
    }

    expect(paths, hasLength(4));
    for (final path in paths) {
      expect(path, startsWith('${temporaryDirectory.path}${Platform.pathSeparator}product_images'));
      expect(await File(path).readAsBytes(), Uint8List.fromList(png));
    }

    // A fresh storage instance represents a recreated application process.
    final recreatedStorage = ProductImageStorage(
      documentsDirectory: () async => temporaryDirectory,
    );
    for (final path in paths) {
      expect(await File(path).exists(), isTrue);
      await recreatedStorage.deleteImage(path);
    }
  });

  test('deletes only the requested product image and preserves other products', () async {
    final firstProduct = await storage.saveImage(Uint8List.fromList(png));
    final secondProduct = await storage.saveImage(Uint8List.fromList(png));

    await storage.deleteImage(firstProduct);

    expect(await File(firstProduct).exists(), isFalse);
    expect(await File(secondProduct).exists(), isTrue);
  });

  test('refuses to delete files outside its private product image directory', () async {
    final outside = File('${temporaryDirectory.path}${Platform.pathSeparator}keep.png');
    await outside.writeAsBytes(png);

    await expectLater(storage.deleteImage(outside.path), throwsFormatException);
    expect(await outside.exists(), isTrue);
  });

  test('rejects empty and unsupported image data', () async {
    await expectLater(storage.saveImage(Uint8List(0)), throwsFormatException);
    await expectLater(
      storage.saveImage(Uint8List.fromList([1, 2, 3, 4])),
      throwsFormatException,
    );
  });
}
