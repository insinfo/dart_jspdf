part of 'context2d.dart';

// ============================================================================
// Geometry helpers for Context2D paths.
//
// Path elements are stored as maps in device ("canvas pixel") coordinates,
// i.e. after the current transformation has been applied:
//
// - `{'type': 'begin'}`
// - `{'type': 'mt', 'x', 'y'}`               moveTo
// - `{'type': 'lt', 'x', 'y'}`               lineTo
// - `{'type': 'bct', 'x1', 'y1', 'x2', 'y2', 'x', 'y'}` cubic bezier
// - `{'type': 'qct', 'x1', 'y1', 'x', 'y'}`  quadratic bezier
// - `{'type': 'arc', 'x', 'y', 'radius', 'startAngle', 'endAngle',
//    'counterclockwise'}` (legacy, only produced by external code)
// - `{'type': 'close'}`
// ============================================================================

/// A cubic bezier segment (start point excluded).
class _Cubic {
  final PdfPoint cp1;
  final PdfPoint cp2;
  final PdfPoint end;

  const _Cubic(this.cp1, this.cp2, this.end);
}

/// Normalizes the sweep of a canvas arc (HTML spec semantics).
double _arcSweep(double startAngle, double endAngle, bool counterclockwise) {
  const double twoPi = 2 * pi;
  if (!counterclockwise && endAngle - startAngle >= twoPi) return twoPi;
  if (counterclockwise && startAngle - endAngle >= twoPi) return -twoPi;
  if (!counterclockwise) {
    return (endAngle - startAngle) % twoPi;
  }
  final double sweep = (startAngle - endAngle) % twoPi;
  return -sweep;
}

/// Approximates an elliptical arc with cubic beziers (at most 90 degrees
/// per segment), returning the start point and the segments.
///
/// The ellipse is centered at ([cx], [cy]) with radii [rx]/[ry] and
/// [rotation]; points are mapped through [matrix] afterwards, which keeps the
/// approximation exact under any affine transformation.
({PdfPoint start, List<_Cubic> curves}) _ellipseArcCurves({
  required double cx,
  required double cy,
  required double rx,
  required double ry,
  required double rotation,
  required double startAngle,
  required double sweep,
  required PdfMatrix matrix,
}) {
  final PdfMatrix local = matrix.multiply(PdfMatrix(1, 0, 0, 1, cx, cy)
      .multiply(PdfMatrix(
          cos(rotation), sin(rotation), -sin(rotation), cos(rotation), 0, 0))
      .multiply(PdfMatrix(rx, 0, 0, ry, 0, 0)));
  PdfPoint unit(double angle) => PdfPoint(cos(angle), sin(angle));
  final PdfPoint start = local.applyToPoint(unit(startAngle));
  final List<_Cubic> curves = <_Cubic>[];
  if (sweep.abs() < 1e-12) {
    return (start: start, curves: curves);
  }
  final int segments = max(1, (sweep.abs() / (pi / 2) - 1e-9).ceil());
  final double delta = sweep / segments;
  final double k = 4 / 3 * tan(delta / 4);
  double angle = startAngle;
  for (int i = 0; i < segments; i++) {
    final double next = angle + delta;
    final PdfPoint cp1 =
        PdfPoint(cos(angle) - k * sin(angle), sin(angle) + k * cos(angle));
    final PdfPoint cp2 =
        PdfPoint(cos(next) + k * sin(next), sin(next) - k * cos(next));
    curves.add(_Cubic(
      local.applyToPoint(cp1),
      local.applyToPoint(cp2),
      local.applyToPoint(unit(next)),
    ));
    angle = next;
  }
  return (start: start, curves: curves);
}

/// Simple axis-aligned bounds accumulator.
class _Bounds {
  double minX = double.infinity;
  double minY = double.infinity;
  double maxX = double.negativeInfinity;
  double maxY = double.negativeInfinity;

  bool get isEmpty => minX > maxX;

