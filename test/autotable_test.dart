// Tests for the jsPDF-AutoTable port. Includes Dart ports of the upstream
// unit tests (jsPDF-AutoTable v5.0.9 test/*.ts) plus layout/drawing tests.
// Web safe: runs on the VM and with `-p chrome`.

import 'package:jspdf/jspdf.dart';
import 'package:jspdf/src/modules/autotable/common.dart';
import 'package:jspdf/src/modules/autotable/css_parser.dart';
import 'package:jspdf/src/modules/autotable/html_parser.dart';
import 'package:jspdf/src/modules/autotable/input_parser.dart';
import 'package:jspdf/src/modules/autotable/table_calculator.dart';
import 'package:jspdf/src/modules/autotable/width_calculator.dart';
import 'package:test/test.dart';

String pageContent(JsPdf doc, int page) => doc.internal.pages[page].join('\n');

AutoTableResult createTable(JsPdf d, Object options) =>
    autoTableCreateTable(d, autoTableParseInput(d, options));

List<List<Object?>> rows(int count, [int columns = 3]) => <List<Object?>>[
      for (int i = 0; i < count; i++)
        <Object?>[for (int c = 0; c < columns; c++) 'r${i}c$c'],
    ];

/// Records `JsPdf.text` calls through the `preProcessText` event.
List<Map<String, dynamic>> spyText(JsPdf doc) {
  final List<Map<String, dynamic>> calls = <Map<String, dynamic>>[];
  doc.events.subscribe('preProcessText', (List<dynamic> args) {
    final Map<String, dynamic> payload = args[0] as Map<String, dynamic>;
    calls.add(<String, dynamic>{
      'text': List<dynamic>.of(payload['text'] as List<dynamic>),
      'x': payload['x'],
      'y': payload['y'],
      'options':
          Map<String, dynamic>.of(payload['options'] as Map<String, dynamic>),
    });
  });
  return calls;
}

class FakeCss implements AutoTableCssElement {
  final Map<String, String> style;
  @override
  final AutoTableCssElement? parentElement;
  FakeCss(this.style, [this.parentElement]);
  @override
  String getStyle(String property) => style[property] ?? '';
}

