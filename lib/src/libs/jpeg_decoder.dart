/// Pure-Dart JPEG decoder (ITU-T T.81 / JFIF / Adobe APP14 / EXIF).
///
/// Supports baseline and extended sequential, progressive (spectral
/// selection and successive approximation), Huffman and arithmetic entropy
/// coding, 8- and 12-bit precision (12-bit output is scaled to 8 bits),
/// restart intervals, any sampling factors, 1 to 4 components (gray,
/// YCbCr, RGB, CMYK, YCCK) and DNL-defined heights. Lossless and
/// hierarchical JPEG are rejected with a [FormatException].
///
/// The decoded samples follow libjpeg-turbo's defaults (`djpeg -dct int`):
/// accurate integer IDCT, "fancy" triangle-filter chroma upsampling and
/// fixed-point YCbCr conversion, so output matches what libjpeg-based
/// browsers display. The implementation is an original one written from
/// the T.81 specification (no code was ported); to be bit-exact it follows
/// the published algorithms of the Independent JPEG Group's libjpeg: the
/// "islow" IDCT constants, the h2v1/h1v2/h2v2 triangle upsampling filters,
/// the fixed-point YCbCr tables, the restart-marker resync policy and the
/// QM-coder decision procedure (T.81 Annex D). It behaves identically on
/// the Dart VM and on the web (dart2js).
///
/// Known differences from libjpeg-turbo: 12-bit samples are scaled to 8
/// bits right after the IDCT (libjpeg upsamples at 12 bits; results differ
/// by at most 3), and libjpeg's inter-block smoothing of incomplete
/// progressive images is not performed (only visible on truncated
/// progressive files).
library;

import 'dart:typed_data';

part 'jpeg/jpeg_arithmetic.dart';
part 'jpeg/jpeg_color.dart';
part 'jpeg/jpeg_huffman.dart';
part 'jpeg/jpeg_idct.dart';
part 'jpeg/jpeg_metadata.dart';
part 'jpeg/jpeg_tables.dart';

/// True when compiled to JavaScript (where `0` and `0.0` are identical).
const bool _kIsWeb = identical(0, 0.0);

const int _kModeSequential = 0;
const int _kModeDcFirst = 1;
const int _kModeDcRefine = 2;
const int _kModeAcFirst = 3;
const int _kModeAcRefine = 4;

/// Colour space of the samples stored in a JPEG file.
enum JpegColorSpace {
  /// One component: luminance.
  gray,

  /// Three components: Y, Cb, Cr (JFIF).
  yCbCr,

  /// Three components stored as R, G, B (Adobe transform 0 / 'RGB' ids).
  rgb,

  /// Four components: C, M, Y, K.
  cmyk,

  /// Four components: Y, Cb, Cr, K (Adobe transform 2).
  ycck,

  /// Two components (no standard interpretation).
  unknown,
}

/// Pixels with their dimensions, as returned by [applyJpegOrientation].
class JpegOrientedImage {
  /// Creates an image wrapper.
  const JpegOrientedImage(this.pixels, this.width, this.height);

  /// Interleaved samples, row-major.
  final Uint8List pixels;

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;
}

/// Decodes a JPEG file.
///
/// The constructor parses the file and decodes all entropy-coded data;
/// [getRgba] and [getPixels] then run upsampling and colour conversion.
///
/// Corrupt or truncated entropy-coded data does not throw: the affected
/// blocks are left mid-gray (or keep the precision reached by earlier
/// progressive scans), as libjpeg does, and [isComplete] becomes false. A
/// [FormatException] is thrown when the file is not a JPEG, uses an
/// unsupported coding process, or is damaged before any image data.
class JpegDecoder {
  /// Parses and decodes [data].
  ///
  /// [invertCmyk] says whether 4-component samples are stored inverted
  /// (Adobe convention: 255 = no ink). By default they are treated as
  /// inverted, like Chrome, Firefox and pdf.js do for stand-alone JPEGs,
  /// since virtually every CMYK JPEG is written by Adobe-compatible
  /// software.
  ///
  /// Images with more than [maxPixels] pixels are rejected with a
  /// [FormatException] before any large allocation.
  JpegDecoder(Uint8List data,
      {bool? invertCmyk, int maxPixels = defaultMaxPixels})
      : _p = _JpegParser(data, maxPixels),
        cmykInverted = invertCmyk ?? true {
    _p.parse();
  }

  /// Default limit for [maxPixels] (8192 x 16384).
  static const int defaultMaxPixels = 1 << 27;

  final _JpegParser _p;

  /// Whether 4-component data is interpreted as Adobe-inverted CMYK.
  final bool cmykInverted;

