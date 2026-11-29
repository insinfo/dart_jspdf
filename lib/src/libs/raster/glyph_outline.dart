/// TrueType (`glyf`) outline decoding into [RasterPath]s.
library;

import 'raster_path.dart';

/// Reads glyph outlines from a TrueType `glyf` table.
///
/// The reader is decoupled from any font class: it receives the raw font
/// bytes, the absolute offset of the `glyf` table and a locator returning
/// the `(offset, length)` of a glyph inside that table (from `loca`).
/// Outlines are returned in font units (y up), cached per glyph id.
class TrueTypeOutlineReader {
  /// Raw font file bytes.
  final List<int> data;

  /// Absolute offset of the `glyf` table in [data].
  final int glyfOffset;

  /// Returns `(offset, length)` of glyph [glyphId] relative to the table.
  final ({int offset, int length}) Function(int glyphId) locate;

  final Map<int, RasterPath> _cache = <int, RasterPath>{};

  /// Creates a reader.
  TrueTypeOutlineReader({
    required this.data,
    required this.glyfOffset,
    required this.locate,
  });

  int _u8(int p) => p < data.length ? data[p] & 0xff : 0;
  int _u16(int p) => (_u8(p) << 8) | _u8(p + 1);
  int _i16(int p) {
    final int v = _u16(p);
    return v >= 0x8000 ? v - 0x10000 : v;
  }

  /// Outline of [glyphId] in font units (y up); empty for blank glyphs
  /// (spaces) or unreadable data.
  RasterPath outline(int glyphId) => _outline(glyphId, 0);

  RasterPath _outline(int glyphId, int depth) {
    final RasterPath? cached = _cache[glyphId];
    if (cached != null) return cached;
    RasterPath path = RasterPath();
    try {
      path = _decode(glyphId, depth);
    } on Object {
      path = RasterPath();
    }
    _cache[glyphId] = path;
    return path;
  }

  RasterPath _decode(int glyphId, int depth) {
    final RasterPath path = RasterPath();
    final ({int offset, int length}) loc = locate(glyphId);
    if (loc.length <= 10) return path;
    final int start = glyfOffset + loc.offset;
    if (start < 0 || start + 10 > data.length) return path;
    final int contours = _i16(start);
    if (contours >= 0) {
      _simple(path, start, contours);
    } else if (depth < 8) {
      _compound(path, start, depth);
    }
    return path;
  }

  void _simple(RasterPath path, int start, int contourCount) {
    if (contourCount == 0) return;
    int p = start + 10;
    final List<int> endPts = <int>[];
    for (int i = 0; i < contourCount; i++) {
      endPts.add(_u16(p));
      p += 2;
    }
    final int pointCount = endPts.last + 1;
    final int instructionLength = _u16(p);
    p += 2 + instructionLength;
    final List<int> flags = <int>[];
    while (flags.length < pointCount) {
      final int flag = _u8(p++);
      flags.add(flag);
      if ((flag & 0x08) != 0) {
        int repeat = _u8(p++);
        while (repeat-- > 0 && flags.length < pointCount) {
          flags.add(flag);
        }
      }
    }
    final List<int> xs = List<int>.filled(pointCount, 0);
    final List<int> ys = List<int>.filled(pointCount, 0);
    int value = 0;
    for (int i = 0; i < pointCount; i++) {
      final int flag = flags[i];
      if ((flag & 0x02) != 0) {
        final int dx = _u8(p++);
        value += (flag & 0x10) != 0 ? dx : -dx;
      } else if ((flag & 0x10) == 0) {
        value += _i16(p);
        p += 2;
      }
      xs[i] = value;
    }
    value = 0;
    for (int i = 0; i < pointCount; i++) {
      final int flag = flags[i];
      if ((flag & 0x04) != 0) {
        final int dy = _u8(p++);
        value += (flag & 0x20) != 0 ? dy : -dy;
      } else if ((flag & 0x20) == 0) {
        value += _i16(p);
        p += 2;
      }
      ys[i] = value;
    }
    int first = 0;
    for (final int end in endPts) {
      _contour(path, xs, ys, flags, first, end);
      first = end + 1;
    }
  }

