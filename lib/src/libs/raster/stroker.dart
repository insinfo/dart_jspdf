/// Stroke outline generation (width, caps, joins, miter limit, dashes).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'raster_path.dart';
import 'rasterizer.dart';

/// Coverage (0..255) of [path] stroked with the canvas/SVG stroke model.
///
/// [lineCap] is `butt`, `round` or `square`; [lineJoin] is `miter`,
/// `round` or `bevel`; miter joins longer than [miterLimit] × half width
/// fall back to bevels. [dash] lengths (odd-length lists are repeated, as
/// in the canvas spec) start at [dashOffset].
Uint8List rasterizeStroke(RasterPath path, int width, int height,
    {required double lineWidth,
    String lineCap = 'butt',
    String lineJoin = 'miter',
    double miterLimit = 10,
    List<double> dash = const <double>[],
    double dashOffset = 0}) {
  final RasterPath outline = strokeToPath(path,
      lineWidth: lineWidth,
      lineCap: lineCap,
      lineJoin: lineJoin,
      miterLimit: miterLimit,
      dash: dash,
      dashOffset: dashOffset);
  return rasterizeFill(outline, width, height);
}

/// Converts the stroke of [path] into a fill path (to be filled with the
/// nonzero rule).
///
/// The outline is a union of positively oriented convex pieces (segment
/// quads, joins and caps), so it can also be transformed with any affine
/// matrix before filling — which is how strokes under non-uniform
/// transforms are rendered. [tolerance] is the curve flattening error in
/// path units.
RasterPath strokeToPath(RasterPath path,
    {required double lineWidth,
    String lineCap = 'butt',
    String lineJoin = 'miter',
    double miterLimit = 10,
    List<double> dash = const <double>[],
    double dashOffset = 0,
    double tolerance = 0.15}) {
  final RasterPath out = RasterPath();
  if (!lineWidth.isFinite || lineWidth <= 0) return out;
  final _Stroker stroker = _Stroker(
    out,
    lineWidth / 2,
    lineCap,
    lineJoin,
    miterLimit.isFinite && miterLimit >= 1 ? miterLimit : 1,
    tolerance > 1e-6 ? tolerance : 1e-6,
  );
  final List<double>? pattern = _normalizeDash(dash);
  for (final RasterPolyline poly in path.flatten(tolerance)) {
    final List<double> pts = _dedupe(poly.points, poly.closed);
    if (pattern == null) {
      stroker.polyline(pts, poly.closed);
    } else {
      _applyDash(pts, poly.closed, pattern, dashOffset,
          (List<double> piece, double dx, double dy) {
        stroker.polyline(
            _dedupe(Float64List.fromList(piece), false), false, dx, dy);
      });
    }
  }
  return out;
}

List<double>? _normalizeDash(List<double> dash) {
  if (dash.isEmpty) return null;
  double sum = 0;
  for (final double value in dash) {
    if (!value.isFinite || value < 0) return null;
    sum += value;
  }
  if (sum <= 0) return null;
  return dash.length.isOdd ? <double>[...dash, ...dash] : dash;
}

List<double> _dedupe(Float64List points, bool closed) {
  final List<double> result = <double>[];
  for (int i = 0; i < points.length; i += 2) {
    final double x = points[i];
    final double y = points[i + 1];
    final int n = result.length;
    if (n >= 2 &&
        (result[n - 2] - x).abs() < 1e-9 &&
        (result[n - 1] - y).abs() < 1e-9) {
      continue;
    }
    result
      ..add(x)
      ..add(y);
  }
  if (closed && result.length >= 4) {
    final int n = result.length;
    if ((result[0] - result[n - 2]).abs() < 1e-9 &&
        (result[1] - result[n - 1]).abs() < 1e-9) {
      result.length = n - 2;
    }
  }
  return result;
}

