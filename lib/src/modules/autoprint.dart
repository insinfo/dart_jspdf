/// Plugin para impressão automática do PDF.
///
/// Faz o PDF abrir automaticamente o diálogo de impressão
/// quando aberto em um visualizador PDF.
///
/// Portado de modules/autoprint.js do jsPDF.
library;

import '../jspdf.dart';

/// Variante do autoprint.
enum AutoPrintVariant { nonConform, javascript }

/// Extensão do JsPdf para impressão automática.
extension JsPdfAutoPrint on JsPdf {
  /// Configura o PDF para abrir automaticamente a caixa de impressão.
  ///
  /// [variant] define o método:
  /// - [AutoPrintVariant.nonConform]: usa /OpenAction (mais compatível)
  /// - [AutoPrintVariant.javascript]: usa JavaScript embutido
  JsPdf autoPrint({AutoPrintVariant variant = AutoPrintVariant.nonConform}) {
    switch (variant) {
      case AutoPrintVariant.javascript:
        addJS('print({});');
        break;
      case AutoPrintVariant.nonConform:
        // Registra ação de impressão via PubSub
        events.subscribe('postPutResources', (args) {
          final refTag = internal.newObject();
          internal.out('<<');
          internal.out('/S /Named');
          internal.out('/Type /Action');
          internal.out('/N /Print');
          internal.out('>>');
          internal.out('endobj');
          // Armazena para uso no catálogo
          pluginData['autoPrintRef'] = refTag;
        });
        events.subscribe('putCatalog', (args) {
          final Object? ref = pluginData['autoPrintRef'];
          if (ref != null) {
            internal.out('/OpenAction $ref 0 R');
          }
        });
        break;
    }
    return this;
  }

  /// Adiciona JavaScript embutido no PDF.
  JsPdf addJS(String javascript) {
    final escaped = _escapeParens(javascript);
    if (pluginData['addJSRegistered'] == true) {
      pluginData['addJSText'] = escaped;
      return this;
    }
    pluginData['addJSRegistered'] = true;
    pluginData['addJSText'] = escaped;

    events.subscribe('postPutResources', (args) {
      final Object? text = pluginData['addJSText'];
      final namesObj = internal.newObject();
      internal.out('<<');
      internal.out('/Names [(EmbeddedJS) ${namesObj + 1} 0 R]');
      internal.out('>>');
      internal.out('endobj');

      internal.newObject();
      internal.out('<<');
      internal.out('/S /JavaScript');
      internal.out('/JS ($text)');
      internal.out('>>');
      internal.out('endobj');
      pluginData['jsNamesObj'] = namesObj;
    });

    events.subscribe('putCatalog', (args) {
      final Object? namesObj = pluginData['jsNamesObj'];
      if (namesObj != null) {
        internal.out('/Names <</JavaScript $namesObj 0 R>>');
      }
    });

    return this;
  }

  /// Escapa parênteses em JavaScript para PDF.
  String _escapeParens(String str) {
    final sb = StringBuffer();
    for (var i = 0; i < str.length; i++) {
      final ch = str[i];
      if (ch == '(' || ch == ')') {
        var bs = 0;
        for (var j = i - 1; j >= 0 && str[j] == '\\'; j--) {
          bs++;
        }
        if (bs % 2 == 0) {
          sb.write('\\$ch');
        } else {
          sb.write(ch);
        }
      } else {
        sb.write(ch);
      }
    }
    return sb.toString();
  }
}
