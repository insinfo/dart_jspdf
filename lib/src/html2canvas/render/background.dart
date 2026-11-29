/// Background positioning/sizing — port of html2canvas `render/background.ts`.
library;

import '../core.dart';
import '../css/declaration.dart';
import '../css/parser.dart';
import '../css/tokenizer.dart';
import '../css/types.dart';
import '../dom/containers.dart';
import 'paths.dart';

/// Background positioning area for [backgroundOrigin].
Bounds calculateBackgroundPositioningArea(
    BackgroundBox backgroundOrigin, ElementContainer element) {
  if (backgroundOrigin == BackgroundBox.borderBox) return element.bounds;
  if (backgroundOrigin == BackgroundBox.contentBox) return contentBox(element);
  return paddingBox(element);
}

/// Background painting area for [backgroundClip].
Bounds calculateBackgroundPaintingArea(
    BackgroundBox backgroundClip, ElementContainer element) {
  if (backgroundClip == BackgroundBox.borderBox) return element.bounds;
  if (backgroundClip == BackgroundBox.contentBox) return contentBox(element);
  return paddingBox(element);
}

/// Value of a comma separated background list for layer [index] (falls back
/// to the first value).
T getBackgroundValueForIndex<T>(List<T> values, int index, T fallback) {
  if (values.isEmpty) return fallback;
  if (index < values.length) return values[index];
  return values[0];
}

/// Result of [calculateBackgroundRendering].
class BackgroundRendering {
  /// Repeat area path.
  final List<PathSegment> path;

  /// Image x offset.
  final double offsetX;

  /// Image y offset.
  final double offsetY;

  /// Image tile width.
  final double width;

  /// Image tile height.
  final double height;

  /// Creates a rendering description.
  const BackgroundRendering(
      this.path, this.offsetX, this.offsetY, this.width, this.height);
}

/// Computes path, offset and size of background layer [index].
/// [intrinsicSize] is `[width, height, proportion]` (entries may be null).
BackgroundRendering calculateBackgroundRendering(
    ElementContainer container, int index, List<double?> intrinsicSize) {
  final CssParsedDeclaration styles = container.styles;
  final Bounds backgroundPositioningArea = calculateBackgroundPositioningArea(
      getBackgroundValueForIndex(
          styles.backgroundOrigin, index, BackgroundBox.borderBox),
      container);
  final Bounds backgroundPaintingArea = calculateBackgroundPaintingArea(
      getBackgroundValueForIndex(
          styles.backgroundClip, index, BackgroundBox.borderBox),
      container);
  final List<double> backgroundImageSize = calculateBackgroundSize(
      getBackgroundValueForIndex(styles.backgroundSize, index, <CssValue>[]),
      intrinsicSize,
      backgroundPositioningArea);
  final double sizeWidth = backgroundImageSize[0];
  final double sizeHeight = backgroundImageSize[1];

  final List<double> position = getAbsoluteValueForTuple(
      getBackgroundValueForIndex(styles.backgroundPosition, index,
          const <LengthPercentage>[zeroLength, zeroLength]),
      backgroundPositioningArea.width - sizeWidth,
      backgroundPositioningArea.height - sizeHeight);

  final List<PathSegment> path = calculateBackgroundRepeatPath(
      getBackgroundValueForIndex(
          styles.backgroundRepeat, index, BackgroundRepeat.repeat),
      position,
      backgroundImageSize,
      backgroundPositioningArea,
      backgroundPaintingArea);

  final double offsetX =
      (backgroundPositioningArea.left + position[0]).roundToDouble();
  final double offsetY =
      (backgroundPositioningArea.top + position[1]).roundToDouble();
  return BackgroundRendering(path, offsetX, offsetY, sizeWidth, sizeHeight);
}

/// Whether [token] is `auto`.
bool isAuto(CssValue token) => isIdentWithValue(token, 'auto');

