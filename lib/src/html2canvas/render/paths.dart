/// Geometry used by the renderer — port of html2canvas `render/vector.ts`,
/// `bezier-curve.ts`, `path.ts`, `bound-curves.ts`, `border.ts` and
/// `box-sizing.ts`. Pure Dart.
library;

import 'dart:math' as math;

import '../core.dart';
import '../dom/containers.dart';
import '../css/types.dart';

/// A path segment: either a [Vector] or a [BezierCurve].
sealed class PathSegment {
  const PathSegment();

  /// Returns the segment translated by ([deltaX], [deltaY]).
  PathSegment add(double deltaX, double deltaY);
}

/// A point.
class Vector extends PathSegment {
  /// X coordinate.
  final double x;

  /// Y coordinate.
  final double y;

  /// Creates a point.
  const Vector(this.x, this.y);

  @override
  Vector add(double deltaX, double deltaY) => Vector(x + deltaX, y + deltaY);

  @override
  String toString() => 'Vector($x, $y)';
}

Vector _lerp(Vector a, Vector b, double t) =>
    Vector(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);

/// A cubic Bézier curve.
class BezierCurve extends PathSegment {
  /// Start point.
  final Vector start;

  /// First control point.
  final Vector startControl;

  /// Second control point.
  final Vector endControl;

  /// End point.
  final Vector end;

  /// Creates a curve.
  const BezierCurve(this.start, this.startControl, this.endControl, this.end);

  /// Splits the curve at [t] and returns the first or second half.
  BezierCurve subdivide(double t, bool firstHalf) {
    final Vector ab = _lerp(start, startControl, t);
    final Vector bc = _lerp(startControl, endControl, t);
    final Vector cd = _lerp(endControl, end, t);
    final Vector abbc = _lerp(ab, bc, t);
    final Vector bccd = _lerp(bc, cd, t);
    final Vector dest = _lerp(abbc, bccd, t);
    return firstHalf
        ? BezierCurve(start, ab, abbc, dest)
        : BezierCurve(dest, bccd, cd, end);
  }

  @override
  BezierCurve add(double deltaX, double deltaY) => BezierCurve(
        start.add(deltaX, deltaY),
        startControl.add(deltaX, deltaY),
        endControl.add(deltaX, deltaY),
        end.add(deltaX, deltaY),
      );

  /// Reverses the direction of the curve.
  BezierCurve reverse() => BezierCurve(end, endControl, startControl, start);
}

/// Path comparison used by the stacking context (upstream semantics: true if
/// any segment is the same object).
bool equalPath(List<PathSegment> a, List<PathSegment> b) {
  if (a.length == b.length) {
    for (int i = 0; i < a.length; i++) {
      if (identical(a[i], b[i])) return true;
    }
  }
  return false;
}

/// Translates/grows a 4-point box path.
List<PathSegment> transformPath(List<PathSegment> path, double deltaX,
    double deltaY, double deltaW, double deltaH) {
  return <PathSegment>[
    for (int index = 0; index < path.length; index++)
      switch (index) {
        0 => path[index].add(deltaX, deltaY),
        1 => path[index].add(deltaX + deltaW, deltaY),
        2 => path[index].add(deltaX + deltaW, deltaY + deltaH),
        3 => path[index].add(deltaX, deltaY + deltaH),
        _ => path[index],
      },
  ];
}

// ===========================================================================
// box-sizing.ts
// ===========================================================================

/// Padding box of [element].
Bounds paddingBox(ElementContainer element) {
  final Bounds bounds = element.bounds;
  final styles = element.styles;
  return bounds.add(
    styles.borderLeftWidth,
    styles.borderTopWidth,
    -(styles.borderRightWidth + styles.borderLeftWidth),
    -(styles.borderTopWidth + styles.borderBottomWidth),
  );
}

/// Content box of [element].
Bounds contentBox(ElementContainer element) {
  final styles = element.styles;
  final Bounds bounds = element.bounds;
  final double paddingLeft = getAbsoluteValue(styles.paddingLeft, bounds.width);
  final double paddingRight =
      getAbsoluteValue(styles.paddingRight, bounds.width);
  final double paddingTop = getAbsoluteValue(styles.paddingTop, bounds.width);
  final double paddingBottom =
      getAbsoluteValue(styles.paddingBottom, bounds.width);
  return bounds.add(
    paddingLeft + styles.borderLeftWidth,
    paddingTop + styles.borderTopWidth,
    -(styles.borderRightWidth +
        styles.borderLeftWidth +
        paddingLeft +
        paddingRight),
    -(styles.borderTopWidth +
        styles.borderBottomWidth +
        paddingTop +
        paddingBottom),
  );
}

