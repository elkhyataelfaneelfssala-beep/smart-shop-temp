import 'playback_plan.dart';

/// Pure in-memory navigation through a display playback plan.
class PlaybackController {
  PlaybackController(Iterable<PlaybackPlanItem> items)
      : _items = List<PlaybackPlanItem>.unmodifiable(items);

  List<PlaybackPlanItem> _items;
  int _currentIndex = 0;

  /// The immutable snapshot of items currently managed by this controller.
  List<PlaybackPlanItem> get items => _items;

  /// The current item, or null when the plan is empty.
  PlaybackPlanItem? get current =>
      _items.isEmpty ? null : _items[_currentIndex];

  /// Advances cyclically and returns the newly current item.
  PlaybackPlanItem? advance() {
    if (_items.isEmpty) {
      return null;
    }

    _currentIndex = (_currentIndex + 1) % _items.length;
    return current;
  }

  /// Returns navigation to the first item.
  PlaybackPlanItem? reset() {
    _currentIndex = 0;
    return current;
  }

  /// Replaces the complete plan with an immutable snapshot and resets it.
  void replace(Iterable<PlaybackPlanItem> items) {
    _items = List<PlaybackPlanItem>.unmodifiable(items);
    _currentIndex = 0;
  }
}