  void add(double x, double y) {
    minX = min(minX, x);
    minY = min(minY, y);
    maxX = max(maxX, x);
    maxY = max(maxY, y);
  }

  void addPoint(PdfPoint p) => add(p.x, p.y);

  PdfRectangle toRectangle() => isEmpty
      ? PdfRectangle(0, 0, 0, 0)
      : PdfRectangle(minX, minY, maxX - minX, maxY - minY);
}

/// Exact bounding box of a quadratic bezier (ported concept of
/// `getQuadraticCurveBoundary`, computed analytically).
PdfRectangle _quadraticCurveBoundary(
    double sx, double sy, double cpx, double cpy, double ex, double ey) {
  final _Bounds bounds = _Bounds()
    ..add(sx, sy)
    ..add(ex, ey);
  double? extremum(double a, double b, double c) {
    final double denominator = a - 2 * b + c;
    if (denominator.abs() < 1e-12) return null;
    final double t = (a - b) / denominator;
    return t > 0 && t < 1 ? t : null;
  }

  double at(double a, double b, double c, double t) =>
      (1 - t) * (1 - t) * a + 2 * (1 - t) * t * b + t * t * c;

  final double? tx = extremum(sx, cpx, ex);
  if (tx != null) bounds.add(at(sx, cpx, ex, tx), at(sy, cpy, ey, tx));
  final double? ty = extremum(sy, cpy, ey);
  if (ty != null) bounds.add(at(sx, cpx, ex, ty), at(sy, cpy, ey, ty));
  return bounds.toRectangle();
}

/// Bounding box of a cubic bezier using De Casteljau sampling (port of
/// `getBezierCurveBoundary`, without the integer rounding of the JS).
PdfRectangle _bezierCurveBoundary(double ax, double ay, double bx, double by,
    double cx, double cy, double dx, double dy) {
  const int precision = 40;
  final _Bounds bounds = _Bounds();
  for (int i = 0; i <= precision; i++) {
    final double t = i / precision;
    final double mt = 1 - t;
    final double x = mt * mt * mt * ax +
        3 * mt * mt * t * bx +
        3 * mt * t * t * cx +
        t * t * t * dx;
    final double y = mt * mt * mt * ay +
        3 * mt * mt * t * by +
        3 * mt * t * t * cy +
        t * t * t * dy;
    bounds.add(x, y);
  }
  return bounds.toRectangle();
}

double _num(Map<String, dynamic> element, String key) =>
    (element[key] as num).toDouble();

PdfPoint _elementPoint(Map<String, dynamic> element) =>
    PdfPoint(_num(element, 'x'), _num(element, 'y'));

/// Expands the legacy `arc` element into cubic segments (device space).
({PdfPoint start, List<_Cubic> curves}) _legacyArcCurves(
    Map<String, dynamic> element) {
  final double startAngle = _num(element, 'startAngle');
  final double endAngle = _num(element, 'endAngle');
  final bool ccw = element['counterclockwise'] == true;
  final double radius = _num(element, 'radius');
  return _ellipseArcCurves(
    cx: _num(element, 'x'),
    cy: _num(element, 'y'),
    rx: radius,
    ry: radius,
    rotation: 0,
    startAngle: startAngle,
    sweep: _arcSweep(startAngle, endAngle, ccw),
    matrix: PdfMatrix(),
  );
}

