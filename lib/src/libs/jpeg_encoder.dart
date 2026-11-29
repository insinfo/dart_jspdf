import 'dart:typed_data';

/// Baseline JPEG encoder — Dart port.
///
/// Encodes RGBA pixel data (alpha is ignored) into a baseline JFIF JPEG
/// with 3 components (Y, Cb, Cr), no chroma subsampling (4:4:4), the
/// standard Annex K quantization tables scaled by quality, and the standard
/// Huffman tables.
///
/// Ported from libs/JPEGEncoder.js of jsPDF
/// (Copyright (c) 2008, Adobe Systems Incorporated — BSD License;
/// JavaScript port by Andreas Ritter, www.bytestrom.eu, 11/2009).
class JpegEncoder {
  final Int32List _yTable = Int32List(64);
  final Int32List _uvTable = Int32List(64);
  final Float64List _fdtblY = Float64List(64);
  final Float64List _fdtblUV = Float64List(64);

  late final _HuffmanTable _ydcHt;
  late final _HuffmanTable _uvdcHt;
  late final _HuffmanTable _yacHt;
  late final _HuffmanTable _uvacHt;

  /// Bit code value for each (value + 32767) in -32767..32767.
  final Int32List _bitcode = Int32List(65535);

  /// Category (bit length) for each (value + 32767) in -32767..32767.
  final Int32List _category = Int32List(65535);

  final Int32List _outputfDCTQuant = Int32List(64);
  final Int32List _du = Int32List(64);

  final Float64List _ydu = Float64List(64);
  final Float64List _udu = Float64List(64);
  final Float64List _vdu = Float64List(64);
  final Int32List _rgbYuvTable = Int32List(2048);

  int? _currentQuality;

  // Output state.
  Uint8List _byteout = Uint8List(0);
  int _byteoutLength = 0;
  int _bytenew = 0;
  int _bytepos = 7;

  /// Creates an encoder with the given [quality] (1..100, default 50;
  /// 0 also selects the default, as in the JS original).
  JpegEncoder([int quality = 50]) {
    _initHuffmanTbl();
    _initCategoryNumber();
    _initRgbYuvTable();
    _setQuality(quality == 0 ? 50 : quality);
  }

  /// Currently configured quality (1..100).
  int get quality => _currentQuality!;

  /// Encodes [rgba] (4 bytes per pixel, row-major, `width * height * 4`
  /// bytes) into a baseline JPEG file.
  ///
  /// When [quality] is given (and non-zero) it replaces the encoder quality
  /// before encoding.
  Uint8List encode(Uint8List rgba, int width, int height, {int? quality}) {
    if (width < 0 || height < 0 || width > 65535 || height > 65535) {
      throw ArgumentError('Invalid JPEG dimensions: ${width}x$height.');
    }
    if (rgba.length < width * height * 4) {
      throw ArgumentError(
        'Not enough pixel data: need ${width * height * 4} bytes.',
      );
    }
    if (quality != null && quality != 0) _setQuality(quality);

    // Initialize bit writer.
    _byteout = Uint8List(1024 + width * height);
    _byteoutLength = 0;
    _bytenew = 0;
    _bytepos = 7;

    // Add JPEG headers.
    _writeWord(0xffd8); // SOI
    _writeAPP0();
    _writeDQT();
    _writeSOF0(width, height);
    _writeDHT();
    _writeSOS();

    // Encode 8x8 macroblocks.
    int dcy = 0;
    int dcu = 0;
    int dcv = 0;

    _bytenew = 0;
    _bytepos = 7;

    final Int32List table = _rgbYuvTable;
    final int quadWidth = width * 4;

    int y = 0;
    while (y < height) {
      int x = 0;
      while (x < quadWidth) {
        final int start = quadWidth * y + x;

        for (int pos = 0; pos < 64; pos++) {
          final int row = pos >> 3; // / 8
          final int col = (pos & 7) * 4; // % 8
          int p = start + row * quadWidth + col;

          if (y + row >= height) {
            // Padding bottom: repeat the last row.
            p -= quadWidth * (y + 1 + row - height);
          }

          if (x + col >= quadWidth) {
            // Padding right: repeat the last column.
            p -= x + col - quadWidth + 4;
          }

          final int r = rgba[p];
          final int g = rgba[p + 1];
          final int b = rgba[p + 2];

          // RGB -> YCbCr through the lookup table.
          _ydu[pos] =
              (((table[r] + table[g + 256] + table[b + 512]) >> 16) - 128)
                  .toDouble();
          _udu[pos] =
              (((table[r + 768] + table[g + 1024] + table[b + 1280]) >> 16) -
                      128)
                  .toDouble();
          _vdu[pos] =
              (((table[r + 1280] + table[g + 1536] + table[b + 1792]) >> 16) -
                      128)
                  .toDouble();
        }

        dcy = _processDU(_ydu, _fdtblY, dcy, _ydcHt, _yacHt);
        dcu = _processDU(_udu, _fdtblUV, dcu, _uvdcHt, _uvacHt);
        dcv = _processDU(_vdu, _fdtblUV, dcv, _uvdcHt, _uvacHt);
        x += 32;
      }
      y += 8;
    }

    // Do the bit alignment of the EOI marker.
    if (_bytepos >= 0) {
      _writeBits((1 << (_bytepos + 1)) - 1, _bytepos + 1);
    }

    _writeWord(0xffd9); // EOI

    return Uint8List.fromList(
      Uint8List.sublistView(_byteout, 0, _byteoutLength),
    );
  }

