import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/barge_in.dart';
import 'package:datewise_ai/services/coach_intents.dart';

ChatMessage _m(MessageRole role, String text, {MessageStatus status = MessageStatus.ok}) =>
    ChatMessage(id: text.hashCode.toString(), role: role, text: text, createdAt: DateTime(2026), status: status);

void main() {
  group('repeat and "you broke up" phrases are recognized', () {
    const en = [
      'repeat that',
      'Repeat that.',
      'Can you repeat that?',
      'could you say that again please',
      'you broke up',
      "You're breaking up",
      'you cut out',
      'sorry, you cut out there',
      "I couldn't hear you",
      "I couldn't hear you.",
      "I can't hear you",
      "I didn't catch that",
      'what did you say?',
      'What did you just say?',
      'wait, what did you say',
      'what was that',
      'come again',
      'say it again',
      'pardon',
      'I missed that',
      'the call broke up',
    ];
    const es = [
      'repite eso',
      'Repite eso, por favor',
      'repítelo',
      '¿puedes repetir?',
      '¿me lo repites?',
      'se cortó',
      'se te cortó la llamada',
      'se cortó la llamada',
      'se te cortó',
      'no te escuché',
      'No te escuché bien',
      'no te oí',
      '¿qué dijiste?',
      'perdón, ¿qué dijiste?',
      '¿cómo?',
      'otra vez',
      'se escucha cortado',
      'no pude escucharte',
    ];
    for (final p in en) {
      test('EN: $p', () => expect(CoachIntents.repeatRequest(p), CoachLanguage.en));
    }
    for (final p in es) {
      test('ES: $p', () => expect(CoachIntents.repeatRequest(p), CoachLanguage.es));
    }
  });

  group('real questions are never taken for a repeat request', () {
    const other = [
      'repeat that opener but funnier',
      "I couldn't hear you but she said hi first, what do I reply?",
      'what did you say about Hinge prompts?',
      'what should I message her',
      'I broke up with my ex last week',
      'my phone call with her broke up, how do I follow up?',
      'what',
      'huh',
      'so what',
      "I didn't understand",
      'no te entendí',
      'cómo funciona Bumble',
      'repite el mensaje pero más corto y divertido',
      'se cortó la llamada con mi cita, ¿qué le digo?',
      'no te escuché pero quiero que me ayudes con mi bio',
      'cuéntame más',
      'go on',
      'sigue',
      'Hello',
      '',
    ];
    for (final p in other) {
      test(p.isEmpty ? '(empty)' : p, () => expect(CoachIntents.repeatRequest(p), isNull));
    }
  });

  group('"read it to me" asks to hear the whole draft', () {
    for (final p in ['read it to me', 'Read the whole thing', 'read the entire profile', 'read me the whole thing', 'read it all', 'read my profile out loud',
      'léelo completo', 'léemelo todo', 'lee todo el perfil', 'léelo en voz alta', 'léeme el perfil', 'lee el perfil completo']) {
      test(p, () => expect(CoachIntents.readAllRequest(p), isTrue));
    }
    for (final p in ['read my profile', 'I read your tip', 'write my profile', 'lee mi perfil y dime qué opinas', 'what should I read', 'hola']) {
      test('not: $p', () => expect(CoachIntents.readAllRequest(p), isFalse));
    }
  });

  group('what is spoken of a reply with a draft', () {
    final summary = _m(MessageRole.coach, 'x');
    test('quote blocks are skipped; the summary around them is spoken', () {
      final thread = [_m(MessageRole.user, 'write my bio')];
      const reply = 'Here is a short bio for Hinge.\n\n> Teacher by day.\n> Ask me about my worst fall.\n\nWant a prompt answer too?';
      expect(CoachIntents.spoken(reply, thread), 'Here is a short bio for Hinge.\n\nWant a prompt answer too?');
      // A reply still streaming: the half-written quote line is not spoken either.
      expect(CoachIntents.spoken('Here it is.\n\n> Teach', thread), 'Here it is.\n');
      expect(summary.text, 'x');
    });
    test('echo checks compare against the spoken summary, not the unspoken quote block', () {
      final thread = [_m(MessageRole.user, 'write my bio')];
      const reply = 'Here is a short bio for Hinge.\n\n> Teacher by day climber by weekend\n\nWant a prompt answer too?';
      final spoken = CoachIntents.spoken(reply, thread);
      // Her own voice coming back is still recognized as an echo ...
      expect(BargeIn.confirms('here is a short bio for hinge', spoken), isFalse);
      // ... and the user saying words that only appear in the on-screen draft is a real interruption.
      expect(BargeIn.confirms('teacher by day climber by weekend', spoken), isTrue);
    });
    test('read-all in English and Spanish speaks everything, quote blocks included', () {
      const reply = 'Here it is.\n\n> Teacher by day.';
      expect(CoachIntents.spoken(reply, [_m(MessageRole.user, 'read it to me')]), reply);
      expect(CoachIntents.spoken(reply, [_m(MessageRole.user, 'léelo completo')]), reply);
      expect(CoachIntents.spoken(reply, [_m(MessageRole.user, 'léemelo todo')]), reply);
    });
  });

  group('the repeat itself', () {
    test('says the last complete reply again, with a short lead-in in the phrase language', () {
      final thread = [
        _m(MessageRole.coach, 'Hi, I am Ava.'),
        _m(MessageRole.user, 'help'),
        _m(MessageRole.coach, 'Tell me the app and what you love.'),
        _m(MessageRole.user, 'repeat that'),
      ];
      expect(CoachIntents.repeatReply(thread, CoachLanguage.en), 'Sure, once more.\n\nTell me the app and what you love.');
      expect(CoachIntents.repeatReply(thread, CoachLanguage.es), startsWith('Claro, otra vez.'));
    });

    test('a stopped or failed reply is not repeated (the model gets the interruption instead)', () {
      final thread = [
        _m(MessageRole.coach, 'Hi.', status: MessageStatus.ok),
        _m(MessageRole.user, 'hmm'),
        _m(MessageRole.coach, 'So the thing about', status: MessageStatus.stopped),
        _m(MessageRole.user, 'repeat that'),
      ];
      expect(CoachIntents.repeatReply(thread, CoachLanguage.en), isNull);
    });
  });
}
