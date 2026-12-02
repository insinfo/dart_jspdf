/// Intrinsic size of an encoded image read from its header only, without
/// decoding the pixels (Dart extension, no jsPDF equivalent).
library;

import 'dart:typed_data';

import 'addimage.dart' show JpegInfo;
import 'jpeg_support.dart';

/// Width and height in pixels of an encoded image.
class ImageHeaderSize {
  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Creates the size.
  const ImageHeaderSize(this.width, this.height);

  @override
  String toString() => 'ImageHeaderSize($width x $height)';
}

/// Reads the size of a PNG, JPEG, GIF, BMP or WebP image from its header.
///
/// Unlike `JsPdf.getImageProperties`, which decodes the whole image (and
/// for a PNG with alpha inflates and splits every pixel), this only looks at
/// a few header bytes, so it is cheap enough to call for every drawing of
/// an image. Returns `null` for other formats and truncated headers. As in
/// `addImage`, the JPEG EXIF orientation is not applied.
ImageHeaderSize? readImageHeaderSize(Uint8List bytes) {
  final int n = bytes.length;
  int u16le(int o) => bytes[o] | (bytes[o + 1] << 8);
  int u24le(int o) => bytes[o] | (bytes[o + 1] << 8) | (bytes[o + 2] << 16);
  final ByteData view = ByteData.sublistView(bytes);
  int u32be(int o) => view.getUint32(o);
  int u32le(int o) => view.getUint32(o, Endian.little);
  int i32le(int o) => view.getInt32(o, Endian.little);
  bool ascii(int o, String s) {
    if (o + s.length > n) return false;
    for (int i = 0; i < s.length; i++) {
      if (bytes[o + i] != s.codeUnitAt(i)) return false;
    }
    return true;
  }

  ImageHeaderSize? valid(int w, int h) =>
      w > 0 && h > 0 ? ImageHeaderSize(w, h) : null;

  // PNG: signature + IHDR (width, height big endian).
  if (n >= 24 && bytes[0] == 0x89 && ascii(1, 'PNG') && ascii(12, 'IHDR')) {
    return valid(u32be(16), u32be(20));
  }
  // JPEG: SOI, then the first SOFn marker.
  if (n >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    final JpegInfo? info = getJpegInfoFromBytes(bytes);
    return info == null ? null : valid(info.width, info.height);
  }
  // GIF87a / GIF89a: logical screen size (little endian).
  if (n >= 10 && ascii(0, 'GIF8')) {
    return valid(u16le(6), u16le(8));
  }
  // BMP: BITMAPCOREHEADER (12 bytes, 16-bit sizes) or BITMAPINFOHEADER+
  // (32-bit sizes, negative height = top-down).
  if (n >= 26 && ascii(0, 'BM')) {
    final int headerSize = bytes[14] | (bytes[15] << 8);
    if (headerSize == 12) return valid(u16le(18), u16le(20));
    return valid(i32le(18), i32le(22).abs());
  }
  // WebP: RIFF....WEBP with a VP8, VP8L or VP8X chunk.
  if (n >= 30 && ascii(0, 'RIFF') && ascii(8, 'WEBP')) {
    if (ascii(12, 'VP8 ')) {
      // key frame: 3-byte tag, start code 9D 01 2A, 14-bit sizes
      if (bytes[23] != 0x9D || bytes[24] != 0x01 || bytes[25] != 0x2A) {
        return null;
      }
      return valid(u16le(26) & 0x3FFF, u16le(28) & 0x3FFF);
    }
    if (ascii(12, 'VP8L')) {
      if (bytes[20] != 0x2F) return null;
      final int b = u32le(21);
      return valid((b & 0x3FFF) + 1, ((b >> 14) & 0x3FFF) + 1);
    }
    if (ascii(12, 'VP8X')) {
      return valid(u24le(24) + 1, u24le(27) + 1);
    }
    return null;
  }
  return null;
}
