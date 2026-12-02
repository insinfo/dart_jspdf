/// Dart port of [svg2pdf.js](https://github.com/yWorks/svg2pdf.js) v2.2.3
/// (MIT, © yWorks GmbH — see `THIRD_PARTY_NOTICES.md`).
///
/// Renders an SVG element as **vector** content onto the current page of a
/// [JsPdf] document, using jsPDF's "advanced" API exactly like svg2pdf.js
/// does (form XObjects for `<use>`/markers, shading patterns for gradients,
/// tiling patterns for `<pattern>`, ExtGStates for opacity, `W n` clipping).
///
/// Beyond svg2pdf.js this port also implements:
///
/// * SVG `<mask>` (luminance and `mask-type="alpha"`, `maskUnits`,
///   `maskContentUnits`) as PDF soft masks (`/SMask` in an ExtGState whose
///   `/G` is a transparency-group form XObject);
/// * correct group opacity: `opacity` on `<g>`, `<svg>`, `<use>` and
///   `<a>` composites the children in a transparency group first;
/// * a [SvgFilterRenderer] extension point for `filter="url(#id)"` with a
///   parsed [SvgFilterDefinition] model (default: render unfiltered, like
///   svg2pdf.js);
/// * gradient strokes, gradient `href` inheritance, `<switch>`, `orient` /
///   `markerUnits` on markers, absolute length units and percentages,
///   `dominant-baseline`, `clip-rule` and per-document unique resource keys
///   (so several SVGs with clashing ids can be drawn on one document);
/// * a per-character text layout: `x`/`y`/`dx`/`dy` lists, `rotate`,
///   `<textPath>`, `letter-spacing`/`word-spacing` and
///   `lengthAdjust="spacingAndGlyphs"`, gradient and pattern fills/strokes
///   on text (glyph clipping and `/Pattern` stroke colors), and exact
///   gradient stop opacities (luminosity soft masks).
///
/// ```dart
/// final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
/// await doc.svg('<svg width="100" height="100"><circle cx="50" cy="50" r="40"/></svg>',
///     const Svg2pdfOptions(x: 20, y: 20));
/// ```
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../fonts.dart';
import '../gstate.dart';
import '../jspdf.dart';
import '../libs/svg/svg_color.dart';
import '../libs/svg/svg_css.dart';
import '../libs/svg/svg_path.dart';
import '../libs/svg/svg_transform.dart';
import '../libs/svg/svg_xml.dart';
import '../libs/bmp_decoder.dart';
import '../libs/fast_png.dart';
import '../libs/jpeg_decoder.dart';
import '../libs/jpeg_encoder.dart';
import '../libs/omggif.dart';
import '../libs/raster/raster.dart' as raster;
import '../libs/ttffont.dart';
import '../libs/webp_decoder.dart';
import '../libs/zlib_codec.dart';
import '../matrix.dart';
import '../modules/addimage.dart'
    show ColorSpaces, PdfImage, getImageFileTypeByImageData, sHashCode;
import '../modules/fileloading.dart';
import '../modules/image_header.dart';
import '../modules/rgba_support.dart' show RgbaImageData, processRGBA;
import '../pattern.dart';
import '../pdf_document.dart';
import '../platform/web_codecs.dart';
import 'platform/svg_dom.dart';

part 'context.dart';
part 'fills.dart';
part 'filter_raster.dart';
part 'filter_renderer.dart';
part 'filters.dart';
part 'image_optimizer.dart';
part 'nodes_base.dart';
part 'nodes_container.dart';
part 'nodes_image.dart';
part 'nodes_paint.dart';
part 'nodes_shapes.dart';
part 'nodes_text.dart';
part 'path.dart';
part 'stylesheets.dart';
part 'text_layout.dart';
part 'transparency.dart';
part 'utils.dart';

/// Loads an external resource (style sheet or image) referenced by an SVG.
///
/// Returns the raw bytes, or `null` when the resource is unavailable (the
/// reference is then ignored, as in svg2pdf.js).
typedef Svg2pdfResourceLoader = Future<Uint8List?> Function(String url);

