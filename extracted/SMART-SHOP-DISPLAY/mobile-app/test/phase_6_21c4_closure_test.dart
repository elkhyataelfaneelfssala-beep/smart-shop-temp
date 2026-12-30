// ignore_for_file: deprecated_member_use, prefer_const_constructors

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_shop_display/core/display/active_playlist_playback_loader.dart';
import 'package:smart_shop_display/core/display/playback_plan.dart';
import 'package:smart_shop_display/core/display/playback_screen.dart';
import 'package:smart_shop_display/core/display/store_display_settings.dart';
import 'package:smart_shop_display/core/identity/display_identity.dart';
import 'package:smart_shop_display/core/localization/app_translations.dart';
import 'package:smart_shop_display/core/storage/media_storage_bootstrap.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';
import 'package:smart_shop_display/main.dart';
import 'package:smart_shop_display/test/fakes/fake_media_storage_adapter.dart';

class _Identity implements DisplayIdentityProvider {
  @override
  Future<DisplayIdentity> loadIdentity() async =>
      DisplayIdentity(ownerId: 'owner-test', screenId: 'screen-test');
}

const _productJson =
    '[{"name":"منتج اختبار","price":75,"currency":"MAD","imagePaths":[]}]';

MediaAssetDescriptor _asset(String id) => MediaAssetDescriptor(
  assetId: id,
  ownerId: 'owner-test',
  sha256: 'a' * 64,
  mimeType: 'image/jpeg',
  extension: 'jpg',
  byteSize: 12,
  relativePath: 'blobs/aa/${'a' * 64}.jpg',
  state: MediaAssetState.verified,
  createdAt: DateTime.utc(2026, 12, 30),
);

Widget _app({
  MediaStorageBootstrap? bootstrap,
}) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: AppTranslations.supportedLocales,
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: DashboardScreen(
    mediaStorageBootstrap: bootstrap,
    identityProvider: _Identity(),
    loadPlayback: (_) async => ActivePlaylistPlaybackResult(
      status: ActivePlaylistPlaybackStatus.noActivePlaylist,
      items: const <PlaybackPlanItem>[],
    ),
  ),
);

