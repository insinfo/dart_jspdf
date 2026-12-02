// Svg2pdfOptions.maxImageResolution / useBrowserCodecs (Dart extension).
// Runs on the VM (Dart codecs) and in the browser (browser codecs in the
// asynchronous svg2pdf).
import 'dart:convert';
import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

// --- test images -----------------------------------------------------------

final List<int> _crcTable = List<int>.generate(256, (int n) {
  int c = n;
  for (int k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  int c = 0xFFFFFFFF;
  for (final int b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

List<int> _u32(int v) =>
    <int>[(v >>> 24) & 0xFF, (v >>> 16) & 0xFF, (v >>> 8) & 0xFF, v & 0xFF];

List<int> _chunk(String type, List<int> data) {
  final List<int> typed = <int>[...ascii.encode(type), ...data];
  return <int>[..._u32(data.length), ...typed, ..._u32(_crc32(typed))];
}

/// 8-bit RGBA PNG of `w * h * 4` [rgba] bytes.
Uint8List _png(int w, int h, Uint8List rgba) {
  final List<int> raw = <int>[];
  for (int y = 0; y < h; y++) {
    raw.add(0); // filter: none
    raw.addAll(rgba.sublist(y * w * 4, (y + 1) * w * 4));
  }
  return Uint8List.fromList(<int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ..._chunk('IHDR', <int>[..._u32(w), ..._u32(h), 8, 6, 0, 0, 0]),
    ..._chunk('IDAT', zlibEncode(raw)),
    ..._chunk('IEND', <int>[]),
  ]);
}

Uint8List _fill(int w, int h, int r, int g, int b, int a) {
  final Uint8List out = Uint8List(w * h * 4);
  for (int i = 0; i < out.length; i += 4) {
    out[i] = r;
    out[i + 1] = g;
    out[i + 2] = b;
    out[i + 3] = a;
  }
  return out;
}

/// Opaque JPEG with a gradient.
Uint8List _jpeg(int w, int h) {
  final Uint8List rgba = Uint8List(w * h * 4);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final int o = (y * w + x) * 4;
      rgba[o] = x * 255 ~/ w;
      rgba[o + 1] = y * 255 ~/ h;
      rgba[o + 2] = 128;
      rgba[o + 3] = 255;
    }
  }
  return JpegEncoder(90).encode(rgba, w, h);
}

String _href(Uint8List bytes, String mime) =>
    'data:$mime;base64,${base64Encode(bytes)}';

// --- PDF inspection ----------------------------------------------------------

class _Img {
  final int width, height;
  final String dict;
  final Uint8List stream;
  _Img(this.width, this.height, this.dict, this.stream);
  bool get hasSMask => dict.contains('/SMask');
  String? get filter => RegExp(r'/Filter /(\w+)').firstMatch(dict)?.group(1);
}

/// Image XObjects that are not soft masks.
List<_Img> _images(JsPdf doc) {
  final String out = doc.output() as String;
  final List<_Img> images = <_Img>[];
  final RegExp obj =
      RegExp(r'\d+ 0 obj\s*<<(.*?)>>\s*stream\r?\n', dotAll: true);
  for (final RegExpMatch m in obj.allMatches(out)) {
    final String dict = m.group(1)!;
    if (!dict.contains('/Subtype /Image') ||
        dict.contains('/ColorSpace /DeviceGray')) {
      continue;
    }
    final int length =
        int.parse(RegExp(r'/Length (\d+)').firstMatch(dict)!.group(1)!);
    final String data = out.substring(m.end, m.end + length);
    images.add(_Img(
      int.parse(RegExp(r'/Width (\d+)').firstMatch(dict)!.group(1)!),
      int.parse(RegExp(r'/Height (\d+)').firstMatch(dict)!.group(1)!),
      dict,
      Uint8List.fromList(data.codeUnits),
    ));
  }
  return images;
}

/// `<svg>` of [w] x [h] pt drawing [href] over the whole box.
String _svg(String href, double w, double h, {String extra = ''}) =>
    '<svg xmlns="http://www.w3.org/2000/svg" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" width="$w" height="$h">'
    '<image width="$w" height="$h" preserveAspectRatio="none" '
    'xlink:href="$href"/>$extra</svg>';

JsPdf _doc({bool compress = false, String unit = 'pt'}) =>
    JsPdf(JsPdfOptions(unit: unit, compress: compress));

void main() {
  final String jpeg400 = _href(_jpeg(400, 200), 'image/jpeg');

  group('maxImageResolution (svg2pdfSync)', () {
    test('downsamples to the resolution of the drawn size', () {
      final JsPdf doc = _doc();
      doc.svgSync(
          _svg(jpeg400, 100, 50), const Svg2pdfOptions(maxImageResolution: 72));
      final List<_Img> images = _images(doc);
      expect(images, hasLength(1));
      expect(images.single.width, 100);
      expect(images.single.height, 50);
      expect(images.single.filter, 'DCTDecode');
    });

    test('accounts for document units and SVG transforms', () {
      // 1 inch in a mm document, scaled by 2 by the viewBox: 2 inches at
      // 100 ppi.
      final JsPdf doc = _doc(unit: 'mm');
      doc.svgSync(
          '<svg xmlns="http://www.w3.org/2000/svg" width="50.8" '
          'height="25.4" viewBox="0 0 25.4 12.7">'
          '<image width="25.4" height="12.7" preserveAspectRatio="none" '
          'href="$jpeg400"/></svg>',
          const Svg2pdfOptions(maxImageResolution: 100));
      final _Img image = _images(doc).single;
      expect(image.width, 200);
      expect(image.height, 100);
    });

    test('keeps images that are not much larger than needed', () {
      for (final double? ppi in <double?>[null, 280, 1000]) {
        final JsPdf doc = _doc();
        doc.svgSync(
            _svg(jpeg400, 100, 50), Svg2pdfOptions(maxImageResolution: ppi));
        expect(_images(doc).single.width, 400, reason: 'ppi $ppi');
      }
    });

    test('one copy for every drawing at the same size, across calls', () {
      final JsPdf doc = _doc();
      for (int page = 0; page < 3; page++) {
        if (page > 0) doc.addPage();
        doc.svgSync(_svg(jpeg400, 100, 50),
            const Svg2pdfOptions(maxImageResolution: 72));
      }
      // a smaller drawing reuses the larger copy
      doc.svgSync(
          _svg(jpeg400, 50, 25), const Svg2pdfOptions(maxImageResolution: 72));
      final List<_Img> images = _images(doc);
      expect(images, hasLength(1));
      expect(images.single.width, 100);
    });

    test('alpha is kept as a soft mask, colors are not darkened', () {
      final Uint8List rgba = _fill(64, 64, 255, 0, 0, 255);
      // transparent black half: must not darken the red half
      for (int i = 0; i < rgba.length ~/ 2; i += 4) {
        rgba[i] = 0;
        rgba[i + 3] = 0;
      }
      final JsPdf doc = _doc();
      doc.svgSync(_svg(_href(_png(64, 64, rgba), 'image/png'), 16, 16),
          const Svg2pdfOptions(maxImageResolution: 72));
      final _Img image = _images(doc).single;
      expect(image.width, 16);
      expect(image.hasSMask, isTrue);
      expect(image.filter, isNull);
      final Uint8List rgb = image.stream;
      expect(rgb, hasLength(16 * 16 * 3));
      for (int i = 8 * 16 * 3; i < rgb.length; i += 3) {
        expect(rgb.sublist(i, i + 3), <int>[255, 0, 0]);
      }
    });

    test('images of <use> targets keep their resolution', () {
      final JsPdf doc = _doc();
      doc.svgSync(
          '<svg xmlns="http://www.w3.org/2000/svg" '
          'xmlns:xlink="http://www.w3.org/1999/xlink" width="100" height="50">'
          '<defs><image id="i" width="10" height="5" '
          'preserveAspectRatio="none" xlink:href="$jpeg400"/></defs>'
          '<use xlink:href="#i" transform="scale(10)"/></svg>',
          const Svg2pdfOptions(maxImageResolution: 72));
      expect(_images(doc).single.width, 400);
    });
  });

  group('asynchronous svg2pdf', () {
    test('downsamples with the browser codecs when available', () async {
      final JsPdf doc = _doc();
      await doc.svg(
          _svg(jpeg400, 100, 50), const Svg2pdfOptions(maxImageResolution: 72));
      final _Img image = _images(doc).single;
      expect(image.width, 100);
      expect(image.height, 50);
      expect(image.filter, 'DCTDecode');
    });

    test('Dart codecs give the same result without the browser ones', () async {
      final JsPdf doc = _doc();
      await doc.svg(
          _svg(jpeg400, 100, 50),
          const Svg2pdfOptions(
              maxImageResolution: 72, useBrowserCodecs: false));
      expect(_images(doc).single.width, 100);
    });

    test('alpha PNG with compress: true is deflated losslessly', () async {
      final Uint8List rgba = Uint8List(40 * 30 * 4);
      for (int i = 0; i < rgba.length; i++) {
        rgba[i] = (i * 37) & 0xFF;
      }
      final JsPdf doc = _doc(compress: true);
      await doc.svg(_svg(_href(_png(40, 30, rgba), 'image/png'), 40, 30));
      final _Img image = _images(doc).single;
      expect(image.width, 40);
      expect(image.filter, 'FlateDecode');
      expect(image.hasSMask, isTrue);
      if (webDeflateAvailable) {
        // browser path: plain RGB rows, no PNG predictor
        final Uint8List rgb = zlibDecode(image.stream);
        expect(rgb, hasLength(40 * 30 * 3));
        for (int p = 0; p < 40 * 30; p++) {
          expect(rgb.sublist(p * 3, p * 3 + 3), rgba.sublist(p * 4, p * 4 + 3),
              reason: 'pixel $p');
        }
      }
    });

    test('pages share the reserved copies', () async {
      final JsPdf doc = _doc(compress: true);
      final String png =
          _href(_png(300, 300, _fill(300, 300, 0, 128, 255, 200)), 'image/png');
      for (int page = 0; page < 4; page++) {
        if (page > 0) doc.addPage();
        await doc.svg(
            _svg(png, 50, 50), const Svg2pdfOptions(maxImageResolution: 144));
      }
      final _Img image = _images(doc).single;
      expect(image.width, 100);
      expect(image.hasSMask, isTrue);
      expect(image.filter, 'FlateDecode');
    });
  });
}
