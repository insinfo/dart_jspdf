import 'dart:convert';
import 'dart:typed_data';

import 'package:jspdf/src/libs/webp_decoder.dart';
import 'package:jspdf/src/modules/addimage.dart';
import 'package:jspdf/src/modules/webp_support.dart';
import 'package:test/test.dart';

import 'assets/webp/webp_fixtures.dart';

// Source patterns mirrored from test/assets/webp/generate_fixtures.py.

List<int> _photo(int x, int y, int w, int h) {
  final int r = (x * 255) ~/ (w - 1);
  final int g = (y * 255) ~/ (h - 1);
  final int b = ((((x >> 2) ^ (y >> 2)) & 7) * 24 +
          40 +
          (((x * 31 + y * 17) * 13) & 15)) &
      255;
  return <int>[r, g, b, 255];
}

List<int> _rgba(int x, int y, int w, int h) {
  final List<int> p = _photo(x, y, w, h);
  int a = ((x + y) * 255) ~/ (w + h - 2);
  if (x < w ~/ 5) {
    a = 0;
  } else if (y >= h - 3) {
    a = 255;
  }
  return <int>[p[0], p[1], p[2], a];
}

int _noise(int x, int y) =>
    (((x * 2654435761 + y * 40503) % 4294967296) >> 13) & 255;

List<int> _noisy(int x, int y, int w, int h) {
  final List<int> p = _photo(x, y, w, h);
  final int n = _noise(x, y);
  return <int>[
    (p[0] * 3 + n) ~/ 4,
    (p[1] * 3 + ((n * 7) & 255)) ~/ 4,
    n,
    255 - (n & 63),
  ];
}

const List<List<int>> _palette = <List<int>>[
  <int>[255, 0, 0, 255],
  <int>[0, 128, 255, 255],
  <int>[20, 200, 40, 128],
];

List<int> _paletteImage(int x, int y, int w, int h) =>
    _palette[((x ~/ 3) + (y ~/ 2)) % 3];

typedef _Pattern = List<int> Function(int x, int y, int w, int h);

const Map<String, _Pattern> _patterns = <String, _Pattern>{
  'photo': _photo,
  'rgba': _rgba,
  'noisy': _noisy,
  'palette': _paletteImage,
};

Uint8List _bytes(String name) => base64Decode(webpFixtures[name]!.base64Data);

int _adler32(Uint8List data) {
  int a = 1;
  int b = 0;
  for (int i = 0; i < data.length; ++i) {
    a = (a + data[i]) % 65521;
    b = (b + a) % 65521;
  }
  return b * 65536 + a;
}

/// Decodes fixture [name] and checks size and libwebp parity.
WebPDecoder _decodeChecked(String name) {
  final WebpFixture f = webpFixtures[name]!;
  final WebPDecoder d = WebPDecoder(_bytes(name));
  expect(d.width, f.width, reason: '$name width');
  expect(d.height, f.height, reason: '$name height');
  expect(d.getData().length, f.width * f.height * 4);
  return d;
}

/// Compares decoded pixels with the fixture's source pattern exactly.
void _expectExact(String name) {
  final WebpFixture f = webpFixtures[name]!;
  final WebPDecoder d = _decodeChecked(name);
  final Uint8List px = d.getData();
  final _Pattern pattern = _patterns[f.pattern]!;
  for (int y = 0; y < d.height; ++y) {
    for (int x = 0; x < d.width; ++x) {
      final List<int> want = pattern(x, y, d.width, d.height);
      final int o = (y * d.width + x) * 4;
      expect(<int>[px[o], px[o + 1], px[o + 2], px[o + 3]], want,
          reason: '$name pixel ($x, $y)');
    }
  }
}

/// Compares decoded RGB with the source pattern within a tolerance (only
/// where the source is not fully transparent) and returns the mean error.
double _expectApprox(String name,
    {required int maxError, required double maxMean}) {
  final WebpFixture f = webpFixtures[name]!;
  final WebPDecoder d = _decodeChecked(name);
  final Uint8List px = d.getData();
  final _Pattern pattern = _patterns[f.pattern]!;
  int sum = 0;
  int count = 0;
  int worst = 0;
  for (int y = 0; y < d.height; ++y) {
    for (int x = 0; x < d.width; ++x) {
      final List<int> want = pattern(x, y, d.width, d.height);
      if (want[3] == 0) continue;
      final int o = (y * d.width + x) * 4;
      for (int c = 0; c < 3; ++c) {
        final int e = (px[o + c] - want[c]).abs();
        sum += e;
        ++count;
        if (e > worst) worst = e;
      }
    }
  }
  final double mean = sum / count;
  expect(worst, lessThanOrEqualTo(maxError), reason: '$name max error');
  expect(mean, lessThanOrEqualTo(maxMean), reason: '$name mean error');
  return mean;
}

