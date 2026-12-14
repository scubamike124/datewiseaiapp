// Voice-first end-to-end test on an iOS simulator: the coach's built-in voice
// (flutter_tts over AVSpeechSynthesizer, exactly the voice of the internal
// TestFlight builds; no Kokoro, no server) says the limit and error notices
// aloud, and the hands-free conversation takes turns by itself.
//
// Runs under `flutter test integration_test/voice_first_e2e_test.dart -d <simulator>`
// (.github/workflows/ios-sim-release-e2e.yml). Zero AI tokens and $0: the coach
// backend is a local stand-in (no request leaves the simulator) and the store
// is the fake one. The simulator cannot capture a real microphone or grant
// speech recognition, so recognition is a scripted stand-in; the native
// recognizer channel is checked to refuse safely without permission.
//
// Measured (summary in voice-first-summary.json, E2E_OUT_DIR): AVSpeechSynthesizer
// didStart / didFinish for the limit notice in English and Spanish, and the
// time from the end of the user's turn to the coach's first spoken word with a
// streamed reply.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:datewise_ai/app.dart';
import 'package:datewise_ai/avatar/lip_sync.dart';
import 'package:datewise_ai/l10n/l10n.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/tier.dart';
import 'package:datewise_ai/models/user_profile.dart';
import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/ai_service.dart';
import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/coach_limit_messages.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/storage_service.dart';
import 'package:datewise_ai/services/store_service.dart';
import 'package:datewise_ai/services/voice_service.dart';
import 'package:datewise_ai/state/app_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _outDir = String.fromEnvironment('E2E_OUT_DIR');
final _en = lookupAppLocalizations(const Locale('en'));
final _es = lookupAppLocalizations(const Locale('es'));
final _summary = <String, Object?>{'started': DateTime.now().toIso8601String(), 'scenarios': <String, Object?>{}};
Map<String, Object?> get _scenarios => _summary['scenarios']! as Map<String, Object?>;

