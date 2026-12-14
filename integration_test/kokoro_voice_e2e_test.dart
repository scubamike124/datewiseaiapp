// Kokoro voice end-to-end test on an iOS simulator: the coaches speak with Kokoro (Ava: af_heart, the voice the owner
// approved), never with the Apple voice, in a hands-free conversation, for the allowance and limit notices, and when
// the speech service cannot be reached (then the reply is shown, "audio unavailable" is shown and said from a bundled
// clip, and the conversation goes on).
//
// Runs under `flutter test integration_test/kokoro_voice_e2e_test.dart -d <simulator>` with a local Kokoro renderer
// (backend/kokoro/server.mjs on the runner, loopback only, a synthetic local test token; the same engine, model and
// voice files as the Railway service): .github/workflows/ios-sim-release-e2e.yml. $0: no Railway, no AI tokens (the
// coach backend is a local stand-in), no Apple account. Playback is the app's own (video_player / AVPlayer).
//
// Evidence (E2E_OUT_DIR): kokoro-voice-summary.json, and kokoro-clips/*.wav, the exact audio the app received and
// played for each rendered sentence, with kokoro-clips/requests.json (text, voice, lang, speed per clip).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:datewise_ai/app.dart';
import 'package:datewise_ai/avatar/bundled_voice_clips.dart';
import 'package:datewise_ai/avatar/kokoro_audio_backend.dart';
import 'package:datewise_ai/avatar/kokoro_video_clip.dart';
import 'package:datewise_ai/avatar/lip_sync.dart';
import 'package:datewise_ai/l10n/l10n.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/tier.dart';
import 'package:datewise_ai/models/user_profile.dart';
import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/ai_service.dart';
import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/coach_kokoro_voices.dart';
import 'package:datewise_ai/services/coach_limit_messages.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/storage_service.dart';
import 'package:datewise_ai/services/store_service.dart';
import 'package:datewise_ai/services/voice_service.dart';
import 'package:datewise_ai/state/app_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _outDir = String.fromEnvironment('E2E_OUT_DIR');
const _kokoroUrl = String.fromEnvironment('E2E_KOKORO_URL', defaultValue: 'http://127.0.0.1:8788');
const _kokoroToken = String.fromEnvironment('E2E_KOKORO_TOKEN');
final _en = lookupAppLocalizations(const Locale('en'));
final _summary = <String, Object?>{'started': DateTime.now().toIso8601String(), 'scenarios': <String, Object?>{}};
Map<String, Object?> get _scenarios => _summary['scenarios']! as Map<String, Object?>;

