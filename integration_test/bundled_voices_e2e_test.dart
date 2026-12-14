// Fresh-install test of the natural coach voices on an iOS simulator: the app is installed on a clean simulator (no earlier
// app data, so no cached or downloaded voices), nothing is fetched, and every coach's own voice, in both languages, loads from the
// files bundled inside the .app and produces audio. Any Dart network request fails the test.
//
// Runs under `flutter test integration_test/bundled_voices_e2e_test.dart -d <simulator>` after
// `python3 tool/voices/fetch_voices.py` (.github/workflows/ios-sim-release-e2e.yml, job "bundled-voices").
// What a simulator cannot prove (sound quality, latency on the phone's CPU, echo cancellation with the microphone) is
// listed in docs/voice/NEURAL_VOICE.md.

import 'dart:io';

import 'package:datewise_ai/avatar/speech_audio.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/bundled_voices.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/neural_voice/pcm_player.dart';
import 'package:datewise_ai/services/neural_voice/sherpa_neural_synth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

class _NoNetwork extends HttpOverrides {
  int attempts = 0;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw StateError('the natural voice path must not use the network');
  }
}

class _CountingPlayer implements PcmPlayer {
  final played = <int>[];
  @override
  Future<PcmPlayback> play(samples, int sampleRate, {required bool keepSession}) async {
    played.add(samples.length);
    return PcmPlayback(latency: 0, finished: Future.value(true));
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> yieldSession() async {}
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('fresh install: all four voices come from the app bundle, offline, with no download', (tester) async {
    final noNetwork = _NoNetwork();
    HttpOverrides.global = noNetwork;
    addTearDown(() => HttpOverrides.global = null);

    // A clean install: nothing was ever downloaded.
    final support = await getApplicationSupportDirectory();
    expect(Directory('${support.path}/neural_voices').existsSync(), isFalse, reason: 'no cached voices on a fresh install');

    final root = BundledVoices.appAssetsRoot();
    final library = BundledVoices(root);
    expect(root, contains('.app/'), reason: 'the voices are read from inside the installed app');
    for (final v in NeuralVoices.all) {
      final paths = library.pathsOf(v);
      expect(paths, isNotNull, reason: '${v.id} ${v.name} is bundled in the app');
      expect(File(paths!.vectorEstimator).lengthSync(), greaterThan(10 << 20), reason: '${v.name} model size');
    }

    final player = _CountingPlayer();
    final synth = SherpaNeuralSynth();
    addTearDown(synth.dispose);
    final backend = NeuralSpeechAudioBackend(library: library, synth: synth, player: player, keepSession: () => false);
    addTearDown(backend.dispose);
    final events = <SpeechAudioEvent>[];
    backend.events.listen(events.add);

    final text = {CoachLanguage.en: 'Hi, I am glad you reached out. Tell me about your week.', CoachLanguage.es: 'Hola, me alegra que me escribas. Cuéntame de tu semana.'};
    final sizes = <String, int>{};
    for (final coach in Coaches.all) {
      for (final language in CoachLanguage.values) {
        final voice = NeuralVoices.forCoach(coach, language);
        expect(backend.canSpeak(coach, language), isTrue, reason: '${coach.id} in ${language.name}: neural voice ready without any download');
        final before = player.played.length;
        await backend.speak(
            text: text[language]!, voice: NeuralSpeechAudioBackend.voiceIdFor(coach, language), language: language.locale, rate: 0.45, pitch: 1);
        final deadline = DateTime.now().add(const Duration(seconds: 90));
        while (player.played.length == before && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        expect(player.played.length, before + 1, reason: '${coach.id}/${language.name}: audio was produced');
        expect(player.played.last, greaterThan(22050), reason: '${coach.id}/${language.name}: more than a second of audio');
        expect(backend.isWarm(voice.id), isTrue, reason: '${voice.name} is loaded from the bundle');
        sizes['${coach.id}/${language.name}'] = player.played.last;
      }
    }
    expect(events.whereType<SpeechAudioError>(), isEmpty, reason: 'no neural error, so no fallback to the Apple voice');
    expect(noNetwork.attempts, 0, reason: 'nothing in the voice path touched the network');
    // ignore: avoid_print
    print('[bundled-voices-e2e] samples per sentence: $sizes');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