  /// Returns true when [data] starts with a JPEG SOI marker.
  static bool isJpeg(Uint8List data) =>
      data.length >= 3 && data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF;

  /// Image width in pixels.
  int get width => _p.width;

  /// Image height in pixels.
  int get height => _p.height;

  /// Number of components in the frame (1..4).
  int get components => _p.components.length;

  /// Sample precision in bits (8 or 12).
  int get precision => _p.precision;

  /// True for a progressive (SOF2 / SOF10) image.
  bool get isProgressive => _p.progressive;

  /// True for arithmetic entropy coding (SOF9 / SOF10).
  bool get isArithmetic => _p.arithmetic;

  /// True when a JFIF APP0 segment is present.
  bool get isJfif => _p.jfif;

  /// Adobe APP14 colour transform (0, 1 or 2), or null without APP14.
  int? get adobeTransform => _p.adobeTransform < 0 ? null : _p.adobeTransform;

  /// EXIF orientation tag (1..8) or null when absent.
  ///
  /// The decoder never rotates by itself; use [getOrientedRgba] or
  /// [applyJpegOrientation].
  int? get exifOrientation => _p.exifOrientation;

  /// Embedded ICC profile (reassembled APP2 chunks), or null.
  Uint8List? get iccProfile => _p.iccProfile();

  /// False when entropy-coded data was truncated or corrupt and some blocks
  /// could not be decoded.
  bool get isComplete => !_p.incomplete;

  /// Colour space of the stored samples.
  JpegColorSpace get colorSpace => _p.colorSpace;

  /// Number of channels returned by [getPixels]: 1 (gray), 3 (RGB),
  /// 4 (CMYK) or 2 (unknown two-component data).
  int get pixelChannels {
    switch (_p.colorSpace) {
      case JpegColorSpace.gray:
        return 1;
      case JpegColorSpace.yCbCr:
      case JpegColorSpace.rgb:
        return 3;
      case JpegColorSpace.cmyk:
      case JpegColorSpace.ycck:
        return 4;
      case JpegColorSpace.unknown:
        return 2;
    }
  }

  /// Decoded image as non-premultiplied RGBA, `width * height * 4` bytes.
  ///
  /// CMYK is converted with the naive formula browsers use without colour
  /// management: `R = (255 - C) * (255 - K) / 255`.
  Uint8List getRgba() => _p.render(true, cmykInverted);

  /// Decoded samples after colour conversion: gray (1 channel), RGB (3) or
  /// CMYK (4, with 0 = no ink regardless of [cmykInverted]);
  /// `width * height * pixelChannels` bytes.
  Uint8List getPixels() => _p.render(false, cmykInverted);

  /// [getRgba] with the EXIF orientation applied (dimensions may swap).
  JpegOrientedImage getOrientedRgba() =>
      applyJpegOrientation(getRgba(), width, height, exifOrientation ?? 1);
}

/// Decodes [bytes] to non-premultiplied RGBA (`width * height * 4`).
Uint8List decodeJpegToRgba(Uint8List bytes) => JpegDecoder(bytes).getRgba();

/// Applies an EXIF [orientation] (1..8) to interleaved [pixels] with
/// [channels] bytes per pixel, returning the upright image.
///
/// Orientations 5..8 swap width and height. Unknown values return the
/// input unchanged.
JpegOrientedImage applyJpegOrientation(
    Uint8List pixels, int width, int height, int orientation,
    {int channels = 4}) {
  if (orientation < 2 || orientation > 8) {
    return JpegOrientedImage(pixels, width, height);
  }
  final bool swap = orientation >= 5;
  final int ow = swap ? height : width;
  final int oh = swap ? width : height;
  final Uint8List out = Uint8List(ow * oh * channels);
  int o = 0;
  for (int dy = 0; dy < oh; dy++) {
    for (int dx = 0; dx < ow; dx++) {
      int sx;
      int sy;
      switch (orientation) {
        case 2: // mirror horizontally
          sx = width - 1 - dx;
          sy = dy;
        case 3: // rotate 180
          sx = width - 1 - dx;
          sy = height - 1 - dy;
        case 4: // mirror vertically
          sx = dx;
          sy = height - 1 - dy;
        case 5: // transpose
          sx = dy;
          sy = dx;
        case 6: // rotate 90 clockwise
          sx = dy;
          sy = height - 1 - dx;
        case 7: // transverse
          sx = width - 1 - dy;
          sy = height - 1 - dx;
        default: // 8: rotate 90 counter-clockwise
          sx = width - 1 - dy;
          sy = dx;
      }
      final int s = (sy * width + sx) * channels;
      for (int k = 0; k < channels; k++) {
        out[o++] = pixels[s + k];
      }
    }
  }
  return JpegOrientedImage(out, ow, oh);
}

