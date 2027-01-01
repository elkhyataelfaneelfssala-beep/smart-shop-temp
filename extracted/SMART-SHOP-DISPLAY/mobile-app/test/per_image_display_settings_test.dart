import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/display/playback_plan.dart';
import '../lib/core/display/playback_screen.dart';
import '../lib/core/display/store_display_settings.dart';
import '../lib/main.dart';

void main() {
  const firstNameBar = ProductInfoBarSettings(
    background: ProductInfoBackground.green,
    positionX: 0.2,
    positionY: 0.3,
    scale: 1.2,
  );
  const firstPriceBar = ProductInfoBarSettings(
    background: ProductInfoBackground.red,
    visible: false,
    positionX: 0.8,
    positionY: 0.7,
  );
  const secondNameBar = ProductInfoBarSettings(
    background: ProductInfoBackground.yellow,
    bold: true,
  );
  const firstImageSettings = ProductImageDisplaySettings(
    nameBar: firstNameBar,
    priceBar: firstPriceBar,
    template: StoreDisplayTemplate.blurredBackground,
  );
  const secondImageSettings = ProductImageDisplaySettings(
    nameBar: secondNameBar,
    template: StoreDisplayTemplate.infoBar,
  );

  test('product JSON round-trips id and independent settings for two images', () {
    final product = Product(
      id: 'product-stable-id',
      name: 'Test product',
      price: 120,
      currency: 'MAD',
      imagePaths: const ['one.jpg', 'two.jpg'],
      imageDisplaySettings: const [
        firstImageSettings,
        secondImageSettings,
      ],
    );

    final restored = Product.fromJson(product.toJson());

    expect(restored.id, 'product-stable-id');
    expect(restored.imagePaths, ['one.jpg', 'two.jpg']);
    expect(restored.imageDisplaySettings, hasLength(2));
    expect(restored.imageDisplaySettings[0]?.nameBar?.positionX, 0.2);
    expect(restored.imageDisplaySettings[0]?.priceBar?.visible, isFalse);
    expect(restored.imageDisplaySettings[0]?.template,
        StoreDisplayTemplate.blurredBackground);
    expect(restored.imageDisplaySettings[1]?.nameBar?.bold, isTrue);
    expect(restored.imageDisplaySettings[1]?.template,
        StoreDisplayTemplate.infoBar);
  });

  test('legacy product JSON without id or image settings remains readable', () {
    final restored = Product.fromJson({
      'name': 'Legacy product',
      'price': 80,
      'currency': 'MAD',
      'imagePaths': ['legacy.jpg'],
      'promoPrice': 65,
    });

    expect(restored.id, isNotEmpty);
    expect(restored.imageDisplaySettings, [null]);
    expect(restored.price, 65);
    expect(restored.oldPrice, 80);
  });

  test('image settings are normalized to exactly the image count', () {
    final longer = Product(
      name: 'Long settings',
      price: 10,
      currency: 'MAD',
      imagePaths: const ['one.jpg', 'two.jpg'],
      imageDisplaySettings: const [
        firstImageSettings,
        secondImageSettings,
        firstImageSettings,
      ],
    );
    final shorter = Product(
      name: 'Short settings',
      price: 10,
      currency: 'MAD',
      imagePaths: const ['one.jpg', 'two.jpg', 'three.jpg'],
      imageDisplaySettings: const [firstImageSettings],
    );

    expect(longer.imageDisplaySettings, [
      firstImageSettings,
      secondImageSettings,
    ]);
    expect(shorter.imageDisplaySettings, [
      firstImageSettings,
      null,
      null,
    ]);
  });

  testWidgets('catalog image overrides name bar, price bar and template while null inherits',
      (tester) async {
    const globalSettings = StoreDisplaySettings(
      displayTemplate: StoreDisplayTemplate.fullScreen,
      productNameBar: ProductInfoBarSettings(visible: true),
      productPriceBar: ProductInfoBarSettings(visible: false),
    );
    const overriddenItem = CatalogDisplayItem(
      name: 'Hidden by image override',
      priceText: '42.00 MAD',
      imagePath: '/tmp/per-image-override.jpg',
      nameBar: ProductInfoBarSettings(visible: false),
      priceBar: ProductInfoBarSettings(visible: true),
      template: StoreDisplayTemplate.infoBar,
    );

    Widget buildScreen(CatalogDisplayItem item) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: PlaybackScreen(
        key: ValueKey(item.name),
        items: const <PlaybackPlanItem>[],
        baseDirectory: '/unused',
        catalogItems: [item],
        storeSettings: globalSettings,
        showWeather: false,
      ),
    );

    await tester.pumpWidget(buildScreen(overriddenItem));
    expect(find.text('Hidden by image override'), findsNothing);
    expect(find.text('42.00 MAD'), findsOneWidget);
    final image = tester.widget<StoreDisplayImage>(
      find.byType(StoreDisplayImage),
    );
    expect(image.template, StoreDisplayTemplate.infoBar);

    const inheritedItem = CatalogDisplayItem(
      name: 'Inherited name',
      priceText: '55.00 MAD',
      imagePath: '/tmp/per-image-inherit.jpg',
    );
    await tester.pumpWidget(buildScreen(inheritedItem));
    expect(find.text('Inherited name'), findsOneWidget);
    expect(find.text('55.00 MAD'), findsNothing);
    final inheritedImage = tester.widget<StoreDisplayImage>(
      find.byType(StoreDisplayImage),
    );
    expect(inheritedImage.template, StoreDisplayTemplate.fullScreen);
  });

  test('copyWith preserves stable id and per-image settings', () {
    final product = Product(
      id: 'keep-this-id',
      name: 'Before',
      price: 25,
      currency: 'MAD',
      imagePaths: const ['one.jpg', 'two.jpg'],
      imageDisplaySettings: const [
        firstImageSettings,
        secondImageSettings,
      ],
    );

    final edited = product.copyWith(name: 'After');

    expect(edited.name, 'After');
    expect(edited.id, 'keep-this-id');
    expect(edited.imageDisplaySettings, [
      firstImageSettings,
      secondImageSettings,
    ]);
  });

  test('unknown per-image template remains null for store-level inheritance', () {
    final restored = ProductImageDisplaySettings.fromJson({
      'template': 'unrecognized_template',
    });

    expect(restored.template, isNull);
  });
}
