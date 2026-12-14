import 'dart:async';
import 'dart:isolate';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'neural_synth.dart';
import 'neural_voice_library.dart';
import 'neural_voices.dart';

/// sherpa-onnx (Apache-2.0) running the Piper voices on the CPU, in one long-lived background isolate so the model
/// stays loaded between sentences and the UI thread is never blocked. One model is resident at a time (about 100 MB);
/// loading another replaces it, and [unloadAll] frees it (memory pressure).
class SherpaNeuralSynth implements NeuralSynth {
  SherpaNeuralSynth({this.threads = 2, this.libraryPath});

  final int threads;

  /// Folder holding the sherpa-onnx shared library when it is not on the loader path (host tests only; iOS links it).
  final String? libraryPath;

  Isolate? _isolate;
  SendPort? _port;
  final _replies = <int, Completer<Object?>>{};
  final _loading = <String, Future<bool>>{};
  String? _loaded;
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
  bool isLoaded(String voiceId) => _loaded == voiceId;

  @override
  Future<bool> load(NeuralVoice voice, NeuralVoicePaths paths) {
    if (isLoaded(voice.id)) return Future.value(true);
    // warmUp() and the first sentence ask at the same time: they share one load instead of loading twice.
    return _loading[voice.id] ??= () async {
      try {
        final ok = await _ask(['load', voice.id, paths.model, paths.tokens, paths.lexicon ?? '']) == true;
        if (ok) _loaded = voice.id;
        return ok;
      } catch (_) {
        return false;
      } finally {
        _loading.remove(voice.id);
      }
    }();
  }

  @override
  Future<NeuralAudio?> synthesize(NeuralVoice voice, {required String text, List<List<int>>? phonemes}) async {
    try {
      final r = await _ask(['synth', voice.id, text, phonemes, voice.speed, voice.speakerId]);
      if (r is! List || r.length != 2) return null;
      final samples = (r[0] as TransferableTypedData).materialize().asFloat32List();
      return NeuralAudio(samples, r[1] as int);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> unloadAll() async {
    _loaded = null;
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
    _loaded = null;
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
    String? loadedId;
    sherpa.OfflineTts? model;
    final inbox = ReceivePort();
    main.send(inbox.sendPort);
    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0] as int;
      try {
        switch (msg[1]) {
          case 'load':
            final voiceId = msg[2] as String;
            if (loadedId == voiceId && model != null) {
              main.send([id, true]); // already resident: never load it twice
              return;
            }
            model?.free();
            model = null;
            loadedId = null;
            model = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
              model: sherpa.OfflineTtsModelConfig(
                vits: sherpa.OfflineTtsVitsModelConfig(model: msg[3] as String, tokens: msg[4] as String, lexicon: msg[5] as String),
                numThreads: threads,
              ),
              maxNumSentences: 1,
            ));
            loadedId = voiceId;
            main.send([id, true]);
          case 'unload':
            model?.free();
            model = null;
            loadedId = null;
            main.send([id, true]);
          case 'synth':
            final tts = model;
            if (tts == null || loadedId != msg[2]) {
              main.send([id, null]);
              return;
            }
            final phonemes = msg[4] as List?;
            final audio = tts.generateWithConfig(
              text: phonemes == null ? msg[3] as String : '',
              config: sherpa.OfflineTtsGenerationConfig(
                speed: (msg[5] as num).toDouble(),
                sid: msg[6] as int,
                silenceScale: 0.1,
                phonemeCodepoints: phonemes == null ? null : [for (final s in phonemes) (s as List).cast<int>()],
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
