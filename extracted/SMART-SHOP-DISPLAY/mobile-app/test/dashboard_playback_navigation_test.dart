import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/core/display/active_playlist_playback_loader.dart';
import '../lib/core/display/playback_plan.dart';
import '../lib/core/display/playback_screen.dart';
import '../lib/core/identity/display_identity.dart';
import '../lib/core/storage/storage_models.dart';
import '../lib/core/storage/product_image_storage.dart';
import '../lib/main.dart';
import '../lib/core/localization/app_translations.dart';

class _FakeIdentityProvider implements DisplayIdentityProvider {
  _FakeIdentityProvider(this.identity);

  final DisplayIdentity identity;

  @override
  Future<DisplayIdentity> loadIdentity() async => identity;
}

final _identity = DisplayIdentity(ownerId: 'owner-test', screenId: 'screen-test');

class _FakeProductImageStorage extends ProductImageStorage {
  final List<Uint8List> savedBytes = [];
  final List<String> deletedPaths = [];

  @override
  Future<String> saveImage(Uint8List bytes) async {
    savedBytes.add(Uint8List.fromList(bytes));
    return '/fake/product-image-${savedBytes.length}.png';
  }

  @override
  Future<void> deleteImage(String? path) async {
    if (path != null) deletedPaths.add(path);
  }
}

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
  ProductImageStorage? productImageStorage,
}) =>
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppTranslations.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: DashboardScreen(
        identityProvider: _FakeIdentityProvider(_identity),
        loadPlayback: loadPlayback,
        importAndActivateImages: importAndActivateImages,
        productImageStorage: productImageStorage,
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

Future<void> _scrollUntilVisible(
  WidgetTester tester,
  Finder finder, {
  required String sectionKey,
}) async {
  final target = finder.toString();
  final isDisplayControl = target.contains('تشغيل العرض') ||
      target.contains('استيراد صور') ||
      target.contains('محتوى العرض');
  final isProduct = sectionKey == 'display-section' && !isDisplayControl;
  if (isProduct && sectionKey == 'display-section') {
    await tester.tap(find.byType(NavigationDestination).first);
    await tester.pumpAndSettle();
    final productsCard = find.byKey(const ValueKey('home-card-content'));
    await tester.ensureVisible(productsCard);
    await tester.pumpAndSettle();
    await tester.tap(productsCard);
    await tester.pumpAndSettle();
  }
  final resolvedSectionKey = isProduct && sectionKey == 'display-section'
      ? 'products-library-section'
      : sectionKey;
  final activeSection = find.byKey(PageStorageKey(resolvedSectionKey));
  final sectionScrollable = find.descendant(
    of: activeSection,
    matching: find.byType(Scrollable),
  ).first;
  expect(activeSection, findsOneWidget);
  expect(sectionScrollable, findsOneWidget);
  await tester.scrollUntilVisible(
    finder,
    300,
    scrollable: sectionScrollable,
  );
  await tester.pumpAndSettle();
}

Future<void> _openHomeCard(WidgetTester tester, String key) async {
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

Finder _editProductFields() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

Finder _editFieldByLabel(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void _mockMultiImagePicker(List<Object?> images) {
  const channel = MethodChannel('plugins.flutter.io/image_picker');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'pickMultiImage') return images;
    return null;
  });
}