/// Synchronous variant of [Svg2pdfResourceLoader], used by [svg2pdfSync].
typedef Svg2pdfSyncResourceLoader = Uint8List? Function(String url);

/// Options for [svg2pdf] (mirrors svg2pdf.js `Svg2pdfOptions`).
class Svg2pdfOptions {
  /// Horizontal offset (document units) at which the SVG is rendered.
  /// Default `0`.
  final double? x;

  /// Vertical offset (document units) at which the SVG is rendered.
  /// Default `0`.
  final double? y;

  /// Desired width of the rendered SVG: the initial viewport of the
  /// outermost `<svg>` element (like the `width` of an `<img>`).
  final double? width;

  /// Desired height of the rendered SVG, see [width].
  final double? height;

  /// Whether external style sheets referenced by `<link rel="stylesheet">`
  /// elements or `<?xml-stylesheet?>` instructions are loaded. Default
  /// `false`. Sheets that cannot be loaded are ignored.
  final bool loadExternalStyleSheets;

  /// Loader for external resources (style sheets, `<image href="...">`)
  /// used by [svg2pdf]. Defaults to jsPDF's `fileloading` module
  /// (XMLHttpRequest on the Web, `allowFsRead`-restricted file reads on the
  /// VM). Dart-only extension.
  final Svg2pdfResourceLoader? loadResource;

  /// Loader used by [svg2pdfSync] (and `addSvg`). Defaults to the
  /// synchronous `fileloading` implementation. Dart-only extension.
  final Svg2pdfSyncResourceLoader? loadResourceSync;

  /// Renderer for elements with `filter="url(#id)"`. When `null` (default)
  /// [SvgFilterRenderer.defaultRenderer] or, if that is unset, the built-in
  /// [RasterSvgFilterRenderer] is used (svg2pdf.js ignores filters).
  /// Dart-only extension, see [SvgFilterRenderer].
  final SvgFilterRenderer? filterRenderer;

  /// Set to `false` to draw filtered elements unfiltered (svg2pdf.js
  /// behavior) unless an explicit [filterRenderer] is given. Default `true`.
  final bool renderFilters;

  /// Whether raster images (`<image>` with a PNG, JPEG, ... href) honor
  /// their `preserveAspectRatio` attribute (default `xMidYMid meet`), as
  /// browsers do. Default `true`. Set to `false` to stretch them over the
  /// whole `x/y/width/height` box (svg2pdf.js behavior). SVG images always
  /// honor it. Dart-only extension.
  final bool preserveImageAspectRatio;

  /// Maximum resolution, in pixels per inch of the page, of the raster
  /// images (`<image>` with a PNG, JPEG, ... href). An image with more
  /// pixels than needed to draw it at this resolution is downsampled
  /// (area average) and re-encoded: as JPEG ([imageQuality]) when opaque,
  /// as RGB + soft mask when it has transparency. Each image is processed
  /// once per document and the result is shared by every page. Default
  /// `null`: images are embedded as they are. 300 suits print, 150 screen.
  /// Dart-only extension.
  final double? maxImageResolution;

  /// JPEG quality (`0..1`) of the images re-encoded because of
  /// [maxImageResolution]. Default `0.92`. Dart-only extension.
  final double imageQuality;

  /// With [svg2pdf] (the asynchronous entry point) in a browser, use the
  /// browser codecs when available: `createImageBitmap` to decode and
  /// downsample, `OffscreenCanvas.convertToBlob` to encode JPEG and
  /// `CompressionStream` to deflate images of documents created with
  /// `compress: true`. The images are drawn first and their pixels computed
  /// after the drawing; the result does not depend on the codecs except for
  /// rounding in resampled pixels. Elsewhere (the Dart VM, [svg2pdfSync],
  /// missing APIs) the pure Dart codecs are used. Default `true`.
  /// Dart-only extension.
  final bool useBrowserCodecs;

