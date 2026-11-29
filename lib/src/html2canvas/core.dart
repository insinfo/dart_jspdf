/// Core types of the html2canvas port: bounds, logger, resource cache,
/// render context and options.
///
/// Ports `core/context.ts`, `core/logger.ts`, the platform-independent part of
/// `core/cache-storage.ts` and `css/layout/bounds.ts`. Pure Dart.
library;

import 'dart:async';
import 'dart:math' as math;

/// Axis-aligned rectangle in CSS pixels (port of `Bounds`).
class Bounds {
  /// Left coordinate.
  final double left;

  /// Top coordinate.
  final double top;

  /// Width.
  final double width;

  /// Height.
  final double height;

  /// Creates bounds.
  const Bounds(this.left, this.top, this.width, this.height);

  /// Empty bounds at the origin.
  static const Bounds empty = Bounds(0, 0, 0, 0);

  /// Returns new bounds offset/grown by the given deltas.
  Bounds add(double x, double y, double w, double h) =>
      Bounds(left + x, top + y, width + w, height + h);

  /// Bounds of a client rect, offset by the window scroll ([windowBounds]).
  static Bounds fromClientRect(Bounds windowBounds, double left, double top,
          double width, double height) =>
      Bounds(left + windowBounds.left, top + windowBounds.top, width, height);

  @override
  bool operator ==(Object other) =>
      other is Bounds &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() => 'Bounds($left, $top, $width, $height)';
}

/// Logging sink signature.
typedef Html2CanvasLogSink = void Function(String level, String message);

/// Minimal logger (port of `Logger`). Messages are only emitted when
/// [enabled] is `true`, except errors which are always forwarded to [sink]
/// when one is set.
class Html2CanvasLogger {
  /// Instance id (e.g. `#1`).
  final String id;

  /// Whether debug/info/warn messages are emitted.
  final bool enabled;

  /// Optional sink. Defaults to [print] when [enabled].
  final Html2CanvasLogSink? sink;

  final DateTime _start = DateTime.now();

  /// Creates a logger.
  Html2CanvasLogger({required this.id, required this.enabled, this.sink});

  /// Milliseconds since the logger was created.
  int getTime() => DateTime.now().difference(_start).inMilliseconds;

  void _emit(String level, String message, {bool force = false}) {
    if (!enabled && !(force && sink != null)) return;
    final String line = '$id ${getTime()}ms $message';
    final Html2CanvasLogSink? target = sink;
    if (target != null) {
      target(level, line);
    } else {
      // ignore: avoid_print
      print('[html2canvas:$level] $line');
    }
  }

  /// Debug message.
  void debug(String message) => _emit('debug', message);

  /// Info message.
  void info(String message) => _emit('info', message);

  /// Warning message.
  void warn(String message) => _emit('warn', message);

  /// Error message.
  void error(String message) => _emit('error', message, force: true);
}

/// An image resource that can be passed to `Context2D.drawImage`.
class Html2CanvasImage {
  /// Platform image object (`ImageElement`, `CanvasElement`, `ImageData`,
  /// encoded bytes, ...). Passed unchanged to `drawImage`.
  final Object source;

  /// Intrinsic width in CSS pixels.
  final double width;

  /// Intrinsic height in CSS pixels.
  final double height;

  /// Creates an image resource.
  const Html2CanvasImage(this.source, this.width, this.height);
}

/// Resource cache used by the renderer to resolve image URLs (port of the
/// `Cache` interface of `cache-storage.ts`).
abstract class Html2CanvasResourceCache {
  /// Registers [src] for preloading.
  void addImage(String src);

  /// Resolves [src] to an image, or `null` if it cannot be loaded.
  Future<Html2CanvasImage?> match(String src);
}

/// Cache backed by a map of pre-resolved images; useful on the VM/tests.
class MapResourceCache implements Html2CanvasResourceCache {
  /// Known images by URL.
  final Map<String, Html2CanvasImage> images;

  /// URLs requested through [addImage].
  final List<String> requested = <String>[];

  /// Creates a map-backed cache.
  MapResourceCache([Map<String, Html2CanvasImage>? images])
      : images = images ?? <String, Html2CanvasImage>{};

  @override
  void addImage(String src) => requested.add(src);

