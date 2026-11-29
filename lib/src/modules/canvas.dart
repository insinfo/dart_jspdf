import 'context2d.dart';

/// jsPDF Canvas wrapper module — Dart port.
///
/// Provides a [PdfCanvas] class that mimics the HTML5 Canvas API surface
/// used by jsPDF's `canvas.js` plugin, allowing code written against the
/// browser canvas interface to target a PDF document instead.
///
/// Usage:
/// ```dart
/// final pdf = JsPdf();
/// final canvas = pdf.canvas;
/// final ctx = canvas.getContext('2d');   // returns pdf.context2d
/// ctx.fillText('Hello', 10, 20);
/// ```
///
/// Ported from modules/canvas.js of jsPDF.
class PdfCanvas {
  /// Back-reference to the owning PDF document.
  ///
  /// Must be set by [JsPdf] immediately after construction.
  late Context2D _context2d;

  int _width = 150;
  int _height = 300;
  List<dynamic> _childNodes = [];

  /// Style of the canvas (mirrors the HTML canvas `style` property).
  Map<String, dynamic> style = {};

  /// Whether [value] is a valid canvas size (jsPDF: a non-negative integer).
  static bool _isValidSize(num? value) =>
      value != null &&
      !value.isNaN &&
      value.isFinite &&
      value == value.truncate() &&
      value >= 0;

  /// Width of the canvas in CSS pixels.
  ///
  /// As in jsPDF, `null`, NaN, non-integer and negative values reset it to
  /// the default of 150; with [Context2D.pageWrapXEnabled] the context's
  /// `pageWrapX` becomes `width + 1`.
  int get width => _width;
  set width(num? value) {
    _width = _isValidSize(value) ? value!.toInt() : 150;
    if (_context2d.pageWrapXEnabled) {
      _context2d.pageWrapX = (_width + 1).toDouble();
    }
  }

  /// Height of the canvas in CSS pixels.
  ///
  /// As in jsPDF, `null`, NaN, non-integer and negative values reset it to
  /// the default of 300; with [Context2D.pageWrapYEnabled] the context's
  /// `pageWrapY` becomes `height + 1`.
  int get height => _height;
  set height(num? value) {
    _height = _isValidSize(value) ? value!.toInt() : 300;
    if (_context2d.pageWrapYEnabled) {
      _context2d.pageWrapY = (_height + 1).toDouble();
    }
  }

  /// Child nodes (mirrors the HTML canvas `childNodes` property).
  List<dynamic> get childNodes => _childNodes;
  set childNodes(List<dynamic> value) => _childNodes = value;

  /// Returns the drawing context for the given [contextType] (default
  /// `'2d'`).
  ///
  /// Only `'2d'` is supported; all other values return `null`.
  ///
  /// [contextAttributes] keys that match properties on [Context2D] are
  /// applied to the context before returning it.
  Context2D? getContext([
    String? contextType,
    Map<String, dynamic>? contextAttributes,
  ]) {
    // JavaScript `contextType || "2d"`.
    final String type =
        contextType == null || contextType.isEmpty ? '2d' : contextType;
    if (type != '2d') return null;

    if (contextAttributes != null) {
      for (final entry in contextAttributes.entries) {
        _context2d.applyAttribute(entry.key, entry.value);
      }
    }

    return _context2d;
  }

  /// Not supported — always throws [UnsupportedError].
  String toDataURL([String type = 'image/png', dynamic encoderOptions]) {
    throw UnsupportedError('toDataURL is not implemented.');
  }

  /// Internal: called by [JsPdf] to wire up the context after construction.
  void attachContext(Context2D ctx) {
    _context2d = ctx;
  }
}
