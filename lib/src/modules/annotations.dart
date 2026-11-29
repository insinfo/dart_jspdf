import 'dart:math' as math;

import '../jspdf.dart';
import '../pdf_document.dart';
import '../utils.dart';
import 'split_text_to_size.dart';

/// Plugin de anotações PDF.
///
/// Suporta:
/// - Links para URLs
/// - Links para páginas internas (destinos `XYZ`, `Fit`, `FitH`, `FitV`)
/// - Anotações de texto (nota + popup)
/// - Anotações FreeText
///
/// As anotações são gravadas no contexto da página como entradas com uma
/// função `'pdf'` avaliada durante a montagem do documento, quando os números
/// de objeto das páginas já são conhecidos.
///
/// Portado de modules/annotations.js do jsPDF.

/// Tipo de anotação.
enum AnnotationType { link, text, freetext, reference }

/// Opções para criação de links.
class LinkOptions {
  /// URL de destino (para links externos).
  final String? url;

  /// Número da página de destino (para links internos).
  final int? pageNumber;

  /// Posição vertical no destino (unidades do documento, a partir do topo).
  final double? top;

  /// Posição horizontal no destino (unidades do documento).
  final double? left;

  /// Fator de magnificação: 'XYZ', 'Fit', 'FitH', 'FitV'.
  final String magFactor;

  /// Zoom (para XYZ). 0 mantém o zoom atual.
  final double zoom;

  /// Nome de destino nomeado (reservado; não suportado pelo jsPDF).
  final String? name;

  /// Largura máxima usada por `textWithLink` para quebrar o texto.
  final double? maxWidth;

  /// Alinhamento usado por `textWithLink` (`left`, `center`, `right`).
  final String? align;

  const LinkOptions({
    this.url,
    this.pageNumber,
    this.top,
    this.left,
    this.magFactor = 'XYZ',
    this.zoom = 0,
    this.name,
    this.maxWidth,
    this.align,
  });
}

/// Limites de uma anotação na página (unidades do documento, origem no
/// canto superior esquerdo).
class AnnotationBounds {
  final double x;
  final double y;
  final double w;
  final double h;

  const AnnotationBounds({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });
}

/// Uma anotação PDF (argumento de `createAnnotation`).
class PdfAnnotation {
  final AnnotationType type;
  final AnnotationBounds? bounds;
  final LinkOptions? options;

  /// Conteúdo textual (anotações `text`/`freetext`).
  final String? contents;

  /// Título (anotações `text`; padrão `Note`).
  final String? title;

  /// Cor do texto em hexadecimal sem `#` (anotações `freetext`).
  final String? color;

  /// Abre o popup inicialmente (anotações `text`).
  final bool open;

  /// Limites finais já convertidos para coordenadas PDF.
  Map<String, String>? finalBounds;

  PdfAnnotation({
    required this.type,
    this.bounds,
    this.options,
    this.contents,
    this.title,
    this.color,
    this.open = false,
    this.finalBounds,
  });
}

/// Extensão do JsPdf para suporte a anotações.
extension JsPdfAnnotations on JsPdf {
  /// Cria um link na página atual.
  ///
  /// [x], [y], [w], [h] definem a área clicável (unidades do documento).
  /// [options] define o destino do link (URL ou página interna).
  JsPdf link(double x, double y, double w, double h, LinkOptions options) {
    final Map<String, String> finalBounds = <String, String>{
      'x': getHorizontalCoordinateString(x),
      'y': getVerticalCoordinateString(y),
      'w': getHorizontalCoordinateString(x + w),
      'h': getVerticalCoordinateString(y + h),
    };
    final PageContext page = getCurrentPageInfo().pageContext;
    page.annotations.add(<String, dynamic>{
      'type': 'link',
      'options': options,
      'finalBounds': finalBounds,
      'pdf': () => _linkToPdf(page, finalBounds, options),
    });
    return this;
  }

