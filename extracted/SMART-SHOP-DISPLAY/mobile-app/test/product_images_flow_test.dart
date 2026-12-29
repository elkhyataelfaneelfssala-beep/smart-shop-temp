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

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  const imagePickerChannel = MethodChannel('plugins.flutter.io/image_picker');

  Future<Directory> configureImageTestStorage() async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_weather_enabled_v1': false,
    });
    final directory = await Directory.systemTemp.createTemp('product-flow-');
    addTearDown(() async {
      pathProviderChannel.setMockMethodCallHandler(null);
      imagePickerChannel.setMockMethodCallHandler(null);
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    pathProviderChannel.setMockMethodCallHandler((call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return directory.path;
      }
      return null;
    });
    return directory;
  }

  Future<File> createPickedImage({required bool valid}) async {
    final directory = await Directory.systemTemp.createTemp('picked-image-');
    final file = File('${directory.path}/picked.png');
    final bytes = valid
        ? <int>[
            0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
            0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
            0x89, 0x00, 0x00, 0x00, 0x0b, 0x49, 0x44, 0x41,
            0x54, 0x78, 0x9c, 0x63, 0x60, 0x00, 0x02, 0x00,
            0x00, 0x05, 0x00, 0x01, 0xa5, 0xf6, 0x45, 0x40,
            0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44,
            0xae, 0x42, 0x60, 0x82,
          ]
        : <int>[0x01, 0x02, 0x03, 0x04];
    await file.writeAsBytes(bytes);
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    return file;
  }

  Future<void> configurePicker(File source) async {
    imagePickerChannel.setMockMethodCallHandler((call) async {
      if (call.method == 'pickImage') return <String, Object?>{'path': source.path};
      return null;
    });
  }

  Widget buildProductDashboard() => MaterialApp(
        locale: const Locale('ar'),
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
      );

  testWidgets('cancelling add after choosing an image removes staged copy and saves no product',
      (tester) async {
    final documents = await configureImageTestStorage();
    final source = await createPickedImage(valid: true);
    await configurePicker(source);
    await tester.pumpWidget(buildProductDashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة منتج'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة صورة'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Jacket'), findsNothing);
    final imageDirectory = Directory('${documents.path}/product_images');
    expect(await imageDirectory.exists(), isFalse);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('smart_shop_display_products_v1'), isNull);
  });

  testWidgets('cancelling edit after replacing images preserves previous image',
      (tester) async {
    final documents = await configureImageTestStorage();
    final source = await createPickedImage(valid: true);
    await configurePicker(source);
    final storage = ProductImageStorage(documentsDirectory: () async => documents);
    final previousPath = await storage.saveImage(Uint8List.fromList(await source.readAsBytes()));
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
    await tester.pumpWidget(buildProductDashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jacket'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة صورة'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(Image), findsNWidgets(2));

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(await File(previousPath).exists(), isTrue);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('smart_shop_display_products_v1')!) as List;
    expect((saved.single as Map<String, dynamic>)['imagePaths'], [previousPath]);
    expect(Directory('${documents.path}/product_images').listSync(), hasLength(1));
  });

  testWidgets('failed image copy keeps prior references and shows translated safe error',
      (tester) async {
    final documents = await configureImageTestStorage();
    final source = await createPickedImage(valid: false);
    await configurePicker(source);
    final storage = ProductImageStorage(documentsDirectory: () async => documents);
    final previousPath = await storage.saveImage(Uint8List.fromList(
      await createPickedImage(valid: true).then((file) => file.readAsBytes()),
    ));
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
    await tester.pumpWidget(buildProductDashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jacket'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة صورة'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('تعذر قراءة الصورة أو حفظها. حاول مرة أخرى.'), findsOneWidget);
    expect(await File(previousPath).exists(), isTrue);
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('smart_shop_display_products_v1')!) as List;
    expect((saved.single as Map<String, dynamic>)['imagePaths'], [previousPath]);
    expect(Directory('${documents.path}/product_images').listSync(), hasLength(1));
  });

}
