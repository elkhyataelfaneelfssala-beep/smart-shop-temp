import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  Map<String, Object?> toJson() => {
    'name': name,
    'price': price,
    'currency': currency,
    'promoPrice': promoPrice,
  };

  factory Product.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final price = json['price'];
    final currency = json['currency'];
    final promoPrice = json['promoPrice'];
    if (name is! String || price is! num || currency is! String ||
        (promoPrice != null && promoPrice is! num)) {
      throw const FormatException('Invalid saved product');
    }
    return Product(
      name: name,
      price: price.toDouble(),
      currency: currency,
      promoPrice: (promoPrice as num?)?.toDouble(),
    );
  }
}

class _EditProductDialog extends StatefulWidget {
  const _EditProductDialog({required this.product});

  final Product product;

  @override
  State<_EditProductDialog> createState() => _EditProductDialogState();
}

class _EditProductDialogState extends State<_EditProductDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _promoPriceController;
  String? _validationMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.product.name);
    _priceController =
        TextEditingController(text: widget.product.price.toString());
    _promoPriceController = TextEditingController(
      text: widget.product.promoPrice?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _promoPriceController.dispose();
    super.dispose();
  }

  void _save() {
    final original = double.tryParse(
      _priceController.text.trim().replaceAll(',', '.'),
    );
    final discountedText = _promoPriceController.text.trim();
    final discounted = discountedText.isEmpty
        ? null
        : double.tryParse(discountedText.replaceAll(',', '.'));
    String? error;
    if (_nameController.text.trim().isEmpty) {
      error = 'اسم المنتج مطلوب';
    } else if (original == null || original <= 0) {
      error = 'السعر قبل التخفيض يجب أن يكون رقماً أكبر من صفر';
    } else if (discountedText.isNotEmpty &&
        (discounted == null || discounted <= 0)) {
      error = 'السعر بعد التخفيض يجب أن يكون رقماً أكبر من صفر';
    } else if (discounted != null && discounted >= original) {
      error = 'السعر بعد التخفيض يجب أن يكون أقل من السعر قبل التخفيض';
    }

    if (error != null) {
      setState(() => _validationMessage = error);
      return;
    }

    Navigator.of(context).pop(
      Product(
        name: _nameController.text.trim(),
        price: original!,
        currency: 'MAD',
        promoPrice: discounted,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('تعديل المنتج'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _nameController,
          decoration: const InputDecoration(labelText: 'اسم المنتج'),
        ),
        TextField(
          controller: _priceController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'السعر قبل التخفيض'),
        ),
        TextField(
          controller: _promoPriceController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'السعر بعد التخفيض (اختياري)',
          ),
        ),
        if (_validationMessage != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _validationMessage!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('إلغاء'),
      ),
      FilledButton(
        onPressed: _save,
        child: const Text('حفظ'),
      ),
    ],
  );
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
  static const String productsStorageKey = 'smart_shop_display_products_v1';

  List<Product> products = _demoProducts();

  static List<Product> _demoProducts() => [
    Product(name: 'قميص رجالي', price: 180, currency: 'MAD', promoPrice: 149),
    Product(name: 'سروال كلاسيكي', price: 220, currency: 'MAD'),
  ];

  @override
  void initState() {
    super.initState();
    _loadSavedProducts();
  }

  Future<void> _loadSavedProducts() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(productsStorageKey);
      if (saved == null) return;
      final decoded = jsonDecode(saved);
      if (decoded is! List) throw const FormatException('Invalid products');
      final loaded = decoded.map((item) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Invalid product');
        }
        return Product.fromJson(item);
      }).toList(growable: true);
      if (!mounted) return;
      setState(() => products = loaded);
    } catch (_) {
      if (mounted) _showProductMessage('تعذر تحميل المنتجات المحفوظة');
    }
  }

  Future<bool> _persistProducts(List<Product> updated) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = jsonEncode(updated.map((product) => product.toJson()).toList());
      final saved = await preferences.setString(productsStorageKey, encoded);
      if (!saved) throw StateError('Product preferences save failed');
      return true;
    } catch (_) {
      if (mounted) _showProductMessage('تعذر حفظ المنتجات، لم يتم تغيير القائمة');
      return false;
    }
  }

  void _showProductMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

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
    try {
      final result = await showDialog<Product>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('إضافة منتج'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'اسم المنتج')),
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'السعر قبل التخفيض')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              final value = double.tryParse(price.text.trim().replaceAll(',', '.'));
              if (name.text.trim().isEmpty || value == null || value <= 0) {
                _showProductMessage('أدخل اسماً وسعراً صحيحين أكبر من صفر');
                return;
              }
              Navigator.pop(dialogContext, Product(name: name.text.trim(), price: value, currency: 'MAD'));
            }, child: const Text('إضافة')),
          ],
        ),
      );
      if (result == null || !mounted) return;
      final updated = [...products, result];
      if (await _persistProducts(updated) && mounted) {
        setState(() => products = updated);
      }
    } finally {
      name.dispose();
      price.dispose();
    }
  }

  Future<void> _editProduct(int index, Product current) async {
    final result = await showDialog<Product>(
      context: context,
      builder: (_) => _EditProductDialog(product: current),
    );
    if (result == null || !mounted) return;
    final updated = [...products];
    updated[index] = result;
    if (await _persistProducts(updated) && mounted) {
      setState(() => products = updated);
    }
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
      ...products.asMap().entries.map((entry) { final product = entry.value; return Card(child: ListTile(leading: const Icon(Icons.inventory_2_outlined), title: Text(product.name), subtitle: Text(product.promoPrice == null ? '${product.price.toStringAsFixed(2)} ${product.currency}' : '${product.promoPrice!.toStringAsFixed(2)} ${product.currency}  •  قبل التخفيض ${product.price.toStringAsFixed(2)}'), trailing: const Icon(Icons.edit_outlined), onTap: () => _editProduct(entry.key, product))); }),
      const SizedBox(height: 12),
      const Card(child: ListTile(leading: Icon(Icons.sync), title: Text('المزامنة'), subtitle: Text('غير متصلة — البيانات الحالية تجريبية ومؤقتة'))),
    ]),
    floatingActionButton: FloatingActionButton.extended(onPressed: addProduct, icon: const Icon(Icons.add), label: const Text('إضافة منتج')),
  ));
}
