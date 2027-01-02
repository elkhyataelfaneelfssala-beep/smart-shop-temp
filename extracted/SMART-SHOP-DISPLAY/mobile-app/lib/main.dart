import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:crop_your_image/crop_your_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import 'core/display/active_playlist_playback_loader.dart';
import 'core/display/playback_plan.dart';
import 'core/display/playback_screen.dart';
import 'core/display/product_info_overlay.dart';
import 'core/display/product_info_bar.dart';
import 'core/display/normalized_product_info_layout.dart';
import 'core/display/store_display_settings.dart';
import 'core/display/legacy_display_preferences_migration.dart';
import 'core/display/store_logo_storage.dart';
import 'core/prayer/moroccan_prayer_times.dart';
import 'core/identity/display_identity.dart';
import 'core/localization/app_translations.dart';
import 'core/products/product_images_draft.dart';
import 'core/identity/local_display_identity_provider.dart';
import 'core/storage/local_image_import_service.dart';
import 'core/storage/local_image_playlist_service.dart';
import 'core/storage/media_storage_bootstrap.dart';
import 'core/storage/product_image_storage.dart';
import 'core/storage/storage_models.dart';
import 'core/weather/weather_models.dart';
import 'core/weather/weather_repository.dart';

const double _productInfoOverlayInset = 10;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final mediaStorageBootstrap = MediaStorageBootstrap();
  unawaited(mediaStorageBootstrap.startRecovery());
  runApp(
    SmartShopDisplayApp(mediaStorageBootstrap: mediaStorageBootstrap),
  );
}

class Product {
  Product({
    String? id,
    required this.name,
    required this.price,
    required this.currency,
    this.oldPrice,
    this.unit,
    this.description,
    this.badge,
    List<String> imagePaths = const [],
    List<ProductImageDisplaySettings?> imageDisplaySettings = const [],
  }) : id = id ?? _newProductId(),
       imagePaths = List.unmodifiable(imagePaths),
       imageDisplaySettings = List.unmodifiable(
         _normalizeImageDisplaySettings(imagePaths, imageDisplaySettings),
       ) {
    if (imagePaths.length > 4 ||
        imagePaths.any((path) => path.trim().isEmpty)) {
      throw ArgumentError('A product can contain at most four valid images.');
    }
  }

  final String id;
  final String name;
  final double price;
  final String currency;
  final double? oldPrice;
  final String? unit;
  final String? description;
  final String? badge;
  final List<String> imagePaths;
  final List<ProductImageDisplaySettings?> imageDisplaySettings;

  static String _newProductId() => sha256
      .convert(utf8.encode(
        '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(Object())}',
      ))
      .toString();

  static List<ProductImageDisplaySettings?> _normalizeImageDisplaySettings(
    List<String> imagePaths,
    List<ProductImageDisplaySettings?> settings,
  ) => [
    for (var index = 0; index < imagePaths.length; index++)
      index < settings.length ? settings[index] : null,
  ];

  String? get mainImagePath => imagePaths.isEmpty ? null : imagePaths.first;

  Product copyWith({
    String? name,
    double? price,
    String? currency,
    double? oldPrice,
    String? unit,
    String? description,
    String? badge,
    List<String>? imagePaths,
    List<ProductImageDisplaySettings?>? imageDisplaySettings,
  }) => Product(
    id: id,
    name: name ?? this.name,
    price: price ?? this.price,
    currency: currency ?? this.currency,
    oldPrice: oldPrice ?? this.oldPrice,
    unit: unit ?? this.unit,
    description: description ?? this.description,
    badge: badge ?? this.badge,
    imagePaths: imagePaths ?? this.imagePaths,
    imageDisplaySettings: imageDisplaySettings ?? this.imageDisplaySettings,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'price': price,
    'currency': currency,
    'oldPrice': oldPrice,
    'unit': unit,
    'description': description,
    'badge': badge,
    'imagePaths': imagePaths,
    'imageDisplaySettings': [
      for (final settings in imageDisplaySettings) settings?.toJson(),
    ],
  };

  factory Product.fromJson(Map<String, dynamic> json) {
    final name = json['name'];
    final price = json['price'];
    final currency = json['currency'];
    final legacyPromoPrice = json['promoPrice'];
    final oldPrice = json['oldPrice'];
    final unit = json['unit'];
    final description = json['description'];
    final badge = json['badge'];
    final rawImages = json['imagePaths'] ?? const <dynamic>[];
    final rawImageSettings =
        json['imageDisplaySettings'] is List
            ? json['imageDisplaySettings'] as List
            : const <dynamic>[];
    final savedId = json['id'];
    if (name is! String || price is! num || currency is! String ||
        (savedId != null && (savedId is! String || savedId.isEmpty)) ||
        (legacyPromoPrice != null && legacyPromoPrice is! num) ||
        (oldPrice != null && oldPrice is! num) ||
        (unit != null && unit is! String) ||
        (description != null && description is! String) ||
        (badge != null && (badge is! String || !const {'offer', 'new', 'sold'}.contains(badge))) ||
        rawImages is! List || rawImages.length > 4 ||
        rawImages.any((path) => path is! String || path.trim().isEmpty)) {
      throw const FormatException('Invalid saved product');
    }
    final migratedPrice = (legacyPromoPrice as num?)?.toDouble() ?? price.toDouble();
    final migratedOldPrice = (oldPrice as num?)?.toDouble() ??
        (legacyPromoPrice == null ? null : price.toDouble());
    return Product(
      id: savedId as String?,
      name: name,
      price: migratedPrice,
      currency: currency,
      oldPrice: migratedOldPrice,
      unit: unit as String?,
      description: description as String?,
      badge: badge as String?,
      imagePaths: rawImages.cast<String>(),
      imageDisplaySettings: rawImageSettings.map((value) {
        if (value is Map) {
          return ProductImageDisplaySettings.fromJson(
            Map<String, dynamic>.from(value),
          );
        }
        return null;
      }).toList(),
    );
  }
}

class _ProductImagesEditor extends StatefulWidget {
  const _ProductImagesEditor({
    required this.initialPaths,
    required this.onChanged,
    this.storage,
    super.key,
  });

  final List<String> initialPaths;
  final ValueChanged<List<String>> onChanged;
  final ProductImageStorage? storage;

  @override
  State<_ProductImagesEditor> createState() => _ProductImagesEditorState();
}

class _ProductImagesEditorState extends State<_ProductImagesEditor> {
  final ImagePicker _picker = ImagePicker();
  late final ProductImageStorage _storage =
      widget.storage ?? ProductImageStorage();
  late final ProductImagesDraft _draft =
      ProductImagesDraft(initialPaths: widget.initialPaths);
  late List<String> _paths = _draft.paths;
  bool _committed = false;

  void commit() {
    _committed = true;
    _draft.commit();
  }

  Future<void> cleanupStaged() => _draft.cancel(_storage.deleteImage);

  Future<void> _addImage() async {
    final remaining = 4 - _paths.length;
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppTranslations.of(context).get('productImagesLimitReached'))),
      );
      return;
    }
    try {
      final picked = await _picker.pickMultiImage();
      if (picked.isEmpty || !mounted) return;
      final selection = selectProductImages(
        currentImages: _paths,
        selectedImages: picked,
      );
      final imageBytes = <Uint8List>[];
      for (final image in selection.acceptedImages) {
        imageBytes.add(await image.readAsBytes());
      }
      if (!mounted) return;
      for (final bytes in imageBytes) {
        await _draft.addImage(() => _storage.saveImage(bytes));
      }
      if (!mounted) return;
      setState(() => _paths = _draft.paths);
      widget.onChanged(_paths);
      if (selection.rejectedCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppTranslations.of(context).get('productImagesSelectionLimited')),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppTranslations.of(context).get('productImageOperationFailed'))),
        );
      }
    }
  }

  Future<void> _removeImage(String path) async {
    try {
      await _draft.removeImage(path, _storage.deleteImage);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppTranslations.of(context).get('productImageOperationFailed'))),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _paths = _draft.paths);
    widget.onChanged(_paths);
  }

  void _setMain(String path) {
    _draft.setMain(path);
    setState(() => _paths = _draft.paths);
    widget.onChanged(_paths);
  }

  @override
  void dispose() {
    if (!_committed) unawaited(cleanupStaged());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(t.get('productImagesCount')),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final path in _paths)
              SizedBox(
                width: 88,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(
                            File(path),
                            width: 88,
                            height: 76,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox(
                              width: 88, height: 76,
                              child: Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: t.get('removeProductImage'),
                            onPressed: () => _removeImage(path),
                            icon: const Icon(Icons.cancel, color: Colors.red),
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: _paths.first == path ? null : () => _setMain(path),
                      child: Text(
                        _paths.first == path ? t.get('productImage') : t.get('setMainProductImage'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            if (_paths.length < 4)
              OutlinedButton.icon(
                onPressed: _addImage,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: Text(t.get('addProductImage')),
              ),
          ],
        ),
      ],
    );
  }
}

class _AddProductDialog extends StatefulWidget {
  const _AddProductDialog({this.imageStorage});

  final ProductImageStorage? imageStorage;

  @override
  State<_AddProductDialog> createState() => _AddProductDialogState();
}

class _AddProductDialogState extends State<_AddProductDialog> {
  final GlobalKey<_ProductImagesEditorState> _imagesKey = GlobalKey<_ProductImagesEditorState>();
  List<String> _imagePaths = [];
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _oldPriceController;
  late final TextEditingController _unitController;
  late final TextEditingController _descriptionController;
  String? _badge;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _priceController = TextEditingController();
    _oldPriceController = TextEditingController();
    _unitController = TextEditingController();
    _descriptionController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _oldPriceController.dispose();
    _unitController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _submit() {
    final t = AppTranslations.of(context);
    final value = double.tryParse(
      _priceController.text.trim().replaceAll(',', '.'),
    );
    final oldText = _oldPriceController.text.trim();
    final oldPrice = oldText.isEmpty ? null : double.tryParse(oldText.replaceAll(',', '.'));
    if (_nameController.text.trim().isEmpty || value == null || value <= 0 ||
        (oldText.isNotEmpty && (oldPrice == null || oldPrice <= value))) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(t.get('addProductInvalid'))));
      return;
    }
    _imagesKey.currentState?.commit();
    Navigator.of(context).pop(Product(
      name: _nameController.text.trim(),
      price: value,
      currency: 'MAD',
      oldPrice: oldPrice,
      unit: _unitController.text.trim().isEmpty ? null : _unitController.text.trim(),
      description: _descriptionController.text.trim().isEmpty ? null : _descriptionController.text.trim(),
      badge: _badge,
      imagePaths: _imagePaths,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(t.get('addProduct')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            textDirection: Directionality.of(context),
            decoration: InputDecoration(hintText: t.get('productNameHint')),
          ),
          _ProductImagesEditor(
            key: _imagesKey,
            initialPaths: const [],
            onChanged: (paths) => _imagePaths = paths,
            storage: widget.imageStorage,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _priceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: t.get('productPrice')),
          ),
          TextField(controller: _oldPriceController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: t.get('oldPriceOptional'))),
          TextField(controller: _unitController, decoration: InputDecoration(labelText: t.get('unitOptional'))),
          TextField(controller: _descriptionController, maxLines: 2, decoration: InputDecoration(labelText: t.get('descriptionOptional'))),
          _ProductBadgeSelector(value: _badge, onChanged: (value) => setState(() => _badge = value)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.get('cancel')),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(t.get('addProduct')),
        ),
      ],
    );
  }
}

class _EditProductDialog extends StatefulWidget {
  const _EditProductDialog({required this.product, this.imageStorage});

  final Product product;
  final ProductImageStorage? imageStorage;

  @override
  State<_EditProductDialog> createState() => _EditProductDialogState();
}

class _EditProductDialogState extends State<_EditProductDialog> {
  final GlobalKey<_ProductImagesEditorState> _imagesKey = GlobalKey<_ProductImagesEditorState>();
  late List<String> _imagePaths;
  late final TextEditingController _nameController;
  late final TextEditingController _priceController;
  late final TextEditingController _oldPriceController;
  late final TextEditingController _unitController;
  late final TextEditingController _descriptionController;
  String? _validationMessage;
  String? _badge;

