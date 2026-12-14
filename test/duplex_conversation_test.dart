// Hands-free conversation on a duplex microphone (AI LIVE's listener on the iPhone): the microphone stays open
// while the coach speaks, the turn ends on silence (reported by the listener, no Dart timers), speaking over the
// coach stops her at once, and the listener is told when the coach starts and stops talking. The recognizer is a
// fake that plays the native side of datewise/continuous_dictation.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/voice_diagnostics.dart';

import 'fake_voice.dart';
import 'helpers.dart';

class _DuplexFake implements SpeechService, DuplexSpeech {
  int starts = 0;
  int stops = 0;
  int cancels = 0;
  SpeechStart startResult = SpeechStart.started;
  final events = <String>[];
  void Function(bool)? _turnStart;
  void Function(String, int, bool)? _final;
  void Function(String)? _words;

  @override
  bool get duplexActive => true;
  @override
  bool get available => true;
  @override
  bool get permissionDenied => false;
  @override
  bool get canOpenSettings => false;
  @override
  Future<void> openSettings() async {}
  @override
  Future<bool> ensureReady() async => true;
  @override
  Future<void> recheckPermission() async {}

  @override
  void listenDuplex({
    required void Function(bool interruptedReply) onTurnStart,
    required void Function(String text, int turn, bool interruptedReply) onFinal,
    void Function(bool active)? onEchoCancellation,
  }) {
    _turnStart = onTurnStart;
    _final = onFinal;
  }

  @override
  Future<SpeechStart> start({
    required String localeId,
    List<String> fallbackLocales = const [],
    required void Function(String words) onWords,
    void Function()? onUnsupported,
    void Function(String words)? onEnded,
  }) async {
    starts++;
    _words = onWords;
    return startResult;
  }

  @override
  Future<String> stop() async {
    stops++;
    return '';
  }

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<void> replyStarted(int turn) async => events.add('started $turn');
  @override
  Future<void> replyFinished(int turn) async => events.add('finished $turn');
  @override
  Future<void> replyFailed(int turn) async => events.add('failed $turn');

  void partial(String words) => _words?.call(words);
  void turnStart({bool interrupted = false}) => _turnStart?.call(interrupted);
  void say(String text, int turn, {bool interrupted = false}) => _final?.call(text, turn, interrupted);
}

