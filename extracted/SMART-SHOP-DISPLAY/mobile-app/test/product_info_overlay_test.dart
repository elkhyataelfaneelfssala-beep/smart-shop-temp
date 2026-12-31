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

    Future<Rect> render(Size size, String key) async {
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
      final target = find.byKey(const ValueKey('name-bar'));
      expect(target, findsOneWidget, reason: key);
      return tester.getRect(target);
    }

    final preview = await render(const Size(320, 180), 'preview');
    final playback = await render(const Size(960, 540), 'playback');
    expect(playback.center.dx / 3, closeTo(preview.center.dx, 1));
    expect(playback.center.dy / 3, closeTo(preview.center.dy, 1));
    expect(playback.width / 3, closeTo(preview.width, 0.01));
    expect(playback.height / 3, closeTo(preview.height, 0.01));
    expect(tester.takeException(), isNull);
  });
}
