@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

import 'compare.dart';
import 'fixtures.dart';
import 'object_compare.dart';

/// Like [comparePdf], for documents whose encrypted strings contain CR
/// bytes.
///
/// The Dart port escapes CR bytes in literal strings (`\\r`, see
/// `pdfEscape`), while jsPDF writes them raw. A raw CR inside a literal
/// string is read back as LF (PDF 32000-1, 7.3.4.2), which corrupts the
/// RC4-encrypted strings, so the port keeps the escape. The comparison
/// undoes it and masks the xref offsets, which shift by one byte per
/// escaped CR; everything else must match line by line.
void _compareEncrypted(String actual, String expectedFile) {
  final bool hasEscapedCr = actual.contains(r'\r');
  if (!hasEscapedCr) {
    comparePdf(actual, expectedFile, 'encryption');
    return;
  }
  List<String> normalize(String pdf) => resetFile(pdf.trim())
      .replaceAll(RegExp(r'^\d{10} 00000 n ?$', multiLine: true), '<offset>')
      .replaceAll(RegExp(r'startxref\r?\n\d+'), 'startxref\n<n>')
      .replaceAll('\r', '')
      .split('\n');
  expect(normalize(actual.replaceAll(r'\r', '\r')),
      normalize(loadBinaryResource('reference/$expectedFile')));
}

void main() {
  group('Core: Standard Encryption', () {
    test('should allow text insertion', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          floatPrecision: 2,
          encryption: PdfEncryptionOptions(userPassword: 'password')));
      doc.setFileId('0000000000000000000000000BADFACE');
      doc.setCreationDate("D:19871210000000+00'00'");
      // JS: doc.text(10, 10, "This is a test!") (legacy argument order).
      doc.text('This is a test!', 10, 10);
      _compareEncrypted(doc.output() as String, 'encrypted_standard.pdf');
    });

    test('should be printable', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          floatPrecision: 2,
          encryption: PdfEncryptionOptions(
              userPassword: 'password', userPermissions: <String>['print'])));
      // JS sets `jsPDF.version = "3.0.3"`, which only changes the (reset)
      // /Producer; JsPdf.version is a constant in the Dart port.
      doc.setFileId('0000000000000000000000000BADFACE');
      doc.setCreationDate("D:19871210000000+00'00'");
      doc.text('This is a test!', 10, 10);
      _compareEncrypted(doc.output() as String, 'encrypted_printable.pdf');
    });

    test('should display forms properly', () {
      final JsPdf doc = JsPdf(const JsPdfOptions(
          floatPrecision: 2, encryption: PdfEncryptionOptions()));
      doc.setFileId('0000000000000000000000000BADFACE');
      doc.setCreationDate("D:19871210000000+00'00'");

      doc.setFontSize(12);
      doc.text('ComboBox:', 10, 105);

      final AcroFormComboBox comboBox = AcroFormComboBox();
      comboBox.fieldName = 'ChoiceField1';
      comboBox.topIndex = 1;
      comboBox.rect = <num>[50, 100, 30, 10];
      comboBox.setOptions(<String>['a', 'b', 'c']);
      comboBox.value = 'b';
      comboBox.defaultValue = 'b';
      doc.addField(comboBox);

      doc.text('ListBox:', 10, 115);
      final AcroFormListBox listbox = AcroFormListBox();
      listbox.edit = false;
      listbox.fieldName = 'ChoiceField2';
      listbox.topIndex = 2;
      listbox.rect = <num>[50, 110, 30, 10];
      listbox.setOptions(<String>['c', 'a', 'd', 'f', 'b', 's']);
      listbox.value = 's';
      doc.addField(listbox);

      doc.text('CheckBox:', 10, 125);
      final AcroFormCheckBox checkBox = AcroFormCheckBox();
      checkBox.fieldName = 'CheckBox1';
      checkBox.rect = <num>[50, 120, 30, 10];
      doc.addField(checkBox);

      doc.text('PushButton:', 10, 135);
      final AcroFormPushButton pushButton = AcroFormPushButton();
      pushButton.fieldName = 'PushButton1';
      pushButton.rect = <num>[50, 130, 30, 10];
      doc.addField(pushButton);

      doc.text('TextField:', 10, 145);
      final AcroFormTextField textField = AcroFormTextField();
      textField.rect = <num>[50, 140, 30, 10];
      textField.multiline = true;
      textField.value = 'The quick brown fox ate the lazy mouse The quick '
          'brown fox ate the lazy mouse The quick brown fox ate the lazy '
          'mouse'; //
      textField.fieldName = 'TestTextBox';
      doc.addField(textField);

      doc.text('Password:', 10, 155);
      final AcroFormPasswordField passwordField = AcroFormPasswordField();
      passwordField.rect = <num>[50, 150, 30, 10];
      doc.addField(passwordField);

      doc.text('RadioGroup:', 50, 165);
      final AcroFormRadioButton radioGroup = AcroFormRadioButton();
      radioGroup.value = 'Test';
      doc.addField(radioGroup);
      final AcroFormChildClass radioButton1 = radioGroup.createOption('Test');
      radioButton1.rect = <num>[50, 170, 30, 10];
      radioButton1.pdfAS = '/Test';
      final AcroFormChildClass radioButton2 = radioGroup.createOption('Test2');
      radioButton2.rect = <num>[50, 180, 30, 10];
      final AcroFormChildClass radioButton3 = radioGroup.createOption('Test3');
      radioButton3.rect = <num>[50, 190, 20, 10];
      radioGroup.setAppearance(AcroFormAppearance.radioButton.cross);

      // Object by object: the AcroForm differences of the port (default
      // /DA and /DR, /DA on text fields) are accepted, see
      // acroFormDifference. Escaped CRs are undone as in _compareEncrypted.
      comparePdfObjects((doc.output() as String).replaceAll(r'\r', '\r'),
          'encrypted_withAcroForm.pdf',
          allowed: acroFormDifference);
    });

    test('colortype_3_indexed_single_colour_alpha_4_bit_png', () {
      final String pngData =
          fixture('colortype_3_indexed_single_colour_alpha_4_bit_png');
      final JsPdf doc = JsPdf(const JsPdfOptions(
          orientation: 'p',
          unit: 'pt',
          format: 'a4',
          filters: <String>['ASCIIHexEncode'],
          floatPrecision: 2,
          encryption: PdfEncryptionOptions(userPassword: 'password')));
      doc.setFileId('0000000000000000000000000BADFACE');
      doc.setCreationDate("D:19871210000000+00'00'");
      doc.addImage(pngData, 'PNG', 100, 200, 280, 210, null, null);
      _compareEncrypted(doc.output() as String, 'encrypted_withImage.pdf');
    });
  });
}
