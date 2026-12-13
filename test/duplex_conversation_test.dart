// Hands-free conversation on a duplex microphone (AI LIVE's listener on the iPhone): the microphone stays open
// while the coach speaks, the turn ends on silence (reported by the listener, no Dart timers), speaking over the
// coach stops her at once, and the listener is told when the coach starts and stops talking. The recognizer is a
// fake that plays the native side of datewise/continuous_dictation.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/speech_service.dart';

import 'fake_voice.dart';
import 'helpers.dart';

class _DuplexFake implements SpeechService, DuplexSpeech {
  int starts = 0;
  int stops = 0;
  int cancels = 0;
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
    return SpeechStart.started;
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
}