late _NoAppleTts _tts;
late _CapturingClient _client;
late KokoroSpeechAudioBackend _backend;
late DeviceVoiceService _device;
late _RecordingVoice _voice;
List<Map<String, String>> _voices = const [];

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  setUpAll(() async {
    _tts = _NoAppleTts();
    await _tts.awaitSpeakCompletion(false);
    final raw = await _tts.getVoices;
    _voices = <Map<String, String>>[
      if (raw is List)
        for (final v in raw)
          if (v is Map) {for (final e in v.entries) '${e.key}': '${e.value}'},
    ];
    EntitlementToken.update(_kokoroToken);
    _client = _CapturingClient();
    // As DeviceVoiceService.create() builds it on iOS with a Kokoro URL, but over the local renderer (http on loopback).
    _backend = KokoroSpeechAudioBackend(baseUrl: Uri.parse(_kokoroUrl), player: VideoPlayerClipPlayer(), client: _client);
    _device = DeviceVoiceService.forTesting(_tts, _voices, audio: _backend);
    _voice = _RecordingVoice(_device);
    _summary['kokoroUrl'] = _kokoroUrl;
    _summary['defaultKokoroSpeechUrl'] = DeviceVoiceService.kokoroSpeechUrl;
    _summary['voiceMap'] = {
      for (final e in CoachKokoroVoices.byCoach.entries)
        e.key: {'voice': e.value.voice, 'speed': e.value.speed, 'approved': e.value.approved},
    };
  });

  tearDownAll(() {
    _summary['finished'] = DateTime.now().toIso8601String();
    _summary['appleTtsSpeakCalls'] = _tts.spoken;
    _summary['playedSources'] = _backend.playedSources;
    _summary['requests'] = _client.requests;
    _write('kokoro-voice-summary.json', const JsonEncoder.withIndent('  ').convert(_summary));
    _write('kokoro-clips/requests.json', const JsonEncoder.withIndent('  ').convert(_client.requests));
    _log('KOKORO SUMMARY ${jsonEncode(_summary)}');
  });

  _scenario('the local Kokoro renderer is up (same engine and files as the Railway service)', (t, r) async {
    expect(_kokoroToken.length, greaterThanOrEqualTo(32), reason: 'pass --dart-define=E2E_KOKORO_TOKEN');
    final health = await http.get(Uri.parse('$_kokoroUrl/health')).timeout(const Duration(seconds: 10));
    r['health'] = health.body;
    expect(health.statusCode, 200);
    expect(DeviceVoiceService.kokoroSpeechUrl, isEmpty,
        reason: 'no Kokoro server is contacted by a build with no defines (Apple voices only)');
  });

  _scenario('Ava, hands-free: a streamed reply is spoken by Kokoro af_heart at speed 1.0; Apple TTS never speaks',
      (t, r) async {
    final speech = _ScriptedMic(['Where should we go for a first date', '']);
    await _launch(t, speech, _StreamingAI());
    _voice.reset();
    final before = _client.requests.length;
    final sourcesBefore = _backend.playedSources.length;
    DateTime? firstSound;
    void onSpeaking() {
      if (_device.speaking.value) firstSound ??= DateTime.now();
    }

    _device.speaking.addListener(onSpeaking);
    try {
      await t.tap(find.byKey(const ValueKey('voice-mode')));
      await _until(t, () => speech.endOfTurnAt != null, 'end of turn', timeout: const Duration(seconds: 10));
      await _until(t, () => firstSound != null, 'first spoken word (Kokoro clip playing)', timeout: const Duration(seconds: 60));
      r['endOfTurnToFirstAudioMs'] = firstSound!.difference(speech.endOfTurnAt!).inMilliseconds;
      await _until(t, () => speech.starts == 2, 'microphone re-opened after the coach finished',
          timeout: const Duration(seconds: 120));
      expect(_device.speaking.value, isFalse, reason: 'never listening while she speaks');
    } finally {
      _device.speaking.removeListener(onSpeaking);
    }
    final mine = _client.requests.sublist(before);
    r['requests'] = mine;
    r['playedSources'] = _backend.playedSources.sublist(sourcesBefore);
    expect(mine, isNotEmpty);
    for (final q in mine) {
      expect(q['voice'], 'af_heart');
      expect(q['speed'], 1.0);
      expect(q['lang'], 'en-us');
      expect(q['status'], 200);
    }
    expect(_backend.playedSources.sublist(sourcesBefore).where((s) => s == 'rendered').length, greaterThanOrEqualTo(4),
        reason: 'every sentence of the reply was played from Kokoro audio');
    expect(_tts.spoken, isEmpty, reason: 'Apple TTS never invoked');
    expect(_device.kokoroFailures.value, 0);
  });

  _scenario('Ava: the allowance notice (with its reset time) is Kokoro: a bundled af_heart clip plus a render', (t, r) async {
    final speech = _ScriptedMic(['What should I text her tonight']);
    final ai = _RefusingAI(const CoachUnavailableException('http',
        statusCode: 429, code: CoachLimitCode.serviceBudgetExhausted, retryAfter: 3 * 3600));
    final app = await _launch(t, speech, ai);
    _voice.reset();
    final before = _client.requests.length;
    final sourcesBefore = _backend.playedSources.length;
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await _until(t, () => _voice.spokenTexts.isNotEmpty, 'the notice handed to the voice', timeout: const Duration(seconds: 20));
    final reply = app.state.activeThread!.messages.last;
    final expected =
        replyFailureNotice(_en, status: MessageStatus.failed, code: reply.failedCode, retryAt: reply.failedRetryAt);
    expect(_voice.spokenTexts, [expected]);
    expect(await _voice.whenDone().timeout(const Duration(seconds: 60)), isTrue);
    final sources = _backend.playedSources.sublist(sourcesBefore);
    r['text'] = expected;
    r['playedSources'] = sources;
    r['requests'] = _client.requests.sublist(before);
    expect(sources.first, 'bundled', reason: '"Today\'s coaching allowance is used up." is bundled');
    expect(sources, contains('rendered'), reason: 'the reset time is rendered by Kokoro');
    for (final q in _client.requests.sublist(before)) {
      expect(q['voice'], 'af_heart');
    }
    expect(_tts.spoken, isEmpty, reason: 'Apple TTS never invoked');
  });

  for (final id in ['ava', 'ethan', 'sofia', 'diego']) {
    _scenario('$id: the daily-limit notice plays from bundled clips in the voice map\'s voice; Apple TTS never speaks',
        (t, r) async {
      final coach = Coaches.byId(id);
      final l = lookupAppLocalizations(Locale(coach.language.name));
      final before = _client.requests.length;
      final sourcesBefore = _backend.playedSources.length;
      final speaking = _device.speak(l.coachLimitDaily, coach);
      final done = _device.whenDone();
      await speaking;
      expect(await done.timeout(const Duration(seconds: 40)), isTrue);
      final sources = _backend.playedSources.sublist(sourcesBefore);
      r['voice'] = CoachKokoroVoices.byCoach[id]!.voice;
      r['approved'] = CoachKokoroVoices.byCoach[id]!.approved;
      r['playedSources'] = sources;
      expect(sources, ['bundled', 'bundled']);
      expect(_client.requests.length, before, reason: 'no request: nothing to render, nothing charged');
      expect(_tts.spoken, isEmpty, reason: 'Apple TTS never invoked');
    });
  }

  _scenario('speech service unreachable: the reply is shown, "audio unavailable" is shown and said by Ava (bundled), '
      'no Apple TTS, and the hands-free conversation goes on', (t, r) async {
    final deadClient = _CapturingClient();
    final deadBackend =
        KokoroSpeechAudioBackend(baseUrl: Uri.parse('http://127.0.0.1:9'), player: VideoPlayerClipPlayer(), client: deadClient);
    // The DeviceVoiceService itself, as lib/main.dart provides it: the chat wires its "audio unavailable" notice.
    final dead = DeviceVoiceService.forTesting(_tts, _voices, audio: deadBackend);
    final speech = _ScriptedMic(['Where should we go for a first date', '']);
    await _launch(t, speech, _StreamingAI(), voice: dead);
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await _until(t, () => dead.kokoroFailures.value > 0, 'Kokoro failure reported', timeout: const Duration(seconds: 60));
    await _until(t, () => find.text(_en.coachPlaybackUnavailable).evaluate().isNotEmpty, '"audio unavailable" shown',
        timeout: const Duration(seconds: 10));
    await _until(t, () => speech.starts == 2, 'microphone re-opened (hands-free goes on)', timeout: const Duration(seconds: 90));
    r['kokoroFailures'] = dead.kokoroFailures.value;
    r['unavailableNoticesSpoken'] = dead.unavailableNoticesSpoken;
    r['playedSources'] = deadBackend.playedSources;
    expect(find.textContaining('cozy coffee place'), findsWidgets, reason: 'the reply is shown as text');
    expect(dead.voiceUnavailable.value, isTrue);
    expect(dead.unavailableNoticesSpoken, 1);
    expect(deadBackend.playedSources, ['bundled', 'bundled'], reason: 'the two sentences of the notice, in af_heart');
    expect(BundledVoiceClips.unavailableNotice('af_heart'), hasLength(2));
    expect(_tts.spoken, isEmpty, reason: 'Apple TTS never invoked');
    await dead.stop();
  });
}

