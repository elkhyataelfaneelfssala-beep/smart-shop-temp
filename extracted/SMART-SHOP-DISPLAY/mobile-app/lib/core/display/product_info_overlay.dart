import 'package:flutter/material.dart';

import 'normalized_product_info_layout.dart';
import 'product_info_bar.dart';
import 'store_display_settings.dart';

/// Shared normalized placement for product name and price bars.
///
/// Position coordinates are physical screen coordinates:
/// X = 0 means the left side of the screen, regardless of text direction.
/// This contract is shared by the editor, preview, and playback display.
/// Alignment is intentionally physical, not directional.
class ProductInfoOverlay extends StatelessWidget {
  const ProductInfoOverlay({
    super.key,
    required this.settings,
    required this.nameText,
    required this.priceText,
    this.badgeText,
    this.originalPriceText,
    this.inset = 10,
  });

  final StoreDisplaySettings settings;
  final String nameText;
  final String priceText;
  final String? badgeText;
  final String? originalPriceText;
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

  Widget _unifiedBar({
    required ProductInfoBarSettings bar,
    required String text,
    required bool isPrice,
    required double surfaceWidth,
    required double referenceSurfaceWidth,
    required String key,
    String? badgeText,
    String? originalPriceText,
  }) {
    if (!bar.visible || surfaceWidth <= 0) {
      return const SizedBox.shrink();
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: KeyedSubtree(
        key: ValueKey(key),
        child: ProductInfoBar(
          settings: bar,
          text: text,
          surfaceWidth: surfaceWidth,
          referenceSurfaceWidth: referenceSurfaceWidth,
          isPrice: isPrice,
          badgeText: badgeText,
          originalPriceText: originalPriceText,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeInset = inset.isFinite
        ? inset.clamp(0.0, double.infinity).toDouble()
        : 0.0;

    return Padding(
      padding: EdgeInsets.all(safeInset),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final surfaceWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 0.0;
          final surfaceHeight = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 0.0;

          if (surfaceWidth <= 0 || surfaceHeight <= 0) {
            return const SizedBox.shrink();
          }

          final referenceSurfaceWidth = referenceSurfaceWidthOf(
            context,
            displayDirection: settings.displayDirection,
          );
          if (referenceSurfaceWidth <= 0) {
            return const SizedBox.shrink();
          }

          final nameChild = _unifiedBar(
            bar: settings.productNameBar,
            text: nameText,
            isPrice: false,
            surfaceWidth: surfaceWidth,
            referenceSurfaceWidth: referenceSurfaceWidth,
            key: 'product-name-display-bar',
            badgeText: badgeText,
          );
          final priceChild = _unifiedBar(
            bar: settings.productPriceBar,
            text: priceText,
            isPrice: true,
            surfaceWidth: surfaceWidth,
            referenceSurfaceWidth: referenceSurfaceWidth,
            key: 'product-price-display-bar',
            originalPriceText: originalPriceText,
          );

          return CustomMultiChildLayout(
            delegate: _ProductInfoOverlayLayoutDelegate(
              nameX: _normalizedPosition(settings.productNameBar.positionX),
              nameY: _normalizedPosition(settings.productNameBar.positionY),
              priceX: _normalizedPosition(settings.productPriceBar.positionX),
              priceY: _normalizedPosition(settings.productPriceBar.positionY),
            ),
            children: [
              LayoutId(id: _ProductInfoOverlaySlot.name, child: nameChild),
              LayoutId(id: _ProductInfoOverlaySlot.price, child: priceChild),
            ],
          );
        },
      ),
    );
  }
}

enum _ProductInfoOverlaySlot {
  name,
  price,
}

/// Measures each bar independently and positions its center at the
/// saved normalized physical coordinate, constrained to the surface.
class _ProductInfoOverlayLayoutDelegate
    extends MultiChildLayoutDelegate {
  _ProductInfoOverlayLayoutDelegate({
    required this.nameX,
    required this.nameY,
    required this.priceX,
    required this.priceY,
  });

  final double nameX;
  final double nameY;
  final double priceX;
  final double priceY;

  @override
  void performLayout(Size size) {
    _layoutBar(
      id: _ProductInfoOverlaySlot.name,
      x: nameX,
      y: nameY,
      size: size,
    );

    _layoutBar(
      id: _ProductInfoOverlaySlot.price,
      x: priceX,
      y: priceY,
      size: size,
    );
  }

  void _layoutBar({
    required Object id,
    required double x,
    required double y,
    required Size size,
  }) {
    if (!hasChild(id)) return;

    final childSize = layoutChild(
      id,
      BoxConstraints(
        maxWidth: size.width,
        maxHeight: size.height,
      ),
    );

    final position = normalizedProductInfoTopLeft(
      surfaceSize: size,
      childSize: childSize,
      positionX: x,
      positionY: y,
    );

    positionChild(id, position);
  }

  @override
  bool shouldRelayout(
    covariant _ProductInfoOverlayLayoutDelegate oldDelegate,
  ) {
    return nameX != oldDelegate.nameX ||
        nameY != oldDelegate.nameY ||
        priceX != oldDelegate.priceX ||
        priceY != oldDelegate.priceY;
  }
}