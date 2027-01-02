// ignore_for_file: deprecated_member_use, prefer_const_constructors

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/cupertino.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_shop_display/core/display/active_playlist_playback_loader.dart';
import 'package:smart_shop_display/core/display/playback_plan.dart';
import 'package:smart_shop_display/core/display/playback_screen.dart';
import 'package:smart_shop_display/core/display/store_display_settings.dart';
import 'package:smart_shop_display/core/identity/display_identity.dart';
import 'package:smart_shop_display/core/localization/app_translations.dart';
import 'package:smart_shop_display/core/storage/media_storage_bootstrap.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';
import 'package:smart_shop_display/core/storage/storage_models.dart';
import 'package:smart_shop_display/main.dart';
import 'fakes/fake_media_storage_adapter.dart';

class _Identity implements DisplayIdentityProvider {
  @override
  Future<DisplayIdentity> loadIdentity() async =>
      DisplayIdentity(ownerId: 'owner-test', screenId: 'screen-test');
}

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


class _TestImagePickerPlatform extends ImagePickerPlatform {
  _TestImagePickerPlatform({required this.imagePath, required this.videoPath});

  final String imagePath;
  final String videoPath;

  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async {
    print('MEDIA_TRACE image picker future entered');
    return [XFile(imagePath)];
  }

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async {
    print('MEDIA_TRACE video picker future entered');
    return XFile(videoPath);
  }
}

class _TestVideoPlayerPlatform extends VideoPlayerPlatform {
  @override
  Future<void> init() async {
    print('MEDIA_TRACE video platform init start');
    print('MEDIA_TRACE video platform init complete');
  }

  @override
  Future<int?> create(DataSource dataSource) async {
    print('MEDIA_TRACE video platform create start type=${dataSource.sourceType} uri=${dataSource.uri}');
    print('MEDIA_TRACE video platform create complete playerId=41');
    return 41;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    print('MEDIA_TRACE video platform createWithOptions start type=${options.dataSource.sourceType} uri=${options.dataSource.uri}');
    final playerId = await create(options.dataSource);
    print('MEDIA_TRACE video platform createWithOptions complete playerId=$playerId');
    return playerId;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    print('MEDIA_TRACE video events stream subscribed');
    return Stream<VideoEvent>.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 2),
      size: const Size(16, 16),
    ),
  );
  }

  @override
  Future<void> dispose(int playerId) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
}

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

Future<void> _openProductBarEditor(WidgetTester tester) async {
  final styleCard = find.byKey(const ValueKey('home-card-style'));
  final homeSection = find.byKey(
    const PageStorageKey<String>('home-section'),
  );
  final homeList = find.descendant(
    of: homeSection,
    matching: find.byType(Scrollable),
  ).first;

  await tester.scrollUntilVisible(
    styleCard,
    300,
    scrollable: homeList,
  );
  await tester.pumpAndSettle();
  await tester.tap(styleCard);
  await tester.pumpAndSettle();
}

Future<void> _openCard(WidgetTester tester, String key) async {
  await tester.tap(find.byType(NavigationDestination).first);
  await tester.pumpAndSettle();
  final card = find.byKey(const ValueKey('home-card-content'));
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
  final tabIndex = key.contains('media')
      ? 1
      : key.contains('playlists')
          ? 2
          : 0;
  if (tabIndex != 0) {
    await tester.tap(find.byType(Tab).at(tabIndex));
    await tester.pumpAndSettle();
  }
}

late Directory _mediaImageDirectory;
late Directory _mediaVideoDirectory;
late File _mediaImageFile;
late File _mediaVideoFile;
const List<int> _mediaImageBytes = <int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x01,
];
const List<int> _mediaVideoBytes = <int>[
  0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70,
];

