// Port of jsPDF test/specs/acroform.spec.js.
//
// JS property names map to the typed Dart API as follows:
// `Rect` → `rect`, `V`/`DV` → `pdfV`/`pdfDV`, `T` → `fieldName` (setter) /
// `pdfT` (getter), `FT` → `fieldType`, `Ff` → `fieldFlags`,
// `F` → `annotationFlags`, `Q` → `quadding`, `AS` → `pdfAS`,
// `Opt` → `pdfOpt`, `TI` → `topIndex`.
//
// Assertions that only exist because JS is dynamically typed (passing
// "invalid" strings to numeric setters, `addField(new Object())`,
// `arrayToPdfArray("notAnArray")`) cannot be expressed in Dart: the type
// system rejects them at compile time. They are left out with a comment.
//
// The integration tests compare the PDFs object by object with
// [acroFormDifference]: the port intentionally writes the default /DA and
// the /DR fonts on /AcroForm, keeps /DA on text fields and lists only root
// fields in /Fields, as the PDF specification requires (jsPDF omits them).
@TestOn('vm')
library;

import 'dart:math' as math;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'object_compare.dart';

Matcher _throwsMsg(String message) => throwsA(
      isA<ArgumentError>().having(
        (ArgumentError e) => e.message,
        'message',
        message,
      ),
    );

int _pow2(int n) => math.pow(2, n).toInt();

JsPdf _mmDoc() => JsPdf(
      const JsPdfOptions(
        orientation: 'p',
        unit: 'mm',
        format: 'a4',
        floatPrecision: 2,
      ),
    );

