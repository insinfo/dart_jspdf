import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

/// Mapa `número do objeto → corpo` extraído do PDF gerado.
Map<int, String> _objects(String pdf) {
  final Map<int, String> result = <int, String>{};
  for (final RegExpMatch m
      in RegExp(r'(?:^|\n)(\d+) 0 obj\n([\s\S]*?)\nendobj').allMatches(pdf)) {
    result[int.parse(m.group(1)!)] = m.group(2)!;
  }
  return result;
}

/// Resolve `/Key n 0 R` em [body] para o corpo do objeto referenciado.
String _deref(Map<int, String> objs, String body, String key) {
  final RegExpMatch? m = RegExp('/$key (\\d+) 0 R').firstMatch(body);
  expect(m, isNotNull, reason: '/$key reference missing in:\n$body');
  final String? target = objs[int.parse(m!.group(1)!)];
  expect(target, isNotNull, reason: '/$key ${m.group(1)} 0 R unresolved');
  return target!;
}

List<int> _refs(String array) => RegExp(r'(\d+) 0 R')
    .allMatches(array)
    .map((RegExpMatch m) => int.parse(m.group(1)!))
    .toList();

String _acroForm(String pdf) {
  final Map<int, String> objs = _objects(pdf);
  final String catalog =
      objs.values.firstWhere((String b) => b.contains('/Type /Catalog'));
  return _deref(objs, catalog, 'AcroForm');
}

List<String> _fieldBodies(String pdf) {
  final Map<int, String> objs = _objects(pdf);
  final String form = _acroForm(pdf);
  final String fields =
      RegExp(r'/Fields \[([^\]]*)\]').firstMatch(form)!.group(1)!;
  return _refs(fields).map((int id) {
    expect(objs.containsKey(id), isTrue, reason: 'field $id unresolved');
    return objs[id]!;
  }).toList();
}

int? _ff(String body) {
  final RegExpMatch? m = RegExp(r'/Ff (\d+)').firstMatch(body);
  return m == null ? null : int.parse(m.group(1)!);
}

/// Verifica que cada entrada da xref aponta para `i 0 obj`.
void _expectValidXref(String pdf) {
  final RegExpMatch xref = RegExp(r'\nxref\n0 (\d+)\n').firstMatch(pdf)!;
  final int count = int.parse(xref.group(1)!);
  final List<String> lines =
      pdf.substring(xref.end).split('\n').take(count).toList();
  for (int i = 1; i < count; i++) {
    final int offset = int.parse(lines[i].substring(0, 10));
    expect(pdf.startsWith('$i 0 obj', offset), isTrue,
        reason: 'xref entry $i points to wrong offset');
  }
}

String _out(JsPdf doc) => doc.output() as String;

