// Port of html2canvas src/css/syntax/__tests__/tokernizer-tests.ts.
library;

import 'package:jspdf/src/html2canvas/html2canvas.dart';
import 'package:test/test.dart';

import 'js_shape.dart';

Object? tokenize(String value) {
  final Tokenizer tokenizer = Tokenizer();
  tokenizer.write(value);
  return js(tokenizer.read());
}

void main() {
  group('tokenizer', () {
    group('<ident>', () {
      test('auto', () {
        expect(tokenize('auto'), <Object>[
          <String, Object>{'type': TokenType.identToken, 'value': 'auto'},
        ]);
      });
      test('url', () {
        expect(tokenize('url'), <Object>[
          <String, Object>{'type': TokenType.identToken, 'value': 'url'},
        ]);
      });
      test('auto test', () {
        expect(tokenize('auto        test'), <Object>[
          <String, Object>{'type': TokenType.identToken, 'value': 'auto'},
          <String, Object>{'type': TokenType.whitespaceToken},
          <String, Object>{'type': TokenType.identToken, 'value': 'test'},
        ]);
      });
    });
    group('<url-token>', () {
      test('url(test.jpg)', () {
        expect(tokenize('url(test.jpg)'), <Object>[
          <String, Object>{'type': TokenType.urlToken, 'value': 'test.jpg'},
        ]);
      });
      test('url("test.jpg")', () {
        expect(tokenize('url("test.jpg")'), <Object>[
          <String, Object>{'type': TokenType.urlToken, 'value': 'test.jpg'},
        ]);
      });
      test("url('test.jpg')", () {
        expect(tokenize("url('test.jpg')"), <Object>[
          <String, Object>{'type': TokenType.urlToken, 'value': 'test.jpg'},
        ]);
      });
    });
  });
}
