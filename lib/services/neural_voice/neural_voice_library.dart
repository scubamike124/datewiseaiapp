import 'package:flutter/foundation.dart';

import 'neural_voices.dart';

/// The files a loaded voice needs.
@immutable
class NeuralVoicePaths {
  const NeuralVoicePaths({required this.model, required this.tokens, this.lexicon});
  final String model;
  final String tokens;
  final String? lexicon;
}

/// What the neural voice needs from the place that holds the voice models: whether a voice is on the device and where.
/// [BundledVoices] is the real one (files inside the app); tests use a fake.
abstract class NeuralVoiceLibrary {
  bool isInstalled(NeuralVoice voice);
  NeuralVoicePaths? pathsOf(NeuralVoice voice);
}