late final DeviceVoiceService _device;
late final _RecordingVoice _voice;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  setUpAll(() async {
    // As lib/main.dart builds it for the TestFlight builds (DW_AVATAR_AUDIO_PATH off): flutter_tts only.
    final tts = FlutterTts();
    await tts.awaitSpeakCompletion(false);
    final raw = await tts.getVoices;
    final voices = <Map<String, String>>[
      if (raw is List)
        for (final v in raw)
          if (v is Map) {for (final e in v.entries) '${e.key}': '${e.value}'},
    ];
    _device = DeviceVoiceService.forTesting(tts, voices);
    _voice = _RecordingVoice(_device);
    _summary['voices'] = {
      'en': voices.where((v) => (v['locale'] ?? '').startsWith('en')).length,
      'es': voices.where((v) => (v['locale'] ?? '').startsWith('es')).length,
    };
    _log('system voices: ${voices.length}');
  });

  tearDownAll(() {
    _summary['finished'] = DateTime.now().toIso8601String();
    final json = const JsonEncoder.withIndent('  ').convert(_summary);
    for (final dir in [if (_outDir.isNotEmpty) _outDir, '${Directory.systemTemp.path}/release-e2e']) {
      try {
        Directory(dir).createSync(recursive: true);
        File('$dir/voice-first-summary.json').writeAsStringSync(json);
      } catch (_) {}
    }
    _log('VOICE-FIRST SUMMARY ${jsonEncode(_summary)}');
  });

  for (final (lang, l) in [('en', _en), ('es', _es)]) {
    _scenario('built-in voice speaks the limit notice ($lang): didStart, didFinish', (t, r) async {
      final now = DateTime.now();
      var retryAt = DateTime(now.year, now.month, now.day, 16);
      if (!retryAt.isAfter(now)) retryAt = now.add(const Duration(hours: 3));
      final notice = coachLimitMessage(l, CoachLimitCode.serviceBudgetExhausted, retryAt: retryAt)!;
      r['text'] = notice;
      final clock = Stopwatch()..start();
      final speaking = _voice.speak(notice, Coaches.byId(lang == 'es' ? 'sofia' : 'ava'));
      final done = _voice.whenDone();
      await speaking;
      await _until(t, () => _device.speaking.value || _voice.finished, 'didStart', timeout: const Duration(seconds: 20));
      r['didStartMs'] = clock.elapsedMilliseconds;
      expect(_device.speaking.value || _voice.finished, isTrue);
      final toTheEnd = await done.timeout(const Duration(seconds: 40));
      r['didFinishMs'] = clock.elapsedMilliseconds;
      r['spokenToTheEnd'] = toTheEnd;
      expect(toTheEnd, isTrue, reason: 'AVSpeechSynthesizer reported didFinish for every sentence');
      expect(_device.speaking.value, isFalse);
    });
  }

  _scenario('voice conversation: a mocked limit refusal is spoken with its reset time, then ends', (t, r) async {
    final speech = _ScriptedMic(['What should I text her tonight']);
    final ai = _RefusingAI(const CoachUnavailableException('http',
        statusCode: 429, code: CoachLimitCode.serviceBudgetExhausted, retryAfter: 3 * 3600));
    final app = await _launch(t, speech, ai);
    _voice.reset();
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await _until(t, () => _voice.spokenTexts.isNotEmpty, 'the notice handed to the voice', timeout: const Duration(seconds: 20));
    final reply = app.state.activeThread!.messages.last;
    final shown = t.widget<Text>(find.byKey(const ValueKey('reply-failed-notice'))).data!;
    final expected =
        replyFailureNotice(_en, status: MessageStatus.failed, code: reply.failedCode, retryAt: reply.failedRetryAt);
    r['shown'] = shown;
    r['spoken'] = [..._voice.spokenTexts];
    expect(shown, expected);
    expect(_voice.spokenTexts, [expected]);
    await _until(t, () => _device.speaking.value || _voice.finished, 'didStart');
    expect(await _voice.whenDone().timeout(const Duration(seconds: 40)), isTrue, reason: 'didFinish');
    await _settle(t, const Duration(seconds: 3));
    expect(speech.starts, 1, reason: 'the allowance is used up: no new listening session');
    expect(ai.requests, 1);
  });

  _scenario('voice conversation: end of turn to first spoken word (streamed reply), hands-free, privacy', (t, r) async {
    final speech = _ScriptedMic(['Where should we go for a first date', '']);
    final ai = _StreamingAI();
    final app = await _launch(t, speech, ai);
    _voice.reset();
    DateTime? firstSound;
    void onSpeaking() {
      if (_device.speaking.value) firstSound ??= DateTime.now();
    }

    _device.speaking.addListener(onSpeaking);
    try {
      await t.tap(find.byKey(const ValueKey('voice-mode')));
      await _until(t, () => speech.endOfTurnAt != null, 'end of turn (natural pause)', timeout: const Duration(seconds: 10));
      await _until(t, () => firstSound != null, 'first spoken word', timeout: const Duration(seconds: 20));
      final end = speech.endOfTurnAt!;
      r['endOfTurnToRequestMs'] = ai.firstRequestAt!.difference(end).inMilliseconds;
      r['mockFirstTokenDelayMs'] = _StreamingAI.firstToken.inMilliseconds;
      r['endOfTurnToFirstSpeakCallMs'] = _voice.firstHandOffAt!.difference(end).inMilliseconds;
      r['endOfTurnToTtsDidStartMs'] = firstSound!.difference(end).inMilliseconds;
      r['replyStillStreamingAtFirstWord'] = app.state.isResponding;
      _log('latency: $r');
      expect(firstSound!.difference(end), lessThan(const Duration(seconds: 5)));

      await _until(t, () => !app.state.isResponding, 'reply complete', timeout: const Duration(seconds: 30));
      await _until(t, () => speech.starts == 2, 'microphone re-opened after the coach finished',
          timeout: const Duration(seconds: 90));
      expect(_device.speaking.value, isFalse, reason: 'never listening while she speaks');

      // Privacy: leaving the foreground stops listening at once and does not resume.
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(speech.cancels, greaterThanOrEqualTo(1));
      expect(speech.active, isFalse);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _settle(t, const Duration(seconds: 3));
      expect(speech.starts, 2, reason: 'the user resumes by tapping the microphone');
    } finally {
      _device.speaking.removeListener(onSpeaking);
    }
  });

  _scenario('microphone: the native recognizer refuses safely without speech permission; the notice is spoken',
      (t, r) async {
    const dictation = MethodChannel('datewise/continuous_dictation');
    Object? started;
    try {
      started = await dictation.invokeMethod<bool>('start', 'en-US');
    } on PlatformException catch (e) {
      started = 'PlatformException ${e.code}';
    }
    r['nativeStartWithoutPermission'] = started;
    await dictation.invokeMethod<void>('cancel');
    expect(started, isNot(true), reason: 'no recording without the speech-recognition permission');

    // The app, with a recognizer that reports a denial as DeviceSpeechService does: said aloud, not only shown.
    final speech = _ScriptedMic(const [], deny: true);
    await _launch(t, speech, _StreamingAI());
    _voice.reset();
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await _until(t, () => _voice.spokenTexts.isNotEmpty, 'permission notice spoken', timeout: const Duration(seconds: 10));
    r['spoken'] = [..._voice.spokenTexts];
    expect(_voice.spokenTexts, [_en.voicePermissionNeeded]);
    expect(await _voice.whenDone().timeout(const Duration(seconds: 40)), isTrue);
  });
}

