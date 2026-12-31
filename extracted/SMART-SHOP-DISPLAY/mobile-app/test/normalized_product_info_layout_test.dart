import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_shop_display/core/display/normalized_product_info_layout.dart';

void main() {
  group('normalizedProductInfoTopLeft', () {
    test('uses the requested center rather than Align positioning', () {
      final position = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(200, 40),
        positionX: 0.25,
        positionY: 0.5,
      );

      expect(position, const Offset(0, 130));

      // Align at 0.25 would place the child at left 50,
      // producing a center at 150 instead of the requested 100.
      const alignCenterX = 0.25 * (400 - 200) + 200 / 2;
      expect(alignCenterX, 150);
      expect(position.dx + 100, 100);
    });

    test('places the child at the center for normalized 0.5', () {
      final position = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 40),
        positionX: 0.5,
        positionY: 0.5,
      );

      expect(position, const Offset(150, 130));
    });

    test('places the child against the right and bottom edges at 1.0', () {
      final position = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 40),
        positionX: 1,
        positionY: 1,
      );

      expect(position, const Offset(300, 260));
      expect(position.dx + 100, 400);
      expect(position.dy + 40, 300);
    });

    test('clamps the child position at surface edges', () {
      final position = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 40),
        positionX: -0.5,
        positionY: 1.5,
      );

      expect(position, const Offset(0, 260));
    });

    test('clamps finite normalized values outside the 0..1 range', () {
      final below = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 40),
        positionX: -10,
        positionY: -5,
      );

      final above = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 40),
        positionX: 10,
        positionY: 5,
      );

      expect(below, Offset.zero);
      expect(above, const Offset(300, 260));
    });

    test('uses the center for non-finite normalized values', () {
      final position = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 40),
        positionX: double.nan,
        positionY: double.infinity,
      );

      expect(position, const Offset(150, 130));

      final negativeInfinity = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 40),
        positionX: double.negativeInfinity,
        positionY: double.negativeInfinity,
      );

      expect(negativeInfinity, const Offset(150, 130));
    });

    test('returns zero for a zero-sized surface', () {
      expect(
        normalizedProductInfoTopLeft(
          surfaceSize: Size.zero,
          childSize: const Size(100, 40),
          positionX: 0.5,
          positionY: 0.5,
        ),
        Offset.zero,
      );

      expect(
        normalizedProductInfoTopLeft(
          surfaceSize: const Size(0, 300),
          childSize: const Size(100, 40),
          positionX: 0.5,
          positionY: 0.5,
        ),
        Offset.zero,
      );

      expect(
        normalizedProductInfoTopLeft(
          surfaceSize: const Size(400, 0),
          childSize: const Size(100, 40),
          positionX: 0.5,
          positionY: 0.5,
        ),
        Offset.zero,
      );
    });

    test('does not return negative coordinates for oversized children', () {
      final wider = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(500, 40),
        positionX: 0.5,
        positionY: 0.5,
      );

      final taller = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(100, 400),
        positionX: 0.5,
        positionY: 0.5,
      );

      final both = normalizedProductInfoTopLeft(
        surfaceSize: const Size(400, 300),
        childSize: const Size(500, 400),
        positionX: 0.5,
        positionY: 0.5,
      );

      expect(wider, const Offset(0, 130));
      expect(taller, const Offset(150, 0));
      expect(both, Offset.zero);

      for (final position in [wider, taller, both]) {
        expect(position.dx, greaterThanOrEqualTo(0));
        expect(position.dy, greaterThanOrEqualTo(0));
      }
    });
  });

  group('NormalizedProductInfoPositioned', () {
    testWidgets(
      'fills the available surface, constrains its child, and updates its position',
      (tester) async {
        const surfaceKey = ValueKey('surface');
        const childKey = ValueKey('positioned-child');

        Widget buildSubject({
          required double positionX,
          required double positionY,
          double childWidth = 100,
          double childHeight = 40,
        }) {
          return MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  key: surfaceKey,
                  width: 400,
                  height: 300,
                  child: NormalizedProductInfoPositioned(
                    positionX: positionX,
                    positionY: positionY,
                    child: SizedBox(
                      key: childKey,
                      width: childWidth,
                      height: childHeight,
                      child: const ColoredBox(color: Colors.red),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(
          buildSubject(positionX: 0.25, positionY: 0.5),
        );

        final surfaceRect = tester.getRect(find.byKey(surfaceKey));
        final childRect = tester.getRect(find.byKey(childKey));

        expect(surfaceRect.size, const Size(400, 300));
        expect(childRect.size, const Size(100, 40));
        expect(
          childRect.topLeft,
          surfaceRect.topLeft + const Offset(50, 130),
        );

        await tester.pumpWidget(
          buildSubject(positionX: 0.75, positionY: 0.5),
        );

        final movedRect = tester.getRect(find.byKey(childKey));

        expect(
          movedRect.topLeft,
          surfaceRect.topLeft + const Offset(250, 130),
        );

        await tester.pumpWidget(
          buildSubject(
            positionX: 0.5,
            positionY: 0.5,
            childWidth: 600,
            childHeight: 500,
          ),
        );

        final constrainedRect = tester.getRect(find.byKey(childKey));

        expect(constrainedRect.size, const Size(400, 300));
        expect(constrainedRect.topLeft, surfaceRect.topLeft);

        expect(tester.takeException(), isNull);
      },
    );
  });
}