/// One frame component.
class _Component {
  _Component(this.id, this.h, this.v, this.tq);

  final int id;
  final int h;
  final int v;
  final int tq;

  /// Valid (down-sampled) dimensions.
  int width = 0;
  int height = 0;

  /// Blocks covering the valid area.
  int blocksPerLine = 0;
  int blocksPerColumn = 0;

  /// Blocks including interleaved-MCU padding.
  int blocksPerLineMcu = 0;
  int blocksPerColumnMcu = 0;

  /// Decoded samples (`stride` bytes per row) and a clamping view of them.
  Uint8List plane = Uint8List(0);
  Uint8ClampedList planeClamped = Uint8ClampedList(0);
  int stride = 0;

  /// Coefficients (progressive mode only), natural order per block.
  Int16List? coefs;

  /// Quantisation table latched at the first scan of the component.
  Int32List? quant;

  _HuffmanTable? dcTable;
  _HuffmanTable? acTable;
  int dcIndex = 0;
  int acIndex = 0;

  /// DC predictor and arithmetic DC context.
  int pred = 0;
  int dcContext = 0;
}

/// Parameters of one scan.
class _Scan {
  _Scan(this.components, this.ss, this.se, this.ah, this.al, this.mode);

  final List<_Component> components;
  final int ss;
  final int se;
  final int ah;
  final int al;
  final int mode;
}

/// Bounds-checked reader over one marker segment.
class _Reader {
  _Reader(this.d, this.pos, this.end);

  final Uint8List d;
  int pos;
  final int end;

  int get remaining => end - pos;

  int u8() {
    if (pos >= end) {
      throw const FormatException('JPEG: marker segment too short.');
    }
    return d[pos++];
  }

  int u16() {
    final int hi = u8();
    return (hi << 8) | u8();
  }
}

/// Marker parser and decoding driver.
class _JpegParser {
  _JpegParser(this.data, this.maxPixels);

  final Uint8List data;
  final int maxPixels;

  final List<Int32List?> _quantTables = List<Int32List?>.filled(4, null);
  final List<_HuffmanTable?> _dcTables = List<_HuffmanTable?>.filled(4, null);
  final List<_HuffmanTable?> _acTables = List<_HuffmanTable?>.filled(4, null);

  /// Arithmetic conditioning (DAC): DC lower/upper bounds, AC Kx.
  final Int32List arithDcL = Int32List(4);
  final Int32List arithDcU = Int32List.fromList(<int>[1, 1, 1, 1]);
  final Int32List arithAcK = Int32List.fromList(<int>[5, 5, 5, 5]);

  int _restartInterval = 0;

  /// Scans beyond this count are ignored.
  static const int maxScans = 1000;

  bool _hasFrame = false;
  int precision = 8;
  int width = 0;
  int height = 0;
  bool progressive = false;
  bool arithmetic = false;
  List<_Component> components = <_Component>[];
  int _maxH = 1;
  int _maxV = 1;
  int _mcusPerLine = 0;
  int _mcusPerColumn = 0;

  bool jfif = false;
  int adobeTransform = -1;
  int? exifOrientation;
  final Map<int, Uint8List> _iccChunks = <int, Uint8List>{};
  int _iccCount = 0;

  bool incomplete = false;
  int _scans = 0;
  JpegColorSpace colorSpace = JpegColorSpace.gray;

  late _Idct _idct;
  final Int16List _scratch = Int16List(64);
  _HuffmanDecoder? _huffman;
  _ArithmeticDecoder? _arith;

