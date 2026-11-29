import 'dart:typed_data';

import 'webp_tables.dart';

/// VP8L (WebP lossless) bitstream decoder — Dart port.
///
/// Decodes a VP8L image stream into ARGB pixels (one `0xAARRGGBB` value per
/// pixel, stored in a [Uint32List]). Also used to decode losslessly
/// compressed `ALPH` chunks (alpha planes are stored in the green channel of
/// a header-less VP8L stream).
///
/// Ported from the VP8L part of libs/WebPDecoder.js of jsPDF (libwebpjs, a
/// transpilation of Google's libwebp) and written against the WebP lossless
/// specification (RFC 9649).
///
/// All arithmetic is kept within 32 bits and avoids results that would be
/// interpreted differently by the Dart VM (64-bit ints) and dart2js (bitwise
/// operators yield unsigned 32-bit values), so decoding is bit-identical on
/// both platforms.
class Vp8lDecoder {
  final _Vp8lBitReader _br;

  /// Scratch buffer used while building Huffman lookup tables.
  final Int32List _huffScratch = Int32List(1 << 16);

  /// Scratch buffer holding symbols sorted by code length.
  final Int32List _sortedScratch = Int32List(_kMaxAlphabetSize);

  /// Creates a decoder reading the VP8L bitstream in
  /// `data[offset .. offset + length)`.
  Vp8lDecoder(Uint8List data, int offset, int length)
      : _br = _Vp8lBitReader(data, offset, offset + length);

  /// VP8L signature byte that starts a `VP8L` chunk payload.
  static const int signature = 0x2f;

  /// Reads the 5-byte VP8L header at `data[offset]` without decoding.
  ///
  /// Returns `[width, height, alphaIsUsed]` or `null` when the header is not
  /// a valid VP8L header.
  static List<int>? readHeader(Uint8List data, int offset, int length) {
    if (length < 5 || offset + 5 > data.length) return null;
    if (data[offset] != signature) return null;
    final int bits = data[offset + 1] |
        (data[offset + 2] << 8) |
        (data[offset + 3] << 16) |
        ((data[offset + 4] & 0xff) << 24);
    final int width = (bits & 0x3fff) + 1;
    final int height = ((bits >> 14) & 0x3fff) + 1;
    final int alpha = (bits >> 28) & 1;
    final int version = (bits >> 29) & 7;
    if (version != 0) return null;
    return <int>[width, height, alpha];
  }

  /// Decodes a complete VP8L image (with its 5-byte header).
  ///
  /// Returns the ARGB pixels; [lastWidth] / [lastHeight] hold the dimensions.
  Uint32List decodeImage() {
    if (_br.readBits(8) != signature) {
      throw const FormatException('WebP: invalid VP8L signature.');
    }
    final int width = _br.readBits(14) + 1;
    final int height = _br.readBits(14) + 1;
    _br.readBits(1); // alpha_is_used hint (informative only)
    if (_br.readBits(3) != 0) {
      throw const FormatException('WebP: unsupported VP8L version.');
    }
    return decodeHeaderless(width, height);
  }

  /// Width of the image produced by the last decode call.
  int lastWidth = 0;

  /// Height of the image produced by the last decode call.
  int lastHeight = 0;

  /// Decodes a VP8L image stream without header, with known dimensions.
  ///
  /// This is the form used by losslessly compressed `ALPH` chunks.
  Uint32List decodeHeaderless(int width, int height) {
    lastWidth = width;
    lastHeight = height;
    final List<_Transform> transforms = <_Transform>[];
    int xsize = width;
    int seenTypes = 0;
    while (_br.readBits(1) == 1) {
      final int type = _br.readBits(2);
      if ((seenTypes & (1 << type)) != 0) {
        throw const FormatException('WebP: duplicated VP8L transform.');
      }
      seenTypes |= 1 << type;
      final _Transform t = _readTransform(type, xsize, height);
      transforms.add(t);
      xsize = t.codedXSize;
    }
    Uint32List pixels = _decodeImageStream(xsize, height, true);
    _br.checkNotTruncated();
    for (int i = transforms.length - 1; i >= 0; --i) {
      pixels = transforms[i].inverse(pixels, height);
    }
    return pixels;
  }

  // ---------------------------------------------------------------------------
  // Transforms
  // ---------------------------------------------------------------------------

