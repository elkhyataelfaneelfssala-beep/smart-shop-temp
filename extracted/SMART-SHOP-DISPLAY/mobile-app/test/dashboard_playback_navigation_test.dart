import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/display/active_playlist_playback_loader.dart';
import '../lib/core/display/playback_plan.dart';
import '../lib/core/display/playback_screen.dart';
import '../lib/core/identity/display_identity.dart';
import '../lib/core/storage/storage_models.dart';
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
  DashboardImageImportAndActivate? importAndActivateImages,
}) =>
    MaterialApp(
      home: DashboardScreen(
        identityProvider: _FakeIdentityProvider(_identity),
        loadPlayback: loadPlayback,
        importAndActivateImages: importAndActivateImages,
      ),
    );

MediaActivatedPlaylist _activatedPlaylist() {
  final now = DateTime.utc(2026, 12, 28, 12);
  return MediaActivatedPlaylist(
    ownerId: _identity.ownerId,
    screenId: _identity.screenId,
    playlistId: 'local_test',
    revision: now.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond,
    manifestSha256: 'a' * 64,
    state: 'active',
    generatedAt: now,
    createdAt: now,
    activatedAt: now,
    items: [
      MediaPlaylistItem(
        assetId: 'asset-test',
        position: 0,
        isRequired: true,
      ),
    ],
  );
}

void main() {
  testWidgets('imports images and shows the activation success message',
      (tester) async {
    var importCalls = 0;
    String? receivedOwnerId;
    String? receivedScreenId;

    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
        importAndActivateImages: ({
          required String ownerId,
          required String screenId,
        }) async {
          importCalls++;
          receivedOwnerId = ownerId;
          receivedScreenId = screenId;
          return _activatedPlaylist();
        },
      ),
    );

    expect(find.text('استيراد صور للعرض'), findsOneWidget);
    await tester.tap(find.text('استيراد صور للعرض'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(importCalls, 1);
    expect(receivedOwnerId, _identity.ownerId);
    expect(receivedScreenId, _identity.screenId);
    expect(find.text('تم إنشاء قائمة العرض وتفعيلها'), findsOneWidget);
  });

  testWidgets('shows the no-images message when import is cancelled',
      (tester) async {
    var importCalls = 0;

    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
        importAndActivateImages: ({
          required String ownerId,
          required String screenId,
        }) async {
          importCalls++;
          expect(ownerId, _identity.ownerId);
          expect(screenId, _identity.screenId);
          return null;
        },
      ),
    );

    await tester.tap(find.text('استيراد صور للعرض'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(importCalls, 1);
    expect(find.text('لم يتم اختيار صور'), findsOneWidget);
  });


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
