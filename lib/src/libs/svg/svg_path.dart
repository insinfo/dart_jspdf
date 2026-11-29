/// SVG path data parser and normalizer.
///
/// [parseSvgPathData] tokenizes the `d` attribute into raw segments (one
/// per command, implicit repetitions expanded). [normalizeSvgPath] converts
/// them to absolute `M`, `L`, `C` and `Z` segments only — quadratic curves
/// are elevated to cubics and elliptical arcs are approximated with cubic
/// Béziers (at most 90° per curve).
library;

import 'dart:math' as math;

import 'svg_transform.dart';

/// A single path segment: command letter and its numeric arguments.
///
/// After [normalizeSvgPath] the command is one of `M`, `L`, `C`, `Z` with
/// 2, 2, 6 and 0 arguments respectively.
class SvgPathSegment {
  /// Command letter (case indicates absolute/relative for raw segments).
  final String command;

  /// Numeric arguments.
  final List<double> values;

  /// Creates a segment.
  const SvgPathSegment(this.command, this.values);

  /// Returns this (normalized) segment with all points mapped by [m].
  SvgPathSegment transform(SvgMatrix m) {
    if (values.isEmpty) return this;
    final List<double> mapped = List<double>.filled(values.length, 0);
    for (int i = 0; i + 1 < values.length; i += 2) {
      mapped[i] = m.applyX(values[i], values[i + 1]);
      mapped[i + 1] = m.applyY(values[i], values[i + 1]);
    }
    return SvgPathSegment(command, mapped);
  }

