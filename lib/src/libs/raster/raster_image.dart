/// RGBA image buffers for the software rasterizer.
library;

import 'dart:typed_data';

/// RGBA (non-premultiplied, 8-bit) image buffer, row-major, 4 bytes per
/// pixel.
///
/// Filters that need premultiplied math convert with [toPremultiplied] and
/// [RasterImage.fromPremultiplied] (floats 0..1).
class RasterImage {
  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Pixel bytes `[r, g, b, a, r, g, b, a, ...]`.
  final Uint8List rgba;

  /// Creates a fully transparent image.
  RasterImage(int width, int height)
      : width = width < 0 ? 0 : width,
        height = height < 0 ? 0 : height,
        rgba =
            Uint8List((width < 0 ? 0 : width) * (height < 0 ? 0 : height) * 4);

  /// Wraps existing RGBA bytes (must hold `width * height * 4` bytes).
  RasterImage.fromRgba(this.width, this.height, this.rgba) {
    if (rgba.length != width * height * 4) {
      throw ArgumentError.value(rgba.length, 'rgba',
          'Expected ${width * height * 4} bytes for ${width}x$height');
    }
  }

  /// Builds an image from premultiplied float RGBA (0..1, 4 per pixel).
  factory RasterImage.fromPremultiplied(
      int width, int height, Float32List data) {
    final RasterImage image = RasterImage(width, height);
    final Uint8List out = image.rgba;
    for (int i = 0; i < out.length; i += 4) {
      final double a = data[i + 3];
      if (a <= 0) continue;
      final double alpha = a >= 1 ? 1 : a;
      out[i] = _byte(data[i] / alpha);
      out[i + 1] = _byte(data[i + 1] / alpha);
      out[i + 2] = _byte(data[i + 2] / alpha);
      out[i + 3] = _byte(alpha);
    }
    return image;
  }

  /// Number of pixels.
  int get pixelCount => width * height;

  /// Deep copy.
  RasterImage clone() =>
      RasterImage.fromRgba(width, height, Uint8List.fromList(rgba));

  /// Premultiplied float RGBA (0..1, 4 per pixel).
  Float32List toPremultiplied() {
    final Float32List out = Float32List(rgba.length);
    const double inv = 1 / 255;
    for (int i = 0; i < rgba.length; i += 4) {
      final int a8 = rgba[i + 3];
      if (a8 == 0) continue;
      final double a = a8 * inv;
      out[i] = rgba[i] * inv * a;
      out[i + 1] = rgba[i + 1] * inv * a;
      out[i + 2] = rgba[i + 2] * inv * a;
      out[i + 3] = a;
    }
    return out;
  }

  /// Alpha channel (one byte per pixel).
  Uint8List alphaChannel() {
    final Uint8List out = Uint8List(pixelCount);
    for (int i = 0, j = 3; i < out.length; i++, j += 4) {
      out[i] = rgba[j];
    }
    return out;
  }

  /// Whether every pixel is fully transparent.
  bool get isTransparent {
    for (int j = 3; j < rgba.length; j += 4) {
      if (rgba[j] != 0) return false;
    }
    return true;
  }

  /// Bounds `(left, top, right, bottom)` (exclusive right/bottom) of the
  /// non-transparent pixels, or null when the image is empty.
  ({int left, int top, int right, int bottom})? opaqueBounds() {
    int left = width;
    int top = height;
    int right = -1;
    int bottom = -1;
    for (int y = 0; y < height; y++) {
      final int row = y * width * 4;
      for (int x = 0; x < width; x++) {
        if (rgba[row + x * 4 + 3] != 0) {
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          bottom = y;
        }
      }
    }
    if (right < 0) return null;
    return (left: left, top: top, right: right + 1, bottom: bottom + 1);
  }

  static int _byte(double v) {
    if (!(v > 0)) return 0;
    if (v >= 1) return 255;
    return (v * 255 + 0.5).floor();
  }
}

/// Fills [mask] (coverage 0..255) with a solid color → RasterImage.
///
/// Every pixel gets the color (r, g, b) — even fully transparent ones, so
/// that resampling viewers never bleed black into the edges — and the
/// alpha `mask * alpha` (alpha 0..1).
RasterImage colorizeMask(
    Uint8List mask, int width, int height, int r, int g, int b, double alpha) {
  final RasterImage image = RasterImage(width, height);
  final Uint8List out = image.rgba;
  final int cr = r.clamp(0, 255);
  final int cg = g.clamp(0, 255);
  final int cb = b.clamp(0, 255);
  final double a = alpha.isNaN ? 0 : alpha.clamp(0.0, 1.0);
  final int n = width * height;
  for (int i = 0, j = 0; i < n; i++, j += 4) {
    out[j] = cr;
    out[j + 1] = cg;
    out[j + 2] = cb;
    final int m = mask[i];
    out[j + 3] = m == 0 ? 0 : (m * a + 0.5).floor();
  }
  return image;
}
