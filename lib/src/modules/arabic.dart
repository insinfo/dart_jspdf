/// jsPDF Arabic parser plugin - Dart port.
///
/// Converts Arabic letters to their contextual presentation forms
/// (isolated, final, initial, medial) and resolves the lam-alef, Allah and
/// shadda ligatures, so that Arabic text renders connected with fonts that
/// contain the Arabic Presentation Forms-A/B glyphs.
///
/// Ported from modules/arabic.js of jsPDF (Copyright (c) 2017 Aras Abbasi,
/// MIT License). The port is intentionally faithful, including the quirks of
/// the original implementation, so that the output is identical to jsPDF.
library;

import '../jspdf.dart';
import '../pubsub.dart';

/// Arabic shape substitutions (Arabic Substitution A).
///
/// Char code => presentation forms `[isolated, final, initial, medial]`
/// (shorter lists mean the letter lacks the later forms).
const Map<int, List<int>> arabicSubstitutionA = <int, List<int>>{
  0x0621: <int>[0xfe80], // ARABIC LETTER HAMZA
  0x0622: <int>[0xfe81, 0xfe82], // ARABIC LETTER ALEF WITH MADDA ABOVE
  0x0623: <int>[0xfe83, 0xfe84], // ARABIC LETTER ALEF WITH HAMZA ABOVE
  0x0624: <int>[0xfe85, 0xfe86], // ARABIC LETTER WAW WITH HAMZA ABOVE
  0x0625: <int>[0xfe87, 0xfe88], // ARABIC LETTER ALEF WITH HAMZA BELOW
  0x0626: <int>[
    0xfe89,
    0xfe8a,
    0xfe8b,
    0xfe8c
  ], // ARABIC LETTER YEH WITH HAMZA ABOVE
  0x0627: <int>[0xfe8d, 0xfe8e], // ARABIC LETTER ALEF
  0x0628: <int>[0xfe8f, 0xfe90, 0xfe91, 0xfe92], // ARABIC LETTER BEH
  0x0629: <int>[0xfe93, 0xfe94], // ARABIC LETTER TEH MARBUTA
  0x062a: <int>[0xfe95, 0xfe96, 0xfe97, 0xfe98], // ARABIC LETTER TEH
  0x062b: <int>[0xfe99, 0xfe9a, 0xfe9b, 0xfe9c], // ARABIC LETTER THEH
  0x062c: <int>[0xfe9d, 0xfe9e, 0xfe9f, 0xfea0], // ARABIC LETTER JEEM
  0x062d: <int>[0xfea1, 0xfea2, 0xfea3, 0xfea4], // ARABIC LETTER HAH
  0x062e: <int>[0xfea5, 0xfea6, 0xfea7, 0xfea8], // ARABIC LETTER KHAH
  0x062f: <int>[0xfea9, 0xfeaa], // ARABIC LETTER DAL
  0x0630: <int>[0xfeab, 0xfeac], // ARABIC LETTER THAL
  0x0631: <int>[0xfead, 0xfeae], // ARABIC LETTER REH
  0x0632: <int>[0xfeaf, 0xfeb0], // ARABIC LETTER ZAIN
  0x0633: <int>[0xfeb1, 0xfeb2, 0xfeb3, 0xfeb4], // ARABIC LETTER SEEN
  0x0634: <int>[0xfeb5, 0xfeb6, 0xfeb7, 0xfeb8], // ARABIC LETTER SHEEN
  0x0635: <int>[0xfeb9, 0xfeba, 0xfebb, 0xfebc], // ARABIC LETTER SAD
  0x0636: <int>[0xfebd, 0xfebe, 0xfebf, 0xfec0], // ARABIC LETTER DAD
  0x0637: <int>[0xfec1, 0xfec2, 0xfec3, 0xfec4], // ARABIC LETTER TAH
  0x0638: <int>[0xfec5, 0xfec6, 0xfec7, 0xfec8], // ARABIC LETTER ZAH
  0x0639: <int>[0xfec9, 0xfeca, 0xfecb, 0xfecc], // ARABIC LETTER AIN
  0x063a: <int>[0xfecd, 0xfece, 0xfecf, 0xfed0], // ARABIC LETTER GHAIN
  0x0641: <int>[0xfed1, 0xfed2, 0xfed3, 0xfed4], // ARABIC LETTER FEH
  0x0642: <int>[0xfed5, 0xfed6, 0xfed7, 0xfed8], // ARABIC LETTER QAF
  0x0643: <int>[0xfed9, 0xfeda, 0xfedb, 0xfedc], // ARABIC LETTER KAF
  0x0644: <int>[0xfedd, 0xfede, 0xfedf, 0xfee0], // ARABIC LETTER LAM
  0x0645: <int>[0xfee1, 0xfee2, 0xfee3, 0xfee4], // ARABIC LETTER MEEM
  0x0646: <int>[0xfee5, 0xfee6, 0xfee7, 0xfee8], // ARABIC LETTER NOON
  0x0647: <int>[0xfee9, 0xfeea, 0xfeeb, 0xfeec], // ARABIC LETTER HEH
  0x0648: <int>[0xfeed, 0xfeee], // ARABIC LETTER WAW
  0x0649: <int>[0xfeef, 0xfef0, 0xfbe8, 0xfbe9], // ARABIC LETTER ALEF MAKSURA
  0x064a: <int>[0xfef1, 0xfef2, 0xfef3, 0xfef4], // ARABIC LETTER YEH
  0x0671: <int>[0xfb50, 0xfb51], // ARABIC LETTER ALEF WASLA
  0x0677: <int>[0xfbdd], // ARABIC LETTER U WITH HAMZA ABOVE
  0x0679: <int>[0xfb66, 0xfb67, 0xfb68, 0xfb69], // ARABIC LETTER TTEH
  0x067a: <int>[0xfb5e, 0xfb5f, 0xfb60, 0xfb61], // ARABIC LETTER TTEHEH
  0x067b: <int>[0xfb52, 0xfb53, 0xfb54, 0xfb55], // ARABIC LETTER BEEH
  0x067e: <int>[0xfb56, 0xfb57, 0xfb58, 0xfb59], // ARABIC LETTER PEH
  0x067f: <int>[0xfb62, 0xfb63, 0xfb64, 0xfb65], // ARABIC LETTER TEHEH
  0x0680: <int>[0xfb5a, 0xfb5b, 0xfb5c, 0xfb5d], // ARABIC LETTER BEHEH
  0x0683: <int>[0xfb76, 0xfb77, 0xfb78, 0xfb79], // ARABIC LETTER NYEH
  0x0684: <int>[0xfb72, 0xfb73, 0xfb74, 0xfb75], // ARABIC LETTER DYEH
  0x0686: <int>[0xfb7a, 0xfb7b, 0xfb7c, 0xfb7d], // ARABIC LETTER TCHEH
  0x0687: <int>[0xfb7e, 0xfb7f, 0xfb80, 0xfb81], // ARABIC LETTER TCHEHEH
  0x0688: <int>[0xfb88, 0xfb89], // ARABIC LETTER DDAL
  0x068c: <int>[0xfb84, 0xfb85], // ARABIC LETTER DAHAL
  0x068d: <int>[0xfb82, 0xfb83], // ARABIC LETTER DDAHAL
  0x068e: <int>[0xfb86, 0xfb87], // ARABIC LETTER DUL
  0x0691: <int>[0xfb8c, 0xfb8d], // ARABIC LETTER RREH
  0x0698: <int>[0xfb8a, 0xfb8b], // ARABIC LETTER JEH
  0x06a4: <int>[0xfb6a, 0xfb6b, 0xfb6c, 0xfb6d], // ARABIC LETTER VEH
  0x06a6: <int>[0xfb6e, 0xfb6f, 0xfb70, 0xfb71], // ARABIC LETTER PEHEH
  0x06a9: <int>[0xfb8e, 0xfb8f, 0xfb90, 0xfb91], // ARABIC LETTER KEHEH
  0x06ad: <int>[0xfbd3, 0xfbd4, 0xfbd5, 0xfbd6], // ARABIC LETTER NG
  0x06af: <int>[0xfb92, 0xfb93, 0xfb94, 0xfb95], // ARABIC LETTER GAF
  0x06b1: <int>[0xfb9a, 0xfb9b, 0xfb9c, 0xfb9d], // ARABIC LETTER NGOEH
  0x06b3: <int>[0xfb96, 0xfb97, 0xfb98, 0xfb99], // ARABIC LETTER GUEH
  0x06ba: <int>[0xfb9e, 0xfb9f], // ARABIC LETTER NOON GHUNNA
  0x06bb: <int>[0xfba0, 0xfba1, 0xfba2, 0xfba3], // ARABIC LETTER RNOON
  0x06be: <int>[
    0xfbaa,
    0xfbab,
    0xfbac,
    0xfbad
  ], // ARABIC LETTER HEH DOACHASHMEE
  0x06c0: <int>[0xfba4, 0xfba5], // ARABIC LETTER HEH WITH YEH ABOVE
  0x06c1: <int>[0xfba6, 0xfba7, 0xfba8, 0xfba9], // ARABIC LETTER HEH GOAL
  0x06c5: <int>[0xfbe0, 0xfbe1], // ARABIC LETTER KIRGHIZ OE
  0x06c6: <int>[0xfbd9, 0xfbda], // ARABIC LETTER OE
  0x06c7: <int>[0xfbd7, 0xfbd8], // ARABIC LETTER U
  0x06c8: <int>[0xfbdb, 0xfbdc], // ARABIC LETTER YU
  0x06c9: <int>[0xfbe2, 0xfbe3], // ARABIC LETTER KIRGHIZ YU
  0x06cb: <int>[0xfbde, 0xfbdf], // ARABIC LETTER VE
  0x06cc: <int>[0xfbfc, 0xfbfd, 0xfbfe, 0xfbff], // ARABIC LETTER FARSI YEH
  0x06d0: <int>[0xfbe4, 0xfbe5, 0xfbe6, 0xfbe7], // ARABIC LETTER E
  0x06d2: <int>[0xfbae, 0xfbaf], // ARABIC LETTER YEH BARREE
  0x06d3: <int>[0xfbb0, 0xfbb1], // ARABIC LETTER YEH BARREE WITH HAMZA ABOVE
};

