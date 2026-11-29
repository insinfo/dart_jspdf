/// Affine matrices, SVG `transform` attribute parsing and viewBox /
/// `preserveAspectRatio` mapping.
library;

import 'dart:math' as math;

/// Immutable 2D affine matrix `[a b c d e f]`.
///
/// Maps a point `(x, y)` to `(a*x + c*y + e, b*x + d*y + f)`, the same
/// convention used by SVG `matrix(...)` and the PDF `cm` operator.
class SvgMatrix {
  /// Matrix components.
  final double a, b, c, d, e, f;

  /// Creates a matrix from its six components.
  const SvgMatrix(this.a, this.b, this.c, this.d, this.e, this.f);

  /// The identity matrix.
  static const SvgMatrix identity = SvgMatrix(1, 0, 0, 1, 0, 0);

  /// A translation matrix.
  factory SvgMatrix.translation(double tx, double ty) =>
      SvgMatrix(1, 0, 0, 1, tx, ty);

  /// A scaling matrix.
  factory SvgMatrix.scaling(double sx, [double? sy]) =>
      SvgMatrix(sx, 0, 0, sy ?? sx, 0, 0);

  /// A rotation by [radians] (positive = clockwise in a y-down space).
  factory SvgMatrix.rotation(double radians) {
    final double cs = math.cos(radians);
    final double sn = math.sin(radians);
    return SvgMatrix(cs, sn, -sn, cs, 0, 0);
  }

  /// Whether this is (numerically) the identity matrix.
  bool get isIdentity =>
      (a - 1).abs() < 1e-12 &&
      b.abs() < 1e-12 &&
      c.abs() < 1e-12 &&
      (d - 1).abs() < 1e-12 &&
      e.abs() < 1e-12 &&
      f.abs() < 1e-12;

  /// Determinant of the linear part.
  double get determinant => a * d - b * c;

  /// Returns `this × other`: the result applies [other] first, then `this`.
  SvgMatrix multiply(SvgMatrix other) => SvgMatrix(
        a * other.a + c * other.b,
        b * other.a + d * other.b,
        a * other.c + c * other.d,
        b * other.c + d * other.d,
        a * other.e + c * other.f + e,
        b * other.e + d * other.f + f,
      );

  /// Inverse matrix, or `null` when singular.
  SvgMatrix? inverse() {
    final double det = determinant;
    if (det.abs() < 1e-15) return null;
    return SvgMatrix(
      d / det,
      -b / det,
      -c / det,
      a / det,
      (c * f - d * e) / det,
      (b * e - a * f) / det,
    );
  }

  /// Transforms the X coordinate of point `(x, y)`.
  double applyX(double x, double y) => a * x + c * y + e;

  /// Transforms the Y coordinate of point `(x, y)`.
  double applyY(double x, double y) => b * x + d * y + f;

  /// Approximate uniform scale factor (geometric mean of axis scales).
  double get meanScale => math.sqrt(determinant.abs());

  /// Components as a list `[a, b, c, d, e, f]`.
  List<double> toList() => <double>[a, b, c, d, e, f];

  @override
  bool operator ==(Object other) =>
      other is SvgMatrix &&
      other.a == a &&
      other.b == b &&
      other.c == c &&
      other.d == d &&
      other.e == e &&
      other.f == f;

  @override
  int get hashCode => Object.hash(a, b, c, d, e, f);

  @override
  String toString() => 'SvgMatrix($a, $b, $c, $d, $e, $f)';
}

/// Parses a list of numbers separated by whitespace and/or commas.
///
/// Accepts compact forms such as `1-2`, `.5.5` and `1e-3`. Parsing stops at
/// the first invalid character.
List<double> parseSvgNumberList(String input) {
  final List<double> values = <double>[];
  final _NumberScanner scanner = _NumberScanner(input);
  while (true) {
    scanner.skipSeparators();
    final double? value = scanner.readNumber();
    if (value == null) break;
    values.add(value);
  }
  return values;
}

