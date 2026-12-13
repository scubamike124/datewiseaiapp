// Kokoro to device-voice fallback: any Kokoro failure (401/403/429/5xx, timeout, cap reached) is spoken by the device's
// own voice for that same reply, with no banner; Kokoro that works stays Kokoro. Also the device voice chosen per coach
// and per reply language. Fake flutter_tts channel, fake clip player, mock HTTP; no device or server.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:datewise_ai/avatar/kokoro_audio_backend.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/voice_service.dart';

class _Player implements KokoroClipPlayer {
  final _playing = StreamController<bool>.broadcast();
  int plays = 0;
  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Future<void> load(Uri audioUrl) async {}
  @override
  Future<void> play() async => plays++;
  @override
  Future<void> stop() async {}
}

final _base = Uri.parse('https://speech.example.test');
final _ok = jsonEncode({
  'timeline': {
    'fps': 10,
    'sentences': [
      {'text': 'Hi.', 'start_s': 0.0, 'duration_s': 0.5, 'mouth': [0.0, 0.8]},
    ],
  },
  'audio_url': '/clips/a.wav',
});

const _en = 'Let us take it one step at a time, and see how you feel.';
const _es = 'Vamos paso a paso, con calma, y vemos cómo te sientes hoy.';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<MethodCall> calls;
  Iterable<MethodCall> of(String m) => calls.where((c) => c.method == m);

  setUp(() {
    calls = [];
    DeviceVoiceService.useAudioPath = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'speak') {
        Timer(const Duration(milliseconds: 5), () {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
              'flutter_tts', const StandardMethodCodec().encodeMethodCall(const MethodCall('speak.onComplete')), (_) {});
        });
      }
      return 1;
    });
  });

  tearDown(() {
    DeviceVoiceService.useAudioPath = false;
    DeviceVoiceService.kokoroStartTimeout = const Duration(seconds: 10);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  final voices = [
    {'name': 'Ava', 'locale': 'en-US', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.en-US.Ava'},
    {'name': 'Evan', 'locale': 'en-US', 'gender': 'male', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.en-US.Evan'},
    {'name': 'Paulina', 'locale': 'es-MX', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.es-MX.Paulina'},
    {'name': 'Jorge', 'locale': 'es-ES', 'gender': 'male', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.es-ES.Jorge'},
  ];

  DeviceVoiceService service(http.Client client, _Player player) => DeviceVoiceService.forTesting(
      FlutterTts(), voices, audio: KokoroSpeechAudioBackend(baseUrl: _base, player: player, client: client));

  for (final c in [
    (401, '{"error":"unauthorized"}'),
    (403, '{"error":"sandbox_subscription_required"}'),
    (429, '{"error":"speech_limit"}'),
    (429, '{"error":"warm_limit"}'),
    (500, '{}'),
    (503, '{"error":"speech_unavailable"}'),
  ]) {
    test('Kokoro ${c.$1} ${c.$2}: the device voice speaks the same reply, no banner', () async {
      final player = _Player();
      final s = service(MockClient((_) async => http.Response(c.$2, c.$1)), player);
      addTearDown(s.dispose);
      await s.speak(_en, Coaches.ava);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(of('speak').map((m) => m.arguments), [_en]);
      expect(s.kokoroFailures.value, 0, reason: 'no banner');
      expect(s.voiceUnavailable.value, isFalse);
      expect(player.plays, 0);
    });
  }

  test('Kokoro times out: the device voice speaks the same reply, no banner', () async {
    DeviceVoiceService.kokoroStartTimeout = const Duration(milliseconds: 50);
    final never = Completer<http.Response>();
    final player = _Player();
    final s = service(MockClient((_) => never.future), player);
    addTearDown(s.dispose);
    await s.speak(_en, Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(of('speak').map((m) => m.arguments), [_en]);
    expect(s.kokoroFailures.value, 0);
    never.complete(http.Response('{}', 500));
  });

  test('Kokoro ok: Kokoro plays and the device voice stays silent', () async {
    final player = _Player();
    final s = service(MockClient((_) async => http.Response(_ok, 200)), player);
    addTearDown(s.dispose);
    await s.speak(_en, Coaches.ava);
    expect(player.plays, 1);
    expect(of('speak'), isEmpty);
    expect(s.nativeFallbackSpeaks, 0);
  });

  test('the cap is final for the session: no further Kokoro requests after speech_limit', () async {
    var requests = 0;
    final s = service(MockClient((_) async {
      requests++;
      return http.Response('{"error":"speech_limit"}', 429);
    }), _Player());
    addTearDown(s.dispose);
    await s.speak(_en, Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await s.speak(_en, Coaches.ethan);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(requests, 1);
    expect(of('speak'), hasLength(2));
  });

  // Per coach and per reply language, after a Kokoro failure.
  for (final coach in Coaches.all) {
    for (final reply in [(_en, 'en-', 'en'), (_es, 'es-', 'es')]) {
      test('${coach.id} speaking ${reply.$3} after a Kokoro failure: native voice of that language and the coach pitch/rate', () async {
        final s = service(MockClient((_) async => http.Response('{}', 503)), _Player());
        addTearDown(s.dispose);
        await s.speak(reply.$1, coach);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(of('speak').map((m) => m.arguments), [reply.$1]);
        final chosen = of('setVoice').last.arguments as Map;
        expect(chosen['locale'].toString().startsWith(reply.$2), isTrue, reason: 'voice $chosen');
        final profile = CoachVoiceProfile.of(coach);
        expect(of('setPitch').last.arguments, profile.pitch);
        expect(of('setSpeechRate').last.arguments, profile.rate);
      });
    }
  }

  test('the four coaches have distinct pitch and rate', () {
    final pairs = {for (final c in Coaches.all) '${CoachVoiceProfile.of(c).pitch}/${CoachVoiceProfile.of(c).rate}'};
    expect(pairs, hasLength(4));
  });
}