/// Ligature tree: each key leads either to a nested map (the ligature
/// continues) or to the code point of the resulting ligature.
const Map<int, Object> arabicLigatures = <int, Object>{
  0xfedf: <int, Object>{
    0xfe82:
        0xfef5, // ARABIC LIGATURE LAM WITH ALEF WITH MADDA ABOVE ISOLATED FORM
    0xfe84:
        0xfef7, // ARABIC LIGATURE LAM WITH ALEF WITH HAMZA ABOVE ISOLATED FORM
    0xfe88:
        0xfef9, // ARABIC LIGATURE LAM WITH ALEF WITH HAMZA BELOW ISOLATED FORM
    0xfe8e: 0xfefb, // ARABIC LIGATURE LAM WITH ALEF ISOLATED FORM
  },
  0xfee0: <int, Object>{
    0xfe82: 0xfef6, // ARABIC LIGATURE LAM WITH ALEF WITH MADDA ABOVE FINAL FORM
    0xfe84: 0xfef8, // ARABIC LIGATURE LAM WITH ALEF WITH HAMZA ABOVE FINAL FORM
    0xfe88: 0xfefa, // ARABIC LIGATURE LAM WITH ALEF WITH HAMZA BELOW FINAL FORM
    0xfe8e: 0xfefc, // ARABIC LIGATURE LAM WITH ALEF FINAL FORM
  },
  // ALLAH
  0xfe8d: <int, Object>{
    0xfedf: <int, Object>{
      0xfee0: <int, Object>{0xfeea: 0xfdf2},
    },
  },
  0x0651: <int, Object>{
    0x064c: 0xfc5e, // Shadda + Dammatan
    0x064d: 0xfc5f, // Shadda + Kasratan
    0x064e: 0xfc60, // Shadda + Fatha
    0x064f: 0xfc61, // Shadda + Damma
    0x0650: 0xfc62, // Shadda + Kasra
  },
};