  @override
  Future<Html2CanvasImage?> match(String src) =>
      Future<Html2CanvasImage?>.value(images[src]);
}

/// Options shared by the resource loader (port of `ResourceOptions`).
class Html2CanvasResourceOptions {
  /// Allow cross-origin images to taint the canvas.
  final bool allowTaint;

  /// Image load timeout in ms (0 = none).
  final int imageTimeout;

  /// Proxy URL for cross-origin images (used by [Html2CanvasCache]).
  final String? proxy;

  /// Load cross-origin images with CORS.
  final bool useCORS;

  /// Creates resource options.
  const Html2CanvasResourceOptions({
    this.allowTaint = false,
    this.imageTimeout = 15000,
    this.proxy,
    this.useCORS = false,
  });
}

/// Browser feature flags read by [Html2CanvasCache] (port of the matching
/// entries of `FEATURES` in `core/features.ts`).
///
/// Upstream detects them lazily in the browser; this port assumes a modern
/// browser (all `true`). Platforms and tests may override them.
abstract final class Html2CanvasFeatures {
  /// `FEATURES.SUPPORT_SVG_DRAWING`.
  static bool supportSvgDrawing = true;

  /// `FEATURES.SUPPORT_CORS_IMAGES`.
  static bool supportCorsImages = true;

  /// `FEATURES.SUPPORT_CORS_XHR`.
  static bool supportCorsXhr = true;

  /// `FEATURES.SUPPORT_RESPONSE_TYPE` (proxy responses as `blob`).
  static bool supportResponseType = true;
}

/// Origin of the current window, for same-origin checks (port of
/// `CacheStorage` of `cache-storage.ts`).
abstract final class CacheStorage {
  static Uri? _base;
  static String _origin = 'about:blank';

  /// `protocol + hostname + port` of [url] resolved against the window
  /// location (`about:blank` before [setContext]).
  static String getOrigin(String url) {
    final Uri? base = _base;
    if (base == null) {
      return 'about:blank';
    }
    try {
      final Uri uri = base.resolve(url);
      return '${uri.scheme}:${uri.host}${uri.hasPort ? uri.port : ''}';
    } on FormatException {
      return url;
    }
  }

  /// Whether [src] has the origin of the window.
  static bool isSameOrigin(String src) => getOrigin(src) == _origin;

  /// Sets the window whose origin is used (upstream takes the `Window`;
  /// this port takes its `location.href`).
  static void setContext(String locationHref) {
    _base = Uri.parse(locationHref);
    _origin = getOrigin(locationHref);
  }
}

/// Loads an image (port of `new Image()`, `img.crossOrigin = crossOrigin`
/// and `img.src = src` in `Cache.loadImage`). Completes on `onload` and
/// fails on `onerror`. [crossOrigin] is `'anonymous'` or `null`.
typedef Html2CanvasImageLoader = Future<Html2CanvasImage> Function(
    String src, String? crossOrigin);

/// Fetches [url] through the proxy (port of the `XMLHttpRequest` of
/// `Cache.proxy`) and completes with the image source (the text response,
/// or a data URL when [responseType] is `blob`). [timeout] is the request
/// timeout in ms (0 = none).
typedef Html2CanvasProxyLoader = Future<String> Function(
    String url, String responseType, int timeout);

final RegExp _inlineSvg = RegExp(r'^data:image/svg\+xml', caseSensitive: false);
final RegExp _inlineBase64 =
    RegExp(r'^data:image/.*;base64,', caseSensitive: false);
final RegExp _inlineImg = RegExp(r'^data:image/.*', caseSensitive: false);

bool _isRenderable(String src) =>
    Html2CanvasFeatures.supportSvgDrawing || !_isSvg(src);
bool _isInlineImage(String src) => _inlineImg.hasMatch(src);
bool _isInlineBase64Image(String src) => _inlineBase64.hasMatch(src);
bool _isBlobImage(String src) => src.startsWith('blob');
bool _isSvg(String src) =>
    src.substring(math.max(0, src.length - 3)).toLowerCase() == 'svg' ||
    _inlineSvg.hasMatch(src);

/// Image cache (port of `Cache` of `cache-storage.ts`). The platform part
/// (creating images, proxy requests) is delegated to [loadImage] and
/// [proxyLoader].
class Html2CanvasCache implements Html2CanvasResourceCache {
  /// Loader options.
  final Html2CanvasResourceOptions options;

