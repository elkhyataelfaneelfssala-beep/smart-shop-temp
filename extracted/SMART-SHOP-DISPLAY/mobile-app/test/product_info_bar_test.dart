import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/display/product_info_bar.dart';
import '../lib/core/display/store_display_settings.dart';

Widget _host(
  Widget child, {
  double width = 400,
  double height = 300,
}) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: width,
        height: height,
        child: Align(
          alignment: Alignment.centerLeft,
          child: child,
        ),
      ),
    ),
  );
}

Finder _barDecoratedBox(WidgetTester tester) {
  return find.descendant(
    of: find.byType(ProductInfoBar),
    matching: find.byType(DecoratedBox),
  );
}

ProductInfoBar _bar({
  ProductInfoBarSettings settings =
      const ProductInfoBarSettings(),
  String text = 'Product',
  double surfaceWidth = 400,
  double referenceSurfaceWidth = 400,
  bool isPrice = false,
}) {
  return ProductInfoBar(
    settings: settings,
    text: text,
    surfaceWidth: surfaceWidth,
    referenceSurfaceWidth: referenceSurfaceWidth,
    isPrice: isPrice,
  );
}

void main() {
  group('ProductInfoBar', () {
    testWidgets('hidden bars render no decorated bar or text', (tester) async {
      await tester.pumpWidget(
        _host(
          _bar(
            settings: const ProductInfoBarSettings(
              visible: false,
            ),
          ),
        ),
      );

      expect(_barDecoratedBox(tester), findsNothing);
      expect(find.text('Product'), findsNothing);
    });

    testWidgets(
      'uses exact proportional dimensions at half reference width',
      (tester) async {
        const settings = ProductInfoBarSettings(
          shape: ProductInfoBarShape.rounded,
          showBorder: true,
          borderColor: 'white',
          scale: 1,
        );

        await tester.pumpWidget(
          _host(
            _bar(
              settings: settings,
              text: 'Name',
              surfaceWidth: 200,
              referenceSurfaceWidth: 400,
            ),
          ),
        );

        final text = tester.widget<Text>(find.text('Name'));
        expect(text.style!.fontSize, 15);

        final padding = tester.widget<Padding>(
          find.ancestor(
            of: find.text('Name'),
            matching: find.byType(Padding),
          ).first,
        );

        expect(
          padding.padding,
          const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 4.5,
          ),
        );

        final decorated = tester.widget<DecoratedBox>(
          _barDecoratedBox(tester),
        );
        final decoration = decorated.decoration as BoxDecoration;

        expect(
          (decoration.borderRadius! as BorderRadius).topLeft.x,
          12,
        );
        expect(decoration.border!.top.width, 0.75);
      },
    );

    testWidgets(
      'clamps rendered scale to 1.6 without modifying settings.scale',
      (tester) async {
        const settings = ProductInfoBarSettings(
          scale: 2,
          shape: ProductInfoBarShape.rounded,
          showBorder: true,
        );

        await tester.pumpWidget(
          _host(
            _bar(
              settings: settings,
              text: 'Scale',
            ),
          ),
        );

        final text = tester.widget<Text>(find.text('Scale'));

        expect(text.style!.fontSize, 48);
        expect(settings.scale, 2);
      },
    );

    testWidgets(
      'ordinary bar width follows short and long text content',
      (tester) async {
        const settings = ProductInfoBarSettings(
          shape: ProductInfoBarShape.rounded,
          shadowEnabled: false,
        );

        await tester.pumpWidget(
          _host(
            _bar(
              settings: settings,
              text: 'Short',
            ),
          ),
        );

        final shortWidth = tester.getSize(
          _barDecoratedBox(tester),
        ).width;

        expect(shortWidth, lessThan(200));

        await tester.pumpWidget(
          _host(
            _bar(
              settings: settings,
              text: 'A very long product name that fills the available bar width',
            ),
          ),
        );

        final longWidth = tester.getSize(
          _barDecoratedBox(tester),
        ).width;

        expect(longWidth, closeTo(400, 0.01));
        expect(longWidth, greaterThan(shortWidth));
      },
    );

    testWidgets(
      'fullWidth bar keeps natural height inside a much taller area',
      (tester) async {
        tester.view.physicalSize = const Size(400, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _host(
            _bar(
              settings: const ProductInfoBarSettings(
                shape: ProductInfoBarShape.fullWidth,
              ),
              text: 'Full width',
              surfaceWidth: 400,
              referenceSurfaceWidth: 400,
            ),
            width: 400,
            height: 1000,
          ),
        );

        final barSize = tester.getSize(
          _barDecoratedBox(tester),
        );

        final textSize = tester.getSize(
          find.text('Full width'),
        );

        expect(barSize.width, 400);

        // The height is the text height plus 9 pixels of
        // vertical padding on each side.
        expect(
          barSize.height,
          closeTo(textSize.height + 18, 0.1),
        );

        expect(barSize.height, lessThan(100));
        expect(barSize.height, lessThan(1000));
      },
    );

    testWidgets(
      'discount star appears only beside price with discountStar shape',
      (tester) async {
        const settings = ProductInfoBarSettings(
          shape: ProductInfoBarShape.discountStar,
        );

        // Positive: price with discountStar.
        await tester.pumpWidget(
          _host(
            _bar(
              settings: settings,
              text: '100 MAD',
              isPrice: true,
            ),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(ProductInfoBar),
            matching: find.byIcon(Icons.star),
          ),
          findsOneWidget,
        );

        // Negative: name with the same discountStar shape.
        await tester.pumpWidget(
          _host(
            _bar(
              settings: settings,
              text: 'Product name',
              isPrice: false,
            ),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(ProductInfoBar),
            matching: find.byIcon(Icons.star),
          ),
          findsNothing,
        );

        // Negative: price with another shape.
        await tester.pumpWidget(
          _host(
            _bar(
              settings: const ProductInfoBarSettings(
                shape: ProductInfoBarShape.rounded,
              ),
              text: '100 MAD',
              isPrice: true,
            ),
          ),
        );

        expect(
          find.descendant(
            of: find.byType(ProductInfoBar),
            matching: find.byIcon(Icons.star),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'zero opacity produces a background color with alpha exactly zero',
      (tester) async {
        await tester.pumpWidget(
          _host(
            _bar(
              settings: const ProductInfoBarSettings(
                background: ProductInfoBackground.translucent,
                opacity: 0,
              ),
            ),
          ),
        );

        final decorated = tester.widget<DecoratedBox>(
          _barDecoratedBox(tester),
        );

        final decoration = decorated.decoration as BoxDecoration;
        final background = decoration.color;

        expect(background, isNotNull);
        expect(background!.a, 0);
      },
    );

    testWidgets(
      'name supports two-line wrapping while price scales down',
      (tester) async {
        const longText =
            'An extremely long product name and price description';

        await tester.pumpWidget(
          _host(
            _bar(
              text: longText,
              surfaceWidth: 120,
              referenceSurfaceWidth: 400,
            ),
          ),
        );

        final nameText = tester.widget<Text>(
          find.text(longText),
        );

        expect(nameText.maxLines, 2);
        expect(nameText.softWrap, true);
        expect(nameText.overflow, TextOverflow.ellipsis);
        expect(find.byType(FittedBox), findsNothing);

        await tester.pumpWidget(
          _host(
            _bar(
              text: longText,
              surfaceWidth: 120,
              referenceSurfaceWidth: 400,
              isPrice: true,
            ),
          ),
        );

        final priceText = tester.widget<Text>(
          find.text(longText),
        );

        expect(priceText.maxLines, 1);
        expect(priceText.softWrap, false);
        expect(priceText.overflow, TextOverflow.visible);
        expect(find.byType(FittedBox), findsOneWidget);

        final fittedBox = tester.widget<FittedBox>(
          find.byType(FittedBox),
        );

        expect(fittedBox.fit, BoxFit.scaleDown);
      },
    );

    testWidgets(
      'long name wraps to two lines and increases bar height',
      (tester) async {
        const shortName = 'Apple';
        const longName = 'Fresh apples from the local market today';

        Future<double> renderNameAndGetHeight(String name) async {
          await tester.pumpWidget(
            _host(
              _bar(
                text: name,
                surfaceWidth: 120,
                referenceSurfaceWidth: 400,
              ),
              width: 120,
            ),
          );

          return tester.getSize(_barDecoratedBox(tester)).height;
        }

        final shortHeight = await renderNameAndGetHeight(shortName);
        final longHeight = await renderNameAndGetHeight(longName);

        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(longName),
        );

        expect(paragraph.computeLineMetrics(), hasLength(2));
        expect(longHeight, greaterThan(shortHeight));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'invalid surface dimensions render safely without exceptions',
      (tester) async {
        await tester.pumpWidget(
          _host(
            _bar(
              surfaceWidth: 0,
              referenceSurfaceWidth: 400,
            ),
          ),
        );

        expect(_barDecoratedBox(tester), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          _host(
            _bar(
              surfaceWidth: 400,
              referenceSurfaceWidth: 0,
            ),
          ),
        );

        expect(_barDecoratedBox(tester), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
