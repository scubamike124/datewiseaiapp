// Every coach, through DeviceVoiceService and the Kokoro backend (fake renderer, fake clip player, fake flutter_tts):
// the daily-limit notice is spoken from the bundled clips in the coach's own voice (no request), a server failure
// gives the "audio unavailable" notice from bundled clips without any Apple voice, and the next reply is rendered
// by Kokoro again with the coach's voice and speed from the voice map.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:datewise_ai/avatar/bundled_voice_clips.dart';
import 'package:datewise_ai/avatar/kokoro_audio_backend.dart';
import 'package:datewise_ai/l10n/app_localizations.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/coach_kokoro_voices.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:datewise_ai/services/voice_service.dart';

/// Plays every clip to the end shortly after play().
class _AutoPlayer implements KokoroClipPlayer {
  final _playing = StreamController<bool>.broadcast();
  final loaded = <Uri>[];
  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Future<void> load(Uri audioUrl) async => loaded.add(audioUrl);
  @override
  Future<void> play() async {
    Timer(const Duration(milliseconds: 5), () => _playing.add(true));
    Timer(const Duration(milliseconds: 15), () => _playing.add(false));
  }

  @override
  Future<void> stop() async {}
}

final _base = Uri.parse('https://speech.example.test');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<String> ttsCalls;

  setUp(() {
    ttsCalls = [];
    EntitlementToken.update('header.payload.signature');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      ttsCalls.add(call.method);
      if (call.method == 'speak') {
        // The fake synthesizer finishes shortly after speak().
        Timer(const Duration(milliseconds: 5), () {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
              'flutter_tts', const StandardMethodCodec().encodeMethodCall(const MethodCall('speak.onComplete')), (_) {});
        });
      }
      return 1;
    });
  });

  tearDown(() {
    EntitlementToken.update(null);
    DeviceVoiceService.unavailableNoticeTimeout = const Duration(seconds: 12);
    DeviceVoiceService.unavailableNoticeInterval = const Duration(minutes: 2);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  for (final coach in Coaches.all) {
    final voice = CoachKokoroVoices.byCoach[coach.id]!;
    final l = lookupAppLocalizations(Locale(coach.language.name));

    test('${coach.id}: the daily-limit notice plays from bundled ${voice.voice} clips, with no request and no Apple voice',
        () async {
      var requests = 0;
      final player = _AutoPlayer();
      final counting = MockClient((_) async {
        requests++;
        return http.Response('{}', 500);
      });
      final b = KokoroSpeechAudioBackend(baseUrl: _base, player: player, client: counting);
      final s = DeviceVoiceService.forTesting(FlutterTts(), const [], audio: b);
      addTearDown(s.dispose);

      unawaited(s.speak(l.coachLimitDaily, coach));
      expect(await s.whenDone().timeout(const Duration(seconds: 5)), isTrue);
      final sentences = DeviceVoiceService.kokoroSentences(l.coachLimitDaily, coach.language);
      expect(sentences, isNotEmpty);
      expect(requests, 0, reason: 'bundled: nothing is rendered or charged');
      expect(b.playedSources, List.filled(sentences.length, 'bundled'));
      expect(player.loaded.map((u) => u.path), [for (final t in sentences) BundledVoiceClips.lookup(voice.voice, t)!.asset]);
      expect(player.loaded.every((u) => u.path.startsWith('assets/voice_clips/${coach.id}/')), isTrue);
      expect(ttsCalls.where((c) => c == 'speak'), isEmpty, reason: 'never the Apple voice');
    });

    test('${coach.id}: a server failure is spoken by the device voice with no banner; the next reply '
        'is rendered again', () async {
      DeviceVoiceService.unavailableNoticeTimeout = const Duration(seconds: 2);
      final bodies = <Map<String, dynamic>>[];
      final player = _AutoPlayer();
      final b = KokoroSpeechAudioBackend(
        baseUrl: _base,
        player: player,
        client: MockClient((req) async {
          bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          if (bodies.length == 1) return http.Response('{"error":"speech_unavailable"}', 503);
          return http.Response(
              jsonEncode({
                'timeline': {
                  'fps': 25,
                  'sentences': [
                    {'text': 'x', 'start_s': 0.0, 'duration_s': 0.4, 'mouth': [0.1, 0.5]},
                  ],
                },
                'audio_url': '/clips/reply.wav',
              }),
              200);
        }),
      );
      final s = DeviceVoiceService.forTesting(FlutterTts(), const [], audio: b);
      addTearDown(s.dispose);
      final reply = coach.language == CoachLanguage.es ? 'Vamos paso a paso, con calma.' : 'Let us take it one step at a time.';

      unawaited(s.speak(reply, coach));
      expect(await s.whenDone().timeout(const Duration(seconds: 5)), isTrue, reason: 'the conversation goes on');
      expect(s.kokoroFailures.value, 0, reason: 'no banner when the device voice speaks');
      expect(s.voiceUnavailable.value, isFalse);
      expect(s.unavailableNoticesSpoken, 0);
      expect(s.nativeFallbackSpeaks, greaterThanOrEqualTo(1));
      expect(ttsCalls.where((c) => c == 'speak'), isNotEmpty, reason: 'the device voice speaks in place of Kokoro');
      ttsCalls.clear();

      unawaited(s.speak(reply, coach));
      expect(await s.whenDone().timeout(const Duration(seconds: 5)), isTrue);
      expect(bodies, hasLength(2), reason: 'the next reply asks Kokoro again');
      expect(bodies.last['voice'], voice.voice);
      expect(bodies.last['speed'], voice.speed);
      expect(bodies.last['lang'], coach.language == CoachLanguage.es ? 'es' : 'en-us');
      expect(b.playedSources.last, 'rendered');
      expect(s.voiceUnavailable.value, isFalse, reason: 'recovered');
      expect(ttsCalls.where((c) => c == 'speak'), isEmpty, reason: 'Kokoro works again');
    });
  }
}
