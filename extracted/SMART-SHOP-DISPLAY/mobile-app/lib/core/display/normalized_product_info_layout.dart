import 'package:flutter/material.dart';

/// Calculates the top-left position of a child whose requested center is
/// defined by normalized physical coordinates on the available surface.
///
/// The normalized position is clamped to the inclusive range [0.0, 1.0].
/// Non-finite position values fall back to the center (0.5).
///
/// The returned position is constrained so the child remains inside the
/// surface. If the child is larger than the surface on either axis, its
/// top-left coordinate on that axis is zero.
Offset normalizedProductInfoTopLeft({
  required Size surfaceSize,
  required Size childSize,
  required double positionX,
  required double positionY,
}) {
  double normalize(double value) {
    if (!value.isFinite) return 0.5;
    return value.clamp(0.0, 1.0).toDouble();
  }

  double safeDimension(double value) {
    if (!value.isFinite || value <= 0) return 0.0;
    return value;
  }

  final surfaceWidth = safeDimension(surfaceSize.width);
  final surfaceHeight = safeDimension(surfaceSize.height);
  final childWidth = safeDimension(childSize.width);
  final childHeight = safeDimension(childSize.height);

  if (surfaceWidth == 0 || surfaceHeight == 0) {
    return Offset.zero;
  }

  final desiredCenter = Offset(
    surfaceWidth * normalize(positionX),
    surfaceHeight * normalize(positionY),
  );

  final maxLeft = (surfaceWidth - childWidth).clamp(0.0, surfaceWidth);
  final maxTop = (surfaceHeight - childHeight).clamp(0.0, surfaceHeight);

  final left = (desiredCenter.dx - childWidth / 2)
      .clamp(0.0, maxLeft)
      .toDouble();

  final top = (desiredCenter.dy - childHeight / 2)
      .clamp(0.0, maxTop)
      .toDouble();

  return Offset(left, top);
}

/// Positions a child by the normalized physical coordinates of its center.
///
/// The widget expands to the available surface, constrains its child to that
/// surface, and uses the same placement calculation as the display overlay.
class NormalizedProductInfoPositioned extends StatelessWidget {
  const NormalizedProductInfoPositioned({
    super.key,
    required this.positionX,
    required this.positionY,
    required this.child,
  });

  final double positionX;
  final double positionY;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomSingleChildLayout(
      delegate: _NormalizedProductInfoLayoutDelegate(
        positionX: positionX,
        positionY: positionY,
      ),
      child: child,
    );
  }
}

class _NormalizedProductInfoLayoutDelegate
    extends SingleChildLayoutDelegate {
  const _NormalizedProductInfoLayoutDelegate({
    required this.positionX,
    required this.positionY,
  });

  final double positionX;
  final double positionY;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : double.infinity,
      maxHeight: constraints.maxHeight.isFinite
          ? constraints.maxHeight
          : double.infinity,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    return normalizedProductInfoTopLeft(
      surfaceSize: size,
      childSize: childSize,
      positionX: positionX,
      positionY: positionY,
    );
  }

  @override
  bool shouldRelayout(
    covariant _NormalizedProductInfoLayoutDelegate oldDelegate,
  ) {
    return positionX != oldDelegate.positionX ||
        positionY != oldDelegate.positionY;
  }
}