  _Transform _readTransform(int type, int xsize, int ysize) {
    switch (type) {
      case _kPredictorTransform:
      case _kCrossColorTransform:
        final int bits = _br.readBits(3) + 2;
        final int bw = _subSampleSize(xsize, bits);
        final int bh = _subSampleSize(ysize, bits);
        final Uint32List data = _decodeImageStream(bw, bh, false);
        return _Transform(type, xsize, xsize, bits, data);
      case _kSubtractGreenTransform:
        return _Transform(type, xsize, xsize, 0, null);
      default: // color indexing
        final int numColors = _br.readBits(8) + 1;
        final int bits = numColors > 16
            ? 0
            : numColors > 4
                ? 1
                : numColors > 2
                    ? 2
                    : 3;
        final Uint32List raw = _decodeImageStream(numColors, 1, false);
        final Uint32List palette = Uint32List(256);
        palette[0] = raw[0];
        for (int i = 1; i < numColors; ++i) {
          palette[i] = _addPixels(raw[i], palette[i - 1]);
        }
        return _Transform(
            type, xsize, _subSampleSize(xsize, bits), bits, palette);
    }
  }

  // ---------------------------------------------------------------------------
  // Entropy-coded image
  // ---------------------------------------------------------------------------

  Uint32List _decodeImageStream(int xsize, int ysize, bool isLevel0) {
    // Color cache.
    int cacheBits = 0;
    if (_br.readBits(1) == 1) {
      cacheBits = _br.readBits(4);
      if (cacheBits < 1 || cacheBits > _kMaxCacheBits) {
        throw const FormatException('WebP: invalid VP8L color cache size.');
      }
    }

    // Meta prefix codes (entropy image), only at the top level.
    int huffmanBits = 0;
    int huffmanXSize = 0;
    Uint32List? huffmanImage;
    int numGroups = 1;
    if (isLevel0 && _br.readBits(1) == 1) {
      huffmanBits = _br.readBits(3) + 2;
      huffmanXSize = _subSampleSize(xsize, huffmanBits);
      final int hh = _subSampleSize(ysize, huffmanBits);
      huffmanImage = _decodeImageStream(huffmanXSize, hh, false);
      for (int i = 0; i < huffmanImage.length; ++i) {
        final int group = (huffmanImage[i] >> 8) & 0xffff;
        huffmanImage[i] = group;
        if (group >= numGroups) numGroups = group + 1;
      }
    }

    final int cacheSize = cacheBits > 0 ? 1 << cacheBits : 0;
    final List<List<Int32List>> groups = List<List<Int32List>>.generate(
      numGroups,
      (int _) => <Int32List>[
        _readHuffmanCode(_kNumLiteralCodes + _kNumLengthCodes + cacheSize),
        _readHuffmanCode(_kNumLiteralCodes),
        _readHuffmanCode(_kNumLiteralCodes),
        _readHuffmanCode(_kNumLiteralCodes),
        _readHuffmanCode(_kNumDistanceCodes),
      ],
      growable: false,
    );

    return _decodeImageData(xsize, ysize, groups, huffmanImage, huffmanBits,
        huffmanXSize, cacheBits);
  }

