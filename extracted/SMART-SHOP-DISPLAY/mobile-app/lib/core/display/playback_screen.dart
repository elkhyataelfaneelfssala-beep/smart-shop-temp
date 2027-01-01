import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'playback_controller.dart';
import 'store_display_settings.dart';
import 'product_info_overlay.dart';
import '../localization/app_translations.dart';
import 'playback_plan.dart';
import '../weather/weather_models.dart';
import '../prayer/moroccan_prayer_times.dart';



class StoreDisplayImage extends StatelessWidget {
  const StoreDisplayImage({super.key, required this.imagePath, required this.template, this.imageKey});
  final String imagePath;
  final StoreDisplayTemplate template;
  final Key? imageKey;

  Widget _image(BoxFit fit, {Key? key}) => Image.file(
    File(imagePath),
    key: key,
    fit: fit,
    width: double.infinity,
    height: double.infinity,
    gaplessPlayback: true,
    errorBuilder: (_, __, ___) => const ColoredBox(
      color: Color(0xFF20242B),
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: Colors.white70,
          size: 72,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    switch (template) {
      case StoreDisplayTemplate.fullScreen:
        return ColoredBox(
          color: Colors.black,
          child: _image(BoxFit.cover, key: imageKey),
        );

      case StoreDisplayTemplate.blurredBackground:
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 22,
                  sigmaY: 22,
                ),
                child: _image(BoxFit.cover),
              ),
            ),
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x55000000),
              ),
            ),
            Center(
              child: _image(BoxFit.contain, key: imageKey),
            ),
          ],
        );

      case StoreDisplayTemplate.infoBar:
        return ColoredBox(
          color: Colors.black,
          child: Center(
            child: _image(BoxFit.contain, key: imageKey),
          ),
        );
    }
  }
}



/// A product slide included in the unified store display sequence.
class CatalogDisplayItem {
  const CatalogDisplayItem({
    required this.name,
    required this.priceText,
    required this.imagePath,
    this.originalPriceText,
    this.badgeText,
    this.nameBar,
    this.priceBar,
    this.template,
  });

  final String name;
  final String priceText;
  final String? imagePath;
  final String? originalPriceText;
  final String? badgeText;
  final ProductInfoBarSettings? nameBar;
  final ProductInfoBarSettings? priceBar;
  final StoreDisplayTemplate? template;
}

/// Renders a cyclic, full-screen image/video playback plan.
class PlaybackScreen extends StatefulWidget {
  const PlaybackScreen({
    super.key,
    required this.items,
    required this.baseDirectory,
    this.itemBuilder,
    this.storeSettings = const StoreDisplaySettings(),
    this.weatherSnapshot,
    this.showWeather = true,
    this.prayerCity,
    this.now = DateTime.now,
    this.catalogItems = const <CatalogDisplayItem>[],
    this.marqueeEnabled = false,
    this.marqueeText = '',
  });

  final Iterable<PlaybackPlanItem> items;
  final String baseDirectory;

  /// Optional content builder for tests and custom playback surfaces.
  ///
  /// The callback must be invoked when the item has finished.
  final Widget Function(PlaybackPlanItem item, VoidCallback onFinished)?
      itemBuilder;
  final StoreDisplaySettings storeSettings;
  final WeatherSnapshot? weatherSnapshot;
  final bool showWeather;
  final MoroccanCity? prayerCity;
  final DateTime Function() now;
  final List<CatalogDisplayItem> catalogItems;
  final bool marqueeEnabled;
  final String marqueeText;

  @override
  State<PlaybackScreen> createState() => _PlaybackScreenState();
}

class _PlaybackScreenState extends State<PlaybackScreen> {
  late final PlaybackController _playbackController;
  Timer? _itemTimer;
  Timer? _exitControlsTimer;
  Timer? _clockTimer;
  late DateTime _now;
  VideoPlayerController? _videoController;
  VoidCallback? _videoListener;
  PlaybackPlanItem? _activeItem;
  int _itemGeneration = 0;
  bool _transitionStarted = false;
  bool _showExitButton = false;
  late final Map<String, CatalogDisplayItem> _catalogItemsByAssetId;

