import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:jspdf/src/libs/jpeg_decoder.dart';
import 'package:jspdf/src/libs/jpeg_encoder.dart';
import 'package:test/test.dart';

import 'assets/jpeg/jpeg_fixtures.dart';

/// Max and mean absolute difference between decoder output and reference.
class _Diff {
  _Diff(this.max, this.mean);
  final int max;
  final double mean;
}

_Diff _compare(JpegFixture f, JpegDecoder d) {
  final Uint8List ref = base64Decode(f.reference);
  final Uint8List ours;
  if (f.channels == 1) {
    ours = d.getPixels();
  } else {
    final Uint8List rgba = d.getRgba();
    ours = Uint8List(f.width * f.height * 3);
    for (int i = 0, j = 0; i < ours.length; i += 3, j += 4) {
      ours[i] = rgba[j];
      ours[i + 1] = rgba[j + 1];
      ours[i + 2] = rgba[j + 2];
    }
  }
  expect(ours.length, ref.length, reason: f.name);
  int max = 0;
  int sum = 0;
  for (int i = 0; i < ref.length; i++) {
    final int e = (ours[i] - ref[i]).abs();
    sum += e;
    if (e > max) max = e;
  }
  return _Diff(max, sum / ref.length);
}

JpegFixture _fixture(String name) =>
    jpegFixtures.firstWhere((JpegFixture f) => f.name == name);

Uint8List _bytes(String name) => base64Decode(_fixture(name).jpeg);

/// Expected [_adler] combination of all fuzz outputs.
const int _kFuzzHash = 1744032886;

/// Small deterministic PRNG (same sequence on VM and web).
class _Rng {
  _Rng(this._s);
  int _s;
  int next(int n) {
    // Park-Miller: products stay below 2^53, so the web agrees.
    _s = (_s * 48271) % 2147483647;
    return _s % n;
  }
}

/// Splits a JPEG into (marker, segment bytes) up to the first SOS; the
/// remainder (SOS segment + entropy data + EOI) is returned last with
/// marker 0xDA.
List<MapEntry<int, Uint8List>> _segments(Uint8List b) {
  final List<MapEntry<int, Uint8List>> out = <MapEntry<int, Uint8List>>[];
  int p = 2;
  while (p + 4 <= b.length) {
    final int m = b[p + 1];
    if (m == 0xDA) {
      out.add(MapEntry<int, Uint8List>(m, Uint8List.sublistView(b, p)));
      break;
    }
    final int len = (b[p + 2] << 8) | b[p + 3];
    out.add(
        MapEntry<int, Uint8List>(m, Uint8List.sublistView(b, p, p + 2 + len)));
    p += 2 + len;
  }
  return out;
}

Uint8List _join(List<MapEntry<int, Uint8List>> segs) {
  final BytesBuilder bb = BytesBuilder()..add(<int>[0xFF, 0xD8]);
  for (final MapEntry<int, Uint8List> s in segs) {
    bb.add(s.value);
  }
  return bb.toBytes();
}

/// Adler-32 (exact on the VM and on the web).
int _adler(Uint8List d) {
  int a = 1;
  int b = 0;
  for (int i = 0; i < d.length; i++) {
    a = (a + d[i]) % 65521;
    b = (b + a) % 65521;
  }
  return b * 65536 + a;
}