  @override
  void initState() {
    super.initState();
    _imagePaths = [...widget.product.imagePaths];
    _badge = widget.product.badge;
    _nameController = TextEditingController(text: widget.product.name);
    _priceController =
        TextEditingController(text: formatPriceNumber(widget.product.price));
    _oldPriceController = TextEditingController(text: widget.product.oldPrice == null ? '' : formatPriceNumber(widget.product.oldPrice!));
    _unitController = TextEditingController(text: widget.product.unit ?? '');
    _descriptionController = TextEditingController(text: widget.product.description ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _oldPriceController.dispose();
    _unitController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _save() {
    final original = double.tryParse(
      _priceController.text.trim().replaceAll(',', '.'),
    );
    final oldText = _oldPriceController.text.trim();
    final oldPrice = oldText.isEmpty ? null : double.tryParse(oldText.replaceAll(',', '.'));
    String? error;
    if (_nameController.text.trim().isEmpty) {
      error = AppTranslations.of(context).get('productNameRequired');
    } else if (original == null || original <= 0) {
      error = AppTranslations.of(context).get('priceBeforeInvalid');
    } else if (oldText.isNotEmpty && (oldPrice == null || oldPrice <= original)) {
      error = AppTranslations.of(context).get('oldPriceInvalid');
    }

    if (error != null) {
      setState(() => _validationMessage = error);
      return;
    }

    _imagesKey.currentState?.commit();
    Navigator.of(context).pop(
      Product(
        name: _nameController.text.trim(),
        price: original!,
        currency: 'MAD',
        oldPrice: oldPrice,
        unit: _unitController.text.trim().isEmpty ? null : _unitController.text.trim(),
        description: _descriptionController.text.trim().isEmpty ? null : _descriptionController.text.trim(),
        badge: _badge,
        imagePaths: _imagePaths,
        id: widget.product.id,
        imageDisplaySettings: _imagePaths.map((path) {
          final oldIndex = widget.product.imagePaths.indexOf(path);
          return oldIndex < 0
              ? null
              : widget.product.imageDisplaySettings[oldIndex];
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return AlertDialog(
    scrollable: true,
    title: Text(t.get('editProduct')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ProductImagesEditor(
          key: _imagesKey,
          initialPaths: widget.product.imagePaths,
          onChanged: (paths) => _imagePaths = paths,
          storage: widget.imageStorage,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _nameController,
          decoration: InputDecoration(labelText: t.get('productName')),
        ),
        TextField(
          controller: _priceController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: t.get('productPrice')),
        ),
        TextField(controller: _oldPriceController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: t.get('oldPriceOptional'))),
        TextField(controller: _unitController, decoration: InputDecoration(labelText: t.get('unitOptional'))),
        TextField(controller: _descriptionController, maxLines: 2, decoration: InputDecoration(labelText: t.get('descriptionOptional'))),
        _ProductBadgeSelector(value: _badge, onChanged: (value) => setState(() => _badge = value)),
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
        child: Text(t.get('cancel')),
      ),
      FilledButton(
        onPressed: _save,
        child: Text(t.get('save')),
      ),
    ],
  );
  }
}

class _ProductBadgeSelector extends StatelessWidget {
  const _ProductBadgeSelector({required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return DropdownButtonFormField<String?>(
      key: const ValueKey('product-badge-selector'),
      value: value,
      decoration: InputDecoration(labelText: t.get('productBadgeOptional')),
      items: [
        DropdownMenuItem<String?>(value: null, child: Text(t.get('badgeNone'))),
        for (final badge in const ['offer', 'new', 'sold'])
          DropdownMenuItem<String?>(value: badge, child: Text(t.get(_productBadgeKey(badge)))),
      ],
      onChanged: onChanged,
    );
  }
}

String _productBadgeKey(String badge) => switch (badge) {
  'offer' => 'badgeOffer',
  'new' => 'badgeNew',
  'sold' => 'badgeSold',
  _ => 'badgeNone',
};

class _ProductCatalogPlaybackScreen extends StatefulWidget {
  const _ProductCatalogPlaybackScreen({required this.products});

  final List<Product> products;

  @override
  State<_ProductCatalogPlaybackScreen> createState() =>
      _ProductCatalogPlaybackScreenState();
}

class _ProductCatalogPlaybackScreenState
    extends State<_ProductCatalogPlaybackScreen> {
  Timer? _rotationTimer;
  int _productIndex = 0;
  int _imageIndex = 0;

  @override
  void initState() {
    super.initState();
    if (widget.products.isNotEmpty) {
      _rotationTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!mounted || widget.products.isEmpty) return;
        setState(() {
          final images = widget.products[_productIndex].imagePaths;
          if (images.length > 1 && _imageIndex + 1 < images.length) {
            _imageIndex++;
          } else {
            _productIndex = (_productIndex + 1) % widget.products.length;
            _imageIndex = 0;
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _rotationTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    if (widget.products.isEmpty) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            t.get('catalogEmptyAddProduct'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 28),
          ),
        ),
      );
    }
    final product = widget.products[_productIndex];
    final imagePath = product.imagePaths.isEmpty
        ? null
        : product.imagePaths[_imageIndex.clamp(0, product.imagePaths.length - 1).toInt()];
    final currentPrice = product.price;
    final price = formatMoroccanPrice(currentPrice, Localizations.localeOf(context), unit: product.unit);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: imagePath == null
                        ? const Center(
                            child: Icon(Icons.inventory_2_outlined,
                                color: Colors.white70, size: 120),
                          )
                        : Image.file(
                            File(imagePath),
                            key: ValueKey(imagePath),
                            fit: BoxFit.contain,
                            width: double.infinity,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Icon(Icons.broken_image_outlined,
                                  color: Colors.white70, size: 100),
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 22),
                if (product.badge != null) Chip(label: Text(t.get(_productBadgeKey(product.badge!)))),
                Text(
                  product.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                Text(price,
                    style: const TextStyle(color: Colors.white, fontSize: 27)),
                if (product.oldPrice != null)
                  Text(
                    formatMoroccanPrice(product.oldPrice!, Localizations.localeOf(context)),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 18,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef DashboardPlaybackLoader = Future<ActivePlaylistPlaybackResult>
    Function(DisplayIdentity identity);

typedef DashboardImageImportAndActivate = Future<MediaActivatedPlaylist?>
    Function({required String ownerId, required String screenId});

class SmartShopDisplayApp extends StatefulWidget {
  const SmartShopDisplayApp({
    super.key,
    this.mediaStorageBootstrap,
  });

  final MediaStorageBootstrap? mediaStorageBootstrap;

  @override
  State<SmartShopDisplayApp> createState() => _SmartShopDisplayAppState();
}

class _SmartShopDisplayAppState extends State<SmartShopDisplayApp> {
  static const String localeStorageKey = 'smart_shop_display_locale_v1';
  Locale _locale = const Locale('ar');
  bool _storeTypeResolved = false;
  bool _needsStoreTypeSelection = true;

  @override
  void initState() {
    super.initState();
    _restoreLocale();
    _restoreStoreTypeSelection();
  }

  Future<void> _restoreStoreTypeSelection() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await LegacyDisplayPreferencesMigration.migrate(preferences);
      final selected = LegacyDisplayPreferencesMigration.readString(
        preferences,
        StoreDisplaySettings.storeTypeKey,
      );
      final completed = LegacyDisplayPreferencesMigration.readBool(
        preferences,
        StoreDisplaySettings.storeTypeSelectionCompletedKey,
        fallback: selected != null && selected != 'other',
      );
      if (!mounted) return;
      setState(() {
        _needsStoreTypeSelection = !completed;
        _storeTypeResolved = true;
      });
    } catch (_) {
      if (mounted) setState(() {
        _needsStoreTypeSelection = true;
        _storeTypeResolved = true;
      });
    }
  }

  Future<void> _selectStoreType(String type) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedType = await preferences.setString(
        StoreDisplaySettings.storeTypeKey,
        type,
      );
      final templateSaved = await StoreDisplaySettings.applyTemplateForStoreType(
        preferences,
        type,
      );
      final savedCompletion = await preferences.setBool(
        StoreDisplaySettings.storeTypeSelectionCompletedKey,
        true,
      );
      if (!savedType || !savedCompletion || !templateSaved) {
        throw StateError('Store type preference save failed');
      }
      if (mounted) setState(() => _needsStoreTypeSelection = false);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppTranslations.of(context).get('storeTypeSaveFailed')),
        ),
      );
    }
  }

  Future<void> _restoreLocale() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = LegacyDisplayPreferencesMigration.readString(preferences, localeStorageKey);
      if (!mounted || saved == null) return;
      if (!const {'ar', 'fr', 'en'}.contains(saved)) {
        await preferences.remove(localeStorageKey);
        return;
      }
      setState(() => _locale = Locale(saved));
    } catch (_) {
      // Keep Arabic as the safe default if stored preferences are unavailable.
    }
  }

  Future<void> _selectLocale(Locale locale) async {
    final code = locale.languageCode;
    if (!const {'ar', 'fr', 'en'}.contains(code)) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setString(localeStorageKey, code);
      if (!saved) throw StateError('Locale preference save failed');
      if (mounted) setState(() => _locale = Locale(code));
    } catch (_) {
      if (mounted) {
        final t = AppTranslations(_locale);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(t.get('genericOperationFailed')),
          ));
      }
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SMART SHOP DISPLAY',
    debugShowCheckedModeBanner: false,
    supportedLocales: AppTranslations.supportedLocales,
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    locale: _locale,
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: !_storeTypeResolved
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : _needsStoreTypeSelection
            ? _StoreTypeSelectionScreen(
                initialType: null,
                canCancel: false,
                onSelected: _selectStoreType,
              )
            : DashboardScreen(
                mediaStorageBootstrap: widget.mediaStorageBootstrap,
                onLocaleChanged: _selectLocale,
              ),
  );
}

class _StoreTypeSelectionScreen extends StatelessWidget {
  const _StoreTypeSelectionScreen({
    required this.initialType,
    required this.canCancel,
    required this.onSelected,
  });

  final String? initialType;
  final bool canCancel;
  final Future<void> Function(String type) onSelected;