  // -------------------------------------------------------------------------
  // Table initialization
  // -------------------------------------------------------------------------

  void _setQuality(int quality) {
    final int q = quality < 1 ? 1 : (quality > 100 ? 100 : quality);
    if (_currentQuality == q) return; // Don't recalc if unchanged.

    final int sf = q < 50 ? 5000 ~/ q : 200 - q * 2;
    _initQuantTables(sf);
    _currentQuality = q;
  }

  void _initQuantTables(int sf) {
    for (int i = 0; i < 64; i++) {
      int t = (_yqt[i] * sf + 50) ~/ 100;
      t = t < 1 ? 1 : (t > 255 ? 255 : t);
      _yTable[_zigZag[i]] = t;
    }
    for (int j = 0; j < 64; j++) {
      int u = (_uvqt[j] * sf + 50) ~/ 100;
      u = u < 1 ? 1 : (u > 255 ? 255 : u);
      _uvTable[_zigZag[j]] = u;
    }
    int k = 0;
    for (int row = 0; row < 8; row++) {
      for (int col = 0; col < 8; col++) {
        _fdtblY[k] =
            1.0 / (_yTable[_zigZag[k]] * _aasf[row] * _aasf[col] * 8.0);
        _fdtblUV[k] =
            1.0 / (_uvTable[_zigZag[k]] * _aasf[row] * _aasf[col] * 8.0);
        k++;
      }
    }
  }

  static _HuffmanTable _computeHuffmanTbl(
    List<int> nrcodes,
    List<int> stdTable,
  ) {
    final _HuffmanTable ht = _HuffmanTable();
    int codevalue = 0;
    int posInTable = 0;
    for (int k = 1; k <= 16; k++) {
      for (int j = 1; j <= nrcodes[k]; j++) {
        final int symbol = stdTable[posInTable];
        ht.codes[symbol] = codevalue;
        ht.lengths[symbol] = k;
        posInTable++;
        codevalue++;
      }
      codevalue *= 2;
    }
    return ht;
  }

  void _initHuffmanTbl() {
    _ydcHt = _computeHuffmanTbl(_stdDcLuminanceNrcodes, _stdDcLuminanceValues);
    _uvdcHt =
        _computeHuffmanTbl(_stdDcChrominanceNrcodes, _stdDcChrominanceValues);
    _yacHt = _computeHuffmanTbl(_stdAcLuminanceNrcodes, _stdAcLuminanceValues);
    _uvacHt =
        _computeHuffmanTbl(_stdAcChrominanceNrcodes, _stdAcChrominanceValues);
  }