/// Splits a polyline into dashes and reports each "on" piece.
void _applyDash(List<double> pts, bool closed, List<double> pattern,
    double offset, void Function(List<double>, double, double) emit) {
  final List<double> line = <double>[...pts];
  if (closed && line.length >= 4) {
    line
      ..add(pts[0])
      ..add(pts[1]);
  }
  final int n = line.length ~/ 2;
  if (n < 2) {
    // Zero-length subpath: drawn as a dot (round/square caps only).
    if (n == 1) emit(line, 1, 0);
    return;
  }
  double total = 0;
  for (final double v in pattern) {
    total += v;
  }
  double phase = offset % total;
  if (phase < 0) phase += total;
  int index = 0;
  double remaining = pattern[0];
  while (phase > 0) {
    if (phase >= remaining) {
      phase -= remaining;
      index = (index + 1) % pattern.length;
      remaining = pattern[index];
    } else {
      remaining -= phase;
      phase = 0;
    }
  }
  List<double> piece = <double>[];
  if (index.isEven) {
    piece
      ..add(line[0])
      ..add(line[1]);
  }
  double dirX = 1;
  double dirY = 0;
  for (int i = 0; i < n - 1; i++) {
    final double ax = line[2 * i];
    final double ay = line[2 * i + 1];
    final double bx = line[2 * i + 2];
    final double by = line[2 * i + 3];
    final double length =
        math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
    if (length <= 0) continue;
    dirX = (bx - ax) / length;
    dirY = (by - ay) / length;
    double pos = 0;
    while (length - pos > remaining) {
      pos += remaining;
      final double px = ax + (bx - ax) * pos / length;
      final double py = ay + (by - ay) * pos / length;
      if (index.isEven) {
        piece
          ..add(px)
          ..add(py);
        emit(piece, dirX, dirY);
        piece = <double>[];
      } else {
        piece = <double>[px, py];
      }
      index = (index + 1) % pattern.length;
      remaining = pattern[index];
    }
    remaining -= length - pos;
    if (index.isEven) {
      piece
        ..add(bx)
        ..add(by);
    }
  }
  if (index.isEven && piece.isNotEmpty) emit(piece, dirX, dirY);
}

class _Stroker {
  final RasterPath out;
  final double hw;
  final String cap;
  final String join;
  final double miterLimit;
  final double tolerance;
  final Float64List _circle;

  _Stroker(
      this.out, this.hw, this.cap, this.join, this.miterLimit, this.tolerance)
      : _circle = _unitCircle(hw, tolerance);

  /// Unit circle polygon for round caps/joins of [radius].
  ///
  /// The vertex count keeps the chord error below a third of [tolerance]
  /// (at least 16 vertices), and the polygon is scaled so that its area
  /// equals the circle's area.
  static Float64List _unitCircle(double radius, double tolerance) {
    int n = 16;
    final double tol = tolerance / 3;
    if (radius > tol) {
      final double step = 2 * math.acos(1 - tol / radius);
      if (step > 0) n = (2 * math.pi / step).ceil();
    }
    if (n < 16) n = 16;
    if (n > 512) n = 512;
    final double polygonArea = n / 2 * math.sin(2 * math.pi / n);
    final double scale = math.sqrt(math.pi / polygonArea);
    final Float64List result = Float64List(n * 2);
    for (int i = 0; i < n; i++) {
      final double a = 2 * math.pi * i / n;
      result[2 * i] = math.cos(a) * scale;
      result[2 * i + 1] = math.sin(a) * scale;
    }
    return result;
  }

  /// Adds a convex polygon, forcing a positive orientation.
  void convex(List<double> pts) {
    final int n = pts.length ~/ 2;
    if (n < 3) return;
    double area = 0;
    for (int i = 0; i < n; i++) {
      final int j = (i + 1) % n;
      area += pts[2 * i] * pts[2 * j + 1] - pts[2 * j] * pts[2 * i + 1];
    }
    if (area.abs() < 1e-12) return;
    if (area > 0) {
      out.moveTo(pts[0], pts[1]);
      for (int i = 1; i < n; i++) {
        out.lineTo(pts[2 * i], pts[2 * i + 1]);
      }
    } else {
      out.moveTo(pts[2 * n - 2], pts[2 * n - 1]);
      for (int i = n - 2; i >= 0; i--) {
        out.lineTo(pts[2 * i], pts[2 * i + 1]);
      }
    }
    out.close();
  }

  void circle(double cx, double cy) {
    final int n = _circle.length ~/ 2;
    out.moveTo(cx + _circle[0] * hw, cy + _circle[1] * hw);
    for (int i = 1; i < n; i++) {
      out.lineTo(cx + _circle[2 * i] * hw, cy + _circle[2 * i + 1] * hw);
    }
    out.close();
  }