// ===========================================================================
// bound-curves.ts
// ===========================================================================

enum _Corner { topLeft, topRight, bottomRight, bottomLeft }

BezierCurve _getCurvePoints(
    double x, double y, double r1, double r2, _Corner position) {
  final double kappa = 4 * ((math.sqrt(2) - 1) / 3);
  final double ox = r1 * kappa;
  final double oy = r2 * kappa;
  final double xm = x + r1;
  final double ym = y + r2;
  switch (position) {
    case _Corner.topLeft:
      return BezierCurve(
          Vector(x, ym), Vector(x, ym - oy), Vector(xm - ox, y), Vector(xm, y));
    case _Corner.topRight:
      return BezierCurve(
          Vector(x, y), Vector(x + ox, y), Vector(xm, ym - oy), Vector(xm, ym));
    case _Corner.bottomRight:
      return BezierCurve(
          Vector(xm, y), Vector(xm, y + oy), Vector(x + ox, ym), Vector(x, ym));
    case _Corner.bottomLeft:
      return BezierCurve(
          Vector(xm, ym), Vector(xm - ox, ym), Vector(x, y + oy), Vector(x, y));
  }
}

/// Corner curves of the border, padding and content boxes of an element.
class BoundCurves {
  /// Double border outer box (top-left).
  late final PathSegment topLeftBorderDoubleOuterBox;

  /// Double border outer box (top-right).
  late final PathSegment topRightBorderDoubleOuterBox;

  /// Double border outer box (bottom-right).
  late final PathSegment bottomRightBorderDoubleOuterBox;

  /// Double border outer box (bottom-left).
  late final PathSegment bottomLeftBorderDoubleOuterBox;

  /// Double border inner box (top-left).
  late final PathSegment topLeftBorderDoubleInnerBox;

  /// Double border inner box (top-right).
  late final PathSegment topRightBorderDoubleInnerBox;

  /// Double border inner box (bottom-right).
  late final PathSegment bottomRightBorderDoubleInnerBox;

  /// Double border inner box (bottom-left).
  late final PathSegment bottomLeftBorderDoubleInnerBox;

  /// Border stroke (top-left).
  late final PathSegment topLeftBorderStroke;

  /// Border stroke (top-right).
  late final PathSegment topRightBorderStroke;

  /// Border stroke (bottom-right).
  late final PathSegment bottomRightBorderStroke;

  /// Border stroke (bottom-left).
  late final PathSegment bottomLeftBorderStroke;

  /// Border box (top-left).
  late final PathSegment topLeftBorderBox;

  /// Border box (top-right).
  late final PathSegment topRightBorderBox;

  /// Border box (bottom-right).
  late final PathSegment bottomRightBorderBox;

  /// Border box (bottom-left).
  late final PathSegment bottomLeftBorderBox;

  /// Padding box (top-left).
  late final PathSegment topLeftPaddingBox;

  /// Padding box (top-right).
  late final PathSegment topRightPaddingBox;

  /// Padding box (bottom-right).
  late final PathSegment bottomRightPaddingBox;

  /// Padding box (bottom-left).
  late final PathSegment bottomLeftPaddingBox;

  /// Content box (top-left).
  late final PathSegment topLeftContentBox;

  /// Content box (top-right).
  late final PathSegment topRightContentBox;

  /// Content box (bottom-right).
  late final PathSegment bottomRightContentBox;

  /// Content box (bottom-left).
  late final PathSegment bottomLeftContentBox;

