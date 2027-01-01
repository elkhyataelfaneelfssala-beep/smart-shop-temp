import 'package:flutter/material.dart';

import 'store_display_settings.dart';

/// Shared product-information bar used by the editor, dashboard preview,
/// and full-screen playback.
///
/// [referenceSurfaceWidth] is the measured width of the full-screen
/// playback surface. The same reference value must be shared by all
/// display surfaces.
///
/// All dimensions use the same proportional factor:
/// surface width ratio multiplied by the saved scale setting.
///
/// Text contract:
/// This widget receives plain text and renders it itself.
/// Callers must not pass a pre-styled Text widget.
///
/// Name text wraps to at most two lines and uses an ellipsis when needed.
/// Price text scales down proportionally when space is insufficient;
/// it is never truncated with an ellipsis.
class ProductInfoBar extends StatelessWidget {
  const ProductInfoBar({
    super.key,
    required this.settings,
    required this.text,
    required this.surfaceWidth,
    required this.referenceSurfaceWidth,
    required this.isPrice,
    this.badgeText,
    this.originalPriceText,
  });

  final ProductInfoBarSettings settings;
  final String text;

  /// Actual width of the image/display surface containing this bar.
  final double surfaceWidth;

  /// Shared measured width of the full-screen playback surface.
  final double referenceSurfaceWidth;

  final bool isPrice;
  final String? badgeText;
  final String? originalPriceText;

  /// The current full-screen font sizes are 30 for the name
  /// and 27 for the price.
  double get _baseFontSize => isPrice ? 27.0 : 30.0;

  double get _safeSurfaceWidth {
    if (!surfaceWidth.isFinite || surfaceWidth <= 0) {
      return 0;
    }

    return surfaceWidth;
  }

  double get _safeReferenceWidth {
    if (!referenceSurfaceWidth.isFinite ||
        referenceSurfaceWidth <= 0) {
      return 0;
    }

    return referenceSurfaceWidth;
  }

  /// Clamp only the rendered value.
  /// Never modify the persisted settings object.
  double get _safeScale {
    if (!settings.scale.isFinite) {
      return 1.0;
    }

    return settings.scale.clamp(0.7, 1.6).toDouble();
  }

  /// Zero opacity is valid and must remain fully transparent.
  double get _safeOpacity {
    if (!settings.opacity.isFinite) {
      return 0.65;
    }

    return settings.opacity.clamp(0.0, 1.0).toDouble();
  }

  double get _dimensionFactor {
    final referenceWidth = _safeReferenceWidth;

    if (referenceWidth <= 0) {
      return 0;
    }

    return (_safeSurfaceWidth / referenceWidth) * _safeScale;
  }

  double _size(double referenceSize) {
    return referenceSize * _dimensionFactor;
  }

  Color? get _backgroundColor {
    final opacity = _safeOpacity;

    return switch (settings.background) {
      ProductInfoBackground.none => null,
      ProductInfoBackground.translucent =>
        Colors.black.withValues(alpha: opacity),
      ProductInfoBackground.red =>
        Colors.red.withValues(alpha: opacity),
      ProductInfoBackground.yellow =>
        Colors.yellow.withValues(alpha: opacity),
      ProductInfoBackground.green =>
        Colors.green.withValues(alpha: opacity),
      ProductInfoBackground.black =>
        Colors.black.withValues(alpha: opacity),
      ProductInfoBackground.white =>
        Colors.white.withValues(alpha: opacity),
    };
  }

  Color get _textColor {
    if (settings.textColor == 'auto') {
      return settings.background == ProductInfoBackground.yellow ||
              settings.background == ProductInfoBackground.white
          ? Colors.black
          : Colors.white;
    }

    return _namedColor(settings.textColor);
  }

  Color _namedColor(String value) {
    return switch (value) {
      'red' => Colors.red,
      'yellow' => Colors.yellow,
      'green' => Colors.green,
      'black' => Colors.black,
      'white' => Colors.white,
      _ => Colors.white,
    };
  }

