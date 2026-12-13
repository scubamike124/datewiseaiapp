import 'coach_usage.dart';

/// Timing of the hands-free voice conversation (no tap per turn): when the
/// user's turn ends, and when listening gives up. Pure Dart, so the rules are
/// tested with simulated partial-result timelines (test/voice_first_test.dart).
class VoiceTurns {
  VoiceTurns._();

  /// Silence after a complete-sounding phrase that ends the user's turn.
  static const completePause = Duration(milliseconds: 1500);

  /// Silence that ends the turn when the words so far stop mid-sentence
  /// ("and", "um", "porque", a trailing comma): the user is probably still
  /// thinking. A short answer ("yes", "okay thanks") is complete.
  static const midSentencePause = Duration(milliseconds: 2800);

  /// Listening with nothing heard for this long ends the hands-free
  /// conversation (the coach says she will be there when the user is ready).
  static const idleTimeout = Duration(seconds: 25);

  /// Words after which a sentence is not over (English and Spanish), fillers
  /// included. Lower case, without punctuation.
  static const unfinishedEndings = {
    // English
    'and', 'but', 'so', 'or', 'because', 'cause', 'um', 'umm', 'uh', 'uhh', 'er', 'erm', 'hmm', 'like', 'the', 'a',
    'an', 'to', 'of', 'with', 'if', 'then', 'that', 'my', 'your', 'for', 'about', 'when', 'what', 'which', 'is', 'i',
    // Spanish
    'y', 'e', 'pero', 'o', 'u', 'pues', 'porque', 'que', 'eh', 'em', 'este', 'esto', 'entonces', 'de', 'la', 'el',
    'los', 'las', 'un', 'una', 'con', 'si', 'para', 'mi', 'tu', 'cuando', 'como', 'es',
  };

  /// One- or two-word utterances that are complete answers (lower case, without punctuation). Any other one- or
  /// two-word utterance ("Well", "Honestly", "Okay", "Bueno", "Mira") is an opener: the user is still starting.
  static const shortAnswers = {
    // English
    'yes', 'no', 'yeah', 'yep', 'yup', 'nope', 'sure', 'thanks', 'thank you', 'thanks a lot', 'okay thanks',
    'ok thanks', 'okay sure', 'ok sure', 'yes please', 'no thanks', 'no thank you', 'yes thanks', 'sounds good',
    'got it', 'of course', 'absolutely', 'definitely', 'perfect', 'great', 'exactly', 'right', 'correct',
    'not really', 'i agree', 'i do', "i don't", 'maybe', 'sounds great', 'me too', 'not yet',
    // Spanish
    'sí', 'si', 'vale', 'gracias', 'claro', 'bueno sí', 'bueno si', 'sí gracias', 'si gracias', 'no gracias',
    'claro que sí', 'muchas gracias', 'de acuerdo', 'está bien', 'esta bien', 'perfecto', 'exacto', 'listo',
    'por supuesto', 'tal vez', 'quizás', 'quizas', 'para nada', 'sí claro', 'si claro', 'yo también', 'yo tambien',
    'todavía no', 'todavia no', 'entendido',
  };

  static final _sentenceEnd = RegExp(r'[.!?…。]["”»)]*$');
  static final _trailingComma = RegExp(r'[,;:\-–—]$');
  static final _edgePunctuation = RegExp(r'''^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$''', unicode: true);

  /// Whether [words] (the transcript so far) stop mid-sentence.
  static bool soundsUnfinished(String words) {
    final text = words.trim();
    if (text.isEmpty) return true;
    final parts = text.split(RegExp(r'\s+'));
    if (parts.length <= 2) {
      final phrase = parts.map((w) => w.toLowerCase().replaceAll(_edgePunctuation, '')).join(' ');
      return !shortAnswers.contains(phrase);
    }
    if (_sentenceEnd.hasMatch(text)) return false;
    if (_trailingComma.hasMatch(text)) return true;
    final last = parts.last.toLowerCase().replaceAll(_edgePunctuation, '');
    return unfinishedEndings.contains(last);
  }

  /// How long a silence after [words] ends the user's turn.
  static Duration endOfTurnPause(String words) => soundsUnfinished(words) ? midSentencePause : completePause;

  /// Whether a reply refused with [code] ends the hands-free conversation
  /// after its notice is spoken: asking again at once would be refused again
  /// (an allowance used up, the subscription, an app update). Other failures
  /// (busy, offline, a server error) return to listening.
  static bool failureEndsConversation(String? code) =>
      code != null &&
      (CoachLimitCode.noInstantRetry.contains(code) ||
          CoachLimitCode.paywallAction.contains(code) ||
          code == CoachLimitCode.serviceBudgetExhausted ||
          code == CoachLimitCode.monthlyLimit);
}
