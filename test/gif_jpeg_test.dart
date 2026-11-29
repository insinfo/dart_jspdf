import 'dart:math';
import 'dart:typed_data';

import 'package:jspdf/src/libs/jpeg_encoder.dart';
import 'package:jspdf/src/libs/omggif.dart';
import 'package:jspdf/src/modules/addimage.dart';
import 'package:jspdf/src/modules/gif_support.dart';
import 'package:jspdf/src/modules/jpeg_support.dart';
import 'package:test/test.dart';

/// 4-color palette used by the hand-crafted GIFs: red, green, blue, white.
const List<int> _rgbw = <int>[
  0xff, 0x00, 0x00, //
  0x00, 0xff, 0x00, //
  0x00, 0x00, 0xff, //
  0xff, 0xff, 0xff, //
];

/// Hand-crafted 2x2 GIF with pixel indices [0, 1, 1, 0].
///
/// LZW stream (min code size 2): CLEAR(4) 0 1 1 | 0 EOI(5) where the last
/// two codes are 4 bits wide → bytes 0x44 0x02 0x05.
Uint8List _handCraftedGif({
  bool gif87 = false,
  int? transparentIndex,
  List<int> extraBlocks = const <int>[],
}) {
  return Uint8List.fromList(<int>[
    0x47, 0x49, 0x46, 0x38, gif87 ? 0x37 : 0x39, 0x61, // GIF8xa
    0x02, 0x00, 0x02, 0x00, // 2x2
    0x81, // global color table, 4 entries
    0x00, 0x00, // background, aspect
    ..._rgbw,
    ...extraBlocks,
    if (transparentIndex != null) ...<int>[
      0x21, 0xf9, 0x04, 0x01, 0x00, 0x00, transparentIndex, 0x00, //
    ],
    0x2c, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x02, 0x00, 0x00, // descriptor
    0x02, 0x03, 0x44, 0x02, 0x05, 0x00, // LZW data
    0x3b, // trailer
  ]);
}

/// Returns the RGBA tuple of pixel (x, y) in a [width]-wide buffer.
List<int> _px(Uint8List rgba, int width, int x, int y) {
  final int o = (y * width + x) * 4;
  return <int>[rgba[o], rgba[o + 1], rgba[o + 2], rgba[o + 3]];
}

/// Encodes indexed pixels with [GifWriter] into a trimmed byte array.
Uint8List _writeGif(
  int width,
  int height,
  void Function(GifWriter writer) frames, {
  List<int>? palette,
  int? loop,
}) {
  final Uint8List buf = Uint8List(4096 + width * height * 4);
  final GifWriter writer =
      GifWriter(buf, width, height, palette: palette, loop: loop);
  frames(writer);
  final int length = writer.end();
  return Uint8List.fromList(buf.sublist(0, length));
}

/// Finds the first SOF0 marker and returns [height, width, components].
List<int> _sof0(Uint8List jpeg) {
  for (int i = 0; i + 9 < jpeg.length; i++) {
    if (jpeg[i] == 0xff && jpeg[i + 1] == 0xc0) {
      return <int>[
        (jpeg[i + 5] << 8) | jpeg[i + 6],
        (jpeg[i + 7] << 8) | jpeg[i + 8],
        jpeg[i + 9],
      ];
    }
  }
  return <int>[];
}

