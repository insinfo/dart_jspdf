/// Image filter primitives (building blocks for SVG filter effects).
///
/// Unless noted otherwise, operations follow the SVG/Filter Effects 1
/// definitions: compositing, blending and morphology work on premultiplied
/// colors, color matrices and component transfers on non-premultiplied
/// colors.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'raster_image.dart';

int _byte(double v) {
  if (!(v > 0)) return 0;
  if (v >= 1) return 255;
  return (v * 255 + 0.5).floor();
}

void _checkSameSize(RasterImage a, RasterImage b) {
  if (a.width != b.width || a.height != b.height) {
    throw ArgumentError('Images must have the same size '
        '(${a.width}x${a.height} vs ${b.width}x${b.height})');
  }
}

// ---------------------------------------------------------------------------
// Offset / flood / merge
// ---------------------------------------------------------------------------

/// Shifts [image] by (dx, dy) pixels (feOffset); uncovered pixels become
/// transparent. Fractional offsets are bilinearly resampled.
RasterImage offsetImage(RasterImage image, double dx, double dy) {
  final int w = image.width;
  final int h = image.height;
  final RasterImage result = RasterImage(w, h);
  if (!dx.isFinite || !dy.isFinite) return result;
  final int ix = dx.floor();
  final int iy = dy.floor();
  final double fx = dx - ix;
  final double fy = dy - iy;
  final Uint8List src = image.rgba;
  final Uint8List out = result.rgba;
  if (fx == 0 && fy == 0) {
    for (int y = 0; y < h; y++) {
      final int sy = y - iy;
      if (sy < 0 || sy >= h) continue;
      for (int x = 0; x < w; x++) {
        final int sx = x - ix;
        if (sx < 0 || sx >= w) continue;
        final int s = (sy * w + sx) * 4;
        final int d = (y * w + x) * 4;
        out[d] = src[s];
        out[d + 1] = src[s + 1];
        out[d + 2] = src[s + 2];
        out[d + 3] = src[s + 3];
      }
    }
    return result;
  }
  final Float32List p = image.toPremultiplied();
  final Float32List o = Float32List(p.length);
  // Destination (x, y) samples the source at (x - dx, y - dy).
  final double w00 = (1 - fx) * (1 - fy);
  final double w10 = fx * (1 - fy);
  final double w01 = (1 - fx) * fy;
  final double w11 = fx * fy;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int d = (y * w + x) * 4;
      // Source pixels contributing: (x - ix - 1 .. x - ix, y - iy - 1 ..).
      final int sx1 = x - ix;
      final int sx0 = sx1 - 1;
      final int sy1 = y - iy;
      final int sy0 = sy1 - 1;
      for (int c = 0; c < 4; c++) {
        double v = 0;
        if (sy1 >= 0 && sy1 < h) {
          if (sx1 >= 0 && sx1 < w) v += p[(sy1 * w + sx1) * 4 + c] * w00;
          if (sx0 >= 0 && sx0 < w) v += p[(sy1 * w + sx0) * 4 + c] * w10;
        }
        if (sy0 >= 0 && sy0 < h) {
          if (sx1 >= 0 && sx1 < w) v += p[(sy0 * w + sx1) * 4 + c] * w01;
          if (sx0 >= 0 && sx0 < w) v += p[(sy0 * w + sx0) * 4 + c] * w11;
        }
        o[d + c] = v;
      }
    }
  }
  return RasterImage.fromPremultiplied(w, h, o);
}

/// Solid color image (feFlood); [alpha] is 0..1.
RasterImage floodImage(
    int width, int height, int r, int g, int b, double alpha) {
  final RasterImage image = RasterImage(width, height);
  final Uint8List out = image.rgba;
  final int a = _byte(alpha.isNaN ? 0 : alpha);
  for (int i = 0; i < out.length; i += 4) {
    out[i] = r.clamp(0, 255);
    out[i + 1] = g.clamp(0, 255);
    out[i + 2] = b.clamp(0, 255);
    out[i + 3] = a;
  }
  return image;
}

