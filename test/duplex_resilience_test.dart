// Hands-free (duplex) conversation: the situations around the happy path. A reply that fails, the app leaving and
// returning, a denied permission that is later granted, the coach's own voice (echo) and the same flow for all four
// coaches (Ava, Ethan, Sofía, Diego). The native side is the DuplexFake; the voice is ScriptedVoice.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/app.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/tier.dart';
import 'package:datewise_ai/models/user_profile.dart';
import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/ai_service.dart';
import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/mock_ai_service.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/state/app_state.dart';

import 'fake_duplex.dart';
import 'fake_voice.dart';
import 'helpers.dart';

/// The offline coach, until [failing] is set: then every request fails like a dropped network.
class _FlakyAI implements AIService {
  final _ok = MockAIService();
  bool failing = false;
  @override
  String get providerLabel => 'flaky';
  @override
  Stream<String> streamReply(
      {required List<ChatMessage> history, required SubscriptionTier tier, UserProfile? profile, Coach? coach}) {
    if (failing) return Stream.error(const CoachUnavailableException('network'));
    return _ok.streamReply(history: history, tier: tier, profile: profile, coach: coach);
  }
}

/// A duplex fake whose permission can be switched, like the Settings toggle.
class _PermissionFake extends DuplexFake {
  bool denied = true;
  int rechecks = 0;
  @override
  bool get permissionDenied => denied;
  @override
  Future<void> recheckPermission() async => rechecks++;
}

Future<AppState> _pumpFlaky(WidgetTester t, DuplexFake speech, ScriptedVoice voice, _FlakyAI ai,
    {Map<String, Object>? prefs}) async {
  final app = await makeState(prefs: prefs ?? onboardedPrefs());
  final state = AppState(storage: app.storage, ai: ai, store: app.store);
  setSurface(t, const Size(390, 844), 1);
  await t.pumpWidget(wrap(TestApp(state, app.store, app.storage), const DateWiseApp(initialTab: AppTab.chat), speech: speech, voice: voice));
  await t.pump();
  return state;
}