  void _initCategoryNumber() {
    int nrlower = 1;
    int nrupper = 2;
    for (int cat = 1; cat <= 15; cat++) {
      // Positive numbers.
      for (int nr = nrlower; nr < nrupper; nr++) {
        _category[32767 + nr] = cat;
        _bitcode[32767 + nr] = nr;
      }
      // Negative numbers.
      for (int nrneg = -(nrupper - 1); nrneg <= -nrlower; nrneg++) {
        _category[32767 + nrneg] = cat;
        _bitcode[32767 + nrneg] = nrupper - 1 + nrneg;
      }
      nrlower <<= 1;
      nrupper <<= 1;
    }
  }

  void _initRgbYuvTable() {
    for (int i = 0; i < 256; i++) {
      _rgbYuvTable[i] = 19595 * i;
      _rgbYuvTable[i + 256] = 38470 * i;
      _rgbYuvTable[i + 512] = 7471 * i + 0x8000;
      _rgbYuvTable[i + 768] = -11059 * i;
      _rgbYuvTable[i + 1024] = -21709 * i;
      _rgbYuvTable[i + 1280] = 32768 * i + 0x807fff;
      _rgbYuvTable[i + 1536] = -27439 * i;
      _rgbYuvTable[i + 1792] = -5329 * i;
    }
  }

  // -------------------------------------------------------------------------
  // IO
  // -------------------------------------------------------------------------

  void _writeBits(int value, int length) {
    int posval = length - 1;
    while (posval >= 0) {
      if ((value & (1 << posval)) != 0) {
        _bytenew |= 1 << _bytepos;
      }
      posval--;
      _bytepos--;
      if (_bytepos < 0) {
        if (_bytenew == 0xff) {
          _writeByte(0xff);
          _writeByte(0); // Byte stuffing.
        } else {
          _writeByte(_bytenew);
        }
        _bytepos = 7;
        _bytenew = 0;
      }
    }
  }

  void _writeHuffman(_HuffmanTable table, int symbol) {
    _writeBits(table.codes[symbol], table.lengths[symbol]);
  }

  void _writeByte(int value) {
    if (_byteoutLength == _byteout.length) {
      final Uint8List grown = Uint8List(_byteout.length * 2 + 1024);
      grown.setRange(0, _byteoutLength, _byteout);
      _byteout = grown;
    }
    _byteout[_byteoutLength++] = value;
  }

  void _writeWord(int value) {
    _writeByte((value >> 8) & 0xff);
    _writeByte(value & 0xff);
  }

  // -------------------------------------------------------------------------
  // DCT & quantization core
  // -------------------------------------------------------------------------