  void parse() {
    if (!JpegDecoder.isJpeg(data)) {
      throw const FormatException('JPEG: missing SOI marker.');
    }
    int pos = 2;
    try {
      for (;;) {
        final int m = _findMarker(data, pos);
        if (m < 0) break; // no EOI: accept what was decoded
        final int marker = data[m + 1];
        pos = m + 2;
        if (marker == 0xD9) break;
        if (marker == 0xD8 ||
            marker == 0x01 ||
            (marker >= 0xD0 && marker <= 0xD7)) {
          continue; // stand-alone markers
        }
        if (pos + 2 > data.length) {
          throw const FormatException('JPEG: truncated marker segment.');
        }
        final int segLen = (data[pos] << 8) | data[pos + 1];
        final int end = pos + segLen;
        if (segLen < 2 || end > data.length) {
          throw const FormatException('JPEG: truncated marker segment.');
        }
        final _Reader r = _Reader(data, pos + 2, end);
        switch (marker) {
          case 0xC4:
            _readDht(r);
          case 0xDB:
            _readDqt(r);
          case 0xDD:
            _restartInterval = r.u16();
          case 0xCC:
            _readDac(r);
          case 0xC0 || 0xC1 || 0xC2 || 0xC9 || 0xCA:
            _readSof(marker, r);
          case 0xC3 || 0xC5 || 0xC6 || 0xC7 || 0xCB || 0xCD || 0xCE || 0xCF:
            throw FormatException('JPEG: unsupported coding process (SOF'
                '${marker - 0xC0}: lossless or hierarchical).');
          case 0xDA:
            pos = _readSos(r);
            continue;
          case 0xE0:
            _readApp0(r);
          case 0xE1:
            _readApp1(r);
          case 0xE2:
            _readApp2(r);
          case 0xEE:
            _readApp14(r);
          default:
            break; // APPn, COM, DNL, ...: skipped
        }
        pos = end;
      }
    } on FormatException {
      if (_scans == 0) rethrow;
      incomplete = true; // damaged after image data: keep what we have
    }
    if (!_hasFrame) {
      throw const FormatException('JPEG: no frame header (SOF) found.');
    }
    if (_scans == 0) {
      throw const FormatException('JPEG: no image data (SOS) found.');
    }
    _finish();
  }

  void _readDqt(_Reader r) {
    while (r.remaining > 0) {
      final int pqTq = r.u8();
      final int pq = pqTq >> 4;
      final int tq = pqTq & 15;
      if (pq > 1 || tq > 3) {
        throw const FormatException('JPEG: invalid DQT segment.');
      }
      final Int32List t = Int32List(64);
      for (int k = 0; k < 64; k++) {
        t[_kNaturalOrder[k]] = pq == 0 ? r.u8() : r.u16();
      }
      _quantTables[tq] = t;
    }
  }

  void _readDht(_Reader r) {
    while (r.remaining > 0) {
      final int tcTh = r.u8();
      final int tc = tcTh >> 4;
      final int th = tcTh & 15;
      if (tc > 1 || th > 3) {
        throw const FormatException('JPEG: invalid DHT segment.');
      }
      final List<int> bits = List<int>.filled(16, 0);
      int total = 0;
      for (int i = 0; i < 16; i++) {
        bits[i] = r.u8();
        total += bits[i];
      }
      if (total > 256) {
        throw const FormatException('JPEG: invalid DHT segment.');
      }
      final List<int> values = List<int>.filled(total, 0);
      for (int i = 0; i < total; i++) {
        values[i] = r.u8();
      }
      final _HuffmanTable t = _HuffmanTable(bits, values);
      if (tc == 0) {
        _dcTables[th] = t;
      } else {
        _acTables[th] = t;
      }
    }
  }

  void _readDac(_Reader r) {
    while (r.remaining > 0) {
      final int tcTb = r.u8();
      final int cs = r.u8();
      final int tc = tcTb >> 4;
      final int tb = tcTb & 15;
      if (tc > 1 || tb > 3) {
        throw const FormatException('JPEG: invalid DAC segment.');
      }
      if (tc == 0) {
        final int l = cs & 15;
        final int u = cs >> 4;
        if (l > u) throw const FormatException('JPEG: invalid DAC segment.');
        arithDcL[tb] = l;
        arithDcU[tb] = u;
      } else {
        if (cs < 1 || cs > 63) {
          throw const FormatException('JPEG: invalid DAC segment.');
        }
        arithAcK[tb] = cs;
      }
    }
  }

