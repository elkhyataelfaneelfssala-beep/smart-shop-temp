import 'package:flutter/material.dart';

import 'product_info_bar.dart';
import 'store_display_settings.dart';

/// Shared normalized placement for product name and price bars.
///
/// The legacy constructor accepting ready-made Widgets remains
/// temporarily. New callers should use ProductInfoOverlay.fromText.
///
/// Position coordinates are physical screen coordinates:
/// X = 0 means the left side of the screen, regardless of text direction.
/// This contract is shared by the editor, preview, and playback display.
/// Alignment is intentionally used instead of AlignmentDirectional.
class ProductInfoOverlay extends StatelessWidget {
  const ProductInfoOverlay({
    Key? key,
    required this.settings,
    required this.nameBar,
    required this.priceBar,
    this.inset = 10,
  })  : nameText = null,
        priceText = null,
        super(key: key);

  /// Creates both bars using the shared ProductInfoBar implementation.
  const ProductInfoOverlay.fromText({
    Key? key,
    required this.settings,
    required this.nameText,
    required this.priceText,
    this.inset = 10,
  })  : nameBar = null,
        priceBar = null,
        super(key: key);

  final StoreDisplaySettings settings;

  /// Legacy ready-made widgets. Removed after all callers are migrated.
  final Widget? nameBar;
  final Widget? priceBar;

  /// Text used by the unified rendering path.
  final String? nameText;
  final String? priceText;

  /// Padding around the available display surface.
  final double inset;

  /// Returns the shared reference width according to the configured
  /// display direction, not the current orientation of the editor route.
  static double referenceSurfaceWidthOf(
    BuildContext context, {
    required String displayDirection,
  }) {
    final size = MediaQuery.sizeOf(context);

    final width = displayDirection == 'vertical'
        ? (size.width < size.height ? size.width : size.height)
        : (size.width > size.height ? size.width : size.height);

    return width.isFinite && width > 0 ? width : 0;
  }

  double _normalizedPosition(double value) {
    if (!value.isFinite) return 0.5;
    return value.clamp(0.0, 1.0).toDouble();
  }

  Alignment _alignment(ProductInfoBarSettings bar) {
    return Alignment(
      _normalizedPosition(bar.positionX) * 2 - 1,
      _normalizedPosition(bar.positionY) * 2 - 1,
    );
  }

  Widget _legacyBar({
    required ProductInfoBarSettings bar,
    required Widget? child,
    required String key,
  }) {
    if (!bar.visible || child == null) {
      return const SizedBox.shrink();
    }

    return Align(
      alignment: _alignment(bar),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: double.infinity,
        ),
        child: KeyedSubtree(
          key: ValueKey(key),
          child: child,
        ),
      ),
    );
  }

  Widget _unifiedBar({
    required ProductInfoBarSettings bar,
    required String text,
    required bool isPrice,
    required double surfaceWidth,
    required double referenceSurfaceWidth,
    required String key,
  }) {
    if (!bar.visible || surfaceWidth <= 0) {
      return const SizedBox.shrink();
    }

    return Align(
      alignment: _alignment(bar),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: surfaceWidth,
        ),
        child: KeyedSubtree(
          key: ValueKey(key),
          child: ProductInfoBar(
            settings: bar,
            text: text,
            surfaceWidth: surfaceWidth,
            referenceSurfaceWidth: referenceSurfaceWidth,
            isPrice: isPrice,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeInset = inset.isFinite
        ? inset.clamp(0.0, double.infinity).toDouble()
        : 0.0;

    final isUnified = nameText != null && priceText != null;

    return Padding(
      padding: EdgeInsets.all(safeInset),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final surfaceWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 0.0;

          if (surfaceWidth <= 0) {
            return const SizedBox.shrink();
          }

          if (!isUnified) {
            return Stack(
              fit: StackFit.expand,
              children: [
                _legacyBar(
                  bar: settings.productNameBar,
                  child: nameBar,
                  key: 'product-name-display-bar',
                ),
                _legacyBar(
                  bar: settings.productPriceBar,
                  child: priceBar,
                  key: 'product-price-display-bar',
                ),
              ],
            );
          }

          final referenceSurfaceWidth =
              referenceSurfaceWidthOf(
            context,
            displayDirection: settings.displayDirection,
          );

          if (referenceSurfaceWidth <= 0) {
            return const SizedBox.shrink();
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              _unifiedBar(
                bar: settings.productNameBar,
                text: nameText!,
                isPrice: false,
                surfaceWidth: surfaceWidth,
                referenceSurfaceWidth: referenceSurfaceWidth,
                key: 'product-name-display-bar',
              ),
              _unifiedBar(
                bar: settings.productPriceBar,
                text: priceText!,
                isPrice: true,
                surfaceWidth: surfaceWidth,
                referenceSurfaceWidth: referenceSurfaceWidth,
                key: 'product-price-display-bar',
              ),
            ],
          );
        },
      ),
    );
  }
}