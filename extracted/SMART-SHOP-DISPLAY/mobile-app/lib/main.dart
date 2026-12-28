import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/display/active_playlist_playback_loader.dart';
import 'core/display/playback_screen.dart';
import 'core/identity/display_identity.dart';
import 'core/identity/local_display_identity_provider.dart';
import 'core/storage/local_image_import_service.dart';
import 'core/storage/local_image_playlist_service.dart';
import 'core/storage/media_storage_bootstrap.dart';
import 'core/storage/storage_models.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final mediaStorageBootstrap = MediaStorageBootstrap();
  unawaited(mediaStorageBootstrap.startRecovery());
  runApp(
    SmartShopDisplayApp(mediaStorageBootstrap: mediaStorageBootstrap),
  );
}

class Product {
  Product({required this.name, required this.price, required this.currency, this.promoPrice});
  final String name;
  final double price;
  final String currency;
  final double? promoPrice;
}

typedef DashboardPlaybackLoader = Future<ActivePlaylistPlaybackResult>
    Function(DisplayIdentity identity);

typedef DashboardImageImportAndActivate = Future<MediaActivatedPlaylist?>
    Function({required String ownerId, required String screenId});

class SmartShopDisplayApp extends StatelessWidget {
  const SmartShopDisplayApp({
    super.key,
    this.mediaStorageBootstrap,
  });

