import 'dart:typed_data';

/// omggif — GIF 87a/89a encoder and decoder — Dart port.
///
/// Provides [GifReader] (header/frame parsing, LZW decompression, global and
/// local color tables, interlacing, transparency, disposal/delay metadata and
/// the NETSCAPE2.0 loop count) and [GifWriter] (GIF 89a encoder with LZW
/// compression, animation frames, transparency and looping).
///
/// Ported from libs/omggif.js of jsPDF
/// (c) Dean McNamee (dean@gmail.com), 2013 — MIT License.
///
/// Differences from the JS original (all robustness fixes; well-formed files
/// decode identically):
/// * Interlaced frames shorter than 8 rows and frames that extend beyond the
///   logical screen are blitted safely (the JS version could write past the
///   target rows).
/// * Truncated streams throw [FormatException] instead of silently reading
///   `undefined`.
/// * Unknown extension labels (e.g. Plain Text `0x01`) are skipped instead of
///   throwing.
/// * Application extensions are only treated as a NETSCAPE loop block when
///   the identifier and sub-block actually match.
/// * Palette indices beyond the color table size are written as opaque black.

/// Maximum number of pixels a single frame may contain (512 Mi).
const int _maxFramePixels = 512 * 1024 * 1024;

// ===========================================================================
// GifWriter
// ===========================================================================

/// GIF 89a encoder writing into a caller-provided byte buffer.
///
/// The buffer must be large enough for the whole output; a generous upper
/// bound is `headerSize + frames * (w * h * 2 + 1024)`. Writing past its end
/// throws a [RangeError].
///
/// Palettes are lists of `0xRRGGBB` integers whose length must be a power of
/// two between 2 and 256.
///
/// ```dart
/// final Uint8List buf = Uint8List(1024);
/// final GifWriter writer =
///     GifWriter(buf, 2, 2, palette: <int>[0xff0000, 0x0000ff]);
/// writer.addFrame(0, 0, 2, 2, <int>[0, 1, 1, 0]);
/// final Uint8List gif = buf.sublist(0, writer.end());
/// ```
class GifWriter {
  Uint8List _buf;
  int _p = 0;
  bool _ended = false;
  final List<int>? _globalPalette;

  /// Logical screen width.
  final int width;

  /// Logical screen height.
  final int height;

  /// Creates a writer and immediately emits the header, the logical screen
  /// descriptor, the optional global color table and the optional NETSCAPE
  /// looping block.
  ///
  /// [loop] — animation loop count (0 = forever); `null` omits the block.
  /// [palette] — optional global color table (`0xRRGGBB` entries).
  /// [background] — background color index (must be non-zero and within the
  /// global palette when given).
  GifWriter(
    Uint8List buf,
    this.width,
    this.height, {
    int? loop,
    List<int>? palette,
    int? background,
  })  : _buf = buf,
        _globalPalette = palette {
    if (width <= 0 || height <= 0 || width > 65535 || height > 65535) {
      throw ArgumentError('Width/Height invalid.');
    }

    // - Header: "GIF89a".
    _put(0x47);
    _put(0x49);
    _put(0x46);
    _put(0x38);
    _put(0x39);
    _put(0x61);

    // Handling of Global Color Table (palette) and background index.
    int gpNumColorsPow2 = 0;
    int bg = 0;
    if (palette != null) {
      int gpNumColors = _checkPaletteAndNumColors(palette);
      while ((gpNumColors >>= 1) != 0) {
        ++gpNumColorsPow2;
      }
      gpNumColors = 1 << gpNumColorsPow2;
      --gpNumColorsPow2;
      if (background != null) {
        bg = background;
        if (bg >= gpNumColors) {
          throw ArgumentError('Background index out of range.');
        }
        // The GIF spec states that a background index of 0 should be
        // ignored, so passing it explicitly is most likely a mistake.
        if (bg == 0) {
          throw ArgumentError('Background index explicitly passed as 0.');
        }
      }
    }

    // - Logical Screen Descriptor.
    _put(width & 0xff);
    _put((width >> 8) & 0xff);
    _put(height & 0xff);
    _put((height >> 8) & 0xff);
    // Global Color Table Flag; no sort flag, 0-bpp color resolution.
    _put((palette != null ? 0x80 : 0) | gpNumColorsPow2);
    _put(bg); // Background Color Index.
    _put(0); // Pixel aspect ratio.

    // - Global Color Table.
    if (palette != null) {
      _writePalette(palette);
    }

    if (loop != null) {
      // Netscape block for looping.
      if (loop < 0 || loop > 65535) {
        throw ArgumentError('Loop count invalid.');
      }
      // Extension code, label, and length.
      _put(0x21);
      _put(0xff);
      _put(0x0b);
      // NETSCAPE2.0
      for (final int c in _netscapeId) {
        _put(c);
      }
      // Sub-block.
      _put(0x03);
      _put(0x01);
      _put(loop & 0xff);
      _put((loop >> 8) & 0xff);
      _put(0x00); // Terminator.
    }
  }

