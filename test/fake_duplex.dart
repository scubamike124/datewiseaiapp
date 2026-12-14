// The duplex (AI LIVE) listener as a fake: plays the native side of datewise/continuous_dictation. Shared by the
// duplex resilience tests.
import 'package:datewise_ai/services/speech_service.dart';

class DuplexFake implements SpeechService, DuplexSpeech {
  int starts = 0;
  int stops = 0;
  int cancels = 0;
  SpeechStart startResult = SpeechStart.started;
  final events = <String>[];
  void Function(bool)? _turnStart;
  void Function(String, int, bool)? _final;
  void Function(String)? _words;
  void Function()? _unsupported;

  @override
  bool get duplexActive => true;
  @override
  bool get available => true;
  @override
  bool get permissionDenied => false;
  @override
  bool get canOpenSettings => false;
  @override
  Future<void> openSettings() async {}
  @override
  Future<bool> ensureReady() async => true;
  @override
  Future<void> recheckPermission() async {}

  @override
  void listenDuplex({
    required void Function(bool interruptedReply) onTurnStart,
    required void Function(String text, int turn, bool interruptedReply) onFinal,
    void Function(bool active)? onEchoCancellation,
  }) {
    _turnStart = onTurnStart;
    _final = onFinal;
  }

  @override
  Future<SpeechStart> start({
    required String localeId,
    List<String> fallbackLocales = const [],
    required void Function(String words) onWords,
    void Function()? onUnsupported,
    void Function(String words)? onEnded,
  }) async {
    starts++;
    _words = onWords;
    _unsupported = onUnsupported;
    return startResult;
  }

  @override
  Future<String> stop() async {
    stops++;
    return '';
  }

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<void> replyStarted(int turn) async => events.add('started $turn');
  @override
  Future<void> replyFinished(int turn) async => events.add('finished $turn');
  @override
  Future<void> replyFailed(int turn) async => events.add('failed $turn');

  /// The native capture is lost (a call, a route change): the screen's start callback reports it.
  void lose() => _unsupported?.call();
  void partial(String words) => _words?.call(words);
  void turnStart({bool interrupted = false}) => _turnStart?.call(interrupted);
  void say(String text, int turn, {bool interrupted = false}) => _final?.call(text, turn, interrupted);
}
