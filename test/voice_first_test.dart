// Voice first: in a voice conversation the coach says every notice aloud (the
// built-in device voice; no server, no AI tokens) and the conversation is
// hands-free: the microphone re-opens after she speaks, the user's turn ends
// on a natural pause, and listening stops for privacy when the app leaves the
// foreground. The recognizer is scripted with partial-result timelines; the
// voice is ScriptedVoice (what the screen asks the voice to say is recorded).

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:datewise_ai/app.dart';
import 'package:datewise_ai/l10n/l10n.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/tier.dart';
import 'package:datewise_ai/models/user_profile.dart';
import 'package:datewise_ai/screens/chat_screen.dart';
import 'package:datewise_ai/screens/shell.dart';
import 'package:provider/provider.dart';
import 'package:datewise_ai/services/ai_service.dart';
import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/coach_limit_messages.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:datewise_ai/services/mock_ai_service.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/storage_service.dart';
import 'package:datewise_ai/services/store_service.dart';
import 'package:datewise_ai/services/voice_service.dart';
import 'package:datewise_ai/services/voice_turns.dart';
import 'package:datewise_ai/state/app_state.dart';

import 'fake_voice.dart';
import 'helpers.dart';

final _en = lookupAppLocalizations(const Locale('en'));
final _es = lookupAppLocalizations(const Locale('es'));

/// A recognizer that plays one scripted timeline of partial results per
/// listening session (time since the session started, transcript so far).
class _Mic implements SpeechService {
  _Mic([List<List<(Duration, String)>> sessions = const []]) : _sessions = [...sessions];
  final List<List<(Duration, String)>> _sessions;
  int starts = 0, stops = 0, cancels = 0;

  /// What start() reports (a recognizer that cannot start reports unsupported).
  SpeechStart startResult = SpeechStart.started;

  /// When set, cancel() (releasing the microphone) completes only when this does.
  Completer<void>? holdCancel;
  bool active = false;
  String _words = '';
  final _timers = <Timer>[];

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
    final timeline = starts < _sessions.length ? _sessions[starts] : const <(Duration, String)>[];
    starts++;
    if (startResult != SpeechStart.started) return startResult;
    active = true;
    _words = '';
    for (final (at, words) in timeline) {
      _timers.add(Timer(at, () {
        if (!active) return;
        _words = words;
        onWords(words);
      }));
    }
    return SpeechStart.started;
  }

  void _end() {
    active = false;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  @override
  Future<String> stop() async {
    stops++;
    _end();
    final w = _words;
    _words = '';
    return w;
  }

  @override
  Future<void> cancel() async {
    cancels++;
    _end();
    _words = '';
    await holdCancel?.future;
  }
}

/// Answers only what DeviceSpeechService asks the plugin before handing over to the native dictation channel.
class _Stt implements SpeechToText {
  @override
  dynamic noSuchMethod(Invocation i) => switch (i.memberName) {
        #initialize => Future<bool>.value(true),
        #hasPermission => Future<bool>.value(true),
        #locales => Future<List<LocaleName>>.value([LocaleName('en_US', 'English')]),
        #cancel || #stop => Future<void>.value(),
        #isListening => false,
        _ => super.noSuchMethod(i),
      };
}

/// A press-and-hold gesture (hold-to-talk); DateWise starts a voice conversation with one tap.
bool _holdGesture(Widget w) =>
    w is GestureDetector && (w.onLongPress != null || w.onLongPressStart != null || w.onLongPressEnd != null);

/// Refuses every reply like the coach backend does.
class _FailingAI implements AIService {
  _FailingAI(this.error);
  final CoachUnavailableException error;
  int requests = 0;
  @override
  String get providerLabel => 'failing';
  @override
  Stream<String> streamReply(
      {required List<ChatMessage> history, required SubscriptionTier tier, UserProfile? profile, Coach? coach}) {
    requests++;
    return Stream.error(error);
  }
}