  /// Appends one image frame and returns the new output position.
  ///
  /// [x], [y], [w], [h] — frame rectangle within the logical screen.
  /// [indexedPixels] — at least `w * h` palette indices, row-major.
  /// [palette] — optional local color table (otherwise the global one is
  /// used; one of them is required).
  /// [delay] — frame delay in hundredths of a second.
  /// [disposal] — disposal method 0..3 (none, keep, restore background,
  /// restore previous).
  /// [transparent] — optional transparent color index.
  int addFrame(
    int x,
    int y,
    int w,
    int h,
    List<int> indexedPixels, {
    List<int>? palette,
    int delay = 0,
    int disposal = 0,
    int? transparent,
  }) {
    if (_ended) {
      --_p; // Un-end.
      _ended = false;
    }

    if (x < 0 || y < 0 || x > 65535 || y > 65535) {
      throw ArgumentError('x/y invalid.');
    }
    if (w <= 0 || h <= 0 || w > 65535 || h > 65535) {
      throw ArgumentError('Width/Height invalid.');
    }
    if (indexedPixels.length < w * h) {
      throw ArgumentError('Not enough pixels for the frame size.');
    }

    final bool usingLocalPalette = palette != null;
    final List<int>? framePalette = palette ?? _globalPalette;
    if (framePalette == null) {
      throw ArgumentError('Must supply either a local or global palette.');
    }

    int numColors = _checkPaletteAndNumColors(framePalette);

    // Compute the min_code_size (power of 2), destroying numColors.
    int minCodeSize = 0;
    while ((numColors >>= 1) != 0) {
      ++minCodeSize;
    }
    numColors = 1 << minCodeSize;

    if (disposal < 0 || disposal > 3) {
      // 4-7 are reserved.
      throw ArgumentError('Disposal out of range.');
    }

    bool useTransparency = false;
    int transparentIndex = 0;
    if (transparent != null) {
      useTransparency = true;
      transparentIndex = transparent;
      if (transparentIndex < 0 || transparentIndex >= numColors) {
        throw ArgumentError('Transparent color index.');
      }
    }

    if (disposal != 0 || useTransparency || delay != 0) {
      // - Graphics Control Extension.
      _put(0x21);
      _put(0xf9); // Extension / Label.
      _put(4); // Byte size.
      _put((disposal << 2) | (useTransparency ? 1 : 0));
      _put(delay & 0xff);
      _put((delay >> 8) & 0xff);
      _put(transparentIndex); // Transparent color index.
      _put(0); // Block Terminator.
    }

    // - Image Descriptor.
    _put(0x2c); // Image Separator.
    _put(x & 0xff);
    _put((x >> 8) & 0xff); // Left.
    _put(y & 0xff);
    _put((y >> 8) & 0xff); // Top.
    _put(w & 0xff);
    _put((w >> 8) & 0xff);
    _put(h & 0xff);
    _put((h >> 8) & 0xff);
    // No sort flag, no interlace.
    _put(usingLocalPalette ? 0x80 | (minCodeSize - 1) : 0);

    // - Local Color Table.
    if (usingLocalPalette) {
      _writePalette(framePalette);
    }

    _p = _outputLzwCodeStream(
      _buf,
      _p,
      minCodeSize < 2 ? 2 : minCodeSize,
      indexedPixels,
      w * h,
    );
    return _p;
  }

