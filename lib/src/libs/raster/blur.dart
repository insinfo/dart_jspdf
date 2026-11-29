/// Gaussian blur (W3C three-box approximation, exact kernel for small
/// sigmas).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'raster_image.dart';

/// Gaussian blur of an alpha mask (0..255) with independent x/y standard
/// deviations in pixels ([sigmaY] defaults to [sigmaX]).
///
/// Pixels outside the buffer are transparent, so the energy is preserved
/// as long as the buffer has a margin of about 3σ around the content.
/// Canvas `shadowBlur` maps to `sigma = shadowBlur / 2`; SVG
/// `stdDeviation` is sigma directly.
Uint8List gaussianBlurAlpha(
    Uint8List alpha, int width, int height, double sigmaX,
    [double? sigmaY]) {
  final Float32List data = Float32List(alpha.length);
  for (int i = 0; i < alpha.length; i++) {
    data[i] = alpha[i].toDouble();
  }
  gaussianBlurChannels(data, width, height, 1, sigmaX, sigmaY ?? sigmaX);
  final Uint8List out = Uint8List(alpha.length);
  for (int i = 0; i < out.length; i++) {
    final double v = data[i];
    out[i] = v <= 0 ? 0 : (v >= 255 ? 255 : (v + 0.5).floor());
  }
  return out;
}

/// Gaussian blur of an RGBA image (performed on premultiplied colors).
RasterImage gaussianBlurImage(RasterImage image, double sigmaX,
    [double? sigmaY]) {
  final Float32List data = image.toPremultiplied();
  gaussianBlurChannels(
      data, image.width, image.height, 4, sigmaX, sigmaY ?? sigmaX);
  return RasterImage.fromPremultiplied(image.width, image.height, data);
}

/// In-place Gaussian blur of interleaved float [data] with [channels]
/// values per pixel.
///
/// Uses the W3C filter-effects approximation (three successive box blurs
/// of size `d = floor(σ·3·√(2π)/4 + 0.5)`, offset for even `d`) when
/// σ ≥ 2, and an exact sampled Gaussian kernel below that.
void gaussianBlurChannels(Float32List data, int width, int height, int channels,
    double sigmaX, double sigmaY) {
  if (width <= 0 || height <= 0) return;
  if (sigmaX.isFinite && sigmaX > 0) {
    _blurAxis(data, width, height, channels, sigmaX, true);
  }
  if (sigmaY.isFinite && sigmaY > 0) {
    _blurAxis(data, width, height, channels, sigmaY, false);
  }
}

/// One 1-D convolution pass description.
class _Pass {
  final int left;
  final int right;
  const _Pass(this.left, this.right);
}

void _blurAxis(Float32List data, int width, int height, int channels,
    double sigma, bool horizontal) {
  final int length = horizontal ? width : height;
  final int lines = horizontal ? height : width;
  final int stride = horizontal ? channels : width * channels;
  final int lineStep = horizontal ? width * channels : channels;

  Float64List? kernel;
  final List<_Pass> boxes = <_Pass>[];
  if (sigma < 2) {
    final int radius = (sigma * 3).ceil();
    kernel = Float64List(radius * 2 + 1);
    double sum = 0;
    for (int k = -radius; k <= radius; k++) {
      final double w = math.exp(-(k * k) / (2 * sigma * sigma));
      kernel[k + radius] = w;
      sum += w;
    }
    for (int i = 0; i < kernel.length; i++) {
      kernel[i] /= sum;
    }
  } else {
    final int d = (sigma * 3 * math.sqrt(2 * math.pi) / 4 + 0.5).floor();
    if (d <= 1) return;
    if (d.isOdd) {
      final int r = (d - 1) ~/ 2;
      boxes
        ..add(_Pass(r, r))
        ..add(_Pass(r, r))
        ..add(_Pass(r, r));
    } else {
      final int h = d ~/ 2;
      boxes
        ..add(_Pass(h, h - 1))
        ..add(_Pass(h - 1, h))
        ..add(_Pass(h, h));
    }
  }

  Float64List a = Float64List(length);
  Float64List b = Float64List(length);
  for (int line = 0; line < lines; line++) {
    for (int ch = 0; ch < channels; ch++) {
      final int base = line * lineStep + ch;
      bool any = false;
      for (int i = 0, p = base; i < length; i++, p += stride) {
        final double v = data[p];
        a[i] = v;
        if (v != 0) any = true;
      }
      if (!any) continue;
      if (kernel != null) {
        _convolve(a, b, length, kernel);
        final Float64List t = a;
        a = b;
        b = t;
      } else {
        for (final _Pass pass in boxes) {
          _box(a, b, length, pass.left, pass.right);
          final Float64List t = a;
          a = b;
          b = t;
        }
      }
      for (int i = 0, p = base; i < length; i++, p += stride) {
        data[p] = a[i];
      }
    }
  }
}

void _box(Float64List src, Float64List dst, int n, int left, int right) {
  final double scale = 1 / (left + right + 1);
  double sum = 0;
  final int first = right < n - 1 ? right : n - 1;
  for (int j = 0; j <= first; j++) {
    sum += src[j];
  }
  for (int i = 0; i < n; i++) {
    dst[i] = sum * scale;
    final int add = i + right + 1;
    if (add < n) sum += src[add];
    final int remove = i - left;
    if (remove >= 0) sum -= src[remove];
  }
}

void _convolve(Float64List src, Float64List dst, int n, Float64List kernel) {
  final int radius = kernel.length ~/ 2;
  for (int i = 0; i < n; i++) {
    double sum = 0;
    final int from = i - radius < 0 ? radius - i : 0;
    final int to = i + radius >= n ? radius + (n - 1 - i) : kernel.length - 1;
    for (int k = from; k <= to; k++) {
      sum += src[i + k - radius] * kernel[k];
    }
    dst[i] = sum;
  }
}