  /// Resolution of rasterized filter results in pixels per PDF point
  /// (default 2.5, i.e. 180 dpi).
  final double filterResolution;

  /// Maximum number of pixels of one filter raster; larger filter regions
  /// are rendered at a lower resolution. Default 4 000 000.
  final int maxFilterPixels;

  /// Additional transformation (document units, y axis pointing down, as
  /// in jsPDF's advanced API) applied after the [x]/[y] offset, e.g. a
  /// rotation. Dart-only extension (used by `addSvgAsImage`).
  final PdfMatrix? transform;

  /// Creates options.
  const Svg2pdfOptions({
    this.x,
    this.y,
    this.width,
    this.height,
    this.loadExternalStyleSheets = false,
    this.loadResource,
    this.loadResourceSync,
    this.filterRenderer,
    this.transform,
    this.renderFilters = true,
    this.preserveImageAspectRatio = true,
    this.maxImageResolution,
    this.imageQuality = 0.92,
    this.useBrowserCodecs = true,
    this.filterResolution = 2.5,
    this.maxFilterPixels = 4000000,
  });

  /// Copy with some fields replaced.
  Svg2pdfOptions copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    bool? loadExternalStyleSheets,
    SvgFilterRenderer? filterRenderer,
    PdfMatrix? transform,
    bool? renderFilters,
    bool? preserveImageAspectRatio,
    double? maxImageResolution,
    double? imageQuality,
    bool? useBrowserCodecs,
  }) =>
      Svg2pdfOptions(
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        loadExternalStyleSheets:
            loadExternalStyleSheets ?? this.loadExternalStyleSheets,
        loadResource: loadResource,
        loadResourceSync: loadResourceSync,
        filterRenderer: filterRenderer ?? this.filterRenderer,
        transform: transform ?? this.transform,
        renderFilters: renderFilters ?? this.renderFilters,
        preserveImageAspectRatio:
            preserveImageAspectRatio ?? this.preserveImageAspectRatio,
        maxImageResolution: maxImageResolution ?? this.maxImageResolution,
        imageQuality: imageQuality ?? this.imageQuality,
        useBrowserCodecs: useBrowserCodecs ?? this.useBrowserCodecs,
        filterResolution: filterResolution,
        maxFilterPixels: maxFilterPixels,
      );
}

/// Renders [element] to the current page of [pdf] (svg2pdf.js `svg2pdf`).
///
/// [element] may be SVG markup (`String`), a parsed [SvgXmlDocument] or
/// [SvgXmlElement] (see `parseSvgXml`), or — on the Web only — a DOM
/// `Element` (it is serialized, inline `style` attributes included).
///
/// External style sheets ([Svg2pdfOptions.loadExternalStyleSheets]) and
/// external images are loaded asynchronously before drawing; the drawing
/// itself is synchronous. Throws [FormatException] when no `<svg>` element
/// is found and [ArgumentError] for unsupported [element] types.
Future<JsPdf> svg2pdf(Object element, JsPdf pdf,
    [Svg2pdfOptions? options]) async {
  final Svg2pdfOptions opts = options ?? const Svg2pdfOptions();
  final _SvgSource source = _SvgSource.resolve(element);
  final _ResourceStore resources = _ResourceStore();
  final Svg2pdfResourceLoader loader =
      opts.loadResource ?? _defaultAsyncLoader(pdf);

  final StyleSheets styleSheets = StyleSheets(
      source.root, opts.loadExternalStyleSheets,
      xmlStylesheetHrefs: source.xmlStylesheetHrefs);
  await styleSheets.load(loader);
  await resources.preload(source.root, loader);

  // Images optimized after the drawing, with the browser codecs (see
  // Svg2pdfOptions.useBrowserCodecs).
  final List<_PendingImage>? pending =
      opts.useBrowserCodecs && (webImageDecodeAvailable || webDeflateAvailable)
          ? <_PendingImage>[]
          : null;
  try {
    _render(pdf, source.root, opts, styleSheets, resources, pending);
  } finally {
    // also on failure: no reserved image may stay empty
    if (pending != null && pending.isNotEmpty) {
      await _finishPendingImages(pdf, pending, opts.imageQuality);
    }
  }
  return pdf;
}