  /// Writes the trailer (once) and returns the final output length.
  int end() {
    if (!_ended) {
      _put(0x3b); // Trailer.
      _ended = true;
    }
    return _p;
  }

  /// The underlying output buffer.
  Uint8List get outputBuffer => _buf;

  set outputBuffer(Uint8List value) => _buf = value;

  /// Current write position (number of bytes written so far).
  int get outputBufferPosition => _p;

  set outputBufferPosition(int value) => _p = value;

  /// Returns a view of the bytes written so far.
  Uint8List getOutput() => Uint8List.sublistView(_buf, 0, _p);

  void _put(int value) {
    _buf[_p++] = value;
  }

  void _writePalette(List<int> palette) {
    for (final int rgb in palette) {
      _put((rgb >> 16) & 0xff);
      _put((rgb >> 8) & 0xff);
      _put(rgb & 0xff);
    }
  }

  static int _checkPaletteAndNumColors(List<int> palette) {
    final int numColors = palette.length;
    if (numColors < 2 ||
        numColors > 256 ||
        (numColors & (numColors - 1)) != 0) {
      throw ArgumentError(
        'Invalid code/color length, must be power of 2 and 2 .. 256.',
      );
    }
    return numColors;
  }
}

/// ASCII bytes of the `NETSCAPE2.0` application identifier.
const List<int> _netscapeId = <int>[
  0x4e, 0x45, 0x54, 0x53, 0x43, 0x41, 0x50, 0x45, 0x32, 0x2e, 0x30, //
];

/// Main compression routine: palette indices -> LZW code stream written
/// into [buf] at [start]. Returns the position after the stream.
///
/// [indexStream] must contain at least one entry; only the first [count]
/// entries are encoded.
int _outputLzwCodeStream(
  Uint8List buf,
  int start,
  int minCodeSize,
  List<int> indexStream,
  int count,
) {
  int p = start;
  buf[p++] = minCodeSize;
  int curSubblock = p++; // Pointing at the length field.

  final int clearCode = 1 << minCodeSize;
  final int codeMask = clearCode - 1;
  final int eoiCode = clearCode + 1;
  int nextCode = eoiCode + 1;

  int curCodeSize = minCodeSize + 1; // Number of bits per code.
  int curShift = 0;
  // Codes are at most 12 bits, so at most ~19 bits are pending here.
  int cur = 0;

  void emitBytesToBuffer(int bitBlockSize) {
    while (curShift >= bitBlockSize) {
      buf[p++] = cur & 0xff;
      cur >>= 8;
      curShift -= 8;
      if (p == curSubblock + 256) {
        // Finished a sub-block.
        buf[curSubblock] = 255;
        curSubblock = p++;
      }
    }
  }

  void emitCode(int c) {
    cur |= c << curShift;
    curShift += curCodeSize;
    emitBytesToBuffer(8);
  }

  // The code table maps the unique 20-bit tuple (prefixCode << 8 | k) to the
  // code that represents "prefix sequence followed by index k".
  int ibCode = indexStream[0] & codeMask; // Load first input index.
  Map<int, int> codeTable = <int, int>{};

  emitCode(clearCode); // Spec says the first code should be a clear code.

  for (int i = 1; i < count; ++i) {
    final int k = indexStream[i] & codeMask;
    final int curKey = (ibCode << 8) | k; // (prev, k) unique tuple.
    final int? curCode = codeTable[curKey]; // buffer + k.

    if (curCode == null) {
      // We don't have buffer + k: emit index buffer (without k).
      emitCode(ibCode);

      if (nextCode == 4096) {
        // Table full, need a clear.
        emitCode(clearCode);
        nextCode = eoiCode + 1;
        curCodeSize = minCodeSize + 1;
        codeTable = <int, int>{};
      } else {
        // Grow the code size when the next entry would overflow it.
        if (nextCode >= (1 << curCodeSize)) {
          ++curCodeSize;
        }
        codeTable[curKey] = nextCode++; // Insert into code table.
      }

      ibCode = k; // Index buffer to single input k.
    } else {
      ibCode = curCode; // Index buffer to sequence in code table.
    }
  }

  emitCode(ibCode); // There will still be something in the index buffer.
  emitCode(eoiCode); // End Of Information.

  // Flush / finalize the sub-blocks stream to the buffer.
  emitBytesToBuffer(1);

  // Finish the sub-blocks, writing out any unfinished lengths and
  // terminating with a sub-block of length 0.
  if (curSubblock + 1 == p) {
    // Started but unused: becomes the terminator.
    buf[curSubblock] = 0;
  } else {
    // Started and used: write length and an additional terminator block.
    buf[curSubblock] = p - curSubblock - 1;
    buf[p++] = 0;
  }
  return p;
}