Future<void> _enter(WidgetTester t) async {
  await t.tap(find.byKey(const ValueKey('voice-mode')));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a reply that fails (network drop) is said aloud, the listener is released, and the next turn works with no restart',
      (t) async {
    final speech = DuplexFake();
    final voice = ScriptedVoice();
    final ai = _FlakyAI()..failing = true;
    final state = await _pumpFlaky(t, speech, voice, ai);
    await _enter(t);
    await t.pump();

    speech.say('How do I open the chat?', 1);
    await settleReply(t, state);
    expect(state.isResponding, isFalse, reason: 'not stuck busy after the failure');
    expect(state.activeThread!.messages.last.status, MessageStatus.failed);
    expect(voice.spoken, hasLength(1), reason: 'the failure notice is said aloud');
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 1', reason: 'the listener is told the coach is done, so it listens for the next turn');

    ai.failing = false; // the network is back
    speech.say('Can you help me plan a date?', 2);
    await settleReply(t, state);
    expect(state.activeThread!.messages.last.status, MessageStatus.ok);
    expect(voice.spoken, hasLength(2), reason: 'the second turn is answered');
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 2');
    expect(speech.starts, 1, reason: 'one microphone start for the whole conversation');
    expect(speech.cancels, 0);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('going to the background mid-reply releases the microphone and the coach; coming back does not listen by itself; a tap does',
      (t) async {
    final speech = DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();
    speech.say('Tell me something', 1);
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump(const Duration(milliseconds: 100));
    expect(speech.cancels, 1, reason: 'privacy: the microphone is released');
    expect(voice.speaking.value, isFalse, reason: 'the coach stops');

    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(seconds: 3));
    expect(speech.starts, 1, reason: 'by design nothing listens by itself after the app returns');

    await t.tap(find.byKey(const ValueKey('voice-mic')));
    await t.pumpAndSettle();
    expect(speech.starts, 2, reason: 'one tap resumes the conversation');
    speech.say('I am back', 2);
    await settleReply(t, app.state);
    expect(app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text), ['Tell me something', 'I am back']);
    voice.finish();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a permission denied at the start, granted in Settings: the app rechecks on return and one tap starts the conversation',
      (t) async {
    final speech = _PermissionFake()..startResult = SpeechStart.denied;
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('voice-permission-snackbar')), findsOneWidget);
    expect(speech.starts, 1);

    // The user turns the permission on in Settings and comes back.
    speech.denied = false;
    speech.startResult = SpeechStart.started;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(milliseconds: 300));
    expect(speech.rechecks, greaterThanOrEqualTo(1), reason: 'access is checked again on return');

    await t.tap(find.byKey(const ValueKey('voice-mic')));
    await t.pumpAndSettle();
    expect(speech.starts, 2);
    speech.say('Hello coach', 1);
    await settleReply(t, app.state);
    expect(app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text), ['Hello coach']);
    voice.finish();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('echo: the coach\'s own voice (a voice start that is not over her) never stops her; only a real interruption does',
      (t) async {
    final speech = DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();
    speech.say('Tell me something', 1);
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);

    speech.turnStart(); // not flagged as over the coach: not a barge-in
    // What the microphone hears of her own voice is her own words (a recognized run of her reply).
    final reply = app.state.activeThread!.messages.lastWhere((m) => !m.isUser).text;
    speech.partial(reply.split(RegExp(r'\s+')).take(6).join(' '));
    await t.pump(const Duration(milliseconds: 200));
    expect(voice.speaking.value, isTrue, reason: 'her own voice coming back is not an interruption');
    expect(app.state.activeThread!.messages.where((m) => m.isUser), hasLength(1));

    speech.turnStart(interrupted: true);
    await t.pump(const Duration(milliseconds: 50));
    expect(voice.speaking.value, isFalse, reason: 'a real barge-in stops her at once');
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a noise-only interruption pauses the coach, sends nothing, cancels nothing; she goes on and the listener hears she is done',
      (t) async {
    final speech = DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();
    speech.say('Tell me something', 1);
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);

    speech.turnStart(interrupted: true); // a cough, a door
    await t.pump(const Duration(milliseconds: 50));
    expect(voice.speaking.value, isFalse, reason: 'silent at once');
    speech.say('', 2, interrupted: true); // no words came out of it
    await t.pump(const Duration(milliseconds: 1500));
    expect(voice.speaking.value, isTrue, reason: 'no words: she goes on by herself');
    expect(app.state.activeThread!.messages.where((m) => m.isUser), hasLength(1), reason: 'nothing new was sent');
    expect(app.state.activeThread!.messages.last.status, MessageStatus.ok, reason: 'the reply was never canceled');
    expect(speech.events, isNot(contains('finished 1')), reason: 'still speaking');
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events, contains('finished 1'), reason: 'the listener is told when she is done');

    // The conversation goes on with the next real turn, on the same microphone start.
    speech.say('Sorry, as I was saying', 3);
    await settleReply(t, app.state);
    expect(app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text), ['Tell me something', 'Sorry, as I was saying']);
    expect(speech.starts, 1);
    voice.finish();
    await t.pump(const Duration(seconds: 4));
  });

  for (final c in const [('ava', 'en'), ('ethan', 'en'), ('sofia', 'es'), ('diego', 'es')]) {
    final id = c.$1, lang = c.$2;
    testWidgets('$id ($lang): one tap, continuous turns, barge-in and an interrupted turn behave exactly the same', (t) async {
      final speech = DuplexFake();
      final voice = ScriptedVoice();
      final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs(coach: id, language: lang));
      expect(app.state.selectedCoach.id, id);
      await _enter(t);
      await t.pump();
      expect(speech.starts, 1);

      final q1 = lang == 'es' ? 'Hola, necesito un consejo' : 'Hi, I need some advice';
      final q2 = lang == 'es' ? 'Otra pregunta' : 'Another question';
      final q3 = lang == 'es' ? 'Mejor, dime esto' : 'Actually, tell me this';
      speech.say(q1, 1);
      await settleReply(t, app.state);
      expect(voice.speaking.value, isTrue);
      expect(voice.spoken, hasLength(1));
      voice.finish();
      await t.pump(const Duration(milliseconds: 50));
      expect(speech.events.last, 'finished 1');

      speech.say(q2, 2);
      await settleReply(t, app.state);
      speech.turnStart(interrupted: true); // barge-in over reply 2
      await t.pump(const Duration(milliseconds: 50));
      expect(voice.speaking.value, isFalse);
      speech.say(q3, 3, interrupted: true);
      await settleReply(t, app.state);
      expect(app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text), [q1, q2, q3]);
      expect(app.state.activeThread!.messages.last.status, MessageStatus.ok);
      voice.finish();
      await t.pump(const Duration(milliseconds: 50));
      expect(speech.events.last, 'finished 3');
      expect(speech.starts, 1);
      expect(speech.stops, 0);
      expect(speech.cancels, 0);
      await t.pump(const Duration(seconds: 1));
    });
  }
}