  Uint32List _decodeImageData(
    int width,
    int height,
    List<List<Int32List>> groups,
    Uint32List? huffmanImage,
    int huffmanBits,
    int huffmanXSize,
    int cacheBits,
  ) {
    final _Vp8lBitReader br = _br;
    final int total = width * height;
    final Uint32List data = Uint32List(total);
    final Uint32List? cache = cacheBits > 0 ? Uint32List(1 << cacheBits) : null;
    final int cacheShift = 32 - cacheBits;
    final int lenCodeLimit = _kNumLiteralCodes + _kNumLengthCodes;
    final int mask = huffmanImage == null ? -1 : (1 << huffmanBits) - 1;

    int pos = 0;
    int col = 0;
    int row = 0;
    List<Int32List> group =
        _groupFor(groups, huffmanImage, huffmanBits, huffmanXSize, 0, 0);

    while (pos < total) {
      if (huffmanImage != null && (col & mask) == 0) {
        group = _groupFor(
            groups, huffmanImage, huffmanBits, huffmanXSize, col, row);
      }
      final int code = _readSymbol(group[0], br);
      if (code < _kNumLiteralCodes) {
        final int red = _readSymbol(group[1], br);
        final int blue = _readSymbol(group[2], br);
        final int alpha = _readSymbol(group[3], br);
        final int argb = (alpha << 24) | (red << 16) | (code << 8) | blue;
        data[pos++] = argb;
        if (cache != null) cache[_hashPixel(argb, cacheShift)] = argb;
        if (++col >= width) {
          col = 0;
          ++row;
        }
      } else if (code < lenCodeLimit) {
        final int length = _getCopyDistance(code - _kNumLiteralCodes, br);
        final int distSymbol = _readSymbol(group[4], br);
        final int distCode = _getCopyDistance(distSymbol, br);
        final int dist = _planeCodeToDistance(width, distCode);
        if (pos < dist || total - pos < length) {
          throw const FormatException('WebP: invalid VP8L backward reference.');
        }
        for (int i = 0; i < length; ++i) {
          final int argb = data[pos - dist];
          data[pos++] = argb;
          if (cache != null) cache[_hashPixel(argb, cacheShift)] = argb;
        }
        col += length;
        while (col >= width) {
          col -= width;
          ++row;
        }
        if (pos < total && huffmanImage != null && (col & mask) != 0) {
          group = _groupFor(
              groups, huffmanImage, huffmanBits, huffmanXSize, col, row);
        }
      } else {
        final int key = code - lenCodeLimit;
        if (cache == null || key >= cache.length) {
          throw const FormatException('WebP: invalid VP8L color cache code.');
        }
        final int argb = cache[key];
        data[pos++] = argb;
        cache[_hashPixel(argb, cacheShift)] = argb;
        if (++col >= width) {
          col = 0;
          ++row;
        }
      }
    }
    return data;
  }

  static List<Int32List> _groupFor(
    List<List<Int32List>> groups,
    Uint32List? huffmanImage,
    int bits,
    int xsize,
    int x,
    int y,
  ) {
    if (huffmanImage == null) return groups[0];
    return groups[huffmanImage[xsize * (y >> bits) + (x >> bits)]];
  }

  /// Color cache hash: `(0x1e35a7bd * argb) >>> shift` computed with an exact
  /// 32-bit multiplication on both the VM and the web.
  static int _hashPixel(int argb, int shift) {
    final int lo = argb * 0xa7bd; // < 2^48, exact in doubles
    final int hi = ((argb * 0x1e35) & 0xffff) << 16;
    return ((lo + hi) & 0xffffffff) >> shift;
  }

  static int _getCopyDistance(int symbol, _Vp8lBitReader br) {
    if (symbol < 4) return symbol + 1;
    final int extraBits = (symbol - 2) >> 1;
    final int offset = (2 + (symbol & 1)) << extraBits;
    return offset + br.readBits(extraBits) + 1;
  }

  static int _planeCodeToDistance(int xsize, int planeCode) {
    if (planeCode > _kCodeToPlaneCodes) return planeCode - _kCodeToPlaneCodes;
    final int distCode = kVp8lCodeToPlane[planeCode - 1];
    final int yoffset = distCode >> 4;
    final int xoffset = 8 - (distCode & 0xf);
    final int dist = yoffset * xsize + xoffset;
    return dist >= 1 ? dist : 1;
  }

  // ---------------------------------------------------------------------------
  // Huffman codes
  // ---------------------------------------------------------------------------

  Int32List _readHuffmanCode(int alphabetSize) {
    final Int32List codeLengths = Int32List(alphabetSize);
    final bool simple = _br.readBits(1) == 1;
    if (simple) {
      final int numSymbols = _br.readBits(1) + 1;
      final int firstSymbolLenCode = _br.readBits(1);
      final int first = _br.readBits(firstSymbolLenCode == 0 ? 1 : 8);
      if (first >= alphabetSize) {
        throw const FormatException('WebP: invalid VP8L simple code.');
      }
      codeLengths[first] = 1;
      if (numSymbols == 2) {
        final int second = _br.readBits(8);
        if (second >= alphabetSize) {
          throw const FormatException('WebP: invalid VP8L simple code.');
        }
        codeLengths[second] = 1;
      }
    } else {
      final Int32List codeLengthCodeLengths = Int32List(_kNumCodeLengthCodes);
      final int numCodes = _br.readBits(4) + 4;
      if (numCodes > _kNumCodeLengthCodes) {
        throw const FormatException('WebP: invalid VP8L code lengths.');
      }
      for (int i = 0; i < numCodes; ++i) {
        codeLengthCodeLengths[_kCodeLengthCodeOrder[i]] = _br.readBits(3);
      }
      _readHuffmanCodeLengths(codeLengthCodeLengths, alphabetSize, codeLengths);
    }
    final Int32List? table =
        _buildHuffmanTable(_kHuffmanTableBits, codeLengths);
    if (table == null) {
      throw const FormatException('WebP: invalid VP8L Huffman code.');
    }
    return table;
  }

