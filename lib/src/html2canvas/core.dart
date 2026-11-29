/// Core types of the html2canvas port: bounds, logger, resource cache,
/// render context and options.
///
/// Ports `core/context.ts`, `core/logger.ts`, the platform-independent part of
/// `core/cache-storage.ts` and `css/layout/bounds.ts`. Pure Dart.
library;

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

  /// Proxy URL for cross-origin images (not supported, kept for parity).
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