/// Arabic diacritics (harakat) recognised by [ArabicParser.isArabicDiacritic],
/// mapped to their shadda ligature.
const Map<int, int> arabicDiacritics = <int, int>{
  1612: 64606, // Shadda + Dammatan
  1613: 64607, // Shadda + Kasratan
  1614: 64608, // Shadda + Fatha
  1615: 64609, // Shadda + Damma
  1616: 64610, // Shadda + Kasra
};

/// Alef letters (alef with madda, hamza above, hamza below, plain alef).
const List<int> arabicAlfLetters = <int>[1570, 1571, 1573, 1575];

/// [ArabicParser.getCorrectForm] result: the letter keeps its form.
const int arabicNoChangeInForm = -1;

/// [ArabicParser.getCorrectForm] result: isolated form.
const int arabicIsolatedForm = 0;

/// [ArabicParser.getCorrectForm] result: final form.
const int arabicFinalForm = 1;

/// [ArabicParser.getCorrectForm] result: initial form.
const int arabicInitialForm = 2;

/// [ArabicParser.getCorrectForm] result: medial form.
const int arabicMedialForm = 3;

/// Port of `jsPDF.API.__arabicParser__`.
///
/// Every predicate receives a single character (a UTF-16 code unit string)
/// or `null` (the JavaScript `undefined` used for missing neighbours).
abstract final class ArabicParser {
  /// Whether [letter] has an entry in [arabicSubstitutionA].
  static bool isInArabicSubstitutionA(String? letter) {
    return letter != null &&
        letter.isNotEmpty &&
        arabicSubstitutionA.containsKey(letter.codeUnitAt(0));
  }

