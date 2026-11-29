import 'dart:math';

/// Utilitários internos do jsPDF portados para Dart.
///
/// Contém funções de formatação numérica, escape PDF e helpers diversos
/// que são usados em todo o core do gerador PDF.

/// Arredonda [number] para a [precision] informada,
/// removendo zeros à direita (ex: "1.50000" → "1.5").
String roundToPrecision(num number, int precision) {
  if (number.isNaN || precision.isNaN) {
    throw ArgumentError('Invalid argument passed to jsPDF.roundToPrecision');
  }
  // JS `(-0).toFixed(n)` is "0.00…" while Dart's VM keeps the sign.
  if (number == 0) number = 0;
  // Same as jsPDF's `.replace(/0+$/, '')` (without building a RegExp).
  final String fixed = number.toStringAsFixed(precision);
  int end = fixed.length;
  while (end > 0 && fixed.codeUnitAt(end - 1) == 0x30) {
    end--;
  }
  return end == fixed.length ? fixed : fixed.substring(0, end);
}

/// High-precision float com precisão fixa.
String Function(num) createHpf(dynamic floatPrecision) {
  if (floatPrecision is int) {
    return (num number) {
      if (number.isNaN) {
        throw ArgumentError('Invalid argument passed to jsPDF.hpf');
      }
      return roundToPrecision(number, floatPrecision);
    };
  } else if (floatPrecision == 'smart') {
    return (num number) {
      if (number.isNaN) {
        throw ArgumentError('Invalid argument passed to jsPDF.hpf');
      }
      if (number > -1 && number < 1) {
        return roundToPrecision(number, 16);
      } else {
        return roundToPrecision(number, 5);
      }
    };
  } else {
    return (num number) {
      if (number.isNaN) {
        throw ArgumentError('Invalid argument passed to jsPDF.hpf');
      }
      return roundToPrecision(number, 16);
    };
  }
}

/// Formata número com 2 casas decimais.
String f2(num number) {
  if (number.isNaN) {
    throw ArgumentError('Invalid argument passed to jsPDF.f2');
  }
  return roundToPrecision(number, 2);
}

/// Formata número com 3 casas decimais.
String f3(num number) {
  if (number.isNaN) {
    throw ArgumentError('Invalid argument passed to jsPDF.f3');
  }
  return roundToPrecision(number, 3);
}

/// Padding de 2 dígitos (ex: 5 → "05").
String padd2(dynamic number) {
  return ('0${int.parse(number.toString())}').substring(
    ('0${int.parse(number.toString())}').length - 2,
  );
}

/// Padding hexadecimal de 2 dígitos.
String padd2Hex(dynamic hexString) {
  final s = hexString.toString();
  return ('00$s').substring(s.length);
}

/// Port of jsPDF `to8bitStream(text, flags)`.
///
/// When [encoding] (source char code → output char code, e.g. the WinAnsi
/// `encodingBlock` of the standard fonts) is given and `flags.autoencode` is
/// true (or `flags.outputEncoding` is a map), characters are re-encoded.
/// If the result still holds characters above 255, the whole string is
/// recoded to UCS-2 BE, prefixed by the BOM `FE FF` unless `flags.noBOM`.
String to8bitStream(String text,
    {Map<String, dynamic>? flags, Map<dynamic, dynamic>? encoding}) {
  final Map<String, dynamic> f = flags ?? const <String, dynamic>{};
  final Object? outputFlag = f['outputEncoding'];
  bool? isUnicode;
  if ((f['autoencode'] == true || outputFlag != null) && encoding != null) {
    final Map<dynamic, dynamic>? output = outputFlag is Map
        ? outputFlag
        : (outputFlag == null || outputFlag == 'WinAnsiEncoding'
            ? encoding
            : null);
    if (output != null) {
      isUnicode = false;
      final StringBuffer buffer = StringBuffer();
      for (int i = 0; i < text.length; i++) {
        final Object? mapped = output[text.codeUnitAt(i)];
        final int code =
            mapped is int && mapped != 0 ? mapped : text.codeUnitAt(i);
        if (code >> 8 != 0) isUnicode = true;
        buffer.writeCharCode(code);
      }
      text = buffer.toString();
    }
  }
  if (isUnicode == null) {
    for (int i = text.length; i > 0; i--) {
      if (text.codeUnitAt(i - 1) >> 8 != 0) {
        isUnicode = true;
        break;
      }
    }
  }
  if (isUnicode != true) return text;

  final StringBuffer out = StringBuffer();
  if (f['noBOM'] != true) {
    out
      ..writeCharCode(254)
      ..writeCharCode(255);
  }
  for (int i = 0; i < text.length; i++) {
    final int ch = text.codeUnitAt(i);
    out
      ..writeCharCode(ch >> 8)
      ..writeCharCode(ch & 0xff);
  }
  return out.toString();
}

/// Escapa caracteres especiais para strings PDF.
/// Substitui \, (, ) pelos escapes PDF correspondentes.
String pdfEscape(String text) {
  return text
      .replaceAll('\\', '\\\\')
      .replaceAll('(', '\\(')
      .replaceAll(')', '\\)')
      .replaceAll('\r', '\\r');
}

/// Converte uma [DateTime] para o formato de data PDF.
/// Formato: D:YYYYMMDDHHmmSS+HH'mm'
String convertDateToPDFDate(DateTime date) {
  final tzoffset = date.timeZoneOffset.inMinutes;
  final tzsign = tzoffset <= 0 ? '+' : '-';
  final tzhour = (tzoffset.abs() ~/ 60);
  final tzmin = tzoffset.abs() % 60;
  final timeZoneString = "$tzsign${padd2(tzhour)}'${padd2(tzmin)}'";

  return [
    'D:',
    date.year.toString(),
    padd2(date.month),
    padd2(date.day),
    padd2(date.hour),
    padd2(date.minute),
    padd2(date.second),
    timeZoneString,
  ].join('');
}

/// Converte uma data PDF (string) de volta para [DateTime].
DateTime convertPDFDateToDate(String pdfDate) {
  final year = int.parse(pdfDate.substring(2, 6));
  final month = int.parse(pdfDate.substring(6, 8));
  final day = int.parse(pdfDate.substring(8, 10));
  final hour = int.parse(pdfDate.substring(10, 12));
  final minutes = int.parse(pdfDate.substring(12, 14));
  final seconds = int.parse(pdfDate.substring(14, 16));
  return DateTime(year, month, day, hour, minutes, seconds);
}

/// Gera um file ID aleatório de 32 caracteres hexadecimais.
String generateFileId() {
  const chars = 'ABCDEF0123456789';
  final rng = Random();
  return List.generate(32, (_) => chars[rng.nextInt(16)]).join();
}

/// Valida e normaliza fileId.
/// Se [value] é um hex válido de 32 chars, retorna em maiúsculas.
/// Caso contrário, gera um novo.
String normalizeFileId(String? value) {
  if (value != null && RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(value)) {
    return value.toUpperCase();
  }
  return generateFileId();
}
