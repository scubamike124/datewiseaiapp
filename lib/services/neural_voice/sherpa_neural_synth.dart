import 'dart:async';
import 'dart:isolate';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'neural_synth.dart';
import 'neural_voice_library.dart';
import 'neural_voices.dart';

/// sherpa-onnx (Apache-2.0) running the Piper voices on the CPU, in one long-lived background isolate so the model
/// stays loaded between sentences and the UI thread is never blocked. At most [maxLoaded] models are kept in memory
/// (about 100 MB each); loading another drops the oldest.
class SherpaNeuralSynth implements NeuralSynth {
  SherpaNeuralSynth({this.threads = 2, this.maxLoaded = 2, this.libraryPath});

  final int threads;
  final int maxLoaded;

  /// Folder holding the sherpa-onnx shared library when it is not on the loader path (host tests only; iOS links it).
  final String? libraryPath;

  Isolate? _isolate;
  SendPort? _port;
  final _replies = <int, Completer<Object?>>{};
  final _loaded = <String>[];
  int _next = 0;
  Future<void>? _starting;

  Future<void> _start() => _starting ??= () async {
        final receive = ReceivePort();
        _isolate = await Isolate.spawn(_worker, [receive.sendPort, libraryPath, threads, maxLoaded]);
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
  bool isLoaded(String voiceId) => _loaded.contains(voiceId);

  @override
  Future<bool> load(NeuralVoice voice, NeuralVoicePaths paths) async {
    if (isLoaded(voice.id)) {
      _loaded
        ..remove(voice.id)
        ..add(voice.id);
      return true;
    }
    try {
      final ok = await _ask(['load', voice.id, paths.model, paths.tokens, paths.lexicon ?? '']) == true;
      if (ok) {
        _loaded.add(voice.id);
        while (_loaded.length > maxLoaded) {
          _loaded.removeAt(0);
        }
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<NeuralAudio?> synthesize(NeuralVoice voice, {required String text, List<List<int>>? phonemes}) async {
    try {
      final r = await _ask(['synth', voice.id, text, phonemes, voice.speed]);
      if (r is! List || r.length != 2) return null;
      final samples = (r[0] as TransferableTypedData).materialize().asFloat32List();
      return NeuralAudio(samples, r[1] as int);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _port = null;
    _starting = null;
    _loaded.clear();
    for (final c in _replies.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _replies.clear();
  }

  // -- the worker isolate -------------------------------------------------------------------------------------------

  static void _worker(List<Object?> init) {
    final main = init[0] as SendPort;
    final threads = init[2] as int;
    final maxLoaded = init[3] as int;
    sherpa.initBindings(init[1] as String?);
    final models = <String, sherpa.OfflineTts>{};
    final order = <String>[];
    final inbox = ReceivePort();
    main.send(inbox.sendPort);
    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0] as int;
      try {
        switch (msg[1]) {
          case 'load':
            final voiceId = msg[2] as String;
            final lexicon = msg[5] as String;
            final tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
              model: sherpa.OfflineTtsModelConfig(
                vits: sherpa.OfflineTtsVitsModelConfig(model: msg[3] as String, tokens: msg[4] as String, lexicon: lexicon),
                numThreads: threads,
              ),
              maxNumSentences: 1,
            ));
            models.remove(voiceId)?.free();
            models[voiceId] = tts;
            order
              ..remove(voiceId)
              ..add(voiceId);
            while (order.length > maxLoaded) {
              models.remove(order.removeAt(0))?.free();
            }
            main.send([id, true]);
          case 'synth':
            final tts = models[msg[2] as String];
            if (tts == null) {
              main.send([id, null]);
              return;
            }
            final phonemes = msg[4] as List?;
            final speed = (msg[5] as num).toDouble();
            final audio = tts.generateWithConfig(
              text: phonemes == null ? msg[3] as String : '',
              config: sherpa.OfflineTtsGenerationConfig(
                speed: speed,
                silenceScale: 0.1,
                phonemeCodepoints: phonemes == null ? null : [for (final s in phonemes) (s as List).cast<int>()],
              ),
            );
            if (audio.samples.isEmpty) {
              main.send([id, null]);
              return;
            }
            main.send([id, [TransferableTypedData.fromList([audio.samples]), audio.sampleRate]]);
        }
      } catch (_) {
        main.send([id, null]);
      }
    });
  }
}
