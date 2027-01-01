import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_shop_display/core/display/product_info_bar.dart';
import 'package:smart_shop_display/core/display/product_info_overlay.dart';
import 'package:smart_shop_display/core/display/store_display_settings.dart';

Finder _barFinder(String text) {
  return find.ancestor(
    of: find.text(text),
    matching: find.byType(ProductInfoBar),
  );
}

Finder _decoratedBars() {
  return find.descendant(
    of: find.byType(ProductInfoOverlay),
    matching: find.byType(DecoratedBox),
  );
}

Future<void> _pumpUnified(
  WidgetTester tester, {
  required StoreDisplaySettings settings,
  Size size = const Size(400, 800),
  String name = 'Product name',
  String price = '120 MAD',
  double inset = 0,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: ProductInfoOverlay(
              settings: settings,
              nameText: name,
              priceText: price,
              inset: inset,
            ),
          ),
        ),
      ),
    ),
  );

  await tester.pump();
}

void _expectInside(Rect child, Rect parent) {
  expect(child.left, greaterThanOrEqualTo(parent.left - 0.01));
  expect(child.top, greaterThanOrEqualTo(parent.top - 0.01));
  expect(child.right, lessThanOrEqualTo(parent.right + 0.01));
  expect(child.bottom, lessThanOrEqualTo(parent.bottom + 0.01));
}

