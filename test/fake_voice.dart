import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:datewise_ai/avatar/lip_sync.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/reply_language.dart';
import 'package:datewise_ai/services/voice_service.dart';

/// A voice that "speaks" without audio on a clock the test controls: the
/// lip-sync driver is planned from the spoken text exactly as the device
/// voice does, so the chat screen's subtitle follows it. Counts every
/// `speak` call (a reply must be spoken once).
class ScriptedVoice implements VoiceService, LipSyncSource {
  ScriptedVoice() {
    lipSync = LipSyncDriver(clock: () => now);
  }

  /// The driver's clock; advance it to move the speech along.
  Duration now = Duration.zero;
  final spoken = <String>[];
  final _speaking = ValueNotifier<bool>(false);

  @override
  late final LipSyncDriver lipSync;

  @override
  bool get available => true;

  @override
  ValueListenable<bool> get speaking => _speaking;

  Completer<bool>? _done;

  /// Every [whenDone] call, so tests can see when the screen waited for the speech to end.
  int doneWaits = 0;

  @override
  Future<bool> whenDone() {
    doneWaits++;
    return _done?.future ?? Future<bool>.value(true);
  }

  void _end(bool spokenToTheEnd) {
    final done = _done;
    _done = null;
    if (done != null && !done.isCompleted) done.complete(spokenToTheEnd);
  }

  @override
  Future<void> speak(String text, Coach coach) async {
    _end(false); // replaced
    _done = Completer<bool>();
    spoken.add(text);
    final clean = text.replaceAll(RegExp(r'\*\*|__|[*_#>`]'), '').trim();
    lipSync.begin(clean, ReplyLanguage.detect(clean, fallback: coach.language));
    lipSync.started();
    _speaking.value = true;
  }

  /// Every [speakStreaming] call (text so far, done), in order.
  final streamed = <(String, bool)>[];
  int warmUps = 0;

  /// Streaming: the full reply is "spoken" once, when it is complete (so a reply is still counted once in [spoken]).
  @override
  Future<void> speakStreaming(String text, Coach coach, {required bool done, required Object key}) async {
    streamed.add((text, done));
    if (done) await speak(text, coach);
  }

  @override
  void warmUp() => warmUps++;

  /// The speech finished (spoken to the end).
  void finish() {
    lipSync.end();
    _speaking.value = false;
    _end(true);
  }

  /// What she is saying now; the whole last reply unless a test sets it.
  String? sayingNow;
  @override
  String get speakingNow => sayingNow ?? (spoken.isEmpty ? '' : spoken.last);

  /// Paused by a possible barge-in, and how often it went on / was paused.
  bool paused = false;
  int pauses = 0;
  int resumes = 0;

  @override
  Future<bool> pause() async {
    if (!_speaking.value) return false;
    paused = true;
    pauses++;
    _speaking.value = false;
    return true;
  }

  @override
  Future<void> resume() async {
    if (!paused) return;
    paused = false;
    resumes++;
    _speaking.value = true;
  }

  @override
  Future<void> stop() async {
    paused = false;
    lipSync.end();
    _speaking.value = false;
    _end(false);
  }
}
