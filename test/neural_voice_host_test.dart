// Host run of the real thing: the four bundled voices through the app's own loading and synthesis code (SherpaNeuralSynth in
// a background isolate, BundledVoices over the same assets/voices layout the iOS app carries, the English lexicon, the
// Spanish phonemizer). Skipped unless the voices were fetched and the sherpa-onnx library is given, so CI does not need them:
//
//   python3 tool/voices/fetch_voices.py                       # fetches and SHA-256 checks assets/voices (once, about 200 MB)
//   NEURAL_VOICE_LIB=/path/to/sherpa_onnx_linux/linux/x64 NEURAL_VOICE_OUT=/folder/for/wavs \
//     flutter test test/neural_voice_host_test.dart
//
// It prints synthesis time per sentence and the real-time factor (render seconds per second of speech). It cannot say how the
// voices sound: listen to the WAVs.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/bundled_voices.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/neural_voice/pcm_player.dart';
import 'package:datewise_ai/services/neural_voice/sherpa_neural_synth.dart';
import 'package:datewise_ai/services/neural_voice/spanish_phonemizer.dart';
import 'package:datewise_ai/services/neural_voice/english_text.dart';

const _english = [
  'Hi, I am glad you reached out.',
  "Let's think about what you actually want from the first date.",
  "That sounds like a nervous start, and that's completely normal; most people feel the same way before meeting someone new.",
  'Try asking one open question about their weekend, then really listen to the answer.',
  'You have 3 options: wait a day, send a short message, or let it go.',
];
const _spanish = [
  'Hola, me alegra que me escribas.',
  'Pensemos en lo que realmente quieres de la primera cita.',
  'Suena como un comienzo nervioso, y es completamente normal; la mayoría de la gente se siente igual antes de conocer a alguien nuevo.',
  'Intenta hacerle una pregunta abierta sobre su fin de semana y escucha de verdad la respuesta.',
  'Tienes 3 opciones: esperar un día, enviar un mensaje corto o dejarlo pasar.',
];

void main() {
  final bundle = BundledVoices('assets/voices');
  final lib = Platform.environment['NEURAL_VOICE_LIB'];
  final out = Platform.environment['NEURAL_VOICE_OUT'];
  final enabled = lib != null && NeuralVoices.all.every(bundle.isInstalled);

  test('the four bundled voices: loading and synthesis speed', () async {
    final synth = SherpaNeuralSynth(libraryPath: lib);
    addTearDown(synth.dispose);
    final report = StringBuffer();
    for (final v in NeuralVoices.all) {
      final paths = bundle.pathsOf(v);
      expect(paths, isNotNull, reason: '${v.name} is in assets/voices');
      final rssAfterUnpack = (ProcessInfo.maxRss / 1e6).round();
      final model = File(paths!.model).lengthSync();

      final load = Stopwatch()..start();
      expect(await synth.load(v, paths), isTrue);
      final loadMs = load.elapsedMilliseconds;

      var renderMs = 0.0, audioSeconds = 0.0;
      final sentences = v.language == CoachLanguage.en ? _english : _spanish;
      final lines = <String>[];
      for (var i = 0; i < sentences.length; i++) {
        final text = sentences[i];
        final spanish = v.language == CoachLanguage.es;
        final t = Stopwatch()..start();
        final audio = await synth.synthesize(v,
            text: spanish ? '' : EnglishText.prepare(text),
            phonemes: spanish ? SpanishPhonemizer.phonemize(text) : null);
        t.stop();
        expect(audio, isNotNull, reason: '${v.name}: $text');
        final peak = audio!.samples.fold<double>(0, (m, s) => s.abs() > m ? s.abs() : m);
        expect(peak, greaterThan(0.05), reason: 'not silent');
        final words = text.split(' ').length;
        lines.add('    ${t.elapsedMilliseconds.toString().padLeft(4)} ms for ${audio.seconds.toStringAsFixed(2)} s'
            ' (RTF ${(t.elapsedMilliseconds / 1000 / audio.seconds).toStringAsFixed(2)}, ${(words / audio.seconds * 60).round()} wpm): $text');
        if (i > 0) {
          renderMs += t.elapsedMilliseconds;
          audioSeconds += audio.seconds;
        }
        if (out != null) {
          Directory(out).createSync(recursive: true);
          File('$out/${v.id}-${v.name}-$i.wav').writeAsBytesSync(wavBytes(audio.samples, audio.sampleRate));
        }
      }
      report
        ..writeln('${v.name} (${v.id}, ${v.license}): model in the app ${(model / 1e6).toStringAsFixed(1)} MB (process peak RSS so far $rssAfterUnpack MB), load $loadMs ms, warm RTF '
            '${(renderMs / 1000 / audioSeconds).toStringAsFixed(3)}')
        ..writeAll(lines, '\n')
        ..writeln();
    }
    // ignore: avoid_print
    print(report);
  }, skip: enabled ? false : 'run tool/voices/fetch_voices.py and set NEURAL_VOICE_LIB to run against the real voices', timeout: const Timeout(Duration(minutes: 10)));

  test('the backend end to end with the real synthesizer and a fake player', () async {
    final v = NeuralVoices.esMale;
    final synth = SherpaNeuralSynth(libraryPath: lib);
    addTearDown(synth.dispose);
    final played = <int>[];
    final backend = NeuralSpeechAudioBackend(
        library: bundle, synth: synth, player: _CountingPlayer(played), keepSession: () => false);
    final events = <Object>[];
    backend.events.listen(events.add);
    await backend.speak(text: 'Hola, ¿cómo estás?', voice: v.id, language: 'es-MX', rate: 0.45, pitch: 1);
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(played, hasLength(1));
    expect(events.map((e) => e.runtimeType.toString()), containsAllInOrder(['SpeechAudioLevels', 'SpeechAudioSynthesized', 'SpeechAudioStarted', 'SpeechAudioDone']));
    expect(jsonEncode(backend.lastRealTimeFactor), isNotNull);
  }, skip: enabled ? false : 'needs the fetched voices');
}

class _CountingPlayer implements PcmPlayer {
  _CountingPlayer(this.played);
  final List<int> played;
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