void main() {
  setUp(() {
    autoTableLogger = null;
    autoTableSetDefaults(null);
  });

  // -------------------------------------------------------------------------
  // Upstream: testAutoTableText.ts
  // -------------------------------------------------------------------------
  group('autoTableText', () {
    test('passes textOptions to doc.text for simple text', () {
      final JsPdf doc = JsPdf();
      final List<Map<String, dynamic>> calls = spyText(doc);
      autoTableText(doc, 'Test Text', 10, 10, <String, dynamic>{
        'textOptions': <String, dynamic>{'isInputVisual': true},
      });
      expect(calls, hasLength(1));
      expect(calls[0]['text'], <String>['Test Text']);
      expect(calls[0]['options']['isInputVisual'], isTrue);
    });

    test('passes textOptions to doc.text for justified text', () {
      final JsPdf doc = JsPdf();
      final List<Map<String, dynamic>> calls = spyText(doc);
      doc.autoTableText(
          'Test Text',
          10,
          10,
          const AutoTableTextStyles(
            halign: 'justify',
            maxWidth: 50,
            textOptions: AutoTableTextOptions(isInputRtl: true),
          ));
      expect(calls, hasLength(1));
      expect(calls[0]['options']['maxWidth'], 50);
      expect(calls[0]['options']['align'], 'justify');
      expect(calls[0]['options']['isInputRtl'], isTrue);
    });

    test('multiline right aligned text is drawn line by line', () {
      final JsPdf doc = JsPdf();
      final List<Map<String, dynamic>> calls = spyText(doc);
      autoTableText(
          doc,
          <String>['Erste Zeile', 'Zweite Zeile'],
          100,
          20,
          <String, dynamic>{
            'halign': 'right',
            'textOptions': <String, dynamic>{'isOutputRtl': true},
          });
      expect(calls, hasLength(2));
      expect(calls[0]['text'], <String>['Erste Zeile']);
      expect(calls[1]['text'], <String>['Zweite Zeile']);
      expect(calls[0]['options']['isOutputRtl'], isTrue);
      // Right aligned: the end of each line is at x = 100.
      final double fontSize = doc.getFontSize() / doc.scaleFactor;
      expect(
          (calls[0]['x'] as num) +
              doc.getStringUnitWidth('Erste Zeile') * fontSize,
          closeTo(100, 1e-9));
      expect((calls[1]['y'] as num) > (calls[0]['y'] as num), isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // Upstream: testCssParser.ts
  // -------------------------------------------------------------------------
  group('css parser', () {
    const double pxScaleFactor = 96 / 72;

    test('normal styles', () {
      final FakeCss element = FakeCss(<String, String>{
        'font-family': 'Times',
        'border-color': 'rgba(0, 0, 0, 0)',
        'font-style': 'italic',
        'font-weight': 'bold',
        'background-color': 'rgba(240, 255, 255, 1)',
        'color': 'rgb(50, 50, 50)',
        'text-align': 'center',
        'vertical-align': 'top',
        'font-size': '16px',
        'padding-top': '5px',
        'padding-left': '5px',
        'padding-right': '5px',
        'padding-bottom': '5px',
        'border-top-width': '2px',
        'border-bottom-width': '2px',
        'border-left-width': '2px',
        'border-right-width': '2px',
      });
      final Map<String, Object?> styles =
          autoTableParseCss(<String>[], element, 1);
      expect(styles['fillColor'], <int>[240, 255, 255]);
      expect(styles['halign'], 'center');
      expect(styles['valign'], 'top');
      expect((styles['cellPadding']! as AutoTableMarginPadding).top,
          5 / pxScaleFactor);
      expect(styles['lineWidth'], 2 / pxScaleFactor);
      expect(styles['fontSize'], 16 / pxScaleFactor);
      expect(styles['fontStyle'], 'bolditalic');
      expect(styles['textColor'], <int>[50, 50, 50]);
      expect(styles.containsKey('font'), isFalse);
      expect(autoTableParseCss(<String>['times'], element, 1)['font'], 'times');
    });

    test('individual border sides', () {
      const double scaleFactor = 2;
      final FakeCss element = FakeCss(<String, String>{
        'border-right-width': '2px',
        'border-bottom-width': '3px',
        'border-left-width': '4px',
        'border-bottom-color': 'rgb(1, 2, 3)',
      });
      final Map<String, Object?> styles =
          autoTableParseCss(<String>[], element, scaleFactor);
      expect(
        styles['lineWidth'],
        const AutoTableLineWidths(
          top: 0,
          right: 2 / pxScaleFactor / scaleFactor,
          bottom: 3 / pxScaleFactor / scaleFactor,
          left: 4 / pxScaleFactor / scaleFactor,
        ),
      );
      expect(styles.containsKey('lineColor'), isFalse,
          reason: 'right side is used and has no color');
    });

    test('minimal styles', () {
      final Map<String, Object?> styles =
          autoTableParseCss(<String>[], FakeCss(<String, String>{}), 1);
      expect(styles['fillColor'], isNull);
      expect(styles['halign'], isNull);
      expect(styles['valign'], isNull);
      expect((styles['cellPadding']! as AutoTableMarginPadding).top, 0);
      expect(styles['fontStyle'], isNull);
    });

    test('transparent color is resolved from the parent', () {
      final FakeCss parent =
          FakeCss(<String, String>{'background-color': 'rgb(10, 20, 30)'});
      final FakeCss cell = FakeCss(
          <String, String>{'background-color': 'rgba(0, 0, 0, 0)'}, parent);
      expect(autoTableParseCss(<String>[], cell, 1)['fillColor'],
          <int>[10, 20, 30]);
    });
  });

  // -------------------------------------------------------------------------
  // Upstream: testEllipsize.ts
  // -------------------------------------------------------------------------
  group('ellipsize', () {
    test('ellipsize string', () {
      final AutoTableDocHandler doc = AutoTableDocHandler(JsPdf());
      const List<String> text = <String>['lorem ipsum'];
      String str =
          autoTableEllipsize(text, 0, <String, Object?>{}, doc, '...')[0];
      expect(str.length < 5, isTrue);
      expect(str.endsWith('...'), isTrue);
      str = autoTableEllipsize(text, 100, <String, Object?>{}, doc, '...')[0];
      expect(str.length, 11);
    });

    test('ellipsize string array', () {
      final AutoTableDocHandler doc = AutoTableDocHandler(JsPdf());
      const List<String> text = <String>['lorem ipsum', 'lorem ipsum ipsum'];
      List<String> str =
          autoTableEllipsize(text, 0, <String, Object?>{}, doc, '...');
      expect(str[0].length < 5, isTrue);
      expect(str[1].length < 5, isTrue);
      expect(str[0].endsWith('...'), isTrue);
      expect(str[1].endsWith('...'), isTrue);
      str = autoTableEllipsize(text, 100, <String, Object?>{}, doc, '...');
      expect(str[0].length, 11);
      expect(str[1].length, 17);
    });
  });

  // -------------------------------------------------------------------------
  // Upstream: testHtmlParser.ts (markup instead of a DOM)
  // -------------------------------------------------------------------------
  group('html parser', () {
    AutoTableHtmlContent parse(String html, {bool hidden = false}) =>
        autoTableParseHtml(AutoTableDocHandler(JsPdf()), html,
            includeHiddenHtml: hidden)!;

    test('full table', () {
      final AutoTableHtmlContent res = parse(
          '<table><tbody><tr><td><p>test</p></td><td><p>test</p></td></tr>'
          '</tbody><thead><tr><td><p>test</p></td></tr></thead>'
          '<tfoot><tr><td><p>test</p></td></tr></tfoot></table>');
      expect(res.head[0].cells, isNotEmpty);
      expect(res.body[0].cells.length, 2);
      expect(res.foot[0].cells, isNotEmpty);
      expect(res.body[0].cells[0].content, 'test');
    });

    test('hidden content', () {
      const String html = '<table>'
          '<thead><tr><td style="display: none"><p>test</p></td></tr></thead>'
          '<tbody><tr><td style="display:none"><p>test</p></td>'
          '<td><p>test</p></td></tr></tbody>'
          '<tfoot><tr><td hidden><p>test</p></td></tr></tfoot></table>';
      final AutoTableHtmlContent res = parse(html);
      expect(res.head, isEmpty);
      expect(res.body, hasLength(1));
      expect(res.body[0].cells, hasLength(1));
      expect(res.foot, isEmpty);
      final AutoTableHtmlContent all = parse(html, hidden: true);
      expect(all.head, hasLength(1));
      expect(all.body[0].cells, hasLength(2));
    });

    test('empty table', () {
      final AutoTableHtmlContent res = parse('<table></table>');
      expect(res.head, isEmpty);
      expect(res.body, isEmpty);
      expect(res.foot, isEmpty);
    });

    test('autoTableHtmlToJson', () {
      final AutoTableHtmlJson res = autoTableHtmlToJson(
          JsPdf(),
          '<table><tbody><tr><td>body</td><td>body 2</td></tr></tbody>'
          '<thead><tr><td>head</td><th>th</th></tr></thead></table>')!;
      expect(res.data[0].cells.length, 2);
      expect(res.columns.length, 2);
      expect(res.data[0].cells[0].content, 'body');
      expect(res.columns[0], 'head');
    });

    test('autoTableHtmlToJson works with tables without head', () {
      final AutoTableHtmlJson res = JsPdf().autoTableHtmlToJson(
          '<table><tr><td>body</td><td>body 2</td></tr></table>')!;
      expect(res.data[0].cells.length, 2);
      expect(res.data[0].cells[0].content, 'body');
      expect(res.columns, isEmpty);
    });

    test('tolerant markup: implicit end tags, entities, br, spans', () {
      final AutoTableHtmlContent res = parse('''
        <TABLE border=1>
          <!-- comment -->
          <thead><tr><th colspan="2">A &amp; B<th>C
          <tbody>
            <tr><td rowspan=2>x<td>Line 1<BR/>Line   2 <b>bold</b><td>&eacute;&nbsp;&#65;
            <tr><td>y<td><table><tr><td>nested</td></tr></table>
        </table>''');
      expect(res.head, hasLength(1));
      expect(res.head[0].cells.map((AutoTableCellDef c) => c.content),
          <String>['A & B', 'C']);
      expect(res.head[0].cells[0].colSpan, 2);
      expect(res.body, hasLength(2));
      expect(res.body[0].cells[0].rowSpan, 2);
      expect(res.body[0].cells[1].content, 'Line 1\nLine 2 bold');
      expect(res.body[0].cells[2].content, 'é A');
      expect(res.body[1].cells.length, 2);
      expect(res.body[1].cells[1].content, 'nested');
    });

    test('non browser selector input yields an empty table', () {
      // Upstream "non browser" input parser test.
      final JsPdf d = JsPdf();
      final AutoTableResult res =
          createTable(d, <String, dynamic>{'html': '#table'});
      expect(res.body, isEmpty);
    });

    test('useCss reads inline styles', () {
      final JsPdf doc = JsPdf();
      final AutoTableResult table = createTable(doc, <String, dynamic>{
        'useCss': true,
        'html': '<table style="color:#333"><tr>'
            '<td style="background:#ff0000; font-weight:bold; '
            'text-align:right; border:2px solid blue; padding:4px 8px; '
            'font-family: Courier">a</td><td>b</td></tr></table>',
      });
      final AutoTableCellStyles a = table.body[0].cells[0]!.styles;
      final AutoTableCellStyles b = table.body[0].cells[1]!.styles;
      expect(a.fillColor, <int>[255, 0, 0]);
      expect(a.textColor, <int>[51, 51, 51]);
      expect(a.fontStyle, 'bold');
      expect(a.halign, 'right');
      expect(a.valign, 'middle');
      expect(a.font, 'courier');
      expect(a.lineColor, <int>[0, 0, 255]);
      expect(a.lineWidth, closeTo(2 / (96 / 72) / doc.scaleFactor, 1e-12));
      final AutoTableMarginPadding p = autoTableParseSpacing(a.cellPadding, 0);
      expect(p.left, closeTo(8 / (96 / (72 / doc.scaleFactor)), 1e-12));
      expect(p.top, closeTo(4 / (96 / (72 / doc.scaleFactor)), 1e-12));
      expect(b.fillColor, false, reason: 'plain theme, transparent');
      expect(b.lineWidth, 0, reason: 'border without style is 0px');
      expect(a.fontSize, closeTo(12, 1e-9), reason: '16px default');
      expect(table.settings.theme, 'plain');
    });
  });

  // -------------------------------------------------------------------------
  // Upstream: testInputParser.ts
  // -------------------------------------------------------------------------
  group('input parser', () {
    test('array input', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'head': <List<String>>[
          <String>['test', 'test'],
        ],
        'body': <List<String>>[
          <String>['test', 'test'],
          <String>['test', 'test'],
        ],
      });
      expect(table.head.length, 1);
      expect(table.body.length, 2);
      expect(table.foot.length, 0);
      expect(table.head[0].cells.keys.length, 2);
      expect(table.head[0].cells[0]!.text, <String>['test']);
      expect(table.head[0].cells[0]!.minWidth > 0, isTrue);
    });

    test('minReadableWidth', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'head': <List<String>>[
          <String>['aaaa', 'aa', 'aaa'],
        ],
        'body': <List<String>>[
          <String>['a', 'a', 'a'],
        ],
      });
      final List<AutoTableColumn> cols = table.columns;
      expect(table.body[0].cells[0]!.minReadableWidth > 0, isTrue);
      expect(cols[0].minReadableWidth > cols[1].minReadableWidth, isTrue);
      expect(cols[1].minReadableWidth < cols[2].minReadableWidth, isTrue);
    });

    test('object input', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'head': <Map<String, String>>[
          <String, String>{
            'id': 'ID',
            'name': 'Name',
            'email': 'Email',
            'city': 'City',
            'expenses': 'Expenses',
          },
        ],
      });
      expect(table.head[0].cells['id']!.text, <String>['ID']);
      expect(table.head[0].cells[0]!.text, <String>['ID']);
    });

    test('object cell input', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'head': <List<Object>>[
          <Object>[
            <String, dynamic>{'content': 'test'},
            'test 2',
          ],
        ],
        'body': <List<String>>[
          <String>['body', 'test'],
          <String>['test', 'test'],
        ],
      });
      expect(table.head[0].cells[0]!.text, <String>['test']);
      expect(table.head[0].cells[1]!.text, <String>['test 2']);
      expect(table.body[0].cells[0]!.text, <String>['body']);
    });

    test('rowspan input', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'body': <List<Object>>[
          <Object>[
            <String, dynamic>{'content': 'test', 'rowSpan': 2},
            'one',
          ],
          <Object>['two'],
        ],
      });
      expect(table.body[0].cells[0]!.text, <String>['test']);
      expect(table.body[1].cells[0], isNull);
      expect(table.body[0].cells[1]!.text, <String>['one']);
      expect(table.body[1].cells[1]!.text, <String>['two']);
    });

    test('rowspan input two', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'body': <List<Object>>[
          <Object>[
            'one',
            const AutoTableCellDef(content: 'test', rowSpan: 2),
          ],
          <Object>['two'],
        ],
      });
      expect(table.body[0].cells[0]!.text, <String>['one']);
      expect(table.body[0].cells[1]!.text, <String>['test']);
      expect(table.body[1].cells[0]!.text, <String>['two']);
      expect(table.body[1].cells[1], isNull);
    });

    test('content is stringified like JavaScript', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'body': <List<Object?>>[
          <Object?>[1.0, 2.5, 0, false, null, 'a\nb'],
        ],
      });
      final AutoTableRow row = table.body[0];
      expect(row.cells[0]!.text, <String>['1']);
      expect(row.cells[1]!.text, <String>['2.5']);
      expect(row.cells[2]!.text, <String>['0']);
      expect(row.cells[3]!.text, <String>['false']);
      expect(row.cells[4]!.text, <String>['']);
      expect(row.cells[5]!.text, <String>['a', 'b']);
    });

    test('columns with dataKey generate head and foot', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'columns': <Object>[
          <String, dynamic>{'header': 'Name', 'dataKey': 'name', 'footer': 'F'},
          const AutoTableColumnDef(header: 'Age', dataKey: 'age'),
        ],
        'body': <Map<String, Object>>[
          <String, Object>{'age': 30, 'name': 'Ann'},
        ],
      });
      expect(table.head[0].cells['name']!.text, <String>['Name']);
      expect(table.head[0].cells[1]!.text, <String>['Age']);
      expect(table.foot[0].cells['name']!.text, <String>['F']);
      expect(table.body[0].cells[0]!.text, <String>['Ann']);
      expect(table.body[0].cells['age']!.text, <String>['30']);
    });

    test('invalid startY is ignored', () {
      final AutoTableInput input =
          autoTableParseInput(JsPdf(), <String, dynamic>{'startY': 'x'});
      expect(input.settings.startY, input.settings.margin.top);
    });

    test('settings defaults', () {
      final JsPdf doc = JsPdf();
      final AutoTableSettings s =
          autoTableParseInput(doc, <String, dynamic>{}).settings;
      expect(s.theme, 'striped');
      expect(s.margin.left, closeTo(40 / doc.scaleFactor, 1e-12));
      expect(s.showHead, 'everyPage');
      expect(s.showFoot, 'everyPage');
      expect(s.pageBreak, 'auto');
      expect(s.tableWidth, 'auto');
      expect(s.horizontalPageBreakBehaviour, 'afterAllRows');
      final AutoTableSettings s2 = autoTableParseInput(
          doc, <String, dynamic>{'showHead': false, 'showFoot': true}).settings;
      expect(s2.showHead, 'never');
      expect(s2.showFoot, 'everyPage');
    });
  });

  // -------------------------------------------------------------------------
  // Upstream: testRunning.ts
  // -------------------------------------------------------------------------
  group('runner', () {
    test('extension and top-level function', () {
      final JsPdf doc = JsPdf();
      expect(
          doc.autoTable(<String, dynamic>{
            'body': <List<String>>[
              <String>['cell'],
            ],
          }),
          same(doc));
      expect(
          autoTable(JsPdf(), <String, dynamic>{
            'body': <List<String>>[
              <String>['cell'],
            ],
          }),
          isA<JsPdf>());
    });

    test('add page in hook', () {
      final JsPdf doc = JsPdf();
      autoTable(doc, <String, dynamic>{
        'body': <List<String>>[
          <String>['test'],
        ],
        'willDrawCell': (AutoTableCellHookData data) {
          doc.addPage();
        },
      });
      expect(doc.getCurrentPageInfo().pageNumber, 2);
    });
  });

  // -------------------------------------------------------------------------
  // Upstream: testWidthCalculator.ts
  // -------------------------------------------------------------------------
  group('columns resizer', () {
    AutoTableColumn col(String key, double w, [double min = 0]) =>
        AutoTableColumn(key, null, 0)
          ..width = w
          ..wrappedWidth = w
          ..minWidth = min;

    test('shrink: one column - no min', () {
      final AutoTableColumn col1 = col('col1', 700);
      final double r = autoTableResizeColumns(
          <AutoTableColumn>[col1], -700, (AutoTableColumn c) => 0);
      expect(col1.width, 0);
      expect(r, 0);
    });

    test('shrink: one column - min', () {
      final AutoTableColumn col1 = col('col1', 700, 200);
      final double r = autoTableResizeColumns(
          <AutoTableColumn>[col1], -600, (AutoTableColumn c) => c.minWidth);
      expect(col1.width, 200);
      expect(r, -100);
    });

    test('shrink: two columns - no min', () {
      const double w1 = 1200, w2 = 400, r = -500;
      final AutoTableColumn col1 = col('col1', w1);
      final AutoTableColumn col2 = col('col2', w2);
      final double res = autoTableResizeColumns(
          <AutoTableColumn>[col1, col2], r, (AutoTableColumn c) => 0);
      expect(col1.width, w1 + r * (w1 / (w1 + w2)));
      expect(col2.width, w2 + r * (w2 / (w1 + w2)));
      expect(res, 0);
    });

    test('shrink: two columns - min', () {
      final AutoTableColumn col1 = col('col1', 1200, 900);
      final AutoTableColumn col2 = col('col2', 400, 100);
      final double res = autoTableResizeColumns(<AutoTableColumn>[col1, col2],
          -500, (AutoTableColumn c) => c.minWidth);
      expect(col1.width, 900);
      expect(col2.width, 200);
      expect(res, 0);
    });

    test('shrink: consistent distribution', () {
      final AutoTableColumn col1 = col('col1', 1200, 350);
      final AutoTableColumn col2 = col('col2', 400, 350);
      final AutoTableColumn col3 = col('col3', 1200, 350);
      final AutoTableColumn col4 = col('col4', 400, 350);
      double res = autoTableResizeColumns(
          <AutoTableColumn>[col1, col2, col3, col4],
          -500,
          (AutoTableColumn c) => c.minWidth);
      expect(res, 0);
      expect(col1.width, col3.width);
      expect(col2.width, col4.width);
      res = autoTableResizeColumns(<AutoTableColumn>[col1, col2, col4, col3],
          -500, (AutoTableColumn c) => c.minWidth);
      expect(res, 0);
      expect(col1.width, col3.width);
      expect(col2.width, col4.width);
    });

    test('grow: two columns - no min', () {
      const double w1 = 50, w2 = 60, r = 1000;
      final AutoTableColumn col1 = col('col1', w1);
      final AutoTableColumn col2 = col('col2', w2);
      final double res = autoTableResizeColumns(
          <AutoTableColumn>[col1, col2], r, (AutoTableColumn c) => 0);
      expect(col1.width.round(), (w1 + r * (w1 / (w1 + w2))).round());
      expect(col2.width.round(), (w2 + r * (w2 / (w1 + w2))).round());
      expect(res, 0);
    });

    test('grow: three columns - col1 min', () {
      const double w1 = 50, w2 = 60, w3 = 70, r = 1000;
      final AutoTableColumn col1 = col('col1', w1, 500);
      final AutoTableColumn col2 = col('col2', w2);
      final AutoTableColumn col3 = col('col3', w3);
      final double res = autoTableResizeColumns(
          <AutoTableColumn>[col1, col2, col3],
          r,
          (AutoTableColumn c) => c.minWidth);
      expect(col1.width, 500);
      expect(col2.width.round(),
          (w2 + (r - col1.minWidth + w1) * (w2 / (w2 + w3))).round());
      expect(col3.width.round(),
          (w3 + (r - col1.minWidth + w1) * (w3 / (w2 + w3))).round());
      expect(res, 0);
    });
  });

  // -------------------------------------------------------------------------
  // Layout and drawing
  // -------------------------------------------------------------------------
  group('drawing', () {
    test('3-page table repeats the head on every page', () {
      final JsPdf doc = JsPdf();
      final List<int> drawnPages = <int>[];
      doc.autoTable(<String, dynamic>{
        'head': <List<String>>[
          <String>['HeadA', 'HeadB', 'HeadC'],
        ],
        'body': rows(70),
        'didDrawPage': (AutoTableHookData data) =>
            drawnPages.add(data.pageNumber),
      });
      expect(doc.getNumberOfPages(), 3);
      for (int page = 1; page <= 3; page++) {
        expect(pageContent(doc, page), contains('(HeadA) Tj'),
            reason: 'head on page $page');
      }
      expect(pageContent(doc, 1), contains('(r0c0) Tj'));
      expect(pageContent(doc, 3), contains('(r69c2) Tj'));
      expect(drawnPages, <int>[1, 2, 3]);
      final AutoTableResult table = doc.lastAutoTable!;
      expect(table.pageNumber, 3);
      expect(table.startPageNumber, 1);
      expect(table.finalY, greaterThan(table.settings.margin.top));
      expect(table.finalY, lessThan(doc.getPageHeight()));
    });

    test('showHead firstPage / never and showFoot lastPage', () {
      final JsPdf doc = JsPdf();
      doc.autoTable(<String, dynamic>{
        'head': <List<String>>[
          <String>['HeadA'],
        ],
        'foot': <List<String>>[
          <String>['FootA'],
        ],
        'body': rows(60, 1),
        'showHead': 'firstPage',
        'showFoot': 'lastPage',
      });
      expect(doc.getNumberOfPages(), 2);
      expect(pageContent(doc, 1), contains('(HeadA)'));
      expect(pageContent(doc, 2), isNot(contains('(HeadA)')));
      expect(pageContent(doc, 1), isNot(contains('(FootA)')));
      expect(pageContent(doc, 2), contains('(FootA)'));

      final JsPdf doc2 = JsPdf();
      doc2.autoTable(<String, dynamic>{
        'head': <List<String>>[
          <String>['HeadA'],
        ],
        'body': rows(2, 1),
        'showHead': 'never',
      });
      expect(pageContent(doc2, 1), isNot(contains('(HeadA)')));
    });

    test('colSpan and rowSpan widths/heights', () {
      final JsPdf doc = JsPdf();
      final AutoTableResult table = createTable(doc, <String, dynamic>{
        'head': <List<Object>>[
          <Object>[
            <String, dynamic>{'content': 'Wide', 'colSpan': 2},
            'C',
          ],
        ],
        'body': <List<Object>>[
          <Object>[
            <String, dynamic>{'content': 'Tall', 'rowSpan': 2},
            'b1',
            'c1',
          ],
          <Object>['b2', 'c2'],
        ],
      });
      expect(table.columns, hasLength(3));
      final AutoTableCell wide = table.head[0].cells[0]!;
      expect(wide.colSpan, 2);
      expect(wide.width,
          closeTo(table.columns[0].width + table.columns[1].width, 1e-9));
      expect(table.head[0].cells[1], isNull);
      final AutoTableCell tall = table.body[0].cells[0]!;
      expect(tall.height,
          closeTo(table.body[0].height + table.body[1].height, 1e-9));
      expect(table.body[1].cells[0], isNull);
      expect(table.body[1].cells[1]!.text, <String>['b2']);

      drawAutoTable(doc, table);
      final String content = pageContent(doc, 1);
      expect(content, contains('(Wide) Tj'));
      expect(content, contains('(Tall) Tj'));
    });

    test('overflow ellipsize, hidden, function and linebreak', () {
      const String long = 'This is a very long text that does not fit';
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'body': <List<String>>[
          <String>[long, long, long, long],
        ],
        'columnStyles': <Object, Object>{
          0: <String, dynamic>{'overflow': 'ellipsize', 'cellWidth': 20},
          1: const AutoTableStyles(overflow: 'hidden', cellWidth: 20),
          2: <String, dynamic>{
            'cellWidth': 20,
            'overflow': (List<String> text, double width) => 'custom',
          },
          3: <String, dynamic>{'cellWidth': 20},
        },
      });
      final AutoTableRow row = table.body[0];
      expect(row.cells[0]!.text, hasLength(1));
      expect(row.cells[0]!.text[0], endsWith('...'));
      expect(row.cells[0]!.text[0].length, lessThan(long.length));
      expect(row.cells[1]!.text[0].endsWith('...'), isFalse);
      expect(row.cells[1]!.text[0].length, lessThan(long.length));
      expect(row.cells[2]!.text, <String>['custom']);
      expect(row.cells[3]!.text.length, greaterThan(1));
      for (int c = 0; c < 4; c++) {
        expect(table.columns[c].width, 20);
      }
    });

    test('columnStyles by dataKey and by index; body only', () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'columns': <Object>[
          <String, dynamic>{'header': 'Id', 'dataKey': 'id'},
          <String, dynamic>{'header': 'Name', 'dataKey': 'name'},
        ],
        'body': <Map<String, Object>>[
          <String, Object>{'id': 1, 'name': 'A'},
          <String, Object>{'id': 2, 'name': 'B'},
        ],
        'columnStyles': <String, dynamic>{
          'id': <String, dynamic>{'halign': 'right', 'fillColor': 'red'},
          '1': <String, dynamic>{'fontStyle': 'italic'},
        },
      });
      expect(table.body[0].cells[0]!.styles.halign, 'right');
      expect(table.body[1].cells[0]!.styles.fillColor, 'red',
          reason: 'column styles override alternate rows');
      expect(table.body[0].cells[1]!.styles.fontStyle, 'italic');
      expect(table.head[0].cells[0]!.styles.halign, 'left');
      expect(table.head[0].cells[1]!.styles.fontStyle, 'bold');
    });

    test(
        'style precedence: theme < styles < section < alternate < column < cell',
        () {
      final AutoTableResult table = createTable(JsPdf(), <String, dynamic>{
        'theme': 'grid',
        'styles': <String, dynamic>{'fontSize': 8, 'textColor': 1},
        'bodyStyles': <String, dynamic>{'textColor': 2},
        'alternateRowStyles': <String, dynamic>{'fillColor': 3},
        'columnStyles': <int, Object>{
          1: const AutoTableStyles(fillColor: 4),
        },
        'body': <List<Object>>[
          <Object>[
            'a',
            'b',
            <String, dynamic>{
              'content': 'c',
              'styles': <String, dynamic>{'fillColor': null},
            },
          ],
          <Object>['d', 'e', 'f'],
        ],
      });
      final AutoTableRow r0 = table.body[0];
      expect(r0.cells[0]!.styles.fontSize, 8);
      expect(r0.cells[0]!.styles.textColor, 2);
      expect(r0.cells[0]!.styles.fillColor, 3);
      expect(r0.cells[0]!.styles.lineWidth, 0.1);
      expect(r0.cells[1]!.styles.fillColor, 4);
      expect(r0.cells[2]!.styles.fillColor, isNull);
      expect(table.body[1].cells[0]!.styles.fillColor, 255);
    });

    test('hooks: order and data', () {
      final JsPdf doc = JsPdf();
      final List<String> events = <String>[];
      AutoTableSettings? settings;
      doc.autoTable(AutoTableOptions(
        tableId: 'tbl',
        head: const <List<String>>[
          <String>['H1', 'H2'],
        ],
        body: const <List<String>>[
          <String>['a', 'b'],
        ],
        didParseCell: (AutoTableCellHookData d) {
          events.add('parse:${d.section}:${d.row.index}:${d.column.index}');
          expect(d.cursor, isNull);
          expect(d.doc, same(doc));
          expect(d.table.id, 'tbl');
          settings = d.settings;
          if (d.section == 'body' && d.column.index == 1) {
            d.cell.text = <String>['changed'];
            d.cell.styles.textColor = <int>[255, 0, 0];
          }
          return null;
        },
        willDrawCell: (AutoTableCellHookData d) {
          events.add('will:${d.section}:${d.column.index}');
          expect(d.cursor, isNotNull);
          expect(d.cell.x, d.cursor!.x);
          expect(d.cell.y, d.cursor!.y);
          // Skip drawing the first body cell.
          return !(d.section == 'body' && d.column.index == 0);
        },
        didDrawCell: (AutoTableCellHookData d) {
          events.add('did:${d.section}:${d.column.index}');
          return null;
        },
        willDrawPage: (AutoTableHookData d) {
          events.add('willPage:${d.pageNumber}');
          return null;
        },
        didDrawPage: (AutoTableHookData d) {
          events.add('didPage:${d.pageNumber}');
          return null;
        },
      ));
      expect(events, <String>[
        'parse:head:0:0',
        'parse:head:0:1',
        'parse:body:0:0',
        'parse:body:0:1',
        'willPage:1',
        'will:head:0',
        'did:head:0',
        'will:head:1',
        'did:head:1',
        'will:body:0',
        'will:body:1',
        'did:body:1',
        'didPage:1',
      ]);
      expect(settings, isNotNull);
      final String content = pageContent(doc, 1);
      expect(content, contains('(changed) Tj'));
      expect(content, isNot(contains('(a) Tj')));
      expect(content, contains('1. 0. 0. rg'));
    });

    test('didDrawPage runs once per page with the live cursor', () {
      final JsPdf doc = JsPdf();
      final List<int> docPages = <int>[];
      final List<double> cursorY = <double>[];
      autoTable(doc, <String, dynamic>{
        'body': rows(120, 2),
        'willDrawPage': (AutoTableHookData d) {
          d.doc.setFontSize(18);
          d.doc.text('Report', 14, 15);
        },
        'didDrawPage': (AutoTableHookData d) {
          docPages.add(d.doc.getCurrentPageInfo().pageNumber);
          cursorY.add(d.cursor!.y);
          d.doc.text('Page ${d.pageNumber}', 14, d.doc.getPageHeight() - 5);
        },
      });
      final int pages = doc.getNumberOfPages();
      expect(pages, greaterThanOrEqualTo(3));
      expect(docPages, <int>[for (int i = 1; i <= pages; i++) i]);
      for (int p = 1; p <= pages; p++) {
        expect(pageContent(doc, p), contains('(Page $p) Tj'));
        expect(pageContent(doc, p), contains('(Report) Tj'));
      }
      expect(cursorY.last, doc.lastAutoTable!.finalY);
      // The font size used by the hooks is reset to the user's one at the end.
      expect(doc.getFontSize(), 16);
    });

    test('Map options are equivalent to typed options', () {
      final JsPdf a = JsPdf();
      final JsPdf b = JsPdf();
      a.autoTable(<String, dynamic>{
        'head': <List<String>>[
          <String>['Name', 'Value'],
        ],
        'body': <List<Object>>[
          <Object>['x', 1],
          <Object>[
            <String, dynamic>{
              'content': 'y',
              'colSpan': 2,
              'styles': <String, dynamic>{'halign': 'center'},
            },
          ],
        ],
        'startY': 70,
        'theme': 'grid',
        'margin': <String, dynamic>{'horizontal': 10},
        'styles': <String, dynamic>{
          'cellPadding': <String, dynamic>{'top': 2, 'left': 3},
          'lineColor': <int>[10, 20, 30],
        },
        'headStyles': <String, dynamic>{'fillColor': '#336699'},
        'columnStyles': <String, dynamic>{
          '1': <String, dynamic>{'halign': 'right', 'cellWidth': 30},
        },
        'tableLineWidth': 0.5,
        'tableLineColor': 0,
      });
      b.autoTable(const AutoTableOptions(
        head: <List<String>>[
          <String>['Name', 'Value'],
        ],
        body: <List<Object>>[
          <Object>['x', 1],
          <Object>[
            AutoTableCellDef(
              content: 'y',
              colSpan: 2,
              styles: AutoTableStyles(halign: 'center'),
            ),
          ],
        ],
        startY: 70,
        theme: 'grid',
        margin: AutoTableSpacing(horizontal: 10),
        styles: AutoTableStyles(
          cellPadding: AutoTableSpacing(top: 2, left: 3),
          lineColor: <int>[10, 20, 30],
        ),
        headStyles: AutoTableStyles(fillColor: '#336699'),
        columnStyles: <Object, Object?>{
          1: AutoTableStyles(halign: 'right', cellWidth: 30),
        },
        tableLineWidth: 0.5,
        tableLineColor: 0,
      ));
      expect(pageContent(a, 1), pageContent(b, 1));
      expect(a.lastAutoTable!.finalY, b.lastAutoTable!.finalY);
      expect(a.lastAutoTable!.columns[1].width, 30);
    });

    test('lastAutoTable.finalY and automatic startY of the next table', () {
      final JsPdf doc = JsPdf();
      expect(doc.lastAutoTable, isNull);
      doc.autoTable(<String, dynamic>{
        'body': rows(3),
        'startY': 30,
      });
      final AutoTableResult first = doc.lastAutoTable!;
      final double expected = 30 +
          first.body
              .fold<double>(0, (double s, AutoTableRow r) => s + r.height);
      expect(first.finalY, closeTo(expected, 1e-9));
      doc.autoTable(<String, dynamic>{'body': rows(1)});
      final AutoTableResult second = doc.lastAutoTable!;
      expect(second.settings.startY,
          closeTo(first.finalY! + 20 / doc.scaleFactor, 1e-9));
      doc.lastAutoTable = null;
      expect(doc.lastAutoTable, isNull);
    });

    test('pageBreak always and avoid; rowPageBreak avoid', () {
      final JsPdf doc = JsPdf();
      doc.autoTable(<String, dynamic>{
        'body': rows(1),
        'pageBreak': 'always',
      });
      expect(doc.getNumberOfPages(), 2);
      expect(doc.lastAutoTable!.startPageNumber, 2);

      final JsPdf doc2 = JsPdf();
      doc2.autoTable(<String, dynamic>{
        'body': rows(10),
        'startY': 250,
        'pageBreak': 'avoid',
      });
      expect(doc2.getNumberOfPages(), 2);
      expect(pageContent(doc2, 1), isNot(contains('(r0c0)')));

      // A tall row that does not fit is moved to the next page entirely.
      final JsPdf doc3 = JsPdf();
      final String tall = List<String>.filled(30, 'line').join('\n');
      doc3.autoTable(<String, dynamic>{
        'body': <List<String>>[
          <String>[tall],
        ],
        'startY': 200,
        'rowPageBreak': 'avoid',
      });
      expect(doc3.getNumberOfPages(), 2);
      expect(pageContent(doc3, 1), isNot(contains('(line)')));

      // With rowPageBreak auto the row is split across pages.
      final JsPdf doc4 = JsPdf();
      doc4.autoTable(<String, dynamic>{
        'body': <List<String>>[
          <String>[tall],
        ],
        'startY': 200,
      });
      expect(doc4.getNumberOfPages(), 2);
      expect(pageContent(doc4, 1), contains('(line)'));
      expect(pageContent(doc4, 2), contains('(line)'));
    });

    test('tableWidth wrap and number', () {
      final JsPdf doc = JsPdf();
      final AutoTableResult wrap = createTable(doc, <String, dynamic>{
        'body': <List<String>>[
          <String>['a', 'b'],
        ],
        'tableWidth': 'wrap',
      });
      final double sum = wrap.columns
          .fold<double>(0, (double s, AutoTableColumn c) => s + c.width);
      expect(sum, closeTo(wrap.getWidth(doc.getPageWidth()), 1e-9));
      expect(sum, lessThan(40));

      final AutoTableResult fixed = createTable(doc, <String, dynamic>{
        'body': <List<String>>[
          <String>['a', 'b'],
        ],
        'tableWidth': 100,
      });
      expect(
          fixed.columns
              .fold<double>(0, (double s, AutoTableColumn c) => s + c.width),
          closeTo(100, 1e-9));
    });

    test('per-side lineWidth draws individual borders', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      doc.autoTable(<String, dynamic>{
        'theme': 'plain',
        'body': <List<String>>[
          <String>['a'],
        ],
        'styles': <String, dynamic>{
          'lineWidth': <String, dynamic>{'bottom': 2, 'left': 1},
          'lineColor': <int>[255, 0, 0],
        },
      });
      final String content = pageContent(doc, 1);
      expect(RegExp(r'\n2\.? w').hasMatch('\n$content'), isTrue);
      expect(content, contains('1. 0. 0. RG'));
      expect(RegExp(r' l\nS').allMatches(content).length, 2);
    });

    test('grid theme strokes cells; table border', () {
      final JsPdf doc = JsPdf();
      doc.autoTable(<String, dynamic>{
        'theme': 'grid',
        'body': rows(2, 2),
        'tableLineWidth': 1,
        'tableLineColor': <int>[0, 0, 255],
      });
      final String content = pageContent(doc, 1);
      expect(RegExp(r're\nB').allMatches(content).length, 4,
          reason: 'fill and stroke each body cell');
      expect(content, contains('0. 0. 1. RG'));
    });

    test('horizontalPageBreak splits columns and repeats a column', () {
      final JsPdf doc = JsPdf();
      final List<String> header = <String>[
        for (int c = 0; c < 12; c++) 'Column header number $c',
      ];
      doc.autoTable(<String, dynamic>{
        'head': <List<String>>[header],
        'body': rows(3, 12),
        'horizontalPageBreak': true,
        'horizontalPageBreakRepeat': 0,
      });
      final int pages = doc.getNumberOfPages();
      expect(pages, greaterThan(1));
      for (int p = 1; p <= pages; p++) {
        expect(pageContent(doc, p), contains('(r0c0) Tj'),
            reason: 'repeated column on page $p');
      }
      expect(pageContent(doc, pages), contains('(r2c11) Tj'));
      expect(pageContent(doc, 1), isNot(contains('(r0c11) Tj')));

      final JsPdf doc2 = JsPdf();
      doc2.autoTable(<String, dynamic>{
        'head': <List<String>>[header],
        'body': rows(3, 12),
        'horizontalPageBreak': true,
        'horizontalPageBreakBehaviour': 'immediately',
      });
      expect(doc2.getNumberOfPages(), greaterThan(1));
    });

    test('global and per-document defaults', () {
      final JsPdf doc = JsPdf();
      final List<String> order = <String>[];
      autoTableSetDefaults(<String, dynamic>{
        'theme': 'grid',
        'headStyles': <String, dynamic>{'fontSize': 7},
        'didParseCell': (AutoTableCellHookData d) => order.add('global'),
      });
      doc.autoTableSetDefaults(<String, dynamic>{
        'styles': <String, dynamic>{'fontSize': 9},
        'didParseCell': (AutoTableCellHookData d) => order.add('document'),
      });
      final AutoTableResult table = createTable(doc, <String, dynamic>{
        'head': <List<String>>[
          <String>['h'],
        ],
        'body': <List<String>>[
          <String>['b'],
        ],
        'didParseCell': (AutoTableCellHookData d) => order.add('table'),
      });
      expect(table.settings.theme, 'grid');
      expect(table.head[0].cells[0]!.styles.fontSize, 7);
      expect(table.body[0].cells[0]!.styles.fontSize, 9);
      expect(order.take(3), <String>['global', 'document', 'table']);

      final AutoTableResult other =
          createTable(JsPdf(), <String, dynamic>{'body': rows(1)});
      expect(other.body[0].cells[0]!.styles.fontSize, 10);
      autoTableSetDefaults(null);
      expect(
          createTable(JsPdf(), <String, dynamic>{'body': rows(1)})
              .settings
              .theme,
          'striped');
    });

    test('html string table on the VM', () {
      final JsPdf doc = JsPdf();
      doc.autoTable(<String, dynamic>{
        'html': '''
          <table id="t">
            <thead><tr><th>Name</th><th>Price</th></tr></thead>
            <tbody>
              <tr><td>Apple</td><td>1.50</td></tr>
              <tr><td colspan="2">Total: 1.50</td></tr>
            </tbody>
            <tfoot><tr><td>F1</td><td>F2</td></tr></tfoot>
          </table>''',
      });
      final AutoTableResult table = doc.lastAutoTable!;
      expect(table.head, hasLength(1));
      expect(table.body, hasLength(2));
      expect(table.foot, hasLength(1));
      expect(table.columns, hasLength(2));
      expect(table.body[1].cells[0]!.colSpan, 2);
      expect(table.body[0].raw, isA<AutoTableHtmlNode>());
      expect(table.body[0].cells[0]!.raw, isA<AutoTableHtmlNode>());
      final String content = pageContent(doc, 1);
      for (final String s in <String>[
        'Name',
        'Apple',
        '1.50',
        'Total: 1.50',
        'F2'
      ]) {
        expect(content, contains('($s) Tj'));
      }
    });

    test('vertical and horizontal alignment positions', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(unit: 'pt'));
      final AutoTableResult table = createTable(doc, <String, dynamic>{
        'body': <List<Object>>[
          <Object>[
            <String, dynamic>{
              'content': 'x',
              'styles': <String, dynamic>{
                'halign': 'right',
                'valign': 'bottom',
                'minCellHeight': 50,
                'cellPadding': 4,
              },
            },
          ],
        ],
        'tableWidth': 100,
        'margin': 10,
        'startY': 10,
      });
      final AutoTableCell cell = table.body[0].cells[0]!;
      expect(cell.height, 50);
      cell
        ..x = 10
        ..y = 10;
      final AutoTablePos pos = cell.getTextPos();
      expect(pos.x, 106);
      expect(pos.y, 56);
    });

    test('margin and padding spacing parsing', () {
      AutoTableMarginPadding p(Object? v) => autoTableParseSpacing(v, 7);
      expect(p(null),
          AutoTableMarginPadding(top: 7, right: 7, bottom: 7, left: 7));
      expect(p(0), AutoTableMarginPadding(top: 7, right: 7, bottom: 7, left: 7),
          reason: 'JS `value || default`');
      expect(p(<num>[1, 2]),
          AutoTableMarginPadding(top: 1, right: 2, bottom: 1, left: 2));
      expect(p(<num>[1, 2, 3]),
          AutoTableMarginPadding(top: 1, right: 2, bottom: 3, left: 2));
      expect(p(<num>[1, 2, 3, 4]),
          AutoTableMarginPadding(top: 1, right: 2, bottom: 3, left: 4));
      expect(p(<num>[5]),
          AutoTableMarginPadding(top: 5, right: 5, bottom: 5, left: 5));
      expect(p(<String, num>{'top': 1, 'horizontal': 3}),
          AutoTableMarginPadding(top: 1, right: 3, bottom: 7, left: 3));
      expect(p(const AutoTableSpacing(vertical: 2, left: 1)),
          AutoTableMarginPadding(top: 2, right: 7, bottom: 2, left: 1));
    });

    test('custom font without bold falls back to an available style', () {
      final JsPdf doc = JsPdf();
      final AutoTableDocHandler handler = AutoTableDocHandler(doc);
      handler.applyStyles(<String, Object?>{
        'font': 'courier',
        'fontStyle': 'bold',
      }, true);
      expect(doc.getFont().fontName, 'courier');
      expect(doc.getFont().fontStyle, 'bold');
    });

    test('user styles are restored after drawing', () {
      final JsPdf doc = JsPdf();
      doc
        ..setFont('times', fontStyle: 'italic')
        ..setFontSize(13)
        ..setTextColor(1, 2, 3)
        ..setLineWidth(0.7);
      doc.autoTable(<String, dynamic>{'body': rows(2)});
      expect(doc.getFont().fontName, 'times');
      expect(doc.getFont().fontStyle, 'italic');
      expect(doc.getFontSize(), 13);
      expect(doc.getTextColor(), '#010203');
      expect(doc.getLineWidth(), 0.7);
    });
  });
}