  /// Computes the curves of [element].
  BoundCurves(ElementContainer element) {
    final styles = element.styles;
    final Bounds bounds = element.bounds;

    final List<double> tl = getAbsoluteValueForTuple(
        styles.borderTopLeftRadius, bounds.width, bounds.height);
    final List<double> tr = getAbsoluteValueForTuple(
        styles.borderTopRightRadius, bounds.width, bounds.height);
    final List<double> br = getAbsoluteValueForTuple(
        styles.borderBottomRightRadius, bounds.width, bounds.height);
    final List<double> bl = getAbsoluteValueForTuple(
        styles.borderBottomLeftRadius, bounds.width, bounds.height);
    double tlh = tl[0], tlv = tl[1];
    double trh = tr[0], trv = tr[1];
    double brh = br[0], brv = br[1];
    double blh = bl[0], blv = bl[1];

    final List<double> factors = <double>[
      (tlh + trh) / bounds.width,
      (blh + brh) / bounds.width,
      (tlv + blv) / bounds.height,
      (trv + brv) / bounds.height,
    ].where((double f) => !f.isNaN).toList();
    final double maxFactor = factors.isEmpty ? 0 : factors.reduce(math.max);
    if (maxFactor > 1) {
      tlh /= maxFactor;
      tlv /= maxFactor;
      trh /= maxFactor;
      trv /= maxFactor;
      brh /= maxFactor;
      brv /= maxFactor;
      blh /= maxFactor;
      blv /= maxFactor;
    }

    final double topWidth = bounds.width - trh;
    final double rightHeight = bounds.height - brv;
    final double bottomWidth = bounds.width - brh;
    final double leftHeight = bounds.height - blv;

    final double borderTopWidth = styles.borderTopWidth;
    final double borderRightWidth = styles.borderRightWidth;
    final double borderBottomWidth = styles.borderBottomWidth;
    final double borderLeftWidth = styles.borderLeftWidth;

    final double paddingTop = getAbsoluteValue(styles.paddingTop, bounds.width);
    final double paddingRight =
        getAbsoluteValue(styles.paddingRight, bounds.width);
    final double paddingBottom =
        getAbsoluteValue(styles.paddingBottom, bounds.width);
    final double paddingLeft =
        getAbsoluteValue(styles.paddingLeft, bounds.width);

    final double left = bounds.left;
    final double top = bounds.top;
    final double w = bounds.width;
    final double h = bounds.height;

    final bool hasTl = tlh > 0 || tlv > 0;
    final bool hasTr = trh > 0 || trv > 0;
    final bool hasBr = brh > 0 || brv > 0;
    final bool hasBl = blh > 0 || blv > 0;

    topLeftBorderDoubleOuterBox = hasTl
        ? _getCurvePoints(
            left + borderLeftWidth / 3,
            top + borderTopWidth / 3,
            tlh - borderLeftWidth / 3,
            tlv - borderTopWidth / 3,
            _Corner.topLeft)
        : Vector(left + borderLeftWidth / 3, top + borderTopWidth / 3);
    // Upstream tests the top-left radius here too.
    topRightBorderDoubleOuterBox = hasTl
        ? _getCurvePoints(
            left + topWidth,
            top + borderTopWidth / 3,
            trh - borderRightWidth / 3,
            trv - borderTopWidth / 3,
            _Corner.topRight)
        : Vector(left + w - borderRightWidth / 3, top + borderTopWidth / 3);
    bottomRightBorderDoubleOuterBox = hasBr
        ? _getCurvePoints(
            left + bottomWidth,
            top + rightHeight,
            brh - borderRightWidth / 3,
            brv - borderBottomWidth / 3,
            _Corner.bottomRight)
        : Vector(
            left + w - borderRightWidth / 3, top + h - borderBottomWidth / 3);
    bottomLeftBorderDoubleOuterBox = hasBl
        ? _getCurvePoints(
            left + borderLeftWidth / 3,
            top + leftHeight,
            blh - borderLeftWidth / 3,
            blv - borderBottomWidth / 3,
            _Corner.bottomLeft)
        : Vector(left + borderLeftWidth / 3, top + h - borderBottomWidth / 3);
    topLeftBorderDoubleInnerBox = hasTl
        ? _getCurvePoints(
            left + (borderLeftWidth * 2) / 3,
            top + (borderTopWidth * 2) / 3,
            tlh - (borderLeftWidth * 2) / 3,
            tlv - (borderTopWidth * 2) / 3,
            _Corner.topLeft)
        : Vector(
            left + (borderLeftWidth * 2) / 3, top + (borderTopWidth * 2) / 3);
    topRightBorderDoubleInnerBox = hasTl
        ? _getCurvePoints(
            left + topWidth,
            top + (borderTopWidth * 2) / 3,
            trh - (borderRightWidth * 2) / 3,
            trv - (borderTopWidth * 2) / 3,
            _Corner.topRight)
        : Vector(left + w - (borderRightWidth * 2) / 3,
            top + (borderTopWidth * 2) / 3);
    bottomRightBorderDoubleInnerBox = hasBr
        ? _getCurvePoints(
            left + bottomWidth,
            top + rightHeight,
            brh - (borderRightWidth * 2) / 3,
            brv - (borderBottomWidth * 2) / 3,
            _Corner.bottomRight)
        : Vector(left + w - (borderRightWidth * 2) / 3,
            top + h - (borderBottomWidth * 2) / 3);
    bottomLeftBorderDoubleInnerBox = hasBl
        ? _getCurvePoints(
            left + (borderLeftWidth * 2) / 3,
            top + leftHeight,
            blh - (borderLeftWidth * 2) / 3,
            blv - (borderBottomWidth * 2) / 3,
            _Corner.bottomLeft)
        : Vector(left + (borderLeftWidth * 2) / 3,
            top + h - (borderBottomWidth * 2) / 3);
    topLeftBorderStroke = hasTl
        ? _getCurvePoints(
            left + borderLeftWidth / 2,
            top + borderTopWidth / 2,
            tlh - borderLeftWidth / 2,
            tlv - borderTopWidth / 2,
            _Corner.topLeft)
        : Vector(left + borderLeftWidth / 2, top + borderTopWidth / 2);
    topRightBorderStroke = hasTl
        ? _getCurvePoints(
            left + topWidth,
            top + borderTopWidth / 2,
            trh - borderRightWidth / 2,
            trv - borderTopWidth / 2,
            _Corner.topRight)
        : Vector(left + w - borderRightWidth / 2, top + borderTopWidth / 2);
    bottomRightBorderStroke = hasBr
        ? _getCurvePoints(
            left + bottomWidth,
            top + rightHeight,
            brh - borderRightWidth / 2,
            brv - borderBottomWidth / 2,
            _Corner.bottomRight)
        : Vector(
            left + w - borderRightWidth / 2, top + h - borderBottomWidth / 2);
    bottomLeftBorderStroke = hasBl
        ? _getCurvePoints(
            left + borderLeftWidth / 2,
            top + leftHeight,
            blh - borderLeftWidth / 2,
            blv - borderBottomWidth / 2,
            _Corner.bottomLeft)
        : Vector(left + borderLeftWidth / 2, top + h - borderBottomWidth / 2);
    topLeftBorderBox = hasTl
        ? _getCurvePoints(left, top, tlh, tlv, _Corner.topLeft)
        : Vector(left, top);
    topRightBorderBox = hasTr
        ? _getCurvePoints(left + topWidth, top, trh, trv, _Corner.topRight)
        : Vector(left + w, top);
    bottomRightBorderBox = hasBr
        ? _getCurvePoints(left + bottomWidth, top + rightHeight, brh, brv,
            _Corner.bottomRight)
        : Vector(left + w, top + h);
    bottomLeftBorderBox = hasBl
        ? _getCurvePoints(left, top + leftHeight, blh, blv, _Corner.bottomLeft)
        : Vector(left, top + h);
    topLeftPaddingBox = hasTl
        ? _getCurvePoints(
            left + borderLeftWidth,
            top + borderTopWidth,
            math.max(0, tlh - borderLeftWidth),
            math.max(0, tlv - borderTopWidth),
            _Corner.topLeft)
        : Vector(left + borderLeftWidth, top + borderTopWidth);
    topRightPaddingBox = hasTr
        ? _getCurvePoints(
            left + math.min(topWidth, w - borderRightWidth),
            top + borderTopWidth,
            topWidth > w + borderRightWidth
                ? 0
                : math.max(0, trh - borderRightWidth),
            math.max(0, trv - borderTopWidth),
            _Corner.topRight)
        : Vector(left + w - borderRightWidth, top + borderTopWidth);
    bottomRightPaddingBox = hasBr
        ? _getCurvePoints(
            left + math.min(bottomWidth, w - borderLeftWidth),
            top + math.min(rightHeight, h - borderBottomWidth),
            math.max(0, brh - borderRightWidth),
            math.max(0, brv - borderBottomWidth),
            _Corner.bottomRight)
        : Vector(left + w - borderRightWidth, top + h - borderBottomWidth);
    bottomLeftPaddingBox = hasBl
        ? _getCurvePoints(
            left + borderLeftWidth,
            top + math.min(leftHeight, h - borderBottomWidth),
            math.max(0, blh - borderLeftWidth),
            math.max(0, blv - borderBottomWidth),
            _Corner.bottomLeft)
        : Vector(left + borderLeftWidth, top + h - borderBottomWidth);
    topLeftContentBox = hasTl
        ? _getCurvePoints(
            left + borderLeftWidth + paddingLeft,
            top + borderTopWidth + paddingTop,
            math.max(0, tlh - (borderLeftWidth + paddingLeft)),
            math.max(0, tlv - (borderTopWidth + paddingTop)),
            _Corner.topLeft)
        : Vector(left + borderLeftWidth + paddingLeft,
            top + borderTopWidth + paddingTop);
    topRightContentBox = hasTr
        ? _getCurvePoints(
            left + math.min(topWidth, w + borderLeftWidth + paddingLeft),
            top + borderTopWidth + paddingTop,
            topWidth > w + borderLeftWidth + paddingLeft
                ? 0
                : trh - borderLeftWidth + paddingLeft,
            trv - (borderTopWidth + paddingTop),
            _Corner.topRight)
        : Vector(left + w - (borderRightWidth + paddingRight),
            top + borderTopWidth + paddingTop);
    bottomRightContentBox = hasBr
        ? _getCurvePoints(
            left + math.min(bottomWidth, w - (borderLeftWidth + paddingLeft)),
            top + math.min(rightHeight, h + borderTopWidth + paddingTop),
            math.max(0, brh - (borderRightWidth + paddingRight)),
            brv - (borderBottomWidth + paddingBottom),
            _Corner.bottomRight)
        : Vector(left + w - (borderRightWidth + paddingRight),
            top + h - (borderBottomWidth + paddingBottom));
    bottomLeftContentBox = hasBl
        ? _getCurvePoints(
            left + borderLeftWidth + paddingLeft,
            top + leftHeight,
            math.max(0, blh - (borderLeftWidth + paddingLeft)),
            blv - (borderBottomWidth + paddingBottom),
            _Corner.bottomLeft)
        : Vector(left + borderLeftWidth + paddingLeft,
            top + h - (borderBottomWidth + paddingBottom));
  }
}

