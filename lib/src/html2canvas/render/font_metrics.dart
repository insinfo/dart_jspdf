/// Font metrics — port of the interface of html2canvas
/// `render/font-metrics.ts`.
///
/// The DOM measuring implementation lives in `../dom_html.dart` (web only);
/// [EstimatedFontMetrics] is a pure-Dart approximation used on the VM.
library;

/// Baseline and middle offsets (px from the top of the text box).
class FontMetric {
  /// Offset of the alphabetic baseline.
  final double baseline;

  /// Offset used for `line-through`.
  final double middle;

  /// Creates a metric.
  const FontMetric({required this.baseline, required this.middle});
}

/// Provides [FontMetric]s for a font family/size pair.
abstract class FontMetricsProvider {
  /// Metrics for [fontFamily] (CSS list) at [fontSize] (e.g. `16px`).
  FontMetric getMetrics(String fontFamily, String fontSize);
}

/// Parses a CSS font size (`16px`, `12pt`, `1em`) into px.
double parseCssFontSizePx(String fontSize) {
  final RegExpMatch? match =
      RegExp(r'^\s*(-?[\d.]+)\s*([a-z%]*)', caseSensitive: false)
          .firstMatch(fontSize);
  if (match == null) return 16;
  final double value = double.tryParse(match.group(1)!) ?? 16;
  switch (match.group(2)!.toLowerCase()) {
    case 'pt':
      return value * 96 / 72;
    case 'em':
    case 'rem':
      return value * 16;
    case '%':
      return value * 16 / 100;
    case 'in':
      return value * 96;
    case 'cm':
      return value * 96 / 2.54;
    case 'mm':
      return value * 96 / 25.4;
    case 'pc':
      return value * 16;
    default:
      return value;
  }
}

/// Estimates metrics from the font size (ascent ≈ 0.9em, which matches
/// Arial/Helvetica/Times closely enough for text placement).
class EstimatedFontMetrics implements FontMetricsProvider {
  /// Ascent ratio (baseline offset / font size).
  final double ascentRatio;

  /// Middle ratio (line-through offset / font size).
  final double middleRatio;

  final Map<String, FontMetric> _data = <String, FontMetric>{};

  /// Creates an estimator.
  EstimatedFontMetrics({this.ascentRatio = 0.9, this.middleRatio = 0.6});

  @override
  FontMetric getMetrics(String fontFamily, String fontSize) {
    return _data.putIfAbsent('$fontFamily $fontSize', () {
      final double size = parseCssFontSizePx(fontSize);
      return FontMetric(
          baseline: size * ascentRatio, middle: size * middleRatio);
    });
  }
}
