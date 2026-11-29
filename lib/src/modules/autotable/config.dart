// Port of jsPDF-AutoTable v5.0.9 `src/config.ts` (MIT, Simon Bengtsson).
//
// Option, style and input types plus the default styles and themes.

import 'models.dart';

/// Hook called for a single cell (`didParseCell`, `willDrawCell`,
/// `didDrawCell`). Returning `false` from `willDrawCell` skips drawing the
/// cell.
typedef AutoTableCellHook = Object? Function(AutoTableCellHookData data);

/// Hook called once per page (`willDrawPage`, `didDrawPage`).
typedef AutoTablePageHook = Object? Function(AutoTableHookData data);

/// Custom overflow handler: receives the cell lines and the available text
/// width and returns a `String` or a `List<String>`.
typedef AutoTableOverflowFunction = Object Function(
    List<String> text, double width);

/// Names of all style properties, in the order of `Styles` in config.ts.
const List<String> autoTableStyleKeys = <String>[
  'font',
  'fontStyle',
  'overflow',
  'fillColor',
  'textColor',
  'halign',
  'valign',
  'fontSize',
  'cellPadding',
  'lineColor',
  'lineWidth',
  'cellWidth',
  'minCellHeight',
  'minCellWidth',
  'textOptions',
];

/// BiDi options forwarded to `JsPdf.text` (`TextOptions` in config.ts).
class AutoTableTextOptions {
  /// Input text is already in visual order.
  final bool? isInputVisual;

  /// Output text should be in visual order.
  final bool? isOutputVisual;

  /// Input text is right-to-left.
  final bool? isInputRtl;

  /// Output text is right-to-left.
  final bool? isOutputRtl;

  /// Apply symmetric character swapping.
  final bool? isSymmetricSwapping;

  /// Creates text options; `null` fields are not passed to `JsPdf.text`.
  const AutoTableTextOptions({
    this.isInputVisual,
    this.isOutputVisual,
    this.isInputRtl,
    this.isOutputRtl,
    this.isSymmetricSwapping,
  });

  /// Builds options from a JS-like map (`{'isInputRtl': true}`); returns the
  /// value unchanged when it already is an [AutoTableTextOptions].
  static AutoTableTextOptions from(Object? value) {
    if (value is AutoTableTextOptions) return value;
    if (value is Map) {
      bool? b(String key) {
        final Object? v = value[key];
        return v is bool ? v : null;
      }

      return AutoTableTextOptions(
        isInputVisual: b('isInputVisual'),
        isOutputVisual: b('isOutputVisual'),
        isInputRtl: b('isInputRtl'),
        isOutputRtl: b('isOutputRtl'),
        isSymmetricSwapping: b('isSymmetricSwapping'),
      );
    }
    return const AutoTableTextOptions();
  }

  /// JS-like map with only the non-null options.
  Map<String, Object?> toMap() => <String, Object?>{
        if (isInputVisual != null) 'isInputVisual': isInputVisual,
        if (isOutputVisual != null) 'isOutputVisual': isOutputVisual,
        if (isInputRtl != null) 'isInputRtl': isInputRtl,
        if (isOutputRtl != null) 'isOutputRtl': isOutputRtl,
        if (isSymmetricSwapping != null)
          'isSymmetricSwapping': isSymmetricSwapping,
      };
}

/// Per-side line widths (`Partial<LineWidths>`); `0` means no border.
class AutoTableLineWidths {
  /// Top border width.
  final double top;

  /// Right border width.
  final double right;

  /// Bottom border width.
  final double bottom;

  /// Left border width.
  final double left;

  /// Creates per-side line widths.
  const AutoTableLineWidths({
    this.top = 0,
    this.right = 0,
    this.bottom = 0,
    this.left = 0,
  });

