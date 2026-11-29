// Port of jsPDF-AutoTable v5.0.9 `src/autoTableText.ts`
// (MIT, Simon Bengtsson).

import '../../jspdf.dart';
import 'config.dart';

/// Alignment options of [autoTableDrawText] (`TextStyles`).
class AutoTableTextStyles {
  /// `'top'`, `'middle'` or `'bottom'`.
  final String? valign;

  /// `'left'`, `'center'`, `'right'` or `'justify'`.
  final String? halign;

  /// Maximum width for justified text (default 100).
  final double? maxWidth;

  /// BiDi options passed to `JsPdf.text`.
  final AutoTableTextOptions? textOptions;

  /// Creates text styles.
  const AutoTableTextStyles({
    this.valign,
    this.halign,
    this.maxWidth,
    this.textOptions,
  });

  /// Builds text styles from an [AutoTableTextStyles], a JS-like map or
  /// `null`.
  static AutoTableTextStyles from(Object? value) {
    if (value is AutoTableTextStyles) return value;
    if (value is Map) {
      final Object? maxWidth = value['maxWidth'];
      final Object? textOptions = value['textOptions'];
      return AutoTableTextStyles(
        valign: value['valign'] as String?,
        halign: value['halign'] as String?,
        maxWidth: maxWidth is num ? maxWidth.toDouble() : null,
        textOptions:
            textOptions != null ? AutoTableTextOptions.from(textOptions) : null,
      );
    }
    return const AutoTableTextStyles();
  }
}

const double _physicalLineHeight = 1.15;

void _text(
  JsPdf doc,
  Object text,
  double x,
  double y,
  AutoTableTextOptions? options, {
  double? maxWidth,
  String? align,
}) {
  doc.text(
    text,
    x,
    y,
    maxWidth: maxWidth,
    align: align,
    isInputVisual: options?.isInputVisual,
    isOutputVisual: options?.isOutputVisual,
    isInputRtl: options?.isInputRtl,
    isOutputRtl: options?.isOutputRtl,
    isSymmetricSwapping: options?.isSymmetricSwapping,
  );
}

/// Draws [text] (a `String` or `List<String>`) with the top of the first
/// line at [y] and horizontal/vertical alignment support (`autoTableText`).
JsPdf autoTableDrawText(
  JsPdf doc,
  Object text,
  double x,
  double y, [
  Object? styles,
]) {
  final AutoTableTextStyles s = AutoTableTextStyles.from(styles);

  final double k = doc.scaleFactor;
  final double fontSize = doc.getFontSize() / k;
  final double lineHeightFactor = doc.getLineHeightFactor();
  final double lineHeight = fontSize * lineHeightFactor;

  List<String>? splitText;
  int lineCount = 1;
  if (s.valign == 'middle' ||
      s.valign == 'bottom' ||
      s.halign == 'center' ||
      s.halign == 'right') {
    splitText = text is String
        ? text.split(RegExp(r'\r\n|\r|\n'))
        : (text as List).map((dynamic e) => e.toString()).toList();
    lineCount = splitText.isEmpty ? 1 : splitText.length;
  }

  // Align the top
  double ty = y + fontSize * (2 - _physicalLineHeight);

  if (s.valign == 'middle') {
    ty -= (lineCount / 2) * lineHeight;
  } else if (s.valign == 'bottom') {
    ty -= lineCount * lineHeight;
  }

  double tx = x;
  if (s.halign == 'center' || s.halign == 'right') {
    double alignSize = fontSize;
    if (s.halign == 'center') alignSize *= 0.5;

    if (splitText != null && lineCount >= 1) {
      for (final String line in splitText) {
        _text(doc, line, tx - doc.getStringUnitWidth(line) * alignSize, ty,
            s.textOptions);
        ty += lineHeight;
      }
      return doc;
    }
    tx -= doc.getStringUnitWidth(text.toString()) * alignSize;
  }

  if (s.halign == 'justify') {
    _text(doc, text, tx, ty, s.textOptions,
        maxWidth: s.maxWidth != null && s.maxWidth != 0 ? s.maxWidth : 100,
        align: 'justify');
  } else {
    _text(doc, text, tx, ty, s.textOptions);
  }
  return doc;
}