  BorderRadius get _borderRadius {
    final radius = switch (settings.shape) {
      ProductInfoBarShape.rounded => 24.0,
      ProductInfoBarShape.softCorners => 8.0,
      ProductInfoBarShape.square ||
      ProductInfoBarShape.fullWidth => 0.0,
      ProductInfoBarShape.discountStar => 12.0,
    };

    return BorderRadius.circular(_size(radius));
  }

  BoxShadow? get _shadow {
    if (!settings.shadowEnabled &&
        settings.background != ProductInfoBackground.none) {
      return null;
    }

    return BoxShadow(
      color: Colors.black54,
      blurRadius: _size(4),
      offset: Offset(_size(1), _size(1)),
    );
  }

  TextStyle get _textStyle {
    final background = _backgroundColor;

    return TextStyle(
      color: _textColor,
      fontSize: _size(_baseFontSize),
      fontWeight: settings.bold
          ? FontWeight.w900
          : FontWeight.w700,
      shadows: background == null
          ? [
              Shadow(
                color: Colors.black87,
                blurRadius: _size(4),
              ),
            ]
          : null,
    );
  }

  Widget _buildText() {
    final textWidget = Text(
      text,
      textAlign: TextAlign.center,
      maxLines: isPrice ? 1 : 2,
      softWrap: !isPrice,
      overflow: isPrice
          ? TextOverflow.visible
          : TextOverflow.ellipsis,
      style: _textStyle,
    );

    // Preserve the original rendering tree exactly when optional content is absent.
    if (badgeText == null && originalPriceText == null) {
      if (!isPrice) return textWidget;
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.center,
        child: textWidget,
      );
    }

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!isPrice && badgeText != null)
          Padding(
            padding: EdgeInsets.only(bottom: _size(3)),
            child: Text(
              badgeText!,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFFFFD36A),
                fontSize: _size(14),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        textWidget,
        if (isPrice && originalPriceText != null)
          Text(
            originalPriceText!,
            textAlign: TextAlign.center,
            style: _textStyle.copyWith(
              fontSize: _size(20),
              decoration: TextDecoration.lineThrough,
            ),
          ),
      ],
    );

    if (!isPrice) return content;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: content,
    );
  }

  Widget _buildDecoratedBar({
    required bool fullWidth,
  }) {
    final background = _backgroundColor;

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _size(16),
        vertical: _size(9),
      ),
      child: fullWidth
          ? Center(
              heightFactor: 1,
              child: _buildText(),
            )
          : _buildText(),
    );

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: _borderRadius,
        border: settings.showBorder
            ? Border.all(
                color: _namedColor(settings.borderColor),
                width: _size(1.5),
              )
            : null,
        boxShadow: [
          if (_shadow != null) _shadow!,
        ],
      ),
      child: content,
    );

    if (fullWidth) {
      // Expand horizontally to the surface width.
      // Keep the height determined by text and vertical padding.
      return SizedBox(
        width: _safeSurfaceWidth,
        child: decorated,
      );
    }

    // No Center and no artificial percentage width:
    // the bar takes its text's natural width, up to the surface limit.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: _safeSurfaceWidth,
      ),
      child: decorated,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!settings.visible ||
        _safeSurfaceWidth <= 0 ||
        _safeReferenceWidth <= 0) {
      return const SizedBox.shrink();
    }

    final fullWidth =
        settings.shape == ProductInfoBarShape.fullWidth;

    final bar = _buildDecoratedBar(
      fullWidth: fullWidth,
    );

    if (fullWidth) {
      return bar;
    }

    if (settings.shape == ProductInfoBarShape.discountStar &&
        isPrice) {
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: _safeSurfaceWidth,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.star,
              color: Colors.amber,
              size: _size(_baseFontSize),
            ),
            SizedBox(width: _size(4)),
            Flexible(child: bar),
          ],
        ),
      );
    }

    return bar;
  }
}