  @override
  bool operator ==(Object other) {
    if (other is! SvgPathSegment ||
        other.command != command ||
        other.values.length != values.length) {
      return false;
    }
    for (int i = 0; i < values.length; i++) {
      if ((other.values[i] - values[i]).abs() > 1e-9) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(command, values.length);

  @override
  String toString() => '$command${values.join(',')}';
}

const Map<String, int> _argCounts = <String, int>{
  'M': 2,
  'L': 2,
  'H': 1,
  'V': 1,
  'C': 6,
  'S': 4,
  'Q': 4,
  'T': 2,
  'A': 7,
  'Z': 0,
};

/// Parses SVG path data into raw segments.
///
/// Implicit command repetition is expanded (`M 0 0 10 10` yields `M` then
/// `L`; `m` then `l`). Per the SVG error-handling rules, parsing stops at the
/// first error and the segments read so far are returned.
List<SvgPathSegment> parseSvgPathData(String? data) {
  final List<SvgPathSegment> segments = <SvgPathSegment>[];
  if (data == null) return segments;
  final String s = data;
  int i = 0;
  String? command;
  bool firstOfCommand = false;

  void skipWs() {
    while (i < s.length) {
      final int c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C) {
        i++;
      } else {
        break;
      }
    }
  }

  void skipSep() {
    skipWs();
    if (i < s.length && s.codeUnitAt(i) == 0x2C) {
      i++;
      skipWs();
    }
  }

  double? number() {
    final SvgScannedNumber? scanned = scanSvgNumber(s, i);
    if (scanned == null) return null;
    i = scanned.end;
    return scanned.value;
  }

  double? flag() {
    if (i >= s.length) return null;
    final int c = s.codeUnitAt(i);
    if (c == 0x30 || c == 0x31) {
      i++;
      return c == 0x31 ? 1 : 0;
    }
    return null;
  }

  while (true) {
    skipWs();
    if (i >= s.length) break;
    final String ch = s[i];
    final String upper = ch.toUpperCase();
    if (_argCounts.containsKey(upper)) {
      // Path data must begin with a moveto.
      if (segments.isEmpty && upper != 'M') break;
      command = ch;
      firstOfCommand = true;
      i++;
      if (upper == 'Z') {
        segments.add(SvgPathSegment(ch, const <double>[]));
        continue;
      }
    } else if (command == null || command.toUpperCase() == 'Z') {
      // Numbers without a command (or after Z) are an error.
      break;
    }
    final String cmd = command;
    final String cmdUpper = cmd.toUpperCase();
    final int count = _argCounts[cmdUpper]!;
    final List<double> args = <double>[];
    bool ok = true;
    for (int k = 0; k < count; k++) {
      skipSep();
      double? value;
      if (cmdUpper == 'A' && (k == 3 || k == 4)) {
        value = flag();
      } else {
        value = number();
      }
      if (value == null) {
        ok = false;
        break;
      }
      args.add(value);
    }
    if (!ok) break;
    String emitted = cmd;
    if (!firstOfCommand && cmdUpper == 'M') {
      emitted = cmd == 'M' ? 'L' : 'l';
    }
    segments.add(SvgPathSegment(emitted, args));
    firstOfCommand = false;
    skipSep();
  }
  return segments;
}

/// Converts raw segments into absolute `M`/`L`/`C`/`Z` segments.
///
/// A `Z` followed by a drawing command gets an explicit `M` inserted at the
/// subpath start so that PDF output stays well-formed.
List<SvgPathSegment> normalizeSvgPath(List<SvgPathSegment> raw) {
  final List<SvgPathSegment> out = <SvgPathSegment>[];
  double cx = 0, cy = 0; // current point
  double sx = 0, sy = 0; // subpath start
  double? lastCubicX, lastCubicY; // reflected control point source (C/S)
  double? lastQuadX, lastQuadY; // (Q/T)
  bool needMove = true;
  bool closed = false;

  void ensureMove() {
    if (needMove || closed) {
      out.add(SvgPathSegment('M', <double>[cx, cy]));
      needMove = false;
      closed = false;
    }
  }

  for (final SvgPathSegment seg in raw) {
    final String cmd = seg.command;
    final String up = cmd.toUpperCase();
    final bool rel = cmd != up;
    final List<double> v = seg.values;
    final double ox = rel ? cx : 0;
    final double oy = rel ? cy : 0;
    double? nextCubicX, nextCubicY, nextQuadX, nextQuadY;

    switch (up) {
      case 'M':
        cx = v[0] + ox;
        cy = v[1] + oy;
        sx = cx;
        sy = cy;
        out.add(SvgPathSegment('M', <double>[cx, cy]));
        needMove = false;
        closed = false;
        break;
      case 'L':
        ensureMove();
        cx = v[0] + ox;
        cy = v[1] + oy;
        out.add(SvgPathSegment('L', <double>[cx, cy]));
        break;
      case 'H':
        ensureMove();
        cx = v[0] + ox;
        out.add(SvgPathSegment('L', <double>[cx, cy]));
        break;
      case 'V':
        ensureMove();
        cy = v[0] + oy;
        out.add(SvgPathSegment('L', <double>[cx, cy]));
        break;
      case 'C':
        ensureMove();
        final double x1 = v[0] + ox, y1 = v[1] + oy;
        final double x2 = v[2] + ox, y2 = v[3] + oy;
        cx = v[4] + ox;
        cy = v[5] + oy;
        out.add(SvgPathSegment('C', <double>[x1, y1, x2, y2, cx, cy]));
        nextCubicX = x2;
        nextCubicY = y2;
        break;
      case 'S':
        ensureMove();
        final double x1 = lastCubicX == null ? cx : 2 * cx - lastCubicX;
        final double y1 = lastCubicY == null ? cy : 2 * cy - lastCubicY;
        final double x2 = v[0] + ox, y2 = v[1] + oy;
        cx = v[2] + ox;
        cy = v[3] + oy;
        out.add(SvgPathSegment('C', <double>[x1, y1, x2, y2, cx, cy]));
        nextCubicX = x2;
        nextCubicY = y2;
        break;
      case 'Q':
        ensureMove();
        final double qx = v[0] + ox, qy = v[1] + oy;
        final double ex = v[2] + ox, ey = v[3] + oy;
        out.add(_quadToCubic(cx, cy, qx, qy, ex, ey));
        cx = ex;
        cy = ey;
        nextQuadX = qx;
        nextQuadY = qy;
        break;
      case 'T':
        ensureMove();
        final double qx = lastQuadX == null ? cx : 2 * cx - lastQuadX;
        final double qy = lastQuadY == null ? cy : 2 * cy - lastQuadY;
        final double ex = v[0] + ox, ey = v[1] + oy;
        out.add(_quadToCubic(cx, cy, qx, qy, ex, ey));
        cx = ex;
        cy = ey;
        nextQuadX = qx;
        nextQuadY = qy;
        break;
      case 'A':
        ensureMove();
        final double ex = v[5] + ox, ey = v[6] + oy;
        final List<List<double>> curves = svgArcToCubics(
          cx,
          cy,
          v[0],
          v[1],
          v[2],
          v[3] != 0,
          v[4] != 0,
          ex,
          ey,
        );
        for (final List<double> curve in curves) {
          out.add(SvgPathSegment(curve.length == 2 ? 'L' : 'C', curve));
        }
        cx = ex;
        cy = ey;
        break;
      case 'Z':
        if (!needMove && !closed) {
          out.add(const SvgPathSegment('Z', <double>[]));
        }
        cx = sx;
        cy = sy;
        closed = true;
        break;
    }
    lastCubicX = nextCubicX;
    lastCubicY = nextCubicY;
    lastQuadX = nextQuadX;
    lastQuadY = nextQuadY;
  }
  return out;
}

/// Parses and normalizes path data in one step.
List<SvgPathSegment> parseAndNormalizeSvgPath(String? data) =>
    normalizeSvgPath(parseSvgPathData(data));

SvgPathSegment _quadToCubic(
    double x0, double y0, double qx, double qy, double x, double y) {
  return SvgPathSegment('C', <double>[
    x0 + 2 / 3 * (qx - x0),
    y0 + 2 / 3 * (qy - y0),
    x + 2 / 3 * (qx - x),
    y + 2 / 3 * (qy - y),
    x,
    y,
  ]);
}

/// Converts an SVG elliptical arc (endpoint parameterization) to cubic
/// Bézier curves following SVG 1.1 implementation notes F.6.5 / F.6.6.
///
/// Returns a list of `[x1, y1, x2, y2, x, y]` curves, an empty list when
/// the endpoints coincide, or a single `[x, y]` line when a radius is zero.
List<List<double>> svgArcToCubics(
  double x1,
  double y1,
  double rx,
  double ry,
  double xAxisRotationDegrees,
  bool largeArc,
  bool sweep,
  double x2,
  double y2,
) {
  if (x1 == x2 && y1 == y2) return <List<double>>[];
  rx = rx.abs();
  ry = ry.abs();
  if (rx == 0 || ry == 0) {
    return <List<double>>[
      <double>[x2, y2]
    ];
  }
  final double phi = xAxisRotationDegrees * math.pi / 180;
  final double cosPhi = math.cos(phi);
  final double sinPhi = math.sin(phi);

  final double dx2 = (x1 - x2) / 2;
  final double dy2 = (y1 - y2) / 2;
  final double x1p = cosPhi * dx2 + sinPhi * dy2;
  final double y1p = -sinPhi * dx2 + cosPhi * dy2;

  final double lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
  if (lambda > 1) {
    final double sqrtLambda = math.sqrt(lambda);
    rx *= sqrtLambda;
    ry *= sqrtLambda;
  }

  final double rx2 = rx * rx;
  final double ry2 = ry * ry;
  double numerator = rx2 * ry2 - rx2 * y1p * y1p - ry2 * x1p * x1p;
  if (numerator < 0) numerator = 0;
  final double denominator = rx2 * y1p * y1p + ry2 * x1p * x1p;
  double coef = denominator == 0 ? 0 : math.sqrt(numerator / denominator);
  if (largeArc == sweep) coef = -coef;
  final double cxp = coef * (rx * y1p / ry);
  final double cyp = coef * -(ry * x1p / rx);

  final double cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) / 2;
  final double cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) / 2;

  double angle(double ux, double uy, double vx, double vy) {
    final double dot = ux * vx + uy * vy;
    final double len = math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy));
    double a = math.acos((dot / len).clamp(-1.0, 1.0));
    if (ux * vy - uy * vx < 0) a = -a;
    return a;
  }

  final double ux = (x1p - cxp) / rx;
  final double uy = (y1p - cyp) / ry;
  final double vx = (-x1p - cxp) / rx;
  final double vy = (-y1p - cyp) / ry;
  final double theta1 = angle(1, 0, ux, uy);
  double delta = angle(ux, uy, vx, vy);
  if (!sweep && delta > 0) delta -= 2 * math.pi;
  if (sweep && delta < 0) delta += 2 * math.pi;

  final int count = math.max(1, (delta.abs() / (math.pi / 2) - 1e-9).ceil());
  final double step = delta / count;
  final double k = 4 / 3 * math.tan(step / 4);
  final List<List<double>> curves = <List<double>>[];
  double t = theta1;
  for (int n = 0; n < count; n++) {
    final double t2 = t + step;
    final double cosT1 = math.cos(t), sinT1 = math.sin(t);
    final double cosT2 = math.cos(t2), sinT2 = math.sin(t2);
    // Points on the unit circle, then scaled/rotated/translated.
    final double p1x = cosT1 - k * sinT1, p1y = sinT1 + k * cosT1;
    final double p2x = cosT2 + k * sinT2, p2y = sinT2 - k * cosT2;
    double mapX(double ex, double ey) =>
        cx + rx * ex * cosPhi - ry * ey * sinPhi;
    double mapY(double ex, double ey) =>
        cy + rx * ex * sinPhi + ry * ey * cosPhi;
    final bool last = n == count - 1;
    curves.add(<double>[
      mapX(p1x, p1y),
      mapY(p1x, p1y),
      mapX(p2x, p2y),
      mapY(p2x, p2y),
      last ? x2 : mapX(cosT2, sinT2),
      last ? y2 : mapY(cosT2, sinT2),
    ]);
    t = t2;
  }
  return curves;
}

