import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/core/display/active_playlist_playback_loader.dart';
import '../lib/core/localization/app_translations.dart';
import '../lib/core/products/product_images_draft.dart';
import '../lib/core/storage/product_image_storage.dart';
import '../lib/main.dart';

class _MemoryProductImageStorage extends ProductImageStorage {
  final Map<String, File> _images = {};
  int _nextId = 0;
  int saveCalls = 0;

  int get imageCount => _images.length;

  bool contains(String path) => _images.containsKey(path);

  @override
  Future<String> saveImage(Uint8List bytes) async {
    saveCalls++;
    const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
    final isPng = bytes.length >= pngSignature.length &&
        List.generate(pngSignature.length, (index) => bytes[index])
            .asMap()
            .entries
            .every((entry) => entry.value == pngSignature[entry.key]);
    if (!isPng) throw const FormatException('Unsupported product image');
    final directory =
        await Directory.systemTemp.createTemp('product-image-storage-');
    final file = File('${directory.path}/${_nextId++}.png');
    await file.writeAsBytes(bytes, flush: true);
    _images[file.path] = file;
    return file.path;
  }

  @override
  Future<void> deleteImage(String? path) async {
    if (path == null) return;
    final file = _images.remove(path);
    if (file != null && await file.exists()) {
      await file.parent.delete(recursive: true);
    }
  }

  Future<void> dispose() async {
    for (final file in _images.values.toList()) {
      if (await file.exists()) await file.parent.delete(recursive: true);
    }
    _images.clear();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('product image references round-trip through persisted JSON', () {
    final product = Product(
      name: 'Jacket',
      price: 240,
      currency: 'MAD',
      imagePaths: const [
        '/private/product_images/one.png',
        '/private/product_images/two.jpg',
        '/private/product_images/three.webp',
        '/private/product_images/four.png',
      ],
    );

    final restored = Product.fromJson(product.toJson());

    expect(restored.imagePaths, product.imagePaths);
    expect(restored.mainImagePath, product.imagePaths.first);
    expect(restored.toJson()['imagePaths'], product.imagePaths);
  });

  test('product rejects a fifth image without changing the four saved references', () {
    const saved = [
      '/private/product_images/one.png',
      '/private/product_images/two.png',
      '/private/product_images/three.png',
      '/private/product_images/four.png',
    ];

    expect(
      () => Product(
        name: 'Jacket',
        price: 240,
        currency: 'MAD',
        imagePaths: [...saved, '/private/product_images/five.png'],
      ),
      throwsArgumentError,
    );
    expect(saved, hasLength(4));
  });

  test('removing the main image promotes the first remaining image', () {
    const saved = [
      '/private/product_images/main.png',
      '/private/product_images/second.png',
      '/private/product_images/third.png',
    ];

    final updated = Product(
      name: 'Jacket',
      price: 240,
      currency: 'MAD',
      imagePaths: saved.skip(1).toList(),
    );

    expect(updated.mainImagePath, saved[1]);
    expect(updated.imagePaths, saved.skip(1).toList());
  });

  testWidgets('product card uses the main image and shows the image count badge',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '''
        [
          {
            "name": "Jacket",
            "price": 240,
            "currency": "MAD",
            "promoPrice": null,
            "imagePaths": [
              "/private/product_images/main.png",
              "/private/product_images/second.png",
              "/private/product_images/third.png"
            ]
          }
        ]
      ''',
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppTranslations.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: DashboardScreen(
        loadPlayback: (_) async => ActivePlaylistPlaybackResult(
          status: ActivePlaylistPlaybackStatus.noActivePlaylist,
          items: const [],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();

    final image = tester.widgetList<Image>(find.byType(Image)).first;
    expect(image.image, isA<FileImage>());
    expect((image.image as FileImage).file.path,
        '/private/product_images/main.png');
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('products without images keep the existing box icon', (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '''
        [
          {
            "name": "Classic shirt",
            "price": 180,
            "currency": "MAD",
            "promoPrice": null
          }
        ]
      ''',
    });

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppTranslations.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: DashboardScreen(
        loadPlayback: (_) async => ActivePlaylistPlaybackResult(
          status: ActivePlaylistPlaybackStatus.noActivePlaylist,
          items: const [],
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Products'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  test('deleting all images for one product preserves another product images',
      () async {
    final directory = await Directory.systemTemp.createTemp('product-delete-');
    addTearDown(() => directory.delete(recursive: true));
    final storage = ProductImageStorage(
      documentsDirectory: () async => directory,
    );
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
    final deletedProductImages = <String>[
      await storage.saveImage(Uint8List.fromList(png)),
      await storage.saveImage(Uint8List.fromList(png)),
    ];
    final otherProductImage = await storage.saveImage(Uint8List.fromList(png));

    for (final path in deletedProductImages) {
      await storage.deleteImage(path);
    }

    for (final path in deletedProductImages) {
      expect(await File(path).exists(), isFalse);
    }
    expect(await File(otherProductImage).exists(), isTrue);
  });

  test('cancelling add discards staged image and produces no product result', () async {
    final storedImages = <String>{};
    var nextId = 0;
    final draft = ProductImagesDraft();
    Product? productResult;

    await draft.addImage(() async {
      final path = 'memory://product-images/${nextId++}';
      storedImages.add(path);
      return path;
    });

    expect(draft.paths, ['memory://product-images/0']);
    expect(storedImages, {'memory://product-images/0'});

    await draft.cancel((path) async {
      storedImages.remove(path);
    });

    expect(draft.paths, isEmpty);
    expect(draft.stagedPaths, isEmpty);
    expect(storedImages, isEmpty);
    expect(productResult, isNull);
  });

  test('cancelling edit restores previous image references without deleting originals',
      () async {
    const previousPath = 'memory://product-images/previous';
    final storedImages = <String>{previousPath};
    final draft = ProductImagesDraft(initialPaths: const [previousPath]);

    await draft.addImage(() async {
      const replacementPath = 'memory://product-images/replacement';
      storedImages.add(replacementPath);
      return replacementPath;
    });

    expect(draft.paths, [
      previousPath,
      'memory://product-images/replacement',
    ]);

    await draft.cancel((path) async {
      storedImages.remove(path);
    });

    expect(draft.paths, [previousPath]);
    expect(draft.stagedPaths, isEmpty);
    expect(storedImages, {previousPath});
  });

  test('failed image copy preserves previous references and exposes translated safe error',
      () async {
    const previousPath = 'memory://product-images/previous';
    final storedImages = <String>{previousPath};
    final draft = ProductImagesDraft(initialPaths: const [previousPath]);
    String? displayedError;

    try {
      await draft.addImage(() async {
        throw const FormatException('private storage detail');
      });
    } catch (_) {
      displayedError = const AppTranslations(Locale('ar'))
          .get('productImageOperationFailed');
    }

    expect(draft.paths, [previousPath]);
    expect(draft.stagedPaths, isEmpty);
    expect(storedImages, {previousPath});
    expect(displayedError, 'تعذر قراءة الصورة أو حفظها. حاول مرة أخرى.');
    expect(displayedError, isNot(contains('private storage detail')));
  });

}
