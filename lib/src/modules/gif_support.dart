import 'dart:typed_data';

import 'addimage.dart';
import 'rgba_support.dart';
import '../libs/omggif.dart';

/// jsPDF GIF support module — Dart port.
///
/// Decodes the first frame of a GIF 87a/89a image into RGBA pixels with
/// [GifReader] and converts them into a [PdfImage] via [processRGBA].
///
/// Unlike the original JS module (which re-encodes the frame to JPEG at
/// quality 100 via JPEGEncoder and then calls processJPEG), this Dart port
/// embeds lossless raw RGB data and keeps GIF transparency as an alpha
/// `/SMask` — the same pipeline used by the BMP module. Pixels not covered
/// by the first frame, and transparent pixels, end up fully transparent.
///
/// Ported from modules/gif_support.js of jsPDF.

/// Processes GIF 89a image bytes and returns a [PdfImage] for PDF embedding.
///
/// Only the first frame is used (animated GIFs are flattened to frame 0).
///
/// [imageData] — raw GIF file bytes.
/// [index] — 1-based image index in the document.
/// [alias] — optional cache alias.
PdfImage processGIF89A(Uint8List imageData, int index, [String? alias]) {
  final GifReader reader = GifReader(imageData);
  if (reader.numFrames() == 0) {
    throw const FormatException('GIF image contains no frames.');
  }

  final Uint8List pixels = reader.decodeFrameRGBA(0);

  final RgbaImageData rgba = RgbaImageData(
    data: pixels,
    width: reader.width,
    height: reader.height,
  );

  final PdfImage result = processRGBA(rgba, index, alias);
  return result;
}

/// Processes GIF 87a image bytes; identical to [processGIF89A] (the decoder
/// handles both versions).
PdfImage processGIF87A(Uint8List imageData, int index, [String? alias]) {
  return processGIF89A(imageData, index, alias);
}
