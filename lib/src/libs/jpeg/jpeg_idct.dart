part of '../jpeg_decoder.dart';

// Accurate integer inverse DCT (the "islow" algorithm of libjpeg: the
// Loeffler-Ligtenberg-Moschytz factorisation with 13-bit fixed-point
// constants). Every intermediate is an exact integer so the output is
// bit-identical to libjpeg's `-dct int` on every platform.
//
// Web note: on dart2js, ints are doubles and bitwise operators work on 32
// bits (`>>` of a negative number is an unsigned shift). Dequantised
// coefficients are clamped to +-2^20 (valid streams never come close) so
// every product and sum is an exact integer below 2^53 on both platforms.
// The descaling shifts then use [_descale] for 8-bit data: a biased 32-bit
// shift that compiles to a single `>>>` on the web and is exact while the
// value fits in 32 bits. For 8-bit data the column pass always fits (8-bit
// coefficients stay below 2^12) and the row pass fits unless a sample
// overshoots by more than +-8192, where libjpeg's output is meaningless
// too; out-of-range values wrap identically on the VM and the web. 12-bit
// data can exceed 32 bits, so it uses [_sar], exact for any |v| < 2^53.

const int _kFix0298631336 = 2446;
const int _kFix0390180644 = 3196;
const int _kFix0541196100 = 4433;
const int _kFix0765366865 = 6270;
const int _kFix0899976223 = 7373;
const int _kFix1175875602 = 9633;
const int _kFix1501321110 = 12299;
const int _kFix1847759065 = 15137;
const int _kFix1961570560 = 16069;
const int _kFix2053119869 = 16819;
const int _kFix2562915447 = 20995;
const int _kFix3072711026 = 25172;

/// Fixed-point scale of the constants above (CONST_BITS).
const int _kConstScale = 8192;

/// Largest dequantised coefficient magnitude fed to the IDCT.
const int _kMaxDequant = 1 << 20;

/// Arithmetic shift right that is exact on the VM and on the web for any
/// |v| < 2^53.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int _sar(int v, int n) {
  if (_kIsWeb) {
    if (v >= 0) {
      return v < 0x80000000 ? v >> n : (v / (1 << n)).floor();
    }
    return v > -0x80000000 ? -((-v - 1) >> n) - 1 : (v / (1 << n)).floor();
  }
  return v >> n;
}

/// `floor(v / 2^n)` for -2^31 <= v < 2^31 (outside that range the value
/// wraps modulo 2^32, identically on the VM and the web).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int _descale(int v, int n) =>
    ((v + 0x80000000).toUnsigned(32) >> n) - (0x80000000 >> n);

/// Inverse DCT of one block.
class _Idct {
  _Idct(this.twelveBit) : _scale12 = twelveBit ? _buildScale12() : null;

  /// True for 12-bit sample precision.
  final bool twelveBit;

  /// Maps a 12-bit sample to 8 bits (12-bit precision only).
  final Uint8List? _scale12;

  /// Dequantised input coefficients.
  final Int32List _in = Int32List(64);

  /// Workspace between the column and the row pass.
  final Int32List _ws = Int32List(64);

  static Uint8List _buildScale12() {
    final Uint8List t = Uint8List(4096);
    for (int i = 0; i < 4096; i++) {
      t[i] = (i * 255 + 2047) ~/ 4095;
    }
    return t;
  }

  /// Dequantises `src[off..off+63]` with [q], runs the IDCT and stores the
  /// 8x8 samples into [dst] (row `dstOff`, [stride] bytes apart).
  void run(Int16List src, int off, Int32List q, Uint8ClampedList dst,
      int dstOff, int stride) {
    bool acZero = true;
    for (int i = 1; i < 64; i++) {
      if (src[off + i] != 0) {
        acZero = false;
        break;
      }
    }
    if (acZero) {
      // DC only: the block is flat (same result as the full computation).
      final int dc = _dequant(src[off], q[0]);
      final Uint8List? s12 = _scale12;
      final int o = s12 == null
          ? _descale(dc * 4 + 16, 5) + 128
          : s12[_clamp4095(_sar(dc * 2 + 8, 4) + 2048)];
      for (int row = 0; row < 8; row++) {
        final int d = dstOff + row * stride;
        dst.fillRange(d, d + 8, o);
      }
      return;
    }
    final Int32List inp = _in;
    for (int i = 0; i < 64; i++) {
      final int c = src[off + i];
      inp[i] = c == 0 ? 0 : _dequant(c, q[i]);
    }
    if (_scale12 == null) {
      _idct8(dst, dstOff, stride);
    } else {
      _idct12(dst, dstOff, stride);
    }
  }

