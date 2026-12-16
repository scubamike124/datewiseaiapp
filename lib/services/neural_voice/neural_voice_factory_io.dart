import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'bundled_voices.dart';
import 'neural_speech_audio_backend.dart';
import 'pcm_player.dart';
import 'sherpa_neural_synth.dart';

/// Android materializes verified bundled assets in private, backup-excluded storage.
Future<NeuralSpeechAudioBackend?> createNeuralBackend({required bool Function() keepSession}) async {
  final android = defaultTargetPlatform == TargetPlatform.android;
  if (!android && defaultTargetPlatform != TargetPlatform.iOS) return null;
  try {
    final root = android
        ? await const MethodChannel('datewise/pcm_player').invokeMethod<String>('voiceAssets')
        : BundledVoices.appAssetsRoot();
    if (root == null || root.isEmpty) return null;
    unawaited(_removeOldDownloads());
    return NeuralSpeechAudioBackend(
        library: BundledVoices(root), synth: SherpaNeuralSynth(), player: ChannelPcmPlayer(), keepSession: keepSession);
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