  void _readHuffmanCodeLengths(
    Int32List codeLengthCodeLengths,
    int numSymbols,
    Int32List codeLengths,
  ) {
    final Int32List? table =
        _buildHuffmanTable(_kLengthsTableBits, codeLengthCodeLengths);
    if (table == null) {
      throw const FormatException('WebP: invalid VP8L code length code.');
    }
    int maxSymbol;
    if (_br.readBits(1) == 1) {
      final int lengthNBits = 2 + 2 * _br.readBits(3);
      maxSymbol = 2 + _br.readBits(lengthNBits);
      if (maxSymbol > numSymbols) {
        throw const FormatException('WebP: invalid VP8L max symbol.');
      }
    } else {
      maxSymbol = numSymbols;
    }

    int symbol = 0;
    int prevCodeLen = _kDefaultCodeLength;
    while (symbol < numSymbols) {
      if (maxSymbol-- == 0) break;
      _br.fill();
      final int entry = table[_br.peek(_kLengthsTableBits)];
      _br.skip(entry >> 16);
      final int codeLen = entry & 0xffff;
      if (codeLen < _kCodeLengthLiterals) {
        codeLengths[symbol++] = codeLen;
        if (codeLen != 0) prevCodeLen = codeLen;
      } else {
        final bool usePrev = codeLen == _kCodeLengthRepeatCode;
        final int slot = codeLen - _kCodeLengthLiterals;
        int repeat = _br.readBits(_kCodeLengthExtraBits[slot]) +
            _kCodeLengthRepeatOffsets[slot];
        if (symbol + repeat > numSymbols) {
          throw const FormatException('WebP: invalid VP8L code lengths.');
        }
        final int length = usePrev ? prevCodeLen : 0;
        while (repeat-- > 0) {
          codeLengths[symbol++] = length;
        }
      }
    }
  }

  /// Builds a two-level Huffman lookup table (libwebp `BuildHuffmanTable`).
  ///
  /// Each entry packs `(bits << 16) | value`. Root entries whose `bits`
  /// exceed [rootBits] point to a second-level table located at
  /// `index + value`. Returns `null` for invalid (over/under-subscribed)
  /// codes.
  Int32List? _buildHuffmanTable(int rootBits, Int32List codeLengths) {
    final int codeLengthsSize = codeLengths.length;
    final Int32List count = Int32List(_kMaxAllowedCodeLength + 1);
    final Int32List offset = Int32List(_kMaxAllowedCodeLength + 1);
    final Int32List sorted = _sortedScratch;
    final Int32List table = _huffScratch;

    for (int symbol = 0; symbol < codeLengthsSize; ++symbol) {
      final int len = codeLengths[symbol];
      if (len > _kMaxAllowedCodeLength) return null;
      ++count[len];
    }
    if (count[0] == codeLengthsSize) return null;

    offset[1] = 0;
    for (int len = 1; len < _kMaxAllowedCodeLength; ++len) {
      if (count[len] > (1 << len)) return null;
      offset[len + 1] = offset[len] + count[len];
    }
    for (int symbol = 0; symbol < codeLengthsSize; ++symbol) {
      final int len = codeLengths[symbol];
      if (len > 0) sorted[offset[len]++] = symbol;
    }

    int totalSize = 1 << rootBits;

    // Special case: code with only one value.
    if (offset[_kMaxAllowedCodeLength] == 1) {
      final Int32List single = Int32List(totalSize);
      single.fillRange(0, totalSize, sorted[0]); // bits = 0
      return single;
    }

    int low = -1;
    final int mask = totalSize - 1;
    int key = 0;
    int numNodes = 1;
    int numOpen = 1;
    int tableBits = rootBits;
    int tableSize = 1 << tableBits;
    int tableOff = 0;
    int symbol = 0;

    // Fill the root table.
    int step = 2;
    for (int len = 1; len <= rootBits; ++len, step <<= 1) {
      numOpen <<= 1;
      numNodes += numOpen;
      numOpen -= count[len];
      if (numOpen < 0) return null;
      for (; count[len] > 0; --count[len]) {
        _replicate(table, key, step, tableSize, (len << 16) | sorted[symbol++]);
        key = _getNextKey(key, len);
      }
    }

    // Fill the second-level tables and link them from the root table.
    step = 2;
    for (int len = rootBits + 1;
        len <= _kMaxAllowedCodeLength;
        ++len, step <<= 1) {
      numOpen <<= 1;
      numNodes += numOpen;
      numOpen -= count[len];
      if (numOpen < 0) return null;
      for (; count[len] > 0; --count[len]) {
        if ((key & mask) != low) {
          tableOff += tableSize;
          tableBits = _nextTableBitSize(count, len, rootBits);
          tableSize = 1 << tableBits;
          totalSize += tableSize;
          low = key & mask;
          table[low] = ((tableBits + rootBits) << 16) | (tableOff - low);
        }
        _replicate(table, tableOff + (key >> rootBits), step, tableSize,
            ((len - rootBits) << 16) | sorted[symbol++]);
        key = _getNextKey(key, len);
      }
    }

    if (numNodes != 2 * offset[_kMaxAllowedCodeLength] - 1) return null;
    return Int32List.fromList(Int32List.sublistView(table, 0, totalSize));
  }

