import 'package:flutter/foundation.dart';

import 'neural_voices.dart';

enum NeuralInstallPhase { none, downloading, installing, ready, failed }

/// Why an install failed, so the screen can say it in the person's language.
enum NeuralFailure { interrupted, checksum, space, server, invalid }

/// Where one voice is: not on the device, being fetched, being unpacked, ready, or failed (with the reason).
@immutable
class NeuralVoiceState {
  const NeuralVoiceState(this.phase, {this.progress = 0, this.error, this.failure});
  final NeuralInstallPhase phase;

  /// 0..1 while downloading.
  final double progress;
  final String? error;
  final NeuralFailure? failure;

  bool get busy => phase == NeuralInstallPhase.downloading || phase == NeuralInstallPhase.installing;
  bool get ready => phase == NeuralInstallPhase.ready;
}

/// The files a loaded voice needs.
@immutable
class NeuralVoicePaths {
  const NeuralVoicePaths({required this.model, required this.tokens, this.lexicon});
  final String model;
  final String tokens;
  final String? lexicon;
}

/// What the neural voice needs from the place that stores the voice packs: whether a voice is on the device and where,
/// and the one-time download. [NeuralVoiceStore] is the real one (files, HTTPS); tests use a fake.
abstract class NeuralVoiceLibrary implements Listenable {
  NeuralVoiceState stateOf(String id);
  bool isInstalled(NeuralVoice voice);
  NeuralVoicePaths? pathsOf(NeuralVoice voice);
  Future<bool> install(NeuralVoice voice);
  void cancel(String id);
  Future<void> remove(NeuralVoice voice);
}
