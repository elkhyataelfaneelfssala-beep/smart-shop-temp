import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/display/product_info_overlay.dart';
import '../lib/core/display/store_display_settings.dart';

void main() {
  testWidgets('shared overlay preserves normalized bar positions and scale across preview and playback sizes', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const settings = StoreDisplaySettings(
      productNameBar: ProductInfoBarSettings(positionX: 0.25, positionY: 0.80, scale: 1.2),
      productPriceBar: ProductInfoBarSettings(positionX: 0.75, positionY: 0.20, scale: 0.9),
    );

    Future<({Rect name, Rect price, Rect bounds})> render(Size size, String key) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: ProductInfoOverlay(
                settings: settings,
                inset: 0,
                nameBar: const SizedBox(key: ValueKey('name-bar'), width: 40, height: 20),
                priceBar: const SizedBox(key: ValueKey('price-bar'), width: 30, height: 16),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      final name = find.byKey(const ValueKey('name-bar'));
      final price = find.byKey(const ValueKey('price-bar'));
      final overlay = find.byKey(const ValueKey('shared-product-info-overlay'));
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

    final preview = await render(const Size(320, 180), 'preview');
    final playback = await render(const Size(960, 540), 'playback');
    expect(playback.name.center.dx / playback.bounds.width,
        closeTo(preview.name.center.dx / preview.bounds.width, 0.01));
    expect(playback.name.center.dy / playback.bounds.height,
        closeTo(preview.name.center.dy / preview.bounds.height, 0.01));
    expect(playback.price.center.dx / playback.bounds.width,
        closeTo(preview.price.center.dx / preview.bounds.width, 0.01));
    expect(playback.price.center.dy / playback.bounds.height,
        closeTo(preview.price.center.dy / preview.bounds.height, 0.01));
    expect(playback.name.size, preview.name.size);
    expect(playback.price.size, preview.price.size);
    expect(tester.takeException(), isNull);
  });
}
