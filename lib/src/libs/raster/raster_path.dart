/// Vector paths for the software rasterizer.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Path verbs stored by [RasterPath].
abstract final class _Verb {
  static const int move = 0;
  static const int line = 1;
  static const int quad = 2;
  static const int cubic = 3;
  static const int close = 4;
}

/// A flattened subpath: a polyline of `x, y` pairs (device pixels).
class RasterPolyline {
  /// Interleaved coordinates `[x0, y0, x1, y1, ...]`.
  final Float64List points;

  /// Whether the subpath was explicitly closed (`close()`).
  final bool closed;

  /// Creates a polyline.
  RasterPolyline(this.points, this.closed);

  /// Number of points.
  int get length => points.length ~/ 2;
}

/// Vector path in device pixels.
///
/// Follows the HTML canvas path model: [lineTo]/[quadTo]/[cubicTo] without
/// a current point start a new subpath at their first point, and after
/// [close] the next segment starts at the closed subpath's first point.
class RasterPath {
  final List<int> _verbs = <int>[];
  final List<double> _coords = <double>[];

  /// Creates an empty path.
  RasterPath();

  /// Starts a new subpath at (x, y).
  void moveTo(double x, double y) {
    _verbs.add(_Verb.move);
    _coords
      ..add(x)
      ..add(y);
  }

  /// Adds a straight segment to (x, y).
  void lineTo(double x, double y) {
    _verbs.add(_Verb.line);
    _coords
      ..add(x)
      ..add(y);
  }

  /// Adds a quadratic bezier with control point (cx, cy) ending at (x, y).
  void quadTo(double cx, double cy, double x, double y) {
    _verbs.add(_Verb.quad);
    _coords.addAll(<double>[cx, cy, x, y]);
  }

  /// Adds a cubic bezier with control points (c1x, c1y), (c2x, c2y)
  /// ending at (x, y).
  void cubicTo(
      double c1x, double c1y, double c2x, double c2y, double x, double y) {
    _verbs.add(_Verb.cubic);
    _coords.addAll(<double>[c1x, c1y, c2x, c2y, x, y]);
  }

  /// Closes the current subpath.
  void close() => _verbs.add(_Verb.close);

  /// Adds a closed axis-aligned rectangle subpath.
  void addRect(double x, double y, double width, double height) {
    moveTo(x, y);
    lineTo(x + width, y);
    lineTo(x + width, y + height);
    lineTo(x, y + height);
    close();
  }

  /// Adds a closed ellipse subpath (four cubic arcs).
  void addEllipse(double cx, double cy, double rx, double ry) {
    const double kappa = 0.5522847498307936;
    final double ox = rx * kappa;
    final double oy = ry * kappa;
    moveTo(cx + rx, cy);
    cubicTo(cx + rx, cy + oy, cx + ox, cy + ry, cx, cy + ry);
    cubicTo(cx - ox, cy + ry, cx - rx, cy + oy, cx - rx, cy);
    cubicTo(cx - rx, cy - oy, cx - ox, cy - ry, cx, cy - ry);
    cubicTo(cx + ox, cy - ry, cx + rx, cy - oy, cx + rx, cy);
    close();
  }

  /// Appends every subpath of [other], mapped by the affine matrix
  /// `x' = a*x + c*y + e`, `y' = b*x + d*y + f`.
  void addPath(RasterPath other,
      [double a = 1,
      double b = 0,
      double c = 0,
      double d = 1,
      double e = 0,
      double f = 0]) {
    _verbs.addAll(other._verbs);
    final List<double> src = other._coords;
    for (int i = 0; i < src.length; i += 2) {
      final double x = src[i];
      final double y = src[i + 1];
      _coords
        ..add(a * x + c * y + e)
        ..add(b * x + d * y + f);
    }
  }

  /// Returns a copy mapped by the affine matrix
  /// `x' = a*x + c*y + e`, `y' = b*x + d*y + f` (canvas/PDF order).
  RasterPath transformed(
      double a, double b, double c, double d, double e, double f) {
    return RasterPath()..addPath(this, a, b, c, d, e, f);
  }

  /// Whether the path has no drawing segment (only moves/closes or nothing).
  bool get isEmpty {
    for (final int verb in _verbs) {
      if (verb == _Verb.line || verb == _Verb.quad || verb == _Verb.cubic) {
        return false;
      }
    }
    return true;
  }

  /// Number of verbs (moves, segments and closes).
  int get verbCount => _verbs.length;