void main() {
  // ==========================================================================
  // GifReader — hand-crafted streams
  // ==========================================================================

  group('GifReader (hand-crafted)', () {
    test('decodes a 2x2 GIF89a with a global palette', () {
      final GifReader reader = GifReader(_handCraftedGif());
      expect(reader.width, 2);
      expect(reader.height, 2);
      expect(reader.numFrames(), 1);
      expect(reader.loopCount(), isNull);
      expect(reader.globalPaletteSize, 4);

      final Uint8List rgba = reader.decodeFrameRGBA(0);
      expect(_px(rgba, 2, 0, 0), <int>[255, 0, 0, 255]);
      expect(_px(rgba, 2, 1, 0), <int>[0, 255, 0, 255]);
      expect(_px(rgba, 2, 0, 1), <int>[0, 255, 0, 255]);
      expect(_px(rgba, 2, 1, 1), <int>[255, 0, 0, 255]);
    });

    test('decodes GIF87a identically', () {
      final Uint8List a =
          GifReader(_handCraftedGif(gif87: true)).decodeFrameRGBA(0);
      final Uint8List b = GifReader(_handCraftedGif()).decodeFrameRGBA(0);
      expect(a, b);
    });

    test('BGRA blit swaps red and blue', () {
      final GifReader reader = GifReader(_handCraftedGif());
      final Uint8List bgra = Uint8List(16);
      reader.decodeAndBlitFrameBGRA(0, bgra);
      expect(_px(bgra, 2, 0, 0), <int>[0, 0, 255, 255]);
    });

    test('transparent index leaves pixels untouched', () {
      final GifReader reader = GifReader(_handCraftedGif(transparentIndex: 1));
      expect(reader.frameInfo(0).transparentIndex, 1);

      final Uint8List rgba = reader.decodeFrameRGBA(0);
      expect(_px(rgba, 2, 0, 0), <int>[255, 0, 0, 255]);
      expect(_px(rgba, 2, 1, 0), <int>[0, 0, 0, 0]);
      expect(_px(rgba, 2, 0, 1), <int>[0, 0, 0, 0]);

      // Compositing over existing content keeps it in transparent spots.
      final Uint8List canvas = Uint8List(16)..fillRange(0, 16, 7);
      reader.decodeAndBlitFrameRGBA(0, canvas);
      expect(_px(canvas, 2, 1, 0), <int>[7, 7, 7, 7]);
      expect(_px(canvas, 2, 1, 1), <int>[255, 0, 0, 255]);
    });

    test('skips comment, plain text and unknown application extensions', () {
      final Uint8List gif = _handCraftedGif(extraBlocks: <int>[
        // Comment extension "hi".
        0x21, 0xfe, 0x02, 0x68, 0x69, 0x00,
        // Unknown application extension (XMP-like) with one sub-block.
        0x21, 0xff, 0x0b, //
        0x58, 0x4d, 0x50, 0x20, 0x44, 0x61, 0x74, 0x61, 0x58, 0x4d, 0x50,
        0x03, 0x01, 0x02, 0x03, 0x00,
        // Plain text extension (label 0x01) with a 12-byte header block.
        0x21, 0x01, 0x0c, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x00,
      ]);
      final GifReader reader = GifReader(gif);
      expect(reader.numFrames(), 1);
      expect(reader.loopCount(), isNull);
      expect(_px(reader.decodeFrameRGBA(0), 2, 1, 1), <int>[255, 0, 0, 255]);
    });

    test('rejects invalid headers and truncated data', () {
      expect(
        () => GifReader(Uint8List.fromList(<int>[0x47, 0x49, 0x46, 0x38])),
        throwsFormatException,
      );
      expect(
        () => GifReader(
            Uint8List.fromList('GIF88a'.codeUnits + List<int>.filled(20, 0))),
        throwsFormatException,
      );
      final Uint8List good = _handCraftedGif();
      // Cut inside the LZW sub-blocks.
      expect(
        () => GifReader(Uint8List.sublistView(good, 0, good.length - 4)),
        throwsFormatException,
      );
    });

    test('frameInfo out of range throws', () {
      final GifReader reader = GifReader(_handCraftedGif());
      expect(() => reader.frameInfo(1), throwsRangeError);
    });
  });

  // ==========================================================================
  // GifWriter / GifReader round-trips
  // ==========================================================================

  group('GifWriter round-trip', () {
    test('3x3 with global palette', () {
      const List<int> palette = <int>[0x000000, 0xff0000, 0x00ff00, 0x0000ff];
      const List<int> indices = <int>[0, 1, 2, 3, 0, 1, 2, 3, 0];
      final Uint8List gif = _writeGif(3, 3, (GifWriter w) {
        w.addFrame(0, 0, 3, 3, indices);
      }, palette: palette);

      expect(gif.sublist(0, 6), 'GIF89a'.codeUnits);
      expect(gif.last, 0x3b);
      final GifReader reader = GifReader(gif);
      final Uint8List rgba = reader.decodeFrameRGBA(0);
      for (int i = 0; i < 9; i++) {
        final int rgb = palette[indices[i]];
        expect(_px(rgba, 3, i % 3, i ~/ 3), <int>[
          (rgb >> 16) & 0xff,
          (rgb >> 8) & 0xff,
          rgb & 0xff,
          255,
        ]);
      }
      expect(reader.frameInfo(0).hasLocalPalette, isFalse);
    });

    test('local palette, multi-frame, delay, disposal, transparency, loop', () {
      final Uint8List gif = _writeGif(4, 4, (GifWriter w) {
        w.addFrame(0, 0, 4, 4, List<int>.filled(16, 1), delay: 10);
        w.addFrame(1, 1, 2, 2, <int>[0, 1, 1, 0],
            palette: <int>[0x112233, 0x445566],
            transparent: 0,
            disposal: 2,
            delay: 25);
      }, palette: <int>[0x000000, 0xffffff], loop: 0);

      final GifReader reader = GifReader(gif);
      expect(reader.numFrames(), 2);
      expect(reader.loopCount(), 0);

      final GifFrameInfo f0 = reader.frameInfo(0);
      expect(f0.delay, 10);
      expect(f0.disposal, 0);
      expect(f0.transparentIndex, isNull);
      expect(f0.hasLocalPalette, isFalse);

      final GifFrameInfo f1 = reader.frameInfo(1);
      expect(<int>[f1.x, f1.y, f1.width, f1.height], <int>[1, 1, 2, 2]);
      expect(f1.delay, 25);
      expect(f1.disposal, 2);
      expect(f1.transparentIndex, 0);
      expect(f1.hasLocalPalette, isTrue);
      expect(f1.paletteSize, 2);
      expect(f1.interlaced, isFalse);

      // Composite frame 1 over frame 0.
      final Uint8List canvas = reader.decodeFrameRGBA(0);
      expect(_px(canvas, 4, 0, 0), <int>[255, 255, 255, 255]);
      reader.decodeAndBlitFrameRGBA(1, canvas);
      expect(_px(canvas, 4, 1, 1), <int>[255, 255, 255, 255]); // transparent
      expect(_px(canvas, 4, 2, 1), <int>[0x44, 0x55, 0x66, 255]);
      expect(_px(canvas, 4, 1, 2), <int>[0x44, 0x55, 0x66, 255]);
      expect(_px(canvas, 4, 2, 2), <int>[255, 255, 255, 255]); // transparent
      expect(_px(canvas, 4, 3, 3), <int>[255, 255, 255, 255]);

      // Frame 1 alone on an empty canvas only covers its sub-rectangle.
      final Uint8List alone = reader.decodeFrameRGBA(1);
      expect(_px(alone, 4, 0, 0), <int>[0, 0, 0, 0]);
      expect(_px(alone, 4, 2, 1), <int>[0x44, 0x55, 0x66, 255]);
    });

    test('large random 256-color image exercises 12-bit codes and clears', () {
      const int w = 120;
      const int h = 90;
      final Random random = Random(42);
      final List<int> palette =
          List<int>.generate(256, (int i) => (i << 16) | ((255 - i) << 8) | i);
      final List<int> indices =
          List<int>.generate(w * h, (int _) => random.nextInt(256));
      final Uint8List gif = _writeGif(w, h, (GifWriter writer) {
        writer.addFrame(0, 0, w, h, indices);
      }, palette: palette);

      final Uint8List rgba = GifReader(gif).decodeFrameRGBA(0);
      for (int i = 0; i < w * h; i++) {
        expect(rgba[i * 4], indices[i], reason: 'pixel $i red');
        expect(rgba[i * 4 + 1], 255 - indices[i], reason: 'pixel $i green');
      }
    });

    test('highly repetitive image compresses and round-trips', () {
      const int w = 200;
      const int h = 100;
      final List<int> indices =
          List<int>.generate(w * h, (int i) => (i ~/ 37) % 2);
      final Uint8List gif = _writeGif(w, h, (GifWriter writer) {
        writer.addFrame(0, 0, w, h, indices);
      }, palette: <int>[0x000000, 0xffffff]);
      expect(gif.length, lessThan(w * h ~/ 4));

      final Uint8List rgba = GifReader(gif).decodeFrameRGBA(0);
      for (int i = 0; i < w * h; i++) {
        expect(rgba[i * 4], indices[i] * 255);
      }
    });

    test('interlaced frames are de-interlaced (tall and short)', () {
      for (final int h in <int>[10, 3, 1, 5, 17]) {
        // Rows stored in interlaced order: 0,8,.. 4,12,.. 2,6,.. 1,3,..
        final List<int> storedRows = <int>[
          for (int r = 0; r < h; r += 8) r,
          for (int r = 4; r < h; r += 8) r,
          for (int r = 2; r < h; r += 4) r,
          for (int r = 1; r < h; r += 2) r,
        ];
        const int w = 2;
        final List<int> palette =
            List<int>.generate(32, (int i) => (i * 8) << 16);
        final List<int> indices = <int>[
          for (final int r in storedRows) ...<int>[r, r],
        ];
        final Uint8List gif = _writeGif(w, h, (GifWriter writer) {
          writer.addFrame(0, 0, w, h, indices);
        }, palette: palette);
        // Set the interlace flag: descriptor at 6 + 7 + 32 * 3.
        const int descriptor = 6 + 7 + 32 * 3;
        expect(gif[descriptor], 0x2c);
        gif[descriptor + 9] |= 0x40;

        final GifReader reader = GifReader(gif);
        expect(reader.frameInfo(0).interlaced, isTrue);
        final Uint8List rgba = reader.decodeFrameRGBA(0);
        for (int y = 0; y < h; y++) {
          expect(_px(rgba, w, 1, y)[0], y * 8, reason: 'h=$h row $y');
        }
      }
    });

    test('frames overhanging the logical screen are clipped', () {
      final Uint8List gif = _writeGif(2, 2, (GifWriter writer) {
        writer.addFrame(1, 1, 3, 3, List<int>.filled(9, 1));
      }, palette: <int>[0x000000, 0x00ff00]);
      final Uint8List rgba = GifReader(gif).decodeFrameRGBA(0);
      expect(_px(rgba, 2, 0, 0), <int>[0, 0, 0, 0]);
      expect(_px(rgba, 2, 1, 1), <int>[0, 255, 0, 255]);
    });

    test('writer validates arguments', () {
      final Uint8List buf = Uint8List(256);
      expect(() => GifWriter(buf, 0, 1), throwsArgumentError);
      expect(
        () => GifWriter(buf, 1, 1, palette: <int>[1, 2, 3]),
        throwsArgumentError,
      );
      expect(
        () => GifWriter(buf, 1, 1, palette: <int>[1, 2], background: 0),
        throwsArgumentError,
      );
      final GifWriter writer = GifWriter(buf, 2, 2);
      expect(() => writer.addFrame(0, 0, 2, 2, <int>[0, 0, 0, 0]),
          throwsArgumentError); // no palette
      expect(
        () =>
            writer.addFrame(0, 0, 2, 2, <int>[0], palette: <int>[0, 0xffffff]),
        throwsArgumentError,
      );
      expect(
        () => writer.addFrame(0, 0, 1, 1, <int>[0],
            palette: <int>[0, 0xffffff], transparent: 2),
        throwsArgumentError,
      );
    });

    test('end() can be undone by adding another frame', () {
      final Uint8List buf = Uint8List(512);
      final GifWriter writer =
          GifWriter(buf, 1, 1, palette: <int>[0x000000, 0xffffff]);
      writer.addFrame(0, 0, 1, 1, <int>[0]);
      final int firstEnd = writer.end();
      expect(writer.end(), firstEnd); // idempotent
      writer.addFrame(0, 0, 1, 1, <int>[1]);
      writer.end();
      final GifReader reader = GifReader(writer.getOutput());
      expect(reader.numFrames(), 2);
      expect(
          _px(reader.decodeFrameRGBA(1), 1, 0, 0), <int>[255, 255, 255, 255]);
    });
  });

  // ==========================================================================
  // gif_support
  // ==========================================================================

  group('processGIF89A / processGIF87A', () {
    test('opaque GIF becomes DeviceRGB without SMask', () {
      final PdfImage image = processGIF89A(_handCraftedGif(), 3, 'g1');
      expect(image.width, 2);
      expect(image.height, 2);
      expect(image.index, 3);
      expect(image.alias, 'g1');
      expect(image.colorSpace, ColorSpaces.deviceRGB);
      expect(image.bitsPerComponent, 8);
      expect(image.sMask, isNull);
      expect(image.data, <int>[
        255, 0, 0, 0, 255, 0, //
        0, 255, 0, 255, 0, 0, //
      ]);
    });

    test('transparent GIF produces an alpha SMask', () {
      final PdfImage image =
          processGIF87A(_handCraftedGif(gif87: true, transparentIndex: 0), 1);
      expect(image.sMask, isNotNull);
      expect(image.sMask, <int>[0, 255, 255, 0]);
    });

    test('file type detection recognises both GIF versions', () {
      expect(getImageFileTypeByImageData(_handCraftedGif()), 'GIF89a');
      expect(
        getImageFileTypeByImageData(_handCraftedGif(gif87: true)),
        'GIF87a',
      );
    });
  });

  // ==========================================================================
  // JpegEncoder
  // ==========================================================================

  group('JpegEncoder', () {
    Uint8List gradient(int w, int h) {
      final Uint8List rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int o = (y * w + x) * 4;
          rgba[o] = (x * 255) ~/ (w > 1 ? w - 1 : 1);
          rgba[o + 1] = (y * 255) ~/ (h > 1 ? h - 1 : 1);
          rgba[o + 2] = ((x + y) * 7) & 0xff;
          rgba[o + 3] = 255;
        }
      }
      return rgba;
    }

    test('produces SOI/EOI framing and a correct SOF0', () {
      final Uint8List jpeg = JpegEncoder(90).encode(gradient(13, 7), 13, 7);
      expect(jpeg.sublist(0, 2), <int>[0xff, 0xd8]);
      expect(jpeg.sublist(jpeg.length - 2), <int>[0xff, 0xd9]);
      // JFIF APP0 directly after SOI.
      expect(jpeg.sublist(2, 4), <int>[0xff, 0xe0]);
      expect(String.fromCharCodes(jpeg.sublist(6, 10)), 'JFIF');
      expect(_sof0(jpeg), <int>[7, 13, 3]);
    });

    test('is parsed by the repo JPEG info parser and processJpeg', () {
      final Uint8List jpeg = JpegEncoder().encode(gradient(40, 24), 40, 24);
      expect(getImageFileTypeByImageData(jpeg), 'JPEG');

      final JpegInfo? info =
          getJpegInfoFromBinary(uint8ArrayToBinaryString(jpeg));
      expect(info, isNotNull);
      expect(info!.width, 40);
      expect(info.height, 24);
      expect(info.numComponents, 3);
      expect(info.colorSpace, ColorSpaces.deviceRGB);

      final JpegProcessResult? result = processJpeg(data: jpeg, index: 1);
      expect(result, isNotNull);
      expect(result!.width, 40);
      expect(result.height, 24);
      expect(result.filter, DecodeMethod.dctDecode);
    });

    test('quality scales the quantization tables', () {
      final JpegEncoder encoder = JpegEncoder(50);
      expect(encoder.quality, 50);
      final Uint8List q50 = encoder.encode(gradient(8, 8), 8, 8);
      // DQT at offset 20: FF DB 00 84 | 00 <64 luma> 01 <64 chroma>.
      expect(q50.sublist(20, 25), <int>[0xff, 0xdb, 0x00, 0x84, 0x00]);
      expect(q50[25], 16); // Annex K luma DC at sf=100.
      expect(q50[25 + 64 + 1], 17); // Annex K chroma DC.

      final Uint8List q100 = encoder.encode(gradient(8, 8), 8, 8, quality: 100);
      expect(encoder.quality, 100);
      expect(q100.sublist(25, 25 + 64), List<int>.filled(64, 1));

      expect(JpegEncoder(0).quality, 50); // 0 → default
      expect(JpegEncoder(500).quality, 100); // clamped
      expect(JpegEncoder(-3).quality, 1); // clamped
    });

    test('lower quality yields smaller output for noisy data', () {
      final Random random = Random(7);
      const int w = 64;
      const int h = 64;
      final Uint8List noise = Uint8List.fromList(
          List<int>.generate(w * h * 4, (_) => random.nextInt(256)));
      final int small = JpegEncoder(10).encode(noise, w, h).length;
      final int large = JpegEncoder(100).encode(noise, w, h).length;
      expect(small, lessThan(large));
    });

    test('entropy data contains no unstuffed markers', () {
      final Random random = Random(3);
      const int w = 32;
      const int h = 32;
      final Uint8List noise = Uint8List.fromList(
          List<int>.generate(w * h * 4, (_) => random.nextInt(256)));
      final Uint8List jpeg = JpegEncoder(100).encode(noise, w, h);
      // Locate start of scan data (after SOS header of length 12).
      int sos = -1;
      for (int i = 0; i + 1 < jpeg.length; i++) {
        if (jpeg[i] == 0xff && jpeg[i + 1] == 0xda) {
          sos = i;
          break;
        }
      }
      expect(sos, greaterThan(0));
      for (int i = sos + 2 + 12; i < jpeg.length - 2; i++) {
        if (jpeg[i] == 0xff) {
          expect(jpeg[i + 1], 0x00, reason: 'offset $i');
        }
      }
    });

    test('rejects short pixel buffers', () {
      expect(
        () => JpegEncoder().encode(Uint8List(10), 4, 4),
        throwsArgumentError,
      );
    });

    test('encodes a decoded GIF frame (JS gif_support pipeline)', () {
      final GifReader reader = GifReader(_handCraftedGif());
      final Uint8List jpeg = JpegEncoder(100)
          .encode(reader.decodeFrameRGBA(0), reader.width, reader.height);
      expect(_sof0(jpeg), <int>[2, 2, 3]);
    });
  });
}
