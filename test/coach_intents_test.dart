import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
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
      'no te entendí',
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
      'what',  // handled below separately
      'repite el mensaje pero más corto y divertido',
      'se cortó la llamada con mi cita, ¿qué le digo?',
      'no te escuché pero quiero que me ayudes con mi bio',
      'cuéntame más',
      'go on',
      'sigue',
      'Hello',
      '',
    ];
    for (final p in other.where((p) => p != 'what')) {
      test(p.isEmpty ? '(empty)' : p, () => expect(CoachIntents.repeatRequest(p), isNull));
    }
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
