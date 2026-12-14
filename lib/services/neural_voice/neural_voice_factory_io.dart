import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'bundled_voices.dart';
import 'neural_speech_audio_backend.dart';
import 'pcm_player.dart';
import 'sherpa_neural_synth.dart';

/// The neural voice for this device: iPhone and iPad only (Android keeps its system voices; the code is guarded, not
/// removed). The voices are inside the app, so it is ready from the first launch. Null when anything needed is missing,
/// so the app speaks with the Apple voice exactly as before.
Future<NeuralSpeechAudioBackend?> createNeuralBackend({required bool Function() keepSession}) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return null;
  try {
    unawaited(_removeOldDownloads());
    return NeuralSpeechAudioBackend(
        library: BundledVoices(BundledVoices.appAssetsRoot()), synth: SherpaNeuralSynth(), player: ChannelPcmPlayer(), keepSession: keepSession);
  } catch (_) {
    return null;
  }
}

/// Earlier builds downloaded the voices (about 70 to 80 MB each) into this folder; they are now inside the app, so the old
/// copies are deleted. Best effort, in the background.
Future<void> _removeOldDownloads() async {
  try {
    final old = Directory(p.join((await getApplicationSupportDirectory()).path, 'neural_voices'));
    if (old.existsSync()) await old.delete(recursive: true);
  } catch (_) {}
}