  /// Logger.
  final Html2CanvasLogger? logger;

  /// Creates platform images.
  final Html2CanvasImageLoader loadImage;

  /// Proxy requests (`null` = no proxy support on this platform).
  final Html2CanvasProxyLoader? proxyLoader;

  final Map<String, Future<Html2CanvasImage?>> _cache =
      <String, Future<Html2CanvasImage?>>{};

  /// Creates a cache.
  Html2CanvasCache(
    this.options, {
    required this.loadImage,
    this.proxyLoader,
    this.logger,
  });

  @override
  Future<void> addImage(String src) {
    final Future<void> result = Future<void>.value();
    if (has(src)) {
      return result;
    }

    if (_isBlobImage(src) || _isRenderable(src)) {
      final Future<Html2CanvasImage?> image = _cache[src] = _loadImage(src);
      // prevent unhandled rejection
      image.then<void>((_) {}, onError: (Object _) {});
      return result;
    }

    return result;
  }

  /// The pending load of [src], or `null` when it was not added (upstream
  /// returns `undefined`). Fails when the image could not be loaded.
  @override
  Future<Html2CanvasImage?> match(String src) =>
      _cache[src] ?? Future<Html2CanvasImage?>.value();

  Future<Html2CanvasImage?> _loadImage(String key) async {
    final bool isSameOrigin = CacheStorage.isSameOrigin(key);
    final bool useCORS = !_isInlineImage(key) &&
        options.useCORS &&
        Html2CanvasFeatures.supportCorsImages &&
        !isSameOrigin;
    final bool useProxy = !_isInlineImage(key) &&
        !isSameOrigin &&
        !_isBlobImage(key) &&
        options.proxy != null &&
        Html2CanvasFeatures.supportCorsXhr &&
        !useCORS;
    if (!isSameOrigin &&
        !options.allowTaint &&
        !_isInlineImage(key) &&
        !_isBlobImage(key) &&
        !useProxy &&
        !useCORS) {
      return null;
    }

    String src = key;
    if (useProxy) {
      src = await _proxy(src);
    }

    logger?.debug('Added image ${key.substring(0, math.min(256, key.length))}');

    //ios safari 10.3 taints canvas with data urls unless crossOrigin is set to anonymous
    final Future<Html2CanvasImage> image = loadImage(
        src, _isInlineBase64Image(src) || useCORS ? 'anonymous' : null);
    if (options.imageTimeout > 0) {
      final Duration timeout = Duration(milliseconds: options.imageTimeout);
      return image.timeout(timeout,
          onTimeout: () => throw TimeoutException(
              'Timed out (${options.imageTimeout}ms) loading image', timeout));
    }
    return image;
  }

  /// Whether [key] was added.
  bool has(String key) => _cache.containsKey(key);

  /// Added keys.
  Future<List<String>> keys() =>
      Future<List<String>>.value(_cache.keys.toList());

  Future<String> _proxy(String src) {
    final String? proxy = options.proxy;

    if (proxy == null || proxy.isEmpty) {
      throw StateError('No proxy defined');
    }
    final Html2CanvasProxyLoader? loader = proxyLoader;
    if (loader == null) {
      throw UnsupportedError('Proxy requests are not supported');
    }

    final String responseType =
        Html2CanvasFeatures.supportResponseType ? 'blob' : 'text';
    final String queryString = proxy.contains('?') ? '&' : '?';
    return loader(
        '$proxy${queryString}url=${Uri.encodeComponent(src)}'
        '&responseType=$responseType',
        responseType,
        options.imageTimeout);
  }
}

/// Render context (port of `Context`): logger, cache and window bounds.
class Html2CanvasContext {
  static int _instanceCount = 1;

  /// Logger.
  final Html2CanvasLogger logger;

  /// Resource cache.
  final Html2CanvasResourceCache cache;

  /// Window bounds (scroll offset + viewport size).
  Bounds windowBounds;

  /// Creates a context.
  Html2CanvasContext({
    required this.cache,
    this.windowBounds = Bounds.empty,
    bool logging = false,
    Html2CanvasLogSink? logSink,
  }) : logger = Html2CanvasLogger(
            id: '#${_instanceCount++}', enabled: logging, sink: logSink);
}