// ---------------------------------------------------------------------------

void _scenario(String name, Future<void> Function(WidgetTester t, Map<String, Object?> r) body) {
  testWidgets(name, (t) async {
    final r = <String, Object?>{};
    _scenarios[name] = {'result': 'did not finish', 'details': r};
    try {
      await body(t, r);
      _scenarios[name] = {'result': 'pass', 'details': r};
      _log('PASS $name $r');
    } catch (e) {
      _scenarios[name] = {'result': 'FAIL', 'error': '$e', 'details': r};
      _log('FAIL $name $e $r');
      rethrow;
    } finally {
      await _voice.stop();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    }
  });
}

Future<TestApp> _launch(WidgetTester t, SpeechService speech, AIService ai) async {
  await t.pumpWidget(const SizedBox.shrink());
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  await prefs.setBool('dw_onboarded', true);
  await prefs.setBool('dw_ai_consent', true);
  await prefs.setInt('dw_ai_consent_version', StorageService.aiConsentVersion);
  await prefs.setString('dw_coach', 'ava');
  await prefs.setString('dw_profile', '{"goals":["profile","conversations","dates"],"language":"en"}');
  final storage = await StorageService.create();
  final store = FakeStoreService(entitled: true);
  final state = AppState(storage: storage, ai: ai, store: store);
  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<StoreService>.value(value: store),
      ChangeNotifierProvider<AppState>.value(value: state),
      Provider<VoiceService>.value(value: _voice),
      Provider<SpeechService>.value(value: speech),
    ],
    child: const DateWiseApp(initialTab: AppTab.chat),
  ));
  await _until(t, () => find.byKey(const ValueKey('voice-mode')).evaluate().isNotEmpty, 'chat');
  await _settle(t, const Duration(milliseconds: 500));
  return TestApp(state, store, storage);
}

class TestApp {
  TestApp(this.state, this.store, this.storage);
  final AppState state;
  final StoreService store;
  final StorageService storage;
}

/// The device voice, with what the screen asks it to say recorded.
class _RecordingVoice implements VoiceService, LipSyncSource {
  _RecordingVoice(this._inner);
  final DeviceVoiceService _inner;
  final spokenTexts = <String>[];
  DateTime? firstHandOffAt;
  bool finished = false;

