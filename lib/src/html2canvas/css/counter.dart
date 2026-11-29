/// `list-style-type` values and counter text generation — port of
/// html2canvas `property-descriptors/list-style-type.ts` and
/// `types/functions/counter.ts`.
library;

import '../core.dart' show containsFlag;

/// CSS `list-style-type` keywords supported by the counter generator.
enum ListStyleType {
  none('none'),
  disc('disc'),
  circle('circle'),
  square('square'),
  decimal('decimal'),
  cjkDecimal('cjk-decimal'),
  decimalLeadingZero('decimal-leading-zero'),
  lowerRoman('lower-roman'),
  upperRoman('upper-roman'),
  lowerGreek('lower-greek'),
  lowerAlpha('lower-alpha'),
  upperAlpha('upper-alpha'),
  arabicIndic('arabic-indic'),
  armenian('armenian'),
  bengali('bengali'),
  cambodian('cambodian'),
  cjkEarthlyBranch('cjk-earthly-branch'),
  cjkHeavenlyStem('cjk-heavenly-stem'),
  cjkIdeographic('cjk-ideographic'),
  devanagari('devanagari'),
  ethiopicNumeric('ethiopic-numeric'),
  georgian('georgian'),
  gujarati('gujarati'),
  gurmukhi('gurmukhi'),
  hebrew('hebrew'),
  hiragana('hiragana'),
  hiraganaIroha('hiragana-iroha'),
  japaneseFormal('japanese-formal'),
  japaneseInformal('japanese-informal'),
  kannada('kannada'),
  katakana('katakana'),
  katakanaIroha('katakana-iroha'),
  khmer('khmer'),
  koreanHangulFormal('korean-hangul-formal'),
  koreanHanjaFormal('korean-hanja-formal'),
  koreanHanjaInformal('korean-hanja-informal'),
  lao('lao'),
  lowerArmenian('lower-armenian'),
  malayalam('malayalam'),
  mongolian('mongolian'),
  myanmar('myanmar'),
  oriya('oriya'),
  persian('persian'),
  simpChineseFormal('simp-chinese-formal'),
  simpChineseInformal('simp-chinese-informal'),
  tamil('tamil'),
  telugu('telugu'),
  thai('thai'),
  tibetan('tibetan'),
  tradChineseFormal('trad-chinese-formal'),
  tradChineseInformal('trad-chinese-informal'),
  upperArmenian('upper-armenian'),
  disclosureOpen('disclosure-open'),
  disclosureClosed('disclosure-closed');

  /// CSS keyword.
  final String cssName;

  const ListStyleType(this.cssName);

  /// Parses a CSS keyword (`lower-alpha` and `lower-latin` are aliases).
  static ListStyleType parse(String value) {
    if (value == 'lower-latin') return ListStyleType.lowerAlpha;
    if (value == 'upper-latin') return ListStyleType.upperAlpha;
    for (final ListStyleType type in ListStyleType.values) {
      if (type.cssName == value) return type;
    }
    return ListStyleType.none;
  }
}

/// Counter state used while cloning (`counter-reset`/`counter-increment`).
class CounterState {
  final Map<String, List<int>> _counters = <String, List<int>>{};

  /// Current value of counter [name] (1 if undefined).
  int getCounterValue(String name) {
    final List<int>? counter = _counters[name];
    if (counter != null && counter.isNotEmpty) return counter.last;
    return 1;
  }

  /// All nested values of counter [name].
  List<int> getCounterValues(String name) =>
      List<int>.unmodifiable(_counters[name] ?? const <int>[]);

  /// Pops the innermost value of each counter in [counters].
  void pop(List<String> counters) {
    for (final String counter in counters) {
      final List<int>? values = _counters[counter];
      if (values != null && values.isNotEmpty) values.removeLast();
    }
  }

