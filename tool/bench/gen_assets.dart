// Generates the benchmark images: big.png (1024x768 RGBA) and photo.jpg.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';

void main(List<String> args) {
  final String dir = args.isEmpty ? 'build/bench' : args.first;
  const int w = 1024, h = 768;
  final Uint8List rgba = Uint8List(w * h * 4);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int o = (y * w + x) * 4;
      rgba[o] = x * 255 ~/ w;
      rgba[o + 1] = y * 255 ~/ h;
      rgba[o + 2] = (127 + 127 * math.sin(x / 37.0 + y / 23.0)).toInt();
      rgba[o + 3] = (x ~/ 64 + y ~/ 64).isOdd ? 255 : 160;
    }
  }
  File('$dir/big.png').writeAsBytesSync(_png(rgba, w, h));
  File('$dir/photo.jpg')
      .writeAsBytesSync(JpegEncoder(85).encode(rgba, w, h, quality: 85));
}

Uint8List _png(Uint8List rgba, int w, int h) {
  final BytesBuilder raw = BytesBuilder();
  for (int y = 0; y < h; y++) {
    raw.addByte(0);
    raw.add(Uint8List.sublistView(rgba, y * w * 4, (y + 1) * w * 4));
  }
  final BytesBuilder out = BytesBuilder()
    ..add(<int>[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  void chunk(String type, List<int> data) {
    final List<int> typeBytes = type.codeUnits;
    out
      ..add(_u32(data.length))
      ..add(typeBytes)
      ..add(data)
      ..add(_u32(_crc(<int>[...typeBytes, ...data])));
  }

  chunk('IHDR', <int>[..._u32(w), ..._u32(h), 8, 6, 0, 0, 0]);
  chunk('IDAT', zlibEncode(raw.takeBytes()));
  chunk('IEND', <int>[]);
  return out.takeBytes();
}

List<int> _u32(int v) =>
    <int>[(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

int _crc(List<int> bytes) {
  int c = 0xffffffff;
  for (final int b in bytes) {
    c ^= b;
    for (int k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xedb88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xffffffff;
}
