import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'web_codecs_stub.dart' show WebDecodedImage;

export 'web_codecs_stub.dart' show WebDecodedImage;

// Minimal bindings (no package:web dependency).

@JS('CompressionStream')
extension type _CompressionStream._(JSObject _) implements JSObject {
  external factory _CompressionStream(String format);
  external JSObject get readable;
  external JSObject get writable;
}

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSAny> parts, [JSObject options]);
  external _ReadableStream stream();
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _ReadableStream._(JSObject _) implements JSObject {
  external _ReadableStream pipeThrough(JSObject transform);
}

@JS('Response')
extension type _Response._(JSObject _) implements JSObject {
  external factory _Response(JSObject body);
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

@JS('createImageBitmap')
external JSPromise<_ImageBitmap> _createImageBitmap(JSObject image,
    [JSObject options]);

extension type _ImageBitmap._(JSObject _) implements JSObject {
  external int get width;
  external int get height;
  external void close();
}

@JS('OffscreenCanvas')
extension type _OffscreenCanvas._(JSObject _) implements JSObject {
  external factory _OffscreenCanvas(int width, int height);
  external _Context2D? getContext(String contextId, [JSObject options]);
  external JSPromise<_Blob> convertToBlob([JSObject options]);
}

extension type _Context2D._(JSObject _) implements JSObject {
  external void drawImage(JSObject image, num dx, num dy,
      [num dWidth, num dHeight]);
  external _ImageData getImageData(int sx, int sy, int sw, int sh);
  external void putImageData(_ImageData data, int dx, int dy);
  external set imageSmoothingEnabled(bool value);
  external set imageSmoothingQuality(String value);
}

@JS('ImageData')
extension type _ImageData._(JSObject _) implements JSObject {
  external factory _ImageData(JSUint8ClampedArray data, int width,
      [int height]);
  external JSUint8ClampedArray get data;
}

@JS('ImageDecoder')
extension type _ImageDecoder._(JSObject _) implements JSObject {
  external factory _ImageDecoder(JSObject init);
  external JSPromise<_ImageDecodeResult> decode();
  external void close();
}

extension type _ImageDecodeResult._(JSObject _) implements JSObject {
  external _VideoFrame get image;
}

extension type _VideoFrame._(JSObject _) implements JSObject {
  external int get displayWidth;
  external int get displayHeight;
  external void close();
}

bool _has(String name) => globalContext.has(name);

/// Whether `CompressionStream('deflate')` is available.
bool get webDeflateAvailable => _has('CompressionStream');

/// Whether images can be decoded (and resized) by the browser.
bool get webImageDecodeAvailable =>
    _has('createImageBitmap') && _has('OffscreenCanvas');

/// Whether the WebCodecs `ImageDecoder` is available.
bool get webImageDecoderAvailable =>
    _has('ImageDecoder') && _has('OffscreenCanvas');

/// Whether `OffscreenCanvas.convertToBlob` can encode JPEG.
bool get webJpegEncodeAvailable => _has('OffscreenCanvas');

/// zlib (RFC 1950) compression of [data], the PDF `FlateDecode` format.
Future<Uint8List?> webDeflate(Uint8List data) async {
  if (!webDeflateAvailable) return null;
  try {
    final _CompressionStream compressor = _CompressionStream('deflate');
    final JSObject pair = JSObject()
      ..['readable'] = compressor.readable
      ..['writable'] = compressor.writable;
    final _ReadableStream out =
        _Blob(<JSAny>[data.toJS].toJS).stream().pipeThrough(pair);
    final JSArrayBuffer buffer = await _Response(out).arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  } on Object {
    return null;
  }
}

/// Decodes the encoded image [bytes], resized to [width] x [height] when
/// given. [useImageDecoder] selects the WebCodecs `ImageDecoder` instead of
/// `createImageBitmap`.
Future<WebDecodedImage?> webDecodeImage(
  Uint8List bytes, {
  String? mimeType,
  int? width,
  int? height,
  bool useImageDecoder = false,
}) async {
  try {
    if (useImageDecoder) {
      if (!webImageDecoderAvailable || mimeType == null) return null;
      return await _decodeWithImageDecoder(bytes, mimeType, width, height);
    }
    if (!webImageDecodeAvailable) return null;
    final JSObject options = JSObject()
      ..['premultiplyAlpha'] = 'none'.toJS
      ..['colorSpaceConversion'] = 'none'.toJS
      ..['imageOrientation'] = 'none'.toJS;
    if (width != null && height != null) {
      options
        ..['resizeWidth'] = width.toJS
        ..['resizeHeight'] = height.toJS
        ..['resizeQuality'] = 'high'.toJS;
    }
    final _Blob blob = mimeType == null
        ? _Blob(<JSAny>[bytes.toJS].toJS)
        : _Blob(<JSAny>[bytes.toJS].toJS, JSObject()..['type'] = mimeType.toJS);
    final _ImageBitmap bitmap = await _createImageBitmap(blob, options).toDart;
    try {
      return _readPixels(bitmap, bitmap.width, bitmap.height, null, null);
    } finally {
      bitmap.close();
    }
  } on Object {
    return null;
  }
}

Future<WebDecodedImage?> _decodeWithImageDecoder(
    Uint8List bytes, String mimeType, int? width, int? height) async {
  final _ImageDecoder decoder = _ImageDecoder(JSObject()
    ..['data'] = bytes.toJS
    ..['type'] = mimeType.toJS
    ..['premultiplyAlpha'] = 'none'.toJS
    ..['colorSpaceConversion'] = 'none'.toJS);
  try {
    final _VideoFrame frame = (await decoder.decode().toDart).image;
    try {
      return _readPixels(
          frame, frame.displayWidth, frame.displayHeight, width, height);
    } finally {
      frame.close();
    }
  } finally {
    decoder.close();
  }
}

/// Draws [image] (`iw` x `ih`) on an `OffscreenCanvas` of [width] x [height]
/// (default: the image size) and reads the pixels back.
WebDecodedImage? _readPixels(
    JSObject image, int iw, int ih, int? width, int? height) {
  final int w = width ?? iw;
  final int h = height ?? ih;
  if (w <= 0 || h <= 0) return null;
  final _OffscreenCanvas canvas = _OffscreenCanvas(w, h);
  final _Context2D? ctx =
      canvas.getContext('2d', JSObject()..['willReadFrequently'] = true.toJS);
  if (ctx == null) return null;
  if (w != iw || h != ih) {
    ctx
      ..imageSmoothingEnabled = true
      ..imageSmoothingQuality = 'high';
    ctx.drawImage(image, 0, 0, w, h);
  } else {
    ctx.drawImage(image, 0, 0);
  }
  final Uint8ClampedList data = ctx.getImageData(0, 0, w, h).data.toDart;
  return WebDecodedImage(
      Uint8List.view(data.buffer, data.offsetInBytes, data.lengthInBytes),
      w,
      h);
}

/// Encodes non-premultiplied RGBA pixels as a baseline JPEG ([quality] in
/// `0..1`).
Future<Uint8List?> webEncodeJpeg(
    Uint8List rgba, int width, int height, double quality) async {
  if (!webJpegEncodeAvailable) return null;
  try {
    final _OffscreenCanvas canvas = _OffscreenCanvas(width, height);
    final _Context2D? ctx = canvas.getContext('2d');
    if (ctx == null) return null;
    final Uint8ClampedList clamped = Uint8ClampedList.view(
        rgba.buffer, rgba.offsetInBytes, width * height * 4);
    ctx.putImageData(_ImageData(clamped.toJS, width, height), 0, 0);
    final _Blob blob = await canvas
        .convertToBlob(JSObject()
          ..['type'] = 'image/jpeg'.toJS
          ..['quality'] = quality.toJS)
        .toDart;
    return (await blob.arrayBuffer().toDart).toDart.asUint8List();
  } on Object {
    return null;
  }
}
