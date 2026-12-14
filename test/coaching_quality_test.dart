// Coaching quality (owner's iPhone test of build 55384): the deterministic parts. A real model is not called here;
// what these tests prove is the plumbing the quality depends on: what history and notes reach the model, that
// "repeat that" never reaches it, that no internal label or doubled text is shown, and the Copy button.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:datewise_ai/l10n/app_localizations.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/reply_options.dart';
import 'package:datewise_ai/models/tier.dart';
import 'package:datewise_ai/models/user_profile.dart';
import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/persona.dart';
import 'package:datewise_ai/services/storage_service.dart';
import 'package:datewise_ai/services/store_service.dart';
import 'package:datewise_ai/state/app_state.dart';
import 'package:datewise_ai/widgets/coach_text.dart';

import 'chat_state_test.dart' show ScriptedAI;

ChatMessage _u(String t, {bool spoken = false}) =>
    ChatMessage(id: 'u${t.hashCode}', role: MessageRole.user, text: t, createdAt: DateTime(2026), spoken: spoken);
ChatMessage _c(String t, {MessageStatus status = MessageStatus.ok}) =>
    ChatMessage(id: 'c${t.hashCode}', role: MessageRole.coach, text: t, createdAt: DateTime(2026), status: status);

void main() {
  final svc = BackendAIService(endpoint: 'https://example.invalid');

  group('the reply parser never shows internal labels or doubled text', () {
    test('a draft repeated on the OPTIONS line is shown once, as a quote', () {
      final r = parseReply('Here you go.\nBusco café y pláticas largas.\nOPTIONS: Borrador | "Busco café y pláticas largas."');
      expect(r.body, 'Here you go.\n\n> Busco café y pláticas largas.');
      expect(r.options, isEmpty);
    });

    test('different alternatives stay as chips and the body is untouched', () {
      final r = parseReply('Pick one.\nOPTIONS: Safe | "Nice trail!" || Playful | "That view beats my Sunday."');
      expect(r.body, 'Pick one.');
      expect(r.options.map((o) => o.label), ['Safe', 'Playful']);
    });

    test('markdown around the marker, an inline marker and a half-arrived marker are all hidden', () {
      expect(parseReply('Sure.\n**OPTIONS:** Draft | "Hi"').body, 'Sure.');
      expect(parseReply('> Hey you.\n> OPTIONS: Draft | "Hey you."').body, '> Hey you.');
      expect(parseReply('Send it. OPTIONS: Draft | "Hi there"').body, 'Send it.');
      expect(parseReply('Send it.\nOPT').body, 'Send it.');
      expect(parseReply('Send it.\n\nOPTION').body, 'Send it.');
      expect(parseReply('Send it.\n\nOPTIONS').body, 'Send it.');
    });

    test('lower-case or listed "options" in a plan are never taken for the marker', () {
      for (final t in ['- Options: coffee or a walk', '**Options:** coffee or a walk', '# Options\nCoffee or a walk', 'Options: a hike, a museum']) {
        expect(parseReply(t).body, t, reason: t);
        expect(parseReply(t).options, isEmpty);
      }
    });

    test('a short draft is quoted only where it stands alone, never inside a word or sentence', () {
      final r = parseReply('This is a great idea, hi there friend.\nOPTIONS: Draft | "Hi"');
      expect(r.body, 'This is a great idea, hi there friend.');
      expect(r.options.single.text, 'Hi');
      expect(parseReply('Here you go: Hey, how was the climb?\nOPTIONS: Draft | "Hey, how was the climb?"').body,
          'Here you go:\n\n> Hey, how was the climb?');
    });

    test('ordinary words are left alone', () {
      const t = 'You have a few options: texting first, or waiting for her.';
      expect(parseReply(t).body, t);
      expect(parseReply('Optional is fine. Opt in later.').body, 'Optional is fine. Opt in later.');
    });

    test('a speaker prefix and "Draft:" labels are removed', () {
      expect(parseReply('Ava: Tell me the app first.').body, 'Tell me the app first.');
      expect(parseReply('**Sofía:** ¿Qué app usas?').body, '¿Qué app usas?');
      expect(parseReply('Draft:\n> Hi there').body, '> Hi there');
      expect(parseReply('**Borrador:**\n> Hola').body, '> Hola');
      expect(parseReply('Draft: Hey, how was the climb?').body, 'Hey, how was the climb?');
    });

    test('a paragraph or a line said twice in a row is shown once', () {
      expect(parseReply('Tell me your age range.\n\nTell me your age range.').body, 'Tell me your age range.');
      expect(parseReply('> Hello there\n> Hello there').body, '> Hello there');
      expect(parseReply('One.\n\nTwo.\n\nOne.').body, 'One.\n\nTwo.\n\nOne.');
    });
  });

  group('what the model receives', () {
    test('a reply cut off by the user is left out, but the coach is told what it was saying', () {
      final history = [
        _c('Hi, I am Ava.'),
        _u('Help with my Hinge'),
        _c('Sure. The thing about Hinge prompts is that they should be specific, like a real story you could tell, and if you', status: MessageStatus.stopped),
        _u('what about Bumble'),
      ];
      final m = svc.buildMessages(history, SubscriptionTier.magnet, null, Coaches.ava);
      final roles = m.map((e) => e['role']).toList();
      expect(roles, ['system', 'assistant', 'user', 'user']);
      final last = m.last['content']!;
      expect(last, startsWith('what about Bumble'));
      expect(last, contains('your previous reply was cut off'));
      expect(last, contains('and if you'));
      expect(last, contains('never mention it'));
      // Only the newest user turn carries a note.
      expect(m[2]['content'], 'Help with my Hinge');
    });

    test('no note after a complete reply, and none for a failed reply that said nothing', () {
      expect(BackendAIService.turnNote([_c('Hi'), _u('Hello')]), isNull);
      expect(BackendAIService.turnNote([_u('Hello'), _c('', status: MessageStatus.failed), _u('Hello?')]), isNull);
    });

    test('a spoken turn asks for a short spoken reply; a typed turn does not', () {
      final spoken = svc.buildMessages([_u('Write my bio', spoken: true)], SubscriptionTier.magnet, null, Coaches.ava);
      expect(spoken.last['content'], contains('spoken conversation'));
      expect(spoken.last['content'], contains('one to three short plain sentences'));
      final typed = svc.buildMessages([_u('Write my bio')], SubscriptionTier.magnet, null, Coaches.ava);
      expect(typed.last['content'], 'Write my bio');
    });

    test('nothing is invented: only the user turns and coach turns of this chat are sent, no memory unless the user turned it on', () {
      final history = [_c('Hi'), _u('I like climbing')];
      final m = svc.buildMessages(history, SubscriptionTier.magnet, null, Coaches.ava);
      expect(m.skip(1).map((e) => e['content']), ['Hi', 'I like climbing']);
      expect(m.first['content'], isNot(contains('remember this about them')));
      final withMemory = svc.buildMessages(history, SubscriptionTier.magnet, const UserProfile(memory: 'I teach and climb'), Coaches.ava);
      expect(withMemory.first['content'], contains('remember this about them'));
    });

    test('the system prompt asks first, forbids placeholders and invented history, and knows the apps', () {
      for (final coach in Coaches.all) {
        final p = CoachPersona.systemPrompt(SubscriptionTier.magnet, coach: coach);
        expect(p, contains('first ask 3 to 5 short questions'));
        expect(p, contains('no [placeholders], nothing invented'));
        expect(p, contains('Never say "we discussed" or "earlier"'));
        expect(p, contains('Hinge: relationship-oriented'));
        expect(p, contains('the woman usually messages first within 24 hours'));
        expect(p, contains('Tinder: photos first'));
        expect(p, contains('Match: longer profile'));
        expect(p, isNot(contains('repeating the draft exactly')));
      }
    });
  });

  group('"repeat that" is answered by the app, not the model', () {
    Future<AppState> chat(ScriptedAI ai) async {
      SharedPreferences.setMockInitialValues({'dw_ai_consent': true, 'dw_ai_consent_version': StorageService.aiConsentVersion});
      final state = AppState(storage: await StorageService.create(), ai: ai, store: FakeStoreService(entitled: true));
      await state.selectCoach('ava');
      await state.createThread();
      return state;
    }

    test('every phrase repeats the last reply with no model call', () async {
      final ai = ScriptedAI([ScriptedAI.ok(['Which app is this for, and what do you love doing?'])]);
      final state = await chat(ai);
      await state.sendMessage('I need a profile');
      expect(ai.calls, hasLength(1));
      for (final phrase in ['repeat that', 'you broke up', "I couldn't hear you", 'what did you say?']) {
        await state.sendMessage(phrase);
        final last = state.activeThread!.messages.last;
        expect(last.text, 'Sure, once more.\n\nWhich app is this for, and what do you love doing?', reason: phrase);
        expect(last.status, MessageStatus.ok);
      }
      expect(ai.calls, hasLength(1), reason: 'no model call for a repeat request');
    });

    test('Spanish phrases repeat in Spanish', () async {
      final ai = ScriptedAI([ScriptedAI.ok(['¿Para qué app es y qué te gusta hacer?'])]);
      final state = await chat(ai);
      await state.sendMessage('necesito un perfil');
      await state.sendMessage('se te cortó la llamada');
      expect(state.activeThread!.messages.last.text, startsWith('Claro, otra vez.'));
      await state.sendMessage('¿qué dijiste?');
      expect(state.activeThread!.messages.last.text, contains('¿Para qué app es'));
      expect(ai.calls, hasLength(1));
    });

    test('a real question that merely contains the words still goes to the coach', () async {
      final ai = ScriptedAI([ScriptedAI.ok(['One.']), ScriptedAI.ok(['Two.'])]);
      final state = await chat(ai);
      await state.sendMessage('hi');
      await state.sendMessage('repeat that opener but funnier');
      expect(ai.calls, hasLength(2));
      expect(state.activeThread!.messages.last.text, 'Two.');
    });

    test('after a reply the user cut off, the coach (not a local repeat) answers, and is told about the cut', () async {
      final ai = ScriptedAI([]);
      ai.script.addAll([ai.slow(500), ScriptedAI.ok(['Right: specific answers win.'])]);
      final state = await chat(ai);
      final first = state.sendMessage('help with Hinge');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await state.cancelReply();
      await first;
      await state.sendMessage('repeat that');
      expect(ai.calls, hasLength(2));
      final sent = ai.calls.last;
      final svcMessages = svc.buildMessages(sent, SubscriptionTier.magnet, null, Coaches.ava);
      expect(svcMessages.last['content'], contains('your previous reply was cut off'));
    });
  });

  group('a reply that ran into the output cap', () {
    test('the Worker\'s truncated event is a mark, not text, and AppState keeps the reply and offers Continue', () async {
      expect(BackendAIService.tokenFrom('{"truncated":true}'), BackendAIService.truncatedMark);
      final ai = ScriptedAI([ScriptedAI.ok(['Here is the bio. ', 'Teacher by', BackendAIService.truncatedMark])]);
      SharedPreferences.setMockInitialValues({'dw_ai_consent': true, 'dw_ai_consent_version': StorageService.aiConsentVersion});
      final state = AppState(storage: await StorageService.create(), ai: ai, store: FakeStoreService(entitled: true));
      await state.selectCoach('ava');
      await state.createThread();
      await state.sendMessage('write my bio');
      final last = state.activeThread!.messages.last;
      expect(last.text, 'Here is the bio. Teacher by');
      expect(last.truncated, isTrue);
      expect(ChatMessage.fromJson(last.toJson()).truncated, isTrue);
      expect(last.status, MessageStatus.ok);
    });
  });

  group('the Copy button', () {
    testWidgets('each quote block has one Copy button that copies exactly its text', (t) async {
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final pasted = <String>[];
      await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CoachText(
            'Here is your bio:\n\n> Teacher by day, climber by weekend.\n> Ask me about my worst fall.\n\nWant a prompt answer too?\n\n> Second one.',
            onCopy: (s) {
              pasted.add(s);
              Clipboard.setData(ClipboardData(text: s));
            },
          ),
        ),
      ));
      expect(find.byKey(const ValueKey('copy-draft')), findsNWidgets(2));
      expect(find.text('Copy'), findsNWidgets(2));
      await t.tap(find.byKey(const ValueKey('copy-draft')).first);
      expect(pasted.single, 'Teacher by day, climber by weekend.\nAsk me about my worst fall.');
      expect(copied, pasted.single);
    });

    testWidgets('no Copy button without a quote, or while the reply is still streaming (onCopy null)', (t) async {
      await t.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CoachText('> half a bio')),
      ));
      expect(find.byKey(const ValueKey('copy-draft')), findsNothing);
      await t.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CoachText('No draft here.', onCopy: (_) {})),
      ));
      expect(find.byKey(const ValueKey('copy-draft')), findsNothing);
    });

    testWidgets('the label is Spanish in Spanish', (t) async {
      await t.pumpWidget(MaterialApp(
        locale: const Locale('es'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: CoachText('> Hola', onCopy: (_) {})),
      ));
      expect(find.text('Copiar'), findsOneWidget);
    });
  });
}