  void _readSof(int marker, _Reader r) {
    if (_hasFrame) throw const FormatException('JPEG: duplicate SOF marker.');
    precision = r.u8();
    height = r.u16();
    width = r.u16();
    final int nf = r.u8();
    if (precision != 8 && precision != 12) {
      throw FormatException('JPEG: unsupported sample precision $precision.');
    }
    if (width == 0) throw const FormatException('JPEG: zero image width.');
    if (nf < 1 || nf > 4) {
      throw FormatException('JPEG: unsupported component count $nf.');
    }
    final List<_Component> comps = <_Component>[];
    for (int i = 0; i < nf; i++) {
      final int id = r.u8();
      final int hv = r.u8();
      final int tq = r.u8();
      final int h = hv >> 4;
      final int v = hv & 15;
      if (h < 1 || h > 4 || v < 1 || v > 4 || tq > 3) {
        throw const FormatException('JPEG: invalid frame component.');
      }
      comps.add(_Component(id, h, v, tq));
    }
    progressive = marker == 0xC2 || marker == 0xCA;
    arithmetic = marker == 0xC9 || marker == 0xCA;
    if (height == 0) height = _findDnlHeight(r.end);
    if (height == 0) throw const FormatException('JPEG: zero image height.');
    if (width * height > maxPixels) {
      throw FormatException('JPEG: image too large (${width}x$height).');
    }
    int maxH = 1;
    int maxV = 1;
    for (final _Component c in comps) {
      if (c.h > maxH) maxH = c.h;
      if (c.v > maxV) maxV = c.v;
    }
    _maxH = maxH;
    _maxV = maxV;
    _mcusPerLine = (width + 8 * maxH - 1) ~/ (8 * maxH);
    _mcusPerColumn = (height + 8 * maxV - 1) ~/ (8 * maxV);
    for (final _Component c in comps) {
      c.width = (width * c.h + maxH - 1) ~/ maxH;
      c.height = (height * c.v + maxV - 1) ~/ maxV;
      c.blocksPerLine = (c.width + 7) >> 3;
      c.blocksPerColumn = (c.height + 7) >> 3;
      c.blocksPerLineMcu = _mcusPerLine * c.h;
      c.blocksPerColumnMcu = _mcusPerColumn * c.v;
      c.stride = c.blocksPerLine * 8;
      final Uint8List plane = Uint8List(c.stride * c.blocksPerColumn * 8);
      plane.fillRange(0, plane.length, 128);
      c.plane = plane;
      c.planeClamped = Uint8ClampedList.view(plane.buffer, 0, plane.length);
      if (progressive) {
        c.coefs = Int16List(c.blocksPerLineMcu * c.blocksPerColumnMcu * 64);
      }
    }
    components = comps;
    _idct = _Idct(precision == 12);
    _hasFrame = true;
  }

  /// Height from a DNL marker for frames that declare a height of 0.
  int _findDnlHeight(int from) {
    int p = from;
    for (;;) {
      p = _findMarker(data, p);
      if (p < 0) return 0;
      if (data[p + 1] == 0xDC && p + 6 <= data.length) {
        return (data[p + 4] << 8) | data[p + 5];
      }
      p += 2;
    }
  }

  _HuffmanTable _huffmanTable(bool dc, int index) {
    final List<_HuffmanTable?> tables = dc ? _dcTables : _acTables;
    final _HuffmanTable? t = tables[index];
    if (t != null) return t;
    if (index > 1) {
      throw const FormatException('JPEG: Huffman table not defined.');
    }
    // Motion-JPEG streams omit DHT and rely on the standard tables.
    final _HuffmanTable std = dc
        ? _HuffmanTable(
            index == 0 ? _kStdDcLumaBits : _kStdDcChromaBits, _kStdDcValues)
        : (index == 0
            ? _HuffmanTable(_kStdAcLumaBits, _kStdAcLumaValues)
            : _HuffmanTable(_kStdAcChromaBits, _kStdAcChromaValues));
    tables[index] = std;
    return std;
  }

  /// Parses an SOS header, decodes the scan and returns the position
  /// where marker parsing resumes.
  int _readSos(_Reader r) {
    if (!_hasFrame) throw const FormatException('JPEG: SOS before SOF.');
    final int ns = r.u8();
    if (ns < 1 || ns > components.length) {
      throw const FormatException('JPEG: invalid SOS segment.');
    }
    final List<_Component> comps = <_Component>[];
    for (int i = 0; i < ns; i++) {
      final int cs = r.u8();
      final int tables = r.u8();
      _Component? found;
      for (final _Component c in components) {
        if (c.id == cs && !comps.contains(c)) {
          found = c;
          break;
        }
      }
      if (found == null || (tables >> 4) > 3 || (tables & 15) > 3) {
        throw const FormatException('JPEG: invalid SOS segment.');
      }
      found.dcIndex = tables >> 4;
      found.acIndex = tables & 15;
      comps.add(found);
    }
    int ss = r.u8();
    int se = r.u8();
    final int ahAl = r.u8();
    int ah = ahAl >> 4;
    int al = ahAl & 15;
    int mode;
    if (!progressive) {
      // Sequential: Ss/Se/Ah/Al carry no information (libjpeg only warns).
      ss = 0;
      se = 63;
      ah = 0;
      al = 0;
      mode = _kModeSequential;
    } else {
      bool bad = al > 13 || (ah != 0 && ah != al + 1);
      if (ss == 0) {
        bad = bad || se != 0;
        mode = ah == 0 ? _kModeDcFirst : _kModeDcRefine;
      } else {
        bad = bad || se < ss || se > 63 || ns != 1;
        mode = ah == 0 ? _kModeAcFirst : _kModeAcRefine;
      }
      if (bad) {
        throw const FormatException('JPEG: invalid progressive parameters.');
      }
    }
    final bool needDc = mode == _kModeSequential || mode == _kModeDcFirst;
    final bool needAc = mode == _kModeSequential || mode >= _kModeAcFirst;
    for (final _Component c in comps) {
      if (!arithmetic) {
        if (needDc) c.dcTable = _huffmanTable(true, c.dcIndex);
        if (needAc) c.acTable = _huffmanTable(false, c.acIndex);
      }
      if (c.quant == null) {
        final Int32List? q = _quantTables[c.tq];
        if (q == null) {
          throw const FormatException('JPEG: quantization table not defined.');
        }
        c.quant = Int32List.fromList(q);
      }
    }
    if (++_scans > maxScans) {
      // Guard against files made of endless scans (libjpeg's -maxscans).
      incomplete = true;
      return r.end;
    }
    return _decodeScan(_Scan(comps, ss, se, ah, al, mode), r.end);
  }