/// Stacks [layers] with source-over, first layer at the bottom (feMerge).
RasterImage mergeImages(List<RasterImage> layers, int width, int height) {
  Float32List acc = Float32List(width * height * 4);
  for (final RasterImage layer in layers) {
    if (layer.width != width || layer.height != height) {
      throw ArgumentError('merge layer has size '
          '${layer.width}x${layer.height}, expected ${width}x$height');
    }
    final Float32List s = layer.toPremultiplied();
    for (int i = 0; i < acc.length; i += 4) {
      final double inv = 1 - s[i + 3];
      acc[i] = s[i] + acc[i] * inv;
      acc[i + 1] = s[i + 1] + acc[i + 1] * inv;
      acc[i + 2] = s[i + 2] + acc[i + 2] * inv;
      acc[i + 3] = s[i + 3] + acc[i + 3] * inv;
    }
  }
  return RasterImage.fromPremultiplied(width, height, acc);
}

/// Image whose color is black and whose alpha is [image]'s alpha
/// (SVG `SourceAlpha`).
RasterImage alphaOnly(RasterImage image) {
  final RasterImage result = RasterImage(image.width, image.height);
  for (int i = 3; i < image.rgba.length; i += 4) {
    result.rgba[i] = image.rgba[i];
  }
  return result;
}

/// Multiplies the alpha of [image] by [mask] (0..255 per pixel).
RasterImage applyMask(RasterImage image, Uint8List mask) {
  final RasterImage result = image.clone();
  final Uint8List out = result.rgba;
  for (int i = 0, j = 3; i < mask.length && j < out.length; i++, j += 4) {
    out[j] = (out[j] * mask[i] / 255 + 0.5).floor();
  }
  return result;
}

// ---------------------------------------------------------------------------
// Color matrix
// ---------------------------------------------------------------------------

/// Applies a 4x5 color matrix (feColorMatrix `matrix`, row-major, 20
/// values) to non-premultiplied colors in 0..1; the fifth column is the
/// offset (also in 0..1).
RasterImage colorMatrix(RasterImage image, List<double> matrix) {
  if (matrix.length != 20) {
    throw ArgumentError.value(matrix.length, 'matrix', 'Expected 20 values');
  }
  final Float64List m = Float64List.fromList(matrix);
  final RasterImage result = RasterImage(image.width, image.height);
  final Uint8List src = image.rgba;
  final Uint8List out = result.rgba;
  const double inv = 1 / 255;
  for (int i = 0; i < src.length; i += 4) {
    final double r = src[i] * inv;
    final double g = src[i + 1] * inv;
    final double b = src[i + 2] * inv;
    final double a = src[i + 3] * inv;
    out[i] = _byte(m[0] * r + m[1] * g + m[2] * b + m[3] * a + m[4]);
    out[i + 1] = _byte(m[5] * r + m[6] * g + m[7] * b + m[8] * a + m[9]);
    out[i + 2] = _byte(m[10] * r + m[11] * g + m[12] * b + m[13] * a + m[14]);
    out[i + 3] = _byte(m[15] * r + m[16] * g + m[17] * b + m[18] * a + m[19]);
  }
  return result;
}

/// feColorMatrix `saturate` matrix ([s] 0..1, 1 = identity).
List<double> saturateMatrix(double s) => <double>[
      0.213 + 0.787 * s, 0.715 - 0.715 * s, 0.072 - 0.072 * s, 0, 0, //
      0.213 - 0.213 * s, 0.715 + 0.285 * s, 0.072 - 0.072 * s, 0, 0,
      0.213 - 0.213 * s, 0.715 - 0.715 * s, 0.072 + 0.928 * s, 0, 0,
      0, 0, 0, 1, 0,
    ];