  final MediaStorageBootstrap? mediaStorageBootstrap;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SMART SHOP DISPLAY', debugShowCheckedModeBanner: false,
    supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
    localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
    locale: const Locale('ar'), theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: DashboardScreen(mediaStorageBootstrap: mediaStorageBootstrap),
  );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    this.mediaStorageBootstrap,
    this.identityProvider,
    this.loadPlayback,
    this.importAndActivateImages,
  });

  final MediaStorageBootstrap? mediaStorageBootstrap;
  final DisplayIdentityProvider? identityProvider;
  final DashboardPlaybackLoader? loadPlayback;
  final DashboardImageImportAndActivate? importAndActivateImages;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final List<Product> products = [
    Product(name: 'قميص رجالي', price: 180, currency: 'MAD', promoPrice: 149),
    Product(name: 'سروال كلاسيكي', price: 220, currency: 'MAD'),
  ];

  late final DisplayIdentityProvider _identityProvider =
      widget.identityProvider ?? LocalDisplayIdentityProvider();

  bool _isLoadingPlayback = false;
  bool _isImportingImages = false;

  Future<ActivePlaylistPlaybackResult> _loadPlayback(
    DisplayIdentity identity,
  ) {
    final injectedLoader = widget.loadPlayback;
    if (injectedLoader != null) {
      return injectedLoader(identity);
    }

    final bootstrap = widget.mediaStorageBootstrap;
    if (bootstrap == null) {
      throw StateError('Media storage is not configured.');
    }

    final loader = ActivePlaylistPlaybackLoader(
      bootstrap.service.getActivePlaylist,
    );
    return loader.load(
      ownerId: identity.ownerId,
      screenId: identity.screenId,
    );
  }

  Future<MediaActivatedPlaylist?> _importAndActivateImages({
    required String ownerId,
    required String screenId,
  }) {
    final injectedImporter = widget.importAndActivateImages;
    if (injectedImporter != null) {
      return injectedImporter(ownerId: ownerId, screenId: screenId);
    }

    final bootstrap = widget.mediaStorageBootstrap;
    if (bootstrap == null) {
      throw StateError('Media storage is not configured.');
    }

    final importService = LocalImageImportService(
      storeMediaStream: bootstrap.service.storeMediaStream,
    );
    final playlistService = LocalImagePlaylistService(
      importImages: importService.importImages,
      createAndActivatePlaylist: bootstrap.service.createAndActivatePlaylist,
    );
    return playlistService.importAndActivate(
      ownerId: ownerId,
      screenId: screenId,
    );
  }

  Future<void> _importImagesForDisplay() async {
    if (_isImportingImages) return;
    setState(() => _isImportingImages = true);

    try {
      final identity = await _identityProvider.loadIdentity();
      if (!mounted) return;

      final result = await _importAndActivateImages(
        ownerId: identity.ownerId,
        screenId: identity.screenId,
      );
      if (!mounted) return;

      _showImportMessage(
        result == null
            ? 'لم يتم اختيار صور'
            : 'تم إنشاء قائمة العرض وتفعيلها',
      );
    } catch (_) {
      if (!mounted) return;
      _showImportMessage('تعذر استيراد الصور');
    } finally {
      if (mounted) {
        setState(() => _isImportingImages = false);
      }
    }
  }

  void _showImportMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _startPlayback() async {
    if (_isLoadingPlayback) return;
    setState(() => _isLoadingPlayback = true);

    try {
      final identity = await _identityProvider.loadIdentity();
      if (!mounted) return;

      final result = await _loadPlayback(identity);
      if (!mounted) return;

      switch (result.status) {
        case ActivePlaylistPlaybackStatus.ready:
          final baseDirectory = result.baseDirectory;
          if (baseDirectory == null) {
            throw StateError('Ready playback result has no base directory.');
          }
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PlaybackScreen(
                items: result.items,
                baseDirectory: baseDirectory,
              ),
            ),
          );
          break;
        case ActivePlaylistPlaybackStatus.noActivePlaylist:
          _showPlaybackMessage('لا توجد قائمة عرض نشطة بعد');
          break;
        case ActivePlaylistPlaybackStatus.emptyPlaylist:
          _showPlaybackMessage('قائمة العرض النشطة فارغة');
          break;
        case ActivePlaylistPlaybackStatus.noVisualItems:
          _showPlaybackMessage('لا توجد صور أو فيديوهات قابلة للعرض');
          break;
      }
    } catch (_) {
      if (!mounted) return;
      _showPlaybackMessage('تعذر تحميل قائمة العرض، حاول مرة أخرى');
    } finally {
      if (mounted) {
        setState(() => _isLoadingPlayback = false);
      }
    }
  }

  void _showPlaybackMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> addProduct() async {
    final name = TextEditingController();
    final price = TextEditingController();
    final result = await showDialog<Product>(context: context, builder: (context) => AlertDialog(
      title: const Text('إضافة منتج'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'اسم المنتج')),
        TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر بالدرهم')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(onPressed: () { final value = double.tryParse(price.text.replaceAll(',', '.')); if (name.text.trim().isNotEmpty && value != null && value > 0) Navigator.pop(context, Product(name: name.text.trim(), price: value, currency: 'MAD')); }, child: const Text('إضافة'))],
    ));
    if (result != null && mounted) setState(() => products.add(result));
  }

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    appBar: AppBar(title: const Text('SMART SHOP DISPLAY'), actions: [IconButton(onPressed: addProduct, icon: const Icon(Icons.add_box_outlined), tooltip: 'إضافة منتج')]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: ListTile(leading: const Icon(Icons.storefront), title: const Text('متجري'), subtitle: const Text('وضع تجريبي محلي — لم يتم ربط Firebase'))),
      Card(child: ListTile(leading: const Icon(Icons.tv), title: const Text('الشاشات'), subtitle: const Text('لا توجد شاشة مقترنة بعد'))),
      Card(
        child: ListTile(
          leading: const Icon(Icons.play_circle_outline),
          title: const Text('تشغيل قائمة العرض النشطة'),
          trailing: _isLoadingPlayback
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.play_arrow),
          enabled: !_isLoadingPlayback,
          onTap: _isLoadingPlayback ? null : _startPlayback,
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.add_photo_alternate_outlined),
          title: const Text('استيراد صور للعرض'),
          subtitle: const Text('اختر صوراً من المعرض لإنشاء قائمة عرض جديدة'),
          trailing: _isImportingImages
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.image_outlined),
          enabled: !_isImportingImages,
          onTap: _isImportingImages ? null : _importImagesForDisplay,
        ),
      ),
      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('كتالوج المنتجات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
      ...products.map((product) => Card(child: ListTile(leading: const Icon(Icons.inventory_2_outlined), title: Text(product.name), subtitle: Text(product.promoPrice == null ? '${product.price.toStringAsFixed(2)} ${product.currency}' : '${product.promoPrice!.toStringAsFixed(2)} ${product.currency}  •  قبل التخفيض ${product.price.toStringAsFixed(2)}'), trailing: const Icon(Icons.drag_handle)))),
      const SizedBox(height: 12),
      const Card(child: ListTile(leading: Icon(Icons.sync), title: Text('المزامنة'), subtitle: Text('غير متصلة — البيانات الحالية تجريبية ومؤقتة'))),
    ]),
    floatingActionButton: FloatingActionButton.extended(onPressed: addProduct, icon: const Icon(Icons.add), label: const Text('إضافة منتج')),
  ));
}
