part of 'svg2pdf.dart';

/// A path segment (svg2pdf.js utils/path.ts).
abstract class PathSegment {}

/// `M x y`.
class MoveTo implements PathSegment {
  /// End point.
  double x, y;

  /// Creates the segment.
  MoveTo(this.x, this.y);
}

/// `L x y`.
class LineTo implements PathSegment {
  /// End point.
  double x, y;

  /// Creates the segment.
  LineTo(this.x, this.y);
}

/// `C x1 y1 x2 y2 x y`.
class CurveTo implements PathSegment {
  /// Control points and end point.
  double x1, y1, x2, y2, x, y;

  /// Creates the segment.
  CurveTo(this.x1, this.y1, this.x2, this.y2, this.x, this.y);
}

/// `Z`.
class Close implements PathSegment {}

/// A path made of absolute move/line/curve/close segments.
class SvgPath {
  /// The segments.
  final List<PathSegment> segments = <PathSegment>[];

  /// Appends a move.
  SvgPath moveTo(double x, double y) {
    segments.add(MoveTo(x, y));
    return this;
  }

  /// Appends a line.
  SvgPath lineTo(double x, double y) {
    segments.add(LineTo(x, y));
    return this;
  }

  /// Appends a cubic Bézier curve.
  SvgPath curveTo(
      double x1, double y1, double x2, double y2, double x, double y) {
    segments.add(CurveTo(x1, y1, x2, y2, x, y));
    return this;
  }

  /// Closes the current subpath.
  SvgPath close() {
    segments.add(Close());
    return this;
  }

  /// Transforms the path in place.
  void transform(PdfMatrix matrix) {
    for (final PathSegment seg in segments) {
      if (seg is MoveTo) {
        final List<double> p = multVecMatrix(<double>[seg.x, seg.y], matrix);
        seg
          ..x = p[0]
          ..y = p[1];
      } else if (seg is LineTo) {
        final List<double> p = multVecMatrix(<double>[seg.x, seg.y], matrix);
        seg
          ..x = p[0]
          ..y = p[1];
      } else if (seg is CurveTo) {
        final List<double> p = multVecMatrix(<double>[seg.x, seg.y], matrix);
        final List<double> p1 = multVecMatrix(<double>[seg.x1, seg.y1], matrix);
        final List<double> p2 = multVecMatrix(<double>[seg.x2, seg.y2], matrix);
        seg
          ..x = p[0]
          ..y = p[1]
          ..x1 = p1[0]
          ..y1 = p1[1]
          ..x2 = p2[0]
          ..y2 = p2[1];
      }
    }
  }

  /// Deep copy.
  SvgPath copy() {
    final SvgPath result = SvgPath();
    for (final PathSegment s in segments) {
      if (s is MoveTo) {
        result.moveTo(s.x, s.y);
      } else if (s is LineTo) {
        result.lineTo(s.x, s.y);
      } else if (s is CurveTo) {
        result.curveTo(s.x1, s.y1, s.x2, s.y2, s.x, s.y);
      } else {
        result.close();
      }
    }
    return result;
  }

  /// Emits the path construction operators.
  void draw(Context context) {
    final JsPdf p = context.pdf;
    for (final PathSegment s in segments) {
      if (s is MoveTo) {
        p.moveTo(s.x, s.y);
      } else if (s is LineTo) {
        p.lineTo(s.x, s.y);
      } else if (s is CurveTo) {
        p.curveTo(s.x1, s.y1, s.x2, s.y2, s.x, s.y);
      } else {
        p.close();
      }
    }
  }

  /// Builds a path from SVG path data the way svg2pdf.js does with
  /// `svgpath(d).unshort().unarc().abs()` (quadratic curves become cubic
  /// ones, `H`/`V` become lines). Parsing stops at the first error, keeping
  /// the segments read so far (browser behavior).
  static SvgPath fromPathData(String? d) {
    final SvgPath path = SvgPath();
    final List<SvgPathSegment> raw = parseSvgPathData(d ?? '');
    double cx = 0, cy = 0; // current point
    double sx = 0, sy = 0; // subpath start
    // Control points used for S/T reflection (svgpath `unshort`).
    double? lastCubicX, lastCubicY, lastQuadX, lastQuadY;
    for (int index = 0; index < raw.length; index++) {
      final SvgPathSegment seg = raw[index];
      final String cmd = seg.command;
      final String up = cmd.toUpperCase();
      // svgpath treats a leading relative moveto as absolute.
      final bool rel = cmd != up && !(index == 0 && up == 'M');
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
          path.moveTo(cx, cy);
          break;
        case 'L':
          cx = v[0] + ox;
          cy = v[1] + oy;
          path.lineTo(cx, cy);
          break;
        case 'H':
          cx = v[0] + ox;
          path.lineTo(cx, cy);
          break;
        case 'V':
          cy = v[0] + oy;
          path.lineTo(cx, cy);
          break;
        case 'C':
          final double x1 = v[0] + ox, y1 = v[1] + oy;
          final double x2 = v[2] + ox, y2 = v[3] + oy;
          cx = v[4] + ox;
          cy = v[5] + oy;
          path.curveTo(x1, y1, x2, y2, cx, cy);
          nextCubicX = x2;
          nextCubicY = y2;
          break;
        case 'S':
          final double x1 = lastCubicX == null ? cx : 2 * cx - lastCubicX;
          final double y1 = lastCubicY == null ? cy : 2 * cy - lastCubicY;
          final double x2 = v[0] + ox, y2 = v[1] + oy;
          cx = v[2] + ox;
          cy = v[3] + oy;
          path.curveTo(x1, y1, x2, y2, cx, cy);
          nextCubicX = x2;
          nextCubicY = y2;
          break;
        case 'Q':
        case 'T':
          final double qx, qy, ex, ey;
          if (up == 'Q') {
            qx = v[0] + ox;
            qy = v[1] + oy;
            ex = v[2] + ox;
            ey = v[3] + oy;
          } else {
            qx = lastQuadX == null ? cx : 2 * cx - lastQuadX;
            qy = lastQuadY == null ? cy : 2 * cy - lastQuadY;
            ex = v[0] + ox;
            ey = v[1] + oy;
          }
          final List<double> p2 = toCubic(<double>[cx, cy], <double>[qx, qy]);
          final List<double> p3 = toCubic(<double>[ex, ey], <double>[qx, qy]);
          path.curveTo(p2[0], p2[1], p3[0], p3[1], ex, ey);
          cx = ex;
          cy = ey;
          nextQuadX = qx;
          nextQuadY = qy;
          break;
        case 'A':
          final double ex = v[5] + ox, ey = v[6] + oy;
          final List<List<double>> curves = svgArcToCubics(
              cx, cy, v[0], v[1], v[2], v[3] != 0, v[4] != 0, ex, ey);
          for (final List<double> c in curves) {
            if (c.length == 2) {
              path.lineTo(c[0], c[1]);
            } else {
              path.curveTo(c[0], c[1], c[2], c[3], c[4], c[5]);
            }
          }
          cx = ex;
          cy = ey;
          break;
        case 'Z':
          path.close();
          cx = sx;
          cy = sy;
          break;
      }
      lastCubicX = nextCubicX;
      lastCubicY = nextCubicY;
      lastQuadX = nextQuadX;
      lastQuadY = nextQuadY;
    }
    return path;
  }
}