  int _decodeScan(_Scan scan, int pos) {
    final _EntropyDecoder dec = arithmetic
        ? (_arith ??= _ArithmeticDecoder(data, this))
        : (_huffman ??= _HuffmanDecoder(data));
    dec.start(scan, pos);
    final List<_Component> comps = scan.components;
    final bool single = comps.length == 1;
    final _Component c0 = comps[0];
    final int cols = single ? c0.blocksPerLine : _mcusPerLine;
    final int rows = single ? c0.blocksPerColumn : _mcusPerColumn;
    final int interval = _restartInterval;
    int toGo = interval;
    for (int my = 0; my < rows; my++) {
      for (int mx = 0; mx < cols; mx++) {
        if (interval > 0) {
          if (toGo == 0) {
            dec.restart();
            toGo = interval;
          }
          toGo--;
        }
        if (dec.skip) {
          incomplete = true;
          // Without restart markers nothing can resynchronise the scan.
          if (interval == 0) return dec.position;
          continue;
        }
        if (single) {
          _decodeBlock(dec, c0, my, mx);
        } else {
          for (int ci = 0; ci < comps.length; ci++) {
            final _Component c = comps[ci];
            final int r0 = my * c.v;
            final int k0 = mx * c.h;
            for (int by = 0; by < c.v; by++) {
              for (int bx = 0; bx < c.h; bx++) {
                _decodeBlock(dec, c, r0 + by, k0 + bx);
              }
            }
          }
        }
      }
    }
    return dec.position;
  }

  void _decodeBlock(_EntropyDecoder dec, _Component c, int row, int col) {
    final Int16List? coefs = c.coefs;
    if (coefs != null) {
      dec.decodeBlock(c, coefs, (row * c.blocksPerLineMcu + col) * 64);
      return;
    }
    // Sequential: inverse-transform right away.
    final Int16List s = _scratch;
    dec.decodeBlock(c, s, 0);
    if (row < c.blocksPerColumn && col < c.blocksPerLine) {
      _idct.run(s, 0, c.quant!, c.planeClamped, row * 8 * c.stride + col * 8,
          c.stride);
    }
    s.fillRange(0, 64, 0);
  }

  void _finish() {
    for (final _Component c in components) {
      final Int16List? coefs = c.coefs;
      final Int32List? q = c.quant;
      if (coefs == null || q == null) continue;
      for (int row = 0; row < c.blocksPerColumn; row++) {
        for (int col = 0; col < c.blocksPerLine; col++) {
          _idct.run(coefs, (row * c.blocksPerLineMcu + col) * 64, q,
              c.planeClamped, row * 8 * c.stride + col * 8, c.stride);
        }
      }
      c.coefs = null; // release memory
    }
    colorSpace = _detectColorSpace();
  }

  /// Colour space rules of libjpeg (jdapimin.c `default_decompress_parms`).
  JpegColorSpace _detectColorSpace() {
    switch (components.length) {
      case 1:
        return JpegColorSpace.gray;
      case 3:
        if (jfif) return JpegColorSpace.yCbCr;
        if (adobeTransform >= 0) {
          return adobeTransform == 0
              ? JpegColorSpace.rgb
              : JpegColorSpace.yCbCr;
        }
        if (components[0].id == 0x52 &&
            components[1].id == 0x47 &&
            components[2].id == 0x42) {
          return JpegColorSpace.rgb;
        }
        return JpegColorSpace.yCbCr;
      case 4:
        if (adobeTransform >= 0 && adobeTransform != 0) {
          return JpegColorSpace.ycck;
        }
        return JpegColorSpace.cmyk;
      default:
        return JpegColorSpace.unknown;
    }
  }