Future<TestApp> _pump(WidgetTester t,
    {required SpeechService speech, required VoiceService voice, AIService? ai, Map<String, Object>? prefs}) async {
  setSurface(t, const Size(390, 844), 1);
  SharedPreferences.setMockInitialValues(prefs ?? onboardedPrefs());
  final storage = await StorageService.create();
  final store = FakeStoreService(entitled: true);
  final app = TestApp(AppState(storage: storage, ai: ai ?? MockAIService(), store: store), store, storage);
  await t.pumpWidget(wrap(app, const DateWiseApp(initialTab: AppTab.chat), speech: speech, voice: voice));
  await t.pump();
  return app;
}

/// Opens the voice conversation (it starts listening at once).
Future<void> _talk(WidgetTester t) async {
  await t.tap(find.byKey(const ValueKey('voice-mode')));
  await t.pump();
}

Future<void> _advance(WidgetTester t, Duration d) async {
  const step = Duration(milliseconds: 50);
  for (var e = Duration.zero; e < d; e += step) {
    await t.pump(step);
  }
}

List<String> _users(TestApp app) =>
    [for (final m in app.state.activeThread?.messages ?? const <ChatMessage>[]) if (m.isUser) m.text];

const _ms = Duration(milliseconds: 1);

void main() {
  tearDown(() => CoachUsage.state.value = null);

  group('end of turn (adaptive)', () {
    test('a complete-sounding phrase ends after the short pause', () {
      expect(VoiceTurns.endOfTurnPause('Where should we go for dinner'), VoiceTurns.completePause);
      expect(VoiceTurns.endOfTurnPause('I think so.'), VoiceTurns.completePause);
      expect(VoiceTurns.endOfTurnPause('¿Qué le contesto a Ana?'), VoiceTurns.completePause);
      // Short answers are complete: no 2.8 s wait after "yes".
      for (final w in ['yes', 'Yes.', 'okay thanks', 'sure', 'Sí', 'claro', 'no gracias', 'Thank you', 'nope', 'Vale', 'Bueno sí',
        'Sounds good', 'sounds great', 'Me too', 'not yet', 'Of course', 'got it', 'Perfecto', 'Yo también', 'Todavía no',
        'por supuesto', 'Entendido.']) {
        expect(VoiceTurns.endOfTurnPause(w), VoiceTurns.completePause, reason: w);
      }
    });

    test('a phrase that stops mid-sentence waits longer', () {
      for (final w in [
        'I was thinking about asking her and',
        'I want to say something but',
        'So, um',
        'It went well, so',
        'Quiero invitarla pero',
        'No sé porque',
        'Okay,',
        'So',
        'um',
        'y',
        // One-word openers: the user is starting, not answering.
        'Well', 'Honestly', 'Basically', 'Actually', 'Okay', 'So,', 'Bueno', 'Mira', 'Oye', 'Pues', 'Well, um',
      ]) {
        expect(VoiceTurns.endOfTurnPause(w), VoiceTurns.midSentencePause, reason: w);
      }
      expect(VoiceTurns.midSentencePause, greaterThan(VoiceTurns.completePause));
      expect(VoiceTurns.completePause, const Duration(milliseconds: 1500));
      expect(VoiceTurns.midSentencePause.inMilliseconds, inInclusiveRange(2500, 3000));
      expect(VoiceTurns.idleTimeout.inSeconds, inInclusiveRange(20, 30));
    });

    test('a used-up allowance ends the conversation; a passing failure does not', () {
      for (final code in [
        CoachLimitCode.dailyLimit,
        CoachLimitCode.monthlyLimit,
        CoachLimitCode.serviceBudgetExhausted,
        CoachLimitCode.subscriptionExpired,
        CoachLimitCode.subscriptionRevoked,
        CoachLimitCode.appUpdateRequired,
      ]) {
        expect(VoiceTurns.failureEndsConversation(code), isTrue, reason: code);
      }
      for (final code in [null, CoachLimitCode.rateLimited, CoachLimitCode.guardUnavailable]) {
        expect(VoiceTurns.failureEndsConversation(code), isFalse, reason: code);
      }
    });
  });

  testWidgets('a thinking pause mid-sentence is not cut off; the turn ends 1.5 s after a complete phrase', (t) async {
    final mic = _Mic([
      [
        (_ms * 100, 'So I was thinking about'),
        // 2.2 s of thinking: longer than the 1.5 s pause, shorter than the mid-sentence one.
        (_ms * 2300, 'So I was thinking about asking her out for coffee'),
      ],
    ]);
    final voice = ScriptedVoice();
    final app = await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    expect(mic.starts, 1);

    await _advance(t, const Duration(milliseconds: 2250));
    expect(mic.stops, 0, reason: 'still listening while the user thinks');
    expect(_users(app), isEmpty);

    await _advance(t, const Duration(milliseconds: 1400)); // 3.65 s: 1.35 s after the last words
    expect(mic.stops, 0);
    await _advance(t, const Duration(milliseconds: 300)); // past 2.3 + 1.5 s
    expect(mic.stops, 1, reason: 'the turn ended on the natural pause');
    expect(_users(app), ['So I was thinking about asking her out for coffee'], reason: 'sent at once');
    await settleReply(t, app.state);
  });

  testWidgets('turn-taking: listening, thinking, speaking, listening again (hands-free)', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'How do I start a conversation with her')],
      const [],
    ]);
    final voice = ScriptedVoice();
    final app = await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    expect(find.text(_en.listening), findsOneWidget);

    await _advance(t, const Duration(milliseconds: 1600));
    expect(app.state.isResponding, isTrue);
    expect(find.text(_en.voiceThinking), findsOneWidget, reason: 'a short thinking cue');

    await settleReply(t, app.state);
    expect(voice.spoken, hasLength(1), reason: 'the reply is read aloud');
    expect(voice.speaking.value, isTrue);
    expect(find.text(_en.voiceSpeakingHint), findsOneWidget);
    expect(mic.starts, 1, reason: 'never listening while the coach speaks');

    voice.finish();
    await t.pump();
    await t.pump();
    expect(mic.starts, 2, reason: 'the microphone re-opened by itself');
    expect(find.text(_en.listening), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  testWidgets('the first voice turn of a new conversation reads only the reply, never the greeting', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'Where should we go for a first date')],
    ]);
    final voice = ScriptedVoice();
    final app = await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    await _advance(t, const Duration(milliseconds: 1600));
    await settleReply(t, app.state);
    final messages = app.state.activeThread!.messages;
    final earlier = [for (final m in messages.sublist(0, messages.length - 1)) if (!m.isUser) m.text];
    expect(earlier, isNotEmpty, reason: 'a new conversation starts with the greeting');
    expect(voice.streamed.where((s) => earlier.contains(s.$1)), isEmpty);
    expect(voice.spoken, hasLength(1));
    expect(earlier, isNot(contains(voice.spoken.single)));
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  testWidgets('tapping the microphone while the coach speaks interrupts her and listens', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'What should I wear tonight')],
      const [],
    ]);
    final voice = ScriptedVoice();
    final app = await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    await _advance(t, const Duration(milliseconds: 1600));
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);

    await t.tap(find.byKey(const ValueKey('voice-mic')));
    await t.pump();
    await t.pump();
    expect(voice.speaking.value, isFalse, reason: 'she stopped');
    expect(mic.starts, 2, reason: 'and the user has the floor');
    await _advance(t, const Duration(seconds: 2));
    expect(mic.starts, 2, reason: 'an interrupted speech does not open a second session');
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  testWidgets('one tap starts listening at once: no press-and-hold anywhere in the voice controls', (t) async {
    final mic = _Mic([const []]);
    final voice = ScriptedVoice();
    await _pump(t, speech: mic, voice: voice);
    // The composer microphone is a plain tap target.
    final entry = find.byKey(const ValueKey('voice-mode'));
    expect(find.descendant(of: entry, matching: find.byWidgetPredicate(_holdGesture)), findsNothing);
    await t.tap(entry); // one tap, released at once
    await t.pump();
    expect(mic.starts, 1, reason: 'listening started on the tap itself');
    expect(find.text(_en.listening), findsOneWidget);
    for (final key in ['voice-mic', 'voice-stop']) {
      expect(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byWidgetPredicate(_holdGesture)), findsNothing,
          reason: key);
    }
    expect(find.text('Hold to talk'), findsNothing);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  test('no hold-to-talk code path or copy is left in the app', () {
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final src = f.readAsStringSync();
      for (final banned in ['onLongPressStart', 'onLongPressEnd', 'onLongPressUp', 'holdToTalk', 'Hold to talk',
          'hold the talk button', 'Mantén presionado', 'mantienes presionado']) {
        expect(src.contains(banned), isFalse, reason: '${f.path}: $banned');
      }
    }
  });

  testWidgets('six hands-free turns in a row: each pause sends, the coach answers aloud, the mic re-opens', (t) async {
    const said = [
      'I have a first date on Friday',
      'She likes jazz and hiking',
      'Where should we go',
      'What should I ask her',
      'Okay thanks',
      'One more thing about texting after',
    ];
    final mic = _Mic([for (final w in said) [(_ms * 200, w)], const []]);
    final voice = ScriptedVoice();
    final app = await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    for (var i = 0; i < said.length; i++) {
      expect(mic.starts, i + 1, reason: 'turn ${i + 1} listens');
      await _advance(t, const Duration(milliseconds: 1800)); // the words, then the 1.5 s end-of-speech pause
      expect(_users(app), said.sublist(0, i + 1), reason: 'turn ${i + 1} was sent without a tap');
      await settleReply(t, app.state);
      expect(voice.spoken, hasLength(i + 1), reason: 'reply ${i + 1} is spoken once');
      voice.finish();
      await t.pump();
      await t.pump();
    }
    expect(mic.starts, said.length + 1, reason: 'still hands-free after the sixth reply');
    final replies = app.state.activeThread!.messages.where((m) => !m.isUser && m.status == MessageStatus.ok).length;
    expect(replies, greaterThanOrEqualTo(said.length));
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  testWidgets('a 409 DUPLICATE_REQUEST with no reply in a voice turn is shown and said as a failure; the mic re-opens', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'Sounds good')],
      const [],
    ]);
    final voice = ScriptedVoice();
    final ai = _FailingAI(const CoachUnavailableException('http',
        statusCode: 409, code: CoachLimitCode.duplicateRequest, retryAfter: 5));
    final app = await _pump(t, speech: mic, voice: voice, ai: ai);
    await _talk(t);
    await _advance(t, const Duration(milliseconds: 1700));
    await t.pump();
    expect(ai.requests, 1);
    final reply = app.state.activeThread!.messages.last;
    expect(reply.status, MessageStatus.failed, reason: 'a reply the server holds but this device never got is not dropped');
    expect(reply.failedCode, CoachLimitCode.duplicateRequest);
    expect(find.byKey(const ValueKey('reply-failed-notice')), findsOneWidget);
    expect(find.byKey(const ValueKey('retry')), findsOneWidget);
    expect(voice.spoken, [_en.coachDuplicateRetry]);
    expect(mic.starts, 1);
    voice.finish();
    await t.pump();
    await t.pump();
    expect(mic.starts, 2, reason: 'hands-free does not hang: the microphone re-opens');
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  for (final (lang, prefs, said, l) in [
    ('en', onboardedPrefs(), 'What should I text her tonight', _en),
    ('es', spanishPrefs(), 'Qué le escribo esta noche a Ana', _es),
  ]) {
    testWidgets('the used-up allowance notice with its reset time is spoken, exactly as shown ($lang)', (t) async {
      final mic = _Mic([
        [(Duration.zero, said)],
      ]);
      final voice = ScriptedVoice();
      final ai = _FailingAI(CoachUnavailableException('http',
          statusCode: 429, code: CoachLimitCode.serviceBudgetExhausted, retryAfter: 3 * 3600));
      final app = await _pump(t, speech: mic, voice: voice, ai: ai, prefs: prefs);
      await _talk(t);
      await _advance(t, const Duration(milliseconds: 1700));
      await t.pump();

      expect(ai.requests, 1);
      final reply = app.state.activeThread!.messages.last;
      expect(reply.status, MessageStatus.failed);
      final shown = t.widget<Text>(find.byKey(const ValueKey('reply-failed-notice'))).data!;
      final expected = replyFailureNotice(l,
          status: MessageStatus.failed, code: reply.failedCode, retryAt: reply.failedRetryAt);
      expect(shown, expected);
      expect(expected, isNot(l.coachLimitBudgetUsedUp), reason: 'names the time it is back');
      expect(voice.spoken, [expected], reason: 'Ava says the notice aloud');

      // The allowance is used up: the conversation ends gracefully instead of listening again.
      voice.finish();
      await _advance(t, const Duration(seconds: 3));
      expect(mic.starts, 1);
      expect(ai.requests, 1);
    });
  }

  testWidgets('a network error is spoken, then the microphone re-opens', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'Can you help me plan a date')],
      const [],
    ]);
    final voice = ScriptedVoice();
    final ai = _FailingAI(const CoachUnavailableException('network'));
    await _pump(t, speech: mic, voice: voice, ai: ai);
    await _talk(t);
    await _advance(t, const Duration(milliseconds: 1700));
    await t.pump();
    expect(voice.spoken, [_en.chatErrorOffline]);
    expect(mic.starts, 1);
    voice.finish();
    await t.pump();
    await t.pump();
    expect(mic.starts, 2);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  testWidgets('guard and server errors are spoken in Spanish with a Spanish coach', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'Hola, necesito un consejo')],
      const [],
    ]);
    final voice = ScriptedVoice();
    final ai = _FailingAI(const CoachUnavailableException('http', statusCode: 503, code: CoachLimitCode.guardUnavailable));
    await _pump(t, speech: mic, voice: voice, ai: ai, prefs: spanishPrefs());
    await _talk(t);
    await _advance(t, const Duration(milliseconds: 1700));
    await t.pump();
    expect(voice.spoken, [_es.coachLimitServiceProblem]);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  testWidgets('"I didn\'t catch that" is spoken and the microphone re-opens', (t) async {
    final mic = _Mic([const [], const []]);
    final voice = ScriptedVoice();
    await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    await t.tap(find.byKey(const ValueKey('voice-mic'))); // ends the turn with nothing heard
    await t.pump();
    await t.pump();
    expect(voice.spoken, [_en.voiceNoSpeechListening]);
    expect(find.text(_en.voiceNoSpeechListening), findsOneWidget, reason: 'shown as well');
    voice.finish();
    await t.pump();
    await t.pump();
    expect(mic.starts, 2);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
  });

  testWidgets('silence ends listening after the idle timeout, with a spoken goodbye', (t) async {
    final mic = _Mic([const []]);
    final voice = ScriptedVoice();
    await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    await _advance(t, VoiceTurns.idleTimeout - const Duration(seconds: 1));
    expect(find.text(_en.listening), findsOneWidget);
    expect(voice.spoken, isEmpty);

    await _advance(t, const Duration(seconds: 2));
    expect(mic.cancels, greaterThanOrEqualTo(1), reason: 'the microphone is released');
    expect(find.text(_en.listening), findsNothing);
    expect(voice.spoken, [_en.voiceIdleEnd]);
    voice.finish();
    await _advance(t, const Duration(seconds: 2));
    expect(mic.starts, 1, reason: 'listening does not resume by itself');
  });

  for (final states in [
    [AppLifecycleState.inactive],
    [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused],
  ]) {
    testWidgets('leaving the foreground (${states.last.name}) stops listening at once and never resumes by itself',
        (t) async {
      final mic = _Mic([
        [(Duration.zero, 'I want to tell you about my date')],
      ]);
      final voice = ScriptedVoice();
      final app = await _pump(t, speech: mic, voice: voice);
      await _talk(t);
      await t.pump(const Duration(milliseconds: 500));
      expect(mic.active, isTrue);

      for (final s in states) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump();
      expect(mic.active, isFalse, reason: 'recognizer canceled: microphone and audio session released');
      expect(mic.cancels, greaterThanOrEqualTo(1));
      expect(mic.stops, 0, reason: 'nothing is kept or sent');
      expect(find.text(_en.listening), findsNothing);

      for (final s in states.reversed.skip(1)) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _advance(t, const Duration(seconds: 5));
      expect(mic.starts, 1, reason: 'the user resumes by tapping the microphone');
      expect(_users(app), isEmpty);
    });
  }

  testWidgets('leaving the foreground while the coach speaks silences her', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'Give me an opening line')],
      const [],
    ]);
    final voice = ScriptedVoice();
    final app = await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    await _advance(t, const Duration(milliseconds: 1600));
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(voice.speaking.value, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _advance(t, const Duration(seconds: 3));
    expect(mic.starts, 1);
  });

  testWidgets('a one-word answer ends the turn after the short pause', (t) async {
    final mic = _Mic([
      [(Duration.zero, 'yes')],
    ]);
    final app = await _pump(t, speech: mic, voice: ScriptedVoice());
    await _talk(t);
    await _advance(t, const Duration(milliseconds: 1400));
    expect(mic.stops, 0);
    await _advance(t, const Duration(milliseconds: 250));
    expect(mic.stops, 1);
    expect(_users(app), ['yes']);
    await settleReply(t, app.state);
  });

  testWidgets('a lost audio route while listening is spoken as an interruption, not an unsupported language',
      (t) async {
    const channel = MethodChannel('datewise/continuous_dictation');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final native = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call.method);
      return call.method == 'start' ? true : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final voice = ScriptedVoice();
    await _pump(t, speech: DeviceSpeechService.continuousForTesting(_Stt()), voice: voice);
    await _talk(t);
    await t.pump();
    expect(native, contains('start'));

    // AVAudioSession route lost / interruption: the native side reports "interrupted".
    await messenger.handlePlatformMessage(
        channel.name, const StandardMethodCodec().encodeMethodCall(const MethodCall('interrupted')), (_) {});
    await t.pump();
    await t.pump();
    expect(native, contains('cancel'), reason: 'the microphone is released');
    expect(voice.spoken, [_en.voiceListeningInterrupted]);
    expect(find.text(_en.voiceListeningInterrupted), findsOneWidget);
    expect(find.text(_en.voiceLanguageUnsupported), findsNothing);
  });

  testWidgets('a native start that was canceled (stop came first) is an interruption and leaves nothing running',
      (t) async {
    const channel = MethodChannel('datewise/continuous_dictation');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final native = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call.method);
      return call.method == 'start' ? 'canceled' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final voice = ScriptedVoice();
    await _pump(t, speech: DeviceSpeechService.continuousForTesting(_Stt()), voice: voice);
    await _talk(t);
    await t.pump();
    await t.pump();
    expect(native, contains('start'));
    expect(native, contains('cancel'), reason: 'the microphone is released');
    expect(voice.spoken, [_en.voiceListeningInterrupted]);
    expect(find.text(_en.voiceLanguageUnsupported), findsNothing);
  });

  testWidgets('a recognizer failure is spoken once the microphone is released', (t) async {
    final mic = _Mic()..startResult = SpeechStart.unsupported;
    final voice = ScriptedVoice();
    await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    await t.pump();
    await t.pump();
    expect(voice.spoken, [_en.voiceLanguageUnsupported]);
  });

  testWidgets('a recognizer failure is not spoken if the app left the foreground before the mic was released',
      (t) async {
    final mic = _Mic()
      ..startResult = SpeechStart.unsupported
      ..holdCancel = Completer<void>();
    final voice = ScriptedVoice();
    await _pump(t, speech: mic, voice: voice);
    await _talk(t);
    await t.pump();
    expect(mic.cancels, 1, reason: 'releasing the microphone');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    mic.holdCancel!.complete();
    await t.pump();
    await t.pump();
    expect(voice.spoken, isEmpty, reason: 'nothing is spoken while inactive');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(voice.spoken, isEmpty, reason: 'and nothing is spoken late on return');
  });

  testWidgets('with only a basic system voice, a one-time tip suggests a free Premium voice', (t) async {
    const channel = MethodChannel('flutter_tts');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => 1);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final voice = DeviceVoiceService.forTesting(FlutterTts(), [
      {'name': 'Samantha', 'locale': 'en-US', 'gender': 'female', 'quality': 'default', 'identifier': 'com.apple.voice.compact.en-US.Samantha'},
    ]);
    final app = await _pump(t, speech: _Mic(), voice: voice);
    await _talk(t);
    await t.pump();
    expect(find.byKey(const ValueKey('voice-quality-tip')), findsNothing, reason: 'never while the mic listens');
    expect(app.state.voiceTipShown, isFalse);
    await t.tap(find.byKey(const ValueKey('voice-stop'))); // End conversation
    await t.pump();
    expect(find.byKey(const ValueKey('voice-quality-tip')), findsOneWidget);
    expect(find.text(_en.voiceQualityTip), findsOneWidget);
    expect(app.state.voiceTipShown, isTrue);
    await _advance(t, const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    await _advance(t, const Duration(seconds: 3));
  });

  testWidgets('"Type instead" ends the conversation and shows the tip; a tab switch never does (no build-time snackbar)',
      (t) async {
    const channel = MethodChannel('flutter_tts');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => 1);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    List<Map<String, String>> basic() => [
          {'name': 'Samantha', 'locale': 'en-US', 'gender': 'female', 'quality': 'default', 'identifier': 'com.apple.voice.compact.en-US.Samantha'},
        ];

    // A tab switch while talking: the voice session ends during build; no tip, no exception, not marked shown.
    final app = await _pump(t, speech: _Mic(), voice: DeviceVoiceService.forTesting(FlutterTts(), basic()));
    await _talk(t);
    await t.pump();
    t.element(find.byType(ChatScreen)).read<ShellController>().go(AppTab.home);
    await t.pump();
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('voice-quality-tip')), findsNothing);
    expect(app.state.voiceTipShown, isFalse, reason: 'still owed to the user');
    await _advance(t, const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    await _advance(t, const Duration(seconds: 3));

    // "Type instead" from the voice dock.
    final app2 = await _pump(t, speech: _Mic(), voice: DeviceVoiceService.forTesting(FlutterTts(), basic()));
    await _talk(t);
    await t.pump();
    await t.tap(find.byIcon(Icons.keyboard_alt_outlined));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('voice-quality-tip')), findsOneWidget);
    expect(app2.state.voiceTipShown, isTrue);
    await _advance(t, const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    await _advance(t, const Duration(seconds: 3));
  });

  testWidgets('no tip when the coach already has a Premium voice', (t) async {
    const channel = MethodChannel('flutter_tts');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => 1);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final voice = DeviceVoiceService.forTesting(FlutterTts(), [
      {'name': 'Ava', 'locale': 'en-US', 'gender': 'female', 'quality': 'premium', 'identifier': 'com.apple.voice.premium.en-US.Ava'},
    ]);
    final app = await _pump(t, speech: _Mic(), voice: voice);
    await _talk(t);
    await t.pump();
    expect(find.byKey(const ValueKey('voice-quality-tip')), findsNothing);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
    expect(find.byKey(const ValueKey('voice-quality-tip')), findsNothing);
    expect(app.state.voiceTipShown, isFalse);
    await _advance(t, const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    await _advance(t, const Duration(seconds: 3));
  });

  group('device voice (flutter_tts channel)', () {
    const channel = MethodChannel('flutter_tts');
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      DeviceVoiceService.useAudioPath = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return 1;
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      DeviceVoiceService.pauseFor = (d) => Future<void>.delayed(d);
    });

    Future<void> native(String method) async {
      const codec = StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage('flutter_tts', codec.encodeMethodCall(MethodCall(method)), (_) {});
    }

    final voices = [
      {'name': 'Ava', 'locale': 'en-US', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.en-US.Ava'},
      {'name': 'Paulina', 'locale': 'es-MX', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.es-MX.Paulina'},
    ];

    String argText(MethodCall c) {
      final a = c.arguments;
      return '${a is List ? a.first : a}';
    }

    List<String> spokenTexts() => [for (final c in calls) if (c.method == 'speak') argText(c)];

    /// Plays every chunk the service hands to the synthesizer: didStart, then didFinish.
    Future<void> playAll(Future<bool> done) async {
      var finished = false;
      unawaited(done.then((_) => finished = true));
      var handled = 0;
      for (var i = 0; i < 200 && !finished; i++) {
        final n = spokenTexts().length;
        if (n > handled) {
          handled = n;
          await native('speak.onStart');
          await native('speak.onComplete');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('a limit notice is spoken by the built-in voice; whenDone follows didStart / didFinish', () async {
      DeviceVoiceService.pauseFor = (_) async {};
      final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
      const notice = "Today's coaching allowance is used up. Your coach will be back at 4:00 PM.";
      await s.speak(notice, Coaches.ava);
      final done = s.whenDone();
      expect(spokenTexts(), hasLength(1));
      expect(spokenTexts().single, contains('coaching allowance is used up'));
      var finished = false;
      unawaited(done.then((_) => finished = true));
      await native('speak.onStart');
      expect(s.speaking.value, isTrue, reason: 'didStart');
      await Future<void>.delayed(Duration.zero);
      expect(finished, isFalse, reason: 'not done before didFinish');
      await native('speak.onComplete');
      // A second sentence, if the notice was split, is spoken the same way.
      await playAll(done);
      expect(await done, isTrue);
      expect(s.speaking.value, isFalse);
      expect(spokenTexts().join(' '), allOf(contains('back at'), contains('4')));
    });

    test('Spanish text uses a Spanish voice', () async {
      final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
      await s.speak('Se agotó el límite de coaching de hoy. Tu coach volverá a las 4:00 p.m.', Coaches.ava);
      final voice = calls.lastWhere((c) => c.method == 'setVoice').arguments as Map;
      expect(voice['locale'], 'es-MX');
    });

    test('a stopped notice reports false (the microphone does not re-open)', () async {
      final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
      await s.speak('I didn\'t catch that.', Coaches.ava);
      final done = s.whenDone();
      await native('speak.onStart');
      await s.stop();
      expect(await done, isFalse);
    });

    test('a final reply with nothing speakable reports true, not the earlier stopped reply', () async {
      final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
      await s.speak('Hello there, this is Ava.', Coaches.ava);
      final first = s.whenDone();
      await s.stop();
      expect(await first, isFalse);
      await s.speakStreaming('🙂', Coaches.ava, done: true, key: 'reply-2');
      expect(await s.whenDone(), isTrue, reason: 'the hands-free conversation listens again');
      expect(s.speaking.value, isFalse);
    });

    test('nothing to speak reports true at once', () async {
      final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
      expect(await s.whenDone(), isTrue);
    });
  });
}