// ===========================================================================
// GifReader
// ===========================================================================

/// Metadata of one image frame parsed by [GifReader].
class GifFrameInfo {
  /// Left offset of the frame within the logical screen.
  final int x;

  /// Top offset of the frame within the logical screen.
  final int y;

  /// Frame width in pixels.
  final int width;

  /// Frame height in pixels.
  final int height;

  /// Whether the frame carries its own (local) color table.
  final bool hasLocalPalette;

  /// Byte offset of the color table used by this frame, or `null` when the
  /// file has neither a global nor a local color table.
  final int? paletteOffset;

  /// Number of entries in the color table used by this frame.
  final int? paletteSize;

  /// Byte offset of the LZW minimum code size byte.
  final int dataOffset;

  /// Length in bytes of the LZW data (code size byte + all sub-blocks).
  final int dataLength;

  /// Transparent color index, or `null` when the frame is opaque.
  final int? transparentIndex;

  /// Whether the frame rows are stored in interlaced order.
  final bool interlaced;

  /// Frame delay in hundredths of a second.
  final int delay;

  /// Disposal method (0 none, 1 keep, 2 restore background,
  /// 3 restore previous).
  final int disposal;

  const GifFrameInfo({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.hasLocalPalette,
    required this.paletteOffset,
    required this.paletteSize,
    required this.dataOffset,
    required this.dataLength,
    required this.transparentIndex,
    required this.interlaced,
    required this.delay,
    required this.disposal,
  });
}

/// GIF 87a/89a decoder.
///
/// Parsing happens in the constructor (frame table only); pixel data is
/// decompressed lazily by [decodeAndBlitFrameRGBA] /
/// [decodeAndBlitFrameBGRA].
///
/// Note (faithful to omggif): Graphics Control Extension values (delay,
/// transparency, disposal) carry over to subsequent frames until another
/// Graphics Control Extension replaces them.
class GifReader {
  final Uint8List _buf;
  final List<GifFrameInfo> _frames = <GifFrameInfo>[];
  int? _loopCount;

  /// Logical screen width.
  late final int width;

  /// Logical screen height.
  late final int height;

  /// Background color index from the logical screen descriptor.
  late final int background;

  /// Byte offset of the global color table, or `null` when absent.
  int? globalPaletteOffset;

  /// Number of entries in the global color table, or `null` when absent.
  int? globalPaletteSize;