/// Computes the background image size (CSS Backgrounds 3 §3.9).
List<double> calculateBackgroundSize(
    List<CssValue> size, List<double?> intrinsic, Bounds bounds) {
  final CssValue? first = size.isNotEmpty ? size[0] : null;
  final CssValue? second = size.length > 1 ? size[1] : null;
  final double? intrinsicWidth = intrinsic[0];
  final double? intrinsicHeight = intrinsic[1];
  final double? intrinsicProportion = intrinsic[2];

  if (first == null) return <double>[0, 0];

  if (isLengthPercentage(first) &&
      second != null &&
      isLengthPercentage(second)) {
    return <double>[
      getAbsoluteValue(first as LengthPercentage, bounds.width),
      getAbsoluteValue(second as LengthPercentage, bounds.height),
    ];
  }

  final bool hasIntrinsicProportion = intrinsicProportion != null;

  if (isIdentToken(first) &&
      ((first as StringValueToken).value == 'contain' ||
          first.value == 'cover')) {
    if (intrinsicProportion != null) {
      final double targetRatio = bounds.width / bounds.height;
      return (targetRatio < intrinsicProportion) != (first.value == 'cover')
          ? <double>[bounds.width, bounds.width / intrinsicProportion]
          : <double>[bounds.height * intrinsicProportion, bounds.height];
    }
    return <double>[bounds.width, bounds.height];
  }

  final bool hasIntrinsicWidth = intrinsicWidth != null;
  final bool hasIntrinsicHeight = intrinsicHeight != null;
  final bool hasIntrinsicDimensions = hasIntrinsicWidth || hasIntrinsicHeight;

  if (isAuto(first) && (second == null || isAuto(second))) {
    if (hasIntrinsicWidth && hasIntrinsicHeight) {
      return <double>[intrinsicWidth, intrinsicHeight];
    }
    if (!hasIntrinsicProportion && !hasIntrinsicDimensions) {
      return <double>[bounds.width, bounds.height];
    }
    if (hasIntrinsicDimensions && hasIntrinsicProportion) {
      final double width = hasIntrinsicWidth
          ? intrinsicWidth
          : intrinsicHeight! * intrinsicProportion;
      final double height = hasIntrinsicHeight
          ? intrinsicHeight
          : intrinsicWidth! / intrinsicProportion;
      return <double>[width, height];
    }
    final double width = hasIntrinsicWidth ? intrinsicWidth : bounds.width;
    final double height = hasIntrinsicHeight ? intrinsicHeight : bounds.height;
    return <double>[width, height];
  }

  if (intrinsicProportion != null) {
    double width = 0;
    double height = 0;
    if (isLengthPercentage(first)) {
      width = getAbsoluteValue(first as LengthPercentage, bounds.width);
    } else if (second != null && isLengthPercentage(second)) {
      height = getAbsoluteValue(second as LengthPercentage, bounds.height);
    }
    if (isAuto(first)) {
      width = height * intrinsicProportion;
    } else if (second == null || isAuto(second)) {
      height = width / intrinsicProportion;
    }
    return <double>[width, height];
  }

  double? width;
  double? height;
  if (isLengthPercentage(first)) {
    width = getAbsoluteValue(first as LengthPercentage, bounds.width);
  } else if (second != null && isLengthPercentage(second)) {
    height = getAbsoluteValue(second as LengthPercentage, bounds.height);
  }
  if (width != null && (second == null || isAuto(second))) {
    height = hasIntrinsicWidth && hasIntrinsicHeight
        ? (width / intrinsicWidth) * intrinsicHeight
        : bounds.height;
  }
  if (height != null && isAuto(first)) {
    width = hasIntrinsicWidth && hasIntrinsicHeight
        ? (height / intrinsicHeight) * intrinsicWidth
        : bounds.width;
  }
  if (width != null && height != null) return <double>[width, height];
  throw StateError('Unable to calculate background-size for element');
}

/// Computes the area covered by a background layer for [repeat].
List<PathSegment> calculateBackgroundRepeatPath(
    BackgroundRepeat repeat,
    List<double> position,
    List<double> size,
    Bounds backgroundPositioningArea,
    Bounds backgroundPaintingArea) {
  final double x = position[0];
  final double y = position[1];
  final double width = size[0];
  final double height = size[1];
  final Bounds pos = backgroundPositioningArea;
  final Bounds paint = backgroundPaintingArea;
  double r(double v) => v.roundToDouble();
  switch (repeat) {
    case BackgroundRepeat.repeatX:
      return <PathSegment>[
        Vector(r(pos.left), r(pos.top + y)),
        Vector(r(pos.left + pos.width), r(pos.top + y)),
        Vector(r(pos.left + pos.width), r(height + pos.top + y)),
        Vector(r(pos.left), r(height + pos.top + y)),
      ];
    case BackgroundRepeat.repeatY:
      return <PathSegment>[
        Vector(r(pos.left + x), r(pos.top)),
        Vector(r(pos.left + x + width), r(pos.top)),
        Vector(r(pos.left + x + width), r(pos.height + pos.top)),
        Vector(r(pos.left + x), r(pos.height + pos.top)),
      ];
    case BackgroundRepeat.noRepeat:
      return <PathSegment>[
        Vector(r(pos.left + x), r(pos.top + y)),
        Vector(r(pos.left + x + width), r(pos.top + y)),
        Vector(r(pos.left + x + width), r(pos.top + y + height)),
        Vector(r(pos.left + x), r(pos.top + y + height)),
      ];
    case BackgroundRepeat.repeat:
      return <PathSegment>[
        Vector(r(paint.left), r(paint.top)),
        Vector(r(paint.left + paint.width), r(paint.top)),
        Vector(r(paint.left + paint.width), r(paint.height + paint.top)),
        Vector(r(paint.left), r(paint.height + paint.top)),
      ];
  }
}