/// Options of the `html2canvas()` entry point (port of `Options`).
///
/// [ignoreElements] and [onclone] receive DOM objects (`Element`,
/// `Document`) typed as [Object] so that this file stays platform-neutral.
class Html2CanvasOptions {
  /// Allow cross-origin images to taint the canvas.
  final bool allowTaint;

  /// Image load timeout in ms.
  final int imageTimeout;

  /// Proxy URL (unsupported; cross-origin images need CORS).
  final String? proxy;

  /// Use CORS to load cross-origin images.
  final bool useCORS;

  /// Enable debug logging.
  final bool logging;

  /// Background color painted before the element; `null` = transparent.
  final String? backgroundColor;

  /// Whether [backgroundColor] was explicitly given (when `false` the
  /// default `#ffffff`/document background rule applies).
  final bool hasBackgroundColor;

  /// Device scale; `null` = `window.devicePixelRatio`.
  final double? scale;

  /// Crop x offset.
  final double? x;

  /// Crop y offset.
  final double? y;

  /// Output width (CSS px); `null` = element width.
  final double? width;

  /// Output height (CSS px); `null` = element height.
  final double? height;

  /// Virtual window width used for layout of the clone.
  final double? windowWidth;

  /// Virtual window height.
  final double? windowHeight;

  /// Horizontal scroll.
  final double? scrollX;

  /// Vertical scroll.
  final double? scrollY;

  /// Predicate to skip elements while cloning.
  final bool Function(Object element)? ignoreElements;

  /// Callback invoked with `(document, clonedElement)` after cloning.
  final void Function(Object document, Object element)? onclone;

  /// Remove the cloned container after rendering.
  final bool removeContainer;

  /// Not supported by this port (always uses the canvas renderer).
  final bool foreignObjectRendering;

  /// Legacy `onrendered(canvas)` callback used by jsPDF's worker.
  final void Function(Object? canvas)? onrendered;

  /// Optional sink for log messages.
  final Html2CanvasLogSink? logSink;

  /// Creates options.
  const Html2CanvasOptions({
    this.allowTaint = false,
    this.imageTimeout = 15000,
    this.proxy,
    this.useCORS = false,
    this.logging = false,
    this.backgroundColor = '#ffffff',
    this.hasBackgroundColor = false,
    this.scale,
    this.x,
    this.y,
    this.width,
    this.height,
    this.windowWidth,
    this.windowHeight,
    this.scrollX,
    this.scrollY,
    this.ignoreElements,
    this.onclone,
    this.removeContainer = true,
    this.foreignObjectRendering = false,
    this.onrendered,
    this.logSink,
  });

  /// Returns a copy with the given fields replaced.
  Html2CanvasOptions copyWith({
    bool? allowTaint,
    int? imageTimeout,
    String? proxy,
    bool? useCORS,
    bool? logging,
    String? backgroundColor,
    bool clearBackgroundColor = false,
    double? scale,
    double? x,
    double? y,
    double? width,
    double? height,
    double? windowWidth,
    double? windowHeight,
    double? scrollX,
    double? scrollY,
    bool? removeContainer,
  }) {
    return Html2CanvasOptions(
      allowTaint: allowTaint ?? this.allowTaint,
      imageTimeout: imageTimeout ?? this.imageTimeout,
      proxy: proxy ?? this.proxy,
      useCORS: useCORS ?? this.useCORS,
      logging: logging ?? this.logging,
      backgroundColor: clearBackgroundColor
          ? null
          : (backgroundColor ?? this.backgroundColor),
      hasBackgroundColor:
          clearBackgroundColor || backgroundColor != null || hasBackgroundColor,
      scale: scale ?? this.scale,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      windowWidth: windowWidth ?? this.windowWidth,
      windowHeight: windowHeight ?? this.windowHeight,
      scrollX: scrollX ?? this.scrollX,
      scrollY: scrollY ?? this.scrollY,
      ignoreElements: ignoreElements,
      onclone: onclone,
      removeContainer: removeContainer ?? this.removeContainer,
      foreignObjectRendering: foreignObjectRendering,
      onrendered: onrendered,
      logSink: logSink,
    );
  }
}

/// Bitwise "contains" helper (port of `core/bitwise.ts`).
bool containsFlag(int bit, int value) => (bit & value) != 0;