  /// Emits one contour, converting implied on-curve points.
  void _contour(RasterPath path, List<int> xs, List<int> ys, List<int> flags,
      int first, int last) {
    final int n = last - first + 1;
    if (n <= 0) return;
    bool on(int i) => (flags[first + (i % n)] & 0x01) != 0;
    double x(int i) => xs[first + (i % n)].toDouble();
    double y(int i) => ys[first + (i % n)].toDouble();

    // Find a starting on-curve point (or the midpoint of two off points).
    int startIndex = -1;
    for (int i = 0; i < n; i++) {
      if (on(i)) {
        startIndex = i;
        break;
      }
    }
    double sx;
    double sy;
    if (startIndex < 0) {
      sx = (x(0) + x(1)) / 2;
      sy = (y(0) + y(1)) / 2;
      startIndex = 0;
      path.moveTo(sx, sy);
      // All points are off-curve: every point is a control point.
      for (int k = 1; k <= n; k++) {
        final int i = k % n;
        final int j = (k + 1) % n;
        path.quadTo(x(i), y(i), (x(i) + x(j)) / 2, (y(i) + y(j)) / 2);
      }
      path.close();
      return;
    }
    sx = x(startIndex);
    sy = y(startIndex);
    path.moveTo(sx, sy);
    double? cx;
    double? cy;
    for (int k = 1; k <= n; k++) {
      final int i = startIndex + k;
      final double px = x(i);
      final double py = y(i);
      if (on(i)) {
        if (cx != null) {
          path.quadTo(cx, cy!, px, py);
          cx = null;
          cy = null;
        } else {
          path.lineTo(px, py);
        }
      } else {
        if (cx != null) {
          final double mx = (cx + px) / 2;
          final double my = (cy! + py) / 2;
          path.quadTo(cx, cy, mx, my);
        }
        cx = px;
        cy = py;
      }
    }
    if (cx != null) path.quadTo(cx, cy!, sx, sy);
    path.close();
  }

  void _compound(RasterPath path, int start, int depth) {
    int p = start + 10;
    while (true) {
      final int flags = _u16(p);
      final int glyphIndex = _u16(p + 2);
      p += 4;
      double dx;
      double dy;
      if ((flags & 0x0001) != 0) {
        dx = _i16(p).toDouble();
        dy = _i16(p + 2).toDouble();
        p += 4;
      } else {
        final int bx = _u8(p);
        final int by = _u8(p + 1);
        dx = (bx >= 0x80 ? bx - 0x100 : bx).toDouble();
        dy = (by >= 0x80 ? by - 0x100 : by).toDouble();
        p += 2;
      }
      if ((flags & 0x0002) == 0) {
        // Point-matching arguments are not supported: no offset.
        dx = 0;
        dy = 0;
      }
      double a = 1;
      double b = 0;
      double c = 0;
      double d = 1;
      if ((flags & 0x0008) != 0) {
        a = d = _i16(p) / 16384;
        p += 2;
      } else if ((flags & 0x0040) != 0) {
        a = _i16(p) / 16384;
        d = _i16(p + 2) / 16384;
        p += 4;
      } else if ((flags & 0x0080) != 0) {
        a = _i16(p) / 16384;
        b = _i16(p + 2) / 16384;
        c = _i16(p + 4) / 16384;
        d = _i16(p + 6) / 16384;
        p += 8;
      }
      final RasterPath component = _outline(glyphIndex, depth + 1);
      // x' = a·x + c·y + dx, y' = b·x + d·y + dy.
      path.addPath(component, a, b, c, d, dx, dy);
      if ((flags & 0x0020) == 0) break;
      if (p >= data.length) break;
    }
  }
}