  /// Applies increments/resets and returns the names of the counters reset
  /// (to be popped after the subtree).
  List<String> parse({
    required List<MapEntry<String, int>>? counterIncrement,
    required List<MapEntry<String, int>> counterReset,
  }) {
    bool canReset = true;
    if (counterIncrement != null) {
      for (final MapEntry<String, int> entry in counterIncrement) {
        final List<int>? counter = _counters[entry.key];
        if (counter != null && entry.value != 0) {
          canReset = false;
          if (counter.isEmpty) counter.add(1);
          counter[counter.length - 1] += entry.value;
        }
      }
    }
    final List<String> counterNames = <String>[];
    if (canReset) {
      for (final MapEntry<String, int> entry in counterReset) {
        counterNames.add(entry.key);
        _counters.putIfAbsent(entry.key, () => <int>[]).add(entry.value);
      }
    }
    return counterNames;
  }
}

class _CounterSymbols {
  final List<int> integers;
  final List<String> values;

  const _CounterSymbols(this.integers, this.values);
}

const _CounterSymbols _romanUpper = _CounterSymbols(
  <int>[1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1],
  <String>[
    'M',
    'CM',
    'D',
    'CD',
    'C',
    'XC',
    'L',
    'XL',
    'X',
    'IX',
    'V',
    'IV',
    'I'
  ],
);

const _CounterSymbols _armenian = _CounterSymbols(
  <int>[
    9000,
    8000,
    7000,
    6000,
    5000,
    4000,
    3000,
    2000,
    1000,
    900,
    800,
    700,
    600,
    500,
    400,
    300,
    200,
    100,
    90,
    80,
    70,
    60,
    50,
    40,
    30,
    20,
    10,
    9,
    8,
    7,
    6,
    5,
    4,
    3,
    2,
    1
  ],
  <String>[
    'Ք',
    'Փ',
    'Ւ',
    'Ց',
    'Ր',
    'Տ',
    'Վ',
    'Ս',
    'Ռ',
    'Ջ',
    'Պ',
    'Չ',
    'Ո',
    'Շ',
    'Ն',
    'Յ',
    'Մ',
    'Ճ',
    'Ղ',
    'Ձ',
    'Հ',
    'Կ',
    'Ծ',
    'Խ',
    'Լ',
    'Ի',
    'Ժ',
    'Թ',
    'Ը',
    'Է',
    'Զ',
    'Ե',
    'Դ',
    'Գ',
    'Բ',
    'Ա'
  ],
);

const _CounterSymbols _hebrew = _CounterSymbols(
  <int>[
    10000,
    9000,
    8000,
    7000,
    6000,
    5000,
    4000,
    3000,
    2000,
    1000,
    400,
    300,
    200,
    100,
    90,
    80,
    70,
    60,
    50,
    40,
    30,
    20,
    19,
    18,
    17,
    16,
    15,
    10,
    9,
    8,
    7,
    6,
    5,
    4,
    3,
    2,
    1
  ],
  <String>[
    'י׳',
    'ט׳',
    'ח׳',
    'ז׳',
    'ו׳',
    'ה׳',
    'ד׳',
    'ג׳',
    'ב׳',
    'א׳',
    'ת',
    'ש',
    'ר',
    'ק',
    'צ',
    'פ',
    'ע',
    'ס',
    'נ',
    'מ',
    'ל',
    'כ',
    'יט',
    'יח',
    'יז',
    'טז',
    'טו',
    'י',
    'ט',
    'ח',
    'ז',
    'ו',
    'ה',
    'ד',
    'ג',
    'ב',
    'א'
  ],
);

const _CounterSymbols _georgian = _CounterSymbols(
  <int>[
    10000,
    9000,
    8000,
    7000,
    6000,
    5000,
    4000,
    3000,
    2000,
    1000,
    900,
    800,
    700,
    600,
    500,
    400,
    300,
    200,
    100,
    90,
    80,
    70,
    60,
    50,
    40,
    30,
    20,
    10,
    9,
    8,
    7,
    6,
    5,
    4,
    3,
    2,
    1
  ],
  <String>[
    'ჵ',
    'ჰ',
    'ჯ',
    'ჴ',
    'ხ',
    'ჭ',
    'წ',
    'ძ',
    'ც',
    'ჩ',
    'შ',
    'ყ',
    'ღ',
    'ქ',
    'ფ',
    'ჳ',
    'ტ',
    'ს',
    'რ',
    'ჟ',
    'პ',
    'ო',
    'ჲ',
    'ნ',
    'მ',
    'ლ',
    'კ',
    'ი',
    'თ',
    'ჱ',
    'ზ',
    'ვ',
    'ე',
    'დ',
    'გ',
    'ბ',
    'ა'
  ],
);

