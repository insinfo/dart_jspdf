part of 'svg2pdf.dart';

/// Decoded image data.
class _ImageResource {
  /// Raw bytes.
  final Uint8List data;

  /// Format: mime subtype for data URLs (`png`, `svg+xml`), file extension
  /// otherwise (svg2pdf.js semantics).
  final String format;

  _ImageResource(this.data, this.format);

  bool get isSvg => format.toLowerCase().startsWith('svg');
}

/// Cache of image resources referenced by `<image>` elements. Filled
/// asynchronously by [svg2pdf] before drawing, or on demand (data URLs and
/// [syncLoader]) by [svg2pdfSync].
class _ResourceStore {
  final Map<String, _ImageResource?> _images = <String, _ImageResource?>{};

  /// Loader used for cache misses during (synchronous) drawing.
  Svg2pdfSyncResourceLoader? syncLoader;

  /// Loads every image referenced below [root] (recursing into SVG images).
  Future<void> preload(SvgXmlElement root, Svg2pdfResourceLoader loader,
      [int depth = 0]) async {
    if (depth > 8) return;
    final List<Future<void>> pending = <Future<void>>[];
    final List<String> svgUrls = <String>[];
    for (final SvgXmlElement e in root.descendantsAndSelf) {
      if (!nodeIs(e, 'image')) continue;
      final String? url = _href(e, xlinkFirst: true);
      if (url == null || url.isEmpty || _images.containsKey(url)) continue;
      if (_isDataUrl(url)) {
        final _ImageResource? res = _decodeDataUrl(url);
        _images[url] = res;
        if (res != null && res.isSvg) svgUrls.add(url);
        continue;
      }
      _images[url] = null;
      pending.add(() async {
        Uint8List? bytes;
        try {
          bytes = await loader(url);
        } on Object {
          bytes = null;
        }
        if (bytes != null) {
          final _ImageResource res = _ImageResource(bytes, _extension(url));
          _images[url] = res;
          if (res.isSvg) svgUrls.add(url);
        }
      }());
    }
    await Future.wait(pending);
    for (final String url in svgUrls) {
      final SvgXmlElement? nested = _parseSvgImage(_images[url]!);
      if (nested != null) await preload(nested, loader, depth + 1);
    }
  }

  /// The image for [url] (`null` when unavailable).
  _ImageResource? get(String url) {
    if (_images.containsKey(url)) return _images[url];
    _ImageResource? res;
    if (_isDataUrl(url)) {
      res = _decodeDataUrl(url);
    } else if (syncLoader != null) {
      try {
        final Uint8List? bytes = syncLoader!(url);
        if (bytes != null) res = _ImageResource(bytes, _extension(url));
      } on Object {
        res = null;
      }
    }
    return _images[url] = res;
  }

  static bool _isDataUrl(String url) =>
      url.trimLeft().toLowerCase().startsWith('data:');

  static String _extension(String url) {
    final String path = url.split(RegExp(r'[?#]')).first;
    return path.substring(path.lastIndexOf('.') + 1);
  }

  /// Decodes a `data:` URL (svg2pdf.js `fetchImageData`). Non-image MIME
  /// types and malformed payloads yield `null`. Unlike svg2pdf.js'
  /// regular expression, parameters without a value (`;utf8`) are accepted.
  static _ImageResource? _decodeDataUrl(String imageUrl) {
    final RegExpMatch? match =
        RegExp(r'^\s*data:([^,]*),([\s\S]*)$', caseSensitive: false)
            .firstMatch(imageUrl);
    if (match == null) return null;
    final List<String> header = match.group(1)!.split(';');
    final String mimeType =
        header.first.contains('/') ? header.first.trim() : 'text/plain';
    final bool isBase64 =
        header.skip(1).any((String p) => p.trim().toLowerCase() == 'base64');
    final List<String> mimeTypeParts = mimeType.split('/');
    if (mimeTypeParts[0].toLowerCase() != 'image') return null;
    final String format = mimeTypeParts[1];
    final String body = match.group(2)!;
    try {
      if (isBase64) {
        String data = body.replaceAll(RegExp(r'\s'), '');
        if (data.contains('%')) data = Uri.decodeComponent(data);
        return _ImageResource(base64.decode(base64.normalize(data)), format);
      }
      final String decoded = Uri.decodeComponent(body);
      if (format.toLowerCase().startsWith('svg')) {
        return _ImageResource(Uint8List.fromList(utf8.encode(decoded)), format);
      }
      return _ImageResource(_binaryStringToBytes(decoded), format);
    } on Object {
      return null;
    }
  }
}