void main() {
  group('Module: Acroform Unit Test', () {
    // JS: setBit("invalid", 1) / setBit(0, "invalid") throw. Statically
    // impossible in Dart (int parameters).
    test('setBit', () {
      expect(AcroFormUtils.setBit(0, 0), 1);
      expect(AcroFormUtils.setBit(0, 1), 2);
      expect(AcroFormUtils.setBit(0, 2), 4);
    });

    test('getBit', () {
      expect(AcroFormUtils.getBit(1, 0), 1);
      expect(AcroFormUtils.getBit(2, 0), 0);
      expect(AcroFormUtils.getBit(2, 1), 1);
      expect(AcroFormUtils.getBit(4, 2), 1);
    });

    test('clearBit', () {
      expect(AcroFormUtils.clearBit(1, 0), 0);
      expect(AcroFormUtils.clearBit(2, 0), 2);
      expect(AcroFormUtils.clearBit(2, 1), 0);
      expect(AcroFormUtils.clearBit(4, 0), 4);
      expect(AcroFormUtils.clearBit(4, 1), 4);
      expect(AcroFormUtils.clearBit(4, 2), 0);
    });

    test('setBitForPdf', () {
      expect(AcroFormUtils.setBitForPdf(0, 1), 1);
      expect(AcroFormUtils.setBitForPdf(0, 2), 2);
      expect(AcroFormUtils.setBitForPdf(0, 3), 4);
    });

    test('getBitForPdf', () {
      expect(AcroFormUtils.getBitForPdf(1, 1), 1);
      expect(AcroFormUtils.getBitForPdf(2, 1), 0);
      expect(AcroFormUtils.getBitForPdf(2, 2), 1);
      expect(AcroFormUtils.getBitForPdf(4, 3), 1);
    });

    test('clearBitForPdf', () {
      expect(AcroFormUtils.clearBitForPdf(1, 1), 0);
      expect(AcroFormUtils.clearBitForPdf(2, 1), 2);
      expect(AcroFormUtils.clearBitForPdf(2, 2), 0);
      expect(AcroFormUtils.clearBitForPdf(4, 1), 4);
      expect(AcroFormUtils.clearBitForPdf(4, 2), 4);
      expect(AcroFormUtils.clearBitForPdf(4, 3), 0);
    });

    test('AcroFormField Rect, x, y, width, height', () {
      JsPdf(const JsPdfOptions(orientation: 'p', unit: 'pt', format: 'a4'));
      final AcroFormTextField textFieldRect = AcroFormTextField();
      textFieldRect.rect = <num>[50, 140, 30, 10];

      expect(textFieldRect.x, 50);
      expect(textFieldRect.y, 140);
      expect(textFieldRect.width, 30);
      expect(textFieldRect.height, 10);

      textFieldRect.x = 20;
      expect(textFieldRect.rect![0], 20);
      textFieldRect.y = 21;
      expect(textFieldRect.rect![1], 21);
      textFieldRect.width = 22;
      expect(textFieldRect.rect![2], 22);
      textFieldRect.height = 23;
      expect(textFieldRect.rect![3], 23);

      textFieldRect.rect = null;
      expect(textFieldRect.rect, isNull);
      expect(textFieldRect.x, 0);
      expect(textFieldRect.y, 0);
      expect(textFieldRect.width, 0);
      expect(textFieldRect.height, 0);
    });

    test('AcroFormField value', () {
      final AcroFormTextField formObject = AcroFormTextField();

      formObject.value = 'test1';
      expect(formObject.value, 'test1');
      expect(formObject.pdfV, '(test1)');

      formObject.value = '/test2';
      expect(formObject.value, '/test2');
      expect(formObject.pdfV, '(/test2)');

      formObject.pdfV = 'test3';
      expect(formObject.value, 'test3');
      expect(formObject.pdfV, '(test3)');

      formObject.pdfV = '(test4a)';
      expect(formObject.value, 'test4a');
      expect(formObject.pdfV, '(test4a)');

      formObject.value = formObject.value;
      formObject.value = formObject.value;
      formObject.value = formObject.value;
      expect(formObject.value, 'test4a');
      expect(formObject.pdfV, '(test4a)');

      formObject.value = '(test4b)';
      formObject.pdfV = formObject.pdfV;
      formObject.pdfV = formObject.pdfV;
      formObject.pdfV = formObject.pdfV;
      expect(formObject.value, '(test4b)');
      expect(formObject.pdfV, r'(\(test4b\))');

      formObject.value = '((test4b))';
      formObject.pdfV = formObject.pdfV;
      formObject.pdfV = formObject.pdfV;
      formObject.pdfV = formObject.pdfV;
      expect(formObject.value, '((test4b))');
      expect(formObject.pdfV, r'(\(\(test4b\)\))');

      final JsPdf doc = _mmDoc();
      final AcroFormRadioButton radioGroup = AcroFormRadioButton();
      radioGroup.pdfV = '/Test5';
      // JS: `radioGroup.Subtype = "Form"` is a no-op (getter-only property).
      doc.addField(radioGroup);

      final AcroFormChildClass radioButton1 = radioGroup.createOption('Test');
      radioButton1.rect = <num>[50, 170, 30, 10];
      radioButton1.pdfAS = '/Test';

      expect(radioGroup.pdfV, '/Test5');
      expect(radioGroup.value, 'Test5');

      radioGroup.value = 'Test6';
      expect(radioGroup.pdfV, '/Test6');
      expect(radioGroup.value, 'Test6');
    });

    test('AcroFormField defaultValue', () {
      final AcroFormTextField formObject = AcroFormTextField();

      formObject.defaultValue = 'test1';
      expect(formObject.defaultValue, 'test1');
      expect(formObject.pdfDV, '(test1)');

      formObject.defaultValue = '/test2';
      expect(formObject.defaultValue, '/test2');
      expect(formObject.pdfDV, '(/test2)');

      formObject.pdfDV = 'test3';
      expect(formObject.defaultValue, 'test3');
      expect(formObject.pdfDV, '(test3)');

      formObject.pdfDV = '(test4a)';
      expect(formObject.defaultValue, 'test4a');
      expect(formObject.pdfDV, '(test4a)');

      formObject.defaultValue = formObject.defaultValue;
      formObject.defaultValue = formObject.defaultValue;
      formObject.defaultValue = formObject.defaultValue;
      expect(formObject.defaultValue, 'test4a');
      expect(formObject.pdfDV, '(test4a)');

      formObject.defaultValue = '(test4b)';
      formObject.pdfDV = formObject.pdfDV;
      formObject.pdfDV = formObject.pdfDV;
      formObject.pdfDV = formObject.pdfDV;
      expect(formObject.defaultValue, '(test4b)');
      expect(formObject.pdfDV, r'(\(test4b\))');

      final JsPdf doc = _mmDoc();
      final AcroFormRadioButton radioGroup = AcroFormRadioButton();
      radioGroup.pdfDV = '/Test5';
      doc.addField(radioGroup);

      final AcroFormChildClass radioButton1 = radioGroup.createOption('Test');
      radioButton1.rect = <num>[50, 170, 30, 10];
      radioButton1.pdfAS = '/Test';

      expect(radioGroup.pdfDV, '/Test5');
      expect(radioGroup.defaultValue, 'Test5');

      radioGroup.defaultValue = 'Test6';
      expect(radioGroup.pdfDV, '/Test6');
      expect(radioGroup.defaultValue, 'Test6');
    });

    test('AcroFormField AS', () {
      final JsPdf doc = _mmDoc();
      final AcroFormRadioButton radioGroup = AcroFormRadioButton();
      radioGroup.pdfV = '/Test5';
      doc.addField(radioGroup);

      final AcroFormChildClass radioButton1 = radioGroup.createOption('Test');
      radioButton1.rect = <num>[50, 170, 30, 10];
      radioButton1.pdfAS = '/Test';

      expect(radioButton1.pdfAS, '/Test');
    });

    test('AcroFormField appearanceState', () {
      final JsPdf doc = _mmDoc();
      final AcroFormRadioButton radioGroup = AcroFormRadioButton();
      radioGroup.pdfV = '/Test5';
      doc.addField(radioGroup);

      final AcroFormChildClass radioButton1 = radioGroup.createOption('Test');
      radioButton1.rect = <num>[50, 170, 30, 10];
      radioButton1.pdfAS = '/Test';

      expect(radioButton1.pdfAS, '/Test');
      expect(radioButton1.appearanceState, 'Test');

      radioButton1.appearanceState = 'Test2b';
      expect(radioButton1.pdfAS, '/Test2b');
      expect(radioButton1.appearanceState, 'Test2b');
    });

    test('AcroFormChoiceField getOptions, setOptions, addOption, removeOption',
        () {
      final AcroFormListBox listbox = AcroFormListBox();

      listbox.pdfOpt = '[(c)(a)(d)(f)(b)(s)]'; // classic initialization

      expect(listbox.getOptions(), <String>['c', 'a', 'd', 'f', 'b', 's']);

      listbox.addOption('');
      expect(listbox.getOptions(), <String>['c', 'a', 'd', 'f', 'b', 's', '']);

      listbox.setOptions(<String>['c', 'a', 'd', 'f', 'b', 's']);
      expect(listbox.getOptions(), <String>['c', 'a', 'd', 'f', 'b', 's']);
    });

    test('AcroFormChoiceField sort', () {
      final AcroFormListBox listbox = AcroFormListBox();

      listbox.pdfOpt = '[(c)(a)(d)(f)(b)(g)]'; // classic initialization

      listbox.sort = true;
      expect(listbox.getOptions(), <String>['a', 'b', 'c', 'd', 'f', 'g']);

      listbox.addOption('e');
      expect(
        listbox.getOptions(),
        <String>['a', 'b', 'c', 'd', 'e', 'f', 'g'],
      );

      listbox.sort = false;
      listbox.addOption('e');
      expect(
        listbox.getOptions(),
        <String>['a', 'b', 'c', 'd', 'e', 'f', 'g', 'e'],
      );

      listbox.removeOption('e');
      expect(
        listbox.getOptions(),
        <String>['a', 'b', 'c', 'd', 'f', 'g', 'e'],
      );
      listbox.addOption('e');
      expect(
        listbox.getOptions(),
        <String>['a', 'b', 'c', 'd', 'f', 'g', 'e', 'e'],
      );

      listbox.removeOption('e', allEntries: true);
      expect(listbox.getOptions(), <String>['a', 'b', 'c', 'd', 'f', 'g']);
      expect(listbox.pdfOpt, '[(a) (b) (c) (d) (f) (g)]');
    });

    // JS: arrayToPdfArray("notAnArray") throws. Statically impossible in
    // Dart (List parameter).
    test('arrayToPdfArray', () {
      expect(AcroFormUtils.arrayToPdfArray(<Object?>['a']), '[(a)]');
      expect(AcroFormUtils.arrayToPdfArray(<Object?>['a', 'b']), '[(a) (b)]');
      expect(AcroFormUtils.arrayToPdfArray(<Object?>['']), '[()]');

      //PDF 32000-1:2008, page 26, 7.3.6
      expect(
        AcroFormUtils.arrayToPdfArray(
          <Object?>[549, 3.14, false, 'Ralph', '/SomeName'],
        ),
        '[549 3.14 false (Ralph) /SomeName]',
      );
    });

    test('AcroFormField T', () {
      final AcroFormTextField field = AcroFormTextField();
      expect(field.pdfT!.substring(1, 12), 'FieldObject');
      field.fieldName = 'testname'; // JS: field.T = "testname"
      expect(field.pdfT, '(testname)');

      field.fieldName = 'testname';
      expect(field.pdfT, '(testname)');
      expect(field.fieldName, 'testname');
    });

    test('AcroFormField FT', () {
      AcroFormTextField field = AcroFormTextField();

      expect(
        () => field.fieldType = 'Invalid',
        _throwsMsg('Invalid value "Invalid" for attribute FT supplied.'),
      );
      expect(() => field.fieldType = '/Btn', returnsNormally);
      expect(() => field.fieldType = '/Tx', returnsNormally);
      expect(() => field.fieldType = '/Ch', returnsNormally);
      expect(() => field.fieldType = '/Sig', returnsNormally);

      field = AcroFormTextField();
      expect(field.fieldType, '/Tx');
    });

    // JS: `field.Ff = "Invalid"` throws and `field.FT = 0` is accepted.
    // Both are statically impossible in Dart (int / String setters).
    test('AcroFormTextField Ff', () {
      AcroFormTextField field = AcroFormTextField();
      expect(field.fieldFlags, 0);

      void checkFlag(
        bool Function(AcroFormTextField f) get,
        void Function(AcroFormTextField f, bool v) set,
        int bit,
      ) {
        field = AcroFormTextField();
        expect(field.fieldFlags, 0);
        expect(get(field), false);
        set(field, true);
        expect(get(field), true);
        expect(field.fieldFlags, _pow2(bit));
        set(field, false);
        expect(get(field), false);
        expect(field.fieldFlags, 0);
      }

      checkFlag((AcroFormTextField f) => f.readOnly,
          (AcroFormTextField f, bool v) => f.readOnly = v, 0);
      checkFlag((AcroFormTextField f) => f.required,
          (AcroFormTextField f, bool v) => f.required = v, 1);
      checkFlag((AcroFormTextField f) => f.noExport,
          (AcroFormTextField f, bool v) => f.noExport = v, 2);
      checkFlag((AcroFormTextField f) => f.doNotSpellCheck,
          (AcroFormTextField f, bool v) => f.doNotSpellCheck = v, 22);
      checkFlag((AcroFormTextField f) => f.multiline,
          (AcroFormTextField f, bool v) => f.multiline = v, 12);
      checkFlag((AcroFormTextField f) => f.fileSelect,
          (AcroFormTextField f, bool v) => f.fileSelect = v, 20);
      checkFlag((AcroFormTextField f) => f.doNotScroll,
          (AcroFormTextField f, bool v) => f.doNotScroll = v, 23);
      checkFlag((AcroFormTextField f) => f.comb,
          (AcroFormTextField f, bool v) => f.comb = v, 24);
      checkFlag((AcroFormTextField f) => f.richText,
          (AcroFormTextField f, bool v) => f.richText = v, 25);
    });

    test('AcroFormComboBox', () {
      expect(AcroFormComboBox().combo, true);
      AcroFormComboBox field = AcroFormComboBox();
      expect(field.fieldFlags, _pow2(17));
      expect(field.combo, true);
      field.combo = false;
      expect(field.combo, false);
      expect(field.fieldFlags, 0);
      field.combo = true;
      expect(field.combo, true);
      expect(field.fieldFlags, _pow2(17));

      field = AcroFormComboBox();
      expect(field.fieldFlags, _pow2(17));
      field.multiSelect = true;
      expect(field.combo, true);
      expect(field.multiSelect, true);
      expect(field.fieldFlags, _pow2(17) + _pow2(21));
      field.multiSelect = false;
      expect(field.fieldFlags, _pow2(17));
      expect(field.multiSelect, false);

      field = AcroFormComboBox();
      expect(field.fieldFlags, _pow2(17));
      field.doNotSpellCheck = true;
      expect(field.combo, true);
      expect(field.doNotSpellCheck, true);
      expect(field.fieldFlags, _pow2(17) + _pow2(22));
      field.doNotSpellCheck = false;
      expect(field.fieldFlags, _pow2(17));
      expect(field.doNotSpellCheck, false);

      field = AcroFormComboBox();
      expect(field.fieldFlags, _pow2(17));
      field.commitOnSelChange = true;
      expect(field.combo, true);
      expect(field.commitOnSelChange, true);
      expect(field.fieldFlags, _pow2(17) + _pow2(26));
      field.commitOnSelChange = false;
      expect(field.fieldFlags, _pow2(17));
      expect(field.commitOnSelChange, false);
    });

    test('AcroFormEditBox', () {
      expect(AcroFormEditBox().combo, true);
      expect(AcroFormEditBox().edit, true);

      final AcroFormEditBox field = AcroFormEditBox();
      expect(field.fieldFlags, _pow2(17) + _pow2(18));
      field.edit = false;
      expect(field.combo, true);
      expect(field.edit, false);
      expect(field.fieldFlags, _pow2(17));
      field.edit = true;
      expect(field.fieldFlags, _pow2(17) + _pow2(18));
      expect(field.combo, true);
      expect(field.edit, true);
    });

    test('AcroFormButton', () {
      expect(AcroFormButton().fieldType, '/Btn');

      AcroFormButton field = AcroFormButton();
      expect(field.fieldFlags, 0);
      field.noToggleToOff = true;
      expect(field.noToggleToOff, true);
      expect(field.fieldFlags, _pow2(14));
      field.noToggleToOff = false;
      expect(field.fieldFlags, 0);
      expect(field.noToggleToOff, false);

      field = AcroFormButton();
      expect(field.fieldFlags, 0);
      field.radio = true;
      expect(field.radio, true);
      expect(field.fieldFlags, _pow2(15));
      field.radio = false;
      expect(field.fieldFlags, 0);
      expect(field.radio, false);

      field = AcroFormButton();
      expect(field.fieldFlags, 0);
      field.radioIsUnison = true;
      expect(field.radioIsUnison, true);
      expect(field.fieldFlags, _pow2(25));
      field.radioIsUnison = false;
      expect(field.fieldFlags, 0);
      expect(field.radioIsUnison, false);
    });

    // JS: `field.F = "Invalid"` throws. Statically impossible in Dart.
    test('AcroFormField F', () {
      AcroFormTextField field = AcroFormTextField();
      expect(() => field.annotationFlags = 0, returnsNormally);

      field = AcroFormTextField();
      expect(field.annotationFlags, 4);
      expect(field.showWhenPrinted, true);
      field.showWhenPrinted = false;
      expect(field.annotationFlags, 0);
      field.showWhenPrinted = true;
      expect(field.annotationFlags, 4);
    });

    test('AcroFormCheckBox', () {
      final AcroFormCheckBox field = AcroFormCheckBox();

      expect(field.fieldType, '/Btn');
      expect(field.fontName, 'zapfdingbats');
      expect(field.caption, '3');
      expect(field.appearanceState, 'On');
      expect(field.value, 'On');
      expect(field.textAlign, 'center');
    });

    test('AcroFormField fontName, fontStyle', () {
      final AcroFormTextField field = AcroFormTextField();

      expect(field.fontName, 'helvetica');
      field.fontName = 'courier';
      expect(field.fontName, 'courier');

      expect(field.fontStyle, 'normal');
      field.fontStyle = 'bold';
      expect(field.fontStyle, 'bold');
    });

    test('AcroFormField textAlign', () {
      final AcroFormTextField field = AcroFormTextField();

      expect(field.quadding, isNull);

      field.textAlign = 'left';
      expect(field.textAlign, 'left');
      expect(field.quadding, 0);
      field.textAlign = 0;
      expect(field.textAlign, 'left');
      expect(field.quadding, 0);

      field.textAlign = 'center';
      expect(field.textAlign, 'center');
      expect(field.quadding, 1);
      field.textAlign = 1;
      expect(field.textAlign, 'center');
      expect(field.quadding, 1);

      field.textAlign = 'right';
      expect(field.textAlign, 'right');
      expect(field.quadding, 2);
      field.textAlign = 2;
      expect(field.textAlign, 'right');
      expect(field.quadding, 2);

      // JS: `field.Q = "invalid"` throws; statically impossible in Dart.
      expect(
        () => field.quadding = 3,
        _throwsMsg('Invalid value "3" for attribute Q supplied.'),
      );
      expect(() => field.quadding = 0, returnsNormally);
    });

    // JS: `doc.addField(new Object())` throws "Invalid argument passed to
    // jsPDF.addField.". Statically impossible in Dart (AcroFormField param).
    test('addField', () {
      final JsPdf doc = _mmDoc();

      expect(() => doc.addField(AcroFormTextField()), returnsNormally);
      expect(() => doc.addField(AcroFormChoiceField()), returnsNormally);
      expect(() => doc.addField(AcroFormPasswordField()), returnsNormally);
      expect(() => doc.addField(AcroFormButton()), returnsNormally);
      expect(() => doc.addField(AcroFormPushButton()), returnsNormally);
      expect(() => doc.addField(AcroFormComboBox()), returnsNormally);
    });

    test('addButton', () {
      final JsPdf doc = _mmDoc();

      expect(() => doc.addField(AcroFormButton()), returnsNormally);
    });

    test('AcroFormPasswordField', () {
      final AcroFormPasswordField field = AcroFormPasswordField();

      expect(field.fieldFlags, _pow2(13));
      expect(field.password, true);
      field.password = false;
      expect(field.password, false);
      expect(field.fieldFlags, 0);
      field.password = true;
      expect(field.password, true);
      expect(field.fieldFlags, _pow2(13));
    });

    test('AcroFormPushButton', () {
      expect(AcroFormPushButton().pushButton, true);
      expect(AcroFormPushButton(), isA<AcroFormButton>());
    });

    test('ComboBox TopIndex', () {
      final AcroFormComboBox comboBox = AcroFormComboBox();
      expect(comboBox.topIndex, 0);
      comboBox.topIndex = 1;
      expect(comboBox.topIndex, 1);
    });
  });

  group('Module: Acroform Integration Test', () {
    test('ComboBox - old', () {
      final JsPdf doc = _mmDoc();
      doc.setFontSize(12);
      doc.text('ComboBox:', 10, 105);

      final AcroFormComboBox d = AcroFormComboBox();
      d.fieldName = 'ChoiceField1';
      d.topIndex = 1;
      d.rect = <num>[50, 100, 30, 10];
      d.pdfOpt = '[(a)(b)(c)]';
      d.pdfV = '(b)';
      d.pdfDV = '(b)';
      doc.addField(d);

      comparePdfObjects(doc.output() as String, 'combobox.pdf',
          allowed: acroFormDifference);
    });

    test('ComboBox - new', () {
      final JsPdf doc = _mmDoc();
      doc.setFontSize(12);
      doc.text('ComboBox:', 10, 105);

      final AcroFormComboBox d = AcroFormComboBox();
      d.fieldName = 'ChoiceField1';
      d.topIndex = 1;
      d.rect = <num>[50, 100, 30, 10];
      d.setOptions(<String>['a', 'b', 'c']);
      d.value = 'b';
      d.defaultValue = 'b';
      doc.addField(d);

      comparePdfObjects(doc.output() as String, 'combobox.pdf',
          allowed: acroFormDifference);
    });

    test('CheckBox - old', () {
      final JsPdf doc = _mmDoc();
      doc.text('CheckBox:', 10, 125);
      final AcroFormCheckBox checkBox = AcroFormCheckBox();
      checkBox.fieldName = 'CheckBox1';
      checkBox.rect = <num>[50, 120, 30, 10];
      doc.addField(checkBox);

      comparePdfObjects(doc.output() as String, 'checkbox.pdf',
          allowed: acroFormDifference);
    });

    test('CheckBox - new', () {
      final JsPdf doc = _mmDoc();
      doc.text('CheckBox:', 10, 125);
      final AcroFormCheckBox checkBox = AcroFormCheckBox();
      checkBox.fieldName = 'CheckBox1';
      checkBox.rect = <num>[50, 120, 30, 10];
      doc.addField(checkBox);

      comparePdfObjects(doc.output() as String, 'checkbox.pdf',
          allowed: acroFormDifference);
    });

    test('ListBox - old', () {
      final JsPdf doc = _mmDoc();
      doc.setFontSize(12);
      doc.text('ListBox:', 10, 115);
      final AcroFormListBox d2 = AcroFormListBox();
      d2.edit = false;
      d2.fieldName = 'ChoiceField2';
      d2.topIndex = 0;
      d2.rect = <num>[50, 110, 30, 70];
      d2.pdfOpt = '[(c)(a)(d)(f)(b)(s)]';
      d2.pdfV = '(s)';
      doc.addField(d2);

      comparePdfObjects(doc.output() as String, 'listbox.pdf',
          allowed: acroFormDifference);
    });

    test('ListBox - new', () {
      final JsPdf doc = _mmDoc();
      doc.setFontSize(12);
      doc.text('ListBox:', 10, 115);
      final AcroFormListBox d2 = AcroFormListBox();
      d2.edit = false;
      d2.fieldName = 'ChoiceField2';
      d2.topIndex = 0;
      d2.rect = <num>[50, 110, 30, 70];
      d2.setOptions(<String>['c', 'a', 'd', 'f', 'b', 's']);
      d2.value = 's';
      doc.addField(d2);

      comparePdfObjects(doc.output() as String, 'listbox.pdf',
          allowed: acroFormDifference);
    });

    test('should add a PushButton', () {
      final JsPdf doc = _mmDoc();
      doc.text('PushButton:', 10, 135);
      final AcroFormPushButton pushButton = AcroFormPushButton();
      pushButton.fieldName = 'PushButton1';
      pushButton.rect = <num>[50, 130, 30, 10];
      doc.addField(pushButton);

      comparePdfObjects(doc.output() as String, 'pushbutton.pdf',
          allowed: acroFormDifference);
    });

    const String quickBrownFox = 'The quick brown fox ate the lazy mouse '
        'The quick brown fox ate the lazy mouse '
        'The quick brown fox ate the lazy mouse';

    test('should add a TextField', () {
      final JsPdf doc = _mmDoc();
      doc.text('TextField:', 10, 145);
      final AcroFormTextField textField = AcroFormTextField();
      textField.rect = <num>[50, 140, 30, 10];
      textField.multiline = true;
      textField.pdfV = quickBrownFox;
      textField.fieldName = 'TestTextBox';
      doc.addField(textField);

      comparePdfObjects(doc.output() as String, 'textfield.pdf',
          allowed: acroFormDifference);
    });

    test('should add a TextField: var. 2', () {
      final JsPdf doc = _mmDoc();
      doc.text('TextField:', 10, 145);
      // JS: `new doc.AcroFormTextField()`.
      final AcroFormTextField textField = AcroForm.textField();
      textField.rect = <num>[50, 140, 30, 10];
      textField.multiline = true;
      textField.pdfV = quickBrownFox;
      textField.fieldName = 'TestTextBox';
      doc.addField(textField);

      comparePdfObjects(doc.output() as String, 'textfield.pdf',
          allowed: acroFormDifference);
    });

    test('should add a Password', () {
      final JsPdf doc = _mmDoc();
      doc.text('Password:', 10, 155);
      final AcroFormPasswordField passwordField = AcroFormPasswordField();
      passwordField.rect = <num>[50, 150, 30, 10];
      doc.addField(passwordField);

      comparePdfObjects(doc.output() as String, 'password.pdf',
          allowed: acroFormDifference);
    });

    test('Check multiline text', () {
      final JsPdf doc = _mmDoc();
      doc.text('TextField:', 10, 145);
      final AcroFormTextField textField = AcroFormTextField();
      textField.rect = <num>[50, 140, 100, 100];
      textField.multiline = true;
      textField.pdfV = 'A\nB\nC';

      doc.addField(textField);

      comparePdfObjects(doc.output() as String, 'textfieldMultiline.pdf',
          allowed: acroFormDifference);
    });

    test('Check multiline text in small form', () {
      final JsPdf doc = _mmDoc();
      doc.text('TextField:', 10, 145);
      final AcroFormTextField textField = AcroFormTextField();
      textField.rect = <num>[50, 140, 100, 15];
      textField.multiline = true;
      textField.pdfV =
          'A\nLong line Long line Long line Long line Long line \nC';

      doc.addField(textField);

      comparePdfObjects(
          doc.output() as String, 'textfieldMultilineSmallForm.pdf',
          allowed: acroFormDifference);
    });

    void radioGroupTest(AcroFormAppearanceType appearance, String file) {
      final JsPdf doc = _mmDoc();
      doc.text('RadioGroup:', 50, 165);
      final AcroFormRadioButton radioGroup = AcroFormRadioButton();
      radioGroup.pdfV = '/Test';
      // JS: `radioGroup.Subtype = "Form"` is a no-op (getter-only property).

      doc.addField(radioGroup);

      final AcroFormChildClass radioButton1 = radioGroup.createOption('Test');
      radioButton1.rect = <num>[50, 170, 30, 10];
      radioButton1.pdfAS = '/Test';

      final AcroFormChildClass radioButton2 = radioGroup.createOption('Test2');
      radioButton2.rect = <num>[50, 180, 30, 10];

      final AcroFormChildClass radioButton3 = radioGroup.createOption('Test3');
      radioButton3.rect = <num>[50, 190, 20, 10];

      radioGroup.setAppearance(appearance);

      comparePdfObjects(doc.output() as String, file,
          allowed: acroFormDifference);
    }

    test('should add a RadioGroup Cross', () {
      radioGroupTest(AcroFormAppearance.radioButton.cross, 'radiogroup.pdf');
    });

    test('should add a RadioGroup Circle', () {
      radioGroupTest(AcroFormAppearance.radioButton.circle, 'radiogroup2.pdf');
    });

    //fix for issue #1783
    test('acroform and annotations', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(floatPrecision: 2));

      //index items
      for (int i = 1; i < 11; i++) {
        doc.textWithLink(
          'Page ${i + 1}',
          10,
          15.0 * i,
          LinkOptions(pageNumber: i + 1),
        );
      }

      //pages
      for (int j = 0; j < 10; j++) {
        doc.addPage();
        if (j < 3) {
          // reachable pages
          doc.text('page ${j + 2}', 10, 25);
        } else {
          doc.text('page ${j + 2}', 10, 25);
          // field
          final AcroFormTextField t = AcroFormTextField();
          t.rect = <num>[10, 30, 100, 10];
          doc.addField(t);
        }
      }
      comparePdfObjects(doc.output() as String, 'with_annotations.pdf',
          allowed: acroFormDifference);
    });

    test('should export all needed Classes', () {
      // JS checks `jsPDF.API.AcroForm.*` and `jsPDF.API.AcroForm*`; the Dart
      // port exports the classes and the `AcroForm` constructor namespace.
      expect(AcroFormAppearance.checkBox, isNotNull);
      expect(AcroFormAppearance.radioButton, isNotNull);
      expect(AcroForm.checkBox(), isA<AcroFormCheckBox>());
      expect(AcroForm.button(), isA<AcroFormButton>());
      expect(AcroForm.choiceField(), isA<AcroFormChoiceField>());
      expect(AcroForm.comboBox(), isA<AcroFormComboBox>());
      expect(AcroForm.editBox(), isA<AcroFormEditBox>());
      expect(AcroForm.listBox(), isA<AcroFormListBox>());
      expect(AcroForm.passwordField(), isA<AcroFormPasswordField>());
      expect(AcroForm.pushButton(), isA<AcroFormPushButton>());
      expect(AcroForm.radioButton(), isA<AcroFormRadioButton>());
      expect(AcroForm.textField(), isA<AcroFormTextField>());
    });

    group('Security: PDF Injection Prevention', () {
      test('should escape malicious characters in ChoiceField options', () {
        final JsPdf doc = JsPdf();
        final AcroFormChoiceField field = AcroFormChoiceField();
        const String maliciousInput = '/dummy] /AA << /JS (app.alert(1)) >> [';

        field.addOption(maliciousInput);
        doc.addField(field);

        final String output = doc.output() as String;

        expect(output, isNot(contains('/dummy]')));
        expect(output, contains('/dummy#5D'));
      });

      test('should escape appearanceState in CheckBox', () {
        final JsPdf doc = JsPdf();
        final AcroFormCheckBox field = AcroFormCheckBox();
        field.x = 0;
        field.y = 0;
        field.width = 10;
        field.height = 10;
        const String maliciousInput = 'Off /AA << >>';

        field.appearanceState = maliciousInput;
        doc.addField(field);

        final String output = doc.output() as String;

        expect(output, isNot(contains('/AA <<')));
        expect(output, contains('#2FAA'));
      });

      test('should escape appearanceState in RadioButton', () {
        final JsPdf doc = JsPdf();
        final AcroFormRadioButton field = AcroFormRadioButton();
        const String maliciousInput = 'Off /AA << >>';

        field.appearanceState = maliciousInput;
        doc.addField(field);

        final String output = doc.output() as String;

        expect(output, isNot(contains('/AA <<')));
        expect(output, contains('#2FAA'));
      });

      test('escapes malicious input in CheckBox AS', () {
        final JsPdf doc = JsPdf();
        final AcroFormCheckBox field = AcroFormCheckBox();
        field.x = 10;
        field.y = 10;
        field.width = 20;
        field.height = 10;
        doc.addField(field);

        field.pdfAS =
            '/Off /AA << /E << /S /JavaScript /JS (app.alert(1)) >> >>';

        final String output = doc.output() as String;
        expect(output, isNot(contains('/AA << /E << /S /JavaScript')));
        expect(field.pdfAS, contains('#2FAA'));
      });

      test('escapes malicious input in RadioButton child appearanceState', () {
        final JsPdf doc = JsPdf();
        final AcroFormRadioButton group = AcroFormRadioButton();
        group.x = 10;
        group.y = 10;
        group.width = 20;
        group.height = 10;
        doc.addField(group);

        final AcroFormChildClass child = group.createOption('opt1');
        child.x = 10;
        child.y = 10;
        child.width = 20;
        child.height = 10;
        child.appearanceState =
            'Off /AA << /E << /S /JavaScript /JS (app.alert(1)) >> >>';

        final String output = doc.output() as String;
        expect(output, isNot(contains('/AA << /E << /S /JavaScript')));
        expect(child.pdfAS, contains('#2FAA'));
      });
    });
  });
}
