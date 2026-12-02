/// Optional browser codecs (Compression Streams, `createImageBitmap`,
/// `OffscreenCanvas`, WebCodecs `ImageDecoder`) used to speed up image work
/// on the Web. Every function returns `null` when the API is missing (the
/// Dart VM, older browsers, workers without `OffscreenCanvas`) or fails, and
/// the caller then uses the pure Dart implementation.
library;

export 'web_codecs_stub.dart'
    if (dart.library.js_interop) 'web_codecs_web.dart';
