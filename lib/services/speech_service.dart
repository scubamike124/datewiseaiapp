import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/coach.dart';
import 'voice_diagnostics.dart';

/// How a recording start ended.
enum SpeechStart {
  /// Listening.
  started,

  /// No microphone or speech permission.
  denied,

  /// On-device recognition is not available for this language on this
  /// device (or the recognizer failed to start).
  unsupported,
}

/// Tap-to-record speech recognition using the platform recognizer.
abstract class SpeechService {
  /// False on web, in tests, or when the user denied microphone or speech
  /// permission: the chat then shows text input only.
  bool get available;

  /// True when voice is hidden because the user denied microphone or speech
  /// recognition permission (not because the device has no recognizer):
  /// the app then says so and offers [openSettings].
  bool get permissionDenied;

  /// Whether [openSettings] can open DateWise's page in the Settings app.
  bool get canOpenSettings;

  /// Opens DateWise's page in the Settings app (microphone and speech
  /// recognition switches), where a denial can be undone.
  Future<void> openSettings();

  /// Asks for permission the first time and reports whether listening works.
  Future<bool> ensureReady();

  /// After a denial: checks again (without prompting) whether the user has
  /// since allowed access in Settings, so voice comes back. Call on resume.
  Future<void> recheckPermission();

  /// Starts listening in [localeId], or the first of [fallbackLocales] the
  /// device can recognize when it cannot; [onWords] gets the running
  /// transcript. [onUnsupported] is called if recognition fails later
  /// because of the language. [onEnded] is called once if recognition ends
  /// by itself (silence timeout, no match, another recognizer error), with
  /// the transcript so far (empty when nothing was understood); never after
  /// [stop] or [cancel].
  Future<SpeechStart> start({
    required String localeId,
    List<String> fallbackLocales = const [],
    required void Function(String words) onWords,
    void Function()? onUnsupported,
    void Function(String words)? onEnded,
  });

  /// The recognition locales to try for [language], best first. A bare
  /// language code ("es") means any regional variant of it.
  static List<String> localesFor(CoachLanguage language) => switch (language) {
        CoachLanguage.es => const ['es-MX', 'es-US', 'es-ES', 'es'],
        CoachLanguage.en => const ['en-US', 'en-GB', 'en'],
      };

  /// The first of [wanted] among the device's [available] locale ids (either
  /// "es_MX" or "es-MX"), returned as the device spells it. When the device
  /// list is unknown (empty) or has none of them, the first wanted locale.
  static String pickLocale(List<String> available, List<String> wanted) {
    String norm(String s) => s.replaceAll('_', '-').toLowerCase();
    for (final w in wanted) {
      final want = norm(w);
      for (final a in available) {
        final n = norm(a);
        if (want.contains('-') ? n == want : (n == want || n.startsWith('$want-'))) return a;
      }
    }
    return wanted.first;
  }

  /// Stops listening and returns the final transcript.
  Future<String> stop();

  /// Stops listening and discards the transcript.
  Future<void> cancel();
}

/// Hands-free conversation with a microphone that stays open while the coach speaks (iPhone: AI LIVE's duplex
/// listener, ios/Runner/AmberDuplexListener.swift): the end of the user's turn comes from silence (the native voice
/// activity detector), the user can interrupt the coach by speaking (barge-in) and the coach's own voice is removed
/// from the microphone (voice-processing I/O). Implemented only where [duplexActive]; elsewhere the one-turn
/// start/stop flow of [SpeechService] is used as before.
abstract interface class DuplexSpeech {
  /// True when this service listens through the native duplex listener.
  bool get duplexActive;

  /// Set before [SpeechService.start]. [onTurnStart]: the user's voice began; [interruptedReply] is true when it
  /// cut the coach short (stop the coach and the reply now). [onFinal]: the user's turn ended with [text] (never
  /// empty); [turn] is the number to hand back with [replyStarted] / [replyFinished] / [replyFailed].
  void listenDuplex({
    required void Function(bool interruptedReply) onTurnStart,
    required void Function(String text, int turn, bool interruptedReply) onFinal,
    void Function(bool active)? onEchoCancellation,
  });

