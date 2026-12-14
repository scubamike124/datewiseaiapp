// Host run of the real thing: the four voice packs through the app's own unpacking, loading and synthesis code
// (SherpaNeuralSynth in a background isolate, the English lexicon, the Spanish phonemizer). Skipped unless the packs are on
// disk, so CI does not download 270 MB:
//
//   NEURAL_VOICE_DIR=/folder/with/the/four/tar.bz2  NEURAL_VOICE_LIB=/path/to/sherpa_onnx_linux/linux/x64 \
//   NEURAL_VOICE_OUT=/folder/for/wavs  flutter test test/neural_voice_host_test.dart
//
// It checks each pack against the SHA-256 pinned in the catalog, and prints synthesis time per sentence and the
// real-time factor (render seconds per second of speech). It cannot say how the voices sound: listen to the WAVs.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_store.dart';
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
  final dir = Platform.environment['NEURAL_VOICE_DIR'];
  final lib = Platform.environment['NEURAL_VOICE_LIB'];
  final out = Platform.environment['NEURAL_VOICE_OUT'];
  final enabled = dir != null && lib != null;

  test('the four voice packs: pinned checksums, unpacking, loading, synthesis speed', () async {
    final work = Directory.systemTemp.createTempSync('neural_host');
    addTearDown(() => work.deleteSync(recursive: true));
    final lexicon = File('$dir/lexicon-en-us.txt');
    final lex = NeuralVoices.englishLexicon;
    if (lexicon.existsSync()) {
      expect(sha256.convert(lexicon.readAsBytesSync()).toString(), lex.sha256, reason: 'lexicon pin');
      lexicon.copySync('${work.path}/${lex.fileName}');
      File('${work.path}/${lex.fileName}').writeAsStringSync(NeuralVoices.englishLexiconSupplement, mode: FileMode.append);
      File('${work.path}/${lex.fileName}.ok').writeAsStringSync('ok');
    }
    final synth = SherpaNeuralSynth(libraryPath: lib);
    addTearDown(synth.dispose);
    final report = StringBuffer();
    for (final v in NeuralVoices.all) {
      final pack = File('$dir/${v.name}.tar.bz2');
      expect(sha256.convert(pack.readAsBytesSync()).toString(), v.archiveSha256, reason: '${v.name} pin');
      expect(pack.lengthSync(), v.archiveBytes);
      final voiceDir = Directory('${work.path}/${v.id}')..createSync();
      final unpack = Stopwatch()..start();
      await NeuralVoiceStore.extractPack(pack.path, voiceDir.path, v.modelName);
      File('${voiceDir.path}/ready.json').writeAsStringSync('{}');
      final store = NeuralVoiceStore(root: work);
      final paths = store.pathsOf(v);
      expect(paths, isNotNull, reason: '${v.name} unpacked');
      final unpackMs = unpack.elapsedMilliseconds;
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
        ..writeln('${v.name} (${v.id}, ${v.license}): pack ${(v.archiveBytes / 1e6).toStringAsFixed(1)} MB, model on disk '
            '${(model / 1e6).toStringAsFixed(1)} MB, unpack $unpackMs ms (process peak RSS so far $rssAfterUnpack MB), load $loadMs ms, warm RTF '
            '${(renderMs / 1000 / audioSeconds).toStringAsFixed(3)}')
        ..writeAll(lines, '\n')
        ..writeln();
    }
    // ignore: avoid_print
    print(report);
  }, skip: enabled ? false : 'set NEURAL_VOICE_DIR and NEURAL_VOICE_LIB to run against the real voice packs', timeout: const Timeout(Duration(minutes: 10)));

  test('the backend end to end with the real synthesizer and a fake player', () async {
    final work = Directory.systemTemp.createTempSync('neural_host_backend');
    addTearDown(() => work.deleteSync(recursive: true));
    final v = NeuralVoices.esMale;
    final pack = File('$dir/${v.name}.tar.bz2');
    final voiceDir = Directory('${work.path}/${v.id}')..createSync();
    await NeuralVoiceStore.extractPack(pack.path, voiceDir.path, v.modelName);
    File('${voiceDir.path}/ready.json').writeAsStringSync('{}');
    final store = NeuralVoiceStore(root: work);
    final synth = SherpaNeuralSynth(libraryPath: lib);
    addTearDown(synth.dispose);
    final played = <int>[];
    final backend = NeuralSpeechAudioBackend(
        library: store, synth: synth, player: _CountingPlayer(played), keepSession: () => false);
    final events = <Object>[];
    backend.events.listen(events.add);
    await backend.speak(text: 'Hola, ¿cómo estás?', voice: v.id, language: 'es-MX', rate: 0.45, pitch: 1);
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(played, hasLength(1));
    expect(events.map((e) => e.runtimeType.toString()), containsAllInOrder(['SpeechAudioLevels', 'SpeechAudioSynthesized', 'SpeechAudioStarted', 'SpeechAudioDone']));
    expect(jsonEncode(backend.lastRealTimeFactor), isNotNull);
  }, skip: enabled ? false : 'needs the real voice packs');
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
