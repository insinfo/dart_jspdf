import 'dart:typed_data';

import 'webp_vp8l.dart';

/// Decodes the payload of a WebP `ALPH` chunk into a `width * height`
/// alpha plane.
///
/// Supports uncompressed (method 0) and VP8L-compressed (method 1) planes
/// and the horizontal, vertical and gradient prediction filters. The
/// optional "pre-processing" (level quantization) flag needs no work at
/// decode time.
///
/// Ported from the alpha part of libs/WebPDecoder.js of jsPDF (libwebp
/// `alpha_dec.c` / `filters.c`).
Uint8List decodeWebpAlpha(
  Uint8List data,
  int offset,
  int length,
  int width,
  int height,
) {
  if (length < 1) {
    throw const FormatException('WebP: empty ALPH chunk.');
  }
  final int header = data[offset];
  final int method = header & 3;
  final int filter = (header >> 2) & 3;
  final int preprocessing = (header >> 4) & 3;
  final int reserved = (header >> 6) & 3;
  if (method > 1 || preprocessing > 1 || reserved != 0) {
    throw const FormatException('WebP: invalid ALPH header.');
  }
  final int total = width * height;
  final Uint8List alpha = Uint8List(total);
  if (method == 0) {
    if (length - 1 < total) {
      throw const FormatException('WebP: truncated ALPH chunk.');
    }
    alpha.setRange(0, total, data, offset + 1);
  } else {
    final Vp8lDecoder dec = Vp8lDecoder(data, offset + 1, length - 1);
    final Uint32List argb = dec.decodeHeaderless(width, height);
    for (int i = 0; i < total; ++i) {
      alpha[i] = (argb[i] >> 8) & 0xff;
    }
  }
  if (filter != 0) _unfilter(alpha, width, height, filter);
  return alpha;
}

const int _kFilterHorizontal = 1;
const int _kFilterVertical = 2;

/// Reverses the alpha prediction filter in place, row by row.
void _unfilter(Uint8List a, int width, int height, int filter) {
  for (int y = 0; y < height; ++y) {
    final int row = y * width;
    final int prev = row - width; // previous (already unfiltered) row
    if (y == 0 || filter == _kFilterHorizontal) {
      // Horizontal: first pixel predicted from above (or 0 on row 0).
      int pred = y == 0 ? 0 : a[prev];
      for (int x = 0; x < width; ++x) {
        pred = (pred + a[row + x]) & 0xff;
        a[row + x] = pred;
      }
    } else if (filter == _kFilterVertical) {
      for (int x = 0; x < width; ++x) {
        a[row + x] = (a[prev + x] + a[row + x]) & 0xff;
      }
    } else {
      // Gradient.
      int top = a[prev];
      int topLeft = top;
      int left = top;
      for (int x = 0; x < width; ++x) {
        top = a[prev + x];
        int pred = left + top - topLeft;
        pred = pred < 0 ? 0 : (pred > 255 ? 255 : pred);
        left = (a[row + x] + pred) & 0xff;
        topLeft = top;
        a[row + x] = left;
      }
    }
  }
}