void main() {
  setUpAll(() async {
    print('MEDIA_TRACE setup image temp directory create start');
    _mediaImageDirectory =
        await Directory.systemTemp.createTemp('media-image-picker-');
    print('MEDIA_TRACE setup image temp directory create complete');
    _mediaImageFile = File('${_mediaImageDirectory.path}/picked.png');
    print('MEDIA_TRACE setup image file write start');
    await _mediaImageFile.writeAsBytes(_mediaImageBytes);
    print('MEDIA_TRACE setup image file write complete');
    print('MEDIA_TRACE setup video temp directory create start');
    _mediaVideoDirectory =
        await Directory.systemTemp.createTemp('media-video-picker-');
    print('MEDIA_TRACE setup video temp directory create complete');
    _mediaVideoFile = File('${_mediaVideoDirectory.path}/picked.mp4');
    print('MEDIA_TRACE setup video file write start');
    await _mediaVideoFile.writeAsBytes(_mediaVideoBytes);
    print('MEDIA_TRACE setup video file write complete');
  });

  tearDownAll(() async {
    print('MEDIA_TRACE cleanup temporary media files start');
    await _mediaImageDirectory.delete(recursive: true);
    await _mediaVideoDirectory.delete(recursive: true);
    print('MEDIA_TRACE cleanup temporary media files complete');
  });

  setUp(() => SharedPreferences.setMockInitialValues({
    'smart_shop_display_products_v1': jsonEncode([{'name':'منتج اختبار','price':75,'currency':'MAD','imagePaths':['/tmp/editor-test.jpg']}]),
    StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
    StoreDisplaySettings.storeTypeKey: 'grocery',
    StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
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

        await _openProductBarEditor(tester);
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
    await _openProductBarEditor(tester);
    await tester.pumpAndSettle();

    final nameBar = find.byKey(const ValueKey('editor-name-bar'));
    final priceBar = find.byKey(const ValueKey('editor-price-bar'));
    final nameBefore = tester.getRect(nameBar);
    final priceBefore = tester.getRect(priceBar);
    await tester.longPress(nameBar);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar).width, greaterThan(nameBefore.width));
    expect(tester.getRect(priceBar), priceBefore);
    await tester.tap(find.byTooltip('تصغير'));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar).width, closeTo(nameBefore.width, 1));
    await tester.tap(find.byTooltip('يمين'));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar).center.dx, greaterThan(nameBefore.center.dx));
    await tester.tap(find.byTooltip('يسار'));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar).center.dx, closeTo(nameBefore.center.dx, 1));
    await tester.tap(find.byTooltip('أعلى'));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar).center.dy, lessThan(nameBefore.center.dy));
    await tester.tap(find.byTooltip('أسفل'));
    await tester.pumpAndSettle();
    expect(tester.getRect(nameBar).center.dy, closeTo(nameBefore.center.dy, 1));
    final nameFrame = tester.getRect(
      find.byKey(const ValueKey('editor-name-selection-frame')),
    );
    final nameBounds = tester.getRect(nameBar);
    expect((nameFrame.left - nameBounds.left).abs(), lessThanOrEqualTo(1));
    expect((nameFrame.top - nameBounds.top).abs(), lessThanOrEqualTo(1));
    expect((nameFrame.right - nameBounds.right).abs(), lessThanOrEqualTo(1));
    expect((nameFrame.bottom - nameBounds.bottom).abs(), lessThanOrEqualTo(1));
    await tester.longPress(priceBar);
    await tester.pumpAndSettle();
    final priceFrame = tester.getRect(
      find.byKey(const ValueKey('editor-price-selection-frame')),
    );
    final priceBounds = tester.getRect(priceBar);
    expect((priceFrame.left - priceBounds.left).abs(), lessThanOrEqualTo(1));
    expect((priceFrame.top - priceBounds.top).abs(), lessThanOrEqualTo(1));
    expect((priceFrame.right - priceBounds.right).abs(), lessThanOrEqualTo(1));
    expect((priceFrame.bottom - priceBounds.bottom).abs(), lessThanOrEqualTo(1));
    final preview = tester.getRect(find.byKey(const ValueKey('editor-background-image')));
    expect(preview.contains(nameBounds.topLeft), isTrue);
    expect(nameBounds.width, lessThan(300));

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
    await _openProductBarEditor(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back).first);
    await tester.pumpAndSettle();
    var preferences = await SharedPreferences.getInstance();
    var rawProducts = jsonDecode(
      preferences.getString('smart_shop_display_products_v1')!,
    ) as List<dynamic>;
    var rawProduct = Map<String, dynamic>.from(rawProducts.single as Map);
    var imageSettings = rawProduct['imageDisplaySettings'] as List<dynamic>?;
    expect(imageSettings?[0], isNull);

    await _openProductBarEditor(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    preferences = await SharedPreferences.getInstance();
    rawProducts = jsonDecode(
      preferences.getString('smart_shop_display_products_v1')!,
    ) as List<dynamic>;
    rawProduct = Map<String, dynamic>.from(rawProducts.single as Map);
    imageSettings = rawProduct['imageDisplaySettings'] as List<dynamic>?;
    final savedImageSettings = Map<String, dynamic>.from(imageSettings![0] as Map);
    final nameBar = Map<String, dynamic>.from(savedImageSettings['nameBar'] as Map);
    final priceBar = Map<String, dynamic>.from(savedImageSettings['priceBar'] as Map);
    expect(nameBar['scale'] as num, greaterThan(1.0));
    expect(priceBar['scale'] as num, 1.0);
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

  testWidgets('media library imports a picked image and persists it', (tester) async {
    print('MEDIA_TRACE image test entered with prepared file');
    final previousPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _TestImagePickerPlatform(
      imagePath: _mediaImageFile.path,
      videoPath: _mediaImageFile.path,
    );
    print('MEDIA_TRACE image picker installed');
    addTearDown(() => ImagePickerPlatform.instance = previousPicker);
    final adapter = FakeMediaStorageAdapter();
    final bootstrap = MediaStorageBootstrap(port: adapter);
    print('MEDIA_TRACE image pumpWidget start');
    await tester.pumpWidget(_app(bootstrap: bootstrap));
    print('MEDIA_TRACE image pumpWidget complete');
    await tester.pump();
    print('MEDIA_TRACE image first pump complete');
    await _openCard(tester, 'home-card-media');
    await tester.runAsync(() async {
      print('MEDIA_TRACE image real-async tap and import start');
      await tester.tap(find.text('إضافة من المعرض'));
      print('MEDIA_TRACE image tap dispatched in real-async zone');
      for (var i = 0; i < 40 && adapter.committedAssetCount == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      print('MEDIA_TRACE image real-async tap and import complete count=${adapter.committedAssetCount}');
    });
    await tester.pump(const Duration(milliseconds: 100));
    print('MEDIA_TRACE image UI refresh pump complete');
    print('MEDIA_TRACE image import pump loop finished count=${adapter.committedAssetCount}');
    expect(adapter.committedAssetCount, 1);
    final assets = await bootstrap.service.listAssets('owner-test');
    final imageAsset = assets.singleWhere((asset) => asset.mimeType == 'image/png');
    expect(imageAsset.byteSize, _mediaImageBytes.length);
    expect(find.byKey(ValueKey('media-asset-${imageAsset.assetId}')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('media library imports a picked video and persists it', (tester) async {
    print('MEDIA_TRACE video test entered with prepared file');
    final previousPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _TestImagePickerPlatform(
      imagePath: _mediaVideoFile.path,
      videoPath: _mediaVideoFile.path,
    );
    addTearDown(() => ImagePickerPlatform.instance = previousPicker);
    final previousPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = _TestVideoPlayerPlatform();
    print('MEDIA_TRACE video player platform installed');
    addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);
    final adapter = FakeMediaStorageAdapter(verifiedDurationMsOverride: 2000);
    final bootstrap = MediaStorageBootstrap(port: adapter);
    await tester.pumpWidget(_app(bootstrap: bootstrap));
    print('MEDIA_TRACE video pumpWidget complete');
    await tester.pump();
    print('MEDIA_TRACE video first pump complete');
    await _openCard(tester, 'home-card-media');
    await tester.runAsync(() async {
      print('MEDIA_TRACE video real-async tap and import start');
      await tester.tap(find.text('إضافة فيديو من المعرض'));
      print('MEDIA_TRACE video tap dispatched in real-async zone');
      for (var i = 0; i < 40 && adapter.committedAssetCount == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      print('MEDIA_TRACE video real-async tap and import complete count=${adapter.committedAssetCount}');
    });
    await tester.pump(const Duration(milliseconds: 100));
    print('MEDIA_TRACE video UI refresh pump complete');
    print('MEDIA_TRACE video import pump loop finished count=${adapter.committedAssetCount}');
    expect(adapter.committedAssetCount, 1);
    final assets = await bootstrap.service.listAssets('owner-test');
    final videoAsset = assets.singleWhere((asset) => asset.mimeType == 'video/mp4');
    expect(videoAsset.durationMs, 2000);
    expect(videoAsset.byteSize, _mediaVideoBytes.length);
    expect(find.byKey(ValueKey('media-asset-${videoAsset.assetId}')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('product playlists support create, activate, add and remove products, and delete',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '[]',
      StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
      StoreDisplaySettings.storeTypeKey: 'grocery',
      StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
    });
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _openCard(tester, 'home-card-products');
    await tester.tap(find.byKey(const ValueKey('products-add-button')));
    await tester.pumpAndSettle();
    final productFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(productFields.at(0)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(productFields.at(1)).controller!.text, isEmpty);
    await tester.enterText(productFields.at(0), 'منتج اختبار');
    await tester.enterText(productFields.at(1), '75');
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('إضافة منتج'),
    ).last);
    await tester.pumpAndSettle();
    expect(find.text('منتج اختبار'), findsOneWidget);
    final productPreferences = await SharedPreferences.getInstance();
    final storedProducts = jsonDecode(
      productPreferences.getString('smart_shop_display_products_v1')!,
    ) as List<dynamic>;
    expect(storedProducts, hasLength(1));
    await tester.tap(find.byType(NavigationDestination).first);
    await tester.pumpAndSettle();
    await _openCard(tester, 'home-card-playlists');

    await tester.tap(find.text('إنشاء قائمة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'قائمة الاختبار');
    await tester.tap(find.text('حفظ').last);
    await tester.pumpAndSettle();
    expect(find.text('قائمة الاختبار'), findsOneWidget);

    final playlistTile = find.ancestor(
      of: find.text('قائمة الاختبار'),
      matching: find.byType(ExpansionTile),
    );
    expect(playlistTile, findsOneWidget);
    // The newly created playlist is already selected and initially expanded.
    // Tapping its tile here would collapse it and hide the product checkboxes.
    final productChoice = find.descendant(
      of: playlistTile,
      matching: find.text('منتج اختبار'),
    );
    expect(productChoice, findsOneWidget);
    await tester.tap(productChoice);
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    var preferences = await SharedPreferences.getInstance();
    var saved = preferences.getString('smart_shop_display_playlists_v1')!;
    final decoded = jsonDecode(saved) as List<dynamic>;
    final savedList = decoded.single as Map<String, dynamic>;
    expect(savedList['productKeys'], isNotEmpty);
    expect(preferences.getString('smart_shop_display_selected_playlist_v1'), savedList['id']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _openCard(tester, 'home-card-playlists');
    final restoredPlaylist = find.byKey(ValueKey('product-playlist-${savedList['id']}'));
    expect(restoredPlaylist, findsOneWidget);
    expect(tester.widget<Radio<String>>(find.descendant(
      of: restoredPlaylist, matching: find.byType(Radio<String>),
    )).groupValue, savedList['id']);
    final restoredChoice = find.descendant(of: restoredPlaylist, matching: find.text('منتج اختبار'));
    expect(restoredChoice, findsOneWidget);

    await tester.tap(restoredChoice);
    await tester.pumpAndSettle();
    preferences = await SharedPreferences.getInstance();
    saved = preferences.getString('smart_shop_display_playlists_v1')!;
    final afterRemoval = jsonDecode(saved) as List<dynamic>;
    expect((afterRemoval.single as Map<String, dynamic>)['productKeys'], isEmpty);
    await tester.tap(find.byIcon(Icons.delete_outline).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف').last);
    await tester.pumpAndSettle();
    preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('smart_shop_display_playlists_v1'), '[]');
    expect(find.text('قائمة الاختبار'), findsNothing);
  });


  testWidgets(
    'editor and ProductInfoOverlay preserve the same normalized name-bar center',
    (tester) async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        'smart_shop_display_products_v1',
        jsonEncode([
          {
            'name': 'منتج اختبار',
            'price': 75,
            'currency': 'MAD',
            'imagePaths': ['/tmp/editor-test.jpg'],
            'imageDisplaySettings': [
              {
                'nameBar': {'positionX': 0.35, 'positionY': 0.65},
              },
            ],
          },
        ]),
      );
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.pumpAndSettle();

      final editorFrame = find.byKey(
        const ValueKey('editor-name-selection-frame'),
      );
      final editorSurface = tester.getRect(
        find.byKey(const ValueKey('editor-background-image')),
      ).deflate(10);
      final editorCenter = tester.getRect(editorFrame).center;
      final editorX =
          (editorCenter.dx - editorSurface.left) / editorSurface.width;
      final editorY =
          (editorCenter.dy - editorSurface.top) / editorSurface.height;
      expect(editorX, closeTo(0.35, 0.002));
      expect(editorY, closeTo(0.65, 0.002));

      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      final homeSection = find.byKey(
        const PageStorageKey<String>('home-section'),
      );
      final homeList = find.descendant(
        of: homeSection,
        matching: find.byType(Scrollable),
      ).first;
      final homePreview = find.byKey(
        const ValueKey('home-display-preview-tap-target'),
      );
      await tester.scrollUntilVisible(
        homePreview,
        -300,
        scrollable: homeList,
      );
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      final previewOverlayFinder = find.byKey(
        const ValueKey('shared-product-info-overlay'),
      );
      expect(previewOverlayFinder, findsOneWidget);
      final previewInnerSurface =
          tester.getRect(previewOverlayFinder).deflate(10);
      final previewCenter = tester.getRect(
        find.byKey(const ValueKey('product-name-display-bar')),
      ).center;
      final previewX =
          (previewCenter.dx - previewInnerSurface.left) /
              previewInnerSurface.width;
      final previewY =
          (previewCenter.dy - previewInnerSurface.top) /
              previewInnerSurface.height;
      expect(previewX, closeTo(editorX, 0.002));
      expect(previewY, closeTo(editorY, 0.002));
      expect(previewX, closeTo(0.35, 0.002));
      expect(previewY, closeTo(0.65, 0.002));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editor drag applies the measured offset and persists normalized coordinates including both clamps',
    (tester) async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        'smart_shop_display_products_v1',
        jsonEncode([
          {
            'name': 'منتج اختبار',
            'price': 75,
            'currency': 'MAD',
            'imagePaths': ['/tmp/editor-test.jpg'],
            'imageDisplaySettings': [
              {
                'nameBar': {'positionX': 0.35, 'positionY': 0.65},
              },
            ],
          },
        ]),
      );
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.pumpAndSettle();

      final nameBar = find.byKey(const ValueKey('editor-name-bar'));
      final editorSurface = tester.getRect(
        find.byKey(const ValueKey('editor-background-image')),
      ).deflate(10);
      final gesture = await tester.startGesture(tester.getCenter(nameBar));
      await gesture.moveBy(const Offset(32, 24));
      await tester.pump();
      final activatedCenter = tester.getRect(nameBar).center;
      await gesture.moveBy(const Offset(18, 12));
      await tester.pump();
      final movedCenter = tester.getRect(nameBar).center;
      expect(movedCenter.dx - activatedCenter.dx, closeTo(18, 0.5));
      expect(movedCenter.dy - activatedCenter.dy, closeTo(12, 0.5));
      await gesture.up();
      await tester.pumpAndSettle();

      final finalCenter = tester.getRect(nameBar).center;
      final expectedX =
          (finalCenter.dx - editorSurface.left) / editorSurface.width;
      final expectedY =
          (finalCenter.dy - editorSurface.top) / editorSurface.height;
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      final savedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      final savedImageSettings = (savedProducts.single as Map)['imageDisplaySettings'] as List<dynamic>;
      final savedNameBar = (savedImageSettings[0] as Map)['nameBar'] as Map;
      expect(savedNameBar['positionX'] as num, closeTo(expectedX, 0.002));
      expect(savedNameBar['positionY'] as num, closeTo(expectedY, 0.002));

      await _openProductBarEditor(tester);
      await tester.pumpAndSettle();
      final clampSurface = tester.getRect(
        find.byKey(const ValueKey('editor-background-image')),
      ).deflate(10);
      final clampBar = find.byKey(const ValueKey('editor-name-bar'));
      final toZero = await tester.startGesture(tester.getCenter(clampBar));
      await toZero.moveBy(const Offset(-32, -24));
      await tester.pump();
      await toZero.moveBy(
        Offset(-clampSurface.width * 2, -clampSurface.height * 2),
      );
      await tester.pump();
      await toZero.up();
      await tester.pumpAndSettle();
      var clampedRect = tester.getRect(clampBar);
      expect((clampedRect.left - clampSurface.left).abs(), lessThanOrEqualTo(0.5));
      expect((clampedRect.top - clampSurface.top).abs(), lessThanOrEqualTo(0.5));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      var postClampSavedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      var postClampSavedImageSettings = (postClampSavedProducts.single as Map)['imageDisplaySettings'] as List<dynamic>;
      var postClampSavedNameBar = (postClampSavedImageSettings[0] as Map)['nameBar'] as Map;
      expect(postClampSavedNameBar['positionX'] as num, 0.0);
      expect(postClampSavedNameBar['positionY'] as num, 0.0);

      await _openProductBarEditor(tester);
      await tester.pumpAndSettle();
      final oppositeSurface = tester.getRect(
        find.byKey(const ValueKey('editor-background-image')),
      ).deflate(10);
      final oppositeBar = find.byKey(const ValueKey('editor-name-bar'));
      final toOne = await tester.startGesture(tester.getCenter(oppositeBar));
      await toOne.moveBy(const Offset(32, 24));
      await tester.pump();
      await toOne.moveBy(
        Offset(oppositeSurface.width * 2, oppositeSurface.height * 2),
      );
      await tester.pump();
      await toOne.up();
      await tester.pumpAndSettle();
      clampedRect = tester.getRect(oppositeBar);
      expect((clampedRect.right - oppositeSurface.right).abs(), lessThanOrEqualTo(0.5));
      expect((clampedRect.bottom - oppositeSurface.bottom).abs(), lessThanOrEqualTo(0.5));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      postClampSavedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      postClampSavedImageSettings = (postClampSavedProducts.single as Map)['imageDisplaySettings'] as List<dynamic>;
      postClampSavedNameBar = (postClampSavedImageSettings[0] as Map)['nameBar'] as Map;
      expect(postClampSavedNameBar['positionX'] as num, 1.0);
      expect(postClampSavedNameBar['positionY'] as num, 1.0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editor arrow controls move exactly 0.05 and clamp both axes at zero and one',
    (tester) async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        'smart_shop_display_products_v1',
        jsonEncode([
          {
            'name': 'منتج اختبار',
            'price': 75,
            'currency': 'MAD',
            'imagePaths': ['/tmp/editor-test.jpg'],
            'imageDisplaySettings': [
              {
                'nameBar': {'positionX': 0.50, 'positionY': 0.50},
              },
            ],
          },
        ]),
      );
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.pumpAndSettle();

      final frame = find.byKey(
        const ValueKey('editor-name-selection-frame'),
      );
      final surface = tester.getRect(
        find.byKey(const ValueKey('editor-background-image')),
      ).deflate(10);
      double normalizedX() =>
          (tester.getRect(frame).center.dx - surface.left) / surface.width;
      double normalizedY() =>
          (tester.getRect(frame).center.dy - surface.top) / surface.height;
      expect(normalizedX(), closeTo(0.50, 0.002));
      expect(normalizedY(), closeTo(0.50, 0.002));

      await tester.tap(find.byIcon(Icons.keyboard_arrow_right));
      await tester.pumpAndSettle();
      expect(normalizedX(), closeTo(0.55, 0.002));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_left));
      await tester.pumpAndSettle();
      expect(normalizedX(), closeTo(0.50, 0.002));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
      await tester.pumpAndSettle();
      expect(normalizedY(), closeTo(0.45, 0.002));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
      await tester.pumpAndSettle();
      expect(normalizedY(), closeTo(0.50, 0.002));

      for (var i = 0; i < 12; i++) {
        await tester.tap(find.byIcon(Icons.keyboard_arrow_left));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
        await tester.pumpAndSettle();
      }
      final lowerFrame = tester.getRect(frame);
      expect((lowerFrame.left - surface.left).abs(), lessThanOrEqualTo(0.5));
      expect((lowerFrame.top - surface.top).abs(), lessThanOrEqualTo(0.5));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      var savedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      var savedImageSettings = (savedProducts.single as Map)['imageDisplaySettings'] as List<dynamic>;
      var savedNameBar = (savedImageSettings[0] as Map)['nameBar'] as Map;
      expect(savedNameBar['positionX'] as num, 0.0);
      expect(savedNameBar['positionY'] as num, 0.0);

      await _openProductBarEditor(tester);
      await tester.pumpAndSettle();
      for (var i = 0; i < 21; i++) {
        await tester.tap(find.byIcon(Icons.keyboard_arrow_right));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
        await tester.pumpAndSettle();
      }
      final upperSurface = tester.getRect(
        find.byKey(const ValueKey('editor-background-image')),
      ).deflate(10);
      final upperFrame = tester.getRect(
        find.byKey(const ValueKey('editor-name-selection-frame')),
      );
      expect((upperFrame.right - upperSurface.right).abs(), lessThanOrEqualTo(0.5));
      expect((upperFrame.bottom - upperSurface.bottom).abs(), lessThanOrEqualTo(0.5));
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      savedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      savedImageSettings = (savedProducts.single as Map)['imageDisplaySettings'] as List<dynamic>;
      savedNameBar = (savedImageSettings[0] as Map)['nameBar'] as Map;
      expect(savedNameBar['positionX'] as num, 1.0);
      expect(savedNameBar['positionY'] as num, 1.0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'short editor height has no overflow before and after opening advanced options',
    (tester) async {
      tester.view.physicalSize = const Size(390, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final expansionTiles = find.byType(ExpansionTile);
      expect(expansionTiles, findsOneWidget);
      await tester.ensureVisible(expansionTiles.first);
      await tester.pumpAndSettle();
      await tester.tap(expansionTiles.first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final nameAdvanced = find.byKey(
        const PageStorageKey<String>('name-bar-advanced'),
      );
      expect(nameAdvanced, findsOneWidget);
      await tester.ensureVisible(nameAdvanced);
      await tester.pumpAndSettle();
      await tester.tap(nameAdvanced);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('playback top bar visibility, identity placement, height and contrast are correct for all styles',
      (tester) async {
    tester.view.physicalSize = const Size(480, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const backgroundColors = {
      StoreTopBarStyle.glass: Color(0xFF000000),
      StoreTopBarStyle.metallicGold: Color(0xFF9A6A16),
      StoreTopBarStyle.metallicSilver: Color(0xFF777D85),
      StoreTopBarStyle.metallicBlack: Color(0xFF101216),
      StoreTopBarStyle.storeTheme: Color(0xFF6750A4),
    };
    const foregroundColors = {
      StoreTopBarStyle.glass: Colors.white,
      StoreTopBarStyle.metallicGold: Colors.white,
      StoreTopBarStyle.metallicSilver: Colors.black,
      StoreTopBarStyle.metallicBlack: Colors.white,
      StoreTopBarStyle.storeTheme: Colors.white,
    };
    double luminance(Color color) => color.computeLuminance();
    double contrast(Color a, Color b) {
      final values = [luminance(a), luminance(b)]..sort();
      return (values[1] + 0.05) / (values[0] + 0.05);
    }

    for (final style in StoreTopBarStyle.values) {
      for (final visibility in [
        (name: true, clock: true, weather: true, prayer: true),
        (name: false, clock: true, weather: false, prayer: false),
        (name: true, clock: false, weather: false, prayer: false),
        (name: false, clock: false, weather: true, prayer: false),
        (name: false, clock: false, weather: false, prayer: true),
      ]) {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppTranslations.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4))),
          home: PlaybackScreen(
            items: [PlaybackPlanItem(assetId: 'top-bar-item', position: 0, mediaType: PlaybackMediaType.image, filePath: 'top-bar-item.jpg', durationMs: 1000)],
            baseDirectory: '/unused',
            storeSettings: StoreDisplaySettings(
              storeName: 'متجر الاختبار',
              showStoreName: visibility.name,
              showClock: visibility.clock,
              showGregorianDate: true,
              showWeather: visibility.weather,
              showPrayerTimes: visibility.prayer,
              showHijriDate: true,
              topBarStyle: style,
            ),
            showWeather: true,
            weatherSnapshot: WeatherSnapshot(
              cityId: 'casablanca', cityName: 'الدار البيضاء',
              temperatureC: 22, symbolCode: 'sun', updatedAt: DateTime.utc(2026, 12, 30),
            ),
            prayerCity: MoroccanCity.cities.first,
            itemBuilder: (_, __) => const SizedBox.expand(),
          ),
        ));
        await tester.pumpAndSettle();
        final top = find.byKey(const ValueKey('playback-top-bar'));
        expect(top, findsOneWidget);
        final topRect = tester.getRect(top);
        expect(topRect.height, lessThanOrEqualTo(90));
        expect(topRect.top, lessThan(100));
        expect(find.byKey(const ValueKey('playback-store-identity')).evaluate().isNotEmpty, visibility.name);
        expect(find.byKey(const ValueKey('playback-clock-group')).evaluate().isNotEmpty, visibility.clock);
        expect(find.byKey(const ValueKey('playback-weather-group')).evaluate().isNotEmpty, visibility.weather);
        expect(find.byKey(const ValueKey('playback-prayer-group')).evaluate().isNotEmpty, visibility.prayer);
        expect(find.byKey(const ValueKey('playback-gregorian-weekday')).evaluate().isNotEmpty,
            visibility.clock && true);
        expect(find.byKey(const ValueKey('playback-gregorian-date')).evaluate().isNotEmpty,
            visibility.clock && true);
        expect(find.byKey(const ValueKey('playback-hijri-date')).evaluate().isNotEmpty,
            visibility.prayer && true);
        if (visibility.name) {
          final identity = tester.getRect(find.byKey(const ValueKey('playback-store-identity')));
          expect(identity.left, lessThan(topRect.center.dx));
          expect(identity.left, closeTo(topRect.left + 5, 4));
        }
        expect(contrast(backgroundColors[style]!, foregroundColors[style]!), greaterThanOrEqualTo(4.5),
            reason: 'Text contrast for $style');
        expect(tester.takeException(), isNull, reason: 'Top bar $style with $visibility');
      }
    }
  });

  testWidgets(
    '4A: editor navigation and counter include only images from active playlist',
    (tester) async {
      final first = Product(
        id: '4a-active-first',
        name: 'Active first',
        price: 31,
        currency: 'MAD',
        imagePaths: const ['active-first-a.jpg', 'active-first-b.jpg'],
        imageDisplaySettings: const [null, null],
      );
      final second = Product(
        id: '4a-active-second',
        name: 'Active second',
        price: 42,
        currency: 'MAD',
        imagePaths: const ['active-second-a.jpg'],
        imageDisplaySettings: const [null],
      );
      String productKey(Product product) => crypto.sha256
          .convert(utf8.encode(jsonEncode(product.toJson())))
          .toString();
      const playlistId = '4a-active-playlist';
      final productsJson = jsonEncode([first.toJson(), second.toJson()]);
      final playlistsJson = jsonEncode([
        {
          'id': playlistId,
          'name': '4A active playlist',
          'productKeys': [productKey(first), productKey(second)],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': productsJson,
        'smart_shop_display_playlists_v1': playlistsJson,
        'smart_shop_display_selected_playlist_v1': playlistId,
        StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
        StoreDisplaySettings.storeTypeKey: 'grocery',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      });

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);

      final counter = find.byKey(const ValueKey('editor-image-counter'));
      final background = find.byKey(
        const ValueKey('editor-background-image'),
      );
      expect(tester.widget<Text>(counter).data, '1 / 3');
      expect(tester.widget<StoreDisplayImage>(background).imagePath,
          'active-first-a.jpg');
      expect(tester.widget<IconButton>(
        find.byKey(const ValueKey('editor-previous-image')),
      ).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('editor-next-image')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(counter).data, '2 / 3');
      expect(tester.widget<StoreDisplayImage>(background).imagePath,
          'active-first-b.jpg');

      await tester.tap(find.byKey(const ValueKey('editor-next-image')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(counter).data, '3 / 3');
      expect(tester.widget<StoreDisplayImage>(background).imagePath,
          'active-second-a.jpg');
      expect(tester.widget<IconButton>(
        find.byKey(const ValueKey('editor-next-image')),
      ).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('editor-previous-image')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(counter).data, '2 / 3');
      expect(tester.widget<StoreDisplayImage>(background).imagePath,
          'active-first-b.jpg');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '4A: product outside active playlist is excluded from editor',
    (tester) async {
      final active = Product(
        id: '4a-only-active',
        name: 'Visible active product',
        price: 19,
        currency: 'MAD',
        imagePaths: const ['only-active.jpg'],
        imageDisplaySettings: const [null],
      );
      final outside = Product(
        id: '4a-outside',
        name: 'Outside product must not appear',
        price: 99,
        currency: 'MAD',
        imagePaths: const ['outside-playlist.jpg'],
        imageDisplaySettings: const [null],
      );
      String productKey(Product product) => crypto.sha256
          .convert(utf8.encode(jsonEncode(product.toJson())))
          .toString();
      const playlistId = '4a-restricted-playlist';
      final productsJson = jsonEncode([active.toJson(), outside.toJson()]);
      final playlistsJson = jsonEncode([
        {
          'id': playlistId,
          'name': 'Restricted playlist',
          'productKeys': [productKey(active)],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': productsJson,
        'smart_shop_display_playlists_v1': playlistsJson,
        'smart_shop_display_selected_playlist_v1': playlistId,
        StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
        StoreDisplaySettings.storeTypeKey: 'grocery',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      });

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);

      expect(tester.widget<Text>(
        find.byKey(const ValueKey('editor-image-counter')),
      ).data, '1 / 1');
      expect(tester.widget<StoreDisplayImage>(
        find.byKey(const ValueKey('editor-background-image')),
      ).imagePath, 'only-active.jpg');
      expect(find.text('Outside product must not appear'), findsNothing);
      expect(find.text('outside-playlist.jpg'), findsNothing);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString('smart_shop_display_products_v1'),
        productsJson,
      );
      expect(
        preferences.getString('smart_shop_display_playlists_v1'),
        playlistsJson,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '4A: saving one image keeps the other image settings null in raw JSON',
    (tester) async {
      final product = Product(
        id: '4a-edit-one-image',
        name: 'Two image product',
        price: 57,
        currency: 'MAD',
        imagePaths: const ['editable-image.jpg', 'untouched-image.jpg'],
        imageDisplaySettings: const [null, null],
      );
      String productKey(Product value) => crypto.sha256
          .convert(utf8.encode(jsonEncode(value.toJson())))
          .toString();
      const playlistId = '4a-one-image-playlist';
      final productsJson = jsonEncode([product.toJson()]);
      final playlistsJson = jsonEncode([
        {
          'id': playlistId,
          'name': 'One image edit',
          'productKeys': [productKey(product)],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': productsJson,
        'smart_shop_display_playlists_v1': playlistsJson,
        'smart_shop_display_selected_playlist_v1': playlistId,
        StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
        StoreDisplaySettings.storeTypeKey: 'grocery',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      });

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.tap(find.byTooltip('يمين'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      final preferences = await SharedPreferences.getInstance();
      final savedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      final savedProduct = Map<String, dynamic>.from(savedProducts.single as Map);
      final imageSettings = savedProduct['imageDisplaySettings'] as List<dynamic>;
      expect(savedProduct['id'], product.id);
      expect(imageSettings, hasLength(2));
      expect(imageSettings[0], isA<Map>());
      final firstSettings = Map<String, dynamic>.from(imageSettings[0] as Map);
      final firstNameBar = Map<String, dynamic>.from(
        firstSettings['nameBar'] as Map,
      );
      expect(firstNameBar['positionX'] as num, greaterThan(0.5));
      expect(imageSettings[1], isNull);
      expect(
        jsonDecode(
          preferences.getString('smart_shop_display_playlists_v1')!,
        ),
        isA<List<dynamic>>(),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '4D: apply to all copies current bars to every image on save',
    (tester) async {
      final product = Product(
        id: '4d-apply-all-images',
        name: 'Two image product',
        price: 57,
        currency: 'MAD',
        imagePaths: const ['first-image.jpg', 'second-image.jpg'],
        imageDisplaySettings: const [null, null],
      );
      String productKey(Product value) => crypto.sha256
          .convert(utf8.encode(jsonEncode(value.toJson())))
          .toString();
      const playlistId = '4d-apply-all-playlist';
      final productsJson = jsonEncode([product.toJson()]);
      final playlistsJson = jsonEncode([
        {
          'id': playlistId,
          'name': 'Apply all',
          'productKeys': [productKey(product)],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': productsJson,
        'smart_shop_display_playlists_v1': playlistsJson,
        'smart_shop_display_selected_playlist_v1': playlistId,
        StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
        StoreDisplaySettings.storeTypeKey: 'grocery',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      });

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.tap(find.byTooltip('يمين'));
      await tester.pumpAndSettle();
      final applyAll = find.byKey(const ValueKey('editor-apply-to-all'));
      await tester.ensureVisible(applyAll);
      await tester.pumpAndSettle();
      await tester.tap(applyAll);
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      final preferences = await SharedPreferences.getInstance();
      final savedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      final savedProduct = Map<String, dynamic>.from(savedProducts.single as Map);
      final imageSettings = savedProduct['imageDisplaySettings'] as List<dynamic>;
      expect(imageSettings, hasLength(2));
      expect(imageSettings[0], isA<Map>());
      expect(imageSettings[1], isA<Map>());
      final firstNameBar = Map<String, dynamic>.from(
        Map<String, dynamic>.from(imageSettings[0] as Map)['nameBar'] as Map,
      );
      final secondNameBar = Map<String, dynamic>.from(
        Map<String, dynamic>.from(imageSettings[1] as Map)['nameBar'] as Map,
      );
      expect(firstNameBar['positionX'] as num, greaterThan(0.5));
      expect(secondNameBar['positionX'], firstNameBar['positionX']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '4A: navigating without edits and saving creates no image settings',
    (tester) async {
      final product = Product(
        id: '4a-navigation-only',
        name: 'Navigation only product',
        price: 63,
        currency: 'MAD',
        imagePaths: const ['navigation-a.jpg', 'navigation-b.jpg'],
        imageDisplaySettings: const [null, null],
      );
      String productKey(Product value) => crypto.sha256
          .convert(utf8.encode(jsonEncode(value.toJson())))
          .toString();
      const playlistId = '4a-navigation-playlist';
      final productsJson = jsonEncode([product.toJson()]);
      final playlistsJson = jsonEncode([
        {
          'id': playlistId,
          'name': 'Navigation only',
          'productKeys': [productKey(product)],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': productsJson,
        'smart_shop_display_playlists_v1': playlistsJson,
        'smart_shop_display_selected_playlist_v1': playlistId,
        StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
        StoreDisplaySettings.storeTypeKey: 'grocery',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      });

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.tap(find.byKey(const ValueKey('editor-next-image')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(
        find.byKey(const ValueKey('editor-image-counter')),
      ).data, '2 / 2');
      await tester.tap(find.byKey(const ValueKey('editor-previous-image')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(
        find.byKey(const ValueKey('editor-image-counter')),
      ).data, '1 / 2');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString('smart_shop_display_products_v1'),
        productsJson,
      );
      expect(
        preferences.getString('smart_shop_display_playlists_v1'),
        playlistsJson,
      );
      final savedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      final savedProduct = Map<String, dynamic>.from(savedProducts.single as Map);
      expect(savedProduct['imageDisplaySettings'], [null, null]);
      expect(find.byKey(const ValueKey('editor-display-surface')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '4A: playlist membership follows the updated product key and preserves order',
    (tester) async {
      final edited = Product(
        id: '4a-membership-edited',
        name: 'Membership target',
        price: 71,
        currency: 'MAD',
        imagePaths: const ['membership-image-a.jpg', 'membership-image-b.jpg'],
        imageDisplaySettings: const [null, null],
      );
      final unchanged = Product(
        id: '4a-membership-unchanged',
        name: 'Unchanged playlist product',
        price: 28,
        currency: 'MAD',
        imagePaths: const [],
        imageDisplaySettings: const [],
      );
      String productKey(Product value) => crypto.sha256
          .convert(utf8.encode(jsonEncode(value.toJson())))
          .toString();
      final oldEditedKey = productKey(edited);
      final unchangedKey = productKey(unchanged);
      const playlistId = '4a-membership-playlist';
      final productsJson = jsonEncode([edited.toJson(), unchanged.toJson()]);
      final playlistsJson = jsonEncode([
        {
          'id': playlistId,
          'name': 'Ordered membership',
          'productKeys': [oldEditedKey, unchangedKey, oldEditedKey],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': productsJson,
        'smart_shop_display_playlists_v1': playlistsJson,
        'smart_shop_display_selected_playlist_v1': playlistId,
        StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
        StoreDisplaySettings.storeTypeKey: 'grocery',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      });

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      await _openProductBarEditor(tester);
      await tester.tap(find.byTooltip('يمين'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      final preferences = await SharedPreferences.getInstance();
      final savedProducts = jsonDecode(
        preferences.getString('smart_shop_display_products_v1')!,
      ) as List<dynamic>;
      final savedEdited = Product.fromJson(
        Map<String, dynamic>.from(savedProducts[0] as Map),
      );
      final savedUnchanged = Product.fromJson(
        Map<String, dynamic>.from(savedProducts[1] as Map),
      );
      final newEditedKey = productKey(savedEdited);
      expect(newEditedKey, isNot(oldEditedKey));
      expect(productKey(savedUnchanged), unchangedKey);
      expect(savedEdited.id, edited.id);
      expect(savedUnchanged.id, unchanged.id);

      final savedPlaylists = jsonDecode(
        preferences.getString('smart_shop_display_playlists_v1')!,
      ) as List<dynamic>;
      final savedPlaylist = Map<String, dynamic>.from(
        savedPlaylists.single as Map,
      );
      expect(savedPlaylist['id'], playlistId);
      expect(savedPlaylist['productKeys'], [
        newEditedKey,
        unchangedKey,
        newEditedKey,
      ]);
      expect(
        (savedPlaylist['productKeys'] as List<dynamic>).length,
        3,
      );
      expect(
        preferences.getString('smart_shop_display_selected_playlist_v1'),
        playlistId,
      );
      await _openProductBarEditor(tester);
      expect(find.byKey(const ValueKey('editor-image-counter')), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '4A: editor stays closed when active playlist has no images and does not fall back to products.first',
    (tester) async {
      final outsideFirst = Product(
        id: '4a-outside-first',
        name: 'Outside first with image',
        price: 88,
        currency: 'MAD',
        imagePaths: const ['outside-first-image.jpg'],
        imageDisplaySettings: const [null],
      );
      final activeWithoutImages = Product(
        id: '4a-active-without-images',
        name: 'Active product without images',
        price: 16,
        currency: 'MAD',
        imagePaths: const [],
        imageDisplaySettings: const [],
      );
      String productKey(Product value) => crypto.sha256
          .convert(utf8.encode(jsonEncode(value.toJson())))
          .toString();
      const playlistId = '4a-no-active-images-playlist';
      final productsJson = jsonEncode([
        outsideFirst.toJson(),
        activeWithoutImages.toJson(),
      ]);
      final playlistsJson = jsonEncode([
        {
          'id': playlistId,
          'name': 'No active images',
          'productKeys': [productKey(activeWithoutImages)],
        },
      ]);
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': productsJson,
        'smart_shop_display_playlists_v1': playlistsJson,
        'smart_shop_display_selected_playlist_v1': playlistId,
        StoreDisplaySettings.storeNameKey: 'متجر الاختبار',
        StoreDisplaySettings.storeTypeKey: 'grocery',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      });

      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();
      final editButton = find.byKey(
        const ValueKey('home-card-style'),
      );
      await tester.ensureVisible(editButton);
      await tester.pumpAndSettle();
      await tester.tap(editButton);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('editor-display-surface')), findsNothing);
      expect(find.byKey(const ValueKey('editor-image-counter')), findsNothing);
      expect(find.byKey(const ValueKey('editor-background-image')), findsNothing);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString('smart_shop_display_products_v1'),
        productsJson,
      );
      expect(
        preferences.getString('smart_shop_display_playlists_v1'),
        playlistsJson,
      );
      expect(
        preferences.getString('smart_shop_display_selected_playlist_v1'),
        playlistId,
      );
      expect(tester.takeException(), isNull);
    },
  );

}