/// Border box path.
List<PathSegment> calculateBorderBoxPath(BoundCurves curves) => <PathSegment>[
      curves.topLeftBorderBox,
      curves.topRightBorderBox,
      curves.bottomRightBorderBox,
      curves.bottomLeftBorderBox,
    ];

/// Content box path.
List<PathSegment> calculateContentBoxPath(BoundCurves curves) => <PathSegment>[
      curves.topLeftContentBox,
      curves.topRightContentBox,
      curves.bottomRightContentBox,
      curves.bottomLeftContentBox,
    ];

/// Padding box path.
List<PathSegment> calculatePaddingBoxPath(BoundCurves curves) => <PathSegment>[
      curves.topLeftPaddingBox,
      curves.topRightPaddingBox,
      curves.bottomRightPaddingBox,
      curves.bottomLeftPaddingBox,
    ];

// ===========================================================================
// border.ts
// ===========================================================================

List<PathSegment> _createStrokePathFromCurves(
    PathSegment outer1, PathSegment outer2) {
  return <PathSegment>[
    if (outer1 is BezierCurve) outer1.subdivide(0.5, false) else outer1,
    if (outer2 is BezierCurve) outer2.subdivide(0.5, true) else outer2,
  ];
}

List<PathSegment> _createPathFromCurves(PathSegment outer1, PathSegment inner1,
    PathSegment outer2, PathSegment inner2) {
  return <PathSegment>[
    if (outer1 is BezierCurve) outer1.subdivide(0.5, false) else outer1,
    if (outer2 is BezierCurve) outer2.subdivide(0.5, true) else outer2,
    if (inner2 is BezierCurve)
      inner2.subdivide(0.5, true).reverse()
    else
      inner2,
    if (inner1 is BezierCurve)
      inner1.subdivide(0.5, false).reverse()
    else
      inner1,
  ];
}