void main() {
  group('ProductInfoOverlay unified rendering', () {
    testWidgets('renders the name bar independently', (tester) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(visible: true),
        productPriceBar: ProductInfoBarSettings(visible: false),
      );

      await _pumpUnified(tester, settings: settings);

      expect(_barFinder('Product name'), findsOneWidget);
      expect(_barFinder('120 MAD'), findsNothing);
      expect(_decoratedBars(), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders the price bar independently', (tester) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(visible: false),
        productPriceBar: ProductInfoBarSettings(visible: true),
      );

      await _pumpUnified(tester, settings: settings);

      expect(_barFinder('Product name'), findsNothing);
      expect(_barFinder('120 MAD'), findsOneWidget);
      expect(_decoratedBars(), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders both bars through the shared component', (
      tester,
    ) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(visible: true),
        productPriceBar: ProductInfoBarSettings(visible: true),
      );

      await _pumpUnified(tester, settings: settings);

      expect(_barFinder('Product name'), findsOneWidget);
      expect(_barFinder('120 MAD'), findsOneWidget);
      expect(_decoratedBars(), findsAtLeastNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides both bars when both visibility settings are false', (
      tester,
    ) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(visible: false),
        productPriceBar: ProductInfoBarSettings(visible: false),
      );

      await _pumpUnified(tester, settings: settings);

      expect(_barFinder('Product name'), findsNothing);
      expect(_barFinder('120 MAD'), findsNothing);
      expect(_decoratedBars(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('uses the configured horizontal and vertical reference width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      double? horizontalWidth;
      double? verticalWidth;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              horizontalWidth =
                  ProductInfoOverlay.referenceSurfaceWidthOf(
                context,
                displayDirection: 'horizontal',
              );

              verticalWidth =
                  ProductInfoOverlay.referenceSurfaceWidthOf(
                context,
                displayDirection: 'vertical',
              );

              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(horizontalWidth, 800);
      expect(verticalWidth, 400);
    });

    testWidgets('keeps bars inside the surface at normalized corner positions', (
      tester,
    ) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(
          positionX: 0,
          positionY: 0,
        ),
        productPriceBar: ProductInfoBarSettings(
          positionX: 1,
          positionY: 1,
        ),
      );

      await _pumpUnified(
        tester,
        settings: settings,
        size: const Size(240, 140),
      );

      final overlay = find.byType(ProductInfoOverlay);
      final bounds = tester.getRect(overlay);

      final name = tester.getRect(_barFinder('Product name'));
      final price = tester.getRect(_barFinder('120 MAD'));

      _expectInside(name, bounds);
      _expectInside(price, bounds);

      expect(name.left, closeTo(bounds.left, 0.01));
      expect(name.top, closeTo(bounds.top, 0.01));
      expect(price.right, closeTo(bounds.right, 0.01));
      expect(price.bottom, closeTo(bounds.bottom, 0.01));

      expect(tester.takeException(), isNull);
    });

    testWidgets('clamps out-of-range normalized positions to surface edges', (
      tester,
    ) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(
          positionX: -1,
          positionY: -1,
        ),
        productPriceBar: ProductInfoBarSettings(
          positionX: 2,
          positionY: 2,
        ),
      );

      await _pumpUnified(
        tester,
        settings: settings,
        size: const Size(240, 140),
      );

      final bounds = tester.getRect(find.byType(ProductInfoOverlay));
      final name = tester.getRect(_barFinder('Product name'));
      final price = tester.getRect(_barFinder('120 MAD'));

      _expectInside(name, bounds);
      _expectInside(price, bounds);

      expect(name.left, closeTo(bounds.left, 0.01));
      expect(name.top, closeTo(bounds.top, 0.01));
      expect(price.right, closeTo(bounds.right, 0.01));
      expect(price.bottom, closeTo(bounds.bottom, 0.01));

      expect(tester.takeException(), isNull);
    });

    testWidgets('scales bars inside a very short surface without overflow or clipping', (
      tester,
    ) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(
          positionX: 0.5,
          positionY: 0.5,
        ),
        productPriceBar: ProductInfoBarSettings(
          positionX: 0.5,
          positionY: 0.5,
        ),
      );

      await _pumpUnified(
        tester,
        settings: settings,
        size: const Size(320, 18),
      );

      final bounds = tester.getRect(find.byType(ProductInfoOverlay));

      expect(_barFinder('Product name'), findsOneWidget);
      expect(_barFinder('120 MAD'), findsOneWidget);

      _expectInside(
        tester.getRect(_barFinder('Product name')),
        bounds,
      );

      _expectInside(
        tester.getRect(_barFinder('120 MAD')),
        bounds,
      );

      _expectInside(
        tester.getRect(find.text('Product name')),
        bounds,
      );

      _expectInside(
        tester.getRect(find.text('120 MAD')),
        bounds,
      );

      expect(tester.takeException(), isNull);
    });

    testWidgets('renders no bars when the available width is zero', (
      tester,
    ) async {
      const settings = StoreDisplaySettings();

      await _pumpUnified(
        tester,
        settings: settings,
        size: const Size(0, 120),
      );

      expect(find.byType(ProductInfoBar), findsNothing);
      expect(_decoratedBars(), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('ProductInfoOverlay preview and playback consistency', () {
    testWidgets(
      'shared overlay keeps normalized centers and scales bar width with the surface',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const settings = StoreDisplaySettings(
          productNameBar: ProductInfoBarSettings(
            positionX: 0.25,
            positionY: 0.80,
            scale: 1.2,
          ),
          productPriceBar: ProductInfoBarSettings(
            positionX: 0.75,
            positionY: 0.20,
            scale: 0.9,
          ),
        );

        Future<({Rect name, Rect price, Rect bounds})> render(
          Size size,
          String label,
        ) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: size.width,
                    height: size.height,
                    child: ProductInfoOverlay(
                      settings: settings,
                      nameText: 'Tea',
                      priceText: '10 MAD',
                      inset: 0,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final overlayFinder = find.byType(ProductInfoOverlay);
          final nameFinder = find.byKey(
            const ValueKey('product-name-display-bar'),
          );
          final priceFinder = find.byKey(
            const ValueKey('product-price-display-bar'),
          );
          expect(overlayFinder, findsOneWidget, reason: label);
          expect(nameFinder, findsOneWidget, reason: label);
          expect(priceFinder, findsOneWidget, reason: label);
          final bounds = tester.getRect(overlayFinder);
          return (
            name: tester.getRect(nameFinder).shift(-bounds.topLeft),
            price: tester.getRect(priceFinder).shift(-bounds.topLeft),
            bounds: bounds,
          );
        }

        final phone = await render(const Size(320, 180), '320x180');
        final tv = await render(const Size(960, 540), '960x540');

        expect(
          tv.name.center.dx / tv.bounds.width,
          closeTo(phone.name.center.dx / phone.bounds.width, 0.01),
        );
        expect(
          tv.name.center.dy / tv.bounds.height,
          closeTo(phone.name.center.dy / phone.bounds.height, 0.01),
        );
        expect(
          tv.price.center.dx / tv.bounds.width,
          closeTo(phone.price.center.dx / phone.bounds.width, 0.01),
        );
        expect(
          tv.price.center.dy / tv.bounds.height,
          closeTo(phone.price.center.dy / phone.bounds.height, 0.01),
        );
        expect(tv.name.width / phone.name.width, closeTo(3, 0.05));
        expect(tv.price.width / phone.price.width, closeTo(3, 0.05));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
