/// Antialiased scanline rasterizer (nonzero / evenodd).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'raster_path.dart';

/// Vertical sub-samples per pixel row; horizontal coverage is exact.
const int _subSamples = 16;

/// Antialiased coverage mask (0..255, row-major, `width * height` bytes) of
/// [path] filled with the nonzero rule (or evenodd when [evenOdd]).
///
/// Every subpath is implicitly closed. Coverage is computed with 16
/// sub-scanlines per pixel row and exact horizontal span coverage, so
/// axis-aligned edges on pixel boundaries are crisp and the total coverage
/// equals the shape area within ~1/16 pixel per edge pixel.
Uint8List rasterizeFill(RasterPath path, int width, int height,
    {bool evenOdd = false}) {
  final Uint8List out = Uint8List(width > 0 && height > 0 ? width * height : 0);
  if (out.isEmpty) return out;
  final Float32List coverage = rasterizeFillCoverage(
      path.flatten(0.05), width, height,
      evenOdd: evenOdd);
  for (int i = 0; i < out.length; i++) {
    final double c = coverage[i];
    out[i] = c <= 0 ? 0 : (c >= 1 ? 255 : (c * 255 + 0.5).floor());
  }
  return out;
}

/// Floating point coverage (0..1) of already flattened [polylines].
Float32List rasterizeFillCoverage(
    List<RasterPolyline> polylines, int width, int height,
    {bool evenOdd = false}) {
  final Float32List out =
      Float32List(width > 0 && height > 0 ? width * height : 0);
  if (out.isEmpty) return out;
  final _EdgeList edges = _EdgeList.fromPolylines(polylines);
  if (edges.count == 0) return out;

  final int count = edges.count;
  final Float64List ex = edges.x0;
  final Float64List ey0 = edges.y0;
  final Float64List ey1 = edges.y1;
  final Float64List slope = edges.slope;
  final Int8List dir = edges.dir;
  final Int32List order = edges.sortedByTop();

  final Int32List active = Int32List(count);
  final Float64List activeX = Float64List(count);
  int activeCount = 0;
  int next = 0;

  final Float32List direct = Float32List(width + 2);
  final Float32List delta = Float32List(width + 2);
  const double inv = 1 / _subSamples;
  final double w = width.toDouble();

  void span(double xa, double xb) {
    if (xa < 0) xa = 0;
    if (xb > w) xb = w;
    if (xb <= xa) return;
    final int ia = xa.floor();
    final int ib = xb.floor();
    if (ia == ib) {
      direct[ia] += xb - xa;
      return;
    }
    direct[ia] += ia + 1 - xa;
    direct[ib] += xb - ib;
    delta[ia + 1] += 1;
    delta[ib] -= 1;
  }

  final int firstRow = math.max(0, edges.minY.floor());
  final int lastRow = math.min(height, edges.maxY.ceil());
  for (int row = firstRow; row < lastRow; row++) {
    bool touched = false;
    for (int s = 0; s < _subSamples; s++) {
      final double y = row + (s + 0.5) * inv;
      while (next < count && ey0[order[next]] <= y) {
        final int e = order[next++];
        if (ey1[e] > y) active[activeCount++] = e;
      }
      // Drop finished edges and update the crossings.
      int kept = 0;
      for (int i = 0; i < activeCount; i++) {
        final int e = active[i];
        if (ey1[e] > y) {
          active[kept] = e;
          activeX[kept] = ex[e] + (y - ey0[e]) * slope[e];
          kept++;
        }
      }
      activeCount = kept;
      if (activeCount < 2) continue;
      // Insertion sort (the order barely changes between sub-scanlines).
      for (int i = 1; i < activeCount; i++) {
        final double xv = activeX[i];
        final int ev = active[i];
        int j = i - 1;
        while (j >= 0 && activeX[j] > xv) {
          activeX[j + 1] = activeX[j];
          active[j + 1] = active[j];
          j--;
        }
        activeX[j + 1] = xv;
        active[j + 1] = ev;
      }
      int winding = 0;
      double spanStart = 0;
      for (int i = 0; i < activeCount; i++) {
        final bool wasInside = evenOdd ? winding.isOdd : winding != 0;
        winding += dir[active[i]];
        final bool inside = evenOdd ? winding.isOdd : winding != 0;
        if (!wasInside && inside) {
          spanStart = activeX[i];
        } else if (wasInside && !inside) {
          span(spanStart, activeX[i]);
          touched = true;
        }
      }
    }
    if (!touched) continue;
    double running = 0;
    final int base = row * width;
    for (int x = 0; x < width; x++) {
      running += delta[x];
      final double c = (direct[x] + running) * inv;
      out[base + x] = c > 1 ? 1 : c;
      direct[x] = 0;
      delta[x] = 0;
    }
    direct[width] = 0;
    delta[width] = 0;
    direct[width + 1] = 0;
    delta[width + 1] = 0;
  }
  return out;
}

/// Non-horizontal edges of a set of closed polygons, oriented top → bottom.
class _EdgeList {
  final Float64List x0;
  final Float64List y0;
  final Float64List y1;
  final Float64List slope;
  final Int8List dir;
  final int count;
  final double minY;
  final double maxY;

  _EdgeList(this.x0, this.y0, this.y1, this.slope, this.dir, this.count,
      this.minY, this.maxY);

  factory _EdgeList.fromPolylines(List<RasterPolyline> polylines) {
    final List<double> xs = <double>[];
    final List<double> tops = <double>[];
    final List<double> bottoms = <double>[];
    final List<double> slopes = <double>[];
    final List<int> dirs = <int>[];
    double minY = double.infinity;
    double maxY = double.negativeInfinity;

    void add(double ax, double ay, double bx, double by) {
      if (ay == by ||
          !ay.isFinite ||
          !by.isFinite ||
          !ax.isFinite ||
          !bx.isFinite) {
        return;
      }
      int d = 1;
      if (ay > by) {
        final double tx = ax;
        final double ty = ay;
        ax = bx;
        ay = by;
        bx = tx;
        by = ty;
        d = -1;
      }
      xs.add(ax);
      tops.add(ay);
      bottoms.add(by);
      slopes.add((bx - ax) / (by - ay));
      dirs.add(d);
      if (ay < minY) minY = ay;
      if (by > maxY) maxY = by;
    }

    for (final RasterPolyline poly in polylines) {
      final Float64List p = poly.points;
      final int n = p.length ~/ 2;
      if (n < 2) continue;
      for (int i = 0; i < n - 1; i++) {
        add(p[2 * i], p[2 * i + 1], p[2 * i + 2], p[2 * i + 3]);
      }
      add(p[2 * n - 2], p[2 * n - 1], p[0], p[1]);
    }
    return _EdgeList(
      Float64List.fromList(xs),
      Float64List.fromList(tops),
      Float64List.fromList(bottoms),
      Float64List.fromList(slopes),
      Int8List.fromList(dirs),
      xs.length,
      minY,
      maxY,
    );
  }

  Int32List sortedByTop() {
    final List<int> indices = List<int>.generate(count, (int i) => i);
    indices.sort((int a, int b) => y0[a].compareTo(y0[b]));
    return Int32List.fromList(indices);
  }
}