Future<void> _enter(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('voice-mode')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('end of turn comes from the listener; the microphone stays open and re-listening is not needed', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();
    expect(speech.starts, 1);

    // Speaking: partial words show, but no Dart end-of-turn timer sends them.
    speech.turnStart();
    speech.partial('How do I open');
    await t.pump(const Duration(seconds: 5));
    expect(app.state.activeThread?.messages.where((m) => m.isUser) ?? [], isEmpty);

    // Silence: the listener delivers the finished turn.
    speech.say('How do I open the chat?', 1);
    await settleReply(t, app.state);
    final users = app.state.activeThread!.messages.where((m) => m.isUser).toList();
    expect(users.map((m) => m.text), ['How do I open the chat?']);
    expect(voice.speaking.value, isTrue, reason: 'the coach answers aloud');
    expect(speech.events, isNot(contains('finished 1')), reason: 'still speaking');

    // The coach finishes: the listener hears about it, the microphone was never closed or restarted.
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 1');
    expect(speech.starts, 1);
    expect(speech.stops, 0);
    expect(speech.cancels, 0);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('barge-in: speaking over the coach stops her and the reply, then the new turn is answered', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();

    speech.say('First question', 1);
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);

    // The user talks over her.
    speech.turnStart(interrupted: true);
    await t.pump(const Duration(milliseconds: 50));
    expect(voice.speaking.value, isFalse, reason: 'the coach stops at once');

    speech.say('Actually, a different question', 2, interrupted: true);
    await settleReply(t, app.state);
    final users = app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text).toList();
    expect(users, ['First question', 'Actually, a different question']);
    expect(speech.starts, 1, reason: 'one open microphone for the whole conversation');
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 2');
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('an empty final utterance is ignored: nothing is sent, nothing is spoken', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();

    speech.say('', 1);
    speech.say('   \n ', 2);
    await settleReply(t, app.state);
    expect(app.state.activeThread?.messages.where((m) => m.isUser) ?? [], isEmpty);
    expect(app.state.isResponding, isFalse);
    expect(voice.spoken, isEmpty);
    expect(speech.events, isEmpty, reason: 'no reply was started, so none is reported');
    expect(speech.starts, 1);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('the same turn delivered twice is sent exactly once (turn number dedupe)', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();

    speech.say('How do I open the chat?', 1);
    speech.say('How do I open the chat?', 1);
    await t.pump(const Duration(milliseconds: 30));
    speech.say('How do I open the chat?', 1);
    await settleReply(t, app.state);
    final users = app.state.activeThread!.messages.where((m) => m.isUser).toList();
    expect(users.map((m) => m.text), ['How do I open the chat?']);
    expect(voice.spoken.length, 1, reason: 'one reply, spoken once');

    // The next turn number is a new turn.
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    speech.say('And the next one?', 2);
    await settleReply(t, app.state);
    expect(app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text),
        ['How do I open the chat?', 'And the next one?']);
    voice.finish();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('tap to stop ends the session: the microphone is released and the coach stops', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();

    speech.say('Give me an opener', 1);
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);

    await t.tap(find.byKey(const ValueKey('voice-mic')));
    await t.pump(const Duration(milliseconds: 100));
    expect(speech.stops, 1, reason: 'the native listener was stopped');
    expect(voice.speaking.value, isFalse, reason: 'the coach stops with it');
    expect(app.state.isResponding, isFalse);

    // Nothing restarts by itself: no idle notice, no new listening.
    await t.pump(const Duration(seconds: 60));
    expect(speech.starts, 1);
    expect(voice.spoken.length, 1, reason: 'only the reply; no idle notice after the session ended');
  });

  testWidgets('the idle timer is deferred while a reply is being spoken, and ends a quiet conversation afterwards', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();

    speech.say('Tell me something', 1);
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);

    // The coach is still talking when the idle timeout (25 s) passes: the microphone stays open.
    await t.pump(const Duration(seconds: 30));
    expect(speech.cancels, 0, reason: 'the session was not ended mid-reply');
    expect(voice.spoken.length, 1, reason: 'no idle notice over the reply');
    expect(voice.speaking.value, isTrue);

    // She finishes and nobody speaks: only then does a quiet conversation end.
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 1');
    expect(speech.cancels, 0);
    await t.pump(const Duration(seconds: 30));
    expect(speech.cancels, 1, reason: 'the idle end releases the microphone');
    expect(voice.spoken.length, 2, reason: 'and the coach says she will be there');
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('barge-in cancels the reply still being fetched and the new turn is answered', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();

    speech.say('Tell me about first dates', 1);
    await t.pump(const Duration(milliseconds: 40));
    expect(app.state.isResponding, isTrue, reason: 'the first request is still in flight');

    speech.turnStart(interrupted: true);
    speech.partial('Never mind how do I open the chat'); // loudness alone no longer cancels: recognized words do
    await t.pump(const Duration(milliseconds: 50));
    expect(app.state.isResponding, isFalse, reason: 'the in-flight request was canceled');
    expect(app.state.activeThread!.messages.where((m) => !m.isUser && m.status == MessageStatus.stopped), hasLength(1));

    speech.say('Never mind, how do I open the chat?', 2, interrupted: true);
    await settleReply(t, app.state);
    final messages = app.state.activeThread!.messages;
    expect(messages.where((m) => m.isUser).map((m) => m.text),
        ['Tell me about first dates', 'Never mind, how do I open the chat?']);
    expect(messages.last.isUser, isFalse);
    expect(messages.last.status, MessageStatus.ok, reason: 'the new turn got a complete reply');
    expect(voice.spoken.length, 1, reason: 'only the new reply is spoken; the canceled one never is');
    expect(speech.starts, 1);
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 2');
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a duplex start failure is shown to the user, specifically, and the conversation does not hang', (t) async {
    final speech = _DuplexFake()..startResult = SpeechStart.unsupported;
    final voice = ScriptedVoice();
    await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(speech.starts, 1);
    expect(find.textContaining("Voice isn't available for this language"), findsOneWidget);
    expect(find.textContaining('Dictation languages'), findsOneWidget, reason: 'it says what to do');
    await t.pump(const Duration(seconds: 30));
    expect(speech.starts, 1, reason: 'no retry loop');
  });

  testWidgets('a denied microphone or speech permission says what to turn on', (t) async {
    final speech = _DuplexFake()..startResult = SpeechStart.denied;
    final voice = ScriptedVoice();
    await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('voice-permission-snackbar')), findsOneWidget);
    expect(find.textContaining('Turn on microphone and speech recognition for DateWise in Settings'), findsOneWidget);
    await t.pump(const Duration(seconds: 30));
  });

  testWidgets('one tap starts a continuous conversation: three turns follow with no further tap on the microphone', (t) async {
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t); // the only tap
    await t.pump();
    expect(speech.starts, 1);

    for (var turn = 1; turn <= 3; turn++) {
      speech.turnStart();
      speech.partial('Question $turn');
      speech.say('Question $turn', turn);
      await settleReply(t, app.state);
      expect(voice.speaking.value, isTrue, reason: 'turn $turn is answered aloud');
      voice.finish();
      await t.pump(const Duration(milliseconds: 50));
      expect(speech.events.last, 'finished $turn', reason: 'the listener hears that the coach is done, so it listens again');
    }
    final users = app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text).toList();
    expect(users, ['Question 1', 'Question 2', 'Question 3']);
    expect(speech.starts, 1, reason: 'one start for the whole conversation: no tap, no restart');
    expect(speech.stops, 0);
    expect(speech.cancels, 0);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('the chat menu opens the copyable voice diagnostic log', (t) async {
    VoiceDiagnostics.clear();
    final speech = _DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    await t.pump();
    speech.say('How do I open the chat?', 1);
    await settleReply(t, app.state);
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));

    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-voice-diagnostics')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice-diagnostics-text')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-diagnostics-copy')), findsOneWidget);
    final log = VoiceDiagnostics.text;
    expect(log, contains('duplex selected=true'));
    expect(log, contains('speech start result=SpeechStart.started'));
    expect(log, contains('final turn=1'));
    expect(log, contains('coach finished speaking turn 1'));
    expect(log, isNot(contains('How do I open the chat?')), reason: 'only lengths are logged, never what was said');
  });

  testWidgets('a failed hands-free start opens the diagnostic log by itself', (t) async {
    VoiceDiagnostics.clear();
    final speech = _DuplexFake()..startResult = SpeechStart.unsupported;
    final voice = ScriptedVoice();
    await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('voice-diagnostics-text')), findsOneWidget);
    expect(VoiceDiagnostics.text, contains('speech start result=SpeechStart.unsupported'));
    expect(VoiceDiagnostics.text, contains('listening failed'));
  });
}
