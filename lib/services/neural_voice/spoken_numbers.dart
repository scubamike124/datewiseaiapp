/// Digits to words for the neural voices: the models read letters, so "3 citas" / "3 tips" must be spelled out
/// before synthesis (whole numbers up to 999,999,999; longer digit strings are read digit by digit).
class SpokenNumbers {
  SpokenNumbers._();

  /// Replaces every number in [text] (also `3.5` / `3,5`) with its words in [spanish] or English.
  /// A `1` followed by a word reads as the short form ("un", "a" is not used: "one").
  static String expand(String text, {required bool spanish}) {
    return text.replaceAllMapped(RegExp(r'(\d+)(?:([.,])(\d+))?(%)?'), (m) {
      final whole = m[1]!;
      final sep = m[2];
      final frac = m[3];
      var out = _integer(whole, spanish: spanish, beforeNoun: sep == null && m[4] == null && _followedByWord(text, m.end));
      if (sep != null && frac != null) {
        // A "," between digits is a decimal comma in Spanish and a thousands separator elsewhere only in English
        // text; both are read as a decimal here, which is what the coach's own replies use.
        out += ' ${spanish ? (sep == ',' ? 'coma' : 'punto') : 'point'} ${frac.split('').map((d) => _digit(d, spanish)).join(' ')}';
      }
      if (m[4] != null) out += spanish ? ' por ciento' : ' percent';
      return ' $out ';
    });
  }

  static bool _followedByWord(String text, int end) => RegExp(r'^\s+[A-Za-zÁÉÍÓÚÜÑáéíóúüñ]').hasMatch(text.substring(end));

  static String _digit(String d, bool es) => (es ? _esUnits : _enUnits)[int.parse(d)];

  static String _integer(String digits, {required bool spanish, required bool beforeNoun}) {
    final trimmed = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (trimmed.length > 9 || (digits.length > 1 && digits.startsWith('0'))) {
      return digits.split('').map((d) => _digit(d, spanish)).join(' ');
    }
    final n = int.parse(trimmed);
    return spanish ? _es(n, beforeNoun: beforeNoun) : _en(n);
  }

  static const _enUnits = [
    'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve',
    'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen',
  ];
  static const _enTens = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];

  static String _en(int n) {
    if (n < 20) return _enUnits[n];
    if (n < 100) return _enTens[n ~/ 10] + (n % 10 == 0 ? '' : ' ${_enUnits[n % 10]}');
    if (n < 1000) return '${_enUnits[n ~/ 100]} hundred${n % 100 == 0 ? '' : ' ${_en(n % 100)}'}';
    for (final (size, name) in [(1000000, 'million'), (1000, 'thousand')]) {
      if (n >= size) return '${_en(n ~/ size)} $name${n % size == 0 ? '' : ' ${_en(n % size)}'}';
    }
    return '';
  }

  static const _esUnits = [
    'cero', 'uno', 'dos', 'tres', 'cuatro', 'cinco', 'seis', 'siete', 'ocho', 'nueve', 'diez', 'once', 'doce', 'trece',
    'catorce', 'quince', 'dieciséis', 'diecisiete', 'dieciocho', 'diecinueve', 'veinte', 'veintiuno', 'veintidós',
    'veintitrés', 'veinticuatro', 'veinticinco', 'veintiséis', 'veintisiete', 'veintiocho', 'veintinueve',
  ];
  static const _esTens = ['', '', '', 'treinta', 'cuarenta', 'cincuenta', 'sesenta', 'setenta', 'ochenta', 'noventa'];
  static const _esHundreds = [
    '', 'ciento', 'doscientos', 'trescientos', 'cuatrocientos', 'quinientos', 'seiscientos', 'setecientos',
    'ochocientos', 'novecientos',
  ];

  static String _es(int n, {bool beforeNoun = false}) {
    if (n == 1 && beforeNoun) return 'un';
    if (n < 30) return _esUnits[n];
    if (n < 100) return _esTens[n ~/ 10] + (n % 10 == 0 ? '' : ' y ${_esUnits[n % 10]}');
    if (n == 100) return 'cien';
    if (n < 1000) return '${_esHundreds[n ~/ 100]}${n % 100 == 0 ? '' : ' ${_es(n % 100)}'}';
    if (n < 1000000) {
      final thousands = n ~/ 1000;
      final head = thousands == 1 ? 'mil' : '${_es(thousands, beforeNoun: true)} mil';
      return head + (n % 1000 == 0 ? '' : ' ${_es(n % 1000)}');
    }
    final millions = n ~/ 1000000;
    final head = millions == 1 ? 'un millón' : '${_es(millions, beforeNoun: true)} millones';
    return head + (n % 1000000 == 0 ? '' : ' ${_es(n % 1000000)}');
  }
}