  /// The coach began speaking the reply to [turn].
  Future<void> replyStarted(int turn);

  /// The reply to [turn] was spoken to the end, or stopped.
  Future<void> replyFinished(int turn);

  /// The reply to [turn] failed or produced nothing to say.
  Future<void> replyFailed(int turn);
}

class NoSpeechService implements SpeechService {
  @override
  bool get available => false;
  @override
  bool get permissionDenied => false;
  @override
  bool get canOpenSettings => false;
  @override
  Future<void> openSettings() async {}
  @override
  Future<bool> ensureReady() async => false;
  @override
  Future<void> recheckPermission() async {}
  @override
  Future<SpeechStart> start({
    required String localeId,
    List<String> fallbackLocales = const [],
    required void Function(String words) onWords,
    void Function()? onUnsupported,
    void Function(String words)? onEnded,
  }) async =>
      SpeechStart.denied;
  @override
  Future<String> stop() async => '';
  @override
  Future<void> cancel() async {}
}

class DeviceSpeechService implements SpeechService, DuplexSpeech {
  DeviceSpeechService._()
      : _stt = SpeechToText(),
        _continuousIos = defaultTargetPlatform == TargetPlatform.iOS;

  /// For tests: a service around a fake recognizer.
  @visibleForTesting
  DeviceSpeechService.withRecognizer(SpeechToText recognizer)
      : _stt = recognizer,
        _continuousIos = false;

  /// For tests: the iPhone's continuous dictation channel, around a fake recognizer (for the permission check).
  @visibleForTesting
  DeviceSpeechService.continuousForTesting(SpeechToText recognizer)
      : _stt = recognizer,
        _continuousIos = true;

  /// True when the current session ended because the native recording was interrupted (the audio route was lost, a
  /// call or Siri), not because the language is unsupported. Reset by every [start].
  bool get interrupted => _interrupted;
  bool _interrupted = false;

  /// True while the native duplex listener owns the audio session (microphone open, voice-processing I/O). The coach's
  /// voice (flutter_tts) must then share that session instead of reconfiguring or deactivating it.
  static bool audioSessionShared = false;

  @override
  bool get duplexActive => _continuousIos;

  void Function(bool)? _onTurnStart;
  void Function(String, int, bool)? _onFinal;
  void Function(bool)? _onEcho;

  @override
  void listenDuplex({
    required void Function(bool interruptedReply) onTurnStart,
    required void Function(String text, int turn, bool interruptedReply) onFinal,
    void Function(bool active)? onEchoCancellation,
  }) {
    _onTurnStart = onTurnStart;
    _onFinal = onFinal;
    _onEcho = onEchoCancellation;
  }

  Future<void> _reply(String method, int turn) async {
    if (!_continuousIos) return;
    VoiceDiagnostics.log('dart -> native $method($turn)');
    try {
      await _dictation.invokeMethod<void>(method, turn);
    } on PlatformException catch (e) {
      VoiceDiagnostics.log('$method failed: ${e.code} ${e.message}');
      // The listener ended meanwhile.
    } on MissingPluginException {
      // No native engine.
    }
  }

  @override
  Future<void> replyStarted(int turn) => _reply('replyStarted', turn);
  @override
  Future<void> replyFinished(int turn) => _reply('replyFinished', turn);
  @override
  Future<void> replyFailed(int turn) => _reply('replyFailed', turn);

  final SpeechToText _stt;
  final bool _continuousIos;
  static const _dictation = MethodChannel('datewise/continuous_dictation');
  bool _ready = false;
  bool _denied = false;
  String _words = '';
  void Function()? _onUnsupported;
  void Function(String words)? _onEnded;

  /// True once the current session reported "listening": an end status
  /// before that belongs to an earlier session and is ignored.
  bool _sessionListening = false;
  Completer<void>? _finalResult;

