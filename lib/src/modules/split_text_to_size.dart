import '../fonts.dart';
import '../jspdf.dart';
import 'standard_fonts_metrics.dart';

final RegExp _newlinePattern = RegExp(r'\r?\n');
final RegExp _spacedNewlinePattern = RegExp(r'\s*\n');

/// Plugin de divisão de texto por tamanho.
///
/// Divide strings longas em um array de linhas que cabem
/// dentro de uma largura máxima especificada, usando as métricas reais da
/// fonte (14 fontes padrão com kerning ou fonte TrueType embarcada).
///
/// Portado de modules/split_text_to_size.js do jsPDF.

/// Extensão do JsPdf para divisão de texto.
extension JsPdfSplitText on JsPdf {
  /// Divide [text] (String ou lista de parágrafos) em linhas que cabem em
  /// [maxWidth] (em unidades do documento).
  ///
  /// Opções (como no jsPDF): [fontSize], [fontName]/[fontStyle] (fonte usada
  /// para medir; padrão: fonte ativa), [widths]/[kerning] (métricas
  /// customizadas), [textIndent] (recuo da primeira linha, unidades do
  /// documento) e [lineIndent] (recuo das linhas seguintes em caracteres;
  /// `-1` alinha com o fim da primeira palavra).
  List<String> splitTextToSize(
    dynamic text,
    double maxWidth, {
    double? fontSize,
    String? fontName,
    String? fontStyle,
    Map<dynamic, dynamic>? widths,
    Map<dynamic, dynamic>? kerning,
    double? textIndent,
    int? lineIndent,
  }) {
    final double fsize = fontSize ?? getFontSize();
    final PdfFont font = getFont(fontName, fontStyle);

    final _SplitOptions options = _SplitOptions(
      font: font,
      fontSize: getFontSize(),
      charSpace: getCharSpace(),
      widths: widths ??
          (font.metadata['ttf'] == null
              ? getFontWidths(font.postScriptName)
              : null),
      kerning: kerning ??
          (font.metadata['ttf'] == null
              ? getFontKerning(font.postScriptName)
              : null),
      textIndent: textIndent != null ? textIndent * scaleFactor / fsize : 0,
      lineIndent: lineIndent,
    );

    final List<String> paragraphs = text is List
        ? text.map((dynamic e) => e.toString()).toList()
        : text.toString().split(_newlinePattern);

    // Converte maxWidth para unidades de fonte (proporcionais ao tamanho)
    final double fontUnitMaxLen = (1.0 * scaleFactor * maxWidth) / fsize;

    final List<String> output = <String>[];
    for (final String paragraph in paragraphs) {
      output
          .addAll(_splitParagraphIntoLines(paragraph, fontUnitMaxLen, options));
    }
    return output;
  }

  List<double> _widthsOf(String text, _SplitOptions options) =>
      getCharWidthsArray(
        text,
        font: options.font,
        fontSize: options.fontSize,
        charSpace: options.charSpace,
        widths: options.widths,
        kerning: options.kerning,
      );

  double _sum(List<double> values) =>
      values.fold<double>(0, (double total, double v) => total + v);

  /// Divide um parágrafo em linhas baseado na largura máxima.
  List<String> _splitParagraphIntoLines(
    String text,
    double maxlen,
    _SplitOptions options,
  ) {
    List<String> line = <String>[];
    final List<List<String>> lines = <List<String>>[line];
    double lineLength = options.textIndent;
    double separatorLength = 0;
    double currentWordLength = 0;
    List<String> words = text.split(' ');
    final double spaceCharWidth = _widthsOf(' ', options)[0];

    int lineIndentChars;
    if (options.lineIndent == -1) {
      lineIndentChars = words[0].length + 2;
    } else {
      lineIndentChars = options.lineIndent ?? 0;
    }
    double lineIndent = 0;
    String pad = '';
    if (lineIndentChars > 0) {
      pad = ' ' * (lineIndentChars - 1);
      final List<String> wrds = <String>[];
      for (final String word in words) {
        final List<String> parts = word.split(_spacedNewlinePattern);
        if (parts.length > 1) {
          for (int idx = 0; idx < parts.length; idx++) {
            wrds.add(
                (idx > 0 && parts[idx].isNotEmpty ? '\n' : '') + parts[idx]);
          }
        } else {
          wrds.add(parts[0]);
        }
      }
      words = wrds;
      lineIndent = _sum(_widthsOf(pad, options));
    }

    for (int i = 0; i < words.length; i++) {
      bool force = false;
      String word = words[i];
      if (lineIndent > 0 && word.startsWith('\n')) {
        word = word.substring(1);
        force = true;
      }
      final List<double> widthsArray = _widthsOf(word, options);
      currentWordLength = _sum(widthsArray);

      // Tolerância evita quebras espúrias quando a largura disponível é
      // exatamente a largura medida do texto (arredondamento de ponto
      // flutuante nas conversões de unidade).
      if (lineLength + separatorLength + currentWordLength >
              maxlen + _epsilon ||
          force) {
        if (currentWordLength > maxlen + _epsilon) {
          // Palavra muito longa (ex: URL) — quebra forçada, sem hífen.
          final List<String> tmp = _splitLongWord(
            word,
            widthsArray,
            maxlen - (lineLength + separatorLength),
            maxlen,
          );
          line.add(tmp.removeAt(0));
          line = <String>[tmp.isNotEmpty ? tmp.removeLast() : ''];
          while (tmp.isNotEmpty) {
            lines.add(<String>[tmp.removeAt(0)]);
          }
          currentWordLength = _sum(
            widthsArray.sublist(word.length - line[0].length),
          );
        } else {
          line = <String>[word];
        }
        lines.add(line);
        lineLength = currentWordLength + lineIndent;
        separatorLength = spaceCharWidth;
      } else {
        line.add(word);
        lineLength += separatorLength + currentWordLength;
        separatorLength = spaceCharWidth;
      }
    }

    final List<String> result = <String>[];
    for (int idx = 0; idx < lines.length; idx++) {
      final String joined = lines[idx].join(' ');
      result.add(lineIndent > 0 && idx > 0 ? '$pad$joined' : joined);
    }
    return result;
  }

  /// Quebra uma palavra longa em pedaços.
  List<String> _splitLongWord(
    String word,
    List<double> widthsArray,
    double firstLineMaxLen,
    double maxLen,
  ) {
    final List<String> answer = <String>[];
    int i = 0;
    double workingLen = 0;
    while (i < word.length && workingLen + widthsArray[i] < firstLineMaxLen) {
      workingLen += widthsArray[i];
      i++;
    }
    answer.add(word.substring(0, i));

    int startOfLine = i;
    workingLen = 0;
    while (i < word.length) {
      if (workingLen + widthsArray[i] > maxLen) {
        answer.add(word.substring(startOfLine, i));
        workingLen = 0;
        startOfLine = i;
      }
      workingLen += widthsArray[i];
      i++;
    }
    if (startOfLine != i) {
      answer.add(word.substring(startOfLine, i));
    }
    return answer;
  }
}

const double _epsilon = 1e-9;

/// Opções internas de medição para [JsPdfSplitText.splitTextToSize].
class _SplitOptions {
  final PdfFont font;
  final double fontSize;
  final double charSpace;
  final Map<dynamic, dynamic>? widths;
  final Map<dynamic, dynamic>? kerning;
  final double textIndent;
  final int? lineIndent;

  const _SplitOptions({
    required this.font,
    required this.fontSize,
    required this.charSpace,
    required this.widths,
    required this.kerning,
    required this.textIndent,
    required this.lineIndent,
  });
}