/// Parses the root `<svg>` of an SVG image, or `null`.
SvgXmlElement? _parseSvgImage(_ImageResource resource) {
  try {
    final SvgXmlDocument doc =
        parseSvgXml(utf8.decode(resource.data, allowMalformed: true));
    return doc.root;
  } on Object {
    return null;
  }
}

/// `<image>` (svg2pdf.js `ImageNode`): raster images through `addImage`,
/// SVG images rendered as nested vector content.
class ImageNode extends GraphicsNode {
  final String? _imageUrl;

  /// Creates the node.
  ImageNode(super.element, super.children)
      : _imageUrl = _href(element, xlinkFirst: true);

  @override
  void renderCore(Context context) {
    final String? imageUrl = _imageUrl;
    if (imageUrl == null || imageUrl.isEmpty) return;

    context.pdf.setCurrentTransformationMatrix(context.transform);
    final Viewport vp = context.viewport;
    String? a(String name) => getAttribute(element, context.styleSheets, name);
    final double width = _lengthOr0(a('width'), percentBase: vp.width);
    final double height = _lengthOr0(a('height'), percentBase: vp.height);
    final double x = _lengthOr0(a('x'), percentBase: vp.width);
    final double y = _lengthOr0(a('y'), percentBase: vp.height);

    if (!width.isFinite || width <= 0 || !height.isFinite || height <= 0) {
      return;
    }

    final _ImageResource? resource = context.engine.resources.get(imageUrl);
    if (resource == null) return;

    if (resource.isSvg) {
      final SvgXmlElement? svgElement = _parseSvgImage(resource);
      if (svgElement == null) return;

      // unless preserveAspectRatio starts with "defer", the
      // preserveAspectRatio attribute of the svg is ignored
      final String? preserveAspectRatio =
          element.attributes['preserveAspectRatio'];
      if (preserveAspectRatio == null ||
          !preserveAspectRatio.contains('defer') ||
          (svgElement.attributes['preserveAspectRatio'] ?? '').isEmpty) {
        svgElement.attributes['preserveAspectRatio'] =
            preserveAspectRatio ?? '';
      }
      svgElement.attributes['x'] = _jsNumberString(x);
      svgElement.attributes['y'] = _jsNumberString(y);
      svgElement.attributes['width'] = _jsNumberString(width);
      svgElement.attributes['height'] = _jsNumberString(height);

      final Map<String, SvgNode> idMap = <String, SvgNode>{};
      final SvgNode svgnode = parse(svgElement, idMap);
      // An SVG image is rendered in isolation: its own style sheets apply,
      // not the ones of the referencing document (svg2pdf.js reuses the
      // outer sheets).
      final StyleSheets sheets = StyleSheets(svgElement, false)
        ..loadSync((String _) => null);
      svgnode.render(context.fresh(
        refsHandler: ReferencesHandler(idMap),
        styleSheets: sheets,
        viewport: Viewport(width, height),
        streamTransform:
            context.pdf.matrixMult(context.transform, context.streamTransform),
      ));
      return;
    }

    try {
      _addRasterImage(context, resource.data, x, y, width, height);
    } on Object {
      // svg2pdf.js: console.warn(`Could not load image ...`)
    }
  }

