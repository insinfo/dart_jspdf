import 'dart:typed_data';

import 'webp/webp_alpha.dart';
import 'webp/webp_vp8.dart';
import 'webp/webp_vp8l.dart';
import 'webp/webp_yuv.dart';

/// WebP image decoder — Dart port.
///
/// Parses the RIFF container (simple `VP8 ` / `VP8L` files and extended
/// `VP8X` files with `ALPH`, `ANIM` and `ANMF` chunks) and decodes the image
/// into non-premultiplied RGBA pixels:
///
/// * VP8 lossy key frames (bit-exact with libwebp, fancy upsampling);
/// * VP8L lossless images (all transforms, color cache, meta prefix codes);
/// * `ALPH` alpha planes (raw or lossless, with prediction filters);
/// * animations: the first frame is composited onto a transparent canvas of
///   the size declared by `VP8X`.
///
/// Ported from libs/WebPDecoder.js of jsPDF (libwebpjs, a transpilation of
/// Google's libwebp). Pure Dart with no platform dependencies, producing
/// identical results on the Dart VM and on the web.
///
/// ```dart
/// final WebPDecoder decoder = WebPDecoder(bytes);
/// final Uint8List rgba = decoder.getData(); // width * height * 4 bytes
/// ```
class WebPDecoder {
  /// Image (canvas) width in pixels.
  final int width;

  /// Image (canvas) height in pixels.
  final int height;

  /// Whether the decoded image comes from a VP8L (lossless) bitstream.
  final bool isLossless;

  /// Whether the bitstream carries transparency information.
  final bool hasAlpha;

  /// Whether the file is an animation (only the first frame is decoded).
  final bool isAnimated;

  /// Number of frames in the file (1 for still images).
  final int frameCount;

  final Uint8List _rgba;

  WebPDecoder._(this.width, this.height, this._rgba,
      {required this.isLossless,
      required this.hasAlpha,
      required this.isAnimated,
      required this.frameCount});

  /// Decodes the WebP file [data].
  ///
  /// Throws a [FormatException] when the data is not a valid WebP image.
  factory WebPDecoder(Uint8List data) => _decode(data);

  /// Returns the decoded RGBA pixels (4 bytes per pixel: R, G, B, A),
  /// row-major, top to bottom.
  Uint8List getData() => _rgba;

  /// Returns true when [data] starts with a `RIFF....WEBP` header.
  static bool isWebP(Uint8List data) {
    return data.length >= 12 &&
        _tagAt(data, 0) == 'RIFF' &&
        _tagAt(data, 8) == 'WEBP';
  }

  // ---------------------------------------------------------------------------
  // Container parsing
  // ---------------------------------------------------------------------------

  static WebPDecoder _decode(Uint8List data) {
    if (!isWebP(data)) {
      throw const FormatException('WebP: missing RIFF/WEBP header.');
    }
    final int riffSize = _le32(data, 4);
    if (riffSize < 12) {
      throw const FormatException('WebP: invalid RIFF size.');
    }
    int end = riffSize + 8;
    if (end > data.length) end = data.length;

    final List<_Chunk> chunks = _readChunks(data, 12, end);
    if (chunks.isEmpty) {
      throw const FormatException('WebP: no chunks found.');
    }

    final _Chunk first = chunks.first;
    if (first.tag == 'VP8X') {
      if (first.size < 10) {
        throw const FormatException('WebP: truncated VP8X chunk.');
      }
      final int flags = data[first.offset];
      final int canvasWidth = 1 + _le24(data, first.offset + 4);
      final int canvasHeight = 1 + _le24(data, first.offset + 7);
      final bool animFlag = (flags & 0x02) != 0;
      final bool alphaFlag = (flags & 0x10) != 0;
      final List<_Chunk> frames =
          chunks.where((_Chunk c) => c.tag == 'ANMF').toList();
      if (animFlag || frames.isNotEmpty) {
        if (frames.isEmpty) {
          throw const FormatException('WebP: animation without frames.');
        }
        return _decodeAnimation(
            data, frames, canvasWidth, canvasHeight, alphaFlag);
      }
      final _Frame frame = _decodeFrameChunks(data, chunks);
      if (frame.width != canvasWidth || frame.height != canvasHeight) {
        throw const FormatException('WebP: frame and canvas sizes differ.');
      }
      return WebPDecoder._(frame.width, frame.height, frame.rgba,
          isLossless: frame.isLossless,
          hasAlpha: frame.hasAlpha || alphaFlag,
          isAnimated: false,
          frameCount: 1);
    }

    final _Frame frame = _decodeFrameChunks(data, chunks);
    return WebPDecoder._(frame.width, frame.height, frame.rgba,
        isLossless: frame.isLossless,
        hasAlpha: frame.hasAlpha,
        isAnimated: false,
        frameCount: 1);
  }