  /// Parses the GIF in [buf]. Throws [FormatException] on invalid data.
  GifReader(Uint8List buf) : _buf = buf {
    _parse();
  }

  /// Number of image frames in the file.
  int numFrames() => _frames.length;

  /// NETSCAPE2.0 loop count (0 = forever), or `null` when not present.
  int? loopCount() => _loopCount;

  /// Returns the metadata of frame [frameNum].
  GifFrameInfo frameInfo(int frameNum) {
    if (frameNum < 0 || frameNum >= _frames.length) {
      throw RangeError('Frame index out of range.');
    }
    return _frames[frameNum];
  }

  /// Decodes frame [frameNum] and blits it into [pixels] as RGBA.
  ///
  /// [pixels] must hold at least `width * height * 4` bytes (logical screen
  /// size). Transparent pixels leave the existing bytes untouched, so frames
  /// can be composited onto previous output.
  void decodeAndBlitFrameRGBA(int frameNum, Uint8List pixels) {
    _decodeAndBlit(frameNum, pixels, bgra: false);
  }

  /// Same as [decodeAndBlitFrameRGBA] but writes BGRA byte order.
  void decodeAndBlitFrameBGRA(int frameNum, Uint8List pixels) {
    _decodeAndBlit(frameNum, pixels, bgra: true);
  }

  /// Convenience: decodes frame [frameNum] onto a fresh, fully transparent
  /// RGBA canvas of the logical screen size and returns it.
  Uint8List decodeFrameRGBA(int frameNum) {
    final Uint8List pixels = Uint8List(width * height * 4);
    decodeAndBlitFrameRGBA(frameNum, pixels);
    return pixels;
  }

  // -------------------------------------------------------------------------
  // Parsing
  // -------------------------------------------------------------------------

  int _byte(int pos) {
    if (pos < 0 || pos >= _buf.length) {
      throw const FormatException('Unexpected end of GIF data.');
    }
    return _buf[pos];
  }

  /// Skips a chain of data sub-blocks starting at [pos]; returns the
  /// position after the zero-length terminator.
  int _skipSubBlocks(int pos) {
    int p = pos;
    while (true) {
      final int blockSize = _byte(p++);
      if (blockSize == 0) break; // 0 size is terminator.
      p += blockSize;
    }
    return p;
  }