  static IconData _iconFor(String value) => switch (value) {
    'grocery' => Icons.storefront,
    'butcher' => Icons.restaurant_menu,
    'produce' => Icons.eco,
    'fishmonger' => Icons.set_meal,
    'bakery' => Icons.bakery_dining,
    'cafe' => Icons.coffee,
    'restaurant' => Icons.restaurant,
    'juice_shop' => Icons.local_drink,
    'spices_natural' => Icons.spa,
    'mens_clothing' => Icons.checkroom,
    'womens_clothing' => Icons.woman,
    'kids_clothing' => Icons.child_care,
    'shoes_bags' => Icons.shopping_bag,
    'perfumes' => Icons.local_florist,
    'jewelry_watches' => Icons.diamond,
    'optical' => Icons.visibility,
    'barber_men' => Icons.content_cut,
    'beauty_salon' => Icons.face_retouching_natural,
    'tailoring' => Icons.design_services,
    'phones_electronics' => Icons.phone_iphone,
    'phone_repair' => Icons.build,
    'furniture' => Icons.chair,
    'decor' => Icons.home,
    'home_goods' => Icons.kitchen,
    'electrical_plumbing' => Icons.electrical_services,
    'books_stationery' => Icons.menu_book,
    'toys' => Icons.toys,
    'sports' => Icons.sports_soccer,
    'pharmacy' => Icons.local_pharmacy,
    'travel_tourism' => Icons.flight,
    'car_rental' => Icons.directions_car,
    'real_estate' => Icons.apartment,
    _ => Icons.category,
  };

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return PopScope(
      canPop: canCancel,
      child: Scaffold(
        appBar: AppBar(title: Text(t.get('storeTypeSelectionTitle'))),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t.get('storeTypeSelectionSubtitle'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 20),
                for (final category in StoreTypeCatalog.categories.entries) ...[
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 4,
                      bottom: 10,
                      top: 8,
                    ),
                    child: Text(
                      t.get(category.key),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  GridView.count(
                    key: ValueKey('store-type-category-${category.key}'),
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.18,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final type in category.value)
                        _StoreTypeCard(
                          key: ValueKey('store-type-${type.value}'),
                          label: t.get(type.translationKey),
                          icon: _iconFor(type.value),
                          selected: initialType == type.value,
                          onTap: () => onSelected(type.value),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StoreTypeCard extends StatelessWidget {
  const _StoreTypeCard({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final borderColor = selected ? Colors.green : colors.outlineVariant;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor, width: selected ? 3 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 38, color: selected ? Colors.green : colors.primary),
                    const SizedBox(height: 10),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (selected)
              const PositionedDirectional(
                top: 6,
                end: 6,
                child: Icon(Icons.check_circle, color: Colors.green, size: 22),
              ),
          ],
        ),
      ),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    this.mediaStorageBootstrap,
    this.identityProvider,
    this.loadPlayback,
    this.importAndActivateImages,
    this.onLocaleChanged,
    this.productImageStorage,
  });

  final MediaStorageBootstrap? mediaStorageBootstrap;
  final DisplayIdentityProvider? identityProvider;
  final DashboardPlaybackLoader? loadPlayback;
  final DashboardImageImportAndActivate? importAndActivateImages;
  final ValueChanged<Locale>? onLocaleChanged;
  final ProductImageStorage? productImageStorage;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const String productsStorageKey = 'smart_shop_display_products_v1';
  static const String playlistsStorageKey = 'smart_shop_display_playlists_v1';
  static const String selectedPlaylistStorageKey = 'smart_shop_display_selected_playlist_v1';
  static const String selectedMediaStorageKey = 'smart_shop_display_selected_media_v1';

  List<Map<String, dynamic>> _productPlaylists = [];
  String? _selectedProductPlaylistId;
  List<MediaAssetDescriptor> _mediaAssets = [];
  final Map<String, String> _resolvedMediaPaths = <String, String>{};
  Set<String> _selectedMediaAssetIds = {};
  bool _isLoadingMediaLibrary = false;

  String _productKey(Product product) =>
      sha256.convert(utf8.encode(jsonEncode(product.toJson()))).toString();

  Map<String, dynamic>? _selectedPlaylist() {
    for (final playlist in _productPlaylists) {
      if (playlist['id'] == _selectedProductPlaylistId) return playlist;
    }
    return null;
  }

  Future<void> _loadDailyCollections() async {
    final preferences = await SharedPreferences.getInstance();
    final rawPlaylists = LegacyDisplayPreferencesMigration.readString(preferences, playlistsStorageKey);
    final rawSelected = LegacyDisplayPreferencesMigration.readString(preferences, selectedPlaylistStorageKey);
    final rawMedia = LegacyDisplayPreferencesMigration.readStringList(preferences, selectedMediaStorageKey);
    final playlists = <Map<String, dynamic>>[];
    if (rawPlaylists != null) {
      final decoded = jsonDecode(rawPlaylists);
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is Map && entry['id'] is String && entry['name'] is String &&
              entry['productKeys'] is List) {
            playlists.add({
              'id': entry['id'] as String,
              'name': entry['name'] as String,
              'productKeys': (entry['productKeys'] as List).whereType<String>().toList(),
            });
          }
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _productPlaylists = playlists;
      _selectedProductPlaylistId = rawSelected;
      _selectedMediaAssetIds = rawMedia.toSet();
    });
  }

  Future<void> _persistProductPlaylists() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(playlistsStorageKey, jsonEncode(_productPlaylists));
    if (!saved) throw StateError('Product playlists could not be saved.');
  }

  Future<void> _createProductPlaylist() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _CreateProductPlaylistDialog(),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final id = 'list_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _productPlaylists = [..._productPlaylists, {'id': id, 'name': name, 'productKeys': <String>[]}];
      _selectedProductPlaylistId = id;
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      await _persistProductPlaylists();
      await preferences.setString(selectedPlaylistStorageKey, id);
    } catch (_) {
      if (mounted) _showProductMessage(AppTranslations.of(context).get('genericOperationFailed'));
    }
  }

  Future<void> _selectProductPlaylist(String? id) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (id == null) {
        await preferences.remove(selectedPlaylistStorageKey);
      } else {
        await preferences.setString(selectedPlaylistStorageKey, id);
      }
      if (mounted) setState(() => _selectedProductPlaylistId = id);
    } catch (_) {
      if (mounted) _showProductMessage(AppTranslations.of(context).get('genericOperationFailed'));
    }
  }

  Future<void> _deleteProductPlaylist(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppTranslations.of(context).get('playlistDelete')),
        content: Text(AppTranslations.of(context).get('playlistDeleteConfirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(AppTranslations.of(context).get('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(AppTranslations.of(context).get('deleteProductConfirm'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final updated = _productPlaylists.where((item) => item['id'] != id).toList();
    final nextSelected = _selectedProductPlaylistId == id ? null : _selectedProductPlaylistId;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(playlistsStorageKey, jsonEncode(updated));
      if (nextSelected == null) {
        await preferences.remove(selectedPlaylistStorageKey);
      } else {
        await preferences.setString(selectedPlaylistStorageKey, nextSelected);
      }
      if (mounted) setState(() {
        _productPlaylists = updated;
        _selectedProductPlaylistId = nextSelected;
      });
    } catch (_) {
      if (mounted) _showProductMessage(AppTranslations.of(context).get('genericOperationFailed'));
    }
  }

  Future<void> _toggleProductInPlaylist(String playlistId, Product product, bool selected) async {
    final key = _productKey(product);
    final updated = _productPlaylists.map((playlist) {
      if (playlist['id'] != playlistId) return playlist;
      final keys = List<String>.from(playlist['productKeys'] as List);
      if (selected && !keys.contains(key)) keys.add(key);
      if (!selected) keys.remove(key);
      return {...playlist, 'productKeys': keys};
    }).toList();
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(playlistsStorageKey, jsonEncode(updated));
      if (mounted) setState(() => _productPlaylists = updated);
    } catch (_) {
      if (mounted) _showProductMessage(AppTranslations.of(context).get('genericOperationFailed'));
    }
  }

  Future<void> _loadMediaLibrary() async {
    final bootstrap = widget.mediaStorageBootstrap;
    if (bootstrap == null) {
      if (mounted) setState(() => _mediaAssets = []);
      return;
    }
    if (_isLoadingMediaLibrary) return;
    setState(() => _isLoadingMediaLibrary = true);
    try {
      final identity = await _identityProvider.loadIdentity();
      final assets = await bootstrap.service.listAssets(identity.ownerId);
      final resolvedPaths = <String, String>{};
      for (final asset in assets) {
        if (!asset.mimeType.startsWith('image/') && !asset.mimeType.startsWith('video/')) continue;
        try {
          final resolved = await bootstrap.service.resolveAsset(identity.ownerId, asset.assetId);
          resolvedPaths[asset.assetId] = resolved.filePath;
        } catch (_) {
          // Keep the asset visible with an explicit unavailable preview state.
        }
      }
      final preferences = await SharedPreferences.getInstance();
      final selected = LegacyDisplayPreferencesMigration.readStringList(preferences, selectedMediaStorageKey);
      if (!mounted) return;
      setState(() {
        _mediaAssets = assets;
        _resolvedMediaPaths
          ..clear()
          ..addAll(resolvedPaths);
        _selectedMediaAssetIds = selected.where((id) => assets.any((asset) => asset.assetId == id)).toSet();
      });
    } catch (_) {
      if (mounted) _showImportMessage(AppTranslations.of(context).get('importFailed'));
    } finally {
      if (mounted) setState(() => _isLoadingMediaLibrary = false);
    }
  }

  Future<void> _importMediaLibraryImages() async {
    if (_isImportingImages) {
      _showImportMessage(AppTranslations.of(context).get('genericOperationFailed'));
      return;
    }
    setState(() => _isImportingImages = true);
    try {
      final identity = await _identityProvider.loadIdentity();
      final activated = await _importAndActivateImages(
        ownerId: identity.ownerId,
        screenId: identity.screenId,
      );
      await _refreshActivePlaylistAvailability();
      await _loadMediaLibrary();
      if (mounted) _showImportMessage(activated == null
          ? AppTranslations.of(context).get('importCancelled')
          : AppTranslations.of(context).get('importSuccess'));
    } catch (_) {
      if (mounted) _showImportMessage(AppTranslations.of(context).get('importFailed'));
    } finally {
      if (mounted) setState(() => _isImportingImages = false);
    }
  }

  Future<void> _importMediaLibraryVideo() async {
    final bootstrap = widget.mediaStorageBootstrap;
    if (bootstrap == null || _isImportingImages) return;
    XFile? file;
    VideoPlayerController? controller;
    setState(() => _isImportingImages = true);
    try {
      file = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (file == null) return;
      final extension = file.path.split('.').last.toLowerCase();
      final mimeType = switch (extension) {
        'mp4' => 'video/mp4',
        'webm' => 'video/webm',
        _ => null,
      };
      final byteSize = await file.length();
      if (mimeType == null || byteSize <= 0 || byteSize > MediaAssetDescriptor.maxMediaBytes) {
        throw const FormatException('Unsupported video format or size.');
      }
      controller = VideoPlayerController.file(File(file.path));
      await controller.initialize();
      final durationMs = controller.value.duration.inMilliseconds;
      if (durationMs <= 0 || durationMs > MediaAssetDescriptor.maxVideoDurationMs) {
        throw const FormatException('Video duration is outside the supported range.');
      }
      final digest = await sha256.bind(file.openRead()).first;
      final owner = await _identityProvider.loadIdentity();
      final assetId = 'asset_${digest.toString().substring(0, 32)}';
      final createdAt = DateTime.now().toUtc();
      final request = MediaWriteRequest(
        ownerId: owner.ownerId,
        assetId: assetId,
        expectedSha256: digest.toString(),
        expectedBytes: byteSize,
        mimeType: mimeType,
        extension: extension,
      );
      final asset = MediaAssetDescriptor(
        assetId: assetId,
        ownerId: owner.ownerId,
        sha256: digest.toString(),
        mimeType: mimeType,
        extension: extension,
        byteSize: byteSize,
        relativePath: 'blobs/${digest.toString().substring(0, 2)}/${digest.toString()}.$extension',
        state: MediaAssetState.verified,
        createdAt: createdAt,
        durationMs: durationMs,
      );
      await bootstrap.service.storeMediaStream(
        request: request,
        stream: file.openRead().map((chunk) => Uint8List.fromList(chunk)),
        asset: asset,
      );
      await _loadMediaLibrary();
      if (mounted) _showImportMessage(AppTranslations.of(context).get('mediaVideoImported'));
    } catch (_) {
      if (mounted) _showImportMessage(AppTranslations.of(context).get('importFailed'));
    } finally {
      await controller?.dispose();
      if (mounted) setState(() => _isImportingImages = false);
    }
  }

  Future<void> _toggleMediaSelection(String assetId, bool selected) async {
    final updated = Set<String>.from(_selectedMediaAssetIds);
    if (selected) {
      updated.add(assetId);
    } else {
      updated.remove(assetId);
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(selectedMediaStorageKey, updated.toList());
      if (mounted) setState(() => _selectedMediaAssetIds = updated);
    } catch (_) {
      if (mounted) _showImportMessage(AppTranslations.of(context).get('genericOperationFailed'));
    }
  }

  Future<void> _activateSelectedMedia() async {
    final bootstrap = widget.mediaStorageBootstrap;
    if (bootstrap == null || _selectedMediaAssetIds.isEmpty) return;
    try {
      final identity = await _identityProvider.loadIdentity();
      final assets = await bootstrap.service.listAssets(identity.ownerId);
      final selected = assets.where((asset) => _selectedMediaAssetIds.contains(asset.assetId)).toList();
      if (selected.isEmpty) return;
      final generatedAt = DateTime.now().toUtc();
      final ids = selected.map((asset) => asset.assetId).toList();
      final manifest = <String>[identity.ownerId, identity.screenId, ...ids].join('\n');
      final digest = sha256.convert(utf8.encode(manifest)).toString();
      final active = await bootstrap.service.getActivePlaylist(ownerId: identity.ownerId, screenId: identity.screenId);
      await bootstrap.service.createAndActivatePlaylist(
        ownerId: identity.ownerId,
        screenId: identity.screenId,
        playlistId: 'library_${digest.substring(0, 20)}_${generatedAt.millisecondsSinceEpoch}',
        revision: (active?.revision ?? 0) + 1,
        manifestSha256: digest,
        generatedAt: generatedAt,
        items: [for (var i = 0; i < selected.length; i++) MediaPlaylistItem(assetId: selected[i].assetId, position: i, isRequired: true)],
      );
      await _refreshActivePlaylistAvailability();
      await _loadMediaLibrary();
      if (mounted) _showImportMessage(AppTranslations.of(context).get('mediaSelectionActivated'));
    } catch (_) {
      if (mounted) _showImportMessage(AppTranslations.of(context).get('genericOperationFailed'));
    }
  }

  Future<void> _deleteMediaAsset(MediaAssetDescriptor asset) async {
    final bootstrap = widget.mediaStorageBootstrap;
    if (bootstrap == null) return;
    try {
      final identity = await _identityProvider.loadIdentity();
      final active = await bootstrap.service.getActivePlaylist(ownerId: identity.ownerId, screenId: identity.screenId);
      if (active?.items.any((item) => item.assetId == asset.assetId) == true) {
        await _removeImportedImage(asset.assetId);
      } else {
        await bootstrap.service.deleteInactiveAsset(identity.ownerId, asset.assetId);
      }
      await _loadMediaLibrary();
    } catch (_) {
      if (mounted) _showImportMessage(AppTranslations.of(context).get('deleteAdvertisingImageFailed'));
    }
  }


  List<Product> products = [];
  StoreDisplaySettings _storeSettings = const StoreDisplaySettings();
  late final TextEditingController _storeNameController =
      TextEditingController();
  Timer? _clockTimer;
  Timer? _storeNameSaveDebounce;
  DateTime _now = DateTime.now();
  WeatherRepository? _weatherRepository;
  WeatherSnapshot? _weatherSnapshot;
  bool _weatherEnabled = true;
  bool _weatherLoading = false;
  int _contentTabIndex = 0;
  bool _showContentManagement = false;
  bool _marqueeEnabled = false;
  String _marqueeText = '';
  late final TextEditingController _marqueeController = TextEditingController();

  @override
  void dispose() {
    _weatherRepository?.dispose();
    _clockTimer?.cancel();
    _storeNameSaveDebounce?.cancel();
    _storeNameController.dispose();
    _marqueeController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadSavedProducts();
    unawaited(_loadDailyCollections());
    _loadStoreSettings();
    unawaited(_loadDisplayControls());
    _loadWeather();
    unawaited(_refreshActivePlaylistAvailability());
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  static const String _marqueeEnabledKey = 'smart_shop_display_marquee_enabled_v1';
  static const String _marqueeTextKey = 'smart_shop_display_marquee_text_v1';

  Future<void> _loadDisplayControls() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _marqueeEnabled = LegacyDisplayPreferencesMigration.readBool(preferences, _marqueeEnabledKey, fallback: false);
      _marqueeText = LegacyDisplayPreferencesMigration.readString(preferences, _marqueeTextKey) ?? '';
      _marqueeController.text = _marqueeText;
    });
  }

  Future<void> _saveDisplayControl(String key, Object value) async {
    final preferences = await SharedPreferences.getInstance();
    final ok = switch (value) {
      bool v => await preferences.setBool(key, v),
      int v => await preferences.setInt(key, v),
      String v => await preferences.setString(key, v),
      _ => false,
    };
    if (!ok && mounted) _showStoreSettingsMessage(AppTranslations.of(context).get('genericOperationFailed'));
  }

  Future<void> _loadWeather() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final repository = WeatherRepository(preferences: preferences);
      _weatherRepository = repository;
      final enabled = repository.isEnabled;
      final cached = repository.cached;
      if (mounted) setState(() { _weatherEnabled = enabled; _weatherSnapshot = cached; });
      if (!enabled) return;
      setState(() => _weatherLoading = true);
      final result = await repository.initialize();
      if (!mounted) return;
      setState(() => _weatherSnapshot = result ?? repository.cached);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _weatherLoading = false);
    }
  }

  Future<void> _setWeatherEnabled(bool value) async {
    final repository = _weatherRepository;
    if (repository == null) return;
    try {
      await repository.setEnabled(value);
      if (!mounted) return;
      setState(() => _weatherEnabled = value);
      if (value && _weatherSnapshot == null) await _refreshWeather();
    } catch (_) {
      _showStoreSettingsMessage(AppTranslations.of(context).get('genericOperationFailed'));
    }
  }

  Future<void> _refreshWeather([MoroccanCity? city]) async {
    final repository = _weatherRepository;
    if (repository == null || _weatherLoading) return;
    setState(() => _weatherLoading = true);
    try {
      if (city != null) await repository.selectCity(city);
      final snapshot = await repository.refresh(city);
      if (!mounted) return;
      setState(() => _weatherSnapshot = snapshot);
    } catch (_) {
      if (!mounted) return;
      _showStoreSettingsMessage(AppTranslations.of(context).get('weatherOffline'));
    } finally {
      if (mounted) setState(() => _weatherLoading = false);
    }
  }

  Future<void> _loadStoreSettings() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final settings = await StoreDisplaySettings.load(preferences);
      if (!mounted) return;
      setState(() {
        _storeSettings = settings;
        _storeNameController.text = settings.storeName;
      });
    } catch (_) {
      if (mounted) _showStoreSettingsMessage(
        AppTranslations.of(context).get('storeNameSaveFailed'),
      );
    }
  }

  Future<void> _openStoreTypeSelection() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _StoreTypeSelectionScreen(
          initialType: _storeSettings.storeType,
          canCancel: true,
          onSelected: _saveSelectedStoreType,
        ),
      ),
    );
  }

  Future<void> _saveSelectedStoreType(String type) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final savedType = await preferences.setString(
        StoreDisplaySettings.storeTypeKey,
        type,
      );
      final templateSaved = await StoreDisplaySettings.applyTemplateForStoreType(
        preferences,
        type,
      );
      final savedCompletion = await preferences.setBool(
        StoreDisplaySettings.storeTypeSelectionCompletedKey,
        true,
      );
      if (!savedType || !savedCompletion || !templateSaved) {
        throw StateError('Store type preference save failed');
      }
      if (!mounted) throw StateError('Settings screen is no longer available');
      final updatedSettings = await StoreDisplaySettings.load(preferences);
      setState(() {
        _storeSettings = updatedSettings;
      });
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        _showStoreSettingsMessage(
          AppTranslations.of(context).get('storeTypeSaveFailed'),
        );
      }
      rethrow;
    }
  }

  Future<void> _saveStoreSettings({
    String? storeName,
    bool? showStoreName,
    bool? showClock,
    bool? showPrayerTimes,
    bool? showWeather,
    bool? showGregorianDate,
    bool? showHijriDate,
    StoreTopBarStyle? topBarStyle,
    bool? showStoreLogo,
    String? storeType,
    StoreDisplayTemplate? displayTemplate,
    ProductInfoBackground? productInfoBackground,
    ProductInfoPosition? productInfoPosition,
    int? itemDurationSeconds,
    String? displayDirection,
    String? transitionEffect,
  }) async {
    final updated = _storeSettings.copyWith(
      storeName: storeName,
      showStoreName: showStoreName,
      showClock: showClock,
      showPrayerTimes: showPrayerTimes,
      showWeather: showWeather,
      showGregorianDate: showGregorianDate,
      showHijriDate: showHijriDate,
      topBarStyle: topBarStyle,
      showStoreLogo: showStoreLogo,
      storeType: storeType,
      displayTemplate: displayTemplate,
      productInfoBackground: productInfoBackground,
      productInfoPosition: productInfoPosition,
      displayTemplateManuallySelected:
          displayTemplate == null ? null : true,
      itemDurationSeconds: itemDurationSeconds,
      displayDirection: displayDirection,
      transitionEffect: transitionEffect,
    );
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await updated.save(preferences)) throw StateError('save failed');
      if (!mounted) return;
      setState(() => _storeSettings = updated);
      _showStoreSettingsMessage(
        AppTranslations.of(context).get('storeNameSaved'),
      );
    } catch (_) {
      if (mounted) _showStoreSettingsMessage(
        AppTranslations.of(context).get('storeNameSaveFailed'),
      );
    }
  }

  Future<void> _saveProductBarSettings({
    required bool isPrice,
    required ProductInfoBarSettings settings,
  }) async {
    final updated = _storeSettings.copyWith(
      productNameBar: isPrice ? null : settings,
      productPriceBar: isPrice ? settings : null,
    );
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await updated.save(preferences)) throw StateError('save failed');
      if (!mounted) return;
      setState(() => _storeSettings = updated);
    } catch (_) {
      if (mounted) _showStoreSettingsMessage(
        AppTranslations.of(context).get('storeNameSaveFailed'),
      );
    }
  }

  Widget _productBarEditor({
    required bool isPrice,
    ProductInfoBarSettings? initialSettings,
    ValueChanged<ProductInfoBarSettings>? onChanged,
  }) {
    final settings = initialSettings ??
        (isPrice ? _storeSettings.productPriceBar : _storeSettings.productNameBar);
    void save(ProductInfoBarSettings value) {
      if (onChanged != null) {
        onChanged(value);
      } else {
        _saveProductBarSettings(isPrice: isPrice, settings: value);
      }
    }
    final language = Localizations.localeOf(context).languageCode;
    final title = isPrice
        ? (language == 'fr' ? 'Bandeau du prix' : language == 'en' ? 'Price bar' : 'شريط الثمن')
        : (language == 'fr' ? 'Bandeau du nom' : language == 'en' ? 'Name bar' : 'شريط الاسم');
    String backgroundLabel(ProductInfoBackground value) => switch (value) {
      ProductInfoBackground.none => language == 'fr' ? 'Sans fond' : language == 'en' ? 'No background' : 'بدون خلفية',
      ProductInfoBackground.translucent => language == 'fr' ? 'Translucent' : language == 'en' ? 'Translucent' : 'نصف شفاف',
      ProductInfoBackground.red => language == 'fr' ? 'Rouge' : language == 'en' ? 'Red' : 'أحمر',
      ProductInfoBackground.yellow => language == 'fr' ? 'Jaune' : language == 'en' ? 'Yellow' : 'أصفر',
      ProductInfoBackground.green => language == 'fr' ? 'Vert' : language == 'en' ? 'Green' : 'أخضر',
      ProductInfoBackground.black => language == 'fr' ? 'Noir' : language == 'en' ? 'Black' : 'أسود',
      ProductInfoBackground.white => language == 'fr' ? 'Blanc' : language == 'en' ? 'White' : 'أبيض',
    };
    String shapeLabel(ProductInfoBarShape value) => switch (value) {
      ProductInfoBarShape.rounded => language == 'fr' ? 'Arrondi' : language == 'en' ? 'Rounded' : 'مدور',
      ProductInfoBarShape.softCorners => language == 'fr' ? 'Coins doux' : language == 'en' ? 'Soft corners' : 'زوايا خفيفة',
      ProductInfoBarShape.square => language == 'fr' ? 'Carré' : language == 'en' ? 'Square' : 'مربع',
      ProductInfoBarShape.fullWidth => language == 'fr' ? 'Pleine largeur' : language == 'en' ? 'Full width' : 'شريط بعرض الشاشة',
      ProductInfoBarShape.discountStar => language == 'fr' ? 'Étoile promo' : language == 'en' ? 'Discount star' : 'نجمة تخفيض',
    };
    const colors = ['auto', 'red', 'yellow', 'green', 'black', 'white'];
    final shapes = isPrice
        ? ProductInfoBarShape.values
        : ProductInfoBarShape.values
            .where((shape) => shape != ProductInfoBarShape.discountStar)
            .toList();
    String colorLabel(String value) => switch (value) {
      'auto' => language == 'fr' ? 'Automatique' : language == 'en' ? 'Automatic' : 'تلقائي',
      'red' => language == 'fr' ? 'Rouge' : language == 'en' ? 'Red' : 'أحمر',
      'yellow' => language == 'fr' ? 'Jaune' : language == 'en' ? 'Yellow' : 'أصفر',
      'green' => language == 'fr' ? 'Vert' : language == 'en' ? 'Green' : 'أخضر',
      'black' => language == 'fr' ? 'Noir' : language == 'en' ? 'Black' : 'أسود',
      'white' => language == 'fr' ? 'Blanc' : language == 'en' ? 'White' : 'أبيض',
      _ => value,
    };
    return _sectionCard(Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        DropdownButtonFormField<ProductInfoBackground>(
          key: ValueKey(isPrice ? 'price-bar-background' : 'name-bar-background'),
          value: settings.background,
          decoration: InputDecoration(labelText: language == 'fr' ? 'Fond' : language == 'en' ? 'Background' : 'الخلفية'),
          items: ProductInfoBackground.values.map((value) =>
            DropdownMenuItem(value: value, child: Text(backgroundLabel(value))),
          ).toList(),
          onChanged: (value) {
            if (value != null) save(settings.copyWith(background: value));
          },
        ),
        DropdownButtonFormField<ProductInfoBarShape>(
          key: ValueKey(isPrice ? 'price-bar-shape' : 'name-bar-shape'),
          value: settings.shape,
          decoration: InputDecoration(labelText: language == 'fr' ? 'Forme' : language == 'en' ? 'Shape' : 'الشكل'),
          items: shapes.map((value) =>
            DropdownMenuItem(value: value, child: Text(shapeLabel(value))),
          ).toList(),
          onChanged: (value) {
            if (value != null) save(settings.copyWith(shape: value));
          },
        ),
        SwitchListTile(
          key: ValueKey(isPrice ? 'price-bar-visible' : 'name-bar-visible'),
          contentPadding: EdgeInsets.zero,
          title: Text(language == 'fr' ? 'Afficher le bandeau' : language == 'en' ? 'Show bar' : 'إظهار الشريط'),
          value: settings.visible,
          onChanged: (value) => save(settings.copyWith(visible: value)),
        ),
        ExpansionTile(
          key: PageStorageKey(isPrice ? 'price-bar-advanced' : 'name-bar-advanced'),
          initiallyExpanded: false,
          title: Text(language == 'fr' ? 'Options avancées' : language == 'en' ? 'Advanced options' : 'خيارات متقدمة'),
          children: [
            ListTile(
              title: Text(language == 'fr' ? 'Opacité du fond' : language == 'en' ? 'Background opacity' : 'شفافية الخلفية'),
              subtitle: Slider(
                value: settings.opacity.clamp(0.2, 1.0).toDouble(),
                min: 0.2, max: 1.0, divisions: 8,
                onChanged: (value) => save(settings.copyWith(opacity: value)),
              ),
            ),
            DropdownButtonFormField<String>(
              value: colors.contains(settings.textColor) ? settings.textColor : 'auto',
              decoration: InputDecoration(labelText: language == 'fr' ? 'Couleur du texte' : language == 'en' ? 'Text color' : 'لون النص'),
              items: colors.map((value) => DropdownMenuItem(value: value, child: Text(colorLabel(value)))).toList(),
              onChanged: (value) {
                if (value != null) save(settings.copyWith(textColor: value));
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(language == 'fr' ? 'Contour' : language == 'en' ? 'Border' : 'إطار'),
              value: settings.showBorder,
              onChanged: (value) => save(settings.copyWith(showBorder: value)),
            ),
            if (settings.showBorder)
              DropdownButtonFormField<String>(
                value: const ['red', 'yellow', 'green', 'black', 'white'].contains(settings.borderColor) ? settings.borderColor : 'white',
                decoration: InputDecoration(labelText: language == 'fr' ? 'Couleur du contour' : language == 'en' ? 'Border color' : 'لون الإطار'),
                items: const ['red', 'yellow', 'green', 'black', 'white']
                    .map((value) => DropdownMenuItem(value: value, child: Text(colorLabel(value))))
                    .toList(),
                onChanged: (value) {
                  if (value != null) save(settings.copyWith(borderColor: value));
                },
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(language == 'fr' ? 'Ombre' : language == 'en' ? 'Shadow' : 'الظل'),
              value: settings.shadowEnabled,
              onChanged: (value) => save(settings.copyWith(shadowEnabled: value)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(language == 'fr' ? 'Texte en gras' : language == 'en' ? 'Bold text' : 'خط عريض'),
              value: settings.bold,
              onChanged: (value) => save(settings.copyWith(bold: value)),
            ),
          ],
        ),
      ],
    ));
  }

  void _showStoreSettingsMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadSavedProducts() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = LegacyDisplayPreferencesMigration.readString(preferences, productsStorageKey);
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
      if (mounted) _showProductMessage(AppTranslations.of(context).get('loadProductsFailed'));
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
      if (mounted) _showProductMessage(AppTranslations.of(context).get('saveProductsFailed'));
      return false;
    }
  }

  void _showImportMessage(String message) {
    _showProductMessage(message);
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
    if (bootstrap == null) throw StateError('Media storage is not configured.');
    final importService = LocalImageImportService(
      storeMediaStream: bootstrap.service.storeMediaStream,
    );
    final playlistService = LocalImagePlaylistService(
      importImages: importService.importImages,
      createAndActivatePlaylist: bootstrap.service.createAndActivatePlaylist,
    );
    return playlistService.importAndActivate(ownerId: ownerId, screenId: screenId);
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
  bool _hasActivePlaylist = false;
  bool _playlistAvailabilityFailed = false;
  bool _isCheckingPlaylistAvailability = true;
  List<PlaybackPlanItem> _activePlaylistItems = const [];

  Future<void> _refreshActivePlaylistAvailability() async {
    try {
      final identity = await _identityProvider.loadIdentity();
      final result = await _loadPlayback(identity);
      if (!mounted) return;
      setState(() {
        _hasActivePlaylist =
            result.status != ActivePlaylistPlaybackStatus.noActivePlaylist;
        _activePlaylistItems = result.items;
        _playlistAvailabilityFailed = false;
        _isCheckingPlaylistAvailability = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasActivePlaylist = false;
        _activePlaylistItems = const [];
        _playlistAvailabilityFailed = true;
        _isCheckingPlaylistAvailability = false;
      });
    }
  }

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

  Future<void> _removeImportedImage(String assetId) async {
    final bootstrap = widget.mediaStorageBootstrap;
    if (bootstrap == null) {
      _showPlaybackMessage(AppTranslations.of(context).get('genericOperationFailed'));
      return;
    }
    try {
      final identity = await _identityProvider.loadIdentity();
      final active = await bootstrap.service.getActivePlaylist(
        ownerId: identity.ownerId,
        screenId: identity.screenId,
      );
      if (active == null) {
        throw StateError('There is no active display playlist.');
      }
      final remaining = active.items.where((item) => item.assetId != assetId).toList();
      if (remaining.length == active.items.length) {
        throw StateError('The selected display image is no longer active.');
      }
      if (remaining.isEmpty) {
        await bootstrap.service.deactivateActivePlaylist(
          ownerId: identity.ownerId,
          screenId: identity.screenId,
        );
        await bootstrap.service.deleteInactiveAsset(identity.ownerId, assetId);
        if (!mounted) return;
        setState(() {
          _hasActivePlaylist = false;
          _activePlaylistItems = const [];
        });
      } else {
        final canonicalManifest = <String>[
          identity.ownerId,
          identity.screenId,
          ...remaining.map((item) => item.assetId),
        ].join('\n');
        final manifestSha256 = sha256.convert(utf8.encode(canonicalManifest)).toString();
        final generatedAt = DateTime.now().toUtc();
        await bootstrap.service.createAndActivatePlaylist(
          ownerId: identity.ownerId,
          screenId: identity.screenId,
          playlistId: 'local_${manifestSha256.substring(0, 16)}_${generatedAt.millisecondsSinceEpoch}',
          revision: active.revision + 1,
          manifestSha256: manifestSha256,
          generatedAt: generatedAt,
          items: [
            for (var index = 0; index < remaining.length; index++)
              MediaPlaylistItem(
                assetId: remaining[index].assetId,
                position: index,
                isRequired: remaining[index].isRequired,
                durationOverrideMs: remaining[index].durationOverrideMs,
              ),
          ],
        );
        await bootstrap.service.deleteInactiveAsset(identity.ownerId, assetId);
        if (!mounted) return;
        await _refreshActivePlaylistAvailability();
      }
      _showImportMessage(AppTranslations.of(context).get('advertisingImageDeleted'));
    } catch (_) {
      if (!mounted) return;
      _showImportMessage(AppTranslations.of(context).get('deleteAdvertisingImageFailed'));
    }
  }

  Future<void> _startUnifiedDisplay() async {
    if (_isLoadingPlayback) return;
    final hasProducts = products.isNotEmpty;
    if (!hasProducts && !_hasActivePlaylist) return;
    setState(() => _isLoadingPlayback = true);

    try {
      final selectedPlaylist = _selectedPlaylist();
      final selectedProductKeys = selectedPlaylist == null ? null : Set<String>.from(selectedPlaylist['productKeys'] as List);
      final displayProducts = selectedProductKeys == null ? products : products.where((product) => selectedProductKeys.contains(_productKey(product))).toList();
      final catalogItems = <CatalogDisplayItem>[
        for (final product in displayProducts)
          if (product.imagePaths.isEmpty)
            CatalogDisplayItem(
              name: product.name,
              priceText: formatMoroccanPrice(product.price, Localizations.localeOf(context), unit: product.unit),
              originalPriceText: product.oldPrice == null ? null : formatMoroccanPrice(product.oldPrice!, Localizations.localeOf(context)),
              badgeText: product.badge == null ? null : AppTranslations.of(context).get(_productBadgeKey(product.badge!)),
              imagePath: null,
            )
          else
            for (var imageIndex = 0;
                imageIndex < product.imagePaths.length;
                imageIndex++)
              CatalogDisplayItem(
                name: product.name,
                priceText: formatMoroccanPrice(product.price, Localizations.localeOf(context), unit: product.unit),
                originalPriceText: product.oldPrice == null ? null : formatMoroccanPrice(product.oldPrice!, Localizations.localeOf(context)),
                badgeText: product.badge == null ? null : AppTranslations.of(context).get(_productBadgeKey(product.badge!)),
                imagePath: product.imagePaths[imageIndex],
                nameBar: product.imageDisplaySettings[imageIndex]?.nameBar,
                priceBar: product.imageDisplaySettings[imageIndex]?.priceBar,
                template: product.imageDisplaySettings[imageIndex]?.template,
              ),
      ];
      var playlistItems = const <PlaybackPlanItem>[];
      var baseDirectory = '';
      if (_hasActivePlaylist || _playlistAvailabilityFailed) {
        try {
          final identity = await _identityProvider.loadIdentity();
          if (!mounted) return;
          final result = await _loadPlayback(identity);
          if (!mounted) return;
          switch (result.status) {
            case ActivePlaylistPlaybackStatus.ready:
              final resolvedBaseDirectory = result.baseDirectory;
              if (resolvedBaseDirectory == null) {
                throw StateError('Ready playback result has no base directory.');
              }
              playlistItems = result.items;
              baseDirectory = resolvedBaseDirectory;
            case ActivePlaylistPlaybackStatus.noActivePlaylist:
            case ActivePlaylistPlaybackStatus.emptyPlaylist:
            case ActivePlaylistPlaybackStatus.noVisualItems:
              break;
          }
        } catch (_) {
          rethrow;
        }
      }

      if (displayProducts.isEmpty && playlistItems.isEmpty) {
        _showPlaybackMessage(
          AppTranslations.of(context).get('displayNothingToPlay'),
        );
        return;
      }

      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PlaybackScreen(
            items: playlistItems,
            baseDirectory: baseDirectory,
            catalogItems: catalogItems,
            storeSettings: _storeSettings,
            weatherSnapshot: _weatherSnapshot,
            showWeather: _weatherEnabled,
            marqueeEnabled: _marqueeEnabled,
            marqueeText: _marqueeText,
            prayerCity: _weatherRepository?.selectedCity ??
                MoroccanCity.cities.first,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _showPlaybackMessage(
        AppTranslations.of(context).get('playbackLoadFailed'),
      );
    } finally {
      if (mounted) setState(() => _isLoadingPlayback = false);
    }
  }

  void _showPlaybackMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> addProduct() async {
    final result = await showDialog<Product>(
      context: context,
      builder: (_) => _AddProductDialog(
        imageStorage: widget.productImageStorage,
      ),
    );
    if (result == null || !mounted) return;
    final updated = [...products, result];
    if (await _persistProducts(updated) && mounted) {
      setState(() => products = updated);
    } else {
      await _deleteProductImages(result.imagePaths);
    }
  }

  Future<void> _deleteProduct(int index, Product product) async {
    final t = AppTranslations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t.get('deleteProduct')),
        content: Text(t.get('confirmDeleteProduct') + '\n\n' + product.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(t.get('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(t.get('deleteProductConfirm')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final updated = [...products]..removeAt(index);
    if (await _persistProducts(updated) && mounted) {
      setState(() => products = updated);
      await _deleteProductImages(product.imagePaths);
    }
  }

  Future<void> _deleteProductImages(Iterable<String> paths) async {
    final storage = widget.productImageStorage ?? ProductImageStorage();
    for (final path in paths) {
      try {
        await storage.deleteImage(path);
      } catch (_) {
        // Keep product operations successful; an orphaned private image is safe.
      }
    }
  }

  Future<void> _editProduct(int index, Product current) async {
    final result = await showDialog<Product>(
      context: context,
      builder: (_) => _EditProductDialog(
        product: current,
        imageStorage: widget.productImageStorage,
      ),
    );
    if (result == null || !mounted) return;
    final updated = [...products];
    updated[index] = result;
    if (await _persistProducts(updated) && mounted) {
      setState(() => products = updated);
      final retained = result.imagePaths.toSet();
      await _deleteProductImages(
        current.imagePaths.where((path) => !retained.contains(path)),
      );
    } else {
      final previous = current.imagePaths.toSet();
      await _deleteProductImages(
        result.imagePaths.where((path) => !previous.contains(path)),
      );
    }
  }

  final ImagePicker _logoPicker = ImagePicker();
  final StoreLogoStorage _logoStorage = StoreLogoStorage();
  int _selectedSection = 0;

  Future<void> _pickStoreLogo() async {
    try {
      final picked = await _logoPicker.pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final sourceBytes = await picked.readAsBytes();
      if (sourceBytes.isEmpty) throw const FormatException('Empty image');
      final normalizedSource = await _logoStorage.normalizeImage(sourceBytes);
      if (!mounted) return;
      final cropped = await showDialog<Uint8List>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _StoreLogoCropDialog(imageBytes: normalizedSource),
      );
      if (cropped == null || !mounted) return;
      final newPath = await _logoStorage.saveCroppedLogo(cropped);
      final oldPath = _storeSettings.storeLogoPath;
      final updated = _storeSettings.copyWith(storeLogoPath: newPath);
      try {
        final preferences = await SharedPreferences.getInstance();
        if (!await updated.save(preferences)) {
          throw StateError('Logo preference save failed');
        }
      } catch (_) {
        await _logoStorage.deleteLogo(newPath);
        rethrow;
      }
      if (oldPath != null && oldPath != newPath) {
        try {
          await _logoStorage.deleteLogo(oldPath);
        } catch (_) {
          final rollback = updated.copyWith(storeLogoPath: oldPath);
          final preferences = await SharedPreferences.getInstance();
          await rollback.save(preferences);
          await _logoStorage.deleteLogo(newPath);
          throw StateError('Previous logo cleanup failed');
        }
      }
      if (!mounted) return;
      setState(() => _storeSettings = updated);
    } catch (_) {
      if (mounted) {
        _showStoreSettingsMessage(AppTranslations.of(context).get('logoOperationFailed'));
      }
    }
  }

  Future<void> _removeStoreLogo() async {
    final oldPath = _storeSettings.storeLogoPath;
    final updated = _storeSettings.copyWith(clearStoreLogo: true);
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await updated.save(preferences)) throw StateError('Logo preference save failed');
      try {
        await _logoStorage.deleteLogo(oldPath);
      } catch (_) {
        await _storeSettings.save(preferences);
        throw StateError('Logo deletion failed');
      }
      if (!mounted) return;
      setState(() => _storeSettings = updated);
    } catch (_) {
      if (mounted) {
        _showStoreSettingsMessage(AppTranslations.of(context).get('logoOperationFailed'));
      }
    }
  }

  Widget _logoPreview({double size = 64}) {
    final path = _storeSettings.storeLogoPath;
    if (path == null || path.isEmpty) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  Widget _sectionCard(Widget child) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Future<void> _openProductBarLayoutEditor() async {
    final activeProducts = _productsInSelectedPlaylist();
    final entries = <({
      String productId,
      int imageIndex,
      String imagePath,
      String nameText,
      String priceText,
      StoreDisplayTemplate? template,
    })>[];
    for (final product in activeProducts) {
      for (var imageIndex = 0; imageIndex < product.imagePaths.length; imageIndex++) {
        entries.add((
          productId: product.id,
          imageIndex: imageIndex,
          imagePath: product.imagePaths[imageIndex],
          nameText: product.name,
          priceText: formatMoroccanPrice(product.price, Localizations.localeOf(context), unit: product.unit),
          template: product.imageDisplaySettings[imageIndex]?.template,
        ));
      }
    }
    if (entries.isEmpty) return;
    var currentIndex = 0;
    var selected = 'name';
    var name = _storeSettings.productNameBar;
    var price = _storeSettings.productPriceBar;
    final drafts = <(String, int), ({
      ProductInfoBarSettings name,
      ProductInfoBarSettings price,
    })>{};
    final dirtyEntries = <(String, int)>{};
    final firstEntry = entries.first;
    final firstProduct = activeProducts.firstWhere((item) => item.id == firstEntry.productId);
    final firstSaved = firstProduct.imageDisplaySettings[firstEntry.imageIndex];
    name = firstSaved?.nameBar ?? _storeSettings.productNameBar;
    price = firstSaved?.priceBar ?? _storeSettings.productPriceBar;
    ({ProductInfoBarSettings name, ProductInfoBarSettings price}) baselineFor(
      (String, int) key,
    ) {
      final product = activeProducts.firstWhere((item) => item.id == key.$1);
      final saved = product.imageDisplaySettings[key.$2];
      return (
        name: saved?.nameBar ?? _storeSettings.productNameBar,
        price: saved?.priceBar ?? _storeSettings.productPriceBar,
      );
    }
    void rememberDraft() {
      final entry = entries[currentIndex];
      final key = (entry.productId, entry.imageIndex);
      final baseline = baselineFor(key);
      final isDirty = jsonEncode(name.toJson()) != jsonEncode(baseline.name.toJson()) ||
          jsonEncode(price.toJson()) != jsonEncode(baseline.price.toJson());
      if (isDirty) {
        dirtyEntries.add(key);
        drafts[key] = (name: name, price: price);
      } else {
        dirtyEntries.remove(key);
        drafts.remove(key);
      }
    }
    void loadEntry(int nextIndex, void Function(void Function()) refresh) {
      final entry = entries[nextIndex];
      final product = activeProducts.firstWhere((item) => item.id == entry.productId);
      final saved = product.imageDisplaySettings[entry.imageIndex];
      final draft = drafts[(entry.productId, entry.imageIndex)];
      refresh(() {
        currentIndex = nextIndex;
        name = draft?.name ?? saved?.nameBar ?? _storeSettings.productNameBar;
        price = draft?.price ?? saved?.priceBar ?? _storeSettings.productPriceBar;
        selected = 'name';
      });
    }
    void applyToAllImages(void Function(void Function()) refresh) {
      refresh(() {
        for (final entry in entries) {
          final key = (entry.productId, entry.imageIndex);
          final baseline = baselineFor(key);
          final isDirty =
              jsonEncode(name.toJson()) != jsonEncode(baseline.name.toJson()) ||
              jsonEncode(price.toJson()) != jsonEncode(baseline.price.toJson());
          if (isDirty) {
            dirtyEntries.add(key);
            drafts[key] = (name: name, price: price);
          } else {
            dirtyEntries.remove(key);
            drafts.remove(key);
          }
        }
      });
    }

    Future<void> persist() async {
      if (dirtyEntries.isEmpty) {
        if (context.mounted) Navigator.pop(context);
        return;
      }
      final changedIds = dirtyEntries.map((key) => key.$1).toSet();
      final updatedProducts = products.map((product) {
        if (!changedIds.contains(product.id)) return product;
        final settings = List<ProductImageDisplaySettings?>.from(product.imageDisplaySettings);
        for (final item in drafts.entries) {
          if (item.key.$1 != product.id) continue;
          final previous = settings[item.key.$2];
          settings[item.key.$2] = ProductImageDisplaySettings(
            nameBar: item.value.name,
            priceBar: item.value.price,
            template: previous?.template,
          );
        }
        return product.copyWith(imageDisplaySettings: settings);
      }).toList(growable: false);
      final changedKeys = <String, String>{};
      for (var i = 0; i < products.length; i++) {
        if (changedIds.contains(products[i].id)) {
          changedKeys[_productKey(products[i])] = _productKey(updatedProducts[i]);
        }
      }
      final updatedPlaylists = _productPlaylists.map((playlist) {
        final oldKeys = List<String>.from(playlist['productKeys'] as List);
        final nextKeys = oldKeys.map((oldKey) => changedKeys[oldKey] ?? oldKey).toList(growable: false);
        return {...playlist, 'productKeys': nextKeys};
      }).toList(growable: false);
      SharedPreferences? preferences;
      String? previousProducts;
      String? previousPlaylists;
      var writeStarted = false;
      try {
        preferences = await SharedPreferences.getInstance();
        previousProducts = preferences.getString(productsStorageKey);
        previousPlaylists = preferences.getString(playlistsStorageKey);
        writeStarted = true;
        final productsSaved = await preferences.setString(productsStorageKey,
          jsonEncode(updatedProducts.map((item) => item.toJson()).toList()));
        if (!productsSaved) throw StateError('Products could not be saved.');
        final playlistsSaved = await preferences.setString(
          playlistsStorageKey,
          jsonEncode(updatedPlaylists),
        );
        if (!playlistsSaved) throw StateError('Playlists could not be saved.');
        if (!mounted) return;
        setState(() {
          products = updatedProducts;
          _productPlaylists = updatedPlaylists;
        });
        if (context.mounted) Navigator.pop(context);
      } catch (_) {
        var rollbackSucceeded = !writeStarted;
        if (writeStarted && preferences != null) {
          var productsRestored = false;
          var playlistsRestored = false;
          try {
            productsRestored = previousProducts == null
                ? await preferences.remove(productsStorageKey)
                : await preferences.setString(productsStorageKey, previousProducts);
          } catch (_) {
            productsRestored = false;
          }
          try {
            playlistsRestored = previousPlaylists == null
                ? await preferences.remove(playlistsStorageKey)
                : await preferences.setString(playlistsStorageKey, previousPlaylists);
          } catch (_) {
            playlistsRestored = false;
          }
          rollbackSucceeded = productsRestored && playlistsRestored;
          if (!rollbackSucceeded) {
            try {
              final actualProducts = preferences.getString(productsStorageKey);
              final actualPlaylists = preferences.getString(playlistsStorageKey);
              final reloadedProducts = actualProducts == null
                  ? <Product>[]
                  : (jsonDecode(actualProducts) as List)
                      .map((item) => Product.fromJson(Map<String, dynamic>.from(item as Map)))
                      .toList(growable: false);
              final decodedPlaylists = actualPlaylists == null
                  ? <Map<String, dynamic>>[]
                  : (jsonDecode(actualPlaylists) as List)
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .toList(growable: false);
              if (mounted) {
                setState(() {
                  products = reloadedProducts;
                  _productPlaylists = decodedPlaylists;
                });
              }
            } catch (_) {
              // Keep the editor open and report the storage failure.
            }
          }
        }
        _showProductMessage(AppTranslations.of(context).get('saveProductsFailed'));
      }
    }
    await Navigator.of(context).push<void>(PageRouteBuilder(
      opaque: true,
      pageBuilder: (routeContext, animation, secondaryAnimation) =>
        StatefulBuilder(builder: (context, refresh) {
          final t = AppTranslations.of(context);
          ProductInfoBarSettings current() => selected == 'name' ? name : price;
          void update(ProductInfoBarSettings value) {
            refresh(() {
              if (selected == 'name') { name = value; } else { price = value; }
              rememberDraft();
            });
          }
          Widget bar(String key, ProductInfoBarSettings settings, String label, double width, double height) {
            final isSelected = selected == key;
            return NormalizedProductInfoPositioned(
              positionX: settings.positionX,
              positionY: settings.positionY,
              child: GestureDetector(
                key: ValueKey(key == 'name' ? 'editor-name-bar' : 'editor-price-bar'),
                behavior: HitTestBehavior.translucent,
                onLongPress: () => refresh(() => selected = key),
                onPanStart: (_) => refresh(() => selected = key),
                onPanUpdate: (details) {
                  if (width <= 0 || height <= 0) return;
                  final dx = details.delta.dx / width;
                  final dy = details.delta.dy / height;
                  final latest = key == 'name' ? name : price;
                  final next = latest.copyWith(
                    positionX: (latest.positionX + dx)
                        .clamp(0.0, 1.0)
                        .toDouble(),
                    positionY: (latest.positionY + dy)
                        .clamp(0.0, 1.0)
                        .toDouble(),
                  );
                  refresh(() {
                    if (key == 'name') { name = next; } else { price = next; }
                    rememberDraft();
                  });
                },
                child: DecoratedBox(
                  key: ValueKey(key == 'name' ? 'editor-name-selection-frame' : 'editor-price-selection-frame'),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isSelected ? Colors.amber : Colors.transparent,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: ProductInfoBar(
                      settings: settings,
                      text: label,
                      surfaceWidth: (width - 4)
                          .clamp(0.0, double.infinity)
                          .toDouble(),
                      referenceSurfaceWidth:
                          ProductInfoOverlay.referenceSurfaceWidthOf(
                        context,
                        displayDirection: _storeSettings.displayDirection,
                      ),
                      isPrice: key == 'price',
                    ),
                  ),
                ),
              ),
            );
          }
          final currentSettings = current();
          return Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: Text(t.get('editorTitle')),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              ),
              actions: [
                TextButton(
                  onPressed: persist,
                  child: Text(t.get('save')),
                ),
              ],
            ),
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, bodyConstraints) => Column(
                  children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          key: const ValueKey('editor-previous-image'),
                          onPressed: currentIndex == 0 ? null : () => loadEntry(currentIndex - 1, refresh),
                          icon: const Icon(Icons.chevron_left, color: Colors.white),
                        ),
                        Text('${currentIndex + 1} / ${entries.length}',
                          key: const ValueKey('editor-image-counter'),
                          style: const TextStyle(color: Colors.white)),
                        IconButton(
                          key: const ValueKey('editor-next-image'),
                          onPressed: currentIndex + 1 >= entries.length ? null : () => loadEntry(currentIndex + 1, refresh),
                          icon: const Icon(Icons.chevron_right, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        key: const ValueKey('editor-display-surface'),
                        aspectRatio: displaySurfaceAspectRatio(
                          MediaQuery.sizeOf(context).width,
                          MediaQuery.sizeOf(context).height,
                          _storeSettings.displayDirection,
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) => Stack(
                        fit: StackFit.expand,
                        clipBehavior: Clip.hardEdge,
                        children: [
                          StoreDisplayImage(
                            key: const ValueKey('editor-background-image'),
                            imagePath: entries[currentIndex].imagePath,
                            template: entries[currentIndex].template ?? _storeSettings.displayTemplate,
                          ),
                          Positioned.fill(
                            child: Padding(
                              padding: const EdgeInsets.all(
                                _productInfoOverlayInset,
                              ),
                              child: LayoutBuilder(
                                builder: (context, positionConstraints) =>
                                    Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    bar(
                                      'name',
                                      name,
                                      entries[currentIndex].nameText,
                                      positionConstraints.maxWidth,
                                      positionConstraints.maxHeight,
                                    ),
                                    bar(
                                      'price',
                                      price,
                                      entries[currentIndex].priceText,
                                      positionConstraints.maxWidth,
                                      positionConstraints.maxHeight,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (_storeSettings.showStoreName ||
                              _storeSettings.showStoreLogo ||
                              _storeSettings.showClock ||
                              _storeSettings.showWeather ||
                              _storeSettings.showPrayerTimes)
                            Positioned(
                              key: const ValueKey(
                                'editor-top-forbidden-zone',
                              ),
                              top: 0,
                              left: 8 * (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                              right: 8 * (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                              height: 42 * (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    border: Border.all(
                                      color: Colors.red,
                                      width: (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (_marqueeEnabled &&
                              _marqueeText.trim().isNotEmpty)
                            Positioned(
                              key: const ValueKey(
                                'editor-footer-forbidden-zone',
                              ),
                              bottom: 12 * (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                              left: 12 * (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                              right: 12 * (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                              height: 32 * (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                              child: IgnorePointer(
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.35),
                                    border: Border.all(
                                      color: Colors.red,
                                      width: (constraints.maxWidth /
                                  ProductInfoOverlay.referenceSurfaceWidthOf(
                                    context,
                                    displayDirection:
                                        _storeSettings.displayDirection,
                                  )),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                        ),
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: bodyConstraints.maxHeight * 0.42,
                    ),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                    color: const Color(0xFF17191D),
                    child: Material(
                      color: const Color(0xFF17191D),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: Text(t.get('productNameBarTitle')),
                              selected: selected == 'name',
                              onSelected: (_) => refresh(() => selected = 'name'),
                            ),
                            ChoiceChip(
                              label: Text(t.get('productPriceBarTitle')),
                              selected: selected == 'price',
                              onSelected: (_) => refresh(() => selected = 'price'),
                            ),
                            TextButton.icon(
                              key: const ValueKey('editor-apply-to-all'),
                              onPressed: entries.length < 2
                                  ? null
                                  : () => applyToAllImages(refresh),
                              icon: const Icon(Icons.copy_all_outlined),
                              label: Text(t.get('applyToAllImages')),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 2,
                          runSpacing: 0,
                          children: [
                            IconButton(
                              tooltip: t.get('zoomIn'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => update(currentSettings.copyWith(scale: currentSettings.scale + 0.1)),
                              icon: const Icon(Icons.add_circle, color: Colors.white),
                            ),
                            SizedBox(
                              width: 34,
                              child: Text(currentSettings.scale.toStringAsFixed(1),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white)),
                            ),
                            IconButton(
                              tooltip: t.get('zoomOut'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => update(currentSettings.copyWith(scale: currentSettings.scale - 0.1)),
                              icon: const Icon(Icons.remove_circle, color: Colors.white),
                            ),
                            IconButton(
                              tooltip: t.get('moveUp'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => update(current().copyWith(
                                positionY: (current().positionY - 0.05)
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                              )),
                              icon: const Icon(Icons.keyboard_arrow_up, color: Colors.white),
                            ),
                            IconButton(
                              tooltip: t.get('moveDown'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => update(current().copyWith(
                                positionY: (current().positionY + 0.05)
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                              )),
                              icon: const Icon(Icons.keyboard_arrow_down, color: Colors.white),
                            ),
                            IconButton(
                              tooltip: t.get('moveLeft'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => update(current().copyWith(
                                positionX: (current().positionX - 0.05)
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                              )),
                              icon: const Icon(Icons.keyboard_arrow_left, color: Colors.white),
                            ),
                            IconButton(
                              tooltip: t.get('moveRight'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => update(current().copyWith(
                                positionX: (current().positionX + 0.05)
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                              )),
                              icon: const Icon(Icons.keyboard_arrow_right, color: Colors.white),
                            ),
                            IconButton(
                              tooltip: t.get('resetPosition'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => update(
                                current().copyWith(
                                  positionX: selected == 'name' ? 0.5 : 0.12,
                                  positionY: selected == 'name' ? 0.88 : 0.12,
                                ),
                              ),
                              icon: const Icon(Icons.restart_alt, color: Colors.white),
                            ),
                          ],
                        ),
                        ExpansionTile(
                          tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                          title: Text(t.get('barAdvancedOptions'),
                            style: const TextStyle(color: Colors.white)),
                          collapsedIconColor: Colors.white70,
                          iconColor: Colors.white,
                          children: [
                            _productBarEditor(
                              isPrice: false,
                              initialSettings: name,
                              onChanged: (value) => refresh(() { name = value; rememberDraft(); }),
                            ),
                            const SizedBox(height: 8),
                            _productBarEditor(
                              isPrice: true,
                              initialSettings: price,
                              onChanged: (value) => refresh(() { price = value; rememberDraft(); }),
                            ),
                          ],
                        ),
                        Text(
                          t.get('barDragHint'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  ),
                  ],
                ),
              ),
            ),
          );
        }),
    ));
  }

  Widget _homeTopBarPreview(AppTranslations t) {
    final settings = _storeSettings;
    final showName = settings.showStoreName && settings.storeName.trim().isNotEmpty;
    final showLogo = settings.showStoreLogo && settings.storeLogoPath != null && settings.storeLogoPath!.trim().isNotEmpty;
    final weather = settings.showWeather && _weatherEnabled ? _weatherSnapshot : null;
    final city = _weatherRepository?.selectedCity ?? MoroccanCity.cities.first;
    final prayer = settings.showPrayerTimes ? MoroccanPrayerTimes.nextPrayer(city, _now) : null;
    final style = settings.topBarStyle;
    final decoration = switch (style) {
      StoreTopBarStyle.glass => BoxDecoration(color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white.withValues(alpha: 0.22))),
      StoreTopBarStyle.metallicGold => BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF805400), Color(0xFF6B4600), Color(0xFF805400)]), borderRadius: BorderRadius.circular(10)),
      StoreTopBarStyle.metallicSilver => BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFF4F4F4), Color(0xFF777D85), Color(0xFFE8EAED)]), borderRadius: BorderRadius.circular(10)),
      StoreTopBarStyle.metallicBlack => BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF555B63), Color(0xFF101216), Color(0xFF3A3F46)]), borderRadius: BorderRadius.circular(10)),
      StoreTopBarStyle.storeTheme => BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.94), borderRadius: BorderRadius.circular(10)),
    };
    final darkText = style == StoreTopBarStyle.metallicSilver;
    final foreground = style == StoreTopBarStyle.storeTheme ? Theme.of(context).colorScheme.onPrimary : darkText ? Colors.black : Colors.white;
    final muted = foreground;
    final identityBackground = switch (style) {
      StoreTopBarStyle.glass => Colors.white.withValues(alpha: 0.18),
      StoreTopBarStyle.metallicGold => const Color(0xFF51360F),
      StoreTopBarStyle.metallicSilver => const Color(0xFF353A42),
      StoreTopBarStyle.metallicBlack => const Color(0xFFB9C0C9),
      StoreTopBarStyle.storeTheme => Theme.of(context).colorScheme.secondaryContainer,
    };
    final identityForeground = style == StoreTopBarStyle.metallicSilver ? Colors.white : style == StoreTopBarStyle.storeTheme ? Theme.of(context).colorScheme.onSecondaryContainer : style == StoreTopBarStyle.metallicBlack ? const Color(0xFF171717) : style == StoreTopBarStyle.glass ? Colors.white : const Color(0xFFFFE7A0);
    final language = Localizations.localeOf(context).languageCode;
    const weekdays = [
      'weekdayMonday', 'weekdayTuesday', 'weekdayWednesday',
      'weekdayThursday', 'weekdayFriday', 'weekdaySaturday', 'weekdaySunday',
    ];
    String prayerKey(MoroccanPrayer value) => switch (value) { MoroccanPrayer.fajr => 'prayerFajr', MoroccanPrayer.sunrise => 'prayerSunrise', MoroccanPrayer.dhuhr => 'prayerDhuhr', MoroccanPrayer.asr => 'prayerAsr', MoroccanPrayer.maghrib => 'prayerMaghrib', MoroccanPrayer.isha => 'prayerIsha' };
    String hijriDate(DateTime value) {
      final jd = (value.millisecondsSinceEpoch / Duration.millisecondsPerDay).floor() + 2440588;
      final l = jd - 1948440 + 10632;
      final n = ((l - 1) / 10631).floor();
      final ll = l - 10631 * n + 354;
      final j = ((10985 - ll) / 5316).floor() * ((50 * ll) / 17719).floor() + (ll / 5670).floor() * ((43 * ll) / 15238).floor();
      final adjusted = ll - ((30 - j) / 15).floor() * ((17719 * j) / 50).floor() - (j / 16).floor() * ((15238 * j) / 43).floor() + 29;
      final month = ((24 * adjusted) / 709).floor();
      final day = adjusted - ((709 * month) / 24).floor();
      final year = 30 * n + j - 30;
      const monthsAr = ['محرم','صفر','ربيع الأول','ربيع الثاني','جمادى الأولى','جمادى الآخرة','رجب','شعبان','رمضان','شوال','ذو القعدة','ذو الحجة'];
      const monthsFr = ['Mouharram','Safar','Rabi I','Rabi II','Joumada I','Joumada II','Rajab','Chaabane','Ramadan','Chawwal','Dhou al-Qi’da','Dhou al-hijja'];
      const monthsEn = ['Muharram','Safar','Rabi I','Rabi II','Jumada I','Jumada II','Rajab','Sha’ban','Ramadan','Shawwal','Dhu al-Qi’dah','Dhu al-Hijjah'];
      final names = language == 'fr' ? monthsFr : language == 'en' ? monthsEn : monthsAr;
      return '$day ${names[month.clamp(1, 12) - 1]} $year';
    }
    Widget caption(String value, {bool strong = false}) => Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(color: strong ? foreground : muted, fontSize: 7, height: 1.0, fontWeight: strong ? FontWeight.w700 : FontWeight.w500));
    return Container(
      key: const ValueKey('home-top-bar-preview'),
      constraints: const BoxConstraints(minHeight: 38),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: decoration,
      child: Directionality(textDirection: TextDirection.ltr, child: Row(children: [
        if (showName || showLogo) Flexible(flex: 3, child: Container(
          constraints: const BoxConstraints(minWidth: 36, maxWidth: 100),
          padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 7, 2),
          decoration: BoxDecoration(color: identityBackground, borderRadius: const BorderRadiusDirectional.horizontal(start: Radius.circular(8), end: Radius.circular(16))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (showLogo) Padding(padding: const EdgeInsetsDirectional.only(end: 3), child: _logoPreview(size: 18)),
            if (showName) Flexible(child: Text(settings.storeName.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl, style: TextStyle(color: identityForeground, fontSize: 8, height: 1, fontWeight: FontWeight.w800))),
          ]),
        )),
        if (settings.showClock) Expanded(flex: 2, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(StoreDisplaySettings.formatClock(_now), textDirection: TextDirection.ltr, style: TextStyle(color: foreground, fontSize: 11, height: 1, fontWeight: FontWeight.w900)),
          if (settings.showGregorianDate) ...[caption(t.get(weekdays[_now.weekday - 1])), caption('${_now.day}/${_now.month}/${_now.year}', strong: true)],
        ])),
        if (weather != null) Expanded(flex: 2, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${weather.temperatureC.round()}°C', textDirection: TextDirection.ltr, style: TextStyle(color: foreground, fontSize: 9, fontWeight: FontWeight.w800)),
          caption(t.get(city.nameKey)),
        ])),
        if (prayer != null) Expanded(flex: 2, child: Column(mainAxisSize: MainAxisSize.min, children: [
          caption(t.get('nextPrayer')),
          Text('${t.get(prayerKey(prayer.prayer))} · ${prayer.formattedTime}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(color: foreground, fontSize: 8, fontWeight: FontWeight.w800)),
          if (settings.showHijriDate) caption(hijriDate(_now), strong: true),
        ])),
      ])),
    );
  }
  List<Product> _productsInSelectedPlaylist() {
    final selected = _selectedPlaylist();
    if (selected == null) return List<Product>.unmodifiable(products);
    final keys = Set<String>.from(selected['productKeys'] as List);
    return List<Product>.unmodifiable(
      products.where((product) => keys.contains(_productKey(product))),
    );
  }

  Widget _homeDisplayPreview(AppTranslations t) {
    final activeProducts = _productsInSelectedPlaylist();
    final firstProduct = activeProducts.isEmpty ? null : activeProducts.first;
    final imagePath = firstProduct?.mainImagePath;
    final imageSettings = firstProduct == null || firstProduct.imageDisplaySettings.isEmpty
        ? null
        : firstProduct.imageDisplaySettings.first;
    final nameBar = imageSettings?.nameBar;
    final priceBar = imageSettings?.priceBar;
    final previewSettings = _storeSettings.copyWith(
      productNameBar: nameBar ?? _storeSettings.productNameBar,
      productPriceBar: priceBar ?? _storeSettings.productPriceBar,
    );
    final template = _storeSettings.displayTemplate;
    final priceText = firstProduct == null ? '' :
      formatMoroccanPrice(firstProduct.price, Localizations.localeOf(context), unit: firstProduct.unit);
    return _sectionCard(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(t.get('displayPreview'), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.center,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 190),
          child: AspectRatio(
            aspectRatio: displaySurfaceAspectRatio(
              MediaQuery.sizeOf(context).width,
              MediaQuery.sizeOf(context).height,
              _storeSettings.displayDirection,
            ),
            child: GestureDetector(
              key: const ValueKey('home-display-preview-tap-target'),
              onTap: _startUnifiedDisplay,
              child: Container(
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
                child: Stack(fit: StackFit.expand, children: [
            if (imagePath != null)
              StoreDisplayImage(imagePath: imagePath, template: template, imageKey: const ValueKey('home-preview-image'))
            else const ColoredBox(color: Color(0xFF20242B)),
            if (firstProduct == null)
              Center(child: Text(t.get('previewActivePlaylistEmpty'), textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600))),
            if (firstProduct != null)
              ProductInfoOverlay(
                key: const ValueKey('shared-product-info-overlay'),
                settings: previewSettings,
                inset: _productInfoOverlayInset,
                nameText: firstProduct.name,
                priceText: priceText,
              ),
            Positioned(top: 5, left: 5, right: 5, child: _homeTopBarPreview(t)),
            PositionedDirectional(bottom: 5, start: 5, child: const Icon(Icons.open_in_full, color: Colors.white70, size: 17)),
                ]),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 5),
      Text(t.get('homePreviewHint'), style: Theme.of(context).textTheme.bodySmall),
    ]));
  }

  Widget _homeActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Key? key,
  }) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Icon(icon, size: 25, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    ),
  );


  Widget _homeSection(AppTranslations t) {
    final active = _selectedPlaylist();
    final activeName = active == null ? t.get('playlistShowAllProducts') : active['name'] as String;
    final activeCount = _productsInSelectedPlaylist().length;
    return ListView(
      key: const PageStorageKey('home-section'),
      padding: const EdgeInsets.all(16),
      children: [
        _homeDisplayPreview(t),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Text('${t.get('playlistActive')}: $activeName'),
                Text('${t.get('itemsCount')}: $activeCount'),
                Text('${t.get('itemDuration')}: ${_storeSettings.itemDurationSeconds} ${t.get('secondsUnit')}'),
                Text('${t.get('displayDirection')}: ${t.get(switch (_storeSettings.displayDirection) { 'vertical' => 'vertical', _ => 'horizontal' })}'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.65,
          children: [
            _homeActionCard(key: const ValueKey('home-card-products'), icon: Icons.add_box_outlined, title: t.get('addProduct'), subtitle: t.get('homeProducts'), onTap: addProduct),
            _homeActionCard(key: const ValueKey('home-card-content'), icon: Icons.video_library_outlined, title: t.get('manageContent'), subtitle: t.get('homeMedia'), onTap: () => setState(() { _selectedSection = 1; _showContentManagement = true; _contentTabIndex = 0; })),
            _homeActionCard(key: const ValueKey('home-card-style'), icon: Icons.dashboard_customize_outlined, title: t.get('customizeAppearance'), subtitle: t.get('customizeAppearanceHint'), onTap: _openProductBarLayoutEditor),
            _homeActionCard(key: const ValueKey('home-card-marquee'), icon: Icons.subtitles_outlined, title: t.get('marqueeSettings'), subtitle: t.get('homeMarquee'), onTap: () => setState(() => _selectedSection = 3)),
          ],
        ),
      ],
    );
  }

  Widget _contentSection(AppTranslations t) => Column(
    children: [
      Material(
        color: Theme.of(context).colorScheme.surface,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('content-back-to-display'),
            onPressed: () => setState(() => _showContentManagement = false),
            icon: const Icon(Icons.arrow_back),
            label: const Text('العودة إلى العرض'),
          ),
        ),
      ),
      Material(
        color: Theme.of(context).colorScheme.surface,
        child: TabBar(
          isScrollable: true,
          onTap: (index) {
            setState(() => _contentTabIndex = index);
            if (index == 1) unawaited(_loadMediaLibrary());
          },
          tabs: [
            Tab(text: t.get('navProducts')),
            Tab(text: t.get('mediaLibraryTitle')),
            Tab(text: t.get('playlistsTitle')),
          ],
        ),
      ),
      Expanded(
        child: IndexedStack(
          index: _contentTabIndex,
          children: [
            _productsLibrarySection(t),
            _mediaLibrarySection(t),
            _productPlaylistsSection(t),
          ],
        ),
      ),
    ],
  );

  Widget _productsLibrarySection(AppTranslations t) => ListView(
    key: const PageStorageKey('products-library-section'),
    padding: const EdgeInsets.all(16),
    children: [
      _sectionCard(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 12),
        FilledButton.icon(key: const ValueKey('products-add-button'), onPressed: addProduct, icon: const Icon(Icons.add), label: Text(t.get('addProduct'))),
        if (products.isEmpty)
          Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(t.get('productsLibraryEmpty')))),
        ...products.asMap().entries.map((entry) => Card(
          key: ValueKey('library-product-${entry.key}'),
          child: ListTile(
            leading: _productThumbnail(entry.value),
            title: Text(entry.value.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(formatMoroccanPrice(entry.value.price, Localizations.localeOf(context), unit: entry.value.unit)),
                if (entry.value.oldPrice != null)
                  Text(
                    formatMoroccanPrice(entry.value.oldPrice!, Localizations.localeOf(context)),
                    style: const TextStyle(decoration: TextDecoration.lineThrough),
                  ),
              ],
            ),
            trailing: IconButton(tooltip: t.get('deleteProduct'), icon: const Icon(Icons.delete_outline), onPressed: () => _deleteProduct(entry.key, entry.value)),
            onTap: () => _editProduct(entry.key, entry.value),
          ),
        )),
      ])),
    ],
  );


  Widget _mediaLibrarySection(AppTranslations t) => ListView(
    key: const PageStorageKey('media-library-section'),
    padding: const EdgeInsets.all(16),
    children: [
      _sectionCard(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.get('mediaLibraryTitle'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(t.get('mediaLibraryDescription')),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _isImportingImages ? null : _importMediaLibraryImages,
            icon: _isImportingImages ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_photo_alternate_outlined),
            label: Text(t.get('mediaAddFromGallery')),
          ),
          OutlinedButton.icon(
            onPressed: _isImportingImages ? null : _importMediaLibraryVideo,
            icon: const Icon(Icons.video_call_outlined),
            label: Text(t.get('mediaAddVideoFromGallery')),
          ),
          OutlinedButton.icon(onPressed: _isLoadingMediaLibrary ? null : _loadMediaLibrary, icon: const Icon(Icons.refresh), label: Text(t.get('refresh'))),
          FilledButton.icon(onPressed: _selectedMediaAssetIds.isEmpty ? null : _activateSelectedMedia, icon: const Icon(Icons.tv), label: Text(t.get('mediaShowSelected'))),
        ]),
        const SizedBox(height: 12),
        if (_isLoadingMediaLibrary) const Center(child: CircularProgressIndicator())
        else if (_mediaAssets.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Center(child: Text(t.get('mediaLibraryEmpty'))))
        else
          ..._mediaAssets.map((asset) {
            final visual = asset.mimeType.startsWith('image/') || asset.mimeType.startsWith('video/');
            return Card(
              key: ValueKey('media-asset-${asset.assetId}'),
              child: ListTile(
                leading: SizedBox(
                  width: 56,
                  height: 56,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: _resolvedMediaPaths[asset.assetId] == null
                            ? ColoredBox(
                                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                child: Icon(asset.mimeType.startsWith('video/') ? Icons.videocam_outlined : Icons.broken_image_outlined),
                              )
                            : asset.mimeType.startsWith('image/')
                                ? Image.file(
                                    File(_resolvedMediaPaths[asset.assetId]!),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
                                  )
                                : Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                                      const Icon(Icons.play_circle_outline, size: 28),
                                      PositionedDirectional(
                                        bottom: 2,
                                        end: 2,
                                        child: Text(
                                          asset.durationMs == null ? '—' : '${(asset.durationMs! / 1000).toStringAsFixed(1)}s',
                                          style: Theme.of(context).textTheme.labelSmall,
                                        ),
                                      ),
                                    ],
                                  ),
                      ),
                      PositionedDirectional(
                        top: -8,
                        start: -8,
                        child: Checkbox(
                          value: _selectedMediaAssetIds.contains(asset.assetId),
                          onChanged: visual ? (value) => _toggleMediaSelection(asset.assetId, value == true) : null,
                        ),
                      ),
                    ],
                  ),
                ),
                title: Text(asset.mimeType.startsWith('video/') ? t.get('mediaVideo') : t.get('mediaImage')),
                subtitle: Text('${(asset.byteSize / (1024 * 1024)).toStringAsFixed(1)} MB'),
                trailing: IconButton(
                  tooltip: t.get('deleteAdvertisingImage'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteMediaAsset(asset),
                ),
                onTap: visual ? () => _toggleMediaSelection(asset.assetId, !_selectedMediaAssetIds.contains(asset.assetId)) : null,
              ),
            );
          }),
      ])),
    ],
  );

  Widget _productPlaylistsSection(AppTranslations t) => ListView(
    key: const PageStorageKey('product-playlists-section'),
    padding: const EdgeInsets.all(16),
    children: [
      _sectionCard(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t.get('playlistsTitle'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(t.get('playlistsDescription')),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _createProductPlaylist, icon: const Icon(Icons.add), label: Text(t.get('playlistCreate'))),
        if (_productPlaylists.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Center(child: Text(t.get('playlistsEmpty')))),
        ..._productPlaylists.map((playlist) {
          final id = playlist['id'] as String;
          final keys = Set<String>.from(playlist['productKeys'] as List);
          return Card(
            key: ValueKey('product-playlist-$id'),
            child: ExpansionTile(
              initiallyExpanded: _selectedProductPlaylistId == id,
              title: Text(playlist['name'] as String),
              subtitle: Text('${keys.length} / ${products.length}'),
              leading: Radio<String>(value: id, groupValue: _selectedProductPlaylistId, onChanged: _selectProductPlaylist),
              trailing: IconButton(tooltip: t.get('playlistDelete'), onPressed: () => _deleteProductPlaylist(id), icon: const Icon(Icons.delete_outline)),
              children: [
                if (products.isEmpty)
                  Padding(padding: const EdgeInsets.all(16), child: Text(t.get('playlistAddProductsEmpty')))
                else
                  ...products.map((product) => CheckboxListTile(
                    dense: true,
                    value: keys.contains(_productKey(product)),
                    title: Text(product.name),
                    subtitle: Text(formatMoroccanPrice(product.price, Localizations.localeOf(context), unit: product.unit)),
                    onChanged: (value) => _toggleProductInPlaylist(id, product, value == true),
                  )),
              ],
            ),
          );
        }),
        if (_productPlaylists.isNotEmpty)
          TextButton.icon(onPressed: () => _selectProductPlaylist(null), icon: const Icon(Icons.select_all), label: Text(t.get('playlistShowAllProducts'))),
      ])),
    ],
  );

  Widget _displaySection(AppTranslations t) => ListView(
    key: const PageStorageKey('display-section'),
    padding: const EdgeInsets.all(16),
    children: [
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.get('displayTemplate'), style: Theme.of(context).textTheme.titleMedium),
          DropdownButtonFormField<StoreDisplayTemplate>(
            key: const ValueKey('display-template-selector'),
            value: _storeSettings.displayTemplate,
            decoration: InputDecoration(labelText: t.get('displayTemplate')),
            items: StoreDisplayTemplate.values.map((template) => DropdownMenuItem(
              value: template,
              child: Text(t.get(switch (template) {
                StoreDisplayTemplate.fullScreen => 'templateFullScreen',
                StoreDisplayTemplate.blurredBackground => 'templateBlurredBackground',
                StoreDisplayTemplate.infoBar => 'templateInfoBar',
              })),
            )).toList(),
            onChanged: (value) { if (value != null) _saveStoreSettings(displayTemplate: value); },
          ),
          const SizedBox(height: 12),
          Text(t.get('displayContent'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const SizedBox(height: 12),
          if (products.isNotEmpty)
            ...products.asMap().entries.map((entry) => Card(
              key: ValueKey('display-product-${entry.key}'),
              child: ListTile(
                leading: _productThumbnail(entry.value),
                title: Text(entry.value.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(formatMoroccanPrice(
                      entry.value.price,
                      Localizations.localeOf(context),
                      unit: entry.value.unit,
                    )),
                    if (entry.value.oldPrice != null)
                      Text(
                        formatMoroccanPrice(entry.value.oldPrice!, Localizations.localeOf(context)),
                        style: const TextStyle(decoration: TextDecoration.lineThrough),
                      ),
                  ],
                ),
              ),
            )),
          ..._activePlaylistItems.map((item) => Card(
            key: ValueKey('display-ad-${item.assetId}'),
            child: ListTile(
              leading: Icon(item.mediaType == PlaybackMediaType.video
                  ? Icons.video_file_outlined
                  : Icons.image_outlined),
              title: Text(t.get('advertisingImage')),
              subtitle: Text(t.get('importedDisplayMedia')),
            ),
          )),
          Text(
            products.isEmpty && !_hasActivePlaylist
                ? t.get('displayAddProductOrImport')
                : t.get('unifiedDisplayDescription'),
          ),
          const SizedBox(height: 12),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('start-display-section-button'),
            onPressed: _isLoadingPlayback ||
                    _isCheckingPlaylistAvailability ||
                    (products.isEmpty && !_hasActivePlaylist && !_playlistAvailabilityFailed)
                ? null
                : _startUnifiedDisplay,
            icon: _isLoadingPlayback
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_arrow),
            label: Text(t.get('startUnifiedDisplay')),
          ),
          const SizedBox(height: 8),
          Text(
            '${products.length} · ${_activePlaylistItems.length}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      )),
    ],
  );

  Widget _productThumbnail(Product product) {
    final path = product.mainImagePath;
    if (path == null) return const Icon(Icons.inventory_2_outlined);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Image.file(
            File(path),
            width: 52,
            height: 52,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.inventory_2_outlined),
          ),
        ),
        if (product.imagePaths.length > 1)
          PositionedDirectional(
            bottom: -5,
            end: -7,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                product.imagePaths.length.toString(),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontSize: 10,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _myStoreSection(AppTranslations t) => ListView(
    key: const PageStorageKey('my-store-section'),
    padding: const EdgeInsets.all(16),
    children: [
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.get('storeDisplaySettings'), style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Center(child: _logoPreview(size: 112)),
          OutlinedButton.icon(onPressed: _pickStoreLogo, icon: const Icon(Icons.photo_library_outlined), label: Text(t.get('chooseStoreLogo'))),
          if (_storeSettings.storeLogoPath != null)
            TextButton.icon(onPressed: _removeStoreLogo, icon: const Icon(Icons.delete_outline), label: Text(t.get('removeStoreLogo'))),
          TextField(
            controller: _storeNameController,
            decoration: InputDecoration(labelText: t.get('storeName'), hintText: t.get('storeNameHint')),
            textInputAction: TextInputAction.done,
            onChanged: (value) {
              _storeNameSaveDebounce?.cancel();
              _storeNameSaveDebounce = Timer(const Duration(milliseconds: 450), () {
                if (mounted) unawaited(_saveStoreSettings(storeName: value.trim()));
              });
            },
          ),
          const SizedBox(height: 12),
          ListTile(
            key: const ValueKey('store-type-settings-entry'),
            contentPadding: EdgeInsets.zero,
            title: Text(t.get('storeType')),
            subtitle: Text(StoreTypeCatalog.all.where((item) => item.value == _storeSettings.storeType).map((item) => t.get(item.translationKey)).firstOrNull ?? t.get('storeTypeSelectionTitle')),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openStoreTypeSelection,
          ),
          DropdownButtonFormField<MoroccanCity>(
            value: _weatherRepository?.selectedCity ?? MoroccanCity.cities.first,
            decoration: InputDecoration(labelText: t.get('weatherCity')),
            items: MoroccanCity.cities.map((city) => DropdownMenuItem(value: city, child: Text(t.get(city.nameKey)))).toList(),
            onChanged: (city) { if (city != null) _refreshWeather(city); },
          ),
        ],
      )),
    ],
  );

  Widget _settingsSection(AppTranslations t, Locale locale) => ListView(
    key: const PageStorageKey('settings-section'),
    padding: const EdgeInsets.all(16),
    children: [
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.get('language'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _languageChoice(const Locale('ar'), 'العربية', locale),
            _languageChoice(const Locale('fr'), 'Français', locale),
            _languageChoice(const Locale('en'), 'English', locale),
          ]),
        ],
      )),
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('تخصيص الشاشة', style: Theme.of(context).textTheme.titleMedium),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(t.get('showStoreName')), value: _storeSettings.showStoreName, onChanged: (v) => _saveStoreSettings(showStoreName: v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('إظهار الساعة والتاريخ الميلادي'), value: _storeSettings.showClock, onChanged: (v) => _saveStoreSettings(showClock: v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(t.get('weatherShow')), value: _storeSettings.showWeather, onChanged: (v) { _saveStoreSettings(showWeather: v); if (v != _weatherEnabled) _setWeatherEnabled(v); }),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('إظهار الصلاة والتاريخ الهجري'), value: _storeSettings.showPrayerTimes, onChanged: (v) => _saveStoreSettings(showPrayerTimes: v)),
        ],
      )),
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('توقيت العرض واتجاهه', style: Theme.of(context).textTheme.titleMedium),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t.get('itemDuration')),
            subtitle: Slider(
              value: _storeSettings.itemDurationSeconds.toDouble(),
              min: 3, max: 60, divisions: 57,
              label: '${_storeSettings.itemDurationSeconds} ${t.get('secondsUnit')}',
              onChanged: (value) {
                final next = _storeSettings.copyWith(itemDurationSeconds: value.round());
                setState(() => _storeSettings = next);
                _saveStoreSettings(itemDurationSeconds: next.itemDurationSeconds);
              },
            ),
          ),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'horizontal', label: Text(t.get('horizontal')), icon: Icon(Icons.swap_horiz)),
              ButtonSegment(value: 'vertical', label: Text(t.get('vertical')), icon: Icon(Icons.swap_vert)),
            ],
            selected: {_storeSettings.displayDirection},
            onSelectionChanged: (values) {
              final next = _storeSettings.copyWith(displayDirection: values.first);
              setState(() => _storeSettings = next);
              _saveStoreSettings(displayDirection: values.first);
            },
          ),
        ],
      )),
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('تأثير الانتقال', style: Theme.of(context).textTheme.titleMedium),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'fade', label: Text('تلاشي')),
              ButtonSegment(value: 'slide', label: Text('انزلاق')),
              ButtonSegment(value: 'scale', label: Text('تكبير')),
            ],
            selected: {_storeSettings.transitionEffect},
            onSelectionChanged: (values) {
              final next = _storeSettings.copyWith(transitionEffect: values.first);
              setState(() => _storeSettings = next);
              _saveStoreSettings(transitionEffect: values.first);
            },
          ),
        ],
      )),
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('الشريط المتحرك', style: Theme.of(context).textTheme.titleMedium),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('إظهار الشريط المتحرك'), value: _marqueeEnabled, onChanged: (v) { setState(() => _marqueeEnabled = v); _saveDisplayControl(_marqueeEnabledKey, v); }),
          TextField(
            key: const ValueKey('marquee-text-field'),
            enabled: _marqueeEnabled,
            decoration: const InputDecoration(labelText: 'نص الشريط المتحرك'),
            controller: _marqueeController,
            onChanged: (v) { _marqueeText = v; _saveDisplayControl(_marqueeTextKey, v); },
          ),
        ],
      )),
      _sectionCard(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('شكل الشريط العلوي', style: Theme.of(context).textTheme.titleMedium),
          DropdownButtonFormField<StoreTopBarStyle>(
            key: const ValueKey('top-bar-style-selector'),
            value: _storeSettings.topBarStyle,
            decoration: const InputDecoration(labelText: 'الشكل'),
            items: StoreTopBarStyle.values.map((style) => DropdownMenuItem(value: style, child: Text(switch (style) {
              StoreTopBarStyle.glass => 'شفاف زجاجي',
              StoreTopBarStyle.metallicGold => 'ذهبي',
              StoreTopBarStyle.metallicSilver => 'فضي',
              StoreTopBarStyle.metallicBlack => 'أسود',
              StoreTopBarStyle.storeTheme => 'لون السمة',
            }))).toList(),
            onChanged: (v) { if (v != null) _saveStoreSettings(topBarStyle: v); },
          ),
        ],
      )),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    final locale = Localizations.localeOf(context);
    final sections = [
      _homeSection(t),
      _showContentManagement
          ? DefaultTabController(
              length: 3,
              initialIndex: _contentTabIndex,
              child: _contentSection(t),
            )
          : _displaySection(t),
      _myStoreSection(t),
      _settingsSection(t, locale),
    ];
    final labels = [t.get('navHome'), t.get('navDisplay'), t.get('navStore'), t.get('navSettings')];
    final icons = [Icons.home_outlined, Icons.tv_outlined, Icons.storefront_outlined, Icons.settings_outlined];
    return Scaffold(
      appBar: AppBar(
        leading: null,
        title: Text(t.get('appTitle')),
      ),
      body: sections[_selectedSection.clamp(0, sections.length - 1)],
      bottomNavigationBar: NavigationBar(
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: _selectedSection.clamp(0, 3),
        onDestinationSelected: (index) => setState(() { _selectedSection = index; _showContentManagement = false; }),
        destinations: List.generate(4, (index) => NavigationDestination(
          icon: Icon(icons[index]),
          selectedIcon: Icon([Icons.home, Icons.tv, Icons.storefront, Icons.settings][index]),
          label: labels[index],
        )),
      ),
    );
  }

  Widget _languageChoice(Locale choice, String label, Locale selected) {
    final isSelected = choice.languageCode == selected.languageCode;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: isSelected ? null : (_) => widget.onLocaleChanged?.call(choice),
    );
  }
}