  /// Escreve [text] e cria um link com a área ocupada pelo texto.
  ///
  /// Retorna a largura total do texto (unidades do documento), como o
  /// `textWithLink` do jsPDF.
  double textWithLink(
    String text,
    double x,
    double y,
    LinkOptions options,
  ) {
    final double totalLineWidth = getTextWidth(text);
    final double lineHeight = getLineHeight() / scaleFactor;
    double linkHeight;
    double linkWidth;
    if (options.maxWidth != null) {
      linkWidth = options.maxWidth!;
      final int numOfLines = splitTextToSize(text, linkWidth).length;
      linkHeight = (lineHeight * numOfLines).ceilToDouble();
    } else {
      linkWidth = totalLineWidth;
      linkHeight = lineHeight;
    }

    this.text(text, x, y, align: options.align, maxWidth: options.maxWidth);

    double linkY = y + lineHeight * 0.2;
    double linkX = x;
    if (options.align == 'center') {
      linkX = x - totalLineWidth / 2;
    } else if (options.align == 'right') {
      linkX = x - totalLineWidth;
    }
    linkY -= lineHeight;
    link(linkX, linkY, linkWidth, linkHeight, options);
    return totalLineWidth;
  }

  /// Cria uma anotação (`createAnnotation` do jsPDF).
  ///
  /// - `link`: equivale a [link] com [PdfAnnotation.bounds] e
  ///   [PdfAnnotation.options];
  /// - `text`: nota com popup ([PdfAnnotation.contents], `title`, `open`);
  /// - `freetext`: texto livre ([PdfAnnotation.contents], `color`).
  JsPdf createAnnotation(PdfAnnotation annotation) {
    final AnnotationBounds? bounds = annotation.bounds;
    switch (annotation.type) {
      case AnnotationType.link:
        if (bounds == null || annotation.options == null) {
          throw ArgumentError('Link annotations require bounds and options.');
        }
        return link(
            bounds.x, bounds.y, bounds.w, bounds.h, annotation.options!);
      case AnnotationType.text:
      case AnnotationType.freetext:
        if (bounds == null) {
          throw ArgumentError('Annotations require bounds.');
        }
        final PageContext page = getCurrentPageInfo().pageContext;
        final int pageNumber = getCurrentPageInfo().pageNumber;
        final Map<String, String> rect = _annotationRect(
          bounds,
          annotation.type == AnnotationType.text,
          pageNumber,
        );
        final Map<String, String> popupRect = _annotationRect(
          AnnotationBounds(
            x: bounds.x + 30,
            y: bounds.y,
            w: bounds.w,
            h: bounds.h,
          ),
          true,
          pageNumber,
        );
        page.annotations.add(<String, dynamic>{
          'type': annotation.type == AnnotationType.text ? 'text' : 'freetext',
          'annotation': annotation,
          'pdf': annotation.type == AnnotationType.text
              ? () => _textAnnotationToPdf(page, annotation, rect, popupRect)
              : () => _freeTextAnnotationToPdf(page, annotation, rect),
        });
        return this;
      case AnnotationType.reference:
        throw ArgumentError(
          'Reference annotations are added by AcroForm through '
          'PageContext.annotations.',
        );
    }
  }

  Map<String, String> _annotationRect(
    AnnotationBounds bounds,
    bool topFirst,
    int pageNumber,
  ) {
    final double pageHeight = getPageHeight(pageNumber) * scaleFactor;
    String vertical(double value) => hpf(pageHeight - value * scaleFactor);
    final String x1 = hpf(bounds.x * scaleFactor);
    final String x2 = hpf((bounds.x + bounds.w) * scaleFactor);
    // annotations.js usa [x, y+h, x+w, y] para Text/Popup e
    // [x, y, x+w, y+h] para FreeText.
    return topFirst
        ? <String, String>{
            'x1': x1,
            'y1': vertical(bounds.y + bounds.h),
            'x2': x2,
            'y2': vertical(bounds.y),
          }
        : <String, String>{
            'x1': x1,
            'y1': vertical(bounds.y),
            'x2': x2,
            'y2': vertical(bounds.y + bounds.h),
          };
  }