/// Path of border [borderSide] (0 top, 1 right, 2 bottom, 3 left).
List<PathSegment> parsePathForBorder(BoundCurves curves, int borderSide) {
  switch (borderSide) {
    case 0:
      return _createPathFromCurves(
          curves.topLeftBorderBox,
          curves.topLeftPaddingBox,
          curves.topRightBorderBox,
          curves.topRightPaddingBox);
    case 1:
      return _createPathFromCurves(
          curves.topRightBorderBox,
          curves.topRightPaddingBox,
          curves.bottomRightBorderBox,
          curves.bottomRightPaddingBox);
    case 2:
      return _createPathFromCurves(
          curves.bottomRightBorderBox,
          curves.bottomRightPaddingBox,
          curves.bottomLeftBorderBox,
          curves.bottomLeftPaddingBox);
    case 3:
    default:
      return _createPathFromCurves(
          curves.bottomLeftBorderBox,
          curves.bottomLeftPaddingBox,
          curves.topLeftBorderBox,
          curves.topLeftPaddingBox);
  }
}

/// Outer path of a double border side.
List<PathSegment> parsePathForBorderDoubleOuter(
    BoundCurves curves, int borderSide) {
  switch (borderSide) {
    case 0:
      return _createPathFromCurves(
          curves.topLeftBorderBox,
          curves.topLeftBorderDoubleOuterBox,
          curves.topRightBorderBox,
          curves.topRightBorderDoubleOuterBox);
    case 1:
      return _createPathFromCurves(
          curves.topRightBorderBox,
          curves.topRightBorderDoubleOuterBox,
          curves.bottomRightBorderBox,
          curves.bottomRightBorderDoubleOuterBox);
    case 2:
      return _createPathFromCurves(
          curves.bottomRightBorderBox,
          curves.bottomRightBorderDoubleOuterBox,
          curves.bottomLeftBorderBox,
          curves.bottomLeftBorderDoubleOuterBox);
    case 3:
    default:
      return _createPathFromCurves(
          curves.bottomLeftBorderBox,
          curves.bottomLeftBorderDoubleOuterBox,
          curves.topLeftBorderBox,
          curves.topLeftBorderDoubleOuterBox);
  }
}