  /// Whether every code unit of [letter] is in an Arabic block
  /// (U+0600-06FF, U+0750-077F, U+08A0-08FF, U+FB50-FDFF, U+FE70-FEFF).
  static bool isArabicLetter(String? letter) {
    if (letter == null || letter.isEmpty) {
      return false;
    }
    for (int i = 0; i < letter.length; i++) {
      final int c = letter.codeUnitAt(i);
      final bool inRange = (c >= 0x0600 && c <= 0x06ff) ||
          (c >= 0x0750 && c <= 0x077f) ||
          (c >= 0x08a0 && c <= 0x08ff) ||
          (c >= 0xfb50 && c <= 0xfdff) ||
          (c >= 0xfe70 && c <= 0xfeff);
      if (!inRange) {
        return false;
      }
    }
    return true;
  }

  /// Whether [letter] only joins to the right (has at most two forms).
  static bool isArabicEndLetter(String? letter) {
    return isArabicLetter(letter) &&
        isInArabicSubstitutionA(letter) &&
        arabicSubstitutionA[letter!.codeUnitAt(0)]!.length <= 2;
  }

  /// Whether [letter] is one of [arabicAlfLetters].
  static bool isArabicAlfLetter(String? letter) {
    return isArabicLetter(letter) &&
        arabicAlfLetters.contains(letter!.codeUnitAt(0));
  }

  /// Whether [letter] has an isolated presentation form.
  static bool arabicLetterHasIsolatedForm(String? letter) {
    return _formCount(letter) >= 1;
  }

  /// Whether [letter] has a final presentation form.
  static bool arabicLetterHasFinalForm(String? letter) {
    return _formCount(letter) >= 2;
  }

  /// Whether [letter] has an initial presentation form.
  static bool arabicLetterHasInitialForm(String? letter) {
    return _formCount(letter) >= 3;
  }

  /// Whether [letter] has a medial presentation form.
  static bool arabicLetterHasMedialForm(String? letter) {
    return _formCount(letter) == 4;
  }

  /// Number of presentation forms of [letter] (0 when not tabulated).
  static int _formCount(String? letter) {
    if (!isArabicLetter(letter) || !isInArabicSubstitutionA(letter)) {
      return 0;
    }
    return arabicSubstitutionA[letter!.codeUnitAt(0)]!.length;
  }

  /// Whether [letter] is one of [arabicDiacritics].
  static bool isArabicDiacritic(String? letter) {
    return letter != null &&
        letter.isNotEmpty &&
        arabicDiacritics.containsKey(letter.codeUnitAt(0));
  }

  /// Replaces ligature sequences of [letters] (already shaped) using
  /// [arabicLigatures].
  static String resolveLigatures(String letters) {
    Object tmpLigatures = arabicLigatures;
    final StringBuffer result = StringBuffer();
    int effectedLetters = 0;

    for (int i = 0; i < letters.length; i += 1) {
      final Object? next = tmpLigatures is Map<int, Object>
          ? tmpLigatures[letters.codeUnitAt(i)]
          : null;
      if (next != null) {
        effectedLetters++;
        tmpLigatures = next;

        if (tmpLigatures is int) {
          result.writeCharCode(tmpLigatures);
          tmpLigatures = arabicLigatures;
          effectedLetters = 0;
        }
        if (i == letters.length - 1) {
          tmpLigatures = arabicLigatures;
          result.write(_charAt(letters, i - (effectedLetters - 1)));
          i = i - (effectedLetters - 1);
          effectedLetters = 0;
        }
      } else {
        tmpLigatures = arabicLigatures;
        result.write(_charAt(letters, i - effectedLetters));
        i = i - effectedLetters;
        effectedLetters = 0;
      }
    }

    return result.toString();
  }