  /// Strokes one polyline. [dirX]/[dirY] orient square caps of
  /// zero-length subpaths.
  void polyline(List<double> pts, bool closed,
      [double dirX = 1, double dirY = 0]) {
    final int n = pts.length ~/ 2;
    if (n == 0) return;
    if (n == 1) {
      if (cap == 'round') {
        circle(pts[0], pts[1]);
      } else if (cap == 'square') {
        final double nx = -dirY * hw;
        final double ny = dirX * hw;
        final double ux = dirX * hw;
        final double uy = dirY * hw;
        final double x = pts[0];
        final double y = pts[1];
        convex(<double>[
          x - ux + nx, y - uy + ny, x + ux + nx, y + uy + ny, //
          x + ux - nx, y + uy - ny, x - ux - nx, y - uy - ny,
        ]);
      }
      return;
    }
    final int segments = closed ? n : n - 1;
    for (int i = 0; i < segments; i++) {
      final int j = (i + 1) % n;
      segment(pts[2 * i], pts[2 * i + 1], pts[2 * j], pts[2 * j + 1]);
    }
    if (closed) {
      for (int i = 0; i < n; i++) {
        final int p = (i - 1 + n) % n;
        final int q = (i + 1) % n;
        joinAt(pts[2 * p], pts[2 * p + 1], pts[2 * i], pts[2 * i + 1],
            pts[2 * q], pts[2 * q + 1]);
      }
    } else {
      for (int i = 1; i < n - 1; i++) {
        joinAt(pts[2 * i - 2], pts[2 * i - 1], pts[2 * i], pts[2 * i + 1],
            pts[2 * i + 2], pts[2 * i + 3]);
      }
      capAt(pts[0], pts[1], pts[2], pts[3]);
      capAt(pts[2 * n - 2], pts[2 * n - 1], pts[2 * n - 4], pts[2 * n - 3]);
    }
  }

  void segment(double ax, double ay, double bx, double by) {
    final double dx = bx - ax;
    final double dy = by - ay;
    final double length = math.sqrt(dx * dx + dy * dy);
    if (length <= 0) return;
    final double nx = -dy / length * hw;
    final double ny = dx / length * hw;
    convex(<double>[
      ax + nx, ay + ny, bx + nx, by + ny, //
      bx - nx, by - ny, ax - nx, ay - ny,
    ]);
  }

  /// Cap at endpoint (px, py) whose neighbour is (qx, qy).
  void capAt(double px, double py, double qx, double qy) {
    if (cap == 'round') {
      circle(px, py);
      return;
    }
    if (cap != 'square') return;
    final double dx = px - qx;
    final double dy = py - qy;
    final double length = math.sqrt(dx * dx + dy * dy);
    if (length <= 0) return;
    final double ux = dx / length * hw;
    final double uy = dy / length * hw;
    final double nx = -uy;
    final double ny = ux;
    convex(<double>[
      px + nx, py + ny, px + ux + nx, py + uy + ny, //
      px + ux - nx, py + uy - ny, px - nx, py - ny,
    ]);
  }

  void joinAt(
      double ax, double ay, double vx, double vy, double bx, double by) {
    if (join == 'round') {
      circle(vx, vy);
      return;
    }
    double d0x = vx - ax;
    double d0y = vy - ay;
    double d1x = bx - vx;
    double d1y = by - vy;
    final double l0 = math.sqrt(d0x * d0x + d0y * d0y);
    final double l1 = math.sqrt(d1x * d1x + d1y * d1y);
    if (l0 <= 0 || l1 <= 0) return;
    d0x /= l0;
    d0y /= l0;
    d1x /= l1;
    d1y /= l1;
    final double cross = d0x * d1y - d0y * d1x;
    final double dot = d0x * d1x + d0y * d1y;
    if (cross.abs() < 1e-12 && dot > 0) return;
    final double sign = cross > 0 ? -1 : 1;
    final double o0x = -d0y * hw * sign;
    final double o0y = d0x * hw * sign;
    final double o1x = -d1y * hw * sign;
    final double o1y = d1x * hw * sign;
    if (join == 'miter' && dot > -1 + 1e-12) {
      final double ratio = 1 / math.sqrt((1 + dot) / 2);
      if (ratio <= miterLimit) {
        final double sx = o0x + o1x;
        final double sy = o0y + o1y;
        final double sl = math.sqrt(sx * sx + sy * sy);
        if (sl > 0) {
          final double mx = vx + sx / sl * hw * ratio;
          final double my = vy + sy / sl * hw * ratio;
          convex(<double>[
            vx, vy, vx + o0x, vy + o0y, mx, my, vx + o1x, vy + o1y, //
          ]);
          return;
        }
      }
    }
    convex(<double>[vx, vy, vx + o0x, vy + o0y, vx + o1x, vy + o1y]);
  }
}
