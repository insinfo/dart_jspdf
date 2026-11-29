part of '../jpeg_decoder.dart';

/// Reads the orientation tag (0x0112) from the IFD0 of an EXIF TIFF
/// structure stored in `d[start..end)`. Returns null when absent/invalid.
int? _parseExifOrientation(Uint8List d, int start, int end) {
  if (end - start < 8) return null;
  bool little;
  if (d[start] == 0x49 && d[start + 1] == 0x49) {
    little = true;
  } else if (d[start] == 0x4D && d[start + 1] == 0x4D) {
    little = false;
  } else {
    return null;
  }
  int u16(int p) => little ? d[p] | (d[p + 1] << 8) : (d[p] << 8) | d[p + 1];
  int u32(int p) =>
      little ? u16(p) + u16(p + 2) * 65536 : u16(p) * 65536 + u16(p + 2);
  if (u16(start + 2) != 42) return null;
  final int ifdOffset = u32(start + 4);
  if (ifdOffset > end - start - 2) return null;
  final int ifd = start + ifdOffset;
  final int count = u16(ifd);
  for (int i = 0; i < count; i++) {
    final int e = ifd + 2 + i * 12;
    if (e + 12 > end) break;
    if (u16(e) != 0x0112) continue;
    final int type = u16(e + 2);
    int value;
    if (type == 3) {
      value = u16(e + 8);
    } else if (type == 4) {
      value = u32(e + 8);
    } else {
      return null;
    }
    return value >= 1 && value <= 8 ? value : null;
  }
  return null;
}