  /// 8-bit IDCT (PASS1_BITS = 2) with constant shifts; the clamped
  /// destination saturates the samples to 0..255.
  void _idct8(Uint8ClampedList dst, int dstOff, int stride) {
    final Int32List inp = _in;
    final Int32List ws = _ws;
    // Pass 1: columns.
    for (int col = 0; col < 8; col++) {
      final int i1 = inp[col + 8];
      final int i2 = inp[col + 16];
      final int i3 = inp[col + 24];
      final int i4 = inp[col + 32];
      final int i5 = inp[col + 40];
      final int i6 = inp[col + 48];
      final int i7 = inp[col + 56];
      if (i1 == 0 &&
          i2 == 0 &&
          i3 == 0 &&
          i4 == 0 &&
          i5 == 0 &&
          i6 == 0 &&
          i7 == 0) {
        final int dc = inp[col] * 4;
        ws[col] = dc;
        ws[col + 8] = dc;
        ws[col + 16] = dc;
        ws[col + 24] = dc;
        ws[col + 32] = dc;
        ws[col + 40] = dc;
        ws[col + 48] = dc;
        ws[col + 56] = dc;
        continue;
      }
      final int i0 = inp[col];
      int z1 = (i2 + i6) * _kFix0541196100;
      final int e2 = z1 - i6 * _kFix1847759065;
      final int e3 = z1 + i2 * _kFix0765366865;
      final int e0 = (i0 + i4) * _kConstScale;
      final int e1 = (i0 - i4) * _kConstScale;
      final int t10 = e0 + e3;
      final int t13 = e0 - e3;
      final int t11 = e1 + e2;
      final int t12 = e1 - e2;
      z1 = i7 + i1;
      int z2 = i5 + i3;
      int z3 = i7 + i3;
      int z4 = i5 + i1;
      final int z5 = (z3 + z4) * _kFix1175875602;
      z1 *= -_kFix0899976223;
      z2 *= -_kFix2562915447;
      z3 = z3 * -_kFix1961570560 + z5;
      z4 = z4 * -_kFix0390180644 + z5;
      final int p0 = i7 * _kFix0298631336 + z1 + z3;
      final int p1 = i5 * _kFix2053119869 + z2 + z4;
      final int p2 = i3 * _kFix3072711026 + z2 + z3;
      final int p3 = i1 * _kFix1501321110 + z1 + z4;
      ws[col] = _descale(t10 + p3 + 1024, 11);
      ws[col + 8] = _descale(t11 + p2 + 1024, 11);
      ws[col + 16] = _descale(t12 + p1 + 1024, 11);
      ws[col + 24] = _descale(t13 + p0 + 1024, 11);
      ws[col + 32] = _descale(t13 - p0 + 1024, 11);
      ws[col + 40] = _descale(t12 - p1 + 1024, 11);
      ws[col + 48] = _descale(t11 - p2 + 1024, 11);
      ws[col + 56] = _descale(t10 - p3 + 1024, 11);
    }

    // Pass 2: rows.
    for (int row = 0; row < 8; row++) {
      final int w = row * 8;
      final int w1 = ws[w + 1];
      final int w2 = ws[w + 2];
      final int w3 = ws[w + 3];
      final int w4 = ws[w + 4];
      final int w5 = ws[w + 5];
      final int w6 = ws[w + 6];
      final int w7 = ws[w + 7];
      final int d = dstOff + row * stride;
      if (w1 == 0 &&
          w2 == 0 &&
          w3 == 0 &&
          w4 == 0 &&
          w5 == 0 &&
          w6 == 0 &&
          w7 == 0) {
        final int o = _descale(ws[w] + 16, 5) + 128;
        dst[d] = o;
        dst[d + 1] = o;
        dst[d + 2] = o;
        dst[d + 3] = o;
        dst[d + 4] = o;
        dst[d + 5] = o;
        dst[d + 6] = o;
        dst[d + 7] = o;
        continue;
      }
      final int w0 = ws[w];
      int z1 = (w2 + w6) * _kFix0541196100;
      final int e2 = z1 - w6 * _kFix1847759065;
      final int e3 = z1 + w2 * _kFix0765366865;
      final int e0 = (w0 + w4) * _kConstScale;
      final int e1 = (w0 - w4) * _kConstScale;
      final int t10 = e0 + e3;
      final int t13 = e0 - e3;
      final int t11 = e1 + e2;
      final int t12 = e1 - e2;
      z1 = w7 + w1;
      int z2 = w5 + w3;
      int z3 = w7 + w3;
      int z4 = w5 + w1;
      final int z5 = (z3 + z4) * _kFix1175875602;
      z1 *= -_kFix0899976223;
      z2 *= -_kFix2562915447;
      z3 = z3 * -_kFix1961570560 + z5;
      z4 = z4 * -_kFix0390180644 + z5;
      final int p0 = w7 * _kFix0298631336 + z1 + z3;
      final int p1 = w5 * _kFix2053119869 + z2 + z4;
      final int p2 = w3 * _kFix3072711026 + z2 + z3;
      final int p3 = w1 * _kFix1501321110 + z1 + z4;
      dst[d] = _descale(t10 + p3 + 131072, 18) + 128;
      dst[d + 1] = _descale(t11 + p2 + 131072, 18) + 128;
      dst[d + 2] = _descale(t12 + p1 + 131072, 18) + 128;
      dst[d + 3] = _descale(t13 + p0 + 131072, 18) + 128;
      dst[d + 4] = _descale(t13 - p0 + 131072, 18) + 128;
      dst[d + 5] = _descale(t12 - p1 + 131072, 18) + 128;
      dst[d + 6] = _descale(t11 - p2 + 131072, 18) + 128;
      dst[d + 7] = _descale(t10 - p3 + 131072, 18) + 128;
    }
  }