  static void _replicate(
      Int32List table, int base, int step, int end, int code) {
    do {
      end -= step;
      table[base + end] = code;
    } while (end > 0);
  }

  static int _getNextKey(int key, int len) {
    int step = 1 << (len - 1);
    while ((key & step) != 0) {
      step >>= 1;
    }
    return step != 0 ? (key & (step - 1)) + step : key;
  }

  static int _nextTableBitSize(Int32List count, int len, int rootBits) {
    int left = 1 << (len - rootBits);
    while (len < _kMaxAllowedCodeLength) {
      left -= count[len];
      if (left <= 0) break;
      ++len;
      left <<= 1;
    }
    return len - rootBits;
  }

  static int _readSymbol(Int32List table, _Vp8lBitReader br) {
    br.fill();
    int index = br.peek(_kHuffmanTableBits);
    int entry = table[index];
    final int nbits = (entry >> 16) - _kHuffmanTableBits;
    if (nbits > 0) {
      br.skip(_kHuffmanTableBits);
      index += (entry & 0xffff) + br.peek(nbits);
      entry = table[index];
    }
    br.skip(entry >> 16);
    return entry & 0xffff;
  }
}

/// Per-channel addition modulo 256 of two ARGB pixels.
int _addPixels(int a, int b) {
  final int alphaAndGreen = (a & 0xff00ff00) + (b & 0xff00ff00);
  final int redAndBlue = (a & 0x00ff00ff) + (b & 0x00ff00ff);
  return (alphaAndGreen & 0xff00ff00) | (redAndBlue & 0x00ff00ff);
}

/// Arithmetic (sign-preserving) right shift, identical on the VM and the web.
///
/// dart2js treats the operand of `>>` as an unsigned 32-bit value, so a
/// negative number must never be shifted directly.
int _asr(int v, int n) => v >= 0 ? v >> n : -((-v - 1) >> n) - 1;

int _subSampleSize(int size, int bits) => (size + (1 << bits) - 1) >> bits;

/// A VP8L image transform read from the bitstream.
class _Transform {
  final int type;

  /// Width of the image produced by the inverse transform.
  final int xsize;

  /// Width of the image consumed by the inverse transform.
  final int codedXSize;

  final int bits;
  final Uint32List? data;

  _Transform(this.type, this.xsize, this.codedXSize, this.bits, this.data);

  Uint32List inverse(Uint32List pixels, int height) {
    switch (type) {
      case _kPredictorTransform:
        _inversePredictor(pixels, height);
        return pixels;
      case _kCrossColorTransform:
        _inverseCrossColor(pixels, height);
        return pixels;
      case _kSubtractGreenTransform:
        for (int i = 0; i < pixels.length; ++i) {
          final int argb = pixels[i];
          final int green = (argb >> 8) & 0xff;
          final int redBlue =
              ((argb & 0x00ff00ff) + ((green << 16) | green)) & 0x00ff00ff;
          pixels[i] = (argb & 0xff00ff00) | redBlue;
        }
        return pixels;
      default:
        return _inverseColorIndexing(pixels, height);
    }
  }