  /// Returns the index of the presentation form (see [arabicIsolatedForm],
  /// [arabicFinalForm], [arabicInitialForm], [arabicMedialForm]) that
  /// [currentChar] takes between [beforeChar] and [nextChar], or `-1` when
  /// it is not an Arabic letter or has no tabulated forms.
  static int getCorrectForm(
    String? currentChar,
    String? beforeChar,
    String? nextChar,
  ) {
    if (!isArabicLetter(currentChar)) {
      return -1;
    }

    if (isInArabicSubstitutionA(currentChar) == false) {
      return arabicNoChangeInForm;
    }
    if (!arabicLetterHasFinalForm(currentChar) ||
        (!isArabicLetter(beforeChar) && !isArabicLetter(nextChar)) ||
        (!isArabicLetter(nextChar) && isArabicEndLetter(beforeChar)) ||
        (isArabicEndLetter(currentChar) && !isArabicLetter(beforeChar)) ||
        (isArabicEndLetter(currentChar) && isArabicAlfLetter(beforeChar)) ||
        (isArabicEndLetter(currentChar) && isArabicEndLetter(beforeChar))) {
      return arabicIsolatedForm;
    }

    if (arabicLetterHasMedialForm(currentChar) &&
        isArabicLetter(beforeChar) &&
        !isArabicEndLetter(beforeChar) &&
        isArabicLetter(nextChar) &&
        arabicLetterHasFinalForm(nextChar)) {
      return arabicMedialForm;
    }

    if (isArabicEndLetter(currentChar) || !isArabicLetter(nextChar)) {
      return arabicFinalForm;
    }
    return arabicInitialForm;
  }

  /// Shapes a single string (port of the private `parseArabic`).
  ///
  /// Faithful quirk: the original splits on the *literal* string `"\s+"`
  /// (not a regular expression), so words are effectively not split and
  /// only that literal sequence is replaced by a space.
  static bool _mayNeedShaping(String text) {
    for (int i = 0; i < text.length; i++) {
      final int c = text.codeUnitAt(i);
      if (c < 0x0600) {
        if (c == 0x5c) return true; // backslash: possible literal "\s+"
        continue;
      }
      if (c <= 0x08ff ||
          (c >= 0xfb50 && c <= 0xfdff) ||
          (c >= 0xfe70 && c <= 0xfeff)) {
        return true;
      }
    }
    return false;
  }

  static String parseArabic(String? text) {
    final String input = text ?? '';
    if (!_mayNeedShaping(input)) {
      // Fast path: no Arabic character (and no literal `\s+`, which the
      // split below would turn into a space): the text is unchanged.
      return input;
    }
    final List<String> words = input.split(r'\s+');
    final List<String> newWords = <String>[];
    for (final String word in words) {
      final StringBuffer shaped = StringBuffer();
      for (int j = 0; j < word.length; j += 1) {
        final String currentLetter = word[j];
        final String? prevLetter = j > 0 ? word[j - 1] : null;
        final String? nextLetter = j + 1 < word.length ? word[j + 1] : null;
        if (isArabicLetter(currentLetter)) {
          final int position =
              getCorrectForm(currentLetter, prevLetter, nextLetter);
          if (position != -1) {
            shaped.writeCharCode(
              arabicSubstitutionA[currentLetter.codeUnitAt(0)]![position],
            );
          } else {
            shaped.write(currentLetter);
          }
        } else {
          shaped.write(currentLetter);
        }
      }
      newWords.add(resolveLigatures(shaped.toString()));
    }
    return newWords.join(' ');
  }