/// Parses an SVG `transform` attribute (list of `matrix`, `translate`,
/// `scale`, `rotate`, `skewX` and `skewY` functions).
///
/// Unknown functions or malformed argument lists invalidate the whole
/// attribute, which then yields the identity matrix (as browsers do).
SvgMatrix parseSvgTransform(String? input) {
  if (input == null) return SvgMatrix.identity;
  final String source = input.trim();
  if (source.isEmpty || source == 'none') return SvgMatrix.identity;
  final RegExp fn = RegExp(r'([A-Za-z]+)\s*\(([^)]*)\)');
  SvgMatrix result = SvgMatrix.identity;
  int last = 0;
  for (final RegExpMatch m in fn.allMatches(source)) {
    final String between = source.substring(last, m.start);
    if (between.replaceAll(RegExp(r'[\s,]'), '').isNotEmpty) {
      return SvgMatrix.identity;
    }
    last = m.end;
    final String name = m.group(1)!;
    final List<double> v = parseSvgNumberList(m.group(2)!);
    SvgMatrix? step;
    switch (name) {
      case 'matrix':
        if (v.length == 6) step = SvgMatrix(v[0], v[1], v[2], v[3], v[4], v[5]);
        break;
      case 'translate':
        if (v.length == 1 || v.length == 2) {
          step = SvgMatrix.translation(v[0], v.length == 2 ? v[1] : 0);
        }
        break;
      case 'scale':
        if (v.length == 1 || v.length == 2) {
          step = SvgMatrix.scaling(v[0], v.length == 2 ? v[1] : v[0]);
        }
        break;
      case 'rotate':
        if (v.length == 1 || v.length == 3) {
          final SvgMatrix rotation = SvgMatrix.rotation(v[0] * math.pi / 180);
          if (v.length == 3) {
            step = SvgMatrix.translation(v[1], v[2])
                .multiply(rotation)
                .multiply(SvgMatrix.translation(-v[1], -v[2]));
          } else {
            step = rotation;
          }
        }
        break;
      case 'skewX':
        if (v.length == 1) {
          step = SvgMatrix(1, 0, math.tan(v[0] * math.pi / 180), 1, 0, 0);
        }
        break;
      case 'skewY':
        if (v.length == 1) {
          step = SvgMatrix(1, math.tan(v[0] * math.pi / 180), 0, 1, 0, 0);
        }
        break;
    }
    if (step == null) return SvgMatrix.identity;
    result = result.multiply(step);
  }
  if (source.substring(last).replaceAll(RegExp(r'[\s,]'), '').isNotEmpty) {
    return SvgMatrix.identity;
  }
  return result;
}

/// A parsed `viewBox` attribute.
class SvgViewBox {
  /// Minimum X.
  final double minX;

  /// Minimum Y.
  final double minY;

  /// Width (> 0).
  final double width;

  /// Height (> 0).
  final double height;

  /// Creates a viewBox.
  const SvgViewBox(this.minX, this.minY, this.width, this.height);

  /// Parses `"minX minY width height"`; returns `null` when invalid or when
  /// width/height are not positive.
  static SvgViewBox? parse(String? input) {
    if (input == null) return null;
    final List<double> v = parseSvgNumberList(input);
    if (v.length != 4 || v[2] <= 0 || v[3] <= 0) return null;
    return SvgViewBox(v[0], v[1], v[2], v[3]);
  }

  @override
  String toString() => 'SvgViewBox($minX, $minY, $width, $height)';
}

/// A parsed `preserveAspectRatio` attribute.
class SvgPreserveAspectRatio {
  /// Alignment keyword (`none`, `xMinYMin`, ..., `xMaxYMax`).
  final String align;

  /// `true` for `slice`, `false` for `meet`.
  final bool slice;

  /// Creates a value.
  const SvgPreserveAspectRatio({this.align = 'xMidYMid', this.slice = false});

