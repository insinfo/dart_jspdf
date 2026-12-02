import 'dart:typed_data';

/// Pixels decoded by the browser: non-premultiplied RGBA, row by row.
class WebDecodedImage {
  /// `width * height * 4` bytes.
  final Uint8List rgba;

  /// Width in pixels.
  final int width;

  /// Height in pixels.
  final int height;

  /// Creates the image.
  const WebDecodedImage(this.rgba, this.width, this.height);
}

/// Whether `CompressionStream('deflate')` is available.
bool get webDeflateAvailable => false;

/// Whether images can be decoded (and resized) by the browser.
bool get webImageDecodeAvailable => false;

/// Whether the WebCodecs `ImageDecoder` is available.
bool get webImageDecoderAvailable => false;

/// Whether `OffscreenCanvas.convertToBlob` can encode JPEG.
bool get webJpegEncodeAvailable => false;

/// zlib (RFC 1950) compression of [data], the PDF `FlateDecode` format.
Future<Uint8List?> webDeflate(Uint8List data) async => null;

/// Decodes the encoded image [bytes], resized to [width] x [height] when
/// given. [useImageDecoder] selects the WebCodecs `ImageDecoder` instead of
/// `createImageBitmap`.
Future<WebDecodedImage?> webDecodeImage(
  Uint8List bytes, {
  String? mimeType,
  int? width,
  int? height,
  bool useImageDecoder = false,
}) async =>
    null;

/// Encodes non-premultiplied RGBA pixels as a baseline JPEG ([quality] in
/// `0..1`).
Future<Uint8List?> webEncodeJpeg(
        Uint8List rgba, int width, int height, double quality) async =>
    null;
