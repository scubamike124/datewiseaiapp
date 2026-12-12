import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/widgets/dw.dart';

import 'fake_voice.dart';
import 'helpers.dart';

class _Speech implements SpeechService {
  int canceled = 0;
  final locales = <String>[];
  Completer<SpeechStart>? pendingStart;
  Completer<void>? pendingCancel;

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
  Future<SpeechStart> start({
    required String localeId,
    List<String> fallbackLocales = const [],
    required void Function(String words) onWords,
    void Function()? onUnsupported,
    void Function(String words)? onEnded,
  }) async {
    locales.add(localeId);
    onWords('A partial transcript');
    return pendingStart?.future ?? SpeechStart.started;
  }

  @override
  Future<String> stop() async => 'A final transcript';
  @override
  Future<void> cancel() async {
    canceled++;
    await pendingCancel?.future;
  }
}

final _mic = find.byKey(const ValueKey('hold-to-talk'));
final _stop = find.byKey(const ValueKey('voice-stop'));

Future<void> _enter(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('voice-mode')));
  await tester.pumpAndSettle();
}

void main() {
  for (final language in ['en', 'es']) {
    testWidgets('audio-only controls fit a small phone with large text ($language)', (t) async {
      await pumpApp(
        t,
        size: const Size(375, 667),
        scale: 2,
        tab: AppTab.chat,
        speech: _Speech(),
        prefs: onboardedPrefs(language: language),
      );
      await _enter(t);

      expect(_mic, findsOneWidget);
      expect(_stop, findsOneWidget);
      expect(t.widget<CircleIconButton>(_stop).tooltip, language == 'es' ? 'Detener' : 'Stop');
      expect(find.byKey(const ValueKey('voice-stage-scroll')), findsNothing);
      expect(find.byKey(const ValueKey('voice-caption')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('Stop cancels a capture and never sends its transcript', (t) async {
    final speech = _Speech();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, prefs: onboardedPrefs());
    await _enter(t);
    final press = await t.startGesture(t.getCenter(_mic));
    await t.pump();
    expect(find.text('A partial transcript'), findsOneWidget);

    await t.tap(_stop);
    await press.up();
    await t.pumpAndSettle();
    expect(speech.canceled, 1);
    expect(app.state.activeThread?.messages.where((message) => message.isUser) ?? [], isEmpty);
    expect(find.text('A partial transcript'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a delayed cancellation cannot cancel the next turn', (t) async {
    final speech = _Speech()..pendingCancel = Completer<void>();
    await pumpApp(t, tab: AppTab.chat, speech: speech, prefs: onboardedPrefs());
    await _enter(t);

    final first = await t.startGesture(t.getCenter(_mic));
    await t.pump();
    await t.tap(_stop);
    await first.up();
    final early = await t.startGesture(t.getCenter(_mic));
    await early.up();
    expect(speech.locales, ['en-US']);

    speech.pendingCancel!.complete();
    await t.pump();
    final next = await t.startGesture(t.getCenter(_mic));
    await t.pump();
    expect(speech.locales, ['en-US', 'en-US']);
    await next.up();
    await t.pumpAndSettle();
  });

  testWidgets('a starting recognizer drains after Stop before another turn can start', (t) async {
    final speech = _Speech()..pendingStart = Completer<SpeechStart>();
    await pumpApp(t, tab: AppTab.chat, speech: speech, prefs: onboardedPrefs());
    await _enter(t);
    final first = await t.startGesture(t.getCenter(_mic));
    await t.pump();
    await t.tap(_stop);
    await first.up();
    final early = await t.startGesture(t.getCenter(_mic));
    await early.up();
    expect(speech.locales, ['en-US']);

    speech.pendingStart!.complete(SpeechStart.started);
    await t.pump();
    final next = await t.startGesture(t.getCenter(_mic));
    await t.pump();
    expect(speech.locales, ['en-US', 'en-US']);
    await next.up();
    await t.pumpAndSettle();
  });

  testWidgets('the microphone can switch to Spanish within the same conversation', (t) async {
    final speech = _Speech();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, prefs: onboardedPrefs());
    await _enter(t);
    final first = await t.startGesture(t.getCenter(_mic));
    await first.up();
    await settleReply(t, app.state);

    await t.tap(find.byKey(const ValueKey('chat-menu')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu-mic-language')));
    await t.pumpAndSettle();
    await t.tap(find.text('Spanish'));
    await t.pumpAndSettle();

    final next = await t.startGesture(t.getCenter(_mic));
    await next.up();
    await settleReply(t, app.state);
    expect(speech.locales, ['en-US', 'es-MX']);
    expect(app.state.activeThread!.messages.where((m) => m.isUser), hasLength(2));
  });

  testWidgets('Stop silences audio after the text reply completed', (t) async {
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: _Speech(), voice: voice, prefs: onboardedPrefs());
    await _enter(t);
    final press = await t.startGesture(t.getCenter(_mic));
    await t.pump();
    await press.up();
    await settleReply(t, app.state);

    expect(app.state.isResponding, isFalse);
    expect(voice.speaking.value, isTrue);
    expect(find.text('A final transcript'), findsOneWidget);

    await t.tap(_stop);
    await t.pump();
    expect(voice.speaking.value, isFalse);
    expect(find.text('A final transcript'), findsOneWidget);
  });
}
