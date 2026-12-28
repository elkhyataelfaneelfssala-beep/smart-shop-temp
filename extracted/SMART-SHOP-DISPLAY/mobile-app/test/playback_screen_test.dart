import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/display/playback_plan.dart';
import 'package:smart_shop_display/core/display/playback_screen.dart';

PlaybackPlanItem _item(
  String assetId, {
  int? durationMs = 1000,
}) {
  return PlaybackPlanItem(
    assetId: assetId,
    position: 0,
    mediaType: PlaybackMediaType.image,
    filePath: '$assetId.jpg',
    durationMs: durationMs,
  );
}

Widget _screen(
  List<PlaybackPlanItem> items, {
  Map<String, VoidCallback>? finishCallbacks,
}) {
  return MaterialApp(
    home: PlaybackScreen(
      items: items,
      baseDirectory: '/unused/injected/base',
      itemBuilder: (item, onFinished) {
        finishCallbacks?[item.assetId] = onFinished;
        return ColoredBox(
          color: Colors.black,
          child: Center(child: Text(item.assetId)),
        );
      },
    ),
  );
}

void main() {
  group('PlaybackScreen', () {
    testWidgets('shows an Arabic empty-playlist message', (tester) async {
      await tester.pumpWidget(_screen(const <PlaybackPlanItem>[]));

      expect(find.text('لا توجد قائمة عرض نشطة'), findsOneWidget);
    });

    testWidgets('shows the first item initially', (tester) async {
      await tester.pumpWidget(
        _screen([_item('first'), _item('second')]),
      );

      expect(find.text('first'), findsOneWidget);
      expect(find.text('second'), findsNothing);
    });

    testWidgets('advances when the item duration expires', (tester) async {
      await tester.pumpWidget(
        _screen([
          _item('first', durationMs: 500),
          _item('second', durationMs: 2000),
        ]),
      );

      expect(find.text('first'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 499));
      expect(find.text('first'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      expect(find.text('second'), findsOneWidget);
      expect(find.text('first'), findsNothing);
    });

    testWidgets('wraps from the last item back to the first', (tester) async {
      await tester.pumpWidget(
        _screen([
          _item('first', durationMs: 100),
          _item('last', durationMs: 100),
        ]),
      );

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(find.text('last'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(find.text('first'), findsOneWidget);
    });

    testWidgets('waits for onFinished when duration is null', (tester) async {
      final callbacks = <String, VoidCallback>{};
      await tester.pumpWidget(
        _screen([
          _item('untimed', durationMs: null),
          _item('next', durationMs: 1000),
        ], finishCallbacks: callbacks),
      );

      await tester.pump(const Duration(seconds: 5));
      expect(find.text('untimed'), findsOneWidget);
      expect(find.text('next'), findsNothing);

      callbacks['untimed']!();
      await tester.pump();

      expect(find.text('next'), findsOneWidget);
    });

    testWidgets('onFinished advances before the duration expires',
        (tester) async {
      final callbacks = <String, VoidCallback>{};
      await tester.pumpWidget(
        _screen([
          _item('first', durationMs: 5000),
          _item('second', durationMs: 5000),
        ], finishCallbacks: callbacks),
      );

      callbacks['first']!();
      await tester.pump();

      expect(find.text('second'), findsOneWidget);
      expect(find.text('first'), findsNothing);
    });
  });
}