  /// Draws a raster image honoring `preserveAspectRatio` (default
  /// `xMidYMid meet`), as browsers do. svg2pdf.js stretches the image over
  /// the whole `x/y/width/height` box regardless of the attribute, which
  /// distorts any image whose aspect ratio differs from the box; that is
  /// kept with [Svg2pdfOptions.preserveImageAspectRatio] `false`.
  void _addRasterImage(Context context, Uint8List data, double x, double y,
      double width, double height) {
    final JsPdf pdf = context.pdf;
    final List<String> par = (element.attributes['preserveAspectRatio'] ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty && p != 'defer')
        .toList();
    final String align = !context.engine.preserveImageAspectRatio
        ? 'none'
        : par.isNotEmpty
            ? par[0]
            : 'xMidYMid';
    final bool slice = par.length > 1 && par[1] == 'slice';

    double iw = 0, ih = 0;
    if (align != 'none' || _optimizesImages(context)) {
      // From the header only: getImageProperties would decode the whole
      // image (all pixels of a PNG with alpha) for every drawing of it,
      // before addImage finds it in its cache.
      ImageHeaderSize? size = readImageHeaderSize(data);
      if (size == null) {
        try {
          final props = pdf.getImageProperties(data);
          size = ImageHeaderSize(props.width, props.height);
        } on Object {
          // intrinsic size unknown: fall back to filling the box
        }
      }
      if (size != null) {
        iw = size.width.toDouble();
        ih = size.height.toDouble();
      }
    }
    // stretched over the box, or same aspect ratio as the box (or unknown):
    // nothing to fit or clip
    if (align == 'none' ||
        iw <= 0 ||
        ih <= 0 ||
        (iw * height - ih * width).abs() < 1e-9 * iw) {
      _drawRaster(context, data, x, y, width, height, iw, ih);
      return;
    }

    double scale = slice
        ? math.max(width / iw, height / ih)
        : math.min(width / iw, height / ih);
    final double w = iw * scale;
    final double h = ih * scale;
    double dx = x, dy = y;
    if (align.contains('xMid')) {
      dx += (width - w) / 2;
    } else if (align.contains('xMax')) {
      dx += width - w;
    }
    if (align.contains('YMid')) {
      dy += (height - h) / 2;
    } else if (align.contains('YMax')) {
      dy += height - h;
    }

    if (!slice) {
      _drawRaster(context, data, dx, dy, w, h, iw, ih);
      return;
    }
    pdf.saveGraphicsState();
    pdf.rect(x, y, width, height).clip().discardPath();
    _drawRaster(context, data, dx, dy, w, h, iw, ih);
    pdf.restoreGraphicsState();
  }

  /// Whether images may be replaced by optimized ones (see
  /// `image_optimizer.dart`).
  static bool _optimizesImages(Context context) =>
      context.engine.maxImageResolution != null ||
      context.engine._pendingImages != null;

  /// `addImage` of [data] ([iw] x [ih] pixels, `0` when unknown) at
  /// [x], [y], [w] x [h], or of its optimized replacement.
  static void _drawRaster(Context context, Uint8List data, double x, double y,
      double w, double h, double iw, double ih) {
    final String? alias = iw > 0 && ih > 0 && _optimizesImages(context)
        ? _optimizedImageAlias(context, data, iw.round(), ih.round(), w, h)
        : null;
    if (alias == null) {
      context.pdf.addImage(data, x, y, w, h);
    } else {
      context.pdf.addImage(data, x, y, w, h, alias);
    }
  }

  @override
  List<double> getBoundingBoxCore(Context context) =>
      defaultBoundingBox(element, context);

  @override
  PdfMatrix computeNodeTransformCore(Context context) => context.pdf.unitMatrix;

  @override
  bool isVisible(bool parentVisible, Context context) =>
      svgNodeIsVisible(this, parentVisible, context);
}
