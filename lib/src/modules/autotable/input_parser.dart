// Port of jsPDF-AutoTable v5.0.9 `src/inputParser.ts` and
// `src/inputValidator.ts` (MIT, Simon Bengtsson).

import '../../jspdf.dart';
import 'common.dart';
import 'config.dart';
import 'html_parser.dart';
import 'models.dart';

/// Parsed but not yet laid out table content (`ContentInput`).
class AutoTableContentInput {
  /// Body rows.
  final List<Object?> body;

  /// Head rows.
  final List<Object?> head;

  /// Foot rows.
  final List<Object?> foot;

  /// Column inputs.
  final List<Object?> columns;

  /// Creates content input.
  AutoTableContentInput({
    required this.body,
    required this.head,
    required this.foot,
    required this.columns,
  });
}

/// Result of [autoTableParseInput] (`TableInput`).
class AutoTableInput {
  /// `tableId`.
  final Object? id;

  /// Resolved settings.
  final AutoTableSettings settings;

  /// Merged styles.
  final AutoTableStylesProps styles;

  /// Hooks.
  final AutoTableHooks hooks;

  /// Content.
  final AutoTableContentInput content;

  /// Creates a table input.
  AutoTableInput({
    required this.id,
    required this.settings,
    required this.styles,
    required this.hooks,
    required this.content,
  });
}

/// Merges global, document and [options] and resolves settings, styles,
/// hooks and content (`parseInput`). [options] is an [AutoTableOptions] or a
/// JS-like map.
AutoTableInput autoTableParseInput(JsPdf d, Object? options) {
  final AutoTableDocHandler doc = AutoTableDocHandler(d);

  final Map<String, Object?> document =
      Map<String, Object?>.of(doc.getDocumentOptions());
  final Map<String, Object?> global =
      Map<String, Object?>.of(doc.getGlobalOptions());
  final Map<String, Object?> current = AutoTableOptions.normalize(options);
  _validateInput(<Map<String, Object?>>[global, document, current]);
  final Map<String, Object?> merged = <String, Object?>{
    ...global,
    ...document,
    ...current,
  };

  final AutoTableStylesProps styles = _parseStyles(global, document, current);
  final AutoTableHooks hooks = _parseHooks(global, document, current);
  final AutoTableSettings settings = _parseSettings(doc, merged);
  final AutoTableContentInput content = _parseContent(doc, merged);

  return AutoTableInput(
    id: current['tableId'],
    content: content,
    hooks: hooks,
    styles: styles,
    settings: settings,
  );
}

void _validateInput(List<Map<String, Object?>> all) {
  for (final Map<String, Object?> options in all) {
    final Object? startY = options['startY'];
    if (startY != null && startY != false && startY is! num) {
      autoTableLog('Invalid value for startY option $startY');
      options.remove('startY');
    }
  }
}

AutoTableStylesProps _parseStyles(
  Map<String, Object?> g,
  Map<String, Object?> d,
  Map<String, Object?> c,
) {
  Map<String, Object?> merge(String prop) => <String, Object?>{
        ...AutoTableStyles.normalize(g[prop]),
        ...AutoTableStyles.normalize(d[prop]),
        ...AutoTableStyles.normalize(c[prop]),
      };

  final Map<String, Map<String, Object?>> columnStyles =
      <String, Map<String, Object?>>{};
  for (final Map<String, Object?> options in <Map<String, Object?>>[g, d, c]) {
    final Object? input = options['columnStyles'];
    if (input is Map) {
      input.forEach((dynamic key, dynamic value) {
        columnStyles[key.toString()] = AutoTableStyles.normalize(value);
      });
    }
  }
  return AutoTableStylesProps(
    styles: merge('styles'),
    headStyles: merge('headStyles'),
    bodyStyles: merge('bodyStyles'),
    footStyles: merge('footStyles'),
    alternateRowStyles: merge('alternateRowStyles'),
    columnStyles: columnStyles,
  );
}

AutoTableCellHook? _cellHook(Object? f) {
  if (f == null) return null;
  if (f is AutoTableCellHook) return f;
  if (f is Function) {
    return (AutoTableCellHookData data) =>
        Function.apply(f, <Object?>[data]) as Object?;
  }
  autoTableLog('Invalid cell hook: ${f.runtimeType}');
  return null;
}

AutoTablePageHook? _pageHook(Object? f) {
  if (f == null) return null;
  if (f is AutoTablePageHook) return f;
  if (f is Function) {
    return (AutoTableHookData data) =>
        Function.apply(f, <Object?>[data]) as Object?;
  }
  autoTableLog('Invalid page hook: ${f.runtimeType}');
  return null;
}

AutoTableHooks _parseHooks(
  Map<String, Object?> global,
  Map<String, Object?> document,
  Map<String, Object?> current,
) {
  final AutoTableHooks result = AutoTableHooks();
  for (final Map<String, Object?> options in <Map<String, Object?>>[
    global,
    document,
    current,
  ]) {
    final AutoTableCellHook? didParseCell = _cellHook(options['didParseCell']);
    final AutoTableCellHook? willDrawCell = _cellHook(options['willDrawCell']);
    final AutoTableCellHook? didDrawCell = _cellHook(options['didDrawCell']);
    final AutoTablePageHook? willDrawPage = _pageHook(options['willDrawPage']);
    final AutoTablePageHook? didDrawPage = _pageHook(options['didDrawPage']);
    if (didParseCell != null) result.didParseCell.add(didParseCell);
    if (willDrawCell != null) result.willDrawCell.add(willDrawCell);
    if (didDrawCell != null) result.didDrawCell.add(didDrawCell);
    if (willDrawPage != null) result.willDrawPage.add(willDrawPage);
    if (didDrawPage != null) result.didDrawPage.add(didDrawPage);
  }
  return result;
}

