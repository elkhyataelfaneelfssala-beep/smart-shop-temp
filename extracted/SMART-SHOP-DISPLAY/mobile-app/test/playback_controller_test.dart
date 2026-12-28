import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/display/playback_controller.dart';
import 'package:smart_shop_display/core/display/playback_plan.dart';

PlaybackPlanItem _item(String assetId, int position) {
  return PlaybackPlanItem(
    assetId: assetId,
    position: position,
    mediaType: PlaybackMediaType.image,
    filePath: '/media/$assetId',
    durationMs: 10000,
  );
}

void main() {
  group('PlaybackController', () {
    test('returns null for an empty plan', () {
      final controller = PlaybackController(const <PlaybackPlanItem>[]);

      expect(controller.current, isNull);
      expect(controller.advance(), isNull);
      expect(controller.reset(), isNull);
    });

    test('starts at the first item', () {
      final first = _item('first', 0);
      final controller = PlaybackController([first, _item('second', 1)]);

      expect(controller.current, same(first));
    });

    test('advances through items in order', () {
      final first = _item('first', 0);
      final second = _item('second', 1);
      final third = _item('third', 2);
      final controller = PlaybackController([first, second, third]);

      expect(controller.advance(), same(second));
      expect(controller.advance(), same(third));
      expect(controller.current, same(third));
    });

    test('wraps from the last item back to the first', () {
      final first = _item('first', 0);
      final second = _item('second', 1);
      final controller = PlaybackController([first, second]);

      controller.advance();
      expect(controller.advance(), same(first));
    });

    test('keeps a single item current when advanced', () {
      final only = _item('only', 0);
      final controller = PlaybackController([only]);

      expect(controller.current, same(only));
      expect(controller.advance(), same(only));
      expect(controller.current, same(only));
    });

    test('reset returns to the first item', () {
      final first = _item('first', 0);
      final second = _item('second', 1);
      final controller = PlaybackController([first, second]);

      controller.advance();
      expect(controller.reset(), same(first));
      expect(controller.current, same(first));
    });

    test('replace installs a new plan and resets to its first item', () {
      final controller = PlaybackController([
        _item('old-first', 0),
        _item('old-second', 1),
      ]);
      final newFirst = _item('new-first', 0);
      final newSecond = _item('new-second', 1);
      controller.advance();

      controller.replace([newFirst, newSecond]);

      expect(controller.current, same(newFirst));
      expect(controller.advance(), same(newSecond));
    });

    test('replace accepts an empty plan', () {
      final controller = PlaybackController([_item('existing', 0)]);

      controller.replace(const <PlaybackPlanItem>[]);

      expect(controller.current, isNull);
      expect(controller.advance(), isNull);
      expect(controller.items, isEmpty);
    });

    test('keeps its item list immutable from outside', () {
      final controller = PlaybackController([_item('first', 0)]);

      expect(
        () => controller.items.add(_item('second', 1)),
        throwsUnsupportedError,
      );
    });

    test('takes an immutable snapshot of constructor input', () {
      final source = <PlaybackPlanItem>[_item('first', 0)];
      final controller = PlaybackController(source);
      source.add(_item('second', 1));

      expect(controller.items, hasLength(1));
      expect(controller.current?.assetId, 'first');
    });
  });
}
