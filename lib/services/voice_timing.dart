import 'package:flutter/foundation.dart';

/// Internal test timing only. No text, transaction, URL or account data.
class VoiceTiming {
  VoiceTiming._();

  static const enabled = bool.fromEnvironment('DW_REQUIRE_KOKORO');
  static final _clock = Stopwatch();
  static final _stages = <String, int>{};

  static String get report => enabled
      ? _stages.entries.map((stage) => "${stage.key}: ${stage.value} ms").join("\n")
      : '';
  static int _turn = 0;
  static final _counts = <String, int>{};

  static void stop() => _clock.stop();

  static void markOccurrence(String stage) {
    if (!enabled || !_clock.isRunning) return;
    final count = (_counts[stage] ?? 0) + 1;
    _counts[stage] = count;
    mark(count == 1 ? stage : '${stage}_$count');
  }

  static void start() {
    if (!enabled) return;
    _turn++;
    _stages.clear();
    _counts.clear();
    _clock
      ..reset()
      ..start();
  }

  static void mark(String stage) {
    if (!enabled || !_clock.isRunning || _stages.containsKey(stage)) return;
    final elapsed = _clock.elapsedMilliseconds;
    _stages[stage] = elapsed;
    debugPrint('DateWise voice turn=$_turn stage=$stage elapsed_ms=$elapsed');
  }
}