void main() {
  group('WebPDecoder libwebp parity', () {
    for (final WebpFixture f in webpFixtures.values) {
      if (f.refAdler == 0) continue;
      test('${f.name} matches dwebp bit-exactly', () {
        final WebPDecoder d = _decodeChecked(f.name);
        expect(_adler32(d.getData()), f.refAdler);
      });
    }
  });

  group('VP8 (lossy)', () {
    test('simple-format lossy image', () {
      final WebPDecoder d = _decodeChecked('lossy');
      expect(d.width, 61);
      expect(d.height, 45);
      expect(d.isLossless, isFalse);
      expect(d.hasAlpha, isFalse);
      expect(d.isAnimated, isFalse);
      final Uint8List px = d.getData();
      for (int i = 3; i < px.length; i += 4) {
        expect(px[i], 255);
      }
      _expectApprox('lossy', maxError: 100, maxMean: 8);
    });

    test('simple loop filter with sharpness', () {
      _expectApprox('lossy_simple', maxError: 100, maxMean: 8);
    });

    test('segments and strong filtering', () {
      _expectApprox('lossy_segments', maxError: 128, maxMean: 12);
    });

    test('high quality noisy image', () {
      // Blue carries per-pixel noise, which 4:2:0 chroma cannot represent.
      _expectApprox('lossy_noise', maxError: 128, maxMean: 24);
    });
  });

  group('VP8X + ALPH', () {
    for (final String name in <String>['lossy_alpha', 'lossy_alpha_raw']) {
      test('$name alpha plane is exact, colors approximate', () {
        final WebPDecoder d = _decodeChecked(name);
        expect(d.hasAlpha, isTrue);
        expect(d.isLossless, isFalse);
        final Uint8List px = d.getData();
        for (int y = 0; y < d.height; ++y) {
          for (int x = 0; x < d.width; ++x) {
            expect(px[(y * d.width + x) * 4 + 3],
                _rgba(x, y, d.width, d.height)[3],
                reason: '$name alpha ($x, $y)');
          }
        }
        _expectApprox(name, maxError: 100, maxMean: 8);
      });
    }
  });

  group('VP8L (lossless)', () {
    test('RGBA with alpha and preserved transparent colors', () {
      _expectExact('lossless');
      final WebPDecoder d = WebPDecoder(_bytes('lossless'));
      expect(d.isLossless, isTrue);
      expect(d.hasAlpha, isTrue);
    });

    test('opaque photo-like image', () => _expectExact('lossless_photo'));

    test('3-color palette (packed color indexing)', () {
      _expectExact('lossless_palette');
    });

    test('noisy image (predictors, cross color, color cache)', () {
      _expectExact('lossless_noise');
    });
  });

  group('animation', () {
    test('first frame is composited onto the canvas', () {
      final WebPDecoder d = _decodeChecked('animated');
      expect(d.isAnimated, isTrue);
      expect(d.frameCount, 2);
      expect(d.width, 26);
      expect(d.height, 18);
      final Uint8List px = d.getData();
      for (int y = 0; y < d.height; ++y) {
        for (int x = 0; x < d.width; ++x) {
          final int o = (y * d.width + x) * 4;
          final bool inside = x >= 4 && x < 24 && y >= 2 && y < 16;
          final List<int> want =
              inside ? _photo(x - 4, y - 2, 20, 14) : <int>[0, 0, 0, 0];
          expect(<int>[px[o], px[o + 1], px[o + 2], px[o + 3]], want,
              reason: 'canvas pixel ($x, $y)');
        }
      }
    });
  });

  group('errors and detection', () {
    test('isWebP', () {
      expect(WebPDecoder.isWebP(_bytes('lossy')), isTrue);
      expect(WebPDecoder.isWebP(Uint8List.fromList(<int>[0x42, 0x4d, 0, 0])),
          isFalse);
      expect(getImageFileTypeByImageData(_bytes('lossless')), 'WEBP');
    });

    test('rejects non-WebP data', () {
      expect(() => WebPDecoder(Uint8List.fromList(List<int>.filled(32, 7))),
          throwsFormatException);
    });

    test('rejects truncated files', () {
      for (final String name in <String>['lossy', 'lossless', 'lossy_alpha']) {
        final Uint8List full = _bytes(name);
        final Uint8List cut = Uint8List.sublistView(full, 0, full.length ~/ 2);
        expect(() => WebPDecoder(cut), throwsFormatException, reason: name);
      }
    });

    test('rejects a corrupted VP8L stream', () {
      final Uint8List data = Uint8List.fromList(_bytes('lossless'));
      for (int i = 30; i < data.length; ++i) {
        data[i] = 0xff;
      }
      expect(() => WebPDecoder(data), throwsFormatException);
    });
  });

  group('processWEBP', () {
    test('opaque lossy image has no SMask', () {
      final PdfImage img = processWEBP(_bytes('lossy'), 3, 'w1');
      expect(img.width, 61);
      expect(img.height, 45);
      expect(img.index, 3);
      expect(img.alias, 'w1');
      expect(img.colorSpace, ColorSpaces.deviceRGB);
      expect(img.bitsPerComponent, 8);
      expect(img.data.length, 61 * 45 * 3);
      expect(img.sMask, isNull);
    });

    test('lossless RGBA image carries the alpha SMask', () {
      final PdfImage img = processWEBP(_bytes('lossless'), 1);
      expect(img.data.length, 29 * 19 * 3);
      expect(img.sMask, isNotNull);
      expect(img.sMask!.length, 29 * 19);
      expect(img.sMask![0], 0);
      // Pixel (10, 5): RGB and alpha from the source pattern.
      final List<int> want = _rgba(10, 5, 29, 19);
      final int o = 5 * 29 + 10;
      expect(img.data.sublist(o * 3, o * 3 + 3), want.sublist(0, 3));
      expect(img.sMask![o], want[3]);
    });

    test('lossy image with ALPH carries the SMask', () {
      final PdfImage img = processWEBP(_bytes('lossy_alpha'), 1);
      expect(img.sMask, isNotNull);
      expect(img.width, 29);
    });
  });
}