String _createAdditiveCounter(int value, int min, int max,
    _CounterSymbols symbols, ListStyleType fallback, String suffix) {
  if (value < min || value > max) {
    return createCounterText(value, fallback, suffix.isNotEmpty);
  }
  final StringBuffer string = StringBuffer();
  int remaining = value;
  for (int index = 0; index < symbols.integers.length; index++) {
    final int integer = symbols.integers[index];
    while (remaining >= integer) {
      remaining -= integer;
      string.write(symbols.values[index]);
    }
  }
  return '$string$suffix';
}

String _createCounterStyleWithSymbolResolver(
    double value,
    int codePointRangeLength,
    bool isNumeric,
    String Function(double) resolver) {
  String string = '';
  do {
    if (!isNumeric) value--;
    string = resolver(value) + string;
    value /= codePointRangeLength;
  } while (value * codePointRangeLength >= codePointRangeLength);
  return string;
}

String _createCounterStyleFromRange(int value, int codePointRangeStart,
    int codePointRangeEnd, bool isNumeric, String suffix) {
  final int codePointRangeLength = codePointRangeEnd - codePointRangeStart + 1;
  return (value < 0 ? '-' : '') +
      _createCounterStyleWithSymbolResolver(
          value.abs().toDouble(),
          codePointRangeLength,
          isNumeric,
          (double codePoint) => String.fromCharCode(
              (codePoint % codePointRangeLength).floor() +
                  codePointRangeStart)) +
      suffix;
}

String _createCounterStyleFromSymbols(int value, String symbols,
    [String suffix = '. ']) {
  final List<String> chars =
      symbols.runes.map((int r) => String.fromCharCode(r)).toList();
  final int codePointRangeLength = chars.length;
  return _createCounterStyleWithSymbolResolver(
          value.abs().toDouble(),
          codePointRangeLength,
          false,
          (double codePoint) =>
              chars[(codePoint % codePointRangeLength).floor()]) +
      suffix;
}

const int _cjkZeros = 1 << 0;
const int _cjkTenCoefficients = 1 << 1;
const int _cjkTenHighCoefficients = 1 << 2;
const int _cjkHundredCoefficients = 1 << 3;

String _createCjkCounter(int value, String numbers, String multipliers,
    String negativeSign, String suffix, int flags) {
  if (value < -9999 || value > 9999) {
    return createCounterText(
        value, ListStyleType.cjkDecimal, suffix.isNotEmpty);
  }
  int tmp = value.abs();
  String string = suffix;
  if (tmp == 0) return numbers[0] + string;

  for (int digit = 0; tmp > 0 && digit <= 4; digit++) {
    final int coefficient = tmp % 10;
    if (coefficient == 0 && containsFlag(flags, _cjkZeros) && string != '') {
      string = numbers[coefficient] + string;
    } else if (coefficient > 1 ||
        (coefficient == 1 && digit == 0) ||
        (coefficient == 1 &&
            digit == 1 &&
            containsFlag(flags, _cjkTenCoefficients)) ||
        (coefficient == 1 &&
            digit == 1 &&
            containsFlag(flags, _cjkTenHighCoefficients) &&
            value > 100) ||
        (coefficient == 1 &&
            digit > 1 &&
            containsFlag(flags, _cjkHundredCoefficients))) {
      string = numbers[coefficient] +
          (digit > 0 ? multipliers[digit - 1] : '') +
          string;
    } else if (coefficient == 1 && digit > 0) {
      string = multipliers[digit - 1] + string;
    }
    tmp = tmp ~/ 10;
  }
  return (value < 0 ? negativeSign : '') + string;
}

const String _chineseInformalMultipliers = '十百千萬';
const String _chineseFormalMultipliers = '拾佰仟萬';
const String _japaneseNegative = 'マイナス';
const String _koreanNegative = '마이너스';