  /// Forward AAN DCT (in place on [data]) followed by quantization with
  /// [fdtbl]; returns the quantized coefficients.
  Int32List _fDCTQuant(Float64List data, Float64List fdtbl) {
    // Pass 1: process rows.
    int dataOff = 0;
    for (int i = 0; i < 8; ++i) {
      final double d0 = data[dataOff];
      final double d1 = data[dataOff + 1];
      final double d2 = data[dataOff + 2];
      final double d3 = data[dataOff + 3];
      final double d4 = data[dataOff + 4];
      final double d5 = data[dataOff + 5];
      final double d6 = data[dataOff + 6];
      final double d7 = data[dataOff + 7];

      final double tmp0 = d0 + d7;
      final double tmp7 = d0 - d7;
      final double tmp1 = d1 + d6;
      final double tmp6 = d1 - d6;
      final double tmp2 = d2 + d5;
      final double tmp5 = d2 - d5;
      final double tmp3 = d3 + d4;
      final double tmp4 = d3 - d4;

      // Even part.
      double tmp10 = tmp0 + tmp3; // phase 2
      final double tmp13 = tmp0 - tmp3;
      double tmp11 = tmp1 + tmp2;
      double tmp12 = tmp1 - tmp2;

      data[dataOff] = tmp10 + tmp11; // phase 3
      data[dataOff + 4] = tmp10 - tmp11;

      final double z1 = (tmp12 + tmp13) * 0.707106781; // c4
      data[dataOff + 2] = tmp13 + z1; // phase 5
      data[dataOff + 6] = tmp13 - z1;

      // Odd part.
      tmp10 = tmp4 + tmp5; // phase 2
      tmp11 = tmp5 + tmp6;
      tmp12 = tmp6 + tmp7;

      // The rotator is modified from fig 4-8 to avoid extra negations.
      final double z5 = (tmp10 - tmp12) * 0.382683433; // c6
      final double z2 = 0.5411961 * tmp10 + z5; // c2-c6
      final double z4 = 1.306562965 * tmp12 + z5; // c2+c6
      final double z3 = tmp11 * 0.707106781; // c4

      final double z11 = tmp7 + z3; // phase 5
      final double z13 = tmp7 - z3;

      data[dataOff + 5] = z13 + z2; // phase 6
      data[dataOff + 3] = z13 - z2;
      data[dataOff + 1] = z11 + z4;
      data[dataOff + 7] = z11 - z4;

      dataOff += 8; // Advance pointer to next row.
    }

    // Pass 2: process columns.
    dataOff = 0;
    for (int i = 0; i < 8; ++i) {
      final double d0 = data[dataOff];
      final double d1 = data[dataOff + 8];
      final double d2 = data[dataOff + 16];
      final double d3 = data[dataOff + 24];
      final double d4 = data[dataOff + 32];
      final double d5 = data[dataOff + 40];
      final double d6 = data[dataOff + 48];
      final double d7 = data[dataOff + 56];

      final double tmp0p2 = d0 + d7;
      final double tmp7p2 = d0 - d7;
      final double tmp1p2 = d1 + d6;
      final double tmp6p2 = d1 - d6;
      final double tmp2p2 = d2 + d5;
      final double tmp5p2 = d2 - d5;
      final double tmp3p2 = d3 + d4;
      final double tmp4p2 = d3 - d4;

      // Even part.
      double tmp10p2 = tmp0p2 + tmp3p2; // phase 2
      final double tmp13p2 = tmp0p2 - tmp3p2;
      double tmp11p2 = tmp1p2 + tmp2p2;
      double tmp12p2 = tmp1p2 - tmp2p2;

      data[dataOff] = tmp10p2 + tmp11p2; // phase 3
      data[dataOff + 32] = tmp10p2 - tmp11p2;

      final double z1p2 = (tmp12p2 + tmp13p2) * 0.707106781; // c4
      data[dataOff + 16] = tmp13p2 + z1p2; // phase 5
      data[dataOff + 48] = tmp13p2 - z1p2;

      // Odd part.
      tmp10p2 = tmp4p2 + tmp5p2; // phase 2
      tmp11p2 = tmp5p2 + tmp6p2;
      tmp12p2 = tmp6p2 + tmp7p2;

      // The rotator is modified from fig 4-8 to avoid extra negations.
      final double z5p2 = (tmp10p2 - tmp12p2) * 0.382683433; // c6
      final double z2p2 = 0.5411961 * tmp10p2 + z5p2; // c2-c6
      final double z4p2 = 1.306562965 * tmp12p2 + z5p2; // c2+c6
      final double z3p2 = tmp11p2 * 0.707106781; // c4

      final double z11p2 = tmp7p2 + z3p2; // phase 5
      final double z13p2 = tmp7p2 - z3p2;

      data[dataOff + 40] = z13p2 + z2p2; // phase 6
      data[dataOff + 24] = z13p2 - z2p2;
      data[dataOff + 8] = z11p2 + z4p2;
      data[dataOff + 56] = z11p2 - z4p2;

      dataOff++; // Advance pointer to next column.
    }

    // Quantize/descale the coefficients and round to nearest integer.
    for (int i = 0; i < 64; ++i) {
      final double q = data[i] * fdtbl[i];
      _outputfDCTQuant[i] = q > 0.0 ? (q + 0.5).toInt() : (q - 0.5).toInt();
    }
    return _outputfDCTQuant;
  }

  // -------------------------------------------------------------------------
  // Markers
  // -------------------------------------------------------------------------

  void _writeAPP0() {
    _writeWord(0xffe0); // marker
    _writeWord(16); // length
    _writeByte(0x4a); // J
    _writeByte(0x46); // F
    _writeByte(0x49); // I
    _writeByte(0x46); // F
    _writeByte(0); // = "JFIF",'\0'
    _writeByte(1); // versionhi
    _writeByte(1); // versionlo
    _writeByte(0); // xyunits
    _writeWord(1); // xdensity
    _writeWord(1); // ydensity
    _writeByte(0); // thumbnwidth
    _writeByte(0); // thumbnheight
  }

