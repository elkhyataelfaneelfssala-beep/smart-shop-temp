import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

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
    final bytes = Uint8List.fromList([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
      0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
      0x89, 0x00, 0x00, 0x00, 0x0b, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9c, 0x63, 0x60, 0x00, 0x02, 0x00,
      0x00, 0x05, 0x00, 0x01, 0xa5, 0xf6, 0x45, 0x40,
      0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44,
      0xae, 0x42, 0x60, 0x82,
    ]);
    final path = await storage.saveCroppedLogo(bytes);
    final saved = File(path);

    expect(path, startsWith('${temporaryDirectory.path}${Platform.pathSeparator}store_logo'));
    expect(await saved.readAsBytes(), bytes);
    expect(path, endsWith('.png'));
  });

  test('saved and re-read logo preserves dimensions and pixel colors', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final paint = ui.Paint();
    paint.color = const ui.Color(0xFF204080);
    canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 1, 1), paint);
    paint.color = const ui.Color(0xFFE05030);
    canvas.drawRect(const ui.Rect.fromLTWH(1, 0, 1, 1), paint);
    final picture = recorder.endRecording();
    final image = await picture.toImage(2, 1);
    final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    final source = encoded!.buffer.asUint8List(
      encoded.offsetInBytes,
      encoded.lengthInBytes,
    );

    final path = await storage.saveCroppedLogo(source);
    final reread = await storage.readLogo(path);
    final codec = await ui.instantiateImageCodec(reread);
    final frame = await codec.getNextFrame();
    final pixels = (await frame.image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    expect(frame.image.width, 2);
    expect(frame.image.height, 1);
    expect(pixels.getUint8(0), 0x20);
    expect(pixels.getUint8(1), 0x40);
    expect(pixels.getUint8(2), 0x80);
    expect(pixels.getUint8(3), 0xFF);
    expect(pixels.getUint8(4), 0xE0);
    expect(pixels.getUint8(5), 0x50);
    expect(pixels.getUint8(6), 0x30);
    expect(pixels.getUint8(7), 0xFF);
    frame.image.dispose();
    codec.dispose();
  });

  test('deletes only a logo stored in its private directory', () async {
    final path = await storage.saveCroppedLogo(Uint8List.fromList([
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
      0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
      0x89, 0x00, 0x00, 0x00, 0x0b, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9c, 0x63, 0x60, 0x00, 0x02, 0x00,
      0x00, 0x05, 0x00, 0x01, 0xa5, 0xf6, 0x45, 0x40,
      0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44,
      0xae, 0x42, 0x60, 0x82,
    ]));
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