/// feColorMatrix `hueRotate` matrix ([degrees]).
List<double> hueRotateMatrix(double degrees) {
  final double rad = degrees * math.pi / 180;
  final double c = math.cos(rad);
  final double s = math.sin(rad);
  return <double>[
    0.213 + c * 0.787 - s * 0.213,
    0.715 - c * 0.715 - s * 0.715,
    0.072 - c * 0.072 + s * 0.928,
    0,
    0,
    0.213 - c * 0.213 + s * 0.143,
    0.715 + c * 0.285 + s * 0.140,
    0.072 - c * 0.072 - s * 0.283,
    0,
    0,
    0.213 - c * 0.213 - s * 0.787,
    0.715 - c * 0.715 + s * 0.715,
    0.072 + c * 0.928 + s * 0.072,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
}

/// feColorMatrix `luminanceToAlpha` matrix.
List<double> luminanceToAlphaMatrix() => <double>[
      0, 0, 0, 0, 0, //
      0, 0, 0, 0, 0,
      0, 0, 0, 0, 0,
      0.2125, 0.7154, 0.0721, 0, 0,
    ];

// ---------------------------------------------------------------------------
// Component transfer
// ---------------------------------------------------------------------------

/// One feComponentTransfer function (`feFuncR/G/B/A`).
class TransferFunction {
  /// `identity`, `table`, `discrete`, `linear` or `gamma`.
  final String type;

  /// Values for `table`/`discrete`.
  final List<double> tableValues;

  /// `linear` slope.
  final double slope;

  /// `linear` intercept.
  final double intercept;

  /// `gamma` amplitude.
  final double amplitude;

  /// `gamma` exponent.
  final double exponent;

  /// `gamma` offset.
  final double offset;

  /// Creates a transfer function (defaults follow the SVG attributes).
  const TransferFunction({
    this.type = 'identity',
    this.tableValues = const <double>[],
    this.slope = 1,
    this.intercept = 0,
    this.amplitude = 1,
    this.exponent = 1,
    this.offset = 0,
  });

  /// Identity function.
  static const TransferFunction identity = TransferFunction();

  /// Applies the function to [c] (0..1), result clamped to 0..1.
  double apply(double c) {
    double v;
    switch (type) {
      case 'table':
        final int n = tableValues.length - 1;
        if (n < 0) return c;
        if (n == 0) {
          v = tableValues[0];
          break;
        }
        final double pos = c * n;
        int k = pos.floor();
        if (k >= n) k = n - 1;
        if (k < 0) k = 0;
        v = tableValues[k] + (pos - k) * (tableValues[k + 1] - tableValues[k]);
        break;
      case 'discrete':
        final int n = tableValues.length;
        if (n == 0) return c;
        int k = (c * n).floor();
        if (k >= n) k = n - 1;
        if (k < 0) k = 0;
        v = tableValues[k];
        break;
      case 'linear':
        v = slope * c + intercept;
        break;
      case 'gamma':
        v = amplitude * math.pow(c, exponent).toDouble() + offset;
        break;
      default:
        return c;
    }
    if (v.isNaN) return 0;
    return v < 0 ? 0 : (v > 1 ? 1 : v);
  }

  Uint8List _lookupTable() {
    final Uint8List lut = Uint8List(256);
    for (int i = 0; i < 256; i++) {
      lut[i] = _byte(apply(i / 255));
    }
    return lut;
  }
}

/// feComponentTransfer on non-premultiplied channels.
RasterImage componentTransfer(RasterImage image,
    {TransferFunction r = TransferFunction.identity,
    TransferFunction g = TransferFunction.identity,
    TransferFunction b = TransferFunction.identity,
    TransferFunction a = TransferFunction.identity}) {
  final List<Uint8List> luts = <Uint8List>[
    r._lookupTable(),
    g._lookupTable(),
    b._lookupTable(),
    a._lookupTable(),
  ];
  final RasterImage result = RasterImage(image.width, image.height);
  final Uint8List src = image.rgba;
  final Uint8List out = result.rgba;
  for (int i = 0; i < src.length; i += 4) {
    out[i] = luts[0][src[i]];
    out[i + 1] = luts[1][src[i + 1]];
    out[i + 2] = luts[2][src[i + 2]];
    out[i + 3] = luts[3][src[i + 3]];
  }
  return result;
}

// ---------------------------------------------------------------------------
// Compositing / blending
// ---------------------------------------------------------------------------

/// Porter-Duff composite (feComposite) of [source] (`in`) over/with
/// [destination] (`in2`).
///
/// [operator] is `over`, `in`, `out`, `atop`, `xor`, `lighter` or
/// `arithmetic` (result = k1·S·D + k2·S + k3·D + k4 on premultiplied
/// values, clamped).
RasterImage compositeImages(
    RasterImage source, RasterImage destination, String operator,
    {double k1 = 0, double k2 = 0, double k3 = 0, double k4 = 0}) {
  _checkSameSize(source, destination);
  final Float32List s = source.toPremultiplied();
  final Float32List d = destination.toPremultiplied();
  final Float32List o = Float32List(s.length);
  for (int i = 0; i < s.length; i += 4) {
    final double sa = s[i + 3];
    final double da = d[i + 3];
    double fs;
    double fd;
    switch (operator) {
      case 'in':
        fs = da;
        fd = 0;
        break;
      case 'out':
        fs = 1 - da;
        fd = 0;
        break;
      case 'atop':
        fs = da;
        fd = 1 - sa;
        break;
      case 'xor':
        fs = 1 - da;
        fd = 1 - sa;
        break;
      case 'lighter':
        fs = 1;
        fd = 1;
        break;
      case 'arithmetic':
        double alpha = k1 * sa * da + k2 * sa + k3 * da + k4;
        alpha = alpha < 0 ? 0 : (alpha > 1 ? 1 : alpha);
        for (int c = 0; c < 3; c++) {
          double v =
              k1 * s[i + c] * d[i + c] + k2 * s[i + c] + k3 * d[i + c] + k4;
          v = v < 0 ? 0 : (v > alpha ? alpha : v);
          o[i + c] = v;
        }
        o[i + 3] = alpha;
        continue;
      default: // over
        fs = 1;
        fd = 1 - sa;
    }
    for (int c = 0; c < 4; c++) {
      final double v = s[i + c] * fs + d[i + c] * fd;
      o[i + c] = v > 1 ? 1 : v;
    }
  }
  return RasterImage.fromPremultiplied(source.width, source.height, o);
}

/// Separable blend modes supported by [blendImages].
const Set<String> rasterBlendModes = <String>{
  'normal',
  'multiply',
  'screen',
  'overlay',
  'darken',
  'lighten',
  'color-dodge',
  'color-burn',
  'hard-light',
  'soft-light',
  'difference',
  'exclusion',
};

/// Blends [source] (`in`) onto [backdrop] (`in2`) (feBlend / CSS
/// compositing): `co = cs·(1−αb) + cb·(1−αs) + αs·αb·B(Cb, Cs)`,
/// `αo = αs + αb − αs·αb`.
RasterImage blendImages(RasterImage source, RasterImage backdrop,
    [String mode = 'normal']) {
  _checkSameSize(source, backdrop);
  final double Function(double cb, double cs) blend = _blendFunction(mode);
  final Float32List s = source.toPremultiplied();
  final Float32List b = backdrop.toPremultiplied();
  final Float32List o = Float32List(s.length);
  for (int i = 0; i < s.length; i += 4) {
    final double sa = s[i + 3];
    final double ba = b[i + 3];
    final double both = sa * ba;
    for (int c = 0; c < 3; c++) {
      final double cs = s[i + c];
      final double cb = b[i + c];
      double mixed = 0;
      if (both > 0) mixed = both * blend(cb / ba, cs / sa);
      final double v = cs * (1 - ba) + cb * (1 - sa) + mixed;
      o[i + c] = v < 0 ? 0 : (v > 1 ? 1 : v);
    }
    o[i + 3] = sa + ba - both;
  }
  return RasterImage.fromPremultiplied(source.width, source.height, o);
}

double Function(double cb, double cs) _blendFunction(String mode) {
  double hardLight(double cb, double cs) =>
      cs <= 0.5 ? cb * 2 * cs : _screen(cb, 2 * cs - 1);
  switch (mode) {
    case 'multiply':
      return (double cb, double cs) => cb * cs;
    case 'screen':
      return _screen;
    case 'overlay':
      return (double cb, double cs) => hardLight(cs, cb);
    case 'darken':
      return (double cb, double cs) => math.min(cb, cs);
    case 'lighten':
      return (double cb, double cs) => math.max(cb, cs);
    case 'color-dodge':
      return (double cb, double cs) {
        if (cb <= 0) return 0;
        if (cs >= 1) return 1;
        return math.min(1, cb / (1 - cs));
      };
    case 'color-burn':
      return (double cb, double cs) {
        if (cb >= 1) return 1;
        if (cs <= 0) return 0;
        return 1 - math.min(1, (1 - cb) / cs);
      };
    case 'hard-light':
      return hardLight;
    case 'soft-light':
      return (double cb, double cs) {
        if (cs <= 0.5) return cb - (1 - 2 * cs) * cb * (1 - cb);
        final double d =
            cb <= 0.25 ? ((16 * cb - 12) * cb + 4) * cb : math.sqrt(cb);
        return cb + (2 * cs - 1) * (d - cb);
      };
    case 'difference':
      return (double cb, double cs) => (cb - cs).abs();
    case 'exclusion':
      return (double cb, double cs) => cb + cs - 2 * cb * cs;
    default:
      return (double cb, double cs) => cs;
  }
}

double _screen(double cb, double cs) => cb + cs - cb * cs;

// ---------------------------------------------------------------------------
// Morphology
// ---------------------------------------------------------------------------

/// feMorphology: per-channel minimum (erode) or maximum (dilate) over a
/// `(2·rx+1) × (2·ry+1)` window, on premultiplied colors.
///
/// The window is clipped to the image. When both radii are ≤ 0 the input
/// is returned unchanged (copied); a single non-positive radius means no
/// extent along that axis.
RasterImage morphology(RasterImage image, double radiusX, double radiusY,
    {required bool dilate}) {
  final int rx = radiusX.isFinite && radiusX > 0 ? radiusX.floor() : 0;
  final int ry = radiusY.isFinite && radiusY > 0 ? radiusY.floor() : 0;
  if (rx == 0 && ry == 0) return image.clone();
  final int w = image.width;
  final int h = image.height;
  final Float32List p = image.toPremultiplied();
  final Float32List tmp = Float32List(p.length);
  // Horizontal pass.
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int x0 = x - rx < 0 ? 0 : x - rx;
      final int x1 = x + rx >= w ? w - 1 : x + rx;
      for (int c = 0; c < 4; c++) {
        double v = p[(y * w + x0) * 4 + c];
        for (int k = x0 + 1; k <= x1; k++) {
          final double s = p[(y * w + k) * 4 + c];
          if (dilate ? s > v : s < v) v = s;
        }
        tmp[(y * w + x) * 4 + c] = v;
      }
    }
  }
  final Float32List out = Float32List(p.length);
  for (int y = 0; y < h; y++) {
    final int y0 = y - ry < 0 ? 0 : y - ry;
    final int y1 = y + ry >= h ? h - 1 : y + ry;
    for (int x = 0; x < w; x++) {
      for (int c = 0; c < 4; c++) {
        double v = tmp[(y0 * w + x) * 4 + c];
        for (int k = y0 + 1; k <= y1; k++) {
          final double s = tmp[(k * w + x) * 4 + c];
          if (dilate ? s > v : s < v) v = s;
        }
        out[(y * w + x) * 4 + c] = v;
      }
    }
  }
  return RasterImage.fromPremultiplied(w, h, out);
}
