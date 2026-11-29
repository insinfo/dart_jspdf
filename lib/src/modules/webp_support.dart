import 'dart:typed_data';

import 'addimage.dart';
import 'rgba_support.dart';
import '../libs/webp_decoder.dart';

/// jsPDF WebP support module — Dart port.
///
/// Decodes WebP image bytes (lossy, lossless, with alpha, or the first frame
/// of an animation) into a [PdfImage] by extracting RGBA pixels with
/// [WebPDecoder] and converting them via [processRGBA].
///
/// Unlike the original JS module (which re-encodes the pixels to JPEG via
/// JPEGEncoder and then calls processJPEG), this Dart port embeds raw RGB
/// plus an optional alpha `/SMask`. This keeps transparency, avoids a second
/// lossy generation and does not require a JPEG encoder.
///
/// Ported from modules/webp_support.js of jsPDF.

/// Processes WebP image bytes and returns a [PdfImage] for PDF embedding.
///
/// [imageData] — raw `.webp` file bytes.
/// [index] — 1-based image index in the document.
/// [alias] — optional cache alias.
///
/// Throws a [FormatException] when [imageData] is not a valid WebP file.
PdfImage processWEBP(Uint8List imageData, int index, [String? alias]) {
  final WebPDecoder reader = WebPDecoder(imageData);
  final RgbaImageData rgba = RgbaImageData(
    data: reader.getData(),
    width: reader.width,
    height: reader.height,
  );
  return processRGBA(rgba, index, alias);
}