  @override
  void initState() {
    super.initState();
    _now = widget.now();
    _catalogItemsByAssetId = {
      for (var index = 0; index < widget.catalogItems.length; index++)
        _catalogAssetId(index): widget.catalogItems[index],
    };
    final catalogPlan = <PlaybackPlanItem>[
      for (var index = 0; index < widget.catalogItems.length; index++)
        PlaybackPlanItem(
          assetId: _catalogAssetId(index),
          position: index,
          mediaType: PlaybackMediaType.image,
          filePath: widget.catalogItems[index].imagePath ?? '',
          durationMs: widget.storeSettings.itemDurationSeconds * 1000,
        ),
    ];
    _playbackController = PlaybackController([
      ...catalogPlan,
      ...widget.items,
    ]);
    _activateCurrentItem();
    if (widget.storeSettings.showClock || widget.storeSettings.showPrayerTimes) {
      _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() => _now = widget.now());
      });
    }
  }

  String _catalogAssetId(int index) => '__catalog_product__$index';

  Color? _barBackgroundColor(ProductInfoBarSettings settings) =>
      switch (settings.background) {
        ProductInfoBackground.none => null,
        ProductInfoBackground.translucent => Colors.black.withValues(alpha: settings.opacity),
        ProductInfoBackground.red => Colors.red.withValues(alpha: settings.opacity),
        ProductInfoBackground.yellow => Colors.yellow.withValues(alpha: settings.opacity),
        ProductInfoBackground.green => Colors.green.withValues(alpha: settings.opacity),
        ProductInfoBackground.black => Colors.black.withValues(alpha: settings.opacity),
        ProductInfoBackground.white => Colors.white.withValues(alpha: settings.opacity),
      };

  Color _barTextColor(ProductInfoBarSettings settings) {
    if (settings.textColor != 'auto') {
      return switch (settings.textColor) {
        'red' => Colors.red, 'yellow' => Colors.yellow, 'green' => Colors.green,
        'black' => Colors.black, 'white' => Colors.white, _ => Colors.white,
      };
    }
    return settings.background == ProductInfoBackground.yellow ||
            settings.background == ProductInfoBackground.white
        ? Colors.black : Colors.white;
  }

  Color _namedBarColor(String value) => switch (value) {
    'red' => Colors.red, 'yellow' => Colors.yellow, 'green' => Colors.green,
    'black' => Colors.black, 'white' => Colors.white, _ => Colors.white,
  };

  Widget _productInfoBar({
    required ProductInfoBarSettings settings,
    required Widget child,
    required double baseFontSize,
    required bool compact,
    required bool isPrice,
    required double surfaceFactor,
  }) {
    if (!settings.visible) return const SizedBox.shrink();
    final effectiveScale =
        settings.scale.clamp(0.7, 1.6).toDouble() * surfaceFactor;
    final background = _barBackgroundColor(settings);
    final textColor = _barTextColor(settings);
    final radius = switch (settings.shape) {
      ProductInfoBarShape.rounded => BorderRadius.circular(24 * surfaceFactor),
      ProductInfoBarShape.softCorners => BorderRadius.circular(8 * surfaceFactor),
      ProductInfoBarShape.square || ProductInfoBarShape.fullWidth => BorderRadius.zero,
      ProductInfoBarShape.discountStar => BorderRadius.circular(12 * surfaceFactor),
    };
    final horizontal = (compact ? 10.0 : 16.0) * effectiveScale;
    final vertical = (compact ? 6.0 : 9.0) * effectiveScale;
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: radius,
        border: settings.showBorder
            ? Border.all(
                color: _namedBarColor(settings.borderColor),
                width: 1.5 * surfaceFactor,
              )
            : null,
        boxShadow: settings.shadowEnabled || settings.background == ProductInfoBackground.none
            ? [
                BoxShadow(
                  color: Colors.black54,
                  blurRadius: 4 * surfaceFactor,
                  offset: Offset(surfaceFactor, surfaceFactor),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: textColor,
            fontSize: baseFontSize * effectiveScale,
            fontWeight: settings.bold ? FontWeight.w800 : FontWeight.w600,
            shadows: settings.background == ProductInfoBackground.none
                ? const [Shadow(color: Colors.black87, blurRadius: 3)]
                : null,
          ),
          child: IconTheme.merge(
            data: IconThemeData(
              color: textColor,
              size: baseFontSize * effectiveScale,
            ),
            child: child,
          ),
        ),
      ),
    );
    final shaped = settings.shape == ProductInfoBarShape.fullWidth
        ? SizedBox(width: double.infinity, child: Center(child: decorated))
        : settings.shape == ProductInfoBarShape.discountStar && isPrice
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  Icons.star,
                  color: Colors.amber,
                  size: baseFontSize * effectiveScale,
                ),
                SizedBox(width: 4 * surfaceFactor),
                decorated,
              ])
            : decorated;
    return shaped;
  }

  Widget _catalogProductInfo(
    CatalogDisplayItem product, {
    required bool compact,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final surfaceWidth = constraints.maxWidth.isFinite
            ? (constraints.maxWidth - 20).clamp(0.0, double.infinity).toDouble()
            : 0.0;
        final referenceSurfaceWidth = ProductInfoOverlay.referenceSurfaceWidthOf(
          context,
          displayDirection: widget.storeSettings.displayDirection,
        );
        final surfaceFactor = referenceSurfaceWidth > 0
            ? surfaceWidth / referenceSurfaceWidth
            : 0.0;
        if (!surfaceFactor.isFinite || surfaceFactor <= 0) {
          return const SizedBox.shrink();
        }

        final nameSettings = product.nameBar ?? widget.storeSettings.productNameBar;
        final priceSettings = product.priceBar ?? widget.storeSettings.productPriceBar;
        final name = _productInfoBar(
          settings: nameSettings,
          baseFontSize: compact ? 18 : 30,
          compact: compact,
          isPrice: false,
          surfaceFactor: surfaceFactor,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (product.badgeText != null)
              Padding(
                padding: EdgeInsets.only(bottom: 3 * surfaceFactor),
                child: Text(
                  product.badgeText!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: const Color(0xFFFFD36A),
                    fontWeight: FontWeight.bold,
                    fontSize: 14 * surfaceFactor,
                  ),
                ),
              ),
            Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ]),
        );
        final price = _productInfoBar(
          settings: priceSettings,
          baseFontSize: compact ? 17 : 27,
          compact: compact,
          isPrice: true,
          surfaceFactor: surfaceFactor,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(product.priceText, textAlign: TextAlign.center),
            if (product.originalPriceText != null)
              Text(
                product.originalPriceText!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: (compact ? 13 : 20) *
                      priceSettings.scale.clamp(0.7, 1.6).toDouble() *
                      surfaceFactor,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
          ]),
        );
        return ProductInfoOverlay(
          key: const ValueKey('shared-product-info-overlay'),
          settings: widget.storeSettings.copyWith(
            productNameBar: nameSettings,
            productPriceBar: priceSettings,
          ),
          nameBar: name,
          priceBar: price,
          inset: 10,
        );
      },
    );
  }

  Widget _catalogProductContent(CatalogDisplayItem product) {
    final template = product.template ?? widget.storeSettings.displayTemplate;
    final imagePath = product.imagePath;
    return Center(
      child: AspectRatio(
        key: const ValueKey('playback-display-surface'),
        aspectRatio: displaySurfaceAspectRatio(
          widget.storeSettings.displayDirection,
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (imagePath == null || imagePath.isEmpty)
            const ColoredBox(color: Color(0xFF20242B),
              child: Center(child: Icon(Icons.inventory_2_outlined, color: Colors.white70, size: 120)))
          else
            StoreDisplayImage(imagePath: imagePath, template: template,
              imageKey: ValueKey(imagePath)),
          _catalogProductInfo(product, compact: template == StoreDisplayTemplate.infoBar),
        ]),
      ),
    );
  }

  File _fileFor(PlaybackPlanItem item) {
    return File(
      '${widget.baseDirectory}${Platform.pathSeparator}${item.filePath}',
    );
  }

  void _activateCurrentItem() {
    final item = _playbackController.current;
    _activeItem = item;
    _transitionStarted = false;
    final generation = ++_itemGeneration;

    _itemTimer?.cancel();
    _itemTimer = null;
    _disposeVideoController();

    if (item == null) {
      return;
    }

    final durationMs = item.durationMs ??
        widget.storeSettings.itemDurationSeconds * 1000;
    if (durationMs > 0) {
      _itemTimer = Timer(
        Duration(milliseconds: durationMs),
        () => _finishCurrentItem(generation),
      );
    }

    if (item.mediaType == PlaybackMediaType.video &&
        widget.itemBuilder == null) {
      _initializeVideo(item, generation);
    }
  }

  Future<void> _initializeVideo(
    PlaybackPlanItem item,
    int generation,
  ) async {
    final videoController = VideoPlayerController.file(_fileFor(item));
    _videoController = videoController;
    final listener = () => _handleVideoUpdate(
          videoController,
          generation,
        );
    _videoListener = listener;
    videoController.addListener(listener);

    try {
      await videoController.initialize();
      if (!mounted ||
          generation != _itemGeneration ||
          !identical(_videoController, videoController)) {
        return;
      }
      await videoController.play();
      if (!mounted ||
          generation != _itemGeneration ||
          !identical(_videoController, videoController)) {
        return;
      }
      setState(() {});
      _handleVideoUpdate(videoController, generation);
    } catch (_) {
      _finishCurrentItem(generation);
    }
  }

  void _handleVideoUpdate(
    VideoPlayerController videoController,
    int generation,
  ) {
    if (!mounted ||
        generation != _itemGeneration ||
        !identical(_videoController, videoController)) {
      return;
    }

    final value = videoController.value;
    if (value.hasError || value.isCompleted) {
      _finishCurrentItem(generation);
    }
  }

  void _finishCurrentItem(int generation) {
    if (!mounted ||
        generation != _itemGeneration ||
        _transitionStarted) {
      return;
    }

    _transitionStarted = true;
    _itemTimer?.cancel();
    _itemTimer = null;
    _disposeVideoController();

    setState(() {
      _playbackController.advance();
      _activateCurrentItem();
    });
  }

  void _disposeVideoController() {
    final controller = _videoController;
    final listener = _videoListener;
    _videoController = null;
    _videoListener = null;
    if (controller != null) {
      if (listener != null) {
        controller.removeListener(listener);
      }
      unawaited(controller.dispose());
    }
  }

  void _toggleExitButton() {
    _exitControlsTimer?.cancel();
    _exitControlsTimer = null;

    if (_showExitButton) {
      setState(() => _showExitButton = false);
      return;
    }

    setState(() => _showExitButton = true);
    _exitControlsTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _showExitButton = false);
      _exitControlsTimer = null;
    });
  }

  void _exitPlayback() {
    _exitControlsTimer?.cancel();
    _exitControlsTimer = null;
    Navigator.pop(context);
  }


  String _prayerTranslationKey(MoroccanPrayer prayer) => switch (prayer) {
        MoroccanPrayer.fajr => 'prayerFajr',
        MoroccanPrayer.sunrise => 'prayerSunrise',
        MoroccanPrayer.dhuhr => 'prayerDhuhr',
        MoroccanPrayer.asr => 'prayerAsr',
        MoroccanPrayer.maghrib => 'prayerMaghrib',
        MoroccanPrayer.isha => 'prayerIsha',
      };

  String _weekdayLabel(DateTime value) {
    final language = Localizations.localeOf(context).languageCode;
    const ar = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const fr = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
    const en = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final index = value.weekday - 1;
    return language == 'fr' ? fr[index] : language == 'en' ? en[index] : ar[index];
  }

  String _gregorianDate(DateTime value) {
    final language = Localizations.localeOf(context).languageCode;
    const monthsAr = ['يناير','فبراير','مارس','أبريل','ماي','يونيو','يوليوز','غشت','شتنبر','أكتوبر','نونبر','دجنبر'];
    const monthsFr = ['janv.','févr.','mars','avr.','mai','juin','juil.','août','sept.','oct.','nov.','déc.'];
    const monthsEn = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final months = language == 'fr' ? monthsFr : language == 'en' ? monthsEn : monthsAr;
    return '${value.day} ${months[value.month - 1]} ${value.year}';
  }

  String _hijriDate(DateTime value) {
    // Tabular Islamic calendar conversion, kept local and deterministic.
    final jd = (value.millisecondsSinceEpoch / Duration.millisecondsPerDay).floor() + 2440588;
    final l = jd - 1948440 + 10632;
    final n = ((l - 1) / 10631).floor();
    final ll = l - 10631 * n + 354;
    final j = ((10985 - ll) / 5316).floor() * ((50 * ll) / 17719).floor() +
        (ll / 5670).floor() * ((43 * ll) / 15238).floor();
    final adjusted = ll - ((30 - j) / 15).floor() * ((17719 * j) / 50).floor() -
        (j / 16).floor() * ((15238 * j) / 43).floor() + 29;
    final month = ((24 * adjusted) / 709).floor();
    final day = adjusted - ((709 * month) / 24).floor();
    final year = 30 * n + j - 30;
    const monthsAr = ['محرم','صفر','ربيع الأول','ربيع الثاني','جمادى الأولى','جمادى الآخرة','رجب','شعبان','رمضان','شوال','ذو القعدة','ذو الحجة'];
    const monthsFr = ['Mouharram','Safar','Rabi I','Rabi II','Joumada I','Joumada II','Rajab','Chaabane','Ramadan','Chawwal','Dhou al-Qi’da','Dhou al-hijja'];
    const monthsEn = ['Muharram','Safar','Rabi I','Rabi II','Jumada I','Jumada II','Rajab','Sha’ban','Ramadan','Shawwal','Dhu al-Qi’dah','Dhu al-Hijjah'];
    final language = Localizations.localeOf(context).languageCode;
    final names = language == 'fr' ? monthsFr : language == 'en' ? monthsEn : monthsAr;
    final safeMonth = month.clamp(1, 12);
    return '$day ${names[safeMonth - 1]} $year';
  }

  Widget _storeOverlay() {
    final settings = widget.storeSettings;
    final showName = settings.showStoreName && settings.storeName.trim().isNotEmpty;
    final logoPath = settings.storeLogoPath;
    final showLogo = settings.showStoreLogo && logoPath != null && logoPath.trim().isNotEmpty;
    final showClock = settings.showClock;
    final weather = settings.showWeather && widget.showWeather ? widget.weatherSnapshot : null;
    final showPrayer = settings.showPrayerTimes && widget.prayerCity != null;
    final nextPrayer = showPrayer
        ? MoroccanPrayerTimes.nextPrayer(widget.prayerCity!, _now)
        : null;
    final showAny = showName || showLogo || showClock || weather != null || showPrayer;
    if (!showAny) return const SizedBox.shrink();

    final style = settings.topBarStyle;
    final decoration = switch (style) {
      StoreTopBarStyle.glass => BoxDecoration(
          color: Colors.black.withValues(alpha: 0.68),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        ),
      StoreTopBarStyle.metallicGold => BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFFFE7A0), Color(0xFF9A6A16), Color(0xFFFFD76A)]),
          borderRadius: BorderRadius.circular(13),
        ),
      StoreTopBarStyle.metallicSilver => BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFF4F4F4), Color(0xFF777D85), Color(0xFFE8EAED)]),
          borderRadius: BorderRadius.circular(13),
        ),
      StoreTopBarStyle.metallicBlack => BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF555B63), Color(0xFF101216), Color(0xFF3A3F46)]),
          borderRadius: BorderRadius.circular(13),
        ),
      StoreTopBarStyle.storeTheme => BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(13),
        ),
    };
    final darkText = style == StoreTopBarStyle.metallicSilver || style == StoreTopBarStyle.metallicGold;
    final foreground = darkText ? Colors.black : Colors.white;
    final muted = darkText ? const Color(0xFF292929) : Colors.white70;
    final identityBackground = switch (style) {
      StoreTopBarStyle.glass => Colors.white.withValues(alpha: 0.18),
      StoreTopBarStyle.metallicGold => const Color(0xFF51360F),
      StoreTopBarStyle.metallicSilver => const Color(0xFF353A42),
      StoreTopBarStyle.metallicBlack => const Color(0xFFB9C0C9),
      StoreTopBarStyle.storeTheme => Theme.of(context).colorScheme.secondaryContainer,
    };
    final identityForeground = style == StoreTopBarStyle.metallicSilver
        ? Colors.white
        : style == StoreTopBarStyle.storeTheme
            ? Theme.of(context).colorScheme.onSecondaryContainer
            : style == StoreTopBarStyle.metallicBlack
                ? const Color(0xFF171717)
                : style == StoreTopBarStyle.glass
                    ? Colors.white
                    : const Color(0xFFFFE7A0);

    Widget caption(String value, {double size = 10, bool strong = false, Key? key}) =>
        Text(value, key: key, maxLines: 1, overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(color: strong ? foreground : muted, fontSize: size,
            height: 1.05, fontWeight: strong ? FontWeight.w700 : FontWeight.w500));

    Widget identity = const SizedBox.shrink();
    if (showName || showLogo) {
      identity = Container(
        key: const ValueKey('playback-store-identity'),
        constraints: const BoxConstraints(minWidth: 52, maxWidth: 180),
        padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 14, 4),
        decoration: BoxDecoration(
          color: identityBackground,
          borderRadius: const BorderRadiusDirectional.horizontal(
            start: Radius.circular(11),
            end: Radius.circular(22),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showLogo)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(File(logoPath), width: 29, height: 29,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
              ),
            if (showName)
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(settings.storeName.trim(),
                    maxLines: 1,
                    softWrap: false,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(color: identityForeground, fontSize: 12,
                      height: 1.0, fontWeight: FontWeight.w800)),
                ),
              ),
          ],
        ),
      );
    }

    return Positioned(
      top: 0,
      left: 8,
      right: 8,
      child: SafeArea(
        bottom: false,
        child: IgnorePointer(
          child: Container(
            key: const ValueKey('playback-top-bar'),
            constraints: const BoxConstraints(minHeight: 42),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
            decoration: decoration,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                mainAxisSize: MainAxisSize.max,
                children: [
                  if (showName || showLogo) Flexible(flex: 3, child: identity),
                  if (showClock)
                    Expanded(key: const ValueKey('playback-clock-group'), flex: 2, child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(StoreDisplaySettings.formatClock(_now),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(color: foreground, fontSize: 18,
                            height: 1.0, fontWeight: FontWeight.w900)),
                        if (settings.showGregorianDate) ...[
                          caption(_weekdayLabel(_now), size: 9, key: const ValueKey('playback-gregorian-weekday')),
                          caption(_gregorianDate(_now), size: 9, strong: true, key: const ValueKey('playback-gregorian-date')),
                        ],
                      ],
                    )),
                  if (weather != null)
                    Expanded(key: const ValueKey('playback-weather-group'), flex: 2, child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.cloud_outlined, color: foreground, size: 15),
                          const SizedBox(width: 2),
                          Flexible(child: Text('${weather.temperatureC.round()}°C',
                            textDirection: TextDirection.ltr,
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: 12))),
                        ]),
                        caption(AppTranslations.of(context).get(
                          MoroccanCity.byId(weather.cityId)?.nameKey ?? 'weatherCityCasablanca'),
                          size: 9),
                      ],
                    )),
                  if (showPrayer && nextPrayer != null)
                    Expanded(key: const ValueKey('playback-prayer-group'), flex: 2, child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        caption(AppTranslations.of(context).get('nextPrayer'), size: 9),
                        Text('${AppTranslations.of(context).get(_prayerTranslationKey(nextPrayer.prayer))} · ${nextPrayer.formattedTime}',
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: foreground, fontSize: 10, fontWeight: FontWeight.w800)),
                        if (settings.showHijriDate) caption(_hijriDate(_now), size: 9, strong: true, key: const ValueKey('playback-hijri-date')),
                      ],
                    )),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _scaffoldWithExitControls(Widget content) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleExitButton,
        child: Stack(
          fit: StackFit.expand,
          children: [
            content,
            _storeOverlay(),
            if (widget.marqueeEnabled && widget.marqueeText.trim().isNotEmpty)
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Text(
                        widget.marqueeText,
                        key: const ValueKey('playback-marquee'),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ),
            if (_showExitButton)
              Positioned(
                top: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextButton.icon(
                      onPressed: _exitPlayback,
                      icon: const Icon(Icons.close, color: Colors.white),
                      label: Text(
                        AppTranslations.of(context).get('exit'),
                        style: const TextStyle(color: Colors.white),
                      ),
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.black87,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _withConfiguredTransition(Widget child, String key) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final effect = widget.storeSettings.transitionEffect;
          if (effect == 'slide') {
            final begin = widget.storeSettings.displayDirection == 'vertical'
                ? const Offset(0, 0.08)
                : const Offset(0.08, 0);
            return SlideTransition(
              position: Tween<Offset>(begin: begin, end: Offset.zero).animate(animation),
              child: FadeTransition(opacity: animation, child: child),
            );
          }
          if (effect == 'scale') {
            return ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
              child: FadeTransition(opacity: animation, child: child),
            );
          }
          return FadeTransition(opacity: animation, child: child);
        },
        child: KeyedSubtree(key: ValueKey(key), child: child),
      );

  @override
  void dispose() {
    _itemGeneration++;
    _itemTimer?.cancel();
    _itemTimer = null;
    _exitControlsTimer?.cancel();
    _exitControlsTimer = null;
    _clockTimer?.cancel();
    _clockTimer = null;
    _disposeVideoController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = _activeItem;
    if (item == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            AppTranslations.of(context).get('noActivePlaylist'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 22),
          ),
        ),
      );
    }

    final catalogProduct = _catalogItemsByAssetId[item.assetId];
    if (catalogProduct != null) {
      final content = SizedBox.expand(child: _catalogProductContent(catalogProduct));
      return _scaffoldWithExitControls(
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 450),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            final effect = widget.storeSettings.transitionEffect;
            if (effect == 'slide') {
              return SlideTransition(
                position: Tween<Offset>(begin: widget.storeSettings.displayDirection == 'vertical' ? const Offset(0, 0.08) : const Offset(0.08, 0), end: Offset.zero).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              );
            }
            if (effect == 'scale') {
              return ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(animation), child: FadeTransition(opacity: animation, child: child));
            }
            return FadeTransition(opacity: animation, child: child);
          },
          child: KeyedSubtree(key: ValueKey(item.assetId), child: content),
        ),
      );
    }

    final builder = widget.itemBuilder;
    if (builder != null) {
      return _scaffoldWithExitControls(
        SizedBox.expand(
          child: _withConfiguredTransition(builder(item, () => _finishCurrentItem(_itemGeneration)), item.assetId),
        ),
      );
    }

    final template = widget.storeSettings.displayTemplate;
    if (item.mediaType == PlaybackMediaType.image) {
      return _scaffoldWithExitControls(SizedBox.expand(
        child: _withConfiguredTransition(
          StoreDisplayImage(imagePath: _fileFor(item).path, template: template,
            imageKey: ValueKey(_fileFor(item).path)),
          item.assetId,
        ),
      ));
    }
    final videoController = _videoController;
    final isReady = videoController != null && videoController.value.isInitialized &&
        !videoController.value.hasError;
    return _scaffoldWithExitControls(SizedBox.expand(
      child: _withConfiguredTransition(isReady
          ? LayoutBuilder(builder: (context, constraints) {
              final ratio = videoController.value.aspectRatio;
              final videoWidth = constraints.maxHeight * ratio;
              final videoHeight = constraints.maxHeight;
              if (template == StoreDisplayTemplate.blurredBackground) {
                return Stack(fit: StackFit.expand, children: [
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color(0xFF30343B), Color(0xFF08090B)],
                  ))),
                  Center(child: AspectRatio(aspectRatio: ratio, child: VideoPlayer(videoController))),
                ]);
              }
              return ClipRect(child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge,
                child: SizedBox(width: videoWidth, height: videoHeight, child: VideoPlayer(videoController))));
            })
          : const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              colors: [Color(0xFF30343B), Color(0xFF08090B)],
              begin: Alignment.topLeft, end: Alignment.bottomRight,
            ))), item.assetId),
    ));

  }
}