  void _writeSOF0(int width, int height) {
    _writeWord(0xffc0); // marker
    _writeWord(17); // length, truecolor YUV JPG
    _writeByte(8); // precision
    _writeWord(height);
    _writeWord(width);
    _writeByte(3); // nrofcomponents
    _writeByte(1); // IdY
    _writeByte(0x11); // HVY
    _writeByte(0); // QTY
    _writeByte(2); // IdU
    _writeByte(0x11); // HVU
    _writeByte(1); // QTU
    _writeByte(3); // IdV
    _writeByte(0x11); // HVV
    _writeByte(1); // QTV
  }

  void _writeDQT() {
    _writeWord(0xffdb); // marker
    _writeWord(132); // length
    _writeByte(0);
    for (int i = 0; i < 64; i++) {
      _writeByte(_yTable[i]);
    }
    _writeByte(1);
    for (int j = 0; j < 64; j++) {
      _writeByte(_uvTable[j]);
    }
  }

  void _writeDHT() {
    _writeWord(0xffc4); // marker
    _writeWord(0x01a2); // length

    _writeByte(0); // HTYDCinfo
    for (int i = 0; i < 16; i++) {
      _writeByte(_stdDcLuminanceNrcodes[i + 1]);
    }
    for (int j = 0; j <= 11; j++) {
      _writeByte(_stdDcLuminanceValues[j]);
    }

    _writeByte(0x10); // HTYACinfo
    for (int k = 0; k < 16; k++) {
      _writeByte(_stdAcLuminanceNrcodes[k + 1]);
    }
    for (int l = 0; l <= 161; l++) {
      _writeByte(_stdAcLuminanceValues[l]);
    }

    _writeByte(1); // HTUDCinfo
    for (int m = 0; m < 16; m++) {
      _writeByte(_stdDcChrominanceNrcodes[m + 1]);
    }
    for (int n = 0; n <= 11; n++) {
      _writeByte(_stdDcChrominanceValues[n]);
    }

    _writeByte(0x11); // HTUACinfo
    for (int o = 0; o < 16; o++) {
      _writeByte(_stdAcChrominanceNrcodes[o + 1]);
    }
    for (int p = 0; p <= 161; p++) {
      _writeByte(_stdAcChrominanceValues[p]);
    }
  }

  void _writeSOS() {
    _writeWord(0xffda); // marker
    _writeWord(12); // length
    _writeByte(3); // nrofcomponents
    _writeByte(1); // IdY
    _writeByte(0); // HTY
    _writeByte(2); // IdU
    _writeByte(0x11); // HTU
    _writeByte(3); // IdV
    _writeByte(0x11); // HTV
    _writeByte(0); // Ss
    _writeByte(0x3f); // Se
    _writeByte(0); // Bf
  }

  // -------------------------------------------------------------------------
  // Block encoding
  // -------------------------------------------------------------------------

  /// Transforms, quantizes and Huffman-encodes one 8x8 data unit; returns
  /// the new DC predictor.
  int _processDU(
    Float64List cdu,
    Float64List fdtbl,
    int dc,
    _HuffmanTable htdc,
    _HuffmanTable htac,
  ) {
    final Int32List duDct = _fDCTQuant(cdu, fdtbl);
    final Int32List du = _du;
    // ZigZag reorder.
    for (int j = 0; j < 64; ++j) {
      du[_zigZag[j]] = duDct[j];
    }
    final int diff = du[0] - dc;
    final int newDc = du[0];

    // Encode DC.
    if (diff == 0) {
      _writeHuffman(htdc, 0); // Diff might be 0.
    } else {
      final int pos = 32767 + diff;
      _writeHuffman(htdc, _category[pos]);
      _writeBits(_bitcode[pos], _category[pos]);
    }

    // Encode ACs.
    int end0pos = 63;
    while (end0pos > 0 && du[end0pos] == 0) {
      end0pos--;
    }
    // end0pos = first element in reverse order != 0.
    if (end0pos == 0) {
      _writeHuffman(htac, 0x00); // EOB
      return newDc;
    }
    int i = 1;
    while (i <= end0pos) {
      final int startpos = i;
      while (du[i] == 0 && i <= end0pos) {
        ++i;
      }
      int nrzeroes = i - startpos;
      if (nrzeroes >= 16) {
        final int lng = nrzeroes >> 4;
        for (int nrmarker = 1; nrmarker <= lng; ++nrmarker) {
          _writeHuffman(htac, 0xf0); // M16zeroes
        }
        nrzeroes = nrzeroes & 0xf;
      }
      final int pos = 32767 + du[i];
      _writeHuffman(htac, (nrzeroes << 4) + _category[pos]);
      _writeBits(_bitcode[pos], _category[pos]);
      i++;
    }
    if (end0pos != 63) {
      _writeHuffman(htac, 0x00); // EOB
    }
    return newDc;
  }
}

