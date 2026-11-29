@TestOn('vm')
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

void main() {
  group('Lib: pdfname', () {
    test('ASCII control characters to pdf name', () {
      expect(toPDFName('\t'), '#09');
    });

    test('ASCII printable characters to pdf name', () {
      expect(toPDFName(' '), '#20');
      expect(toPDFName('!'), '!');
      expect(toPDFName('#'), '#23');
      expect(toPDFName(r'$'), r'$');
      expect(toPDFName('%'), '#25');
      expect(toPDFName('&'), '&');
      expect(toPDFName("'"), "'");
      expect(toPDFName('('), '#28');
      expect(toPDFName(')'), '#29');
      expect(toPDFName('*'), '*');
      expect(toPDFName('+'), '+');
      expect(toPDFName(','), ',');
      expect(toPDFName('-'), '-');
      expect(toPDFName('.'), '.');
      expect(toPDFName('/'), '#2f');
      expect(toPDFName('0123456789'), '0123456789');
      expect(toPDFName(':'), ':');
      expect(toPDFName(';'), ';');
      expect(toPDFName('<'), '#3c');
      expect(toPDFName('='), '=');
      expect(toPDFName('>'), '#3e');
      expect(toPDFName('?'), '?');
      expect(toPDFName('@'), '@');
      expect(toPDFName('ABCDEFGHIJKLMNOPQRSTUVWXYZ'),
          'ABCDEFGHIJKLMNOPQRSTUVWXYZ');
      expect(toPDFName('['), '#5b');
      expect(toPDFName(r'\'), r'\');
      expect(toPDFName(']'), '#5d');
      expect(toPDFName('^'), '^');
      expect(toPDFName('_'), '_');
      expect(toPDFName('`'), '`');
      expect(toPDFName('abcdefghijklmnopqrstuvwxyz'),
          'abcdefghijklmnopqrstuvwxyz');
      expect(toPDFName('{'), '#7b');
      expect(toPDFName('|'), '|');
      expect(toPDFName('}'), '#7d');
      expect(toPDFName('~'), '~');
      expect(toPDFName('\u007f'), '#7f');
    });

    test('The extended ASCII codes to pdf name', () {
      expect(toPDFName('©'), '#a9');
      expect(toPDFName('®'), '#ae');
      expect(toPDFName('ÿ'), '#ff');
    });
  });
}
