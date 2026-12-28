import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/display/active_playlist_playback_loader.dart';
import '../lib/core/display/playback_plan.dart';
import '../lib/core/display/playback_screen.dart';
import '../lib/core/identity/display_identity.dart';
import '../lib/main.dart';

class _FakeIdentityProvider implements DisplayIdentityProvider {
  _FakeIdentityProvider(this.identity);

  final DisplayIdentity identity;

  @override
  Future<DisplayIdentity> loadIdentity() async => identity;
}

final _identity = DisplayIdentity(ownerId: 'owner-test', screenId: 'screen-test');

ActivePlaylistPlaybackResult _result(
  ActivePlaylistPlaybackStatus status, {
  List<PlaybackPlanItem> items = const [],
  String? baseDirectory,
}) =>
    ActivePlaylistPlaybackResult(
      status: status,
      items: items,
      baseDirectory: baseDirectory,
    );

Widget _dashboard({
  required Future<ActivePlaylistPlaybackResult> Function(DisplayIdentity)
      loadPlayback,
}) =>
    MaterialApp(
      home: DashboardScreen(
        identityProvider: _FakeIdentityProvider(_identity),
        loadPlayback: loadPlayback,
      ),
    );

void main() {
  testWidgets('shows the active display playback card', (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );

    expect(find.text('تشغيل قائمة العرض النشطة'), findsOneWidget);
  });

  testWidgets('opens PlaybackScreen when the active playlist is ready',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async => _result(
          ActivePlaylistPlaybackStatus.ready,
          baseDirectory: '/temporary/display-files',
          items: const [
            PlaybackPlanItem(
              assetId: 'asset-image',
              position: 0,
              mediaType: PlaybackMediaType.image,
              filePath: 'media-cache/image.jpg',
              durationMs: null,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('تشغيل قائمة العرض النشطة'));
    await tester.pumpAndSettle();

    expect(find.byType(PlaybackScreen), findsOneWidget);
  });

  testWidgets('shows the no-active-playlist message without navigation',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );

    await tester.tap(find.text('تشغيل قائمة العرض النشطة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('لا توجد قائمة عرض نشطة بعد'), findsOneWidget);
    expect(find.byType(PlaybackScreen), findsNothing);
  });

  testWidgets('shows the generic error message without navigation',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async => throw StateError('private file path'),
      ),
    );

    await tester.tap(find.text('تشغيل قائمة العرض النشطة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('تعذر تحميل قائمة العرض، حاول مرة أخرى'), findsOneWidget);
    expect(find.textContaining('private file path'), findsNothing);
    expect(find.byType(PlaybackScreen), findsNothing);
  });
}