  static SpeechService create() {
    if (kIsWeb ||
        !(defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      return NoSpeechService();
    }
    return DeviceSpeechService._();
  }

  @override
  bool get available => !_denied;

  @override
  bool get permissionDenied => _denied;

  /// iOS's "app-settings:" URL opens the app's own page in Settings
  /// (url_launcher, already a dependency).
  @override
  bool get canOpenSettings => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<void> openSettings() async {
    if (!canOpenSettings) return;
    try {
      await launchUrl(Uri.parse('app-settings:'));
    } catch (_) {}
  }

  /// Locale ids the recognizer supports on this device (read once).
  List<String>? _locales;

  /// Recognizer errors that mean microphone or speech access is missing.
  /// speech_to_text's Android permission error code (and its iOS
  /// equivalents that name the permission explicitly); not any message that
  /// merely mentions the word.
  static bool _isPermissionError(String msg) {
    final m = msg.toLowerCase().trim();
    return m == 'error_permission' || m.startsWith('error_permission') || m.contains('permission denied') || m.contains('not authorized');
  }

  /// Recognizer errors that mean the language cannot be recognized here.
  static bool _isUnsupported(String msg) {
    final m = msg.toLowerCase();
    return m.contains('language') || m.contains('locale') || m.contains('device') || m.contains('unavailable');
  }

  @override
  Future<bool> ensureReady() async {
    if (_ready) return true;
    try {
      _ready = await _stt.initialize(
        onError: (e) {
          if (_isPermissionError(e.errorMsg)) {
            // Android's "error_permission" (access revoked or never given):
            // a denial, not a normal end. Voice hides until a recheck.
            _denied = true;
            _endedBySelf();
          } else if (_isUnsupported(e.errorMsg)) {
            final cb = _onUnsupported;
            _onEnded = null;
            cb?.call();
          } else {
            // No match, speech timeout and the like: the session is over.
            _endedBySelf();
          }
        },
        onStatus: (status) {
          if (status == SpeechToText.listeningStatus) {
            _sessionListening = true;
          } else if (_sessionListening &&
              status == SpeechToText.doneStatus) {
            _endedBySelf();
          }
        },
      );
    } catch (_) {
      _ready = false;
    }
    if (_ready) {
      _denied = false;
    } else {
      // Not ready is not always a denial: the recognizer can be unavailable
      // (e.g. Siri & Dictation off). Only a missing permission hides voice.
      try {
        _denied = !(await _stt.hasPermission);
      } catch (_) {
        _denied = true;
      }
    }
    return _ready;
  }

  @override
  Future<void> recheckPermission() async {
    if (!_denied) return;
    try {
      // hasPermission only checks; it never shows the system prompt.
      if (await _stt.hasPermission) _denied = false;
    } catch (_) {}
  }

  @override
  Future<SpeechStart> start({
    required String localeId,
    List<String> fallbackLocales = const [],
    required void Function(String words) onWords,
    void Function()? onUnsupported,
    void Function(String words)? onEnded,
  }) async {
    if (!await ensureReady()) {
      VoiceDiagnostics.log('speech start: recognizer not ready (denied=$_denied)');
      return _denied ? SpeechStart.denied : SpeechStart.unsupported;
    }
    _words = '';
    _interrupted = false;
    _finalResult = Completer<void>();
    _onUnsupported = onUnsupported;
    _onEnded = onEnded;
    _sessionListening = false;
    try {
      _locales ??= [for (final l in await _stt.locales()) l.localeId];
    } catch (_) {
      _locales = const [];
    }
    final locale = SpeechService.pickLocale(_locales!, [localeId, ...fallbackLocales]);
    VoiceDiagnostics.log('speech start: duplex=$_continuousIos locale=$locale (wanted $localeId, ${_locales!.length} recognizer locales)');
    if (_continuousIos) {
      _dictation.setMethodCallHandler((call) async {
        if (call.method == 'diag') VoiceDiagnostics.log('native: ${call.arguments}');
        if (call.method == 'words') onWords(call.arguments as String);
        if (call.method == 'interrupted') {
          VoiceDiagnostics.log('native: capture lost (interrupted)');
          audioSessionShared = false;
          _interrupted = true;
          onUnsupported?.call();
        }
        if (call.method == 'turnStart') _onTurnStart?.call(call.arguments == true);
        if (call.method == 'echoCancellationActive') _onEcho?.call(call.arguments == true);
        if (call.method == 'final') {
          final a = call.arguments;
          if (a is Map) _onFinal?.call('${a['text'] ?? ''}', (a['turn'] as num?)?.toInt() ?? 0, a['interruptedReply'] == true);
        }
      });
      try {
        // The native listener owns the audio session before the first sound, so the coach shares it from here.
        audioSessionShared = true;
        final started = await _dictation.invokeMethod<Object?>('start', locale.replaceAll('_', '-'));
        if (started == true) {
          VoiceDiagnostics.log('native start: ok');
          return SpeechStart.started;
        }
        if (started == 'canceled') {
          // A cancel, the app leaving the foreground, a screen lock or an interruption came before the microphone was
          // up (or the app was not active): native tore down whatever it had begun. Same as a lost route: one tap resumes.
          VoiceDiagnostics.log('native start: canceled (nothing is running)');
          _interrupted = true;
        } else {
          VoiceDiagnostics.log('native start: returned false');
        }
      } on PlatformException catch (e) {
        VoiceDiagnostics.log('native start: PlatformException ${e.code} ${e.message}');
        // The input route disappeared or Apple speech could not start.
      } on MissingPluginException {
        VoiceDiagnostics.log('native start: no native channel');
        // An unavailable native channel must leave the composer usable.
      }
      audioSessionShared = false;
      _dictation.setMethodCallHandler(null);
      return SpeechStart.unsupported;
    }
    try {
      await _stt.listen(
        onResult: (r) {
          _words = r.recognizedWords;
          onWords(_words);
          final result = _finalResult;
          if (r.finalResult && result != null && !result.isCompleted) result.complete();
        },
        listenOptions: SpeechListenOptions(
          localeId: defaultTargetPlatform == TargetPlatform.iOS ? locale : locale.replaceAll('-', '_'),
          partialResults: true,
          // iOS lists server-capable locales alongside on-device locales.
          // Let Apple select the available mode for the requested language.
          // Android keeps its existing offline recognition preference.
          onDevice: defaultTargetPlatform != TargetPlatform.iOS,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
          listenFor: const Duration(seconds: 60),
          pauseFor: const Duration(seconds: 10),
        ),
      );
    } on ListenFailedException {
      await _cancelRecognizer();
      return SpeechStart.unsupported;
    } on PlatformException {
      await _cancelRecognizer();
      return SpeechStart.unsupported;
    } catch (_) {
      await _cancelRecognizer();
      return SpeechStart.unsupported;
    }
    return SpeechStart.started;
  }

  /// Cancels the recognizer whatever `isListening` says: a session that is
  /// still starting, or one that failed half-way, can report not listening
  /// while it still holds the microphone. Canceling an idle recognizer is
  /// harmless.
  Future<void> _cancelRecognizer() async {
    _onUnsupported = null;
    _onEnded = null;
    try {
      await _stt.cancel();
    } catch (_) {}
  }

  /// Recognition ended without [stop] or [cancel]: tells the session once.
  void _endedBySelf() {
    final cb = _onEnded;
    _onEnded = null;
    _onUnsupported = null;
    _sessionListening = false;
    cb?.call(_words.trim());
  }

  @override
  Future<String> stop() async {
    if (_continuousIos) {
      try {
        return (await _dictation.invokeMethod<String>('stop')) ?? '';
      } finally {
        audioSessionShared = false;
        _dictation.setMethodCallHandler(null);
      }
    }
    // Stopping on purpose is not an end "by itself".
    _onEnded = null;
    if (_stt.isListening) {
      await _stt.stop();
      await _finalResult?.future.timeout(const Duration(milliseconds: 250), onTimeout: () {});
    }
    _onUnsupported = null;
    // The words belong to this session only: a stop without a session (a quick tap) must never return the last one's.
    final words = _words.trim();
    _words = '';
    return words;
  }

  @override
  Future<void> cancel() async {
    if (_continuousIos) {
      audioSessionShared = false;
      _dictation.setMethodCallHandler(null);
      try {
        await _dictation.invokeMethod<void>('cancel');
      } on MissingPluginException {
        // There is no native engine to release.
      }
      return;
    }
    _words = '';
    await _cancelRecognizer();
  }
}