void main() {
  group('AcroFormUtils', () {
    test('bit helpers use 1-based PDF positions', () {
      expect(AcroFormUtils.setBitForPdf(0, 1), 1);
      expect(AcroFormUtils.setBitForPdf(0, 13), 4096);
      expect(AcroFormUtils.clearBitForPdf(4096, 13), 0);
      expect(AcroFormUtils.getBitForPdf(4, 3), 1);
      expect(AcroFormUtils.getBit(4, 2), 1);
    });

    test('escapes names and builds arrays', () {
      expect(AcroFormUtils.pdfEscapeName('a b#(c)'), 'a#20b#23#28c#29');
      expect(AcroFormUtils.arrayToPdfArray(<Object>[1, 2.5, '/On', 'a(b)']),
          r'[1 2.5 /On (a\(b\))]');
      expect(AcroFormUtils.pdfArrayToStringArray('[(a) (b c)]'),
          <String>['a', 'b c']);
    });

    test('namespace accessors create fields', () {
      expect(AcroForm.textField(), isA<AcroFormTextField>());
      expect(AcroForm.passwordField().password, isTrue);
      expect(AcroForm.editBox().edit, isTrue);
      expect(AcroForm.checkBox().caption, '3');
    });
  });

  group('AcroForm document structure', () {
    // Unlike jsPDF (which omits them), /AcroForm has a default /DA and the
    // /DR fonts, and text fields carry their /DA (required for variable
    // text by the PDF specification).
    test('catalog references /AcroForm with resolvable /Fields, /DA, /DR', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()
        ..rect = <num>[10, 10, 60, 10]
        ..fieldName = 'name'
        ..value = 'Hello world');
      final String pdf = _out(doc);
      final String form = _acroForm(pdf);
      expect(form, contains('/DA (/F1 0 Tf'));
      expect(form, matches(RegExp(r'/DR << /Font << /F1 \d+ 0 R')));
      final List<String> fields = _fieldBodies(pdf);
      expect(fields, hasLength(1));
      expect(fields.single, contains('/FT /Tx'));
      expect(fields.single, contains('/T (name)'));
      expect(fields.single, contains('/V (Hello world)'));
      expect(fields.single, contains('/Subtype /Widget'));
      expect(fields.single, contains('/DA (/F1 0 Tf'));
      _expectValidXref(pdf);
    });

    test('widget annotations are listed in the page /Annots', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()..rect = <num>[10, 10, 50, 10]);
      doc.addField(AcroFormCheckBox()..rect = <num>[10, 30, 5, 5]);
      final String pdf = _out(doc);
      final Map<int, String> objs = _objects(pdf);
      final String page =
          objs.values.firstWhere((String b) => b.contains('/Type /Page\n'));
      final String annots =
          RegExp(r'/Annots \[([^\]]*)\]').firstMatch(page)!.group(1)!;
      final List<int> ids = _refs(annots);
      expect(ids, hasLength(2));
      for (final int id in ids) {
        expect(objs[id], contains('/Subtype /Widget'));
      }
      expect(page, contains('/Type /Page'));
    });

    test('text field appearance stream is a Form XObject with the text', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()
        ..rect = <num>[10, 10, 80, 10]
        ..value = 'Some (text)');
      final String pdf = _out(doc);
      final Map<int, String> objs = _objects(pdf);
      final String field = _fieldBodies(pdf).single;
      final RegExpMatch ap = RegExp(r'/AP <</N (\d+) 0 R>>').firstMatch(field)!;
      final String xobj = objs[int.parse(ap.group(1)!)]!;
      expect(xobj, contains('/Subtype /Form'));
      expect(xobj, contains('/BBox [0 0 226.77 28.35]'));
      expect(xobj, contains(r'(Some \(text\)) Tj'));
      expect(xobj, contains('/Tx BMC'));
    });

    test('text field without value has no appearance stream', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()..rect = <num>[10, 10, 80, 10]);
      expect(_fieldBodies(_out(doc)).single, isNot(contains('/AP')));
    });

    test('password field masks the value in the appearance', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormPasswordField()
        ..rect = <num>[10, 10, 80, 10]
        ..value = 'secret');
      final String pdf = _out(doc);
      expect(pdf, contains('(******) Tj'));
      expect(_ff(_fieldBodies(pdf).single), 8192);
    });

    test('field flags are encoded for each option', () {
      final JsPdf doc = JsPdf();
      final AcroFormTextField multi = AcroFormTextField()
        ..rect = <num>[0, 0, 10, 10]
        ..multiline = true;
      final AcroFormTextField comb = AcroFormTextField()
        ..rect = <num>[0, 0, 10, 10]
        ..comb = true
        ..doNotScroll = true
        ..maxLength = 5;
      final AcroFormTextField ro = AcroFormTextField()
        ..rect = <num>[0, 0, 10, 10]
        ..readOnly = true
        ..required = true
        ..noExport = true;
      final AcroFormListBox list = AcroFormListBox()
        ..rect = <num>[0, 0, 10, 10]
        ..multiSelect = true
        ..setOptions(<String>['b', 'a']);
      final AcroFormComboBox combo = AcroFormComboBox()
        ..rect = <num>[0, 0, 10, 10]
        ..setOptions(<String>['b', 'a'])
        ..sort = true;
      final AcroFormEditBox edit = AcroFormEditBox()
        ..rect = <num>[0, 0, 10, 10];
      final AcroFormPushButton push = AcroFormPushButton()
        ..rect = <num>[0, 0, 10, 10]
        ..caption = 'OK';
      final AcroFormTextField hidden = AcroFormTextField()
        ..rect = <num>[0, 0, 10, 10]
        ..showWhenPrinted = false;
      for (final AcroFormField f in <AcroFormField>[
        multi,
        comb,
        ro,
        list,
        combo,
        edit,
        push,
        hidden,
      ]) {
        doc.addField(f);
      }
      final List<String> bodies = _fieldBodies(_out(doc));
      expect(_ff(bodies[0]), 4096);
      expect(_ff(bodies[1]), 16777216 + 8388608);
      expect(bodies[1], contains('/MaxLen 5'));
      expect(_ff(bodies[2]), 7);
      expect(_ff(bodies[3]), 2097152);
      expect(bodies[3], contains('/Opt [(b) (a)]'));
      expect(_ff(bodies[4]), 131072 + 524288);
      expect(bodies[4], contains('/Opt [(a) (b)]'));
      expect(_ff(bodies[5]), 131072 + 262144);
      expect(bodies[5], contains('/FT /Ch'));
      expect(_ff(bodies[6]), 65536);
      expect(bodies[6], contains('/CA (OK)'));
      expect(bodies[7], isNot(contains('/F 4')));
      expect(bodies[0], contains('/F 4'));
    });

    test('edit flag is ignored unless combo is set', () {
      final AcroFormListBox list = AcroFormListBox()..edit = true;
      expect(list.edit, isFalse);
      expect(list.fieldFlags, 0);
    });

    test('checkbox has ZapfDingbats appearances and on state', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormCheckBox()..rect = <num>[10, 10, 8, 8]);
      final String pdf = _out(doc);
      final Map<int, String> objs = _objects(pdf);
      final String field = _fieldBodies(pdf).single;
      expect(field, contains('/FT /Btn'));
      expect(field, contains('/V /On'));
      expect(field, contains('/AS /On'));
      expect(field, contains('/CA (3)'));
      expect(field, contains('/Q 1'));
      final RegExpMatch ap =
          RegExp(r'/N <</On (\d+) 0 R >>/D <</On (\d+) 0 R /Off (\d+) 0 R >>')
              .firstMatch(field)!;
      for (int g = 1; g <= 3; g++) {
        expect(objs[int.parse(ap.group(g)!)], contains('/Subtype /Form'));
      }
      final String zapfKey = doc.fontsByKey.values
          .firstWhere((PdfFont f) => f.fontName == 'zapfdingbats')
          .key;
      expect(objs[int.parse(ap.group(1)!)], contains('/$zapfKey '));
      expect(objs[int.parse(ap.group(1)!)], contains('(3) Tj'));
      expect(field, contains('/DA (/$zapfKey 0 Tf 0. g)'));
      expect(_acroForm(pdf), contains('/$zapfKey '));
    });

    test('checkbox style and checked toggles', () {
      final AcroFormCheckBox cb = AcroFormCheckBox()
        ..style = AcroFormCheckBoxStyle.cross
        ..checked = false;
      expect(cb.caption, '8');
      expect(cb.value, 'Off');
      expect(cb.appearanceState, 'Off');
    });

    test('radio group writes parent, kids and named appearances', () {
      final JsPdf doc = JsPdf();
      final AcroFormRadioButton group = AcroFormRadioButton()
        ..fieldName = 'choice'
        ..value = 'A';
      doc.addField(group);
      final AcroFormChildClass a = group.createOption('A')
        ..rect = <num>[10, 10, 8, 8]
        ..appearanceState = 'A';
      group.createOption('B').rect = <num>[20, 10, 8, 8];
      expect(a.caption, 'l');
      final String pdf = _out(doc);
      final Map<int, String> objs = _objects(pdf);
      // Unlike jsPDF, /Fields lists only root fields (PDF specification).
      final List<String> roots = _fieldBodies(pdf);
      expect(roots, hasLength(1), reason: 'kids are not top-level fields');
      final String parent = roots.single;
      expect(_ff(parent), 32768);
      expect(parent, contains('/T (choice)'));
      expect(parent, contains('/V /A'));
      expect(parent, isNot(contains('/Subtype /Widget')));
      final List<int> kids =
          _refs(RegExp(r'/Kids \[([^\]]*)\]').firstMatch(parent)!.group(1)!);
      expect(kids, hasLength(2));
      final String kidA = objs[kids[0]]!;
      final String kidB = objs[kids[1]]!;
      expect(_deref(objs, kidA, 'Parent'), parent);
      expect(kidA, contains('/AS /A'));
      expect(kidB, contains('/AS /Off'));
      expect(kidA, isNot(contains('/T (')));
      expect(kidA, matches(RegExp(r'/N <</A \d+ 0 R >>')));
      expect(kidB, matches(RegExp(r'/N <</B \d+ 0 R >>')));
      expect(kidA, matches(RegExp(r'/D <</Off \d+ 0 R /A \d+ 0 R >>')));
      final String on = objs[
          int.parse(RegExp(r'/N <</A (\d+) 0 R').firstMatch(kidA)!.group(1)!)]!;
      expect(on, contains(' c\n'));
      _expectValidXref(pdf);
    });

    test('radio setAppearance changes caption and streams', () {
      final JsPdf doc = JsPdf();
      final AcroFormRadioButton group = AcroFormRadioButton();
      doc.addField(group);
      group.createOption('X').rect = <num>[10, 10, 8, 8];
      group.createOption('Y').rect = <num>[20, 10, 8, 8];
      group.setAppearance(AcroFormAppearance.radioButton.cross);
      String pdf = _out(doc);
      expect(pdf, contains('/CA (8)'));
      expect(pdf, contains(' l\n'));
      group.setAppearance(AcroFormAppearance.radioButton.star);
      pdf = _out(doc);
      expect(pdf, contains('/CA (H)'));
      expect(pdf, contains('(H) Tj'));
      group.setAppearance(AcroFormAppearance.radioButton.square);
      expect(_out(doc), contains('(n) Tj'));
    });

    test('createOption requires the group to be added first', () {
      expect(() => AcroFormRadioButton().createOption('A'),
          throwsA(isA<StateError>()));
    });

    test('NeedAppearances and custom DA on the AcroForm dictionary', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()..rect = <num>[0, 0, 10, 10]);
      doc.acroFormDictionary
        ..needAppearances = true
        ..defaultAppearance = '/F2 12 Tf 0 g';
      final String form = _acroForm(_out(doc));
      expect(form, contains('/NeedAppearances true'));
      expect(form, contains('/DA (/F2 12 Tf 0 g)'));
    });

    test('fields on other pages are attached to that page', () {
      final JsPdf doc = JsPdf();
      doc.addPage();
      doc.addField(AcroFormTextField()..rect = <num>[10, 10, 40, 10]);
      final String pdf = _out(doc);
      final Map<int, String> objs = _objects(pdf);
      final List<String> pages = objs.values
          .where((String b) => b.startsWith('<</Type /Page\n'))
          .toList();
      expect(pages, hasLength(2));
      expect(pages[0], isNot(contains('/Annots')));
      expect(pages[1], contains('/Annots ['));
    });

    test('font size and color customize DA', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()
        ..rect = <num>[0, 0, 40, 10]
        ..fontName = 'courier'
        ..fontStyle = 'bold'
        ..fontSize = 12
        ..color = '#ff0000');
      final String key = doc.fontsByKey.values
          .firstWhere(
              (PdfFont f) => f.fontName == 'courier' && f.fontStyle == 'bold')
          .key;
      final String pdf = _out(doc);
      expect(
          _fieldBodies(pdf).single, contains('/DA (/$key 12 Tf 1. 0. 0. rg)'));
      expect(_acroForm(pdf), contains('/$key '));
    });
  });

  group('text layout (calculateX)', () {
    test('auto-fits font size to the field', () {
      final JsPdf doc = JsPdf();
      final AcroFormTextField small = AcroFormTextField()
        ..rect = <num>[0, 0, 30, 10]
        ..value = 'A rather long value that will not fit';
      final AcroFormTextField large = AcroFormTextField()
        ..rect = <num>[0, 0, 200, 10]
        ..value = 'Short';
      doc
        ..addField(small)
        ..addField(large);
      final AcroFormTextLayout s =
          AcroFormAppearance.calculateX(small, small.value!);
      final AcroFormTextLayout l =
          AcroFormAppearance.calculateX(large, large.value!);
      expect(s.fontSize, lessThan(l.fontSize));
      expect(l.fontSize, closeTo(50 / doc.scaleFactor, 1e-9));
      expect(s.text, contains('Tj'));
    });

    test('fixed font size is respected when it fits', () {
      final JsPdf doc = JsPdf();
      final AcroFormTextField f = AcroFormTextField()
        ..rect = <num>[0, 0, 100, 20]
        ..fontSize = 10
        ..value = 'Hello';
      doc.addField(f);
      expect(AcroFormAppearance.calculateX(f, 'Hello').fontSize, 10);
    });

    test('multiline splits into several lines', () {
      final JsPdf doc = JsPdf();
      final AcroFormTextField f = AcroFormTextField()
        ..rect = <num>[0, 0, 40, 40]
        ..multiline = true
        ..fontSize = 10
        ..value = 'one two three four five six seven eight';
      doc.addField(f);
      final AcroFormTextLayout r = AcroFormAppearance.calculateX(f, f.value!);
      expect('Tj'.allMatches(r.text).length, greaterThan(1));
      expect(r.text, contains('-12.00 Td'));
    });

    test('multiline honours explicit newlines', () {
      final JsPdf doc = JsPdf();
      final AcroFormTextField f = AcroFormTextField()
        ..rect = <num>[0, 0, 80, 40]
        ..multiline = true
        ..fontSize = 8;
      doc.addField(f);
      final AcroFormTextLayout r =
          AcroFormAppearance.calculateX(f, 'first\nsecond');
      expect(r.text, contains('(first) Tj'));
      expect(r.text, contains('(second) Tj'));
    });

    test('right and center alignment shift the start x', () {
      final JsPdf doc = JsPdf();
      final AcroFormTextField left = AcroFormTextField()
        ..rect = <num>[0, 0, 100, 10]
        ..fontSize = 10;
      final AcroFormTextField right = AcroFormTextField()
        ..rect = <num>[0, 0, 100, 10]
        ..fontSize = 10
        ..textAlign = 'right';
      doc
        ..addField(left)
        ..addField(right);
      final double lx = double.parse(
          AcroFormAppearance.calculateX(left, 'x').text.split(' ').first);
      final double rx = double.parse(
          AcroFormAppearance.calculateX(right, 'x').text.split(' ').first);
      expect(lx, 2);
      expect(rx, greaterThan(200));
      expect(right.quadding, 2);
    });

    test('text that never fits falls back to an ellipsis', () {
      final JsPdf doc = JsPdf();
      final AcroFormTextField f = AcroFormTextField()
        ..rect = <num>[0, 0, 0.5, 0.5]
        ..value = 'never fits';
      doc.addField(f);
      final AcroFormTextLayout r = AcroFormAppearance.calculateX(f, f.value!);
      expect(r.text, startsWith('(...) Tj'));
      expect(r.fontSize, 12);
    });
  });

  group('per-document state', () {
    test('output twice yields identical documents', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()
        ..rect = <num>[10, 10, 60, 10]
        ..value = 'v');
      doc.addField(AcroFormCheckBox()..rect = <num>[10, 30, 8, 8]);
      final AcroFormRadioButton group = AcroFormRadioButton();
      doc.addField(group);
      group.createOption('A').rect = <num>[10, 50, 8, 8];
      final String first = _out(doc);
      final String second = _out(doc);
      expect(second, first);
      expect('/AcroForm '.allMatches(second).length, 1);
      _expectValidXref(second);
    });

    test('fields added after an output are included in the next output', () {
      final JsPdf doc = JsPdf();
      doc.addField(AcroFormTextField()..rect = <num>[0, 0, 10, 10]);
      expect(_fieldBodies(_out(doc)), hasLength(1));
      doc.addField(AcroFormTextField()..rect = <num>[0, 20, 10, 10]);
      final String pdf = _out(doc);
      expect(_fieldBodies(pdf), hasLength(2));
      _expectValidXref(pdf);
    });

    test('auto generated field names are stable and per document', () {
      final JsPdf a = JsPdf();
      final JsPdf b = JsPdf();
      a.addField(AcroFormTextField()..rect = <num>[0, 0, 10, 10]);
      a.addField(AcroFormTextField()..rect = <num>[0, 0, 10, 10]);
      b.addField(AcroFormTextField()..rect = <num>[0, 0, 10, 10]);
      _out(a);
      final String pa = _out(a);
      final String pb = _out(b);
      expect(pa, contains('/T (FieldObject0)'));
      expect(pa, contains('/T (FieldObject1)'));
      expect(pa, isNot(contains('FieldObject2')));
      expect(pb, contains('/T (FieldObject0)'));
    });

    test('two documents do not share fields', () {
      final JsPdf a = JsPdf();
      final JsPdf b = JsPdf();
      final AcroFormTextField field = AcroFormTextField()
        ..rect = <num>[0, 0, 10, 10];
      a.addField(field);
      expect(_out(b), isNot(contains('/AcroForm')));
      expect(b.acroFormFields, isEmpty);
      expect(a.acroFormFields, <AcroFormField>[field]);
      expect(() => b.addField(field), throwsArgumentError);
    });

    test('document without fields has no /AcroForm', () {
      expect(_out(JsPdf()), isNot(contains('/AcroForm')));
    });

    test('strings are encrypted when the document is encrypted', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          encryption: PdfEncryptionOptions(userPassword: 'x')));
      doc.addField(AcroFormTextField()
        ..rect = <num>[0, 0, 40, 10]
        ..fieldName = 'plainname'
        ..value = 'plainvalue');
      final String pdf = _out(doc);
      expect(pdf, contains('/Encrypt'));
      expect(pdf, contains('/AcroForm'));
      expect(pdf, isNot(contains('plainname')));
      expect(pdf, isNot(contains('(plainvalue) Tj')));
    });
  });
}