/// Huffman code table indexed by symbol (0..255).
class _HuffmanTable {
  /// Code value for each symbol.
  final Int32List codes = Int32List(256);

  /// Code length in bits for each symbol (0 = unused).
  final Int32List lengths = Int32List(256);
}

// ===========================================================================
// Static tables
// ===========================================================================

const List<int> _zigZag = <int>[
  0, 1, 5, 6, 14, 15, 27, 28, //
  2, 4, 7, 13, 16, 26, 29, 42, //
  3, 8, 12, 17, 25, 30, 41, 43, //
  9, 11, 18, 24, 31, 40, 44, 53, //
  10, 19, 23, 32, 39, 45, 52, 54, //
  20, 22, 33, 38, 46, 51, 55, 60, //
  21, 34, 37, 47, 50, 56, 59, 61, //
  35, 36, 48, 49, 57, 58, 62, 63, //
];

/// Base luminance quantization table (JPEG Annex K.1).
const List<int> _yqt = <int>[
  16, 11, 10, 16, 24, 40, 51, 61, //
  12, 12, 14, 19, 26, 58, 60, 55, //
  14, 13, 16, 24, 40, 57, 69, 56, //
  14, 17, 22, 29, 51, 87, 80, 62, //
  18, 22, 37, 56, 68, 109, 103, 77, //
  24, 35, 55, 64, 81, 104, 113, 92, //
  49, 64, 78, 87, 103, 121, 120, 101, //
  72, 92, 95, 98, 112, 100, 103, 99, //
];

/// Base chrominance quantization table (JPEG Annex K.2).
const List<int> _uvqt = <int>[
  17, 18, 24, 47, 99, 99, 99, 99, //
  18, 21, 26, 66, 99, 99, 99, 99, //
  24, 26, 56, 99, 99, 99, 99, 99, //
  47, 66, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, //
];

/// AAN DCT scale factors.
const List<double> _aasf = <double>[
  1.0, 1.387039845, 1.306562965, 1.175875602, //
  1.0, 0.785694958, 0.5411961, 0.275899379, //
];

const List<int> _stdDcLuminanceNrcodes = <int>[
  0, 0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, //
];

const List<int> _stdDcLuminanceValues = <int>[
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, //
];

const List<int> _stdAcLuminanceNrcodes = <int>[
  0, 0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d, //
];

const List<int> _stdAcLuminanceValues = <int>[
  0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, //
  0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07, //
  0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, //
  0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0, //
  0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0a, 0x16, //
  0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28, //
  0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, //
  0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, //
  0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, //
  0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, //
  0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, //
  0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, //
  0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, //
  0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, //
  0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, //
  0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5, //
  0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, //
  0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2, //
  0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, //
  0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, //
  0xf9, 0xfa, //
];

const List<int> _stdDcChrominanceNrcodes = <int>[
  0, 0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, //
];

const List<int> _stdDcChrominanceValues = <int>[
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, //
];

const List<int> _stdAcChrominanceNrcodes = <int>[
  0, 0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77, //
];

const List<int> _stdAcChrominanceValues = <int>[
  0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, //
  0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71, //
  0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91, //
  0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0, //
  0x15, 0x62, 0x72, 0xd1, 0x0a, 0x16, 0x24, 0x34, //
  0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26, //
  0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38, //
  0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, //
  0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, //
  0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, //
  0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, //
  0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87, //
  0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, //
  0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, //
  0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, //
  0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, //
  0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, //
  0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, //
  0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, //
  0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, //
  0xf9, 0xfa, //
];