/// Inner path of a double border side.
List<PathSegment> parsePathForBorderDoubleInner(
    BoundCurves curves, int borderSide) {
  switch (borderSide) {
    case 0:
      return _createPathFromCurves(
          curves.topLeftBorderDoubleInnerBox,
          curves.topLeftPaddingBox,
          curves.topRightBorderDoubleInnerBox,
          curves.topRightPaddingBox);
    case 1:
      return _createPathFromCurves(
          curves.topRightBorderDoubleInnerBox,
          curves.topRightPaddingBox,
          curves.bottomRightBorderDoubleInnerBox,
          curves.bottomRightPaddingBox);
    case 2:
      return _createPathFromCurves(
          curves.bottomRightBorderDoubleInnerBox,
          curves.bottomRightPaddingBox,
          curves.bottomLeftBorderDoubleInnerBox,
          curves.bottomLeftPaddingBox);
    case 3:
    default:
      return _createPathFromCurves(
          curves.bottomLeftBorderDoubleInnerBox,
          curves.bottomLeftPaddingBox,
          curves.topLeftBorderDoubleInnerBox,
          curves.topLeftPaddingBox);
  }
}

/// Stroke (center line) path of a border side.
List<PathSegment> parsePathForBorderStroke(BoundCurves curves, int borderSide) {
  switch (borderSide) {
    case 0:
      return _createStrokePathFromCurves(
          curves.topLeftBorderStroke, curves.topRightBorderStroke);
    case 1:
      return _createStrokePathFromCurves(
          curves.topRightBorderStroke, curves.bottomRightBorderStroke);
    case 2:
      return _createStrokePathFromCurves(
          curves.bottomRightBorderStroke, curves.bottomLeftBorderStroke);
    case 3:
    default:
      return _createStrokePathFromCurves(
          curves.bottomLeftBorderStroke, curves.topLeftBorderStroke);
  }
}