  /// Parses the attribute (default `xMidYMid meet`).
  static SvgPreserveAspectRatio parse(String? input) {
    if (input == null) return const SvgPreserveAspectRatio();
    final List<String> parts = input
        .trim()
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty && p != 'defer')
        .toList();
    if (parts.isEmpty) return const SvgPreserveAspectRatio();
    const List<String> valid = <String>[
      'none',
      'xMinYMin',
      'xMidYMin',
      'xMaxYMin',
      'xMinYMid',
      'xMidYMid',
      'xMaxYMid',
      'xMinYMax',
      'xMidYMax',
      'xMaxYMax',
    ];
    final String align = valid.contains(parts[0]) ? parts[0] : 'xMidYMid';
    final bool slice = parts.length > 1 && parts[1] == 'slice';
    return SvgPreserveAspectRatio(align: align, slice: slice);
  }
}

/// Computes the matrix that maps [viewBox] into the viewport
/// `(x, y, width, height)` according to [aspect] (SVG 1.1 §7.8).
SvgMatrix computeSvgViewBoxTransform(
  SvgViewBox viewBox,
  double x,
  double y,
  double width,
  double height, [
  SvgPreserveAspectRatio aspect = const SvgPreserveAspectRatio(),
]) {
  double sx = width / viewBox.width;
  double sy = height / viewBox.height;
  if (aspect.align != 'none') {
    final double s = aspect.slice ? math.max(sx, sy) : math.min(sx, sy);
    sx = s;
    sy = s;
  }
  double tx = x - viewBox.minX * sx;
  double ty = y - viewBox.minY * sy;
  if (aspect.align != 'none') {
    final double extraX = width - viewBox.width * sx;
    final double extraY = height - viewBox.height * sy;
    if (aspect.align.contains('xMid')) tx += extraX / 2;
    if (aspect.align.contains('xMax')) tx += extraX;
    if (aspect.align.contains('YMid')) ty += extraY / 2;
    if (aspect.align.contains('YMax')) ty += extraY;
  }
  return SvgMatrix(sx, 0, 0, sy, tx, ty);
}

/// Sequential scanner for SVG numbers (shared by number lists and paths).
class _NumberScanner {
  final String _s;
  int pos = 0;

  _NumberScanner(this._s);

  void skipSeparators() {
    while (pos < _s.length) {
      final int c = _s.codeUnitAt(pos);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x2C) {
        pos++;
      } else {
        break;
      }
    }
  }

  double? readNumber() {
    final SvgScannedNumber? scanned = scanSvgNumber(_s, pos);
    if (scanned == null) return null;
    pos = scanned.end;
    return scanned.value;
  }
}

/// A number read by [scanSvgNumber] and the offset just past it.
typedef SvgScannedNumber = ({double value, int end});

/// Scans an SVG number starting at [start] in [s].
///
/// Returns `null` if no number starts there.
SvgScannedNumber? scanSvgNumber(String s, int start) {
  int i = start;
  final int n = s.length;
  if (i < n && (s.codeUnitAt(i) == 0x2B || s.codeUnitAt(i) == 0x2D)) i++;
  final int digitsStart = i;
  while (i < n && _isDigit(s.codeUnitAt(i))) {
    i++;
  }
  bool hasDigits = i > digitsStart;
  if (i < n && s.codeUnitAt(i) == 0x2E) {
    final int fracStart = i + 1;
    int j = fracStart;
    while (j < n && _isDigit(s.codeUnitAt(j))) {
      j++;
    }
    if (j > fracStart || hasDigits) {
      hasDigits = hasDigits || j > fracStart;
      i = j;
    }
  }
  if (!hasDigits) return null;
  if (i < n && (s.codeUnitAt(i) == 0x65 || s.codeUnitAt(i) == 0x45)) {
    int j = i + 1;
    if (j < n && (s.codeUnitAt(j) == 0x2B || s.codeUnitAt(j) == 0x2D)) j++;
    final int expStart = j;
    while (j < n && _isDigit(s.codeUnitAt(j))) {
      j++;
    }
    if (j > expStart) i = j;
  }
  final double? value = double.tryParse(s.substring(start, i));
  if (value == null) return null;
  return (value: value, end: i);
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
