/// Decides whether what the microphone heard while the coach was speaking is the user really talking.
///
/// The native listener reports voice by loudness only, so a cough, room noise or the coach's own voice leaking past
/// echo cancellation looks like speech. Only recognized words confirm an interruption: the coach is paused at the
/// first sign of voice and the reply is canceled once these words are real.
class BargeIn {
  const BargeIn._();

  /// How long the coach stays paused waiting for words before it goes on by itself. A recognizer partial normally
  /// arrives within 0.3 to 0.6 s of the first word; a cough is over in less than a second. 1.2 s covers a slow first
  /// partial without leaving the coach silent long enough to feel like a hang. Words that arrive later still stop
  /// her (the reply is canceled then).
  static const window = Duration(milliseconds: 1200);

  /// After a pause that found no words, a new voice-activity report within this time (the same noise, or the coach
  /// leaking into the microphone) does not pause her again. Recognized words still stop her.
  static const cooldown = Duration(seconds: 3);

  static const _fillers = {'uh', 'um', 'umm', 'hmm', 'hm', 'huh', 'ah', 'eh', 'oh', 'mm', 'mmm', 'er', 'erm', 'ha'};

  static List<String> words(String text) =>
      [for (final m in RegExp(r"[\p{L}\p{N}]+", unicode: true).allMatches(text.toLowerCase())) m.group(0)!];

  /// True when [heard] has real words: at least two letters outside the fillers a cough or breath is recognized as.
  static bool hasWords(String heard) =>
      words(heard).where((w) => !_fillers.contains(w)).join().length >= 2;

  /// True when [heard] is the coach's own voice coming back: its words are a run of [coachText], or most of its word
  /// pairs are (the recognizer may get a word wrong).
  static bool isEcho(String heard, String coachText) {
    final h = words(heard);
    final c = words(coachText);
    if (h.isEmpty || c.isEmpty) return false;
    if (' ${c.join(' ')} '.contains(' ${h.join(' ')} ')) return true;
    if (h.length < 4) return false;
    final pairs = {for (var i = 0; i + 1 < c.length; i++) '${c[i]} ${c[i + 1]}'};
    var hits = 0;
    for (var i = 0; i + 1 < h.length; i++) {
      if (pairs.contains('${h[i]} ${h[i + 1]}')) hits++;
    }
    return hits >= 0.7 * (h.length - 1);
  }

  /// [heard] is the user talking over the coach: real words that are not the coach's own.
  static bool confirms(String heard, String coachText) => hasWords(heard) && !isEcho(heard, coachText);
}