/// Synchronous variant of [svg2pdf] (Dart-only).
///
/// External style sheets and images are loaded with
/// [Svg2pdfOptions.loadResourceSync] (default: synchronous `fileloading`,
/// i.e. `allowFsRead`-restricted files on the VM and synchronous XHR on the
/// Web); `data:` URLs always work. Resources that cannot be loaded
/// synchronously are skipped.
JsPdf svg2pdfSync(Object element, JsPdf pdf, [Svg2pdfOptions? options]) {
  final Svg2pdfOptions opts = options ?? const Svg2pdfOptions();
  final _SvgSource source = _SvgSource.resolve(element);
  final _ResourceStore resources = _ResourceStore()
    ..syncLoader = opts.loadResourceSync ?? _defaultSyncLoader(pdf);
  final StyleSheets styleSheets = StyleSheets(
      source.root, opts.loadExternalStyleSheets,
      xmlStylesheetHrefs: source.xmlStylesheetHrefs);
  styleSheets.loadSync(resources.syncLoader!);
  _render(pdf, source.root, opts, styleSheets, resources);
  return pdf;
}

/// svg2pdf.js `jsPDF.API.svg` — available on every [JsPdf].
extension JsPdfSvg2pdf on JsPdf {
  /// Renders [element] to the current page (see [svg2pdf]).
  Future<JsPdf> svg(Object element, [Svg2pdfOptions? options]) =>
      svg2pdf(element, this, options);

  /// Synchronous variant of [svg] (see [svg2pdfSync]).
  JsPdf svgSync(Object element, [Svg2pdfOptions? options]) =>
      svg2pdfSync(element, this, options);
}

/// Shared rendering entry point of [svg2pdf] and [svg2pdfSync] (port of the
/// body of svg2pdf.js `svg2pdf()`).
void _render(JsPdf pdf, SvgXmlElement element, Svg2pdfOptions options,
    StyleSheets styleSheets, _ResourceStore resources,
    [List<_PendingImage>? pendingImages]) {
  final double x = options.x ?? 0.0;
  final double y = options.y ?? 0.0;

  final Map<String, SvgNode> idMap = <String, SvgNode>{};
  final ReferencesHandler refsHandler = ReferencesHandler(idMap);

  final Viewport viewport = Viewport(pdf.getPageWidth(), pdf.getPageHeight());
  final Svg2pdfParameters parameters = Svg2pdfParameters(
    element: element,
    x: options.x,
    y: options.y,
    width: options.width,
    height: options.height,
    loadExternalStyleSheets: options.loadExternalStyleSheets,
  );
  final TextMeasure textMeasure = TextMeasure(pdf);
  final Svg2pdfEngine engine = Svg2pdfEngine._(pdf, resources, options)
    .._pendingImages = pendingImages;

  pdf.advancedAPI();
  pdf.saveGraphicsState();
  // set offsets
  PdfMatrix offset = PdfMatrix(1, 0, 0, 1, x, y);
  if (options.transform != null) {
    offset = pdf.matrixMult(offset, options.transform!);
  }
  pdf.setCurrentTransformationMatrix(offset);

  final Context context = Context(
    pdf,
    refsHandler: refsHandler,
    styleSheets: styleSheets,
    viewport: viewport,
    svg2pdfParameters: parameters,
    textMeasure: textMeasure,
    engine: engine,
    // CTM relative to the page's default space: the advanced-API base
    // change followed by the offset.
    streamTransform: pdf.matrixMult(
        offset,
        PdfMatrix(pdf.scaleFactor, 0, 0, -pdf.scaleFactor, 0,
            pdf.getPageHeight() * pdf.scaleFactor)),
  );

  // set default values that differ from pdf defaults
  pdf.setLineWidth(context.attributeState.strokeWidth);
  final RgbColor fill = (context.attributeState.fill! as ColorFill).color;
  pdf.setFillColor(fill.r, fill.g, fill.b);
  pdf.setFont(context.attributeState.fontFamily);
  // correct for a jsPDF-instance measurement unit that differs from `pt`
  pdf.setFontSize(context.attributeState.fontSize * pdf.scaleFactor);

  final SvgNode node = parse(element, idMap);
  try {
    node.render(context);
  } finally {
    pdf.restoreGraphicsState();
    pdf.compatAPI();
  }
}