  void _inversePredictor(Uint32List p, int height) {
    final int width = xsize;
    final Uint32List modes = data!;
    final int tilesPerRow = _subSampleSize(width, bits);
    // First row: black for the first pixel, then left prediction.
    p[0] = _addPixels(p[0], 0xff000000);
    for (int x = 1; x < width; ++x) {
      p[x] = _addPixels(p[x], p[x - 1]);
    }
    for (int y = 1; y < height; ++y) {
      final int row = y * width;
      final int tileRow = (y >> bits) * tilesPerRow;
      p[row] = _addPixels(p[row], p[row - width]);
      for (int x = 1; x < width; ++x) {
        final int i = row + x;
        final int mode = (modes[tileRow + (x >> bits)] >> 8) & 0xf;
        final int left = p[i - 1];
        final int top = p[i - width];
        int pred;
        switch (mode) {
          case 0:
            pred = 0xff000000;
          case 1:
            pred = left;
          case 2:
            pred = top;
          case 3:
            pred = p[i - width + 1];
          case 4:
            pred = p[i - width - 1];
          case 5:
            pred = _average2(_average2(left, p[i - width + 1]), top);
          case 6:
            pred = _average2(left, p[i - width - 1]);
          case 7:
            pred = _average2(left, top);
          case 8:
            pred = _average2(p[i - width - 1], top);
          case 9:
            pred = _average2(top, p[i - width + 1]);
          case 10:
            pred = _average2(_average2(left, p[i - width - 1]),
                _average2(top, p[i - width + 1]));
          case 11:
            pred = _select(top, left, p[i - width - 1]);
          case 12:
            pred = _clampedAddSubtractFull(left, top, p[i - width - 1]);
          case 13:
            pred =
                _clampedAddSubtractHalf(_average2(left, top), p[i - width - 1]);
          default:
            pred = 0xff000000;
        }
        p[i] = _addPixels(p[i], pred);
      }
    }
  }

  void _inverseCrossColor(Uint32List p, int height) {
    final int width = xsize;
    final Uint32List codes = data!;
    final int tilesPerRow = _subSampleSize(width, bits);
    for (int y = 0; y < height; ++y) {
      final int row = y * width;
      final int tileRow = (y >> bits) * tilesPerRow;
      for (int x = 0; x < width; ++x) {
        final int code = codes[tileRow + (x >> bits)];
        final int greenToRed = (code & 0xff).toSigned(8);
        final int greenToBlue = ((code >> 8) & 0xff).toSigned(8);
        final int redToBlue = ((code >> 16) & 0xff).toSigned(8);
        final int argb = p[row + x];
        final int green = ((argb >> 8) & 0xff).toSigned(8);
        int newRed = (argb >> 16) & 0xff;
        int newBlue = argb & 0xff;
        newRed = (newRed + _asr(greenToRed * green, 5)) & 0xff;
        newBlue += _asr(greenToBlue * green, 5);
        newBlue += _asr(redToBlue * newRed.toSigned(8), 5);
        newBlue &= 0xff;
        p[row + x] = (argb & 0xff00ff00) | (newRed << 16) | newBlue;
      }
    }
  }

  Uint32List _inverseColorIndexing(Uint32List p, int height) {
    final Uint32List palette = data!;
    final int width = xsize;
    final Uint32List out = Uint32List(width * height);
    if (bits == 0) {
      for (int i = 0; i < out.length; ++i) {
        out[i] = palette[(p[i] >> 8) & 0xff];
      }
      return out;
    }
    final int packedWidth = codedXSize;
    final int bitsPerPixel = 8 >> bits;
    final int pixelsPerByteMask = (1 << bits) - 1;
    final int indexMask = (1 << bitsPerPixel) - 1;
    for (int y = 0; y < height; ++y) {
      final int src = y * packedWidth;
      final int dst = y * width;
      for (int x = 0; x < width; ++x) {
        final int packed = (p[src + (x >> bits)] >> 8) & 0xff;
        final int index =
            (packed >> ((x & pixelsPerByteMask) * bitsPerPixel)) & indexMask;
        out[dst + x] = palette[index];
      }
    }
    return out;
  }