void main() {
  group('JpegDecoder vs libjpeg-turbo (djpeg -dct int)', () {
    for (final JpegFixture f in jpegFixtures) {
      test(f.name, () {
        final JpegDecoder d = JpegDecoder(base64Decode(f.jpeg));
        expect(d.width, f.width);
        expect(d.height, f.height);
        final _Diff diff = _compare(f, d);
        // ignore: avoid_print
        print('${f.name.padRight(26)} max=${diff.max} '
            'mean=${diff.mean.toStringAsFixed(4)}');
        expect(diff.max, lessThanOrEqualTo(f.tolerance), reason: f.name);
      });
    }
  });

  group('metadata', () {
    test('isJpeg', () {
      expect(JpegDecoder.isJpeg(_bytes('baseline_420')), isTrue);
      expect(
          JpegDecoder.isJpeg(Uint8List.fromList(<int>[0x89, 0x50])), isFalse);
      expect(JpegDecoder.isJpeg(Uint8List(0)), isFalse);
    });

    test('flags and colour spaces', () {
      final JpegDecoder b = JpegDecoder(_bytes('baseline_420'));
      expect(b.components, 3);
      expect(b.isProgressive, isFalse);
      expect(b.isArithmetic, isFalse);
      expect(b.isJfif, isTrue);
      expect(b.colorSpace, JpegColorSpace.yCbCr);
      expect(b.exifOrientation, isNull);
      expect(b.isComplete, isTrue);
      expect(b.pixelChannels, 3);
      expect(b.getPixels().length, b.width * b.height * 3);

      final JpegDecoder p = JpegDecoder(_bytes('progressive_420'));
      expect(p.isProgressive, isTrue);
      final JpegDecoder a = JpegDecoder(_bytes('arithmetic_progressive'));
      expect(a.isProgressive, isTrue);
      expect(a.isArithmetic, isTrue);

      final JpegDecoder g = JpegDecoder(_bytes('baseline_gray'));
      expect(g.colorSpace, JpegColorSpace.gray);
      expect(g.pixelChannels, 1);

      final JpegDecoder rgb = JpegDecoder(_bytes('rgb'));
      expect(rgb.colorSpace, JpegColorSpace.rgb);
      expect(rgb.adobeTransform, 0);

      final JpegDecoder y = JpegDecoder(_bytes('ycck'));
      expect(y.components, 4);
      expect(y.colorSpace, JpegColorSpace.ycck);
      expect(y.adobeTransform, 2);
      expect(y.pixelChannels, 4);

      final JpegDecoder c = JpegDecoder(_bytes('cmyk'));
      expect(c.colorSpace, JpegColorSpace.cmyk);

      expect(JpegDecoder(_bytes('precision12')).precision, 12);
    });

    test('CMYK pixels are ink amounts and invertCmyk flips them', () {
      final Uint8List data = _bytes('cmyk');
      final Uint8List inks = JpegDecoder(data).getPixels();
      final Uint8List raw = JpegDecoder(data, invertCmyk: false).getPixels();
      expect(inks.length, raw.length);
      for (int i = 0; i < inks.length; i++) {
        expect(inks[i], 255 - raw[i]);
      }
      // getRgba is consistent with the ink values: R = (255-C)(255-K)/255.
      final Uint8List rgba = JpegDecoder(data).getRgba();
      for (int p = 0; p < 50; p++) {
        final int c = inks[p * 4];
        final int k = inks[p * 4 + 3];
        expect(rgba[p * 4], ((255 - c) * (255 - k) / 255).round());
        expect(rgba[p * 4 + 3], 255);
      }
    });

    test('truncated data is reported', () {
      expect(JpegDecoder(_bytes('truncated_baseline')).isComplete, isFalse);
      expect(JpegDecoder(_bytes('truncated_progressive')).isComplete, isFalse);
    });
  });

  group('EXIF orientation', () {
    test('is exposed and not applied by default', () {
      final JpegDecoder d = JpegDecoder(_bytes('exif_orientation6'));
      expect(d.exifOrientation, 6);
      expect(d.width, 37);
      expect(d.height, 29);
      final JpegOrientedImage o = d.getOrientedRgba();
      expect(o.width, 29);
      expect(o.height, 37);
      final Uint8List src = d.getRgba();
      // Rotating 90 degrees clockwise moves the top-left pixel to the
      // top-right corner.
      final int dst = (0 * o.width + (o.width - 1)) * 4;
      expect(o.pixels.sublist(dst, dst + 4), src.sublist(0, 4));
    });

    test('all eight orientations', () {
      // 3x2 image, one channel: values 0..5 row-major.
      final Uint8List px = Uint8List.fromList(<int>[0, 1, 2, 3, 4, 5]);
      List<int> run(int o) =>
          applyJpegOrientation(px, 3, 2, o, channels: 1).pixels;
      expect(run(1), <int>[0, 1, 2, 3, 4, 5]);
      expect(run(2), <int>[2, 1, 0, 5, 4, 3]);
      expect(run(3), <int>[5, 4, 3, 2, 1, 0]);
      expect(run(4), <int>[3, 4, 5, 0, 1, 2]);
      expect(run(5), <int>[0, 3, 1, 4, 2, 5]);
      expect(run(6), <int>[3, 0, 4, 1, 5, 2]);
      expect(run(7), <int>[5, 2, 4, 1, 3, 0]);
      expect(run(8), <int>[2, 5, 1, 4, 0, 3]);
      expect(applyJpegOrientation(px, 3, 2, 6, channels: 1).width, 2);
    });
  });

  group('stream features', () {
    test('DNL marker defines the height', () {
      final Uint8List orig = _bytes('baseline_420');
      final List<MapEntry<int, Uint8List>> segs = _segments(orig);
      final int i =
          segs.indexWhere((MapEntry<int, Uint8List> e) => e.key == 0xC0);
      final Uint8List sof = Uint8List.fromList(segs[i].value);
      sof[5] = 0;
      sof[6] = 0;
      segs[i] = MapEntry<int, Uint8List>(0xC0, sof);
      final Uint8List tail = segs.last.value;
      segs.last = MapEntry<int, Uint8List>(
          0xDA,
          Uint8List.fromList(<int>[
            ...tail.sublist(0, tail.length - 2),
            0xFF, 0xDC, 0x00, 0x04, 0x00, 29, // DNL: 29 lines
            0xFF, 0xD9,
          ]));
      final JpegDecoder d = JpegDecoder(_join(segs));
      expect(d.height, 29);
      expect(d.getRgba(), JpegDecoder(orig).getRgba());
    });

    test('missing DHT falls back to the standard tables (Motion-JPEG)', () {
      final Uint8List orig = _bytes('baseline_420');
      final List<MapEntry<int, Uint8List>> segs = _segments(orig)
        ..removeWhere((MapEntry<int, Uint8List> e) => e.key == 0xC4);
      expect(JpegDecoder(_join(segs)).getRgba(), JpegDecoder(orig).getRgba());
    });

    test('lossless and hierarchical frames are rejected', () {
      for (final int sof in <int>[0xC3, 0xC5, 0xCB, 0xCF]) {
        final Uint8List b = Uint8List.fromList(_bytes('baseline_420'));
        for (int p = 2; p + 1 < b.length; p++) {
          if (b[p] == 0xFF && b[p + 1] == 0xC0) {
            b[p + 1] = sof;
            break;
          }
        }
        expect(() => JpegDecoder(b), throwsFormatException);
      }
    });

    test('little-endian EXIF and ICC profile chunks', () {
      final Uint8List orig = _bytes('baseline_420');
      final List<int> tiff = <int>[
        0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, // header
        0x01, 0x00, // one entry
        0x12, 0x01, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00, 0x03, 0x00, 0, 0,
        0x00, 0x00, 0x00, 0x00,
      ];
      final List<int> exif = <int>[0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff];
      List<int> app(int m, List<int> payload) => <int>[
            0xFF,
            m,
            (payload.length + 2) >> 8,
            (payload.length + 2) & 255,
            ...payload,
          ];
      List<int> icc(int seq, List<int> data) =>
          app(0xE2, <int>[...'ICC_PROFILE'.codeUnits, 0, seq, 2, ...data]);
      final Uint8List b = Uint8List.fromList(<int>[
        0xFF,
        0xD8,
        ...app(0xE1, exif),
        ...icc(2, <int>[4, 5, 6]),
        ...icc(1, <int>[1, 2, 3]),
        ...orig.sublist(2),
      ]);
      final JpegDecoder d = JpegDecoder(b);
      expect(d.exifOrientation, 3);
      expect(d.iccProfile, <int>[1, 2, 3, 4, 5, 6]);
      expect(JpegDecoder(orig).iccProfile, isNull);
    });
  });

  group('JpegEncoder round trip', () {
    for (final int quality in <int>[50, 90, 100]) {
      test('quality $quality', () {
        const int w = 96;
        const int h = 64;
        final Uint8List rgba = Uint8List(w * h * 4);
        for (int y = 0; y < h; y++) {
          for (int x = 0; x < w; x++) {
            final int o = (y * w + x) * 4;
            rgba[o] = (128 + 100 * math.sin(x / 9.0)).round();
            rgba[o + 1] = (x * 255) ~/ (w - 1);
            rgba[o + 2] = (y * 255) ~/ (h - 1);
            rgba[o + 3] = 255;
          }
        }
        final Uint8List jpg = JpegEncoder(quality).encode(rgba, w, h);
        final Uint8List out = decodeJpegToRgba(jpg);
        double se = 0;
        for (int i = 0; i < out.length; i++) {
          if ((i & 3) == 3) continue;
          final int e = out[i] - rgba[i];
          se += e * e;
        }
        final double mse = se / (w * h * 3);
        final double psnr = 10 * math.log(255 * 255 / mse) / math.ln10;
        // ignore: avoid_print
        print('encoder q$quality PSNR=${psnr.toStringAsFixed(2)} dB');
        expect(psnr, greaterThan(quality >= 90 ? 40 : 32));
      });
    }
  });

  group('robustness', () {
    test('rejects non-JPEG and header damage with FormatException', () {
      expect(() => JpegDecoder(Uint8List.fromList(<int>[1, 2, 3])),
          throwsFormatException);
      expect(() => JpegDecoder(Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF])),
          throwsFormatException);
      final Uint8List b = _bytes('baseline_420');
      expect(() => JpegDecoder(Uint8List.sublistView(b, 0, 200)),
          throwsFormatException);
    });

    test('rejects images above maxPixels', () {
      expect(() => JpegDecoder(_bytes('baseline_420'), maxPixels: 100),
          throwsFormatException);
    });

    test(
        'fuzz: random corruption never throws anything but '
        'FormatException', () {
      final _Rng rng = _Rng(12345);
      int ok = 0;
      int rejected = 0;
      int hash = 0;
      for (final JpegFixture f in jpegFixtures) {
        final Uint8List orig = base64Decode(f.jpeg);
        for (int iter = 0; iter < 120; iter++) {
          final Uint8List data = Uint8List.fromList(orig);
          Uint8List input = data;
          switch (iter % 4) {
            case 0: // flip random bytes
              final int n = 1 + rng.next(8);
              for (int i = 0; i < n; i++) {
                data[rng.next(data.length)] = rng.next(256);
              }
            case 1: // truncate
              input = Uint8List.sublistView(data, 0, rng.next(data.length));
            case 2: // corrupt a burst inside the second half
              final int start = data.length ~/ 2 + rng.next(data.length ~/ 2);
              for (int i = start; i < data.length && i < start + 16; i++) {
                data[i] = rng.next(256);
              }
            default: // flip header bytes
              final int n = 1 + rng.next(3);
              for (int i = 0; i < n; i++) {
                data[rng.next(math.min(data.length, 700))] ^= 1 << rng.next(8);
              }
          }
          try {
            final JpegDecoder d = JpegDecoder(input, maxPixels: 1 << 22);
            final Uint8List rgba = d.getRgba();
            expect(rgba.length, d.width * d.height * 4);
            d.getPixels();
            hash = (hash * 31 + _adler(rgba)) % 2147483647;
            ok++;
          } on FormatException {
            rejected++;
          }
        }
      }
      // ignore: avoid_print
      print('fuzz: $ok decoded, $rejected rejected, hash $hash');
      expect(ok + rejected, jpegFixtures.length * 120);
      // The decoded output of corrupt data must be identical on the VM and
      // on the web. (Update when the decoder intentionally changes.)
      expect(hash, _kFuzzHash);
    });
  });
}
