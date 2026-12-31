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
            child: ProductInfoOverlay.fromText(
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

  group('ProductInfoOverlay legacy constructor', () {
    testWidgets('keeps rendering both legacy widgets', (tester) async {
      const settings = StoreDisplaySettings(
        productNameBar: ProductInfoBarSettings(
          positionX: 0.25,
          positionY: 0.25,
        ),
        productPriceBar: ProductInfoBarSettings(
          positionX: 0.75,
          positionY: 0.75,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 180,
              child: ProductInfoOverlay(
                settings: settings,
                inset: 0,
                nameBar: const SizedBox(
                  key: ValueKey('legacy-name'),
                  width: 40,
                  height: 20,
                ),
                priceBar: const SizedBox(
                  key: ValueKey('legacy-price'),
                  width: 30,
                  height: 16,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(find.byKey(const ValueKey('legacy-name')), findsOneWidget);
      expect(find.byKey(const ValueKey('legacy-price')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'positions legacy bars at intermediate normalized centers with inset',
      (tester) async {
        const settings = StoreDisplaySettings(
          productNameBar: ProductInfoBarSettings(
            positionX: 0.25,
            positionY: 0.5,
          ),
          productPriceBar: ProductInfoBarSettings(
            positionX: 0.75,
            positionY: 0.5,
          ),
        );

        const nameKey = ValueKey('legacy-intermediate-name');
        const priceKey = ValueKey('legacy-intermediate-price');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 400,
                  height: 300,
                  child: ProductInfoOverlay(
                    settings: settings,
                    inset: 10,
                    nameBar: const SizedBox(
                      key: nameKey,
                      width: 100,
                      height: 40,
                    ),
                    priceBar: const SizedBox(
                      key: priceKey,
                      width: 100,
                      height: 40,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump();

        final overlayRect = tester.getRect(
          find.byType(ProductInfoOverlay),
        );
        final nameRect = tester.getRect(find.byKey(nameKey));
        final priceRect = tester.getRect(find.byKey(priceKey));

        expect(overlayRect.size, const Size(400, 300));
        expect(nameRect.size, const Size(100, 40));
        expect(priceRect.size, const Size(100, 40));

        expect(
          nameRect.center,
          overlayRect.topLeft + const Offset(105, 150),
        );
        expect(
          priceRect.center,
          overlayRect.topLeft + const Offset(295, 150),
        );

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('ProductInfoOverlay preview and playback consistency', () {
    testWidgets(
      'shared overlay preserves normalized bar positions and scale across preview and playback sizes',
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
          String key,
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
                      inset: 0,
                      nameBar: const SizedBox(
                        key: ValueKey('name-bar'),
                        width: 40,
                        height: 20,
                      ),
                      priceBar: const SizedBox(
                        key: ValueKey('price-bar'),
                        width: 30,
                        height: 16,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.pump();

          final name = find.byKey(const ValueKey('name-bar'));
          final price = find.byKey(const ValueKey('price-bar'));
          final overlay = find.byType(ProductInfoOverlay);

          expect(name, findsOneWidget, reason: key);
          expect(price, findsOneWidget, reason: key);
          expect(overlay, findsOneWidget, reason: key);

          final bounds = tester.getRect(overlay);

          return (
            name: tester.getRect(name).shift(-bounds.topLeft),
            price: tester.getRect(price).shift(-bounds.topLeft),
            bounds: bounds,
          );
        }

        final preview = await render(
          const Size(320, 180),
          'preview',
        );

        final playback = await render(
          const Size(960, 540),
          'playback',
        );

        expect(
          playback.name.center.dx / playback.bounds.width,
          closeTo(
            preview.name.center.dx / preview.bounds.width,
            0.01,
          ),
        );

        expect(
          playback.name.center.dy / playback.bounds.height,
          closeTo(
            preview.name.center.dy / preview.bounds.height,
            0.01,
          ),
        );

        expect(
          playback.price.center.dx / playback.bounds.width,
          closeTo(
            preview.price.center.dx / preview.bounds.width,
            0.01,
          ),
        );

        expect(
          playback.price.center.dy / playback.bounds.height,
          closeTo(
            preview.price.center.dy / preview.bounds.height,
            0.01,
          ),
        );

        expect(playback.name.size, preview.name.size);
        expect(playback.price.size, preview.price.size);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