  void _parse() {
    final Uint8List buf = _buf;
    int p = 0;

    // - Header (GIF87a or GIF89a).
    if (buf.length < 13 ||
        buf[0] != 0x47 ||
        buf[1] != 0x49 ||
        buf[2] != 0x46 ||
        buf[3] != 0x38 ||
        ((buf[4] + 1) & 0xfd) != 0x38 ||
        buf[5] != 0x61) {
      throw const FormatException('Invalid GIF 87a/89a header.');
    }
    p = 6;

    // - Logical Screen Descriptor.
    width = buf[p] | (buf[p + 1] << 8);
    height = buf[p + 2] | (buf[p + 3] << 8);
    p += 4;
    final int pf0 = buf[p++]; // <Packed Fields>.
    final int globalPaletteFlag = pf0 >> 7;
    final int numGlobalColorsPow2 = pf0 & 0x7;
    final int numGlobalColors = 1 << (numGlobalColorsPow2 + 1);
    background = buf[p++];
    p++; // Pixel aspect ratio (unused).

    if (globalPaletteFlag != 0) {
      globalPaletteOffset = p;
      globalPaletteSize = numGlobalColors;
      p += numGlobalColors * 3; // Seek past palette.
      if (p > buf.length) {
        throw const FormatException('Truncated GIF global color table.');
      }
    }

    int delay = 0;
    int? transparentIndex;
    int disposal = 0; // 0 - No disposal specified.

    bool noEof = true;
    while (noEof && p < buf.length) {
      final int blockType = buf[p++];
      switch (blockType) {
        case 0x21: // Extension block.
          final int label = _byte(p++);
          switch (label) {
            case 0xff: // Application specific block.
              if (_isNetscapeLoopBlock(p)) {
                p += 14;
                _loopCount = buf[p] | (buf[p + 1] << 8);
                p += 3; // Loop count + terminator.
              } else {
                // Unknown application block: skip header and sub-blocks.
                p += 1 + _byte(p);
                p = _skipSubBlocks(p);
              }
              break;

            case 0xf9: // Graphics Control Extension.
              if (_byte(p++) != 0x4 || _byte(p + 4) != 0) {
                throw const FormatException(
                    'Invalid graphics extension block.');
              }
              final int pf1 = buf[p++];
              delay = buf[p] | (buf[p + 1] << 8);
              p += 2;
              transparentIndex = buf[p++];
              if ((pf1 & 1) == 0) transparentIndex = null;
              disposal = (pf1 >> 2) & 0x7;
              p++; // Skip terminator.
              break;

            case 0xfe: // Comment Extension.
            default: // Plain Text (0x01) or unknown: skip sub-blocks.
              p = _skipSubBlocks(p);
              break;
          }
          break;

        case 0x2c: // Image Descriptor.
          if (p + 9 > buf.length) {
            throw const FormatException('Truncated GIF image descriptor.');
          }
          final int x = buf[p] | (buf[p + 1] << 8);
          final int y = buf[p + 2] | (buf[p + 3] << 8);
          final int w = buf[p + 4] | (buf[p + 5] << 8);
          final int h = buf[p + 6] | (buf[p + 7] << 8);
          p += 8;
          final int pf2 = buf[p++];
          final int localPaletteFlag = pf2 >> 7;
          final int interlaceFlag = (pf2 >> 6) & 1;
          final int numLocalColorsPow2 = pf2 & 0x7;
          final int numLocalColors = 1 << (numLocalColorsPow2 + 1);
          int? paletteOffset = globalPaletteOffset;
          int? paletteSize = globalPaletteSize;
          bool hasLocalPalette = false;
          if (localPaletteFlag != 0) {
            hasLocalPalette = true;
            paletteOffset = p; // Override with local palette.
            paletteSize = numLocalColors;
            p += numLocalColors * 3; // Seek past palette.
            if (p > buf.length) {
              throw const FormatException('Truncated GIF local color table.');
            }
          }

          final int dataOffset = p;
          _byte(p++); // LZW minimum code size.
          p = _skipSubBlocks(p);

          _frames.add(GifFrameInfo(
            x: x,
            y: y,
            width: w,
            height: h,
            hasLocalPalette: hasLocalPalette,
            paletteOffset: paletteOffset,
            paletteSize: paletteSize,
            dataOffset: dataOffset,
            dataLength: p - dataOffset,
            transparentIndex: transparentIndex,
            interlaced: interlaceFlag != 0,
            delay: delay,
            disposal: disposal,
          ));
          break;

        case 0x3b: // Trailer marker (end of file).
          noEof = false;
          break;

        default:
          throw FormatException(
            'Unknown gif block: 0x${blockType.toRadixString(16)}',
          );
      }
    }
  }

  /// Whether the application extension body at [p] (block size byte) is a
  /// NETSCAPE2.0 looping block.
  bool _isNetscapeLoopBlock(int p) {
    final Uint8List buf = _buf;
    if (p + 16 >= buf.length || buf[p] != 0x0b) return false;
    for (int i = 0; i < _netscapeId.length; i++) {
      if (buf[p + 1 + i] != _netscapeId[i]) return false;
    }
    return buf[p + 12] == 0x03 && buf[p + 13] == 0x01 && buf[p + 16] == 0;
  }

  // -------------------------------------------------------------------------
  // Decoding
  // -------------------------------------------------------------------------

