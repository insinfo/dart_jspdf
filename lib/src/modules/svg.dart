/// jsPDF SVG plugin — Dart port.
///
/// The JavaScript plugin (`modules/svg.js`) rasterizes the SVG with the
/// external `canvg` library into a JPEG and calls `addImage`. This port draws
/// the SVG as **vector** content with the svg2pdf engine
/// (`lib/src/svg2pdf/`), keeping `addSvgAsImage`'s contract: the SVG is fit
/// into the box `(x, y, w, h)` and can be rotated like an image.
///
/// ```dart
/// final JsPdf doc = JsPdf();
/// doc.addSvgAsImage('<svg viewBox="0 0 10 10"><circle cx="5" cy="5" r="4"/></svg>',
///     10, 10, 50, 50);
/// ```
library;

import 'dart:math' as math;

import '../jspdf.dart';
import '../libs/svg/svg_transform.dart';
import '../libs/svg/svg_xml.dart';
import '../matrix.dart';
import '../svg2pdf/svg2pdf.dart';

/// SVG support for [JsPdf] (port of jsPDF's `svg` plugin).
extension JsPdfSvg on JsPdf {
  /// Draws [svg] (SVG markup) into the box `(x, y, w, h)` given in document
  /// units, top-left origin — same signature as jsPDF's `addSvgAsImage`.
  ///
  /// Unlike jsPDF (which rasterizes through canvg into a JPEG with a white
  /// background), the SVG is rendered as vector content by the svg2pdf
  /// engine. The `viewBox` (or the intrinsic `width`/`height`) is mapped
  /// into the box honoring `preserveAspectRatio`, and content is clipped to
  /// the box. [rotation] (degrees, counter-clockwise) rotates around the
  /// box's bottom-left corner like `addImage`.
  ///
  /// [alias] and [compression] only affect raster output in jsPDF and are
  /// accepted for API compatibility (ignored here).
  ///
  /// Throws [ArgumentError] for non-finite coordinates/measurements and
  /// [FormatException] when [svg] contains no `<svg>` element.
  JsPdf addSvgAsImage(
    String svg,
    double x,
    double y,
    double w,
    double h, {
    String? alias,
    String? compression,
    double rotation = 0,
  }) {
    if (x.isNaN || y.isNaN || !x.isFinite || !y.isFinite) {
      throw ArgumentError('Invalid coordinates passed to jsPDF.addSvgAsImage');
    }
    if (w.isNaN || h.isNaN || !w.isFinite || !h.isFinite) {
      throw ArgumentError(
          'Invalid measurements (width and/or height) passed to jsPDF.addSvgAsImage');
    }
    return addSvg(svg, x, y, width: w, height: h, rotation: rotation);
  }

  /// Draws [svg] as vector content at `(x, y)` (document units).
  ///
  /// When [width] and/or [height] are omitted (or `<= 0`) they are derived
  /// from the SVG intrinsic size (1 CSS px = 0.75 pt) and aspect ratio.
  /// External resources are loaded synchronously (see [svg2pdfSync]);
  /// [options] can provide loaders, a filter renderer, etc. (its position
  /// and size fields are ignored).
  JsPdf addSvg(
    String svg,
    double x,
    double y, {
    double? width,
    double? height,
    double rotation = 0,
    Svg2pdfOptions? options,
  }) {
    final SvgXmlDocument document = parseSvgXml(svg);
    SvgXmlElement? root;
    for (final SvgXmlElement e in document.root.descendantsAndSelf) {
      if (e.localName.toLowerCase() == 'svg') {
        root = e;
        break;
      }
    }
    if (root == null) {
      throw const FormatException('SVG markup contains no <svg> element.');
    }

    final double k = scaleFactor;
    const double pxToPt = 0.75;
    final List<double>? viewBox = _validViewBox(root.attributes['viewBox']);
    final double? intrinsicW = _intrinsicLength(root.attributes['width']);
    final double? intrinsicH = _intrinsicLength(root.attributes['height']);
    final double? aspect = viewBox != null
        ? viewBox[2] / viewBox[3]
        : (intrinsicW != null && intrinsicH != null && intrinsicH > 0)
            ? intrinsicW / intrinsicH
            : null;

    double? w = (width != null && width > 0) ? width : null;
    double? h = (height != null && height > 0) ? height : null;
    if (w == null && h == null) {
      final double pxW = intrinsicW ??
          (intrinsicH != null && aspect != null
              ? intrinsicH * aspect
              : (viewBox?[2] ?? 300));
      final double pxH = intrinsicH ?? (aspect != null ? pxW / aspect : 150);
      w = pxW * pxToPt / k;
      h = pxH * pxToPt / k;
    } else if (w == null) {
      w = aspect != null ? h! * aspect : h;
    } else {
      h ??= aspect != null ? w / aspect : w;
    }

    // Fit the drawing into the box: without a viewBox, the intrinsic size
    // becomes the viewBox (as canvg's `ignoreDimensions` does).
    if (viewBox == null && intrinsicW != null && intrinsicH != null) {
      root.attributes['viewBox'] = '0 0 $intrinsicW $intrinsicH';
    }

    PdfMatrix? transform;
    if (rotation != 0) {
      final double rad = rotation * math.pi / 180;
      // Snap values like cos(90°) = 6e-17 to exact zeros.
      double snap(double v) => v.abs() < 1e-12 ? 0 : v;
      final double c = snap(math.cos(rad));
      final double s = snap(math.sin(rad));
      final double cx = x;
      final double cy = y + h!;
      transform = matrixMult(
          matrixMult(PdfMatrix(1, 0, 0, 1, -cx, -cy), PdfMatrix(c, -s, s, c)),
          PdfMatrix(1, 0, 0, 1, cx, cy));
    }

    final Svg2pdfOptions base = options ?? const Svg2pdfOptions();
    svg2pdfSync(
      root,
      this,
      Svg2pdfOptions(
        x: x,
        y: y,
        width: w,
        height: h,
        loadExternalStyleSheets: base.loadExternalStyleSheets,
        loadResource: base.loadResource,
        loadResourceSync: base.loadResourceSync,
        filterRenderer: base.filterRenderer,
        renderFilters: base.renderFilters,
        preserveImageAspectRatio: base.preserveImageAspectRatio,
        maxImageResolution: base.maxImageResolution,
        imageQuality: base.imageQuality,
        useBrowserCodecs: base.useBrowserCodecs,
        filterResolution: base.filterResolution,
        maxFilterPixels: base.maxFilterPixels,
        transform: transform,
      ),
    );
    return this;
  }
}

List<double>? _validViewBox(String? value) {
  if (value == null) return null;
  final List<double> v = parseSvgNumberList(value);
  if (v.length < 4 || v[2] <= 0 || v[3] <= 0) return null;
  return v;
}

/// Intrinsic length in CSS px, `null` for missing, relative or invalid
/// values.
double? _intrinsicLength(String? value) {
  if (value == null) return null;
  final RegExpMatch? m = RegExp(
          r'^\s*([+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)\s*(px|pt|pc|mm|cm|in)?\s*$',
          caseSensitive: false)
      .firstMatch(value);
  if (m == null) return null;
  final double v = double.parse(m.group(1)!.replaceFirst(RegExp(r'\.$'), ''));
  if (!(v > 0)) return null;
  switch (m.group(2)?.toLowerCase()) {
    case 'pt':
      return v * 96 / 72;
    case 'pc':
      return v * 16;
    case 'mm':
      return v * 96 / 25.4;
    case 'cm':
      return v * 96 / 2.54;
    case 'in':
      return v * 96;
    default:
      return v;
  }
}
