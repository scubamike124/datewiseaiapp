import 'dart:typed_data';

import 'neural_voice_library.dart';
import 'neural_voices.dart';

/// Speech rendered by a neural voice: mono float samples in -1..1.
class NeuralAudio {
  const NeuralAudio(this.samples, this.sampleRate);
  final Float32List samples;
  final int sampleRate;

  double get seconds => sampleRate == 0 ? 0 : samples.length / sampleRate;
}

/// Turns one sentence into speech on the device. The real one is [SherpaNeuralSynth] (sherpa-onnx in a background
/// isolate); tests use a fake.
abstract class NeuralSynth {
  /// Loads [voice]'s model (a second or two the first time). Returns false when it cannot be loaded.
  Future<bool> load(NeuralVoice voice, NeuralVoicePaths paths);

  bool isLoaded(String voiceId);

  /// Frees every loaded model (memory pressure, or the voice is switched off).
  Future<void> unloadAll();

  /// Renders [text] (English: words, read through the lexicon) or, for Spanish, the pre-phonemized [phonemes]
  /// (one list of code points per sentence). Null when synthesis failed; audio with no samples means there was nothing
  /// to say (emoji only, words the lexicon lacks), which is not a failure.
  Future<NeuralAudio?> synthesize(NeuralVoice voice, {required String text, List<List<int>>? phonemes});

  Future<void> dispose();
}
