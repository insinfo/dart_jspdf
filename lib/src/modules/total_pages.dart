import '../fonts.dart';
import '../jspdf.dart';
import '../libs/ttffont.dart';
import 'utf8.dart';

/// Plugin para substituição do total de páginas.
///
/// Permite usar um placeholder (ex: '{total_pages}') que será
/// substituído pelo número real de páginas ao finalizar.
///
/// Portado de modules/total_pages.js do jsPDF.
///
/// Exemplo:
/// ```dart
/// final pdf = JsPdf();
/// pdf.text('Página 1 de {total}', 10, 10);
/// pdf.addPage();
/// pdf.text('Página 2 de {total}', 10, 10);
/// pdf.putTotalPages('{total}');
/// pdf.save('test.pdf');
/// ```
void putTotalPages(JsPdf pdf, String pageExpression) {
  final PdfFont font = pdf.getFont();
  final TTFFont? ttf = font.metadata['ttf'] as TTFFont?;
  final String total = pdf.getNumberOfPages().toString();
  String search = pageExpression;
  String replacement = total;
  if (ttf != null && font.encoding == 'Identity-H') {
    // Texto em fontes Identity-H é gravado em hexadecimal (glyph ids).
    search = pdfEscape16(pageExpression, ttf);
    replacement = pdfEscape16(total, ttf);
  }
  if (search.isEmpty) {
    return;
  }

  for (int n = 1; n <= pdf.getNumberOfPages(); n++) {
    final List<String> page = pdf.internal.pages[n];
    for (int i = 0; i < page.length; i++) {
      page[i] = page[i].replaceAll(search, replacement);
    }
  }
}

/// Extensão do JsPdf com `putTotalPages` do jsPDF.
extension JsPdfTotalPages on JsPdf {
  /// Substitui [pageExpression] pelo número total de páginas em todas as
  /// páginas já escritas.
  JsPdf putTotalPages(String pageExpression) {
    // Chama a função de topo (o nome do método oculta o da função).
    _putTotalPagesImpl(this, pageExpression);
    return this;
  }
}

const void Function(JsPdf, String) _putTotalPagesImpl = putTotalPages;