  /// Upsamples and colour-converts to RGBA ([rgba]) or to the native
  /// channel layout.
  Uint8List render(bool rgba, bool invertCmyk) {
    final int w = width;
    final int h = height;
    final List<_Upsampler> ups = <_Upsampler>[
      for (final _Component c in components) _Upsampler(c, _maxH, _maxV, w),
    ];
    final JpegColorSpace cs = colorSpace;
    final int channels = rgba
        ? 4
        : switch (cs) {
            JpegColorSpace.gray => 1,
            JpegColorSpace.unknown => 2,
            JpegColorSpace.yCbCr || JpegColorSpace.rgb => 3,
            _ => 4,
          };
    final Uint8List out = Uint8List(w * h * channels);
    // Colour conversion writes through a saturating view.
    final Uint8ClampedList outClamped =
        Uint8ClampedList.view(out.buffer, 0, out.length);
    final _YccTables t = _YccTables.instance;
    final Uint8List mul = _mul255Table();
    for (int y = 0; y < h; y++) {
      for (final _Upsampler u in ups) {
        u.prepare(y);
      }
      final int o = y * w * channels;
      switch (cs) {
        case JpegColorSpace.gray:
          _grayRow(ups[0], out, o, w, rgba);
        case JpegColorSpace.unknown:
          if (rgba) {
            _grayRow(ups[0], out, o, w, true);
          } else {
            _copyRows(ups, out, o, w, 2);
          }
        case JpegColorSpace.rgb:
          if (rgba) {
            _rgbRowRgba(ups, out, o, w);
          } else {
            _copyRows(ups, out, o, w, 3);
          }
        case JpegColorSpace.yCbCr:
          _yccRow(t, ups, outClamped, o, w, channels);
        case JpegColorSpace.cmyk:
        case JpegColorSpace.ycck:
          _cmykRow(t, mul, ups, out, o, w, rgba, invertCmyk,
              cs == JpegColorSpace.ycck);
      }
    }
    return out;
  }

  static void _grayRow(_Upsampler u, Uint8List out, int o, int w, bool rgba) {
    final Uint8List s = u.data;
    final int so = u.offset;
    if (!rgba) {
      out.setRange(o, o + w, s, so);
      return;
    }
    for (int x = 0; x < w; x++) {
      final int v = s[so + x];
      out[o] = v;
      out[o + 1] = v;
      out[o + 2] = v;
      out[o + 3] = 255;
      o += 4;
    }
  }

  static void _copyRows(
      List<_Upsampler> ups, Uint8List out, int o, int w, int channels) {
    for (int c = 0; c < channels; c++) {
      final Uint8List s = ups[c].data;
      final int so = ups[c].offset;
      int p = o + c;
      for (int x = 0; x < w; x++) {
        out[p] = s[so + x];
        p += channels;
      }
    }
  }

  static void _rgbRowRgba(List<_Upsampler> ups, Uint8List out, int o, int w) {
    final Uint8List r = ups[0].data;
    final Uint8List g = ups[1].data;
    final Uint8List b = ups[2].data;
    final int ro = ups[0].offset;
    final int go = ups[1].offset;
    final int bo = ups[2].offset;
    for (int x = 0; x < w; x++) {
      out[o] = r[ro + x];
      out[o + 1] = g[go + x];
      out[o + 2] = b[bo + x];
      out[o + 3] = 255;
      o += 4;
    }
  }

