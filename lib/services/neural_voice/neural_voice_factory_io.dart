import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'neural_speech_audio_backend.dart';
import 'neural_voice_store.dart';
import 'pcm_player.dart';
import 'sherpa_neural_synth.dart';

/// The neural voice for this device: iPhone and iPad only (Android keeps its system voices; the code is guarded, not
/// removed). Null when anything needed is missing, so the app speaks with the Apple voice exactly as before.
Future<NeuralSpeechAudioBackend?> createNeuralBackend({required bool Function() keepSession}) async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return null;
  try {
    final base = await getApplicationSupportDirectory();
    final root = Directory(p.join(base.path, 'neural_voices'));
    await root.create(recursive: true);
    final player = ChannelPcmPlayer();
    await player.excludeFromBackup(root.path);
    final store = NeuralVoiceStore(root: root);
    await store.refresh();
    return NeuralSpeechAudioBackend(library: store, synth: SherpaNeuralSynth(), player: player, keepSession: keepSession);
  } catch (_) {
    return null;
  }
}
