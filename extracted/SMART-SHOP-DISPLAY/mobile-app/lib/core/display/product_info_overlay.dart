import 'package:flutter/material.dart';

import 'store_display_settings.dart';

/// Shared normalized placement for product name and price bars.
class ProductInfoOverlay extends StatelessWidget {
  const ProductInfoOverlay({
    Key? key,
    required this.settings,
    required this.nameBar,
    required this.priceBar,
    this.inset = 10,
  }) : super(key: key ?? const ValueKey('shared-product-info-overlay'));

  final StoreDisplaySettings settings;
  final Widget nameBar;
  final Widget priceBar;
  final double inset;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          Widget place(ProductInfoBarSettings bar, Widget child, String key) {
            if (!bar.visible) return const SizedBox.shrink();
            final alignment = Alignment(
              bar.positionX.clamp(0.0, 1.0) * 2 - 1,
              bar.positionY.clamp(0.0, 1.0) * 2 - 1,
            );
            return Align(
              alignment: alignment,
              child: FractionalTranslation(
                translation: Offset(alignment.x / 2, alignment.y / 2),
                child: Padding(
                  padding: EdgeInsets.all(inset),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (constraints.maxWidth - inset * 2).clamp(0.0, double.infinity),
                    ),
                    child: KeyedSubtree(key: ValueKey(key), child: child),
                  ),
                ),
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              place(settings.productNameBar, nameBar, 'product-name-display-bar'),
              place(settings.productPriceBar, priceBar, 'product-price-display-bar'),
            ],
          );
        },
      );
}