  /// Port of `processArabic`, with the exact JavaScript semantics.
  ///
  /// - A `String` returns the shaped string.
  /// - A `Map` with a `'text'` entry is mutated and returned: a string text
  ///   is shaped; a list text becomes a list of lists, where `[t, x, y]`
  ///   entries become `[shaped, x, y]` and plain strings become `[shaped]`.
  static Object processArabic(Object? input) {
    if (input is String) {
      return parseArabic(input);
    }
    if (input is! Map) {
      throw ArgumentError.value(input, 'input', 'Expected a String or a Map');
    }
    final Object? text = input['text'];
    if (text is List) {
      final List<dynamic> tmpText = <dynamic>[];
      for (final Object? item in text) {
        if (item is List) {
          tmpText.add(<dynamic>[
            parseArabic(_asText(item.isNotEmpty ? item[0] : null)),
            item.length > 1 ? item[1] : null,
            item.length > 2 ? item[2] : null,
          ]);
        } else {
          tmpText.add(<dynamic>[parseArabic(_asText(item))]);
        }
      }
      input['text'] = tmpText;
    } else {
      input['text'] = parseArabic(_asText(text));
    }
    return input;
  }

  static String? _asText(Object? value) => value?.toString();

  /// JavaScript `String.prototype.charAt`: empty when out of range.
  static String _charAt(String s, int index) =>
      index >= 0 && index < s.length ? s[index] : '';
}

/// Shapes Arabic text (port of `jsPDF.API.processArabic`).
///
/// See [ArabicParser.processArabic] for the accepted inputs.
Object processArabic(Object? input) => ArabicParser.processArabic(input);

// ============================================================================
// jsPDF plugin ('preProcessText' hook)
// ============================================================================

/// Applies the Arabic shaping hook to a text event [payload].
///
/// Port of the `preProcessText` handler registered by arabic.js. The payload
/// follows jsPDF's shape:
/// `{'text': String | List, 'x': ..., 'y': ..., 'options': Map, 'mutex': ...}`.
/// The hook does not read any option.
///
/// Difference from the original: list elements keep their shape (a `String`
/// stays a `String`, a `[text, x, y]` list keeps its extra entries) instead
/// of every string being wrapped into a one-element list, so the hook is
/// transparent to a `List<String>` text pipeline. Use
/// [ArabicParser.processArabic] for the exact JavaScript shapes.
void applyArabicToTextPayload(Map<dynamic, dynamic> payload) {
  final Object? text = payload['text'];
  if (text is String) {
    payload['text'] = ArabicParser.parseArabic(text);
    return;
  }
  if (text is! List) {
    payload['text'] = ArabicParser.parseArabic(text?.toString());
    return;
  }
  final List<Object?> mapped = <Object?>[];
  bool allStrings = true;
  for (final Object? item in text) {
    if (item is String) {
      mapped.add(ArabicParser.parseArabic(item));
    } else if (item is List && item.isNotEmpty) {
      allStrings = false;
      mapped.add(<dynamic>[
        ArabicParser.parseArabic(item[0]?.toString()),
        ...item.skip(1),
      ]);
    } else {
      allStrings = false;
      mapped.add(item);
    }
  }
  payload['text'] = allStrings ? List<String>.from(mapped) : mapped;
}

/// Subscribes the Arabic shaping hook to [events] on [topic].
///
/// jsPDF registers this hook on `preProcessText`. Returns the subscription
/// token.
String subscribeArabicPlugin(
  PubSub events, {
  String topic = 'preProcessText',
}) {
  return events.subscribe(topic, (List<dynamic> args) {
    if (args.isNotEmpty && args[0] is Map) {
      applyArabicToTextPayload(args[0] as Map<dynamic, dynamic>);
    }
  });
}

/// Attaches the Arabic plugin to [doc] (see [subscribeArabicPlugin]).
///
/// Returns the subscription token, usable with `doc.events.unsubscribe`.
/// Calling it again on the same document returns the existing token.
String installArabicPlugin(JsPdf doc, {String topic = 'preProcessText'}) {
  // Idempotent per document and topic: JsPdf installs it by default.
  final String key = 'arabicPluginToken:$topic';
  final Object? existing = doc.pluginData[key];
  if (existing is String &&
      (doc.events.topics[topic]?.containsKey(existing) ?? false)) {
    return existing;
  }
  final String token = subscribeArabicPlugin(doc.events, topic: topic);
  doc.pluginData[key] = token;
  return token;
}
