import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  test('non-Latin-1 document properties are written as UTF-16BE + BOM', () {
    final JsPdf pdf = JsPdf()
      ..setDocumentProperties(<String, String>{'title': '日本', 'author': 'Zoë'});
    final String out = pdf.output() as String;
    // FE FF, then U+65E5 U+672C.
    expect(out, contains('/Title (þÿeåg,)'));
    // Latin-1 text is kept as is.
    expect(out, contains('/Author (Zoë)'));
  });

  test('encrypted Unicode properties are encrypted as UTF-16BE bytes', () {
    final JsPdf pdf = JsPdf(
        const JsPdfOptions(encryption: PdfEncryptionOptions(userPassword: 'u')))
      ..setDocumentProperties(<String, String>{'title': '日本'});
    final String out = pdf.output() as String;
    final RegExpMatch m =
        RegExp(r'/Title \(((?:\\.|[^\\)])*)\)').firstMatch(out)!;
    // 6 bytes (BOM + 2 UTF-16 code units), escaped bytes count once.
    final String raw = m[1]!.replaceAllMapped(
        RegExp(r'\\(.)'), (Match e) => e[1] == 'r' ? '\r' : e[1]!);
    expect(raw.length, 6);
  });
}