  void reset() {
    spokenTexts.clear();
    firstHandOffAt = null;
    finished = false;
  }

  @override
  LipSyncDriver get lipSync => _inner.lipSync;
  @override
  bool get available => true;
  @override
  ValueListenable<bool> get speaking => _inner.speaking;
  @override
  Future<void> speak(String text, Coach coach) {
    spokenTexts.add(text);
    firstHandOffAt ??= DateTime.now();
    finished = false;
    final f = _inner.speak(text, coach);
    unawaited(_inner.whenDone().then((_) => finished = true));
    return f;
  }

  @override
  Future<void> speakStreaming(String text, Coach coach, {required bool done, required Object key}) {
    firstHandOffAt ??= DateTime.now();
    return _inner.speakStreaming(text, coach, done: done, key: key);
  }

  @override
  void warmUp() => _inner.warmUp();
  @override
  Future<bool> whenDone() => _inner.whenDone();
  @override
  Future<void> stop() => _inner.stop();
  @override
  Future<bool> pause() => _inner.pause();
  @override
  String get speakingNow => _inner.speakingNow;
  @override
  Future<void> resume() => _inner.resume();
}

/// Recognition stand-in: one utterance per listening session, heard at once (the simulator has no microphone).
class _ScriptedMic implements SpeechService {
  _ScriptedMic(List<String> utterances, {this.deny = false}) : _queue = [...utterances];
  final List<String> _queue;
  final bool deny;
  int starts = 0, cancels = 0;
  bool active = false;
  String _words = '';
  DateTime? endOfTurnAt;

  @override
  bool get available => true;
  @override
  bool get permissionDenied => deny;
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
    if (deny) return SpeechStart.denied;
    starts++;
    active = true;
    _words = _queue.isEmpty ? '' : _queue.removeAt(0);
    if (_words.isNotEmpty) onWords(_words);
    return SpeechStart.started;
  }

  @override
  Future<String> stop() async {
    endOfTurnAt ??= DateTime.now();
    active = false;
    final w = _words;
    _words = '';
    return w;
  }

  @override
  Future<void> cancel() async {
    cancels++;
    active = false;
    _words = '';
  }
}

class _RefusingAI implements AIService {
  _RefusingAI(this.error);
  final CoachUnavailableException error;
  int requests = 0;
  @override
  String get providerLabel => 'refusing (local)';
  @override
  Stream<String> streamReply(
      {required List<ChatMessage> history, required SubscriptionTier tier, UserProfile? profile, Coach? coach}) {
    requests++;
    return Stream.error(error);
  }
}

/// A streamed reply from a local stand-in: the first token after [firstToken] (a typical backend first-token time),
/// then a word every 40 ms.
class _StreamingAI implements AIService {
  static const firstToken = Duration(milliseconds: 400);
  DateTime? firstRequestAt;
  @override
  String get providerLabel => 'streaming (local)';
  @override
  Stream<String> streamReply(
      {required List<ChatMessage> history,
      required SubscriptionTier tier,
      UserProfile? profile,
      Coach? coach}) async* {
    firstRequestAt ??= DateTime.now();
    const reply = 'Try a cozy coffee place you both can walk to. It keeps things relaxed and easy to extend. '
        'If it goes well, suggest a short walk afterwards. Ask what she likes to do on weekends.';
    await Future<void>.delayed(firstToken);
    for (final word in reply.split(' ')) {
      yield '$word ';
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }
}

Future<void> _settle(WidgetTester t, Duration d) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await t.pump();
  }
}

Future<void> _until(WidgetTester t, bool Function() cond, String what, {Duration timeout = const Duration(seconds: 30)}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) throw TestFailure('Timed out after ${timeout.inSeconds}s waiting for: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await t.pump();
  }
}

void _log(String message) {
  // ignore: avoid_print
  print('[release-e2e] voice-first $message');
}