// ---------------------------------------------------------------------------

void _write(String name, String content) {
  for (final dir in [if (_outDir.isNotEmpty) _outDir, '${Directory.systemTemp.path}/release-e2e']) {
    try {
      final f = File('$dir/$name');
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(content);
    } catch (_) {}
  }
}

void _writeBytes(String name, List<int> bytes) {
  for (final dir in [if (_outDir.isNotEmpty) _outDir, '${Directory.systemTemp.path}/release-e2e']) {
    try {
      final f = File('$dir/$name');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(bytes);
    } catch (_) {}
  }
}

/// flutter_tts with speak() recorded and never passed to AVSpeechSynthesizer: any call is a test failure.
class _NoAppleTts extends FlutterTts {
  final spoken = <String>[];
  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    spoken.add(text);
    return 1;
  }
}

/// The app's HTTP client to the renderer, recording each request and saving the exact WAV of each rendered sentence.
class _CapturingClient extends http.BaseClient {
  final _inner = http.Client();
  final requests = <Map<String, Object?>>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (request is! http.Request || !request.url.path.endsWith('/v1/speech')) return response;
    final bytes = await response.stream.toBytes();
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final entry = <String, Object?>{...body, 'status': response.statusCode};
    if (response.statusCode == 200) {
      try {
        final url = (jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>)['audio_url'] as String;
        final wav = await _inner.get(request.url.resolve(url));
        final name = 'kokoro-clips/${requests.length.toString().padLeft(2, '0')}.wav';
        _writeBytes(name, wav.bodyBytes);
        entry['wav'] = name;
        entry['wavBytes'] = wav.bodyBytes.length;
      } catch (e) {
        entry['wavError'] = '$e';
      }
    }
    requests.add(entry);
    return http.StreamedResponse(Stream.value(bytes), response.statusCode,
        headers: response.headers, request: request, reasonPhrase: response.reasonPhrase);
  }
}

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

