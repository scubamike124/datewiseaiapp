/// Text shaping for the neural voice: what is written for the eye but must not be read aloud (emoji, markdown marks)
/// is removed. The model reads numbers, contractions and both languages itself.
class NeuralSpeechText {
  NeuralSpeechText._();

  static final _emoji = RegExp(
      '[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2190}-\u{21FF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}\u{2665}\u{2661}\u{2606}\u{00A9}]',
      unicode: true);
  static final _speakable = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// The text to speak, or an empty string when nothing in it can be spoken (emoji or symbols only).
  static String prepare(String text) {
    var t = text
        .replaceAll(_emoji, '')
        .replaceAll(RegExp('[\u2018\u2019\u00B4`]'), "'")
        .replaceAll(RegExp('[\u201C\u201D]'), '"')
        .replaceAll(RegExp('[\u2013\u2014\u2011]'), '-')
        .replaceAll('&', ' and ')
        .replaceAll('@', ' at ')
        .replaceAll(RegExp(r'[/_*#<>|~^\[\]\\]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').replaceAllMapped(RegExp(r' ([,.!?;:])'), (m) => m[1]!).trim();
    return _speakable.hasMatch(t) ? t : '';
  }
}