  static WebPDecoder _decodeAnimation(Uint8List data, List<_Chunk> frames,
      int canvasWidth, int canvasHeight, bool alphaFlag) {
    final _Chunk anmf = frames.first;
    if (anmf.size < 16) {
      throw const FormatException('WebP: truncated ANMF chunk.');
    }
    final int o = anmf.offset;
    final int offsetX = 2 * _le24(data, o);
    final int offsetY = 2 * _le24(data, o + 3);
    final int frameWidth = 1 + _le24(data, o + 6);
    final int frameHeight = 1 + _le24(data, o + 9);
    final int flags = data[o + 15];
    final bool blend = (flags & 0x02) == 0;
    if (offsetX + frameWidth > canvasWidth ||
        offsetY + frameHeight > canvasHeight) {
      throw const FormatException('WebP: animation frame outside canvas.');
    }
    final List<_Chunk> sub = _readChunks(data, o + 16, o + anmf.size);
    final _Frame frame = _decodeFrameChunks(data, sub);
    if (frame.width != frameWidth || frame.height != frameHeight) {
      throw const FormatException('WebP: animation frame size mismatch.');
    }

    // Composite onto a fully transparent canvas (libwebp anim_decode).
    final Uint8List canvas = Uint8List(canvasWidth * canvasHeight * 4);
    final Uint8List src = frame.rgba;
    for (int y = 0; y < frameHeight; ++y) {
      final int s = y * frameWidth * 4;
      final int d = ((offsetY + y) * canvasWidth + offsetX) * 4;
      if (blend) {
        for (int x = 0; x < frameWidth * 4; x += 4) {
          if (src[s + x + 3] != 0) {
            canvas[d + x] = src[s + x];
            canvas[d + x + 1] = src[s + x + 1];
            canvas[d + x + 2] = src[s + x + 2];
            canvas[d + x + 3] = src[s + x + 3];
          }
        }
      } else {
        canvas.setRange(d, d + frameWidth * 4, src, s);
      }
    }
    return WebPDecoder._(canvasWidth, canvasHeight, canvas,
        isLossless: frame.isLossless,
        hasAlpha: true,
        isAnimated: true,
        frameCount: frames.length);
  }

  /// Decodes a frame made of an optional `ALPH` chunk followed by a `VP8 `
  /// or `VP8L` chunk.
  static _Frame _decodeFrameChunks(Uint8List data, List<_Chunk> chunks) {
    _Chunk? alph;
    for (final _Chunk c in chunks) {
      if (c.tag == 'ALPH') {
        alph ??= c;
      } else if (c.tag == 'VP8L') {
        final List<int>? info = Vp8lDecoder.readHeader(data, c.offset, c.size);
        if (info == null) {
          throw const FormatException('WebP: invalid VP8L header.');
        }
        final Vp8lDecoder dec = Vp8lDecoder(data, c.offset, c.size);
        final Uint32List argb = dec.decodeImage();
        final int w = dec.lastWidth;
        final int h = dec.lastHeight;
        final Uint8List rgba = Uint8List(w * h * 4);
        for (int i = 0, j = 0; i < argb.length; ++i, j += 4) {
          final int p = argb[i];
          rgba[j] = (p >> 16) & 0xff;
          rgba[j + 1] = (p >> 8) & 0xff;
          rgba[j + 2] = p & 0xff;
          rgba[j + 3] = (p >> 24) & 0xff;
        }
        return _Frame(w, h, rgba, isLossless: true, hasAlpha: info[2] == 1);
      } else if (c.tag == 'VP8 ') {
        final Vp8Frame yuv = Vp8Decoder(data, c.offset, c.size).decode();
        final Uint8List rgba = vp8FrameToRgba(yuv);
        if (alph != null) {
          final Uint8List alpha = decodeWebpAlpha(
              data, alph.offset, alph.size, yuv.width, yuv.height);
          for (int i = 0, j = 3; i < alpha.length; ++i, j += 4) {
            rgba[j] = alpha[i];
          }
        }
        return _Frame(yuv.width, yuv.height, rgba,
            isLossless: false, hasAlpha: alph != null);
      }
    }
    throw const FormatException('WebP: no VP8/VP8L image data.');
  }

  static List<_Chunk> _readChunks(Uint8List data, int start, int end) {
    final List<_Chunk> chunks = <_Chunk>[];
    int pos = start;
    while (pos + 8 <= end) {
      final String tag = _tagAt(data, pos);
      final int size = _le32(data, pos + 4);
      final int payload = pos + 8;
      if (size > end - payload) {
        throw const FormatException('WebP: truncated chunk.');
      }
      chunks.add(_Chunk(tag, payload, size));
      pos = payload + size + (size & 1);
    }
    return chunks;
  }

  static String _tagAt(Uint8List d, int o) => String.fromCharCodes(d, o, o + 4);

  static int _le24(Uint8List d, int o) =>
      d[o] | (d[o + 1] << 8) | (d[o + 2] << 16);

  static int _le32(Uint8List d, int o) =>
      d[o] + (d[o + 1] << 8) + (d[o + 2] << 16) + d[o + 3] * 0x1000000;
}

class _Chunk {
  final String tag;
  final int offset;
  final int size;

  const _Chunk(this.tag, this.offset, this.size);
}

class _Frame {
  final int width;
  final int height;
  final Uint8List rgba;
  final bool isLossless;
  final bool hasAlpha;

  const _Frame(this.width, this.height, this.rgba,
      {required this.isLossless, required this.hasAlpha});
}
