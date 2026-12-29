import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'playback_controller.dart';
import 'store_display_settings.dart';
import '../localization/app_translations.dart';
import 'playback_plan.dart';
import '../weather/weather_models.dart';
import '../prayer/moroccan_prayer_times.dart';


/// A product slide included in the unified store display sequence.
class CatalogDisplayItem {
  const CatalogDisplayItem({
    required this.name,
    required this.priceText,
    required this.imagePath,
    this.originalPriceText,
  });

  final String name;
  final String priceText;
  final String? imagePath;
  final String? originalPriceText;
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

  Widget _catalogProductContent(CatalogDisplayItem product) {
    final imagePath = product.imagePath;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(24, 56, 24, 88),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: imagePath == null || imagePath.isEmpty
                    ? const Icon(
                        Icons.inventory_2_outlined,
                        color: Colors.white70,
                        size: 120,
                      )
                    : Image.file(
                        File(imagePath),
                        key: ValueKey(imagePath),
                        fit: BoxFit.contain,
                        width: double.infinity,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white70,
                          size: 100,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              product.priceText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 27,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (product.originalPriceText != null)
              Text(
                product.originalPriceText!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 18,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
          ],
        ),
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
            right: 104,
            child: SafeArea(
              child: IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          textDirection: TextDirection.ltr,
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
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            Flexible(
                              child: Text(
                                settings.storeName.trim(),
                                textAlign: TextAlign.left,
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
          ),
        if (weather != null || showClock || showPrayer)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: const SizedBox.shrink(),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: showPrayer
                              ? ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: double.infinity,
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.58),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 8,
                                      ),
                                      child: Text(
                                        '${AppTranslations.of(context).get('nextPrayer')}: '
                                        '${AppTranslations.of(context).get(_prayerTranslationKey(nextPrayer!.prayer))} · '
                                        '${nextPrayer.formattedTime}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: weather == null && !showClock
                              ? const SizedBox.shrink()
                              : DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.48),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (weather != null)
                                          Directionality(
                                            textDirection: TextDirection.ltr,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(
                                                  child: Directionality(
                                                    textDirection: TextDirection.rtl,
                                                    child: Text(
                                                      AppTranslations.of(context).get(
                                                        MoroccanCity.byId(weather.cityId)
                                                                ?.nameKey ??
                                                            'weatherCityCasablanca',
                                                      ),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 14,
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  '${weather.temperatureC.round()}°C',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                if (showClock)
                                                  const Text(
                                                    ' · ',
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 14,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                if (showClock)
                                                  Text(
                                                    StoreDisplaySettings.formatClock(_now),
                                                    textDirection: TextDirection.ltr,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 14,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        if (weather != null)
                                          Text(
                                            '${AppTranslations.of(context).get(_weatherDescriptionKey(weather.symbolCode))} · MET Norway',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                            ),
                                          ),
                                        if (weather == null && showClock)
                                          Text(
                                            StoreDisplaySettings.formatClock(_now),
                                            textDirection: TextDirection.ltr,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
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

    if (item.mediaType == PlaybackMediaType.image) {
      return _scaffoldWithExitControls(
        SizedBox.expand(
          child: Image.file(
            _fileFor(item),
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _finishCurrentItem(_itemGeneration);
              });
              return const ColoredBox(color: Colors.black);
            },
          ),
        ),
      );
    }

    final videoController = _videoController;
    final isReady = videoController != null &&
        videoController.value.isInitialized &&
        !videoController.value.hasError;
    return _scaffoldWithExitControls(
      SizedBox.expand(
        child: isReady
            ? Center(
                child: AspectRatio(
                  aspectRatio: videoController.value.aspectRatio,
                  child: VideoPlayer(videoController),
                ),
              )
            : const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
      ),
    );
  }
}
