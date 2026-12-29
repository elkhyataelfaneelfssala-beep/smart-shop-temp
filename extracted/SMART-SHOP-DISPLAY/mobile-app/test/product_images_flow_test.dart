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

  const imagePickerChannel = MethodChannel('plugins.flutter.io/image_picker');

  const validPng = <int>[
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

  Future<File> createPickedImage(
    WidgetTester tester, {
    required bool valid,
  }) async {
    late Directory directory;
    late File file;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('picked-image-');
      file = File('${directory.path}/picked.png');
      await file.writeAsBytes(valid ? validPng : <int>[0x01, 0x02, 0x03, 0x04]);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
    });
    return file;
  }

  var pickerCalls = 0;

  Future<void> configurePicker(File source) async {
    pickerCalls = 0;
    imagePickerChannel.setMockMethodCallHandler((call) async {
      if (call.method == 'pickImage') {
        pickerCalls++;
        return <String, Object?>{'path': source.path};
      }
      return null;
    });
  }

  Future<void> chooseImage(WidgetTester tester) async {
    await tester.tap(find.text('إضافة صورة'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 400));
  }

  Widget buildProductDashboard(ProductImageStorage storage) => MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppTranslations.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: DashboardScreen(
          productImageStorage: storage,
          loadPlayback: (_) async => ActivePlaylistPlaybackResult(
            status: ActivePlaylistPlaybackStatus.noActivePlaylist,
            items: const [],
          ),
        ),
      );

  Future<void> openProductsAndAddDialog(WidgetTester tester) async {
    await tester.tap(find.text('المنتجات'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('إضافة منتج'));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openProductsAndEditDialog(WidgetTester tester) async {
    await tester.tap(find.text('المنتجات'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Jacket'));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('cancelling add after choosing an image removes staged copy and saves no product',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_weather_enabled_v1': false,
    });
    final source = await createPickedImage(tester, valid: true);
    await configurePicker(source);
    final storage = _MemoryProductImageStorage();
    addTearDown(storage.dispose);
    await tester.pumpWidget(buildProductDashboard(storage));
    await tester.pump(const Duration(milliseconds: 400));
    await openProductsAndAddDialog(tester);
    await chooseImage(tester);
    expect(pickerCalls, 1);
    expect(storage.saveCalls, 1);
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    expect(find.text('Jacket'), findsNothing);
    expect(storage.imageCount, 0);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('smart_shop_display_products_v1'), isNull);
  });

  testWidgets('cancelling edit after replacing images preserves previous image',
      (tester) async {
    final storage = _MemoryProductImageStorage();
    addTearDown(storage.dispose);
    final previousPath = await storage.saveImage(Uint8List.fromList(validPng));
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_weather_enabled_v1': false,
      'smart_shop_display_products_v1': jsonEncode([
        Product(
          name: 'Jacket',
          price: 240,
          currency: 'MAD',
          imagePaths: [previousPath],
        ).toJson(),
      ]),
    });
    final source = await createPickedImage(tester, valid: true);
    await configurePicker(source);
    await tester.pumpWidget(buildProductDashboard(storage));
    await tester.pump(const Duration(milliseconds: 400));
    await openProductsAndEditDialog(tester);
    await chooseImage(tester);
    expect(find.byType(Image), findsNWidgets(2));

    await tester.tap(find.text('إلغاء'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    expect(storage.contains(previousPath), isTrue);
    expect(storage.imageCount, 1);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('smart_shop_display_products_v1')!) as List;
    expect((saved.single as Map<String, dynamic>)['imagePaths'], [previousPath]);
  });

  testWidgets('failed image copy keeps prior references and shows translated safe error',
      (tester) async {
    final storage = _MemoryProductImageStorage();
    addTearDown(storage.dispose);
    final previousPath = await storage.saveImage(Uint8List.fromList(validPng));
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_weather_enabled_v1': false,
      'smart_shop_display_products_v1': jsonEncode([
        Product(
          name: 'Jacket',
          price: 240,
          currency: 'MAD',
          imagePaths: [previousPath],
        ).toJson(),
      ]),
    });
    final source = await createPickedImage(tester, valid: false);
    await configurePicker(source);
    await tester.pumpWidget(buildProductDashboard(storage));
    await tester.pump(const Duration(milliseconds: 400));
    await openProductsAndEditDialog(tester);
    await chooseImage(tester);

    expect(find.text('تعذر قراءة الصورة أو حفظها. حاول مرة أخرى.'), findsOneWidget);
    expect(storage.contains(previousPath), isTrue);
    expect(storage.imageCount, 1);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('smart_shop_display_products_v1')!) as List;
    expect((saved.single as Map<String, dynamic>)['imagePaths'], [previousPath]);
  });

}
