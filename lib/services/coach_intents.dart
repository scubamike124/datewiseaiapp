import '../models/chat_message.dart';
import '../models/coach.dart';
import '../models/reply_options.dart';

/// Utterances the app answers itself, with no model call: "repeat that", "you broke up", "I couldn't hear you",
/// "what did you say?" (and the Spanish equivalents). Sent to the model they became a new topic (the model answered
/// "what did you say?" with a fresh tip). Only a whole short utterance counts, so "repeat that opener but funnier" or
/// "I couldn't hear you but she said hi" still go to the coach.
class CoachIntents {
  CoachIntents._();

  static const _startEn = r'(?:(?:sorry|oops|hey|hi|wait|um+|uh+|ok|okay|so|well|please|ava|ethan) )*';
  static const _endEn = r'(?: (?:please|again|there|just now|one more time|for me))*';
  static const _startEs = r'(?:(?:oye|perdon|disculpa|espera|mira|ey|a ver|bueno|ok|sofia|diego|y) )*';
  static const _endEs = r'(?: (?:por favor|otra vez|de nuevo|ahorita|ahi|un momento|bien|nada|muy bien))*';

  static final RegExp _en = RegExp(
    '^$_startEn(?:'
    r'(?:(?:can|could|would|will) you )?(?:please )?(?:repeat|say) (?:that|it|what you said|the last part)(?: again)?'
    r'|(?:say|repeat) again|once more|come again|pardon(?: me)?'
    r'|what did you (?:just )?(?:say|said)|what was that|what were you saying'
    r'|(?:you|youre|it|the call|the line|the audio|you guys)(?: just| kept| keep)? (?:broke|cut|breaking|cutting|froze|freezing)(?: up| out| off)?'
    r'|(?:you )?(?:sound|sounded|are|were) (?:cut off|choppy|garbled|breaking up|cutting out)'
    r'|i (?:couldnt|cannot|cant|did not|didnt|could not|can not) (?:hear|catch|make out)(?: you| that| what you said| anything| the last part)?'
    r'|i (?:missed|didnt get|did not get) (?:that|you|the last part)'
    ')$_endEn\$',
  );

  static final RegExp _es = RegExp(
    '^$_startEs(?:'
    r'(?:(?:me )?(?:puedes|podrias) )?repetir(?:lo| eso)?'
    r'|(?:me lo )?repite(?:s)?(?: eso)?|repitelo|repite eso'
    r'|(?:dilo|dimelo|dime eso) (?:otra vez|de nuevo)'
    r'|(?:que|como) (?:dijiste|dijo|has dicho|dices|fue)'
    r'|como|mande|otra vez|de nuevo'
    r'|(?:se )?(?:te |me )?(?:corto|cortaba|corta|cortan|cortaste|perdio)(?: la llamada| la linea| el audio| la voz| eso| lo ultimo)?'
    r'|(?:se )?(?:te )?(?:escuchaba|escucha|oye|oia|oyes|escuchas) (?:muy )?(?:cortado|entrecortado|mal)'
    r'|no (?:te )?(?:pude |puedo )?(?:escuche|escucho|escuchar|escucharte|oi|oigo|oir|oirte)(?: bien| nada| eso| lo ultimo)?'
    r'|no (?:escuche|oi)(?: bien| nada| eso| lo ultimo)?'
    ')$_endEs\$',
  );

  /// The phrase lower-cased, without accents or punctuation, so one ASCII pattern covers how it is typed or heard.
  static String _normalize(String text) {
    const from = 'áéíóúüñàèìòù';
    const to = 'aeiouunaeiou';
    final out = StringBuffer();
    for (final c in text.toLowerCase().runes) {
      final ch = String.fromCharCode(c);
      final i = from.indexOf(ch);
      if (i >= 0) {
        out.write(to[i]);
      } else if (ch == "'" || ch == '’' || ch == '`') {
        // "couldn't" -> "couldnt"
      } else if (RegExp(r'[a-z0-9]').hasMatch(ch)) {
        out.write(ch);
      } else {
        out.write(' ');
      }
    }
    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// The language of the phrase when [text] is a request to hear the last reply again, else null. Only a whole short
  /// utterance counts.
  static CoachLanguage? repeatRequest(String text) {
    if (text.length > 90) return null;
    final t = _normalize(text);
    if (t.isEmpty || t.split(' ').length > 9) return null;
    // Both languages share a few words ("no", "otra vez" is Spanish only); a phrase only English matches is English.
    final es = _es.hasMatch(t);
    final en = _en.hasMatch(t);
    if (es && !en) return CoachLanguage.es;
    if (en) return CoachLanguage.en;
    return null;
  }

  static final RegExp _readAllEn = RegExp(
    r'\bread (?:it|that|this|them) to me\b|\bread (?:me )?(?:the |my |your |that |it )?(?:whole|entire|full|all|everything)\b'
    r'|\bread (?:it|that|this|(?:the|my) (?:profile|bio|draft|message))(?: \w+){0,3} (?:aloud|out loud|all|entire|whole)\b',
  );
  static final RegExp _readAllEs = RegExp(
    r'\blee(?:lo|melo|me|r)? (?:todo|completo|entero|en voz alta)\b|\bleeme(?:lo)? (?:el|la) (?:perfil|bio|mensaje)\b|\blee (?:el|la) (?:perfil|bio|mensaje) (?:completo|entero)\b',
  );

  /// Whether [userText] asks to hear the whole draft read aloud ("read it to me", "read the whole thing", "léelo
  /// completo", "léemelo todo", "lee todo el perfil").
  static bool readAllRequest(String userText) {
    if (userText.length > 120) return false;
    final t = _normalize(userText);
    return _readAllEn.hasMatch(t) || _readAllEs.hasMatch(t);
  }

  /// What the coach says aloud of [reply]: everything the user can read on screen except the quote blocks (a bio, a
  /// prompt answer, an opener: the coach says the short summary instead), unless the user's newest message in
  /// [thread] asks to hear it all. Works on a reply still streaming in.
  static String spoken(String reply, List<ChatMessage> thread) {
    final user = thread.lastIndexWhere((m) => m.isUser);
    if (user >= 0 && readAllRequest(thread[user].text)) return reply;
    final kept = [for (final line in reply.split('\n')) if (!line.trimLeft().startsWith('>')) line];
    return kept.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n');
  }

  static const _leadIn = {
    CoachLanguage.en: 'Sure, once more.',
    CoachLanguage.es: 'Claro, otra vez.',
  };

  /// The reply to a repeat request: the coach's last reply, said again (its quote lines stay as they were), or null
  /// when there is nothing to repeat or the last reply was cut off (the model then gets the interruption note and
  /// continues or summarizes instead).
  static String? repeatReply(List<ChatMessage> thread, CoachLanguage language) {
    final last = thread.lastIndexWhere((m) => !m.isUser);
    if (last < 0) return null;
    final m = thread[last];
    if (!m.isComplete || m.text.trim().isEmpty) return null;
    if (parseReply(m.text).body.trim().isEmpty) return null;
    // Said again after a repeat: the earlier lead-in is not stacked.
    var text = m.text.trim();
    for (final lead in _leadIn.values) {
      if (text.startsWith('$lead\n\n')) text = text.substring(lead.length).trim();
    }
    return '${_leadIn[language]}\n\n$text';
  }
}
