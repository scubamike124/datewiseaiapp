import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Audio that has started playing.
class PcmPlayback {
  PcmPlayback({required this.latency, required this.finished});

  /// Seconds between now and the first sample being heard (larger on Bluetooth).
  final double latency;

  /// Completes true when the audio played to its end, false when it was stopped or cut off.
  final Future<bool> finished;
}

/// Plays one sentence of speech. The real one is the `dw_pcm_player` iOS plugin (AVAudioPlayer in the app's existing
/// audio session); tests use a fake.
abstract class PcmPlayer {
  /// Starts [samples] and returns once they are audible. Throws when playback cannot start.
  Future<PcmPlayback> play(Float32List samples, int sampleRate, {required bool keepSession});

  /// Stops at once (a barge-in flushes the coach's voice here).
  Future<void> stop();

  /// The Apple voice is about to speak: the player must not release the audio session under it later.
  Future<void> yieldSession();
}

/// 16-bit mono WAV bytes of [samples] (what AVAudioPlayer reads).
Uint8List wavBytes(Float32List samples, int sampleRate) {
  final data = ByteData(44 + samples.length * 2);
  void tag(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // mono
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    data.setInt16(44 + i * 2, v, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// The platform-channel player (ios/ of packages/dw_pcm_player). iOS only.
class ChannelPcmPlayer implements PcmPlayer {
  ChannelPcmPlayer([MethodChannel? channel]) : _channel = channel ?? const MethodChannel('datewise/pcm_player') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'ended') {
        final args = call.arguments as Map;
        _ends.remove(args['id'])?.complete(args['completed'] == true);
      }
    });
  }

  final MethodChannel _channel;
  final _ends = <Object?, Completer<bool>>{};
  int _next = 0;

  @override
  Future<PcmPlayback> play(Float32List samples, int sampleRate, {required bool keepSession}) async {
    final id = _next++;
    final ended = _ends[id] = Completer<bool>();
    try {
      final latency = await _channel.invokeMethod<double>(
          'play', {'id': id, 'wav': wavBytes(samples, sampleRate), 'keepSession': keepSession});
      return PcmPlayback(latency: latency ?? 0, finished: ended.future);
    } catch (_) {
      _ends.remove(id);
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    await _channel.invokeMethod<void>('stop');
    for (final c in _ends.values) {
      if (!c.isCompleted) c.complete(false);
    }
    _ends.clear();
  }

  @override
  Future<void> yieldSession() async {
    try {
      await _channel.invokeMethod<void>('yieldSession');
    } catch (_) {}
  }

  /// Tells iOS not to put the voice packs into iCloud / device backups (they are re-downloadable).
  Future<void> excludeFromBackup(String path) async {
    try {
      await _channel.invokeMethod<void>('excludeFromBackup', {'path': path});
    } catch (_) {}
  }
}

/// True on cellular or a personal hotspot (iOS "expensive" network path); false on Wi-Fi; null when unknown. The
/// download card warns before a 67 MB download on a metered connection.
Future<bool?> networkIsExpensive([MethodChannel? channel]) async {
  try {
    return await (channel ?? const MethodChannel('datewise/pcm_player')).invokeMethod<bool>('networkIsExpensive');
  } catch (_) {
    return null;
  }
}