/// Creates the marker text for counter [value] in list style [type]; with
/// [appendSuffix] the style's suffix (`. `, `、`...) is added.
String createCounterText(int value, ListStyleType type, bool appendSuffix) {
  final String defaultSuffix = appendSuffix ? '. ' : '';
  final String cjkSuffix = appendSuffix ? '、' : '';
  final String koreanSuffix = appendSuffix ? ', ' : '';
  final String spaceSuffix = appendSuffix ? ' ' : '';
  switch (type) {
    case ListStyleType.disc:
      return '•$spaceSuffix';
    case ListStyleType.circle:
      return '◦$spaceSuffix';
    case ListStyleType.square:
      return '◾$spaceSuffix';
    case ListStyleType.decimalLeadingZero:
      final String string =
          _createCounterStyleFromRange(value, 48, 57, true, defaultSuffix);
      return string.length < 4 ? '0$string' : string;
    case ListStyleType.cjkDecimal:
      return _createCounterStyleFromSymbols(value, '〇一二三四五六七八九', cjkSuffix);
    case ListStyleType.lowerRoman:
      return _createAdditiveCounter(
              value, 1, 3999, _romanUpper, ListStyleType.decimal, defaultSuffix)
          .toLowerCase();
    case ListStyleType.upperRoman:
      return _createAdditiveCounter(
          value, 1, 3999, _romanUpper, ListStyleType.decimal, defaultSuffix);
    case ListStyleType.lowerGreek:
      return _createCounterStyleFromRange(
          value, 945, 969, false, defaultSuffix);
    case ListStyleType.lowerAlpha:
      return _createCounterStyleFromRange(value, 97, 122, false, defaultSuffix);
    case ListStyleType.upperAlpha:
      return _createCounterStyleFromRange(value, 65, 90, false, defaultSuffix);
    case ListStyleType.arabicIndic:
      return _createCounterStyleFromRange(
          value, 1632, 1641, true, defaultSuffix);
    case ListStyleType.armenian:
    case ListStyleType.upperArmenian:
      return _createAdditiveCounter(
          value, 1, 9999, _armenian, ListStyleType.decimal, defaultSuffix);
    case ListStyleType.lowerArmenian:
      return _createAdditiveCounter(
              value, 1, 9999, _armenian, ListStyleType.decimal, defaultSuffix)
          .toLowerCase();
    case ListStyleType.bengali:
      return _createCounterStyleFromRange(
          value, 2534, 2543, true, defaultSuffix);
    case ListStyleType.cambodian:
    case ListStyleType.khmer:
      return _createCounterStyleFromRange(
          value, 6112, 6121, true, defaultSuffix);
    case ListStyleType.cjkEarthlyBranch:
      return _createCounterStyleFromSymbols(value, '子丑寅卯辰巳午未申酉戌亥', cjkSuffix);
    case ListStyleType.cjkHeavenlyStem:
      return _createCounterStyleFromSymbols(value, '甲乙丙丁戊己庚辛壬癸', cjkSuffix);
    case ListStyleType.cjkIdeographic:
    case ListStyleType.tradChineseInformal:
      return _createCjkCounter(
          value,
          '零一二三四五六七八九',
          _chineseInformalMultipliers,
          '負',
          cjkSuffix,
          _cjkTenCoefficients |
              _cjkTenHighCoefficients |
              _cjkHundredCoefficients);
    case ListStyleType.tradChineseFormal:
      return _createCjkCounter(
          value,
          '零壹貳參肆伍陸柒捌玖',
          _chineseFormalMultipliers,
          '負',
          cjkSuffix,
          _cjkZeros |
              _cjkTenCoefficients |
              _cjkTenHighCoefficients |
              _cjkHundredCoefficients);
    case ListStyleType.simpChineseInformal:
      return _createCjkCounter(
          value,
          '零一二三四五六七八九',
          _chineseInformalMultipliers,
          '负',
          cjkSuffix,
          _cjkTenCoefficients |
              _cjkTenHighCoefficients |
              _cjkHundredCoefficients);
    case ListStyleType.simpChineseFormal:
      return _createCjkCounter(
          value,
          '零壹贰叁肆伍陆柒捌玖',
          _chineseFormalMultipliers,
          '负',
          cjkSuffix,
          _cjkZeros |
              _cjkTenCoefficients |
              _cjkTenHighCoefficients |
              _cjkHundredCoefficients);
    case ListStyleType.japaneseInformal:
      return _createCjkCounter(
          value, '〇一二三四五六七八九', '十百千万', _japaneseNegative, cjkSuffix, 0);
    case ListStyleType.japaneseFormal:
      return _createCjkCounter(value, '零壱弐参四伍六七八九', '拾百千万', _japaneseNegative,
          cjkSuffix, _cjkZeros | _cjkTenCoefficients | _cjkTenHighCoefficients);
    case ListStyleType.koreanHangulFormal:
      return _createCjkCounter(
          value,
          '영일이삼사오육칠팔구',
          '십백천만',
          _koreanNegative,
          koreanSuffix,
          _cjkZeros | _cjkTenCoefficients | _cjkTenHighCoefficients);
    case ListStyleType.koreanHanjaInformal:
      return _createCjkCounter(
          value, '零一二三四五六七八九', '十百千萬', _koreanNegative, koreanSuffix, 0);
    case ListStyleType.koreanHanjaFormal:
      return _createCjkCounter(
          value,
          '零壹貳參四五六七八九',
          '拾百千',
          _koreanNegative,
          koreanSuffix,
          _cjkZeros | _cjkTenCoefficients | _cjkTenHighCoefficients);
    case ListStyleType.devanagari:
      return _createCounterStyleFromRange(
          value, 0x966, 0x96f, true, defaultSuffix);
    case ListStyleType.georgian:
      return _createAdditiveCounter(
          value, 1, 19999, _georgian, ListStyleType.decimal, defaultSuffix);
    case ListStyleType.gujarati:
      return _createCounterStyleFromRange(
          value, 0xae6, 0xaef, true, defaultSuffix);
    case ListStyleType.gurmukhi:
      return _createCounterStyleFromRange(
          value, 0xa66, 0xa6f, true, defaultSuffix);
    case ListStyleType.hebrew:
      return _createAdditiveCounter(
          value, 1, 10999, _hebrew, ListStyleType.decimal, defaultSuffix);
    case ListStyleType.hiragana:
      return _createCounterStyleFromSymbols(
          value, 'あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわゐゑをん');
    case ListStyleType.hiraganaIroha:
      return _createCounterStyleFromSymbols(
          value, 'いろはにほへとちりぬるをわかよたれそつねならむうゐのおくやまけふこえてあさきゆめみしゑひもせす');
    case ListStyleType.kannada:
      return _createCounterStyleFromRange(
          value, 0xce6, 0xcef, true, defaultSuffix);
    case ListStyleType.katakana:
      return _createCounterStyleFromSymbols(
          value, 'アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヰヱヲン', cjkSuffix);
    case ListStyleType.katakanaIroha:
      return _createCounterStyleFromSymbols(
          value, 'イロハニホヘトチリヌルヲワカヨタレソツネナラムウヰノオクヤマケフコエテアサキユメミシヱヒモセス', cjkSuffix);
    case ListStyleType.lao:
      return _createCounterStyleFromRange(
          value, 0xed0, 0xed9, true, defaultSuffix);
    case ListStyleType.mongolian:
      return _createCounterStyleFromRange(
          value, 0x1810, 0x1819, true, defaultSuffix);
    case ListStyleType.myanmar:
      return _createCounterStyleFromRange(
          value, 0x1040, 0x1049, true, defaultSuffix);
    case ListStyleType.oriya:
      return _createCounterStyleFromRange(
          value, 0xb66, 0xb6f, true, defaultSuffix);
    case ListStyleType.persian:
      return _createCounterStyleFromRange(
          value, 0x6f0, 0x6f9, true, defaultSuffix);
    case ListStyleType.tamil:
      return _createCounterStyleFromRange(
          value, 0xbe6, 0xbef, true, defaultSuffix);
    case ListStyleType.telugu:
      return _createCounterStyleFromRange(
          value, 0xc66, 0xc6f, true, defaultSuffix);
    case ListStyleType.thai:
      return _createCounterStyleFromRange(
          value, 0xe50, 0xe59, true, defaultSuffix);
    case ListStyleType.tibetan:
      return _createCounterStyleFromRange(
          value, 0xf20, 0xf29, true, defaultSuffix);
    case ListStyleType.decimal:
    default:
      return _createCounterStyleFromRange(value, 48, 57, true, defaultSuffix);
  }
}