  String _rectString(Map<String, String> rect) =>
      '/Rect [${rect['x1']} ${rect['y1']} ${rect['x2']} ${rect['y2']}] ';

  String _textAnnotationToPdf(
    PageContext page,
    PdfAnnotation annotation,
    Map<String, String> rect,
    Map<String, String> popupRect,
  ) {
    final PdfAdditionalObject objText = internal.newAdditionalObject();
    final PdfAdditionalObject objPopup = internal.newAdditionalObject();
    final String Function(String) encryptorText =
        internal.getEncryptor(objText.objId);
    final String title = annotation.title ?? 'Note';

    objText.content = '<</Type /Annot /Subtype /Text ${_rectString(rect)}'
        '/Contents (${pdfEscape(encryptorText(annotation.contents ?? ''))})'
        ' /Popup ${objPopup.objId} 0 R'
        ' /P ${page.objId} 0 R'
        ' /T (${pdfEscape(encryptorText(title))}) >>';

    objPopup.content =
        '<</Type /Annot /Subtype /Popup ${_rectString(popupRect)}'
        ' /Parent ${objText.objId} 0 R'
        '${annotation.open ? ' /Open true' : ''} >>';

    return '${objText.objId} 0 R ${objPopup.objId} 0 R';
  }

  String _freeTextAnnotationToPdf(
    PageContext page,
    PdfAnnotation annotation,
    Map<String, String> rect,
  ) {
    final String Function(String) encryptor = internal.getEncryptor(page.objId);
    final String color = annotation.color ?? '#000000';
    final String defaultStyle =
        'font: Helvetica,sans-serif 12.0pt; text-align:left; color:#$color';
    return '<</Type /Annot /Subtype /FreeText ${_rectString(rect)}'
        '/Contents (${pdfEscape(encryptor(annotation.contents ?? ''))})'
        ' /DS(${pdfEscape(encryptor(defaultStyle))})'
        ' /Border [0 0 0] >>';
  }

  String _linkToPdf(
    PageContext page,
    Map<String, String> bounds,
    LinkOptions options,
  ) {
    final String rect =
        '/Rect [${bounds['x']} ${bounds['y']} ${bounds['w']} ${bounds['h']}] ';
    final String Function(String) encryptor = internal.getEncryptor(page.objId);

    if (options.url != null && options.url!.isNotEmpty) {
      return '<</Type /Annot /Subtype /Link $rect/Border [0 0 0] '
          '/A <</S /URI /URI (${pdfEscape(encryptor(options.url!))}) >> >>';
    }
    final int? pageNumber = options.pageNumber;
    if (pageNumber == null || pageNumber == 0) {
      return '';
    }
    final int destination =
        math.max(1, math.min(pageNumber, getNumberOfPages()));
    final PageContext target = internal.pagesContext[destination]!;
    final double targetHeight =
        target.mediaBox.topRightY - target.mediaBox.bottomLeftY;
    final double top = options.top ?? 0;
    final double left = options.left ?? 0;
    final StringBuffer line = StringBuffer(
      '<</Type /Annot /Subtype /Link $rect/Border [0 0 0] '
      '/Dest [${target.objId} 0 R',
    );
    switch (options.magFactor) {
      case 'Fit':
        line.write(' /Fit]');
        break;
      case 'FitH':
        line.write(' /FitH ${hpf(targetHeight - top * scaleFactor)}]');
        break;
      case 'FitV':
        line.write(' /FitV ${hpf(left * scaleFactor)}]');
        break;
      case 'XYZ':
      default:
        // Numbers formatted as in annotations.js (JS numbers). jsPDF writes
        // `left` unscaled (a bug outside `unit: 'pt'`); the port scales it
        // like `top`, which is identical for the default left of 0.
        String jsNum(double v) =>
            v == v.truncateToDouble() ? v.toInt().toString() : v.toString();
        line.write(
          ' /XYZ ${jsNum(left * scaleFactor)} '
          '${hpf(targetHeight - top * scaleFactor)} ${jsNum(options.zoom)}]',
        );
        break;
    }
    line.write(' >>');
    return line.toString();
  }
}