Future<void> _launchApp(WidgetTester t, SpeechService speech, AIService ai, VoiceService voice, _Holder out) async {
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
  out.state = state;
  await t.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<StoreService>.value(value: store),
      ChangeNotifierProvider<AppState>.value(value: state),
      Provider<VoiceService>.value(value: voice),
      Provider<SpeechService>.value(value: speech),
    ],
    child: const DateWiseApp(initialTab: AppTab.chat),
  ));
  await _until(t, () => find.byKey(const ValueKey('voice-mode')).evaluate().isNotEmpty, 'chat');
  await _settle(t, const Duration(milliseconds: 500));
  // The store may have replaced the token while starting: the local renderer needs the local test token.
  EntitlementToken.update(_kokoroToken);
}

class _Holder {
  late AppState state;
}

Future<_Holder> _launch(WidgetTester t, SpeechService speech, AIService ai, {VoiceService? voice}) async {
  final h = _Holder();
  await _launchApp(t, speech, ai, voice ?? _voice, h);
  return h;
}

/// The device voice (Kokoro backend), with what the screen asks it to say recorded.
class _RecordingVoice implements VoiceService, LipSyncSource {
  _RecordingVoice(this._inner);
  final DeviceVoiceService _inner;
  final spokenTexts = <String>[];

  void reset() => spokenTexts.clear();

  @override
  LipSyncDriver get lipSync => _inner.lipSync;
  @override
  bool get available => true;
  @override
  ValueListenable<bool> get speaking => _inner.speaking;
  @override
  Future<void> speak(String text, Coach coach) {
    spokenTexts.add(text);
    return _inner.speak(text, coach);
  }

  @override
  Future<void> speakStreaming(String text, Coach coach, {required bool done, required Object key}) =>
      _inner.speakStreaming(text, coach, done: done, key: key);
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
  _ScriptedMic(List<String> utterances) : _queue = [...utterances];
  final List<String> _queue;
  int starts = 0, cancels = 0;
  bool active = false;
  String _words = '';
  DateTime? endOfTurnAt;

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
  @override
  String get providerLabel => 'refusing (local)';
  @override
  Stream<String> streamReply(
      {required List<ChatMessage> history, required SubscriptionTier tier, UserProfile? profile, Coach? coach}) {
    return Stream.error(error);
  }
}

/// A streamed reply from a local stand-in: the first token after 400 ms, then a word every 40 ms.
class _StreamingAI implements AIService {
  @override
  String get providerLabel => 'streaming (local)';
  @override
  Stream<String> streamReply(
      {required List<ChatMessage> history, required SubscriptionTier tier, UserProfile? profile, Coach? coach}) async* {
    const reply = 'Try a cozy coffee place you both can walk to. It keeps things relaxed and easy to extend. '
        'If it goes well, suggest a short walk afterwards. Ask what she likes to do on weekends.';
    await Future<void>.delayed(const Duration(milliseconds: 400));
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
  print('[release-e2e] kokoro $message');
}
