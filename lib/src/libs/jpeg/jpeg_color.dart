part of '../jpeg_decoder.dart';

// Chroma upsampling and colour conversion. The fancy (triangle filter)
// upsamplers and the fixed-point YCbCr tables reproduce libjpeg's defaults
// (jdsample.c / jdcolor.c), which is what browsers display.

const int _kUpsampleCopy = 0;
const int _kUpsampleH2V1 = 1;
const int _kUpsampleH1V2 = 2;
const int _kUpsampleH2V2 = 3;
const int _kUpsampleGeneric = 4;

/// Produces full-resolution rows of one component.
class _Upsampler {
  _Upsampler(this.c, int maxH, int maxV, this.width) {
    final Uint8List p = c.plane;
    plane = p;
    stride = c.stride;
    final int cw = c.width;
    if (c.h == maxH && c.v == maxV) {
      kind = _kUpsampleCopy;
    } else if (c.h * 2 == maxH && c.v == maxV && cw > 2) {
      kind = _kUpsampleH2V1;
    } else if (c.h == maxH && c.v * 2 == maxV) {
      kind = _kUpsampleH1V2;
    } else if (c.h * 2 == maxH && c.v * 2 == maxV && cw > 2) {
      kind = _kUpsampleH2V2;
    } else {
      kind = _kUpsampleGeneric;
    }
    _vNum = c.v;
    _vDen = maxV;
    row = Uint8List(cw * ((maxH + c.h - 1) ~/ c.h) + 8);
    if (kind == _kUpsampleGeneric) {
      _xMap = Int32List(width);
      for (int x = 0; x < width; x++) {
        int sx = (x * c.h) ~/ maxH;
        if (sx >= cw) sx = cw - 1;
        _xMap![x] = sx;
      }
    }
  }

  final _Component c;

  /// Output width in pixels.
  final int width;

  /// One of the `_kUpsample*` constants.
  late final int kind;

  /// Component sample plane.
  late final Uint8List plane;

  /// Bytes per plane row.
  late final int stride;

  /// Scratch output row (unused for [_kUpsampleCopy]).
  late final Uint8List row;

  int _vNum = 1;
  int _vDen = 1;
  Int32List? _xMap;

  /// Data holding output row [y]; the row starts at [offset].
  late Uint8List data;

  /// Start of the current row in [data].
  int offset = 0;

  /// Prepares output row [y] in [data] / [offset].
  void prepare(int y) {
    final Uint8List p = plane;
    final int cw = c.width;
    final int lastRow = c.height - 1;
    switch (kind) {
      case _kUpsampleCopy:
        data = p;
        offset = y * stride;
      case _kUpsampleH2V1:
        _h2v1(p, y * stride, cw);
      case _kUpsampleH1V2:
        final int r = y >> 1;
        int nb = (y & 1) == 0 ? r - 1 : r + 1;
        if (nb < 0) nb = 0;
        if (nb > lastRow) nb = lastRow;
        final int bias = (y & 1) == 0 ? 1 : 2;
        final int i0 = r * stride;
        final int i1 = nb * stride;
        final Uint8List o = row;
        for (int x = 0; x < cw; x++) {
          o[x] = (p[i0 + x] * 3 + p[i1 + x] + bias) >> 2;
        }
        data = o;
        offset = 0;
      case _kUpsampleH2V2:
        final int r = y >> 1;
        int nb = (y & 1) == 0 ? r - 1 : r + 1;
        if (nb < 0) nb = 0;
        if (nb > lastRow) nb = lastRow;
        _h2v2(p, r * stride, nb * stride, cw);
      default:
        int sy = (y * _vNum) ~/ _vDen;
        if (sy > lastRow) sy = lastRow;
        final int base = sy * stride;
        final Int32List map = _xMap!;
        final Uint8List o = row;
        for (int x = 0; x < width; x++) {
          o[x] = p[base + map[x]];
        }
        data = o;
        offset = 0;
    }
  }

  void _h2v1(Uint8List p, int i, int cw) {
    final Uint8List o = row;
    int v = p[i];
    o[0] = v;
    o[1] = (v * 3 + p[i + 1] + 2) >> 2;
    int op = 2;
    for (int x = 1; x < cw - 1; x++) {
      v = p[i + x] * 3;
      o[op] = (v + p[i + x - 1] + 1) >> 2;
      o[op + 1] = (v + p[i + x + 1] + 2) >> 2;
      op += 2;
    }
    v = p[i + cw - 1];
    o[op] = (v * 3 + p[i + cw - 2] + 1) >> 2;
    o[op + 1] = v;
    data = o;
    offset = 0;
  }

  void _h2v2(Uint8List p, int i0, int i1, int cw) {
    final Uint8List o = row;
    int thisSum = p[i0] * 3 + p[i1];
    int nextSum = p[i0 + 1] * 3 + p[i1 + 1];
    o[0] = (thisSum * 4 + 8) >> 4;
    o[1] = (thisSum * 3 + nextSum + 7) >> 4;
    int lastSum = thisSum;
    thisSum = nextSum;
    int op = 2;
    for (int x = 2; x < cw; x++) {
      nextSum = p[i0 + x] * 3 + p[i1 + x];
      o[op] = (thisSum * 3 + lastSum + 8) >> 4;
      o[op + 1] = (thisSum * 3 + nextSum + 7) >> 4;
      op += 2;
      lastSum = thisSum;
      thisSum = nextSum;
    }
    o[op] = (thisSum * 3 + lastSum + 8) >> 4;
    o[op + 1] = (thisSum * 4 + 7) >> 4;
    data = o;
    offset = 0;
  }
}

/// libjpeg's YCbCr -> RGB fixed-point tables (16 fractional bits).
class _YccTables {
  _YccTables() {
    for (int i = 0; i < 256; i++) {
      final int x = i - 128;
      crR[i] = _floorShift16(91881 * x + 32768); // 1.40200
      cbB[i] = _floorShift16(116130 * x + 32768); // 1.77200
      // Green: (cbG + crG) >> 16 with a +2^24 bias that keeps the sum
      // positive, so a plain shift is exact on every platform.
      crG[i] = -46802 * x + 0x1000000; // 0.71414
      cbG[i] = -22554 * x + 32768; // 0.34414
    }
  }

  /// Red offset per Cr.
  final Int32List crR = Int32List(256);

  /// Blue offset per Cb.
  final Int32List cbB = Int32List(256);

  /// Green contribution per Cr (biased by 2^24).
  final Int32List crG = Int32List(256);

  /// Green contribution per Cb (with rounding).
  final Int32List cbG = Int32List(256);

  /// `floor(v / 65536)` for |v| < 2^24 using only non-negative shifts.
  static int _floorShift16(int v) => ((v + 0x1000000) >> 16) - 256;

  static _YccTables? _instance;

  /// Shared instance.
  static _YccTables get instance => _instance ??= _YccTables();
}
