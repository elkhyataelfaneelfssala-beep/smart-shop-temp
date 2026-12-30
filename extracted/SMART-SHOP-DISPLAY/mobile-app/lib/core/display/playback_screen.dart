import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'playback_controller.dart';
import 'store_display_settings.dart';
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
    File(imagePath), key: key, fit: fit, width: double.infinity, height: double.infinity,
    gaplessPlayback: true,
    errorBuilder: (_, __, ___) => const ColoredBox(
      color: Color(0xFF20242B),
      child: Center(child: Icon(Icons.broken_image_outlined, color: Colors.white70, size: 72)),
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (template == StoreDisplayTemplate.blurredBackground) {
      return Stack(fit: StackFit.expand, children: [
        ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22), child: _image(BoxFit.cover)),
        const ColoredBox(color: Color(0x66000000)),
        Center(child: _image(BoxFit.contain, key: imageKey)),
      ]);
    }
    return _image(BoxFit.cover, key: imageKey);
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
  });

  final String name;
  final String priceText;
  final String? imagePath;
  final String? originalPriceText;
  final String? badgeText;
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
          durationMs: 4000,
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

  Color? _productInfoBackgroundColor() =>
      switch (widget.storeSettings.productInfoBackground) {
        ProductInfoBackground.none => null,
        ProductInfoBackground.translucent => Colors.black.withValues(alpha: 0.76),
        ProductInfoBackground.red => Colors.red,
        ProductInfoBackground.yellow => Colors.yellow,
        ProductInfoBackground.green => Colors.green,
        ProductInfoBackground.black => Colors.black,
        ProductInfoBackground.white => Colors.white,
      };

  Color _productInfoTextColor() =>
      switch (widget.storeSettings.productInfoBackground) {
        ProductInfoBackground.yellow || ProductInfoBackground.white => Colors.black,
        _ => Colors.white,
      };

  Widget _productInfoLabel(
    Widget child, {
    required EdgeInsets padding,
    BorderRadius? radius,
  }) {
    final background = _productInfoBackgroundColor();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: radius,
        boxShadow: background == null
            ? const [
                BoxShadow(color: Colors.black54, blurRadius: 4, offset: Offset(1, 1)),
              ]
            : null,
      ),
      child: Padding(padding: padding, child: child),
    );
  }

  Widget _catalogProductInfo(CatalogDisplayItem product, {required bool compact}) {
    final textColor = _productInfoTextColor();
    final nameStyle = TextStyle(
      color: textColor,
      fontSize: compact ? 27 : 32,
      fontWeight: FontWeight.bold,
      shadows: widget.storeSettings.productInfoBackground == ProductInfoBackground.none
          ? const [Shadow(color: Colors.black87, blurRadius: 4)]
          : null,
    );
    final priceStyle = TextStyle(
      color: textColor,
      fontSize: compact ? 25 : 29,
      fontWeight: FontWeight.w700,
      shadows: widget.storeSettings.productInfoBackground == ProductInfoBackground.none
          ? const [Shadow(color: Colors.black87, blurRadius: 4)]
          : null,
    );
    final padding = EdgeInsets.symmetric(
      horizontal: compact ? 20 : 24,
      vertical: compact ? 13 : 16,
    );
    final radius = compact ? BorderRadius.zero : BorderRadius.circular(12);

    Widget name = _productInfoLabel(
      Column(mainAxisSize: MainAxisSize.min, children: [
        if (product.badgeText != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              product.badgeText!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFFFFD36A),
                fontSize: compact ? 19 : 22,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: nameStyle,
        ),
      ]),
      padding: padding,
      radius: radius,
    );
    Widget price = _productInfoLabel(
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(product.priceText, textAlign: TextAlign.center, style: priceStyle),
        if (product.originalPriceText != null)
          Text(
            product.originalPriceText!,
            style: TextStyle(
              color: textColor.withValues(alpha: 0.75),
              fontSize: compact ? 19 : 22,
              decoration: TextDecoration.lineThrough,
              decorationColor: textColor.withValues(alpha: 0.75),
            ),
          ),
      ]),
      padding: padding,
      radius: radius,
    );

    final position = widget.storeSettings.productInfoPosition;
    if (position == ProductInfoPosition.togetherTop ||
        position == ProductInfoPosition.togetherBottom) {
      final together = _productInfoLabel(
        Column(mainAxisSize: MainAxisSize.min, children: [
          name,
          const SizedBox(height: 3),
          price,
        ]),
        padding: EdgeInsets.zero,
        radius: radius,
      );
      return together;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: position == ProductInfoPosition.nameTopPriceBottom
          ? [name, price]
          : [price, name],
    );
  }

  bool get _catalogInfoAtTop =>
      widget.storeSettings.productInfoPosition == ProductInfoPosition.togetherTop ||
      widget.storeSettings.productInfoPosition == ProductInfoPosition.nameTopPriceBottom;

  Widget _catalogProductContent(CatalogDisplayItem product) {
    final template = widget.storeSettings.displayTemplate;
    final imagePath = product.imagePath;
    final atTop = _catalogInfoAtTop;
    final info = _catalogProductInfo(
      product,
      compact: template == StoreDisplayTemplate.infoBar,
    );
    return Stack(fit: StackFit.expand, children: [
      if (imagePath == null || imagePath.isEmpty)
        const ColoredBox(color: Color(0xFF20242B),
          child: Center(child: Icon(Icons.inventory_2_outlined, color: Colors.white70, size: 120)))
      else
        StoreDisplayImage(imagePath: imagePath, template: template,
          imageKey: ValueKey(imagePath)),
      if (template == StoreDisplayTemplate.infoBar)
        Align(
          alignment: atTop ? Alignment.topCenter : Alignment.bottomCenter,
          child: SafeArea(
            top: atTop,
            bottom: !atTop,
            child: info,
          ),
        )
      else
        Positioned(
          left: 20,
          right: 20,
          top: atTop ? 28 : null,
          bottom: atTop ? null : 28,
          child: SafeArea(top: atTop, bottom: !atTop, child: info),
        ),
    ]);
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

    final durationMs = item.durationMs;
    if (durationMs != null && durationMs > 0) {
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

  String _weatherDescriptionKey(String code) {
    if (code.contains('thunder')) return 'weatherThunder';
    if (code.contains('snow') || code.contains('sleet')) return 'weatherSnow';
    if (code.contains('rain') || code.contains('drizzle')) return 'weatherRain';
    if (code.contains('fog')) return 'weatherFog';
    if (code.contains('cloud')) return 'weatherCloudy';
    return 'weatherClear';
  }

  String _prayerTranslationKey(MoroccanPrayer prayer) => switch (prayer) {
        MoroccanPrayer.fajr => 'prayerFajr',
        MoroccanPrayer.sunrise => 'prayerSunrise',
        MoroccanPrayer.dhuhr => 'prayerDhuhr',
        MoroccanPrayer.asr => 'prayerAsr',
        MoroccanPrayer.maghrib => 'prayerMaghrib',
        MoroccanPrayer.isha => 'prayerIsha',
      };

  Widget _storeOverlay() {
    final settings = widget.storeSettings;
    final showName =
        settings.showStoreName && settings.storeName.trim().isNotEmpty;
    final logoPath = settings.storeLogoPath;
    final showLogo = settings.showStoreLogo &&
        logoPath != null &&
        logoPath.trim().isNotEmpty;
    final showClock = settings.showClock;
    final weather = widget.showWeather ? widget.weatherSnapshot : null;
    final showPrayer = settings.showPrayerTimes && widget.prayerCity != null;
    final prayerCity = widget.prayerCity;
    final nextPrayer = showPrayer
        ? MoroccanPrayerTimes.nextPrayer(prayerCity!, _now)
        : null;
    if (!showName && !showClock && weather == null && !showPrayer) {
      return const SizedBox.shrink();
    }

    return Stack(
      children: [
        if (showName)
          Positioned(
            top: 0,
            left: 12,
            right: showLogo ? 12 : 12,
            child: SafeArea(
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.42),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showLogo)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 10),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.file(
                                  File(logoPath),
                                  width: 40,
                                  height: 40,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                ),
                              ),
                            ),
                          Flexible(
                            child: Text(
                              settings.storeName.trim(),
                              softWrap: false,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned(
      left: 12,
      right: 12,
      bottom: settings.displayTemplate == StoreDisplayTemplate.infoBar &&
              _activeItem != null &&
              _catalogItemsByAssetId.containsKey(_activeItem!.assetId)
          ? 96
          : 12,
      child: SafeArea(
        top: false,
        child: IgnorePointer(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (showPrayer)
                Expanded(
                  flex: 1,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.58),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppTranslations.of(context).get('nextPrayer'),
                              style: const TextStyle(color: Colors.white, fontSize: 11)),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                '${AppTranslations.of(context).get(_prayerTranslationKey(nextPrayer!.prayer))} · ${nextPrayer.formattedTime}',
                                maxLines: 1,
                                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (weather != null)
                            LayoutBuilder(builder: (context, constraints) {
                              final city = AppTranslations.of(context).get(
                                MoroccanCity.byId(weather.cityId)?.nameKey ?? 'weatherCityCasablanca',
                              );
                              return FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerEnd,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(city, softWrap: false,
                                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                                    const SizedBox(width: 6),
                                    Directionality(
                                      textDirection: TextDirection.ltr,
                                      child: Text(
                                        '${weather.temperatureC.round()}°C',
                                        textDirection: TextDirection.ltr,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          if (weather != null)
                            Text(AppTranslations.of(context).get(_weatherDescriptionKey(weather.symbolCode)),
                              maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 11)),
                          if (showClock)
                            Text(StoreDisplaySettings.formatClock(_now),
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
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
        ),
      ],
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
      return _scaffoldWithExitControls(
        SizedBox.expand(child: _catalogProductContent(catalogProduct)),
      );
    }

    final builder = widget.itemBuilder;
    if (builder != null) {
      return _scaffoldWithExitControls(
        SizedBox.expand(
          child: builder(item, () => _finishCurrentItem(_itemGeneration)),
        ),
      );
    }

    final template = widget.storeSettings.displayTemplate;
    if (item.mediaType == PlaybackMediaType.image) {
      return _scaffoldWithExitControls(SizedBox.expand(
        child: StoreDisplayImage(imagePath: _fileFor(item).path, template: template,
          imageKey: ValueKey(_fileFor(item).path)),
      ));
    }
    final videoController = _videoController;
    final isReady = videoController != null && videoController.value.isInitialized &&
        !videoController.value.hasError;
    return _scaffoldWithExitControls(SizedBox.expand(
      child: isReady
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
            ))),
    ));

  }
}