  static int _clamp255(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

  static void _yccRow(_YccTables t, List<_Upsampler> ups, Uint8ClampedList out,
      int o, int w, int channels) {
    final Uint8List ys = ups[0].data;
    final Uint8List cbs = ups[1].data;
    final Uint8List crs = ups[2].data;
    final int yo = ups[0].offset;
    final int cbo = ups[1].offset;
    final int cro = ups[2].offset;
    final Int32List crR = t.crR;
    final Int32List cbB = t.cbB;
    final Int32List crG = t.crG;
    final Int32List cbG = t.cbG;
    final bool alpha = channels == 4;
    for (int x = 0; x < w; x++) {
      final int yy = ys[yo + x];
      final int cb = cbs[cbo + x];
      final int cr = crs[cro + x];
      out[o] = yy + crR[cr];
      out[o + 1] = yy + ((cbG[cb] + crG[cr]) >> 16) - 256;
      out[o + 2] = yy + cbB[cb];
      if (alpha) {
        out[o + 3] = 255;
        o += 4;
      } else {
        o += 3;
      }
    }
  }

  static void _cmykRow(_YccTables t, Uint8List mul, List<_Upsampler> ups,
      Uint8List out, int o, int w, bool rgba, bool inverted, bool ycck) {
    final Uint8List s0 = ups[0].data;
    final Uint8List s1 = ups[1].data;
    final Uint8List s2 = ups[2].data;
    final Uint8List s3 = ups[3].data;
    final int o0 = ups[0].offset;
    final int o1 = ups[1].offset;
    final int o2 = ups[2].offset;
    final int o3 = ups[3].offset;
    final Int32List crR = t.crR;
    final Int32List cbB = t.cbB;
    final Int32List crG = t.crG;
    final Int32List cbG = t.cbG;
    // `flip` turns stored samples into Adobe-style values (255 = no ink)
    // for the RGB formula, and into ink amounts for [getPixels].
    final int flip = inverted ? 0 : 255;
    for (int x = 0; x < w; x++) {
      int c;
      int m;
      int yv;
      final int k = s3[o3 + x];
      if (ycck) {
        final int yy = s0[o0 + x];
        final int cb = s1[o1 + x];
        final int cr = s2[o2 + x];
        c = 255 - _clamp255(yy + crR[cr]);
        m = 255 - _clamp255(yy + ((cbG[cb] + crG[cr]) >> 16) - 256);
        yv = 255 - _clamp255(yy + cbB[cb]);
      } else {
        c = s0[o0 + x];
        m = s1[o1 + x];
        yv = s2[o2 + x];
      }
      if (rgba) {
        final int kk = (k ^ flip) << 8;
        out[o] = mul[kk | (c ^ flip)];
        out[o + 1] = mul[kk | (m ^ flip)];
        out[o + 2] = mul[kk | (yv ^ flip)];
        out[o + 3] = 255;
      } else {
        final int ink = 255 - flip;
        out[o] = c ^ ink;
        out[o + 1] = m ^ ink;
        out[o + 2] = yv ^ ink;
        out[o + 3] = k ^ ink;
      }
      o += 4;
    }
  }

  static Uint8List? _mul255;

  /// `t[a << 8 | b] = round(a * b / 255)`.
  static Uint8List _mul255Table() {
    final Uint8List? cached = _mul255;
    if (cached != null) return cached;
    final Uint8List t = Uint8List(65536);
    for (int a = 0; a < 256; a++) {
      for (int b = 0; b < 256; b++) {
        t[(a << 8) | b] = (2 * a * b + 255) ~/ 510;
      }
    }
    return _mul255 = t;
  }

  void _readApp0(_Reader r) {
    if (r.remaining >= 5 &&
        data[r.pos] == 0x4A &&
        data[r.pos + 1] == 0x46 &&
        data[r.pos + 2] == 0x49 &&
        data[r.pos + 3] == 0x46 &&
        data[r.pos + 4] == 0) {
      jfif = true;
    }
  }

  void _readApp1(_Reader r) {
    if (exifOrientation != null) return;
    if (r.remaining >= 6 &&
        data[r.pos] == 0x45 &&
        data[r.pos + 1] == 0x78 &&
        data[r.pos + 2] == 0x69 &&
        data[r.pos + 3] == 0x66 &&
        data[r.pos + 4] == 0 &&
        data[r.pos + 5] == 0) {
      exifOrientation = _parseExifOrientation(data, r.pos + 6, r.end);
    }
  }

  void _readApp2(_Reader r) {
    const String sig = 'ICC_PROFILE';
    if (r.remaining < 14) return;
    for (int i = 0; i < sig.length; i++) {
      if (data[r.pos + i] != sig.codeUnitAt(i)) return;
    }
    if (data[r.pos + 11] != 0) return;
    final int seq = data[r.pos + 12];
    final int count = data[r.pos + 13];
    if (seq == 0 || count == 0 || seq > count) return;
    if (_iccCount != 0 && _iccCount != count) return;
    _iccCount = count;
    _iccChunks[seq] = Uint8List.sublistView(data, r.pos + 14, r.end);
  }

  void _readApp14(_Reader r) {
    if (r.remaining >= 12 &&
        data[r.pos] == 0x41 &&
        data[r.pos + 1] == 0x64 &&
        data[r.pos + 2] == 0x6F &&
        data[r.pos + 3] == 0x62 &&
        data[r.pos + 4] == 0x65) {
      adobeTransform = data[r.pos + 11];
    }
  }

  Uint8List? iccProfile() {
    if (_iccCount == 0) return null;
    final BytesBuilder b = BytesBuilder(copy: false);
    for (int i = 1; i <= _iccCount; i++) {
      final Uint8List? chunk = _iccChunks[i];
      if (chunk == null) return null;
      b.add(chunk);
    }
    return b.toBytes();
  }
}
