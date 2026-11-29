// Port of jsPDF test/specs/processArabic.spec.js.
//
// `jsPDF.API.__arabicParser__` is [ArabicParser] and `jsPDF.API.processArabic`
// is [processArabic] (which returns `Object`: a `String` for string input, the
// mutated `Map` for `{text: ...}` input).
library;

import 'package:jspdf/jspdf.dart';
import 'package:test/test.dart';

String _processArabic(String text) => processArabic(text) as String;

void main() {
  group('Module: ArabicParser', () {
    test('isArabicLetter', () {
      expect(ArabicParser.isArabicLetter('ف'), equals(true));
      expect(ArabicParser.isArabicLetter('a'), equals(false));
    });

    test('isArabicEndLetter', () {
      expect(ArabicParser.isArabicEndLetter('د'), equals(true));
      expect(ArabicParser.isArabicEndLetter('ف'), equals(false));
      expect(ArabicParser.isArabicEndLetter('a'), equals(false));
    });

    test('isArabicAlfLetter', () {
      expect(ArabicParser.isArabicAlfLetter('ا'), equals(true));
      expect(ArabicParser.isArabicAlfLetter('د'), equals(false));
      expect(ArabicParser.isArabicAlfLetter('ف'), equals(false));
      expect(ArabicParser.isArabicAlfLetter('a'), equals(false));
    });

    test('arabicLetterHasIsolatedForm', () {
      expect(ArabicParser.arabicLetterHasIsolatedForm('ا'), equals(true));
      expect(ArabicParser.arabicLetterHasIsolatedForm('د'), equals(true));
      expect(ArabicParser.arabicLetterHasIsolatedForm('ف'), equals(true));
      expect(ArabicParser.arabicLetterHasIsolatedForm('a'), equals(false));
    });

    test('arabicLetterHasFinalForm', () {
      expect(ArabicParser.arabicLetterHasFinalForm('ا'), equals(true));
      expect(ArabicParser.arabicLetterHasFinalForm('د'), equals(true));
      expect(ArabicParser.arabicLetterHasFinalForm('ف'), equals(true));
      expect(ArabicParser.arabicLetterHasFinalForm('a'), equals(false));
    });

    test('arabicLetterHasInitialForm', () {
      expect(ArabicParser.arabicLetterHasInitialForm('ا'), equals(false));
      expect(ArabicParser.arabicLetterHasInitialForm('د'), equals(false));
      expect(ArabicParser.arabicLetterHasInitialForm('ف'), equals(true));
      //expect(ArabicParser.arabicLetterHasInitialForm('ٌ'), equals(true));
      expect(ArabicParser.arabicLetterHasInitialForm('a'), equals(false));
    });

    test('arabicLetterHasMedialForm', () {
      expect(ArabicParser.arabicLetterHasMedialForm('ا'), equals(false));
      expect(ArabicParser.arabicLetterHasMedialForm('د'), equals(false));
      expect(ArabicParser.arabicLetterHasMedialForm('ف'), equals(true));
      //expect(ArabicParser.arabicLetterHasMedialForm('ٌ'), equals(false));
      expect(ArabicParser.arabicLetterHasMedialForm('a'), equals(false));
    });

    test('isArabicDiacritic', () {
      expect(ArabicParser.isArabicDiacritic('ا'), equals(false));
      expect(ArabicParser.isArabicDiacritic('د'), equals(false));
      expect(ArabicParser.isArabicDiacritic('ف'), equals(false));
      expect(ArabicParser.isArabicDiacritic('ٌ'), equals(true));
      expect(ArabicParser.isArabicDiacritic('a'), equals(false));
    });

    test('getCorrectForm', () {
      expect(ArabicParser.getCorrectForm('a', '', ''), equals(-1));
      expect(ArabicParser.isArabicDiacritic('د'), equals(false));
      expect(ArabicParser.isArabicDiacritic('ف'), equals(false));
      expect(ArabicParser.isArabicDiacritic('ٌ'), equals(true));
      expect(ArabicParser.isArabicDiacritic('a'), equals(false));
    });

    test('feh', () {
      expect(_processArabic('ف').codeUnitAt(0), equals(65233));
      expect(_processArabic('دف').codeUnitAt(1), equals(65233));

      expect(_processArabic('فا').codeUnitAt(0), equals(65235));
      expect(_processArabic('فا').codeUnitAt(1), equals(65166));

      expect(_processArabic('دفا').codeUnitAt(1), equals(65235));
      expect(_processArabic('دفا').codeUnitAt(2), equals(65166));

      expect(_processArabic('فف').codeUnitAt(0), equals(65235));
      expect(_processArabic('فف').codeUnitAt(1), equals(65234));

      expect(_processArabic('ففف').codeUnitAt(0), equals(65235));
      expect(_processArabic('ففف').codeUnitAt(1), equals(65236));
      expect(_processArabic('ففف').codeUnitAt(2), equals(65234));

      expect(_processArabic('فففف').codeUnitAt(0), equals(65235));
      expect(_processArabic('فففف').codeUnitAt(1), equals(65236));
      expect(_processArabic('فففف').codeUnitAt(2), equals(65236));
      expect(_processArabic('فففف').codeUnitAt(3), equals(65234));
    });

    test('dal', () {
      expect(_processArabic('د').codeUnitAt(0), equals(65193));

      expect(_processArabic('دف').codeUnitAt(0), equals(65193));

      expect(_processArabic('ددف').codeUnitAt(1), equals(65193));
      expect(_processArabic('ددف').codeUnitAt(0), equals(65193));

      expect(_processArabic('دا').codeUnitAt(0), equals(65193));
      expect(_processArabic('اد').codeUnitAt(1), equals(65193));

      expect(_processArabic('فد').codeUnitAt(1), equals(65194));

      expect(_processArabic('فدد').codeUnitAt(1), equals(65194));
      expect(_processArabic('فدد').codeUnitAt(2), equals(65193));

      expect(_processArabic('ددد').codeUnitAt(0), equals(65193));
      expect(_processArabic('ددد').codeUnitAt(1), equals(65193));
      expect(_processArabic('ددد').codeUnitAt(2), equals(65193));
    });

    test('resolveLigatures', () {
      expect(ArabicParser.resolveLigatures('ﻟﺎ').codeUnitAt(0), equals(65275));
      expect(
        ArabicParser.resolveLigatures('كاﻟﺎ').codeUnitAt(2),
        equals(65275),
      );
    });

    test('lam alif', () {
      expect(_processArabic('لا').codeUnitAt(0), equals(65275));

      expect(_processArabic('لاا').codeUnitAt(0), equals(65275));
      expect(_processArabic('لاا').codeUnitAt(1), equals(65165));

      expect(_processArabic('للا').codeUnitAt(0), equals(65247));
      expect(_processArabic('للا').codeUnitAt(1), equals(65276));

      expect(_processArabic('للات').codeUnitAt(0), equals(65247));
      expect(_processArabic('للات').codeUnitAt(1), equals(65276));
      expect(_processArabic('للات').codeUnitAt(2), equals(65173));

      expect(_processArabic('دلاا').codeUnitAt(0), equals(65193));
      expect(_processArabic('دلاا').codeUnitAt(1), equals(65275));
      expect(_processArabic('دلاا').codeUnitAt(2), equals(65165));
    });

    test('alif', () {
      expect(_processArabic('اَ').codeUnitAt(0), equals(65165));
    });

    test('ligatures', () {
      expect(_processArabic('الله').codeUnitAt(0), equals(65010));
    });

    test('position array passthrough', () {
      final Map<String, dynamic> result = processArabic(<String, dynamic>{
        'text': <dynamic>[
          <dynamic>['الله', 0, 0],
        ],
      }) as Map<String, dynamic>;
      final List<dynamic> text = result['text'] as List<dynamic>;
      expect(
        ((text[0] as List<dynamic>)[0] as String).codeUnitAt(0),
        equals(65010),
      );
    });
  });
}