  void _decodeAndBlit(int frameNum, Uint8List pixels, {required bool bgra}) {
    final GifFrameInfo frame = frameInfo(frameNum);
    final int numPixels = frame.width * frame.height;

    if (numPixels > _maxFramePixels) {
      throw const FormatException(
          'Image dimensions exceed 512MB, which is too large.');
    }
    if (pixels.length < width * height * 4) {
      throw ArgumentError(
        'Pixel buffer too small: need ${width * height * 4} bytes.',
      );
    }

    final int? paletteOffset = frame.paletteOffset;
    final int? paletteSize = frame.paletteSize;
    if (paletteOffset == null || paletteSize == null) {
      throw const FormatException('GIF frame has no color table.');
    }

    final Uint8List indexStream = Uint8List(numPixels); // 8-bit indices.
    _lzwOutputIndexStream(_buf, frame.dataOffset, indexStream, numPixels);

    final int trans = frame.transparentIndex ?? 256;
    final List<int>? rowOrder =
        frame.interlaced ? _interlacedRowOrder(frame.height) : null;

    // Visible part of each frame row (frames may overhang the screen).
    final int visibleWidth = frame.x >= width
        ? 0
        : (frame.x + frame.width > width ? width - frame.x : frame.width);

    final Uint8List buf = _buf;
    final int rOff = bgra ? 2 : 0;
    final int bOff = bgra ? 0 : 2;

    int i = 0;
    for (int row = 0; row < frame.height; row++) {
      final int destY = frame.y + (rowOrder == null ? row : rowOrder[row]);
      if (destY >= height || visibleWidth == 0) {
        i += frame.width;
        continue;
      }
      int op = (destY * width + frame.x) * 4;
      for (int col = 0; col < visibleWidth; col++) {
        final int index = indexStream[i + col];
        if (index != trans) {
          if (index < paletteSize) {
            final int c = paletteOffset + index * 3;
            pixels[op + rOff] = buf[c];
            pixels[op + 1] = buf[c + 1];
            pixels[op + bOff] = buf[c + 2];
          } else {
            pixels[op] = 0;
            pixels[op + 1] = 0;
            pixels[op + 2] = 0;
          }
          pixels[op + 3] = 255;
        }
        op += 4;
      }
      i += frame.width;
    }
  }
}

/// Returns, for each stored row of an interlaced frame of [height] rows, the
/// destination row (passes: every 8th from 0, every 8th from 4, every 4th
/// from 2, every 2nd from 1).
List<int> _interlacedRowOrder(int height) {
  final List<int> order = <int>[];
  const List<int> starts = <int>[0, 4, 2, 1];
  const List<int> steps = <int>[8, 8, 4, 2];
  for (int pass = 0; pass < 4; pass++) {
    for (int r = starts[pass]; r < height; r += steps[pass]) {
      order.add(r);
    }
  }
  return order;
}