Future<void> _openCard(WidgetTester tester, String key) async {
  await tester.tap(find.byType(NavigationDestination).first);
  await tester.pumpAndSettle();
  final card = find.byKey(ValueKey(key));
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({
    'smart_shop_display_products_v1': _productJson,
    StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
  }));

  testWidgets(
    'home, editor, display section and settings have no layout overflow at 320, 390 and 480 logical pixels',
    (tester) async {
      for (final width in [320.0, 390.0, 480.0]) {
        tester.view.physicalSize = Size(width, 850);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(_app());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Home overflow at width $width');

        await tester.tap(find.byKey(const ValueKey('home-display-preview-tap-target')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('editor-name-bar')), findsOneWidget);
        expect(find.byKey(const ValueKey('editor-price-bar')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Editor overflow at width $width');
        await tester.tap(find.text('حفظ'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(NavigationDestination).at(1));
        await tester.pumpAndSettle();
        expect(find.text('محتوى العرض'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Display overflow at width $width');

        await tester.tap(find.byType(NavigationDestination).at(3));
        await tester.pumpAndSettle();
        expect(find.byKey(const PageStorageKey('settings-section')), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Settings overflow at width $width');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  testWidgets('editor selects and moves only the selected bar and supports size and arrow controls',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-display-preview-tap-target')));
    await tester.pumpAndSettle();

    final nameBar = find.byKey(const ValueKey('editor-name-bar'));
    final priceBar = find.byKey(const ValueKey('editor-price-bar'));
    final nameBefore = tester.getRect(nameBar);
    final priceBefore = tester.getRect(priceBar);
    await tester.longPress(nameBar);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('يمين'));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar), isNot(nameBefore));
    expect(tester.getRect(priceBar), priceBefore);

    final movedBefore = tester.getRect(nameBar);
    await tester.drag(nameBar, const Offset(24, 18));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar).center.dx, greaterThan(movedBefore.center.dx));
    expect(tester.getRect(priceBar), priceBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('editor cancel discards changes and save persists independent bars',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-display-preview-tap-target')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await tester.pumpAndSettle();
    var preferences = await SharedPreferences.getInstance();
    var restored = await StoreDisplaySettings.load(preferences);
    expect(restored.productNameBar.scale, 1.0);

    await tester.tap(find.byKey(const ValueKey('home-display-preview-tap-target')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    preferences = await SharedPreferences.getInstance();
    restored = await StoreDisplaySettings.load(preferences);
    expect(restored.productNameBar.scale, greaterThan(1.0));
    expect(restored.productPriceBar.scale, 1.0);
  });

  testWidgets('media library supports selection, activation and deletion of an inactive asset',
      (tester) async {
    final adapter = FakeMediaStorageAdapter();
    adapter.seedAssetForTest(_asset('media-one'));
    final bootstrap = MediaStorageBootstrap(port: adapter);
    await tester.pumpWidget(_app(bootstrap: bootstrap));
    await tester.pumpAndSettle();
    await _openCard(tester, 'home-card-media');

    expect(find.byKey(const ValueKey('media-asset-media-one')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('media-asset-media-one')));
    await tester.pumpAndSettle();
    expect(find.text('عرض المحدد'), findsOneWidget);
    await tester.tap(find.text('عرض المحدد'));
    await tester.pumpAndSettle();
    expect(adapter.playlistActivationCallCount, 1);
    expect(adapter.lastPlaylistItems, hasLength(1));
    expect(adapter.lastPlaylistItems!.single.assetId, 'media-one');

    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    expect(adapter.committedAssetCount, 0);
    expect(find.byKey(const ValueKey('media-asset-media-one')), findsNothing);
  });

  testWidgets('product playlists support create, activate, add and remove products, and delete',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _openCard(tester, 'home-card-playlists');

    await tester.tap(find.text('إنشاء قائمة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'قائمة الاختبار');
    await tester.tap(find.text('حفظ').last);
    await tester.pumpAndSettle();
    expect(find.text('قائمة الاختبار'), findsOneWidget);

    await tester.tap(find.text('قائمة الاختبار'));
    await tester.pumpAndSettle();
    final productChoice = find.widgetWithText(CheckboxListTile, 'منتج اختبار');
    expect(productChoice, findsOneWidget);
    await tester.tap(productChoice);
    await tester.pumpAndSettle();
    var preferences = await SharedPreferences.getInstance();
    var saved = preferences.getString('smart_shop_display_playlists_v1')!;
    final decoded = jsonDecode(saved) as List<dynamic>;
    final savedList = decoded.single as Map<String, dynamic>;
    expect(savedList['productKeys'], isNotEmpty);

    await tester.tap(productChoice);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف').last);
    await tester.pumpAndSettle();
    preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('smart_shop_display_playlists_v1'), '[]');
    expect(find.text('قائمة الاختبار'), findsNothing);
  });

  testWidgets('playback top bar remains within the top safe area and style variants render',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final style in StoreTopBarStyle.values) {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppTranslations.supportedLocales,
        localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate],
        home: PlaybackScreen(
          items: const [],
          baseDirectory: '/unused',
          storeSettings: StoreDisplaySettings(
            storeName: 'متجر الاختبار',
            showStoreName: true,
            showClock: true,
            showGregorianDate: true,
            showWeather: false,
            showPrayerTimes: false,
            topBarStyle: style,
          ),
          itemBuilder: (_, __) => const SizedBox.shrink(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('متجر الاختبار'), findsOneWidget);
      expect(tester.getTopLeft(find.text('متجر الاختبار')).dy, lessThan(100));
      expect(tester.takeException(), isNull, reason: 'Top bar style $style overflow');
    }
  });
}