  static int _average2(int a, int b) => (((a ^ b) & 0xfefefefe) >> 1) + (a & b);

  static int _select(int a, int b, int c) {
    final int paMinusPb =
        _sub3((a >> 24) & 0xff, (b >> 24) & 0xff, (c >> 24) & 0xff) +
            _sub3((a >> 16) & 0xff, (b >> 16) & 0xff, (c >> 16) & 0xff) +
            _sub3((a >> 8) & 0xff, (b >> 8) & 0xff, (c >> 8) & 0xff) +
            _sub3(a & 0xff, b & 0xff, c & 0xff);
    return paMinusPb <= 0 ? a : b;
  }

  static int _sub3(int a, int b, int c) {
    final int pb = b - c;
    final int pa = a - c;
    return pb.abs() - pa.abs();
  }

  static int _clip255(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

  static int _clampedAddSubtractFull(int c0, int c1, int c2) {
    int out = 0;
    for (int shift = 24; shift >= 0; shift -= 8) {
      final int v = _clip255(((c0 >> shift) & 0xff) +
          ((c1 >> shift) & 0xff) -
          ((c2 >> shift) & 0xff));
      out = out * 256 + v;
    }
    return out;
  }

  static int _clampedAddSubtractHalf(int c0, int c1) {
    int out = 0;
    for (int shift = 24; shift >= 0; shift -= 8) {
      final int a = (c0 >> shift) & 0xff;
      final int b = (c1 >> shift) & 0xff;
      out = out * 256 + _clip255(a + (a - b) ~/ 2);
    }
    return out;
  }
}

/// LSB-first bit reader used by VP8L.
///
/// Keeps at most 32 buffered bits so that all operations stay within the
/// unsigned 32-bit range on every platform.
class _Vp8lBitReader {
  final Uint8List _data;
  int _pos;
  final int _end;
  int _buf = 0;
  int _nbits = 0;
  int _overrun = 0;

  _Vp8lBitReader(this._data, this._pos, int end)
      : _end = end > _data.length ? _data.length : end;

  /// Ensures at least 25 bits are buffered.
  void fill() {
    while (_nbits <= 24) {
      int byte = 0;
      if (_pos < _end) {
        byte = _data[_pos++];
      } else {
        ++_overrun;
      }
      _buf |= byte << _nbits;
      _nbits += 8;
    }
  }

  /// Returns the next [n] bits (n <= 24) without consuming them.
  int peek(int n) => _buf & ((1 << n) - 1);

  /// Consumes [n] bits (must already be buffered).
  void skip(int n) {
    _buf >>= n;
    _nbits -= n;
  }

  /// Reads [n] bits (0 <= n <= 24), LSB first.
  int readBits(int n) {
    if (_nbits < n) fill();
    final int v = _buf & ((1 << n) - 1);
    _buf >>= n;
    _nbits -= n;
    return v;
  }

  /// Throws if more bits were consumed than the stream contains.
  void checkNotTruncated() {
    if (_overrun * 8 > _nbits) {
      throw const FormatException('WebP: truncated VP8L bitstream.');
    }
  }
}

const int _kPredictorTransform = 0;
const int _kCrossColorTransform = 1;
const int _kSubtractGreenTransform = 2;

const int _kNumLiteralCodes = 256;
const int _kNumLengthCodes = 24;
const int _kNumDistanceCodes = 40;
const int _kMaxCacheBits = 11;
const int _kMaxAlphabetSize =
    _kNumLiteralCodes + _kNumLengthCodes + (1 << _kMaxCacheBits);
const int _kCodeToPlaneCodes = 120;

const int _kHuffmanTableBits = 8;
const int _kLengthsTableBits = 7;
const int _kMaxAllowedCodeLength = 15;
const int _kNumCodeLengthCodes = 19;
const int _kDefaultCodeLength = 8;
const int _kCodeLengthLiterals = 16;
const int _kCodeLengthRepeatCode = 16;
const List<int> _kCodeLengthExtraBits = <int>[2, 3, 7];
const List<int> _kCodeLengthRepeatOffsets = <int>[3, 3, 11];
const List<int> _kCodeLengthCodeOrder = <int>[
  17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, //
];