  /// Bounds of all points and control points (a conservative box that
  /// always contains the filled area), or null when the path has no point.
  ({double left, double top, double right, double bottom})? bounds() {
    if (_coords.isEmpty) return null;
    double left = double.infinity;
    double top = double.infinity;
    double right = double.negativeInfinity;
    double bottom = double.negativeInfinity;
    for (int i = 0; i < _coords.length; i += 2) {
      final double x = _coords[i];
      final double y = _coords[i + 1];
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
    return (left: left, top: top, right: right, bottom: bottom);
  }

  /// Converts the path into polylines.
  ///
  /// Curves are subdivided so that the chord error stays below
  /// [tolerance] (same unit as the coordinates). Subpaths made only of a
  /// `moveTo` are dropped; a subpath whose segments all have zero length is
  /// kept as a single point (needed for round/square caps).
  List<RasterPolyline> flatten([double tolerance = 0.2]) {
    final double tol = tolerance > 1e-6 ? tolerance : 1e-6;
    final List<RasterPolyline> result = <RasterPolyline>[];
    final List<double> current = <double>[];
    bool hasSegments = false;
    bool open = false;
    double startX = 0;
    double startY = 0;
    double lastX = 0;
    double lastY = 0;

    void finish(bool closed) {
      if (open && hasSegments) {
        result.add(RasterPolyline(Float64List.fromList(current), closed));
      }
      current.clear();
      hasSegments = false;
      open = false;
    }

    void begin(double x, double y) {
      finish(false);
      current
        ..add(x)
        ..add(y);
      open = true;
      startX = x;
      startY = y;
      lastX = x;
      lastY = y;
    }

    void ensureOpen(double x, double y) {
      if (!open) begin(x, y);
    }

    void point(double x, double y) {
      current
        ..add(x)
        ..add(y);
      lastX = x;
      lastY = y;
      hasSegments = true;
    }

    int ci = 0;
    for (final int verb in _verbs) {
      switch (verb) {
        case _Verb.move:
          begin(_coords[ci], _coords[ci + 1]);
          ci += 2;
          break;
        case _Verb.line:
          // lineTo without a current point only starts a subpath.
          if (open) {
            point(_coords[ci], _coords[ci + 1]);
          } else {
            begin(_coords[ci], _coords[ci + 1]);
          }
          ci += 2;
          break;
        case _Verb.quad:
          final double cx = _coords[ci];
          final double cy = _coords[ci + 1];
          final double x = _coords[ci + 2];
          final double y = _coords[ci + 3];
          ci += 4;
          ensureOpen(cx, cy);
          final double x0 = lastX;
          final double y0 = lastY;
          final double ddx = x0 - 2 * cx + x;
          final double ddy = y0 - 2 * cy + y;
          final double dd = math.sqrt(ddx * ddx + ddy * ddy);
          final int n = _segments(math.sqrt(dd / (4 * tol)));
          for (int i = 1; i < n; i++) {
            final double t = i / n;
            final double mt = 1 - t;
            point(mt * mt * x0 + 2 * mt * t * cx + t * t * x,
                mt * mt * y0 + 2 * mt * t * cy + t * t * y);
          }
          point(x, y);
          break;
        case _Verb.cubic:
          final double c1x = _coords[ci];
          final double c1y = _coords[ci + 1];
          final double c2x = _coords[ci + 2];
          final double c2y = _coords[ci + 3];
          final double x = _coords[ci + 4];
          final double y = _coords[ci + 5];
          ci += 6;
          ensureOpen(c1x, c1y);
          final double x0 = lastX;
          final double y0 = lastY;
          final double d1x = x0 - 2 * c1x + c2x;
          final double d1y = y0 - 2 * c1y + c2y;
          final double d2x = c1x - 2 * c2x + x;
          final double d2y = c1y - 2 * c2y + y;
          final double dd = math.max(math.sqrt(d1x * d1x + d1y * d1y),
              math.sqrt(d2x * d2x + d2y * d2y));
          final int n = _segments(math.sqrt(3 * dd / (4 * tol)));
          for (int i = 1; i < n; i++) {
            final double t = i / n;
            final double mt = 1 - t;
            final double a = mt * mt * mt;
            final double b = 3 * mt * mt * t;
            final double c = 3 * mt * t * t;
            final double d = t * t * t;
            point(a * x0 + b * c1x + c * c2x + d * x,
                a * y0 + b * c1y + c * c2y + d * y);
          }
          point(x, y);
          break;
        case _Verb.close:
          if (open) {
            final double sx = startX;
            final double sy = startY;
            finish(true);
            begin(sx, sy);
            // The implicit subpath after a close has no segments yet.
          }
          break;
      }
    }
    finish(false);
    return result;
  }

  static int _segments(double estimate) {
    if (!estimate.isFinite || estimate < 1) return 1;
    return estimate > 1000 ? 1000 : estimate.ceil();
  }
}
