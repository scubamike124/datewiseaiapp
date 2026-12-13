// The Kokoro speech path through DeviceVoiceService: the voice name sent per coach, the start timeout, the https check,
// dispose, and the speed mapping. A fake flutter_tts channel and a fake clip player; no device or server.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:datewise_ai/avatar/kokoro_audio_backend.dart';
import 'package:datewise_ai/avatar/speech_audio.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/voice_service.dart';

class _FakePlayer implements KokoroClipPlayer {
  final _playing = StreamController<bool>.broadcast();
  int plays = 0;
  int stops = 0;

  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Future<void> load(Uri audioUrl) async {}
  @override
  Future<void> play() async => plays++;
  @override
  Future<void> stop() async => stops++;
  void emit(bool v) => _playing.add(v);
}

final _base = Uri.parse('https://speech.example.test');
final _timeline = {
  'fps': 10,
  'sentences': [
    {'text': 'Hi.', 'start_s': 0.0, 'duration_s': 0.5, 'mouth': [0.0, 0.8]},
  ],
};

/// Records each request body and answers with a valid reply after [delay].
http.Client _renderer(List<Map<String, dynamic>> bodies, {Duration delay = Duration.zero}) => MockClient((request) async {
      bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      await Future<void>.delayed(delay);
      return http.Response(jsonEncode({'timeline': _timeline, 'audio_url': '/clips/a.wav'}), 200,
          headers: {'content-type': 'application/json'});
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<String> calls;

  setUp(() {
    calls = [];
    DeviceVoiceService.useAudioPath = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return 1;
    });
  });

  tearDown(() {
    DeviceVoiceService.useAudioPath = false;
    DeviceVoiceService.kokoroStartTimeout = const Duration(seconds: 10);
    DeviceVoiceService.unavailableNoticeTimeout = const Duration(seconds: 12);
    DeviceVoiceService.kokoroRetryDelay = const Duration(seconds: 30);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  final deviceVoices = [
    {'name': 'Ava', 'locale': 'en-US', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.en-US.Ava'},
    {'name': 'Paulina', 'locale': 'es-MX', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.es-MX.Paulina'},
  ];

  test('the Kokoro request carries the coach Kokoro voice, chosen through DeviceVoiceService', () async {
    final bodies = <Map<String, dynamic>>[];
    final player = _FakePlayer();
    final backend = KokoroSpeechAudioBackend(baseUrl: _base, player: player, client: _renderer(bodies));
    final s = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);

    const en = 'Hi, I am glad you asked.';
    const es = 'Hola, me alegra mucho que me hayas escrito hoy.';
    await s.speak(en, Coaches.ava);
    expect(bodies.last['voice'], 'af_heart', reason: 'the voice the owner approved for Ava');
    expect(bodies.last['speed'], 1.0, reason: 'the approved sample\'s speed');
    expect(bodies.last['lang'], 'en-us');
    await s.speak(en, Coaches.ethan);
    expect(bodies.last['voice'], 'am_michael');
    await s.speak(es, Coaches.sofia);
    expect(bodies.last['voice'], 'ef_dora');
    expect(bodies.last['lang'], 'es');
    await s.speak(es, Coaches.diego);
    expect(bodies.last['voice'], 'em_alex');
    // Ava keeps her voice preset in Spanish. The renderer changes phonemizers.
    await s.speak(es, Coaches.ava);
    expect(bodies.last['voice'], 'af_heart');
    expect(bodies.last['lang'], 'es');
    expect(calls.where((c) => c == 'speak'), isEmpty, reason: 'the Kokoro path is used, not flutter_tts');
    await s.stop();
  });

  test('the Kokoro request carries the coach\'s fixed speed from the voice map', () async {
    final bodies = <Map<String, dynamic>>[];
    final backend = KokoroSpeechAudioBackend(baseUrl: _base, player: _FakePlayer(), client: _renderer(bodies));
    final s = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    await s.speak('Hi, I am glad you asked.', Coaches.ethan);
    expect(bodies.last['speed'], closeTo(KokoroSpeechAudioBackend.speedOf('am_michael', CoachVoiceProfile.ethan.rate), 1e-9));
    expect(bodies.last['speed'], 1.0, reason: 'Ethan am_michael at 1.0');
    await s.stop();
  });

  test('a render slower than the old 3 s timeout that still plays does not fall back to flutter_tts', () async {
    expect(DeviceVoiceService.kokoroStartTimeout, greaterThan(DeviceVoiceService.audioStartTimeout));
    final bodies = <Map<String, dynamic>>[];
    final player = _FakePlayer();
    final backend = KokoroSpeechAudioBackend(
        baseUrl: _base, player: player, client: _renderer(bodies, delay: const Duration(milliseconds: 3500)));
    final s = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    await s.speak('Hi, I am glad you asked.', Coaches.ava);
    expect(calls.where((c) => c == 'speak'), isEmpty, reason: 'the slow render must not start the flutter_tts fallback');
    expect(player.plays, 1, reason: 'the clip plays after the slow render');
    player.emit(true);
    await Future<void>.delayed(Duration.zero);
    expect(s.speaking.value, isTrue);
    await s.stop();
  });

  test('a render that never answers: no Apple voice; the reply is shown and "voice unavailable" is said once', () async {
    DeviceVoiceService.kokoroStartTimeout = const Duration(milliseconds: 100);
    DeviceVoiceService.unavailableNoticeTimeout = const Duration(milliseconds: 50);
    final never = Completer<http.Response>();
    final client = MockClient((_) => never.future);
    final player = _FakePlayer();
    final backend = KokoroSpeechAudioBackend(baseUrl: _base, player: player, client: client);
    final s = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    unawaited(s.speak('Hi, I am glad you asked.', Coaches.ava));
    final done = s.whenDone();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(calls.where((c) => c == 'speak'), isEmpty, reason: 'never the Apple voice in place of Kokoro');
    expect(s.kokoroFailures.value, 1, reason: 'the chat shows "audio unavailable"');
    expect(s.voiceUnavailable.value, isTrue);
    expect(s.unavailableNoticesSpoken, 1);
    expect(player.plays, greaterThanOrEqualTo(1), reason: 'the bundled af_heart notice clip');
    expect(await done, isTrue, reason: 'the reply ends normally: a hands-free conversation goes on');
    await s.stop();
    // Completes the hung request so no pending work is left behind.
    never.complete(http.Response('{}', 500));
    await Future<void>.delayed(Duration.zero);
  });

  test('a Kokoro outage never uses Apple; the next reply tries Kokoro again', () async {
    DeviceVoiceService.unavailableNoticeTimeout = const Duration(milliseconds: 50);
    var requests = 0;
    final player = _FakePlayer();
    final backend = KokoroSpeechAudioBackend(
      baseUrl: _base,
      player: player,
      client: MockClient((_) async {
        requests++;
        if (requests == 1) return http.Response('{}', 503);
        return http.Response(jsonEncode({'timeline': _timeline, 'audio_url': '/clips/a.wav'}), 200);
      }),
    );
    final service = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    addTearDown(service.dispose);

    await service.speak('Hi, I am glad you asked.', Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(calls.where((c) => c == 'speak'), isEmpty);
    expect(service.kokoroFailures.value, 1);
    final noticePlays = player.plays;

    await service.speak('Here is one thing you can try.', Coaches.ava);
    expect(requests, 2, reason: 'the next reply asks Kokoro again');
    expect(player.plays, noticePlays + 1, reason: 'Kokoro is available again');
    expect(calls.where((c) => c == 'speak'), isEmpty);
    await service.stop();
  });

  test('the trial server\'s 429 speech_limit is reported as the voice trial limit, not "audio unavailable"; no Apple voice', () async {
    DeviceVoiceService.unavailableNoticeTimeout = const Duration(milliseconds: 50);
    var status = 429;
    var body = '{"error":"speech_limit"}';
    final player = _FakePlayer();
    final backend = KokoroSpeechAudioBackend(baseUrl: _base, player: player, client: MockClient((_) async => http.Response(body, status)));
    final service = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    addTearDown(service.dispose);

    await service.speak('Hi, I am glad you asked.', Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(calls.where((c) => c == 'speak'), isEmpty, reason: 'never the Apple voice');
    expect(service.kokoroFailures.value, 1);
    expect(service.lastFailureWasTrialLimit, isTrue);
    expect(player.plays, 0, reason: 'the "audio is unavailable" clip would say the wrong thing');

    // A busy answer (warm_limit) or an outage is still plain "audio unavailable".
    status = 429;
    body = '{"error":"warm_limit"}';
    await service.speak('Here is one thing you can try.', Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(service.kokoroFailures.value, 2);
    expect(service.lastFailureWasTrialLimit, isFalse);
  });

  test('the trial-limit flag is cleared by stop() and once Kokoro speaks again', () async {
    DeviceVoiceService.unavailableNoticeTimeout = const Duration(milliseconds: 50);
    var limited = true;
    final player = _FakePlayer();
    final backend = KokoroSpeechAudioBackend(
      baseUrl: _base,
      player: player,
      client: MockClient((_) async => limited
          ? http.Response('{"error":"speech_limit"}', 429)
          : http.Response(jsonEncode({'timeline': _timeline, 'audio_url': '/clips/a.wav'}), 200)),
    );
    final service = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    addTearDown(service.dispose);
    await service.speak('Hi, I am glad you asked.', Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(service.lastFailureWasTrialLimit, isTrue);
    await service.stop();
    limited = false;
    await service.speak('Here is one thing you can try.', Coaches.ava);
    player.emit(true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(service.lastFailureWasTrialLimit, isFalse, reason: 'Kokoro spoke again');
    await service.stop();
  });

  test('dispose stops the Kokoro backend: the player stops and its event stream closes', () async {
    final player = _FakePlayer();
    final backend = KokoroSpeechAudioBackend(baseUrl: _base, player: player, client: _renderer([]));
    final s = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    var closed = false;
    backend.events.listen(null, onDone: () => closed = true);
    await s.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(player.stops, greaterThanOrEqualTo(1));
    expect(closed, isTrue, reason: 'DeviceVoiceService.dispose must call KokoroSpeechAudioBackend.dispose');
  });

  group('DW_KOKORO_SPEECH_URL', () {
    test('a valid https URL selects the Kokoro backend', () {
      expect(DeviceVoiceService.audioBackendFor('https://speech.example.test'), isA<KokoroSpeechAudioBackend>());
    });

    test('a non-https, malformed or empty URL falls back to the native channel, it does not disable voice', () {
      for (final raw in ['http://speech.example.test', 'not a url', 'https://', 'ftp://speech.example.test', '']) {
        expect(DeviceVoiceService.audioBackendFor(raw), isA<ChannelSpeechAudioBackend>(), reason: raw);
      }
      expect(DeviceVoiceService.kokoroBaseUrl('http://speech.example.test'), isNull);
    });
  });

  group('speed mapping', () {
    test('rate 0.5 is the Kokoro speed 0.95 (the assumed pace)', () {
      expect(KokoroSpeechAudioBackend.speedFor(0.5), closeTo(0.95, 1e-9));
    });

    test('every coach rate maps to 0.83-0.87 and a faster coach rate gives a higher speed', () {
      final coaches = [Coaches.ava, Coaches.ethan, Coaches.sofia, Coaches.diego];
      final rates = [for (final c in coaches) CoachVoiceProfile.of(c).rate];
      for (final r in rates) {
        expect(r, inInclusiveRange(0.44, 0.455), reason: 'coach rate');
        expect(KokoroSpeechAudioBackend.speedFor(r), inInclusiveRange(0.83, 0.87));
      }
      expect(KokoroSpeechAudioBackend.speedFor(0.44), lessThan(KokoroSpeechAudioBackend.speedFor(0.455)));
    });
  });
}
