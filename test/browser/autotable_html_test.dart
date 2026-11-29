@TestOn('browser')
library;

import 'dart:html';

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

String pageContent(JsPdf doc, int page) => doc.internal.pages[page].join('\n');

TableElement fixture() {
  final TableElement table = TableElement()..id = 'autotable-fixture';
  final TableSectionElement head = table.createTHead();
  final TableRowElement headRow = head.addRow();
  headRow.addCell()
    ..text = 'Name'
    ..style.backgroundColor = 'rgb(255, 0, 0)'
    ..style.color = 'rgb(0, 0, 255)'
    ..style.fontWeight = 'bold'
    ..style.textAlign = 'center'
    ..style.border = '2px solid rgb(0, 128, 0)';
  headRow.addCell().text = 'Price';
  final TableSectionElement body = table.createTBody();
  final TableRowElement row1 = body.addRow();
  row1.addCell().setInnerHtml('Apple<br>  green   ');
  row1.addCell().text = '1.50';
  final TableRowElement hiddenRow = body.addRow()..style.display = 'none';
  hiddenRow.addCell().text = 'Hidden';
  hiddenRow.addCell().text = 'x';
  final TableRowElement row2 = body.addRow();
  row2.addCell()
    ..text = 'Total'
    ..colSpan = 2;
  document.body!.append(table);
  return table;
}

void main() {
  setUp(() => autoTableLogger = null);

  test('DOM table element with useCss', () {
    final TableElement table = fixture();
    addTearDown(table.remove);
    final JsPdf doc = JsPdf();
    doc.autoTable(<String, dynamic>{'html': table, 'useCss': true});
    final AutoTableResult result = doc.lastAutoTable!;
    expect(result.head, hasLength(1));
    expect(result.body, hasLength(2), reason: 'hidden row skipped');
    expect(result.body[0].cells[0]!.text, <String>['Apple', 'green']);
    expect(result.body[1].cells[0]!.colSpan, 2);
    expect(result.body[0].element, isA<TableRowElement>());
    expect(result.body[0].cells[0]!.raw, isA<TableCellElement>());

    final AutoTableCellStyles styles = result.head[0].cells[0]!.styles;
    expect(styles.fillColor, <int>[255, 0, 0]);
    expect(styles.textColor, <int>[0, 0, 255]);
    expect(styles.fontStyle, 'bold');
    expect(styles.halign, 'center');
    expect(styles.lineColor, <int>[0, 128, 0]);
    expect(styles.lineWidth, closeTo(2 / (96 / 72) / doc.scaleFactor, 1e-9));
    expect(result.settings.theme, 'plain');

    final String content = pageContent(doc, 1);
    expect(content, contains('(Price) Tj'));
    expect(content, contains('(Total) Tj'));
    expect(content, isNot(contains('(Hidden)')));
  });

  test('CSS selector, includeHiddenHtml and autoTableHtmlToJson', () {
    final TableElement table = fixture();
    addTearDown(table.remove);
    final JsPdf doc = JsPdf();
    doc.autoTable(<String, dynamic>{
      'html': '#autotable-fixture',
      'includeHiddenHtml': true,
    });
    expect(doc.lastAutoTable!.body, hasLength(3));
    expect(pageContent(doc, 1), contains('(Hidden) Tj'));

    final AutoTableHtmlJson json = doc.autoTableHtmlToJson(table)!;
    expect(json.columns, <Object?>['Name', 'Price']);
    expect(json.data, hasLength(2));
  });

  test('markup string and missing selector', () {
    final JsPdf doc = JsPdf();
    doc.autoTable(<String, dynamic>{
      'html': '<table><tr><td>m1</td><td>m2</td></tr></table>',
    });
    expect(pageContent(doc, 1), contains('(m2) Tj'));
    final AutoTableResult empty =
        createAutoTable(JsPdf(), <String, dynamic>{'html': '#does-not-exist'});
    expect(empty.body, isEmpty);
  });
}