/// Flattens a path into polylines (one per subpath) for hit testing.
List<({List<PdfPoint> points, bool closed})> _flattenPath(
    List<Map<String, dynamic>> path) {
  final List<({List<PdfPoint> points, bool closed})> result =
      <({List<PdfPoint> points, bool closed})>[];
  List<PdfPoint>? current;
  void startAt(PdfPoint p) {
    current = <PdfPoint>[p];
    result.add((points: current!, closed: false));
  }

  void cubicTo(PdfPoint p0, PdfPoint c1, PdfPoint c2, PdfPoint p3) {
    const int steps = 16;
    for (int i = 1; i <= steps; i++) {
      final double t = i / steps;
      final double mt = 1 - t;
      current!.add(PdfPoint(
        mt * mt * mt * p0.x +
            3 * mt * mt * t * c1.x +
            3 * mt * t * t * c2.x +
            t * t * t * p3.x,
        mt * mt * mt * p0.y +
            3 * mt * mt * t * c1.y +
            3 * mt * t * t * c2.y +
            t * t * t * p3.y,
      ));
    }
  }

  for (final Map<String, dynamic> element in path) {
    switch (element['type']) {
      case 'mt':
        startAt(_elementPoint(element));
        break;
      case 'lt':
        final PdfPoint p = _elementPoint(element);
        if (current == null) {
          startAt(p);
        } else {
          current!.add(p);
        }
        break;
      case 'qct':
        final PdfPoint control =
            PdfPoint(_num(element, 'x1'), _num(element, 'y1'));
        final PdfPoint end = _elementPoint(element);
        if (current == null) startAt(control);
        final PdfPoint start = current!.last;
        cubicTo(
          start,
          PdfPoint(start.x + (control.x - start.x) * 2 / 3,
              start.y + (control.y - start.y) * 2 / 3),
          PdfPoint(end.x + (control.x - end.x) * 2 / 3,
              end.y + (control.y - end.y) * 2 / 3),
          end,
        );
        break;
      case 'bct':
        final PdfPoint c1 = PdfPoint(_num(element, 'x1'), _num(element, 'y1'));
        if (current == null) startAt(c1);
        cubicTo(
          current!.last,
          c1,
          PdfPoint(_num(element, 'x2'), _num(element, 'y2')),
          _elementPoint(element),
        );
        break;
      case 'arc':
        final ({PdfPoint start, List<_Cubic> curves}) arc =
            _legacyArcCurves(element);
        if (current == null) {
          startAt(arc.start);
        } else {
          current!.add(arc.start);
        }
        for (final _Cubic c in arc.curves) {
          cubicTo(current!.last, c.cp1, c.cp2, c.end);
        }
        break;
      case 'close':
        if (current != null && result.isNotEmpty) {
          final List<PdfPoint> points = result.last.points;
          result[result.length - 1] = (points: points, closed: true);
          startAt(points.first);
        }
        break;
    }
  }
  return result;
}

/// Winding number / even-odd point-in-path test on a flattened path.
bool _pointInFlattenedPath(
  List<({List<PdfPoint> points, bool closed})> subpaths,
  double x,
  double y,
  String fillRule,
) {
  int winding = 0;
  int crossings = 0;
  for (final ({List<PdfPoint> points, bool closed}) subpath in subpaths) {
    final List<PdfPoint> pts = subpath.points;
    if (pts.length < 2) continue;
    for (int i = 0; i < pts.length; i++) {
      final PdfPoint a = pts[i];
      final PdfPoint b = pts[(i + 1) % pts.length];
      // Points exactly on an edge count as inside (canvas behaviour).
      if (_distanceToSegment(x, y, a, b) < 1e-9) return true;
      if ((a.y <= y && b.y > y) || (b.y <= y && a.y > y)) {
        final double t = (y - a.y) / (b.y - a.y);
        final double ix = a.x + t * (b.x - a.x);
        if (ix > x) {
          crossings++;
          winding += b.y > a.y ? 1 : -1;
        }
      }
    }
  }
  return fillRule == 'evenodd' ? crossings.isOdd : winding != 0;
}

/// Euclidean distance from (x, y) to the segment [a]-[b].
double _distanceToSegment(double x, double y, PdfPoint a, PdfPoint b) {
  final double dx = b.x - a.x;
  final double dy = b.y - a.y;
  final double lengthSquared = dx * dx + dy * dy;
  double t = 0;
  if (lengthSquared > 0) {
    t = (((x - a.x) * dx + (y - a.y) * dy) / lengthSquared).clamp(0.0, 1.0);
  }
  final double px = a.x + t * dx - x;
  final double py = a.y + t * dy - y;
  return sqrt(px * px + py * py);
}