String _showOption(Object? value, String trueValue) {
  if (value == true) return 'everyPage';
  if (value == false) return 'never';
  return value is String ? value : trueValue;
}

AutoTableSettings _parseSettings(
  AutoTableDocHandler doc,
  Map<String, Object?> options,
) {
  final AutoTableMarginPadding margin =
      autoTableParseSpacing(options['margin'], 40 / doc.scaleFactor());
  final double startY = _getStartY(doc, options['startY']) ?? margin.top;

  final bool useCss = options['useCss'] == true;
  final Object? themeOption = options['theme'];
  final String theme = themeOption is String && themeOption.isNotEmpty
      ? themeOption
      : (useCss ? 'plain' : 'striped');

  final Object? tableWidth = options['tableWidth'];
  final Object? tableLineWidth = options['tableLineWidth'];
  final Object? behaviour = options['horizontalPageBreakBehaviour'];

  return AutoTableSettings(
    includeHiddenHtml: options['includeHiddenHtml'] == true,
    useCss: useCss,
    theme: theme,
    startY: startY,
    margin: margin,
    pageBreak: (options['pageBreak'] as String?) ?? 'auto',
    rowPageBreak: (options['rowPageBreak'] as String?) ?? 'auto',
    tableWidth: tableWidth is num
        ? tableWidth.toDouble()
        : (tableWidth is String ? tableWidth : 'auto'),
    showHead: _showOption(options['showHead'], 'everyPage'),
    showFoot: _showOption(options['showFoot'], 'everyPage'),
    tableLineWidth: tableLineWidth is num ? tableLineWidth.toDouble() : 0,
    tableLineColor: options.containsKey('tableLineColor') &&
            options['tableLineColor'] != null
        ? options['tableLineColor']
        : 200,
    horizontalPageBreak: _truthy(options['horizontalPageBreak']),
    horizontalPageBreakRepeat: options['horizontalPageBreakRepeat'],
    horizontalPageBreakBehaviour:
        behaviour is String ? behaviour : 'afterAllRows',
  );
}

bool _truthy(Object? value) {
  if (value == null || value == false) return false;
  if (value is num) return autoTableTruthyNum(value);
  if (value is String) return value.isNotEmpty;
  return true;
}

double? _getStartY(AutoTableDocHandler doc, Object? userStartY) {
  final AutoTableResult? previous = doc.getLastAutoTable();
  final double sf = doc.scaleFactor();
  final int currentPage = doc.pageNumber();

  bool isSamePageAsPreviousTable = false;
  if (previous != null && previous.startPageNumber != null) {
    final int endingPage = previous.startPageNumber! + previous.pageNumber - 1;
    isSamePageAsPreviousTable = endingPage == currentPage;
  }

  if (userStartY is num) return userStartY.toDouble();
  if (userStartY == null || userStartY == false) {
    if (isSamePageAsPreviousTable && previous?.finalY != null) {
      // Avoid overlapping tables when several are drawn without startY.
      return previous!.finalY! + 20 / sf;
    }
  }
  return null;
}

AutoTableContentInput _parseContent(
  AutoTableDocHandler doc,
  Map<String, Object?> options,
) {
  List<Object?> list(Object? value) =>
      value is List ? List<Object?>.of(value) : <Object?>[];
  List<Object?> head = list(options['head']);
  List<Object?> body = list(options['body']);
  List<Object?> foot = list(options['foot']);

  final Object? html = options['html'];
  if (html != null && html != false && html != '') {
    final AutoTableHtmlContent? content = autoTableParseHtml(
      doc,
      html,
      includeHiddenHtml: options['includeHiddenHtml'] == true,
      useCss: options['useCss'] == true,
    );
    if (content != null) {
      head = List<Object?>.of(content.head);
      body = List<Object?>.of(content.body);
      foot = List<Object?>.of(content.foot);
    } else {
      autoTableLog('Cannot parse html in non browser environment');
    }
  }

  final Object? columns = options['columns'];
  return AutoTableContentInput(
    columns: columns is List
        ? List<Object?>.of(columns)
        : _parseColumns(head, body, foot),
    head: head,
    body: body,
    foot: foot,
  );
}

List<Object?> _parseColumns(
  List<Object?> head,
  List<Object?> body,
  List<Object?> foot,
) {
  final Object? firstRow = head.isNotEmpty
      ? head[0]
      : body.isNotEmpty
          ? body[0]
          : foot.isNotEmpty
              ? foot[0]
              : null;
  final List<Object?> result = <Object?>[];

  void addColumns(Object key, Object? input, bool isArray) {
    int colSpan = 1;
    if (input is AutoTableCellDef) {
      colSpan = input.colSpan ?? 1;
    } else if (input is Map) {
      final Object? span = input['colSpan'];
      colSpan = span is num && span != 0 ? span.toInt() : 1;
    }
    if (colSpan < 1) colSpan = 1;
    for (int i = 0; i < colSpan; i++) {
      final Object id = isArray ? result.length : '$key${i > 0 ? '_$i' : ''}';
      result.add(AutoTableColumnDef(dataKey: id));
    }
  }

  if (firstRow is AutoTableHtmlRowInput) {
    for (int i = 0; i < firstRow.cells.length; i++) {
      addColumns(i, firstRow.cells[i], true);
    }
  } else if (firstRow is List) {
    for (int i = 0; i < firstRow.length; i++) {
      addColumns(i, firstRow[i], true);
    }
  } else if (firstRow is Map) {
    firstRow.forEach((dynamic key, dynamic value) {
      if (key != '_element') addColumns(key.toString(), value, false);
    });
  }
  return result;
}