/// LZW decompression of the code stream at [start] into [output].
///
/// Stops at the End Of Information code, at the end of the sub-blocks, or
/// when the output would overflow [outputLength].
void _lzwOutputIndexStream(
  Uint8List codeStream,
  int start,
  Uint8List output,
  int outputLength,
) {
  final int streamLength = codeStream.length;
  int p = start;
  final int minCodeSize = codeStream[p++];
  if (minCodeSize > 11) {
    throw const FormatException('Invalid GIF LZW minimum code size.');
  }

  final int clearCode = 1 << minCodeSize;
  final int eoiCode = clearCode + 1;
  int nextCode = eoiCode + 1;

  int curCodeSize = minCodeSize + 1; // Number of bits per code.
  // Masks each code coming from the code stream.
  int codeMask = (1 << curCodeSize) - 1;
  int curShift = 0;
  int cur = 0;

  int op = 0; // Output pointer.

  int subblockSize = p < streamLength ? codeStream[p++] : 0;

  // Each entry stores the prefix code (12 bits) and suffix byte (8 bits).
  final Int32List codeTable = Int32List(4096);

  int? prevCode; // Track code-1.

  while (true) {
    // Read up to two bytes, making sure we always have 12 bits for a
    // max-sized code.
    while (curShift < 16) {
      if (subblockSize == 0) break; // No more data to be read.
      if (p >= streamLength) {
        subblockSize = 0;
        break;
      }

      cur |= codeStream[p++] << curShift;
      curShift += 8;

      if (subblockSize == 1) {
        // Never let it get to 0 to hold the logic above.
        subblockSize = p < streamLength ? codeStream[p++] : 0;
      } else {
        --subblockSize;
      }
    }

    // Should not normally happen: we ought to have received an EOI.
    if (curShift < curCodeSize) break;

    final int code = cur & codeMask;
    cur >>= curCodeSize;
    curShift -= curCodeSize;

    if (code == clearCode) {
      // No need to clear the table: entries get overwritten as needed.
      nextCode = eoiCode + 1;
      curCodeSize = minCodeSize + 1;
      codeMask = (1 << curCodeSize) - 1;
      prevCode = null;
      continue;
    } else if (code == eoiCode) {
      break;
    }

    // Chase through the linked prefix entries to compute the output.
    final int chaseCode;
    if (code < nextCode) {
      chaseCode = code;
    } else if (prevCode != null) {
      chaseCode = prevCode;
    } else {
      break; // Corrupt stream: KwKwK case without a previous code.
    }

    // Chase what we will output, either {CODE} or {CODE-1}.
    int chaseLength = 0;
    int chase = chaseCode;
    while (chase > clearCode) {
      chase = codeTable[chase] >> 8;
      ++chaseLength;
    }

    final int k = chase;

    // Index of the last byte this code writes.
    final int opEnd = op + chaseLength + (chaseCode != code ? 1 : 0);
    if (opEnd >= outputLength) {
      // Stream longer than expected (or exactly filling the output): write
      // what fits and stop.
      _writeChase(codeTable, output, op, chaseCode, chaseLength, k,
          chaseCode != code, outputLength);
      return;
    }

    // Already have the first byte from the chase, write it fast.
    output[op++] = k;

    op += chaseLength;
    int b = op; // Track pointer, writing backwards.

    if (chaseCode != code) {
      // The case of emitting {CODE-1} + k.
      output[op++] = k;
    }

    chase = chaseCode;
    while (chaseLength-- > 0) {
      chase = codeTable[chase];
      output[--b] = chase & 0xff; // Write backwards.
      chase >>= 8; // Pull down to the prefix code.
    }

    if (prevCode != null && nextCode < 4096) {
      codeTable[nextCode++] = (prevCode << 8) | k;
      // When reaching the max for the current code size, grow it (up to
      // 12 bits; a clear code should follow at the maximum).
      if (nextCode >= codeMask + 1 && curCodeSize < 12) {
        ++curCodeSize;
        codeMask = (codeMask << 1) | 1;
      }
    }

    prevCode = code;
  }
}

/// Writes the (possibly truncated) expansion of [chaseCode] starting at
/// [op], clipping everything at or beyond [outputLength].
void _writeChase(
  Int32List codeTable,
  Uint8List output,
  int op,
  int chaseCode,
  int chaseLength,
  int k,
  bool appendK,
  int outputLength,
) {
  // Full sequence: k, then chaseLength suffix bytes, then optional k.
  final int total = 1 + chaseLength + (appendK ? 1 : 0);
  final Uint8List seq = Uint8List(total);
  seq[0] = k;
  int chase = chaseCode;
  for (int j = chaseLength; j >= 1; j--) {
    chase = codeTable[chase];
    seq[j] = chase & 0xff;
    chase >>= 8;
  }
  if (appendK) seq[total - 1] = k;
  for (int j = 0; j < total && op + j < outputLength; j++) {
    output[op + j] = seq[j];
  }
}
