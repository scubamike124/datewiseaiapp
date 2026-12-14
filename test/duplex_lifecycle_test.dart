// Privacy and lifecycle of the hands-free (AI LIVE) conversation. While the app is open the microphone comes back by
// itself between turns; the moment the app leaves the foreground (home, app switcher, screen lock, a call, Control
// Center) the microphone is released and nothing resumes by itself. A screen lock does not always arrive as `paused`
// first: it can be `inactive`, `hidden` or `paused` alone, so each one must release the microphone on its own.
// The native side is the DuplexFake (test/fake_duplex.dart); iOS AVAudioSession behavior needs the iPhone.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/screens/shell.dart';

import 'fake_duplex.dart';
import 'fake_voice.dart';
import 'helpers.dart';

/// The way back to the foreground the engine reports (paused > hidden > inactive > resumed).
Future<void> _comeBack(WidgetTester t, AppLifecycleState from) async {
  final path = [AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];
  for (final s in path.skipWhile((s) => s != from).skip(1)) {
    t.binding.handleAppLifecycleStateChanged(s);
    await t.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  Future<(TestApp, DuplexFake, ScriptedVoice)> open(WidgetTester t) async {
    final speech = DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await t.pumpAndSettle();
    await t.pump();
    return (app, speech, voice);
  }

  testWidgets('while the app stays open the microphone resumes by itself between turns (one start, no cancel)', (t) async {
    final (app, speech, voice) = await open(t);
    for (var turn = 1; turn <= 3; turn++) {
      speech.say('Question $turn', turn);
      await settleReply(t, app.state);
      voice.finish();
      await t.pump(const Duration(milliseconds: 50));
      expect(speech.events.last, 'finished $turn', reason: 'the listener is told the coach is done: it listens again by itself');
    }
    expect(speech.starts, 1, reason: 'one open microphone for the whole conversation');
    expect(speech.cancels, 0);
    await t.pump(const Duration(seconds: 1));
  });

  for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
    testWidgets('${state.name} on its own (no other state before it) releases the microphone, even between turns; a tap resumes', (t) async {
      final (app, speech, voice) = await open(t);
      speech.say('First question', 1);
      await settleReply(t, app.state);
      voice.finish();
      await t.pump(const Duration(milliseconds: 50)); // between turns: listening, nobody speaking

      t.binding.handleAppLifecycleStateChanged(state);
      await t.pump(const Duration(milliseconds: 100));
      expect(speech.cancels, 1, reason: '${state.name}: the microphone is released');
      expect(voice.speaking.value, isFalse);

      await _comeBack(t, state);
      await t.pump(const Duration(seconds: 3));
      expect(speech.starts, 1, reason: 'nothing listens by itself after returning (privacy)');

      await t.tap(find.byKey(const ValueKey('voice-mic')));
      await t.pumpAndSettle();
      expect(speech.starts, 2, reason: 'one tap resumes');
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('${state.name} while the coach is speaking releases the microphone and silences her', (t) async {
      final (app, speech, voice) = await open(t);
      speech.say('Tell me something', 1);
      await settleReply(t, app.state);
      expect(voice.speaking.value, isTrue);

      t.binding.handleAppLifecycleStateChanged(state);
      await t.pump(const Duration(milliseconds: 100));
      expect(speech.cancels, 1);
      expect(voice.speaking.value, isFalse, reason: 'the coach stops');
      await _comeBack(t, state);
      await t.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('a screen lock (inactive, hidden, paused) then unlock releases once, not repeatedly, and does not listen on return', (t) async {
    final (_, speech, __) = await open(t);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(speech.cancels, 1, reason: 'one release for the whole lock, not one per state');
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pump(const Duration(seconds: 3));
    expect(speech.starts, 1);
    expect(speech.cancels, 1);
  });

  testWidgets('a brief interruption (Control Center, a notification pull-down: inactive then resumed) also releases the microphone', (t) async {
    final (_, speech, __) = await open(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump(const Duration(milliseconds: 50));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(seconds: 3));
    expect(speech.cancels, 1, reason: 'privacy first: listening stops on any inactive, and one tap resumes');
    expect(speech.starts, 1);
  });
}