/// Default asynchronous loader: jsPDF `fileloading`.
Svg2pdfResourceLoader _defaultAsyncLoader(JsPdf pdf) {
  return (String url) async {
    try {
      final String? data =
          await pdfLoadFileAsync(url, allowFsRead: allowFsReadOf(pdf));
      return data == null ? null : _binaryStringToBytes(data);
    } on Object {
      return null;
    }
  };
}

/// Default synchronous loader: jsPDF `fileloading` (sync mode).
Svg2pdfSyncResourceLoader _defaultSyncLoader(JsPdf pdf) {
  return (String url) {
    if (!fileLoadingSupportsSync) return null;
    try {
      final String? data =
          pdfLoadFile(url, sync: true, allowFsRead: allowFsReadOf(pdf));
      return data == null ? null : _binaryStringToBytes(data);
    } on Object {
      return null;
    }
  };
}

Uint8List _binaryStringToBytes(String data) {
  final Uint8List bytes = Uint8List(data.length);
  for (int i = 0; i < data.length; i++) {
    bytes[i] = data.codeUnitAt(i) & 0xFF;
  }
  return bytes;
}

/// Input normalization for [svg2pdf]: markup, parsed XML or DOM element.
class _SvgSource {
  final SvgXmlElement root;
  final List<String> xmlStylesheetHrefs;

  _SvgSource(this.root, this.xmlStylesheetHrefs);

  static _SvgSource resolve(Object element) {
    if (element is SvgXmlElement) {
      return _SvgSource(element, _stylesheetHrefs(element.ownerDocument));
    }
    if (element is SvgXmlDocument) {
      return _SvgSource(_findSvgRoot(element.root), _stylesheetHrefs(element));
    }
    if (element is String) {
      final SvgXmlDocument document = parseSvgXml(element);
      return _SvgSource(
          _findSvgRoot(document.root), _stylesheetHrefs(document));
    }
    final SvgDomSnapshot? snapshot = snapshotSvgDomElement(element);
    if (snapshot != null) {
      final SvgXmlDocument document = parseSvgXml(snapshot.markup);
      return _SvgSource(document.root, <String>[
        ..._stylesheetHrefs(document),
        ...snapshot.xmlStylesheetHrefs,
      ]);
    }
    throw ArgumentError.value(element, 'element',
        'Expected SVG markup, an SvgXmlElement/SvgXmlDocument or a DOM Element.');
  }

  static SvgXmlElement _findSvgRoot(SvgXmlElement root) {
    for (final SvgXmlElement e in root.descendantsAndSelf) {
      if (e.localName.toLowerCase() == 'svg') return e;
    }
    throw const FormatException('No <svg> element found.');
  }

  static List<String> _stylesheetHrefs(SvgXmlDocument? document) {
    if (document == null) return const <String>[];
    final List<String> hrefs = <String>[];
    for (final SvgXmlProcessingInstruction pi
        in document.processingInstructions) {
      if (pi.target != 'xml-stylesheet') continue;
      final RegExpMatch? m =
          RegExp(r'''href=["'](.*?)["']''').firstMatch(pi.data);
      if (m != null) hrefs.add(m.group(1)!);
    }
    return hrefs;
  }
}
