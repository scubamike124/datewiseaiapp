import 'package:flutter/foundation.dart';

/// Internal test timing only. No text, transaction, URL or account data.
class VoiceTiming {
  VoiceTiming._();

  static const enabled = bool.fromEnvironment('DW_REQUIRE_KOKORO');
  static final _clock = Stopwatch();
  static final _stages = <String, int>{};

  static String get report {
    if (!enabled || _stages.isEmpty) return '';
    final engine = switch ((
      _stages.containsKey('kokoro_media_clock_advanced'),
      _stages.containsKey('system_voice_signalled_start'),
    )) {
      (true, true) => 'Kokoro + system fallback',
      (true, false) => 'Kokoro',
      (false, true) => 'System voice',
      _ => 'Playback unconfirmed',
    };
    final release = _stages['speech_released'] ?? _stages['speech_auto_end'];
    final playback = _stages['kokoro_media_clock_advanced'] ?? _stages['system_voice_signalled_start'];
    final send = _stages['ai_http_requested'];
    final reply = _stages['ai_reply_ready'];
    final renderRequest = _stages['kokoro_requested'];
    final renderReply = _stages['kokoro_rendered'];
    final clipLoaded = _stages['kokoro_clip_loaded'];
    final lines = [
      'voice_engine: $engine',
      'kokoro_requests: ${_counts['kokoro_requested'] ?? 0}',
      if (send != null && reply != null) 'ai_response: ${reply - send} ms',
      if (renderRequest != null && renderReply != null) 'kokoro_http_round_trip: ${renderReply - renderRequest} ms',
      if (renderReply != null && clipLoaded != null) 'clip_load: ${clipLoaded - renderReply} ms',
      if (release != null && playback != null && playback >= release)
        'release_to_playback_signal: ${playback - release} ms',
      for (final stage in _stages.entries) '${stage.key}: ${stage.value} ms',
    ];
    return lines.join('\n');
  }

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
