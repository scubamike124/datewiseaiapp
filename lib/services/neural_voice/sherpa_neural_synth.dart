import 'dart:async';
import 'dart:isolate';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'neural_synth.dart';
import 'neural_voice_library.dart';
import 'neural_voices.dart';

/// sherpa-onnx (Apache-2.0) running Supertonic 3 on the CPU, in one long-lived background isolate so the model stays
/// loaded between sentences and the UI thread is never blocked. The four coach voices share the one model (about
/// 260 MB in memory, measured on a host); [unloadAll] frees it (memory pressure).
class SherpaNeuralSynth implements NeuralSynth {
  SherpaNeuralSynth({this.threads = 2, this.libraryPath});

  final int threads;

  /// Folder holding the sherpa-onnx shared library when it is not on the loader path (host tests only; iOS links it).
  final String? libraryPath;

  Isolate? _isolate;
  SendPort? _port;
  final _replies = <int, Completer<Object?>>{};
  final _loading = <String, Future<bool>>{};
  bool _loaded = false;
  int _next = 0;
  Future<void>? _starting;

  Future<void> _start() => _starting ??= () async {
        final receive = ReceivePort();
        _isolate = await Isolate.spawn(_worker, [receive.sendPort, libraryPath, threads]);
        final ready = Completer<SendPort>();
        receive.listen((m) {
          if (m is SendPort) {
            ready.complete(m);
          } else if (m is List && m.isNotEmpty) {
            _replies.remove(m[0] as int)?.complete(m.length > 1 ? m[1] : null);
          }
        });
        _port = await ready.future;
      }();

  Future<Object?> _ask(List<Object?> message) async {
    await _start();
    final id = _next++;
    final c = _replies[id] = Completer<Object?>();
    _port!.send([id, ...message]);
    return c.future;
  }

  @override
  bool isLoaded(String voiceId) => _loaded; // one model speaks every voice

  @override
  Future<bool> load(NeuralVoice voice, NeuralVoicePaths paths) {
    if (isLoaded(voice.id)) return Future.value(true);
    // warmUp() and the first sentence ask at the same time: they share one load instead of loading twice.
    return _loading['model'] ??= () async {
      try {
        final ok = await _ask(['load', ...paths.all]) == true;
        if (ok) _loaded = true;
        return ok;
      } catch (_) {
        return false;
      } finally {
        _loading.remove('model');
      }
    }();
  }

  @override
  Future<NeuralAudio?> synthesize(NeuralVoice voice, {required String text}) async {
    try {
      final r = await _ask(['synth', text, voice.lang, voice.speed, voice.speakerId]);
      if (r is! List || r.length != 2) return null;
      final samples = (r[0] as TransferableTypedData).materialize().asFloat32List();
      return NeuralAudio(samples, r[1] as int);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> unloadAll() async {
    _loaded = false;
    if (_port == null) return;
    try {
      await _ask(['unload']);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _port = null;
    _starting = null;
    _loaded = false;
    _loading.clear();
    for (final c in _replies.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _replies.clear();
  }

  // -- the worker isolate -------------------------------------------------------------------------------------------

  static void _worker(List<Object?> init) {
    final main = init[0] as SendPort;
    final threads = init[2] as int;
    sherpa.initBindings(init[1] as String?);
    sherpa.OfflineTts? model;
    final inbox = ReceivePort();
    main.send(inbox.sendPort);
    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0] as int;
      try {
        switch (msg[1]) {
          case 'load':
            if (model != null) {
              main.send([id, true]); // already resident: never load it twice
              return;
            }
            model = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
              model: sherpa.OfflineTtsModelConfig(
                supertonic: sherpa.OfflineTtsSupertonicModelConfig(
                  durationPredictor: msg[2] as String,
                  textEncoder: msg[3] as String,
                  vectorEstimator: msg[4] as String,
                  vocoder: msg[5] as String,
                  ttsJson: msg[6] as String,
                  unicodeIndexer: msg[7] as String,
                  voiceStyle: msg[8] as String,
                ),
                numThreads: threads,
              ),
              maxNumSentences: 1,
            ));
            main.send([id, true]);
          case 'unload':
            model?.free();
            model = null;
            main.send([id, true]);
          case 'synth':
            final tts = model;
            if (tts == null) {
              main.send([id, null]);
              return;
            }
            final audio = tts.generateWithConfig(
              text: msg[2] as String,
              config: sherpa.OfflineTtsGenerationConfig(
                speed: (msg[4] as num).toDouble(),
                sid: msg[5] as int,
                numSteps: NeuralPack.steps,
                extra: {'lang': msg[3] as String},
              ),
            );
            // No samples: nothing speakable (reported as empty audio, not as a failure).
            main.send([id, [TransferableTypedData.fromList([audio.samples]), audio.sampleRate]]);
        }
      } catch (_) {
        main.send([id, null]);
      }
    });
  }
}
