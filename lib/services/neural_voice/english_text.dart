import 'spoken_numbers.dart';

/// Text shaping for the English voices, which read through a word list (sherpa-onnx's lexicon): a word that is not in
/// the list is skipped, so numbers are spelled out and a possessive "coach's" (not in the list) is read "coach".
class EnglishText {
  EnglishText._();

  /// Contractions the lexicon has as whole words ("it's", "that's"): their 's stays.
  static const _contractions = {
    'it', 'he', 'she', 'that', 'there', 'what', 'let', 'here', 'who', 'how', 'where', 'when', 'why', 'one', 'everyone',
    'someone', 'anyone', 'nobody', 'everything', 'something', 'nothing', 'whatever', 'whoever',
  };

  static String prepare(String text) {
    var t = text.replaceAll(RegExp('[‘’]'), "'").replaceAll('&', ' and ').replaceAll(RegExp(r'[/_*#<>|~^`]'), ' ');
    t = SpokenNumbers.expand(t, spanish: false);
    t = t.replaceAllMapped(RegExp(r"([A-Za-z]+)'s\b"), (m) => _contractions.contains(m[1]!.toLowerCase()) ? m[0]! : m[1]!);
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
