import 'package:flutter/foundation.dart';

/// Internal test timing only. No text, transaction, URL or account data.
class VoiceTiming {
  VoiceTiming._();

  static const enabled = bool.fromEnvironment('DW_REQUIRE_KOKORO');
  static final _clock = Stopwatch();
  static final _stages = <String>{};
  static int _turn = 0;

  static void start() {
    if (!enabled) return;
    _turn++;
    _stages.clear();
    _clock
      ..reset()
      ..start();
  }

  static void mark(String stage) {
    if (!enabled || !_clock.isRunning || !_stages.add(stage)) return;
    debugPrint('DateWise voice turn=$_turn stage=$stage elapsed_ms=${_clock.elapsedMilliseconds}');
  }
}