  /// Builds line widths from a map such as `{'bottom': 0.5}`.
  factory AutoTableLineWidths.fromMap(Map<dynamic, dynamic> map) {
    double v(String key) {
      final Object? value = map[key];
      return value is num ? value.toDouble() : 0;
    }

    return AutoTableLineWidths(
      top: v('top'),
      right: v('right'),
      bottom: v('bottom'),
      left: v('left'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AutoTableLineWidths &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left;

  @override
  int get hashCode => Object.hash(top, right, bottom, left);

  @override
  String toString() =>
      'AutoTableLineWidths(top: $top, right: $right, bottom: $bottom, '
      'left: $left)';
}

/// Margin/padding input (`MarginPaddingInput` object form). `horizontal`
/// and `vertical` override the corresponding sides.
class AutoTableSpacing {
  /// Top spacing.
  final double? top;

  /// Right spacing.
  final double? right;

  /// Bottom spacing.
  final double? bottom;

  /// Left spacing.
  final double? left;

  /// Left and right spacing.
  final double? horizontal;

  /// Top and bottom spacing.
  final double? vertical;

  /// Creates a spacing input.
  const AutoTableSpacing({
    this.top,
    this.right,
    this.bottom,
    this.left,
    this.horizontal,
    this.vertical,
  });
}

/// Resolved margin/padding (`MarginPadding` in common.ts).
class AutoTableMarginPadding {
  /// Top spacing.
  double top;

  /// Right spacing.
  double right;

  /// Bottom spacing.
  double bottom;

  /// Left spacing.
  double left;

  /// Creates a resolved spacing.
  AutoTableMarginPadding({
    required this.top,
    required this.right,
    required this.bottom,
    required this.left,
  });

  @override
  bool operator ==(Object other) =>
      other is AutoTableMarginPadding &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom &&
      other.left == left;

  @override
  int get hashCode => Object.hash(top, right, bottom, left);

  @override
  String toString() => 'AutoTableMarginPadding(top: $top, right: $right, '
      'bottom: $bottom, left: $left)';
}

/// Partial styles given by the user (`Partial<Styles>`).
///
/// Every field is optional; `null` means "not set". Use `fillColor: false`
/// for a transparent background. Colors are `[r, g, b]` lists, a gray level
/// number or a color string (`'#ff0000'`, `'red'`).
class AutoTableStyles {
  /// Font family (`'helvetica'`, `'times'`, `'courier'` or a custom font).
  final String? font;

  /// `'normal'`, `'bold'`, `'italic'` or `'bolditalic'`.
  final String? fontStyle;

  /// `'linebreak'`, `'ellipsize'`, `'visible'`, `'hidden'` or an
  /// [AutoTableOverflowFunction].
  final Object? overflow;

  /// Background color, or `false` for transparent.
  final Object? fillColor;

  /// Text color.
  final Object? textColor;

  /// `'left'`, `'center'`, `'right'` or `'justify'`.
  final String? halign;

  /// `'top'`, `'middle'` or `'bottom'`.
  final String? valign;

  /// Font size in points.
  final double? fontSize;

  /// Number, `[top, right, bottom, left]` style list, map or
  /// [AutoTableSpacing].
  final Object? cellPadding;

  /// Border color.
  final Object? lineColor;

  /// Border width: a number or [AutoTableLineWidths] / map per side.
  final Object? lineWidth;

  /// `'auto'`, `'wrap'` or a number.
  final Object? cellWidth;

  /// Minimum cell height.
  final double? minCellHeight;

  /// Minimum cell width.
  final double? minCellWidth;

  /// BiDi text options.
  final AutoTableTextOptions? textOptions;

  /// Creates partial styles.
  const AutoTableStyles({
    this.font,
    this.fontStyle,
    this.overflow,
    this.fillColor,
    this.textColor,
    this.halign,
    this.valign,
    this.fontSize,
    this.cellPadding,
    this.lineColor,
    this.lineWidth,
    this.cellWidth,
    this.minCellHeight,
    this.minCellWidth,
    this.textOptions,
  });

  /// JS-like map with only the fields that are set.
  Map<String, Object?> toMap() => <String, Object?>{
        if (font != null) 'font': font,
        if (fontStyle != null) 'fontStyle': fontStyle,
        if (overflow != null) 'overflow': overflow,
        if (fillColor != null) 'fillColor': fillColor,
        if (textColor != null) 'textColor': textColor,
        if (halign != null) 'halign': halign,
        if (valign != null) 'valign': valign,
        if (fontSize != null) 'fontSize': fontSize,
        if (cellPadding != null) 'cellPadding': cellPadding,
        if (lineColor != null) 'lineColor': lineColor,
        if (lineWidth != null) 'lineWidth': lineWidth,
        if (cellWidth != null) 'cellWidth': cellWidth,
        if (minCellHeight != null) 'minCellHeight': minCellHeight,
        if (minCellWidth != null) 'minCellWidth': minCellWidth,
        if (textOptions != null) 'textOptions': textOptions,
      };

  /// Normalizes a style input ([AutoTableStyles], [AutoTableCellStyles] or
  /// a JS-like map) into a new map. Keys present with a `null` value are
  /// kept, mirroring `Object.assign` in JavaScript.
  static Map<String, Object?> normalize(Object? input) {
    if (input is AutoTableStyles) return input.toMap();
    if (input is AutoTableCellStyles) return input.toMap();
    if (input is Map) {
      final Map<String, Object?> result = <String, Object?>{};
      input.forEach((dynamic key, dynamic value) {
        result[key.toString()] = value;
      });
      return result;
    }
    return <String, Object?>{};
  }
}

/// Fully resolved, mutable styles of a cell (`Styles`). Hooks may change
/// any field (for example in `didParseCell` or `willDrawCell`).
class AutoTableCellStyles {
  /// Font family.
  String font;

  /// Font style.
  String fontStyle;

  /// Overflow method or [AutoTableOverflowFunction].
  Object overflow;

  /// Background color; `false`/`null` is transparent.
  Object? fillColor;

  /// Text color.
  Object? textColor;

  /// Horizontal alignment.
  String halign;

  /// Vertical alignment.
  String valign;

  /// Font size in points.
  double fontSize;

  /// Cell padding input (see [AutoTableStyles.cellPadding]).
  Object cellPadding;

  /// Border color.
  Object? lineColor;

  /// `double` or [AutoTableLineWidths].
  Object lineWidth;

  /// `'auto'`, `'wrap'` or a `double`.
  Object cellWidth;

  /// Minimum cell height.
  double minCellHeight;

  /// Minimum cell width.
  double minCellWidth;

  /// BiDi text options.
  AutoTableTextOptions textOptions;

  /// Creates resolved styles.
  AutoTableCellStyles({
    required this.font,
    required this.fontStyle,
    required this.overflow,
    required this.fillColor,
    required this.textColor,
    required this.halign,
    required this.valign,
    required this.fontSize,
    required this.cellPadding,
    required this.lineColor,
    required this.lineWidth,
    required this.cellWidth,
    required this.minCellHeight,
    required this.minCellWidth,
    required this.textOptions,
  });

  /// Builds resolved styles from a merged style map (defaults included).
  /// Missing or invalid non-color values fall back to [defaults].
  factory AutoTableCellStyles.fromMap(
    Map<String, Object?> map,
    Map<String, Object?> defaults,
  ) {
    Object? pick(String key) =>
        map.containsKey(key) && map[key] != null ? map[key] : defaults[key];
    String str(String key) {
      final Object? v = pick(key);
      return v is String ? v : defaults[key].toString();
    }

    double dbl(String key) {
      final Object? v = pick(key);
      return v is num ? v.toDouble() : (defaults[key] as num).toDouble();
    }

    final Object? rawLineWidth = pick('lineWidth');
    final Object lineWidth = rawLineWidth is num
        ? rawLineWidth.toDouble()
        : rawLineWidth is Map
            ? AutoTableLineWidths.fromMap(rawLineWidth)
            : rawLineWidth is AutoTableLineWidths
                ? rawLineWidth
                : 0.0;
    final Object? rawCellWidth = pick('cellWidth');
    final Object cellWidth =
        rawCellWidth is num ? rawCellWidth.toDouble() : rawCellWidth ?? 'auto';
    return AutoTableCellStyles(
      font: str('font'),
      fontStyle: str('fontStyle'),
      overflow: pick('overflow') ?? 'linebreak',
      fillColor: map.containsKey('fillColor')
          ? map['fillColor']
          : defaults['fillColor'],
      textColor: map.containsKey('textColor')
          ? map['textColor']
          : defaults['textColor'],
      halign: str('halign'),
      valign: str('valign'),
      fontSize: dbl('fontSize'),
      cellPadding: pick('cellPadding') ?? 0.0,
      lineColor: map.containsKey('lineColor')
          ? map['lineColor']
          : defaults['lineColor'],
      lineWidth: lineWidth,
      cellWidth: cellWidth,
      minCellHeight: dbl('minCellHeight'),
      minCellWidth: dbl('minCellWidth'),
      textOptions: AutoTableTextOptions.from(pick('textOptions')),
    );
  }

  /// JS-like map of all fields.
  Map<String, Object?> toMap() => <String, Object?>{
        'font': font,
        'fontStyle': fontStyle,
        'overflow': overflow,
        'fillColor': fillColor,
        'textColor': textColor,
        'halign': halign,
        'valign': valign,
        'fontSize': fontSize,
        'cellPadding': cellPadding,
        'lineColor': lineColor,
        'lineWidth': lineWidth,
        'cellWidth': cellWidth,
        'minCellHeight': minCellHeight,
        'minCellWidth': minCellWidth,
        'textOptions': textOptions,
      };
}

/// Cell definition (`CellDef`): content plus spans and styles.
class AutoTableCellDef {
  /// Content: `String`, number, `List<String>` or `null`.
  final Object? content;

  /// Number of rows spanned.
  final int? rowSpan;

  /// Number of columns spanned.
  final int? colSpan;

  /// Cell styles ([AutoTableStyles] or map).
  final Object? styles;

  /// Source HTML element (DOM element on the Web, [AutoTableHtmlNode]
  /// for parsed markup).
  final Object? element;

  /// Creates a cell definition.
  const AutoTableCellDef({
    this.content,
    this.rowSpan,
    this.colSpan,
    this.styles,
    this.element,
  });
}

/// Column definition (`ColumnInput` object form).
class AutoTableColumnDef {
  /// Header cell content.
  final Object? header;

  /// Footer cell content.
  final Object? footer;

  /// Key used to look up values in map rows (and in `columnStyles`).
  final Object? dataKey;

  /// Creates a column definition.
  const AutoTableColumnDef({this.header, this.footer, this.dataKey});
}

/// Row parsed from an HTML table (`HtmlRowInput`).
class AutoTableHtmlRowInput {
  /// Source row element.
  final Object? element;

  /// Cell definitions of the row.
  final List<AutoTableCellDef> cells;

  /// Creates an HTML row.
  AutoTableHtmlRowInput(this.element, [List<AutoTableCellDef>? cells])
      : cells = cells ?? <AutoTableCellDef>[];
}

/// Typed options for `autoTable` (`UserOptions`). Every field is optional;
/// the same keys are accepted in a JS-like `Map<String, dynamic>`.
class AutoTableOptions {
  /// Include hidden rows/cells of an HTML table.
  final bool? includeHiddenHtml;

  /// Use the CSS of the HTML table for the styles.
  final bool? useCss;

  /// `'striped'`, `'grid'` or `'plain'`.
  final String? theme;

  /// Start position (number) or `false` to use the default.
  final Object? startY;

  /// Page margin (number, list, map or [AutoTableSpacing]).
  final Object? margin;

  /// `'auto'`, `'avoid'` or `'always'`.
  final String? pageBreak;

  /// `'auto'` or `'avoid'`.
  final String? rowPageBreak;

  /// `'auto'`, `'wrap'` or a number.
  final Object? tableWidth;

  /// `'everyPage'`, `'firstPage'`, `'never'` or a bool.
  final Object? showHead;

  /// `'everyPage'`, `'lastPage'`, `'never'` or a bool.
  final Object? showFoot;

  /// Width of the table border.
  final double? tableLineWidth;

  /// Color of the table border.
  final Object? tableLineColor;

  /// Table identifier exposed as [AutoTableResult.id].
  final Object? tableId;

  /// Head rows.
  final List<Object?>? head;

  /// Body rows (lists, maps keyed by `dataKey`, or HTML rows).
  final List<Object?>? body;

  /// Foot rows.
  final List<Object?>? foot;

  /// HTML table: markup string, CSS selector (Web), DOM table element (Web)
  /// or a parsed [AutoTableHtmlNode].
  final Object? html;

  /// Columns: strings/numbers (headers) or [AutoTableColumnDef]/maps.
  final List<Object?>? columns;

  /// Split columns that do not fit the page width onto new pages.
  final bool? horizontalPageBreak;

  /// Column data key(s) or index(es) repeated on every horizontal page.
  final Object? horizontalPageBreakRepeat;

  /// `'immediately'` or `'afterAllRows'`.
  final String? horizontalPageBreakBehaviour;

  /// Styles for all cells.
  final Object? styles;

  /// Styles for body cells.
  final Object? bodyStyles;

  /// Styles for head cells.
  final Object? headStyles;

  /// Styles for foot cells.
  final Object? footStyles;

  /// Styles for every other body row.
  final Object? alternateRowStyles;

  /// Styles per column, keyed by `dataKey` or column index.
  final Map<Object, Object?>? columnStyles;

  /// Called after a cell's content was parsed.
  final AutoTableCellHook? didParseCell;

  /// Called before a cell is drawn; return `false` to skip it.
  final AutoTableCellHook? willDrawCell;

  /// Called after a cell was drawn.
  final AutoTableCellHook? didDrawCell;

  /// Called before drawing on each page.
  final AutoTablePageHook? willDrawPage;

  /// Called after drawing on each page.
  final AutoTablePageHook? didDrawPage;

  /// Creates table options.
  const AutoTableOptions({
    this.includeHiddenHtml,
    this.useCss,
    this.theme,
    this.startY,
    this.margin,
    this.pageBreak,
    this.rowPageBreak,
    this.tableWidth,
    this.showHead,
    this.showFoot,
    this.tableLineWidth,
    this.tableLineColor,
    this.tableId,
    this.head,
    this.body,
    this.foot,
    this.html,
    this.columns,
    this.horizontalPageBreak,
    this.horizontalPageBreakRepeat,
    this.horizontalPageBreakBehaviour,
    this.styles,
    this.bodyStyles,
    this.headStyles,
    this.footStyles,
    this.alternateRowStyles,
    this.columnStyles,
    this.didParseCell,
    this.willDrawCell,
    this.didDrawCell,
    this.willDrawPage,
    this.didDrawPage,
  });

  /// JS-like map with only the options that are set.
  Map<String, Object?> toMap() => <String, Object?>{
        if (includeHiddenHtml != null) 'includeHiddenHtml': includeHiddenHtml,
        if (useCss != null) 'useCss': useCss,
        if (theme != null) 'theme': theme,
        if (startY != null) 'startY': startY,
        if (margin != null) 'margin': margin,
        if (pageBreak != null) 'pageBreak': pageBreak,
        if (rowPageBreak != null) 'rowPageBreak': rowPageBreak,
        if (tableWidth != null) 'tableWidth': tableWidth,
        if (showHead != null) 'showHead': showHead,
        if (showFoot != null) 'showFoot': showFoot,
        if (tableLineWidth != null) 'tableLineWidth': tableLineWidth,
        if (tableLineColor != null) 'tableLineColor': tableLineColor,
        if (tableId != null) 'tableId': tableId,
        if (head != null) 'head': head,
        if (body != null) 'body': body,
        if (foot != null) 'foot': foot,
        if (html != null) 'html': html,
        if (columns != null) 'columns': columns,
        if (horizontalPageBreak != null)
          'horizontalPageBreak': horizontalPageBreak,
        if (horizontalPageBreakRepeat != null)
          'horizontalPageBreakRepeat': horizontalPageBreakRepeat,
        if (horizontalPageBreakBehaviour != null)
          'horizontalPageBreakBehaviour': horizontalPageBreakBehaviour,
        if (styles != null) 'styles': styles,
        if (bodyStyles != null) 'bodyStyles': bodyStyles,
        if (headStyles != null) 'headStyles': headStyles,
        if (footStyles != null) 'footStyles': footStyles,
        if (alternateRowStyles != null)
          'alternateRowStyles': alternateRowStyles,
        if (columnStyles != null) 'columnStyles': columnStyles,
        if (didParseCell != null) 'didParseCell': didParseCell,
        if (willDrawCell != null) 'willDrawCell': willDrawCell,
        if (didDrawCell != null) 'didDrawCell': didDrawCell,
        if (willDrawPage != null) 'willDrawPage': willDrawPage,
        if (didDrawPage != null) 'didDrawPage': didDrawPage,
      };

  /// Normalizes [options] ([AutoTableOptions], map or `null`) into a new
  /// JS-like map.
  static Map<String, Object?> normalize(Object? options) {
    if (options == null) return <String, Object?>{};
    if (options is AutoTableOptions) return options.toMap();
    if (options is Map) {
      final Map<String, Object?> result = <String, Object?>{};
      options.forEach((dynamic key, dynamic value) {
        result[key.toString()] = value;
      });
      return result;
    }
    autoTableLog('The options parameter should be of type object, is: '
        '${options.runtimeType}');
    return <String, Object?>{};
  }
}

/// Logger used for the warnings that jsPDF-AutoTable prints with
/// `console.log`/`console.error`. Set to `null` to silence them.
void Function(String message)? autoTableLogger = _defaultLogger;

void _defaultLogger(String message) {
  // ignore: avoid_print
  print(message);
}

/// Writes [message] to [autoTableLogger].
void autoTableLog(String message) {
  final void Function(String message)? logger = autoTableLogger;
  if (logger != null) logger(message);
}

/// Base style for all themes (`defaultStyles`).
Map<String, Object?> autoTableDefaultStyles(double scaleFactor) =>
    <String, Object?>{
      'font': 'helvetica',
      'fontStyle': 'normal',
      'overflow': 'linebreak',
      'fillColor': false,
      'textColor': 20,
      'halign': 'left',
      'valign': 'top',
      'fontSize': 10.0,
      'cellPadding': 5 / scaleFactor,
      'lineColor': 200,
      'lineWidth': 0.0,
      'cellWidth': 'auto',
      'minCellHeight': 0.0,
      'minCellWidth': 0.0,
      'textOptions': const AutoTableTextOptions(
        isInputVisual: false,
        isInputRtl: false,
        isSymmetricSwapping: false,
      ),
    };

/// Styles of the themes overriding the default styles (`getTheme`). Keys:
/// `table`, `head`, `body`, `foot`, `alternateRow`. Unknown themes yield an
/// empty map.
Map<String, Map<String, Object?>> autoTableTheme(String? name) {
  switch (name) {
    case 'striped':
      return <String, Map<String, Object?>>{
        'table': <String, Object?>{
          'fillColor': 255,
          'textColor': 80,
          'fontStyle': 'normal',
        },
        'head': <String, Object?>{
          'textColor': 255,
          'fillColor': <int>[41, 128, 185],
          'fontStyle': 'bold',
        },
        'body': <String, Object?>{},
        'foot': <String, Object?>{
          'textColor': 255,
          'fillColor': <int>[41, 128, 185],
          'fontStyle': 'bold',
        },
        'alternateRow': <String, Object?>{'fillColor': 245},
      };
    case 'grid':
      return <String, Map<String, Object?>>{
        'table': <String, Object?>{
          'fillColor': 255,
          'textColor': 80,
          'fontStyle': 'normal',
          'lineWidth': 0.1,
        },
        'head': <String, Object?>{
          'textColor': 255,
          'fillColor': <int>[26, 188, 156],
          'fontStyle': 'bold',
          'lineWidth': 0,
        },
        'body': <String, Object?>{},
        'foot': <String, Object?>{
          'textColor': 255,
          'fillColor': <int>[26, 188, 156],
          'fontStyle': 'bold',
          'lineWidth': 0,
        },
        'alternateRow': <String, Object?>{},
      };
    case 'plain':
      return <String, Map<String, Object?>>{
        'head': <String, Object?>{'fontStyle': 'bold'},
        'foot': <String, Object?>{'fontStyle': 'bold'},
      };
  }
  return <String, Map<String, Object?>>{};
}

/// Converts [value] to a string like JavaScript's `'' + value`
/// (identical on the VM and dart2js: `1.0` → `'1'`, lists joined by `,`).
String autoTableJsString(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  if (value is bool) return value ? 'true' : 'false';
  if (value is int) return value.toString();
  if (value is num) {
    final double d = value.toDouble();
    if (d.isNaN) return 'NaN';
    if (d.isInfinite) return d > 0 ? 'Infinity' : '-Infinity';
    if (d == 0) return '0';
    if (d == d.truncateToDouble() && d.abs() < 1e21) {
      return d.toStringAsFixed(0);
    }
    return d.toString();
  }
  if (value is List) return value.map(autoTableJsString).join(',');
  return value.toString();
}