class _CreateProductPlaylistDialog extends StatefulWidget {
  const _CreateProductPlaylistDialog();

  @override
  State<_CreateProductPlaylistDialog> createState() =>
      _CreateProductPlaylistDialogState();
}

class _CreateProductPlaylistDialogState
    extends State<_CreateProductPlaylistDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return AlertDialog(
      title: Text(t.get('playlistCreate')),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 40,
        decoration: InputDecoration(labelText: t.get('playlistName')),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t.get('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(t.get('save')),
        ),
      ],
    );
  }
}

class _StoreLogoCropDialog extends StatefulWidget {
  const _StoreLogoCropDialog({required this.imageBytes});
  final Uint8List imageBytes;

  @override
  State<_StoreLogoCropDialog> createState() => _StoreLogoCropDialogState();
}

class _StoreLogoCropDialogState extends State<_StoreLogoCropDialog> {
  final CropController _controller = CropController();
  bool _cropping = false;

  void _handleCrop(CropResult result) {
    switch (result) {
      case CropSuccess(:final croppedImage):
        if (mounted) Navigator.of(context).pop(croppedImage);
        return;
      case CropFailure():
        if (mounted) {
          setState(() => _cropping = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppTranslations.of(context).get('logoOperationFailed'))),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return AlertDialog(
      title: Text(t.get('cropStoreLogo')),
      content: SizedBox(
        width: 320,
        height: 320,
        child: Crop(
          image: widget.imageBytes,
          controller: _controller,
          aspectRatio: 1,
          interactive: true,
          onCropped: _handleCrop,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _cropping ? null : () => Navigator.pop(context),
          child: Text(t.get('cancel')),
        ),
        FilledButton(
          onPressed: _cropping
              ? null
              : () {
                  setState(() => _cropping = true);
                  _controller.crop();
                },
          child: Text(t.get('cropAndSave')),
        ),
      ],
    );
  }
}
