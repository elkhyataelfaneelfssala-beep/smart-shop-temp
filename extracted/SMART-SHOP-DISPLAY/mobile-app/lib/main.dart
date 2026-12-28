import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/display/active_playlist_playback_loader.dart';
import 'core/display/playback_screen.dart';
import 'core/display/store_display_settings.dart';
import 'core/prayer/moroccan_prayer_times.dart';
import 'core/identity/display_identity.dart';
import 'core/localization/app_translations.dart';
import 'core/identity/local_display_identity_provider.dart';
import 'core/storage/local_image_import_service.dart';
import 'core/storage/local_image_playlist_service.dart';
import 'core/storage/media_storage_bootstrap.dart';
import 'core/storage/storage_models.dart';
import 'core/weather/weather_card.dart';
import 'core/weather/weather_models.dart';
import 'core/weather/weather_repository.dart';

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
      error = AppTranslations.of(context).get('productNameRequired');
    } else if (original == null || original <= 0) {
      error = AppTranslations.of(context).get('priceBeforeInvalid');
    } else if (discountedText.isNotEmpty &&
        (discounted == null || discounted <= 0)) {
      error = AppTranslations.of(context).get('priceAfterInvalid');
    } else if (discounted != null && discounted >= original) {
      error = AppTranslations.of(context).get('priceAfterMustBeLower');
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
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return AlertDialog(
    scrollable: true,
    title: Text(t.get('editProduct')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _nameController,
          decoration: InputDecoration(labelText: t.get('productName')),
        ),
        TextField(
          controller: _priceController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: t.get('priceBefore')),
        ),
        TextField(
          controller: _promoPriceController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: t.get('priceAfterOptional'),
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

  @override
  void initState() {
    super.initState();
    _restoreLocale();
  }

  Future<void> _restoreLocale() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(localeStorageKey);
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
    home: DashboardScreen(
      mediaStorageBootstrap: widget.mediaStorageBootstrap,
      onLocaleChanged: _selectLocale,
    ),
  );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    this.mediaStorageBootstrap,
    this.identityProvider,
    this.loadPlayback,
    this.importAndActivateImages,
    this.onLocaleChanged,
  });

  final MediaStorageBootstrap? mediaStorageBootstrap;
  final DisplayIdentityProvider? identityProvider;
  final DashboardPlaybackLoader? loadPlayback;
  final DashboardImageImportAndActivate? importAndActivateImages;
  final ValueChanged<Locale>? onLocaleChanged;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const String productsStorageKey = 'smart_shop_display_products_v1';

  List<Product> products = _demoProducts();
  StoreDisplaySettings _storeSettings = const StoreDisplaySettings();
  late final TextEditingController _storeNameController =
      TextEditingController();
  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  WeatherRepository? _weatherRepository;
  WeatherSnapshot? _weatherSnapshot;
  bool _weatherEnabled = true;
  bool _weatherLoading = false;
  bool _weatherRefreshFailed = false;

  @override
  void dispose() {
    _weatherRepository?.dispose();
    _clockTimer?.cancel();
    _storeNameController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadSavedProducts();
    _loadStoreSettings();
    _loadWeather();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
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
      setState(() { _weatherSnapshot = result ?? repository.cached; _weatherRefreshFailed = result == null; });
    } catch (_) {
      if (mounted) setState(() => _weatherRefreshFailed = true);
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
      setState(() { _weatherSnapshot = snapshot; _weatherRefreshFailed = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() => _weatherRefreshFailed = true);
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

  Future<void> _saveStoreSettings({
    String? storeName,
    bool? showStoreName,
    bool? showClock,
    bool? showPrayerTimes,
  }) async {
    final updated = _storeSettings.copyWith(
      storeName: storeName,
      showStoreName: showStoreName,
      showClock: showClock,
      showPrayerTimes: showPrayerTimes,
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

  void _showStoreSettingsMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static List<Product> _demoProducts() => [
    Product(name: 'قميص رجالي', price: 180, currency: 'MAD', promoPrice: 149),
    Product(name: 'سروال كلاسيكي', price: 220, currency: 'MAD'),
  ];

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
            ? AppTranslations.of(context).get('importCancelled')
            : AppTranslations.of(context).get('importSuccess'),
      );
    } catch (_) {
      if (!mounted) return;
      _showImportMessage(AppTranslations.of(context).get('importFailed'));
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
                storeSettings: _storeSettings,
                weatherSnapshot: _weatherSnapshot,
                showWeather: _weatherEnabled,
                prayerCity: _weatherRepository?.selectedCity ?? MoroccanCity.cities.first,
              ),
            ),
          );
          break;
        case ActivePlaylistPlaybackStatus.noActivePlaylist:
          _showPlaybackMessage(AppTranslations.of(context).get('noActivePlaylistYet'));
          break;
        case ActivePlaylistPlaybackStatus.emptyPlaylist:
          _showPlaybackMessage(AppTranslations.of(context).get('activePlaylistEmpty'));
          break;
        case ActivePlaylistPlaybackStatus.noVisualItems:
          _showPlaybackMessage(AppTranslations.of(context).get('noVisualItems'));
          break;
      }
    } catch (_) {
      if (!mounted) return;
      _showPlaybackMessage(AppTranslations.of(context).get('playbackLoadFailed'));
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
    final t = AppTranslations.of(context);
    final name = TextEditingController();
    final price = TextEditingController();
    try {
      final result = await showDialog<Product>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(t.get('addProduct')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: t.get('productName'))),
            TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: t.get('priceBefore'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(t.get('cancel'))),
            FilledButton(onPressed: () {
              final value = double.tryParse(price.text.trim().replaceAll(',', '.'));
              if (name.text.trim().isEmpty || value == null || value <= 0) {
                _showProductMessage(t.get('addProductInvalid'));
                return;
              }
              Navigator.pop(dialogContext, Product(name: name.text.trim(), price: value, currency: 'MAD'));
            }, child: Text(t.get('addProduct'))),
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
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    final locale = Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(t.get('appTitle')),
        actions: [
          IconButton(
            onPressed: addProduct,
            icon: const Icon(Icons.add_box_outlined),
            tooltip: t.get('addProduct'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(child: ListTile(
            leading: const Icon(Icons.storefront),
            title: Text(t.get('store')),
            subtitle: Text(t.get('localDemo')),
          )),
          Card(child: ListTile(
            leading: const Icon(Icons.tv),
            title: Text(t.get('screens')),
            subtitle: Text(t.get('noPairedScreen')),
          )),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.get('language'), style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _languageChoice(const Locale('ar'), 'العربية', locale),
                      _languageChoice(const Locale('fr'), 'Français', locale),
                      _languageChoice(const Locale('en'), 'English', locale),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                WeatherCard(
                  snapshot: _weatherSnapshot,
                  city: _weatherRepository?.selectedCity ?? MoroccanCity.cities.first,
                  enabled: _weatherEnabled,
                  loading: _weatherLoading,
                  onEnabledChanged: _setWeatherEnabled,
                  onRefresh: _refreshWeather,
                  onCityChanged: (city) => _refreshWeather(city),
                ),
                if (_weatherEnabled && _weatherRefreshFailed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        t.get('weatherOffline'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Builder(
            builder: (context) {
              final city =
                  _weatherRepository?.selectedCity ?? MoroccanCity.cities.first;
              final localNow = MoroccanPrayerTimes.localDateTime(_now);
              final schedule = MoroccanPrayerTimes.schedule(city, localNow);
              final next = MoroccanPrayerTimes.nextPrayer(city, _now);
              String prayerKey(MoroccanPrayer prayer) => switch (prayer) {
                    MoroccanPrayer.fajr => 'prayerFajr',
                    MoroccanPrayer.sunrise => 'prayerSunrise',
                    MoroccanPrayer.dhuhr => 'prayerDhuhr',
                    MoroccanPrayer.asr => 'prayerAsr',
                    MoroccanPrayer.maghrib => 'prayerMaghrib',
                    MoroccanPrayer.isha => 'prayerIsha',
                  };
              final entries = [
                schedule.fajr,
                schedule.sunrise,
                schedule.dhuhr,
                schedule.asr,
                schedule.maghrib,
                schedule.isha,
              ];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.get('prayerTimes'),
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      Text(t.get(city.nameKey)),
                      const SizedBox(height: 8),
                      ...entries.map((entry) {
                        final isNext = entry.prayer == next.prayer;
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            t.get(prayerKey(entry.prayer)),
                            style: TextStyle(
                              fontWeight:
                                  isNext ? FontWeight.bold : FontWeight.normal,
                              color: isNext
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                          ),
                          trailing: Text(
                            entry.formattedTime,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontWeight:
                                  isNext ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                        );
                      }),
                      const Divider(),
                      Text(
                        '${t.get('nextPrayer')}: '
                        '${t.get(prayerKey(next.prayer))} · '
                        '${next.formattedTime}',
                        textDirection: TextDirection.rtl,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text(t.get('showPrayerTimes')),
            value: _storeSettings.showPrayerTimes,
            onChanged: (value) =>
                _saveStoreSettings(showPrayerTimes: value),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.get('storeDisplaySettings'),
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _storeNameController,
                    decoration: InputDecoration(
                      labelText: t.get('storeName'),
                      hintText: t.get('storeNameHint'),
                    ),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (value) =>
                        _saveStoreSettings(storeName: value.trim()),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.get('showStoreName')),
                    value: _storeSettings.showStoreName,
                    onChanged: (value) =>
                        _saveStoreSettings(showStoreName: value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.get('showClock')),
                    value: _storeSettings.showClock,
                    onChanged: (value) =>
                        _saveStoreSettings(showClock: value),
                  ),
                  if (_storeSettings.showStoreName &&
                      _storeSettings.storeName.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_storeSettings.storeName),
                    ),
                  if (_storeSettings.showClock)
                    Text('${t.get('currentTime')}: '
                        '${StoreDisplaySettings.formatClock(_now)}'),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton(
                      onPressed: () => _saveStoreSettings(
                        storeName: _storeNameController.text.trim(),
                      ),
                      child: Text(t.get('saveStoreName')),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: Text(t.get('playActivePlaylist')),
              trailing: _isLoadingPlayback
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.play_arrow),
              enabled: !_isLoadingPlayback,
              onTap: _isLoadingPlayback ? null : _startPlayback,
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.add_photo_alternate_outlined),
              title: Text(t.get('importImages')),
              subtitle: Text(t.get('chooseGalleryImages')),
              trailing: _isImportingImages
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.image_outlined),
              enabled: !_isImportingImages,
              onTap: _isImportingImages ? null : _importImagesForDisplay,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(t.get('productCatalog'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          ),
          ...products.asMap().entries.map((entry) {
            final product = entry.value;
            final subtitle = product.promoPrice == null
                ? '${product.price.toStringAsFixed(2)} ${product.currency}'
                : '${product.promoPrice!.toStringAsFixed(2)} ${product.currency}  •  ${t.get('beforeDiscountInline')} ${product.price.toStringAsFixed(2)}';
            return Card(child: ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(product.name),
              subtitle: Text(subtitle, textDirection: TextDirection.ltr),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _editProduct(entry.key, product),
            ));
          }),
          const SizedBox(height: 12),
          Card(child: ListTile(
            leading: const Icon(Icons.sync),
            title: Text(t.get('sync')),
            subtitle: Text(t.get('syncOfflineDemo')),
          )),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addProduct,
        icon: const Icon(Icons.add),
        label: Text(t.get('addProduct')),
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
