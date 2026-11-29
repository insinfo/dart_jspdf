import 'dart:typed_data';

import 'webp_vp8.dart';

/// YUV 4:2:0 to RGBA conversion with libwebp's "fancy" upsampling.
///
/// Chroma is upsampled with the same bilinear (9-3-3-1) filter that libwebp
/// uses by default, and colors are converted with libwebp's 14-bit fixed
/// point BT.601 formulas, so the output matches `dwebp` bit for bit.
///
/// Writes `frame.width * frame.height` RGBA pixels into a new [Uint8List]
/// with alpha set to 255.
Uint8List vp8FrameToRgba(Vp8Frame frame) {
  final int width = frame.width;
  final int height = frame.height;
  final Uint8List out = Uint8List(width * height * 4);
  final int rowBytes = width * 4;
  final int ys = frame.yStride;
  final int uvs = frame.uvStride;

  // First row: chroma row 0 mirrored.
  _upsampleLinePair(frame, 0, -1, 0, 0, out, 0, -1, width);
  // Pairs of rows (2k - 1, 2k) between chroma rows k - 1 and k.
  int k = 1;
  for (; 2 * k < height; ++k) {
    _upsampleLinePair(frame, (2 * k - 1) * ys, 2 * k * ys, (k - 1) * uvs,
        k * uvs, out, (2 * k - 1) * rowBytes, 2 * k * rowBytes, width);
  }
  // Last row of an even-height picture.
  if ((height & 1) == 0) {
    final int uvRow = (height ~/ 2 - 1) * uvs;
    _upsampleLinePair(frame, (height - 1) * ys, -1, uvRow, uvRow, out,
        (height - 1) * rowBytes, -1, width);
  }
  return out;
}

/// libwebp `UPSAMPLE_FUNC`: converts one or two luma rows using the chroma
/// rows at [topUv] and [curUv]. A negative [bottomY] means "top row only".
void _upsampleLinePair(
  Vp8Frame f,
  int topY,
  int bottomY,
  int topUv,
  int curUv,
  Uint8List dst,
  int topDst,
  int bottomDst,
  int len,
) {
  final Uint8List yp = f.y;
  final Uint8List up = f.u;
  final Uint8List vp = f.v;
  final int lastPixelPair = (len - 1) >> 1;
  int tlU = up[topUv];
  int tlV = vp[topUv];
  int lU = up[curUv];
  int lV = vp[curUv];

  _yuvToRgba(
      yp[topY], (3 * tlU + lU + 2) >> 2, (3 * tlV + lV + 2) >> 2, dst, topDst);
  if (bottomY >= 0) {
    _yuvToRgba(yp[bottomY], (3 * lU + tlU + 2) >> 2, (3 * lV + tlV + 2) >> 2,
        dst, bottomDst);
  }
  for (int x = 1; x <= lastPixelPair; ++x) {
    final int tU = up[topUv + x];
    final int tV = vp[topUv + x];
    final int u = up[curUv + x];
    final int v = vp[curUv + x];
    final int avgU = tlU + tU + lU + u + 8;
    final int avgV = tlV + tV + lV + v + 8;
    final int diag12U = (avgU + 2 * (tU + lU)) >> 3;
    final int diag12V = (avgV + 2 * (tV + lV)) >> 3;
    final int diag03U = (avgU + 2 * (tlU + u)) >> 3;
    final int diag03V = (avgV + 2 * (tlV + v)) >> 3;
    _yuvToRgba(yp[topY + 2 * x - 1], (diag12U + tlU) >> 1, (diag12V + tlV) >> 1,
        dst, topDst + (2 * x - 1) * 4);
    _yuvToRgba(yp[topY + 2 * x], (diag03U + tU) >> 1, (diag03V + tV) >> 1, dst,
        topDst + 2 * x * 4);
    if (bottomY >= 0) {
      _yuvToRgba(yp[bottomY + 2 * x - 1], (diag03U + lU) >> 1,
          (diag03V + lV) >> 1, dst, bottomDst + (2 * x - 1) * 4);
      _yuvToRgba(yp[bottomY + 2 * x], (diag12U + u) >> 1, (diag12V + v) >> 1,
          dst, bottomDst + 2 * x * 4);
    }
    tlU = tU;
    tlV = tV;
    lU = u;
    lV = v;
  }
  if ((len & 1) == 0) {
    _yuvToRgba(yp[topY + len - 1], (3 * tlU + lU + 2) >> 2,
        (3 * tlV + lV + 2) >> 2, dst, topDst + (len - 1) * 4);
    if (bottomY >= 0) {
      _yuvToRgba(yp[bottomY + len - 1], (3 * lU + tlU + 2) >> 2,
          (3 * lV + tlV + 2) >> 2, dst, bottomDst + (len - 1) * 4);
    }
  }
}

int _multHi(int v, int coeff) => (v * coeff) >> 8;

int _clip8(int v) {
  if (v >= 0 && v < (256 << 6)) return v >> 6;
  return v < 0 ? 0 : 255;
}

void _yuvToRgba(int y, int u, int v, Uint8List dst, int o) {
  final int yy = _multHi(y, 19077);
  dst[o] = _clip8(yy + _multHi(v, 26149) - 14234);
  dst[o + 1] = _clip8(yy - _multHi(u, 6419) - _multHi(v, 13320) + 8708);
  dst[o + 2] = _clip8(yy + _multHi(u, 33050) - 17685);
  dst[o + 3] = 255;
}