  /// 12-bit IDCT (PASS1_BITS = 1); its intermediates may exceed 32 bits,
  /// so it uses the exact [_sar].
  void _idct12(Uint8ClampedList dst, int dstOff, int stride) {
    final Int32List inp = _in;
    final Int32List ws = _ws;
    final Uint8List s12 = _scale12!;
    // Pass 1: columns.
    for (int col = 0; col < 8; col++) {
      final int i1 = inp[col + 8];
      final int i2 = inp[col + 16];
      final int i3 = inp[col + 24];
      final int i4 = inp[col + 32];
      final int i5 = inp[col + 40];
      final int i6 = inp[col + 48];
      final int i7 = inp[col + 56];
      if (i1 == 0 &&
          i2 == 0 &&
          i3 == 0 &&
          i4 == 0 &&
          i5 == 0 &&
          i6 == 0 &&
          i7 == 0) {
        final int dc = inp[col] * 2;
        ws[col] = dc;
        ws[col + 8] = dc;
        ws[col + 16] = dc;
        ws[col + 24] = dc;
        ws[col + 32] = dc;
        ws[col + 40] = dc;
        ws[col + 48] = dc;
        ws[col + 56] = dc;
        continue;
      }
      final int i0 = inp[col];
      int z1 = (i2 + i6) * _kFix0541196100;
      final int e2 = z1 - i6 * _kFix1847759065;
      final int e3 = z1 + i2 * _kFix0765366865;
      final int e0 = (i0 + i4) * _kConstScale;
      final int e1 = (i0 - i4) * _kConstScale;
      final int t10 = e0 + e3;
      final int t13 = e0 - e3;
      final int t11 = e1 + e2;
      final int t12 = e1 - e2;
      z1 = i7 + i1;
      int z2 = i5 + i3;
      int z3 = i7 + i3;
      int z4 = i5 + i1;
      final int z5 = (z3 + z4) * _kFix1175875602;
      z1 *= -_kFix0899976223;
      z2 *= -_kFix2562915447;
      z3 = z3 * -_kFix1961570560 + z5;
      z4 = z4 * -_kFix0390180644 + z5;
      final int p0 = i7 * _kFix0298631336 + z1 + z3;
      final int p1 = i5 * _kFix2053119869 + z2 + z4;
      final int p2 = i3 * _kFix3072711026 + z2 + z3;
      final int p3 = i1 * _kFix1501321110 + z1 + z4;
      ws[col] = _sar(t10 + p3 + 2048, 12);
      ws[col + 8] = _sar(t11 + p2 + 2048, 12);
      ws[col + 16] = _sar(t12 + p1 + 2048, 12);
      ws[col + 24] = _sar(t13 + p0 + 2048, 12);
      ws[col + 32] = _sar(t13 - p0 + 2048, 12);
      ws[col + 40] = _sar(t12 - p1 + 2048, 12);
      ws[col + 48] = _sar(t11 - p2 + 2048, 12);
      ws[col + 56] = _sar(t10 - p3 + 2048, 12);
    }

    // Pass 2: rows.
    for (int row = 0; row < 8; row++) {
      final int w = row * 8;
      final int w1 = ws[w + 1];
      final int w2 = ws[w + 2];
      final int w3 = ws[w + 3];
      final int w4 = ws[w + 4];
      final int w5 = ws[w + 5];
      final int w6 = ws[w + 6];
      final int w7 = ws[w + 7];
      final int d = dstOff + row * stride;
      if (w1 == 0 &&
          w2 == 0 &&
          w3 == 0 &&
          w4 == 0 &&
          w5 == 0 &&
          w6 == 0 &&
          w7 == 0) {
        final int o = s12[_clamp4095(_sar(ws[w] + 8, 4) + 2048)];
        dst[d] = o;
        dst[d + 1] = o;
        dst[d + 2] = o;
        dst[d + 3] = o;
        dst[d + 4] = o;
        dst[d + 5] = o;
        dst[d + 6] = o;
        dst[d + 7] = o;
        continue;
      }
      final int w0 = ws[w];
      int z1 = (w2 + w6) * _kFix0541196100;
      final int e2 = z1 - w6 * _kFix1847759065;
      final int e3 = z1 + w2 * _kFix0765366865;
      final int e0 = (w0 + w4) * _kConstScale;
      final int e1 = (w0 - w4) * _kConstScale;
      final int t10 = e0 + e3;
      final int t13 = e0 - e3;
      final int t11 = e1 + e2;
      final int t12 = e1 - e2;
      z1 = w7 + w1;
      int z2 = w5 + w3;
      int z3 = w7 + w3;
      int z4 = w5 + w1;
      final int z5 = (z3 + z4) * _kFix1175875602;
      z1 *= -_kFix0899976223;
      z2 *= -_kFix2562915447;
      z3 = z3 * -_kFix1961570560 + z5;
      z4 = z4 * -_kFix0390180644 + z5;
      final int p0 = w7 * _kFix0298631336 + z1 + z3;
      final int p1 = w5 * _kFix2053119869 + z2 + z4;
      final int p2 = w3 * _kFix3072711026 + z2 + z3;
      final int p3 = w1 * _kFix1501321110 + z1 + z4;
      dst[d] = s12[_clamp4095(_sar(t10 + p3 + 65536, 17) + 2048)];
      dst[d + 1] = s12[_clamp4095(_sar(t11 + p2 + 65536, 17) + 2048)];
      dst[d + 2] = s12[_clamp4095(_sar(t12 + p1 + 65536, 17) + 2048)];
      dst[d + 3] = s12[_clamp4095(_sar(t13 + p0 + 65536, 17) + 2048)];
      dst[d + 4] = s12[_clamp4095(_sar(t13 - p0 + 65536, 17) + 2048)];
      dst[d + 5] = s12[_clamp4095(_sar(t12 - p1 + 65536, 17) + 2048)];
      dst[d + 6] = s12[_clamp4095(_sar(t11 - p2 + 65536, 17) + 2048)];
      dst[d + 7] = s12[_clamp4095(_sar(t10 - p3 + 65536, 17) + 2048)];
    }
  }

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  static int _dequant(int c, int q) {
    final int v = c * q;
    if (v > _kMaxDequant) return _kMaxDequant;
    if (v < -_kMaxDequant) return -_kMaxDequant;
    return v;
  }

  static int _clamp4095(int v) => v < 0 ? 0 : (v > 4095 ? 4095 : v);
}
