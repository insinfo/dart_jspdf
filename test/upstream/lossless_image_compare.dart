// Comparison for the BMP, GIF and WebP specs.
//
// jsPDF re-encodes BMP/GIF/WebP pixels as a quality-100 JPEG (DCTDecode) and
// drops the alpha channel. The Dart port intentionally embeds the decoded
// pixels losslessly (DeviceRGB, plus an alpha /SMask when needed), so the
// reference PDFs can't match byte for byte. Instead this checks that:
// - the page content streams are identical (position, size, image names);
// - every image has the reference's width and height;
// - the opaque pixels match the decoded reference JPEG within the JPEG
//   quality-100 error.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'inflate_compare.dart';

class _PdfImageObject {
  _PdfImageObject(this.dict, this.data);
  final String dict;
  final Uint8List data;

  int _int(String key) =>
      int.parse(RegExp('/$key (\\d+)').firstMatch(dict)!.group(1)!);
  int get width => _int('Width');
  int get height => _int('Height');
  int? get sMask {
    final RegExpMatch? m = RegExp(r'/SMask (\d+) 0 R').firstMatch(dict);
    return m == null ? null : int.parse(m.group(1)!);
  }

  /// Decoded samples (FlateDecode + PNG predictor undone).
  Uint8List get samples {
    Uint8List bytes = data;
    if (dict.contains('/FlateDecode')) {
      bytes = zlibDecode(bytes);
      if (RegExp(r'/Predictor 1[0-5]').hasMatch(dict)) {
        bytes = unpredict(dict, bytes);
      }
    }
    return bytes;
  }
}

/// Objects of [pdf] by number: dictionary text and stream bytes.
Map<int, _PdfImageObject> _objects(String pdf) {
  final Map<int, _PdfImageObject> out = <int, _PdfImageObject>{};
  final RegExp objRe = RegExp(r'(?:^|\n)(\d+) 0 obj\n');
  for (final RegExpMatch m in objRe.allMatches(pdf)) {
    final int start = m.end;
    final int end = pdf.indexOf('endobj', start);
    final String body = pdf.substring(start, end);
    final int s = body.indexOf('stream\n');
    if (s < 0) {
      out[int.parse(m.group(1)!)] = _PdfImageObject(body, Uint8List(0));
      continue;
    }
    final String dict = body.substring(0, s);
    final int length =
        int.parse(RegExp(r'/Length (\d+)').firstMatch(dict)!.group(1)!);
    final String data = body.substring(s + 7, s + 7 + length);
    out[int.parse(m.group(1)!)] = _PdfImageObject(dict,
        Uint8List.fromList(data.codeUnits.map((int c) => c & 0xff).toList()));
  }
  return out;
}

List<String> _contentStreams(String pdf, Map<int, _PdfImageObject> objects) {
  return RegExp(r'/Contents (\d+) 0 R')
      .allMatches(pdf)
      .map((RegExpMatch m) =>
          String.fromCharCodes(objects[int.parse(m.group(1)!)]!.data))
      .toList();
}

/// Compares [actual] with the reference [expectedFile] as described in the
/// library comment. [maxError] bounds the per-channel difference of opaque
/// pixels and [maxMeanError] the mean difference.
void compareLosslessImagePdf(String actual, String expectedFile,
    {int maxError = 24, double maxMeanError = 1.5}) {
  final String expected = loadBinaryResource('reference/$expectedFile');
  final Map<int, _PdfImageObject> a = _objects(actual);
  final Map<int, _PdfImageObject> e = _objects(expected);

  expect(_contentStreams(actual, a), _contentStreams(expected, e),
      reason: 'page content of reference/$expectedFile');

  final List<_PdfImageObject> refImages = e.values
      .where((_PdfImageObject o) => o.dict.contains('/DCTDecode'))
      .toList();
  final List<_PdfImageObject> images = a.values
      .where((_PdfImageObject o) =>
          o.dict.contains('/Subtype /Image') &&
          o.dict.contains('/ColorSpace /DeviceRGB'))
      .toList();
  expect(images.length, refImages.length, reason: 'number of images');

  for (int i = 0; i < images.length; i++) {
    final _PdfImageObject img = images[i];
    final _PdfImageObject ref = refImages[i];
    expect(img.width, ref.width, reason: 'image $i width');
    expect(img.height, ref.height, reason: 'image $i height');
    expect(img.dict, isNot(contains('/DCTDecode')),
        reason: 'the Dart port embeds the pixels losslessly');

    final Uint8List rgb = img.samples;
    final Uint8List refRgba = JpegDecoder(ref.data).getRgba();
    final Uint8List? alpha = img.sMask == null ? null : a[img.sMask]!.samples;
    int maxDiff = 0;
    int sum = 0;
    int count = 0;
    for (int p = 0; p < img.width * img.height; p++) {
      if (alpha != null && alpha[p] < 255) continue; // jsPDF drops alpha
      for (int c = 0; c < 3; c++) {
        final int d = (rgb[p * 3 + c] - refRgba[p * 4 + c]).abs();
        if (d > maxDiff) maxDiff = d;
        sum += d;
        count++;
      }
    }
    expect(maxDiff, lessThanOrEqualTo(maxError),
        reason: 'image $i max channel error');
    expect(count == 0 ? 0 : sum / count, lessThanOrEqualTo(maxMeanError),
        reason: 'image $i mean channel error');
  }
}