/// Axis-aligned bounding box `[minX, minY, maxX, maxY]` of normalized
/// segments (exact for cubic curves), or `null` when there are no points.
List<double>? svgPathBounds(List<SvgPathSegment> segments) {
  double minX = double.infinity, minY = double.infinity;
  double maxX = -double.infinity, maxY = -double.infinity;
  double cx = 0, cy = 0;
  bool any = false;
  void include(double x, double y) {
    any = true;
    if (x < minX) minX = x;
    if (y < minY) minY = y;
    if (x > maxX) maxX = x;
    if (y > maxY) maxY = y;
  }

  for (final SvgPathSegment seg in segments) {
    final List<double> v = seg.values;
    switch (seg.command) {
      case 'M':
      case 'L':
        include(v[0], v[1]);
        cx = v[0];
        cy = v[1];
        break;
      case 'C':
        include(v[4], v[5]);
        for (final double t in _cubicExtremaT(cx, v[0], v[2], v[4])) {
          include(_cubicAt(cx, v[0], v[2], v[4], t),
              _cubicAt(cy, v[1], v[3], v[5], t));
        }
        for (final double t in _cubicExtremaT(cy, v[1], v[3], v[5])) {
          include(_cubicAt(cx, v[0], v[2], v[4], t),
              _cubicAt(cy, v[1], v[3], v[5], t));
        }
        cx = v[4];
        cy = v[5];
        break;
    }
  }
  if (!any) return null;
  return <double>[minX, minY, maxX, maxY];
}

double _cubicAt(double p0, double p1, double p2, double p3, double t) {
  final double mt = 1 - t;
  return mt * mt * mt * p0 +
      3 * mt * mt * t * p1 +
      3 * mt * t * t * p2 +
      t * t * t * p3;
}

List<double> _cubicExtremaT(double p0, double p1, double p2, double p3) {
  // Derivative: a t^2 + b t + c.
  final double a = -p0 + 3 * p1 - 3 * p2 + p3;
  final double b = 2 * (p0 - 2 * p1 + p2);
  final double c = p1 - p0;
  final List<double> roots = <double>[];
  if (a.abs() < 1e-12) {
    if (b.abs() > 1e-12) roots.add(-c / b);
  } else {
    final double disc = b * b - 4 * a * c;
    if (disc >= 0) {
      final double sq = math.sqrt(disc);
      roots.add((-b + sq) / (2 * a));
      roots.add((-b - sq) / (2 * a));
    }
  }
  return roots.where((double t) => t > 0 && t < 1).toList();
}
