import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:datewise_ai/services/neural_voice/neural_synth.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_library.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/neural_voice/pcm_player.dart';

class FakeLibrary extends ChangeNotifier implements NeuralVoiceLibrary {
  final installed = <String>{};

  @override
  bool isInstalled(NeuralVoice voice) => installed.contains(voice.id);

  @override
  NeuralVoicePaths? pathsOf(NeuralVoice voice) =>
      installed.contains(voice.id) ? NeuralVoicePaths(model: '/m/${voice.id}.onnx', tokens: '/m/tokens.txt') : null;

  @override
  NeuralVoiceState stateOf(String id) => NeuralVoiceState(installed.contains(id) ? NeuralInstallPhase.ready : NeuralInstallPhase.none);

  @override
  Future<bool> install(NeuralVoice voice) async => installed.add(voice.id);

  @override
  void cancel(String id) {}

  @override
  Future<void> remove(NeuralVoice voice) async => installed.remove(voice.id);
}

class FakeSynth implements NeuralSynth {
  final calls = <({String voice, String text, List<List<int>>? phonemes})>[];
  Duration delay = Duration.zero;
  bool fail = false;
  bool loads = true;
  bool empty = false;
  bool unloadOnSynth = false;
  Duration loadDelay = Duration.zero;
  int loadCalls = 0;
  int unloads = 0;
  final loaded = <String>{};

  @override
  Future<bool> load(NeuralVoice voice, NeuralVoicePaths paths) async {
    loadCalls++;
    if (loadDelay > Duration.zero) await Future<void>.delayed(loadDelay);
    if (loads) loaded.add(voice.id);
    return loads;
  }

  @override
  bool isLoaded(String voiceId) => loaded.contains(voiceId);

  @override
  Future<NeuralAudio?> synthesize(NeuralVoice voice, {required String text, List<List<int>>? phonemes}) async {
    calls.add((voice: voice.id, text: text, phonemes: phonemes));
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (unloadOnSynth) {
      loaded.clear();
      return null;
    }
    if (fail) return null;
    if (empty) return NeuralAudio(Float32List(0), 22050);
    final samples = Float32List.fromList([for (var i = 0; i < 22050; i++) 0.3 * math.sin(i * 0.05)]);
    return NeuralAudio(samples, 22050);
  }

  @override
  Future<void> unloadAll() async {
    unloads++;
    loaded.clear();
  }

  @override
  Future<void> dispose() async {}
}

class FakePlayer implements PcmPlayer {
  final played = <({int samples, int rate, bool keepSession})>[];
  int stops = 0;
  int yields = 0;
  bool throwOnPlay = false;
  Completer<bool>? _current;

  /// Ends the sentence that is playing.
  void finish({bool completed = true}) => _current?.complete(completed);

  @override
  Future<PcmPlayback> play(Float32List samples, int sampleRate, {required bool keepSession}) async {
    if (throwOnPlay) throw PlatformException(code: 'play');
    played.add((samples: samples.length, rate: sampleRate, keepSession: keepSession));
    final c = _current = Completer<bool>();
    return PcmPlayback(latency: 0.02, finished: c.future);
  }

  @override
  Future<void> yieldSession() async => yields++;

  @override
  Future<void> stop() async {
    stops++;
    final c = _current;
    if (c != null && !c.isCompleted) c.complete(false);
  }
}

