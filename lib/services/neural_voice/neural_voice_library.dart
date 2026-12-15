import 'package:flutter/foundation.dart';

import 'neural_voices.dart';

/// The files the voice model needs (one model for all four voices).
@immutable
class NeuralVoicePaths {
  const NeuralVoicePaths({
    required this.durationPredictor,
    required this.textEncoder,
    required this.vectorEstimator,
    required this.vocoder,
    required this.ttsJson,
    required this.unicodeIndexer,
    required this.voiceStyle,
  });

  /// Every file inside [dir], named as in [NeuralPack].
  factory NeuralVoicePaths.inFolder(String dir) => NeuralVoicePaths(
        durationPredictor: '$dir/${NeuralPack.durationPredictor}',
        textEncoder: '$dir/${NeuralPack.textEncoder}',
        vectorEstimator: '$dir/${NeuralPack.vectorEstimator}',
        vocoder: '$dir/${NeuralPack.vocoder}',
        ttsJson: '$dir/${NeuralPack.ttsJson}',
        unicodeIndexer: '$dir/${NeuralPack.unicodeIndexer}',
        voiceStyle: '$dir/${NeuralPack.voiceStyle}',
      );

  final String durationPredictor;
  final String textEncoder;
  final String vectorEstimator;
  final String vocoder;
  final String ttsJson;
  final String unicodeIndexer;
  final String voiceStyle;

  List<String> get all => [durationPredictor, textEncoder, vectorEstimator, vocoder, ttsJson, unicodeIndexer, voiceStyle];
}

/// What the neural voice needs from the place that holds the voice model: whether a voice is on the device and where.
/// [BundledVoices] is the real one (files inside the app); tests use a fake.
abstract class NeuralVoiceLibrary {
  bool isInstalled(NeuralVoice voice);
  NeuralVoicePaths? pathsOf(NeuralVoice voice);
}