void main() {
  test('migrates a legacy discounted product into current and old prices', () {
    final product = Product.fromJson({
      'name': 'حذاء قديم',
      'price': 320,
      'currency': 'MAD',
      'promoPrice': 275,
      'imagePaths': ['/catalog/shoe.jpg'],
    });

    expect(product.price, 275);
    expect(product.oldPrice, 320);
    expect(product.imagePaths, ['/catalog/shoe.jpg']);
    final saved = product.toJson();
    expect(saved['price'], 275);
    expect(saved['oldPrice'], 320);
    expect(saved.containsKey('promoPrice'), isFalse);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '[{"name":"منتج تجريبي","price":180,"currency":"MAD","promoPrice":149},{"name":"منتج ثان","price":220,"currency":"MAD"}]',
    });
  });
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

    await _openHomeCard(tester, 'home-card-media');
    await tester.tap(find.text('إضافة من المعرض'));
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

    await _openHomeCard(tester, 'home-card-media');
    await tester.tap(find.text('إضافة من المعرض'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(importCalls, 1);
    expect(find.text('لم يتم اختيار صور'), findsOneWidget);
  });


  testWidgets('shows the unified display action', (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('تشغيل العرض'), sectionKey: 'display-section');
    expect(find.text('تشغيل العرض'), findsOneWidget);
    expect(find.text('تشغيل قائمة العرض النشطة'), findsNothing);
  });

  testWidgets('opens unified playback when imported images are ready',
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

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('تشغيل العرض'), sectionKey: 'display-section');
    final startButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('تشغيل العرض'),
        matching: find.byType(FilledButton),
      ).first,
    );
    expect(startButton.onPressed, isNotNull);
    expect(find.text('لا توجد قائمة بعد، استورد صوراً أولاً'), findsNothing);
    await tester.tap(find.text('تشغيل العرض'));
    await tester.pumpAndSettle();

    expect(find.byType(PlaybackScreen), findsOneWidget);
  });

  testWidgets('first launch has an empty catalog and a localized empty product name field', (tester) async {
    SharedPreferences.setMockInitialValues({'smart_shop_display_products_v1': '[]'});
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async => _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    expect(find.text('منتج تجريبي'), findsNothing);
    expect(find.text('منتج ثان'), findsNothing);
    await _openHomeCard(tester, 'home-card-products');
    await tester.tap(find.byKey(const ValueKey('products-add-button')));
    await tester.pumpAndSettle();
    final nameField = tester.widget<TextField>(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)).first,
    );
    expect(nameField.controller!.text, isEmpty);
    expect(nameField.decoration!.hintText, 'إضافة اسم المنتج');
  });

  testWidgets('display content combines catalog products and imported advertising images', (tester) async {
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async => _result(
        ActivePlaylistPlaybackStatus.ready,
        baseDirectory: '/temporary/display-files',
        items: const [
          PlaybackPlanItem(
            assetId: 'ad-one',
            position: 0,
            mediaType: PlaybackMediaType.image,
            filePath: 'ads/ad-one.jpg',
            durationMs: null,
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    expect(find.text('محتوى العرض'), findsOneWidget);
    expect(find.text('منتج تجريبي'), findsOneWidget);
    expect(find.text('صورة إعلانية'), findsOneWidget);
    expect(find.byKey(const ValueKey('display-product-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('display-ad-ad-one')), findsOneWidget);
    expect(find.text('إضافة منتج'), findsNothing);
    expect(find.text('استيراد صور'), findsNothing);
    expect(find.text('المنتجات'), findsNothing);
  });

  testWidgets('plays catalog products when there is no imported playlist',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('تشغيل العرض'), sectionKey: 'display-section');
    await tester.tap(find.text('تشغيل العرض'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaybackScreen), findsOneWidget);
    expect(find.text('منتج تجريبي'), findsOneWidget);
  });

  testWidgets('shows the generic error message without navigation',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async => throw StateError('private file path'),
      ),
    );

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('تشغيل العرض'), sectionKey: 'display-section');
    await tester.tap(find.text('تشغيل العرض'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('تعذر تحميل قائمة العرض، حاول مرة أخرى'), findsOneWidget);
    expect(find.textContaining('private file path'), findsNothing);
    expect(find.byType(PlaybackScreen), findsNothing);
  });

  testWidgets('edit price field keeps meaningful decimal precision', (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"منتج عشري","price":85.5,"currency":"MAD","oldPrice":90.25}]',
    });
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج عشري'),
        sectionKey: 'display-section');
    await tester.tap(find.text('منتج عشري'));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(_editFieldByLabel('الثمن')).controller!.text,
        '85.5');
    expect(
        tester.widget<TextField>(_editFieldByLabel('الثمن القديم (اختياري)'))
            .controller!.text,
        '90.25');
  });

  testWidgets('edits a product with its current values and updates the catalog',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج تجريبي'), sectionKey: 'display-section');
    await tester.tap(find.text('منتج تجريبي'));
    await tester.pumpAndSettle();

    expect(find.text('تعديل المنتج'), findsOneWidget);
    final fields = tester.widgetList<TextField>(_editProductFields()).toList();
    expect(fields, hasLength(5));
    expect(tester.widget<TextField>(_editFieldByLabel('اسم المنتج')).controller!.text, 'منتج تجريبي');
    expect(tester.widget<TextField>(_editFieldByLabel('الثمن')).controller!.text, '149');
    expect(tester.widget<TextField>(_editFieldByLabel('الثمن القديم (اختياري)')).controller!.text, '180');

    await tester.enterText(_editFieldByLabel('اسم المنتج'), 'منتج معدل');
    await tester.enterText(_editFieldByLabel('الثمن'), '175');
    await tester.enterText(_editFieldByLabel('الثمن القديم (اختياري)'), '200');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(find.text('منتج معدل'), findsOneWidget);
    expect(find.text('منتج تجريبي'), findsNothing);
    expect(find.text('175 درهم'), findsOneWidget);
    expect(find.text('200 درهم'), findsOneWidget);
  });

  testWidgets('restores edited products from SharedPreferences after recreation',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج تجريبي'), sectionKey: 'display-section');
    await tester.tap(find.text('منتج تجريبي'));
    await tester.pumpAndSettle();
    await tester.enterText(_editFieldByLabel('اسم المنتج'), 'منتج محفوظ');
    await tester.enterText(_editFieldByLabel('الثمن'), '250');
    await tester.enterText(_editFieldByLabel('الثمن القديم (اختياري)'), '');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('تعديل المنتج'), findsNothing);
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج محفوظ'), sectionKey: 'display-section');

    expect(find.text('منتج محفوظ'), findsOneWidget);
    expect(find.text('250 درهم'), findsOneWidget);
    expect(find.text('منتج تجريبي'), findsNothing);
  });

  testWidgets('rejects an old price equal to or below the current price',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج تجريبي'), sectionKey: 'display-section');
    await tester.tap(find.text('منتج تجريبي'));
    await tester.pumpAndSettle();
    final catalogProductName = find.descendant(
      of: find.byType(ListTile),
      matching: find.text('منتج تجريبي'),
    );
    await tester.enterText(_editFieldByLabel('الثمن'), '180');
    await tester.enterText(_editFieldByLabel('الثمن القديم (اختياري)'), '180');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(find.text('الثمن القديم يجب أن يكون أكبر من الثمن'),
        findsOneWidget);
    expect(find.text('تعديل المنتج'), findsOneWidget);
    expect(catalogProductName, findsOneWidget);
    expect(find.text('149 درهم'), findsOneWidget);
    expect(tester.widget<TextField>(_editFieldByLabel('الثمن')).controller!.text, '180');

    await tester.enterText(_editFieldByLabel('الثمن القديم (اختياري)'), '170');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('الثمن القديم يجب أن يكون أكبر من الثمن'),
        findsOneWidget);
    expect(catalogProductName, findsOneWidget);
    expect(find.text('149 درهم'), findsOneWidget);
    expect(tester.widget<TextField>(_editFieldByLabel('الثمن القديم (اختياري)')).controller!.text, '170');
  });

  testWidgets('cancelling product edit leaves the catalog unchanged',
      (tester) async {
    await tester.pumpWidget(
      _dashboard(
        loadPlayback: (_) async =>
            _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج تجريبي'), sectionKey: 'display-section');
    await tester.tap(find.text('منتج تجريبي'));
    await tester.pumpAndSettle();
    await tester.enterText(_editProductFields().at(0), 'تغيير ملغى');
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(find.text('تعديل المنتج'), findsNothing);
    await tester.pump();

    await _scrollUntilVisible(tester, find.text('منتج تجريبي'), sectionKey: 'display-section');
    expect(find.text('منتج تجريبي'), findsOneWidget);
    expect(find.text('تغيير ملغى'), findsNothing);
    expect(find.text('149 درهم'), findsOneWidget);
  });


  testWidgets('deletes one product and preserves the remaining catalog after recreation',
      (tester) async {
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج تجريبي'),
        sectionKey: 'display-section');

    await tester.tap(find.byTooltip('حذف المنتج').first);
    await tester.pumpAndSettle();
    expect(find.text('حذف المنتج'), findsOneWidget);
    final confirmationDialog = find.byType(AlertDialog);
    expect(
      find.descendant(
        of: confirmationDialog,
        matching: find.textContaining('منتج تجريبي'),
      ),
      findsOneWidget,
    );
    final remainingCatalog = find.descendant(
      of: find.byKey(const PageStorageKey('products-library-section')),
      matching: find.text('منتج ثان'),
    );
    final deletedCatalogProduct = find.descendant(
      of: find.byKey(const PageStorageKey('products-library-section')),
      matching: find.text('منتج تجريبي'),
    );
    expect(deletedCatalogProduct, findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await tester.pumpAndSettle();

    expect(deletedCatalogProduct, findsNothing);
    expect(remainingCatalog, findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();

    final recreatedCatalog = find.byKey(const PageStorageKey('display-section'));
    expect(
      find.descendant(
        of: recreatedCatalog,
        matching: find.text('منتج تجريبي'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: recreatedCatalog,
        matching: find.text('منتج ثان'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('cancelling product deletion leaves the product unchanged',
      (tester) async {
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج تجريبي'),
        sectionKey: 'display-section');

    await tester.tap(find.byTooltip('حذف المنتج').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    expect(find.text('منتج تجريبي'), findsOneWidget);
    expect(find.text('منتج ثان'), findsOneWidget);
  });

  testWidgets('adds two products consecutively with fresh empty fields',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '[]',
    });
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await _openHomeCard(tester, 'home-card-products');

    Future<void> add(String name, String price) async {
      await tester.tap(find.byKey(const ValueKey('products-add-button')));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(fields.at(0)).controller!.text, isEmpty);
      expect(tester.widget<TextField>(fields.at(1)).controller!.text, isEmpty);
      await tester.enterText(fields.at(0), name);
      await tester.enterText(fields.at(1), price);
      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('إضافة منتج'),
      ).last);
      await tester.pumpAndSettle();
    }

    await add('منتج أول', '31');
    await add('منتج ثان', '42');

    expect(find.text('منتج أول'), findsOneWidget);
    expect(find.text('منتج ثان'), findsOneWidget);
  });

  testWidgets('cancelling product addition then reopening starts with empty fields',
      (tester) async {
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await _openHomeCard(tester, 'home-card-products');

    final addProductButton = find.byKey(const ValueKey('products-add-button'));
    await tester.ensureVisible(addProductButton);
    await tester.pumpAndSettle();
    await tester.tap(addProductButton);
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), 'قيمة مؤقتة');
    await tester.enterText(fields.at(1), '77');
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('products-add-button')));
    await tester.pumpAndSettle();
    final reopened = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(reopened.at(0)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(reopened.at(1)).controller!.text, isEmpty);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
  });


  testWidgets('editing a product then adding another uses fresh controllers',
      (tester) async {
    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('منتج تجريبي'),
        sectionKey: 'display-section');

    await tester.tap(find.text('منتج تجريبي'));
    await tester.pumpAndSettle();
    await tester.enterText(_editProductFields().at(0), 'اسم بعد التعديل');
    await tester.enterText(_editProductFields().at(1), '210');
    await tester.enterText(_editProductFields().at(2), '250');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    final addProductButton = find.byKey(const ValueKey('products-add-button'));
    expect(addProductButton, findsOneWidget);
    await tester.ensureVisible(addProductButton);
    await tester.pumpAndSettle();
    await tester.tap(addProductButton);
    await tester.pumpAndSettle();
    final addProductDialog = find.byType(AlertDialog);
    final fields = find.descendant(
      of: addProductDialog,
      matching: find.byType(TextField),
    );
    expect(
      find.descendant(
        of: addProductDialog,
        matching: find.text('إضافة منتج'),
      ),
      findsNWidgets(2),
    );
    expect(tester.widget<TextField>(fields.at(0)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(fields.at(1)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(fields.at(2)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(fields.at(3)).controller!.text, isEmpty);
    expect(tester.widget<TextField>(fields.at(4)).controller!.text, isEmpty);
    await tester.enterText(fields.at(0), 'منتج مستقل');
    await tester.enterText(fields.at(1), '55');
    await tester.tap(find.text('إضافة منتج').last);
    await tester.pumpAndSettle();

    expect(find.text('اسم بعد التعديل'), findsOneWidget);
    expect(find.text('منتج مستقل'), findsOneWidget);
    expect(find.text('منتج تجريبي'), findsNothing);
  });


  Future<void> openUnifiedDisplay(
    WidgetTester tester, {
    Future<ActivePlaylistPlaybackResult> Function(DisplayIdentity)? loadPlayback,
  }) async {
    await tester.pumpWidget(_dashboard(
      loadPlayback: loadPlayback ??
          (_) async => _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تشغيل العرض'));
    await tester.pumpAndSettle();
  }

  testWidgets('unified display renders a product with its image and price',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"حذاء العرض","price":320,"currency":"MAD","promoPrice":275,"imagePaths":["/catalog/shoe.jpg"]}]',
    });
    await openUnifiedDisplay(tester);

    expect(find.text('حذاء العرض'), findsOneWidget);
    expect(find.text('275 درهم'), findsOneWidget);
    expect(find.text('320 درهم'), findsOneWidget);
    expect(find.byKey(const ValueKey('/catalog/shoe.jpg')), findsOneWidget);
  });

  testWidgets('unified display rotates through catalog product images',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"حقيبة متعددة الصور","price":190,"currency":"MAD","imagePaths":["/catalog/bag-front.jpg","/catalog/bag-side.jpg","/catalog/bag-back.jpg"]}]',
    });
    await openUnifiedDisplay(tester);

    expect(find.byKey(const ValueKey('/catalog/bag-front.jpg')), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('/catalog/bag-side.jpg')), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('/catalog/bag-back.jpg')), findsOneWidget);
  });

  testWidgets('unified display keeps products without images visible',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"منتج بلا صورة","price":85,"currency":"MAD","imagePaths":[]}]',
    });
    await openUnifiedDisplay(tester);

    expect(find.text('منتج بلا صورة'), findsOneWidget);
    expect(find.text('85 درهم'), findsOneWidget);
    expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);
  });

  testWidgets('empty unified display button is disabled with guidance',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '[]',
    });
    await openUnifiedDisplay(tester);

    final startButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('تشغيل العرض'),
        matching: find.byType(FilledButton),
      ).first,
    );
    expect(startButton.onPressed, isNull);
    expect(
      find.text('أضف منتجاً أو استورد صوراً أولاً لتشغيل العرض'),
      findsOneWidget,
    );
  });



  testWidgets('unified display plays imported images when there are no products',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '[]',
    });
    await openUnifiedDisplay(
      tester,
      loadPlayback: (_) async => _result(
        ActivePlaylistPlaybackStatus.ready,
        baseDirectory: '/temporary/display-files',
        items: const [
          PlaybackPlanItem(
            assetId: 'imported-ad',
            position: 0,
            mediaType: PlaybackMediaType.image,
            filePath: 'ads/ad-one.jpg',
            durationMs: null,
          ),
        ],
      ),
    );

    expect(find.byType(PlaybackScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unified display includes products and imported images in sequence',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"منتج موحد","price":90,"currency":"MAD","imagePaths":["/catalog/item.jpg"]}]',
    });
    await openUnifiedDisplay(
      tester,
      loadPlayback: (_) async => _result(
        ActivePlaylistPlaybackStatus.ready,
        baseDirectory: '/temporary/display-files',
        items: const [
          PlaybackPlanItem(
            assetId: 'imported-ad',
            position: 0,
            mediaType: PlaybackMediaType.image,
            filePath: 'ads/ad-one.jpg',
            durationMs: null,
          ),
        ],
      ),
    );

    expect(find.text('منتج موحد'), findsOneWidget);
    expect(find.text('90 درهم'), findsOneWidget);
    expect(find.byKey(const ValueKey('/catalog/item.jpg')), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(PlaybackScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelling image selection leaves the product images unchanged',
      (tester) async {
    const productName = 'منتج صوره ثابتة';
    const existingImages = ['/existing/front.png', '/existing/back.png'];
    final originalProducts = [
      {
        'name': productName,
        'price': 120,
        'currency': 'MAD',
        'imagePaths': existingImages,
      },
    ];
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': jsonEncode(originalProducts),
    });
    _mockMultiImagePicker(const []);
    final storage = _FakeProductImageStorage();

    await tester.pumpWidget(_dashboard(
      loadPlayback: (_) async =>
          _result(ActivePlaylistPlaybackStatus.noActivePlaylist),
      productImageStorage: storage,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text(productName),
        sectionKey: 'display-section');
    await tester.tap(find.text(productName));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة صورة'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(storage.savedBytes, isEmpty);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    final savedProducts = jsonDecode(
      preferences.getString('smart_shop_display_products_v1')!,
    ) as List<dynamic>;
    final savedProduct = savedProducts.single as Map<String, dynamic>;
    expect(savedProducts, hasLength(1));
    expect(savedProduct['imagePaths'], existingImages);
    expect(savedProduct, originalProducts.single);
    expect(storage.deletedPaths, isEmpty);
  });

}
