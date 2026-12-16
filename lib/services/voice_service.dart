import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:flutter_tts/flutter_tts.dart';

import '../avatar/lip_sync.dart';
import '../avatar/speech_audio.dart';
import '../models/coach.dart';
import 'neural_voice/neural_speech_audio_backend.dart';
import 'neural_voice/neural_voice_factory.dart';
import 'neural_voice/neural_voice_notices.dart';
import 'neural_voice/neural_voices.dart';
import 'speech_service.dart';
import 'reply_language.dart';
import 'speech_text.dart';

/// Reads coach text aloud with the device's own text-to-speech voices
/// (flutter_tts, MIT). Nothing is sent to a server.
abstract class VoiceService {
  /// False on web and in tests: the UI hides every "listen" control.
  bool get available;

  /// True while a coach is speaking (drives the portrait's "speaking" glow).
  ValueListenable<bool> get speaking;

  Future<void> speak(String text, Coach coach);

  /// Reads a reply that is still arriving. [text] is the whole reply so far; complete sentences start at once and
  /// later calls with the same [key] (the message) add the sentences that have arrived since. [done] marks the final
  /// text. A reply that was stopped is not resumed or restarted by later calls with its key.
  Future<void> speakStreaming(String text, Coach coach, {required bool done, required Object key});

  /// Prepares the voice for a reply that is about to come (the user started talking), so its first sentence does not
  /// wait for a cold start. Never speaks.
  void warmUp();

  /// Completes when what is being spoken now ends: true when it was spoken to the end (or there was nothing to
  /// speak), false when it was stopped or replaced. Call right after [speak] or [speakStreaming]. The hands-free
  /// conversation re-opens the microphone only after a true, so the coach never hears herself.
  Future<bool> whenDone();

  Future<void> stop();

  /// Silences the coach at once but keeps the reply, so [resume] can go on with it (barge-in: the user may have made
  /// a noise, not spoken). The reply stays unfinished ([whenDone] waits) and text that streams in meanwhile is queued.
  /// False when no reply is being spoken (nothing was paused).
  Future<bool> pause();

  /// The sentence being spoken now and the next queued one (empty when nothing is spoken): what her own voice sounds
  /// like in the microphone, so a short leaked word of it is not taken for the user.
  String get speakingNow;

  /// Goes on with the reply that [pause] silenced, from the sentence that was cut off. No-op after a [stop].
  Future<void> resume();
}

/// No text-to-speech (web, tests, unsupported platforms).
class NoVoiceService implements VoiceService {
  NoVoiceService();
  final _speaking = ValueNotifier<bool>(false);
  @override
  bool get available => false;
  @override
  ValueListenable<bool> get speaking => _speaking;
  @override
  Future<void> speak(String text, Coach coach) async {}
  @override
  Future<void> speakStreaming(String text, Coach coach, {required bool done, required Object key}) async {}
  /// Loads the on-device voice now (the user started talking): the reply's first sentence then does not wait for a
  /// cold start.
  @override
  void warmUp() {}
  @override
  Future<bool> whenDone() async => true;
  @override
  Future<void> stop() async {}
  @override
  Future<bool> pause() async => false;
  @override
  String get speakingNow => '';
  @override
  Future<void> resume() async {}
}

/// How a coach sounds: the system-voice locales to try in order, the voice
/// names known to fit the coach (iOS ships these; Android voices are matched
/// by locale and gender), and a pitch/rate that keeps the four coaches
/// distinguishable even when a device has a single voice per language.
@immutable
class CoachVoiceProfile {
  const CoachVoiceProfile({
    required this.locales,
    required this.preferredNames,
    required this.otherGenderNames,
    required this.pitch,
    required this.rate,
  });

  final List<String> locales;
  final List<String> preferredNames;

  /// Names of known voices of the other gender, avoided when the voice
  /// metadata has no gender.
  final List<String> otherGenderNames;
  final double pitch;
  final double rate;


  static const _enFemale = ['Ava', 'Zoe', 'Samantha', 'Allison', 'Susan', 'Nicky', 'Joelle', 'Noelle'];
  // Real voices only: the Eloquence (Reed, Eddy, Flo…) and novelty (Fred) voices are ranked last by quality.
  static const _enMale = ['Evan', 'Nathan', 'Tom', 'Aaron', 'Alex'];
  static const _esFemale = ['Paulina', 'Mónica', 'Monica', 'Angélica', 'Angelica', 'Marisol', 'Isabela', 'Soledad'];
  static const _esMale = ['Juan', 'Jorge', 'Diego', 'Carlos'];

  /// American English only. The en-GB / en-AU voices (Daniel, Arthur, Oliver, Karen...) and the bare `en` (which
  /// matches every English locale) are not tried: the owner requires American English coaches. Without an en-US voice
  /// of the coach's gender the system default for en-US is used.
  static const _enLocales = ['en-US'];

  /// Latin American Spanish only: Mexican first (the owner's choice), then US and Latin-American Spanish. Spain's es-ES
  /// and the bare `es` (which matches es-ES) are not tried; without a voice in these locales the system default for
  /// es-MX is used.
  static const _esLocales = ['es-MX', 'es-US', 'es-419'];

  // Rates (flutter_tts: iOS AVSpeechUtterance.rate, Android rate*2; 0.5 is the
  // platform default of about 170 words a minute, see SpeechPace). The owner
  // found build 203 (Ava 0.54, about 185 wpm) much too fast, so every coach
  // now sits at 140-165 wpm of speech, plus 380 ms between sentences:
  //   Ava 0.45 (~158 wpm en), Ethan 0.44 (~155), Sofia 0.455 (~143 es),
  //   Diego 0.445 (~140.5 es; Spanish words are longer, so the same rate
  //   gives fewer words a minute).
  //
  // Pitch: system voices turn synthetic when pitch is pushed (AVSpeech
  // sounds artificial beyond roughly +-1.5 semitones). Ava keeps her own
  // voice unshifted (1.0). The others only lean a little so a device with a
  // single voice per language still tells them apart: Ethan 0.97 (-0.5
  // semitone), Sofia 1.05 (+0.8), Diego 0.92 (-1.4), instead of the old
  // +-2 semitone shifts.
  static const ava = CoachVoiceProfile(
      locales: _enLocales,
      preferredNames: _enFemale,
      otherGenderNames: _enMale,
      pitch: 1.0,
      rate: 0.45);
  static const ethan = CoachVoiceProfile(
      locales: _enLocales,
      preferredNames: _enMale,
      otherGenderNames: _enFemale,
      pitch: 0.97,
      rate: 0.44);
  static const sofia = CoachVoiceProfile(
      locales: _esLocales,
      preferredNames: _esFemale,
      otherGenderNames: _esMale,
      pitch: 1.05,
      rate: 0.455);
  static const diego = CoachVoiceProfile(
      locales: _esLocales,
      preferredNames: _esMale,
      otherGenderNames: _esFemale,
      pitch: 0.92,
      rate: 0.445);

  /// The voice (locales and names) for [coach] speaking [language]: their
  /// own profile, or for the other language the profile of the same-gender
  /// coach of that language. Pitch and rate always come from [of].
  static CoachVoiceProfile forLanguage(Coach coach, CoachLanguage language) => language == coach.language
      ? of(coach)
      : of(Coaches.forLanguage(language).firstWhere((c) => c.gender == coach.gender,
          orElse: () => Coaches.forLanguage(language).first));

  static CoachVoiceProfile of(Coach coach) => switch (coach.id) {
        'ethan' => ethan,
        'sofia' => sofia,
        'diego' => diego,
        'ava' => ava,
        _ => coach.language == CoachLanguage.es
            ? (coach.gender == CoachGender.female ? sofia : diego)
            : (coach.gender == CoachGender.female ? ava : ethan),
      };
}

/// On-device TTS for iOS and Android. Picks, per coach, the installed system
/// voice that fits their language and gender (see [pickVoice]) and speaks
/// with the coach's own pitch and rate.
class DeviceVoiceService implements VoiceService, LipSyncSource {
  DeviceVoiceService._(this._tts, this._voices, this._audio, {bool appleVoice = false}) : _appleVoice = appleVoice {
    _audioSub = _audio?.events.listen(_onAudioEvent);
    _wireTts();
  }

  /// A service over [tts] and an optional native [audio] path, for tests.
  /// [appleVoice] true exercises the older sequencing with the Apple voice as a second voice; the app itself never
  /// has it (see [appleVoiceBackup]).
  @visibleForTesting
  factory DeviceVoiceService.forTesting(FlutterTts tts, List<Map<String, String>> voices,
          {SpeechAudioBackend? audio, bool appleVoice = true}) =>
      DeviceVoiceService._(tts, voices, audio, appleVoice: appleVoice);

  /// Owner rule (Dec 2026): the coaches speak with their Supertonic 3 voices only. The app is always created with this
  /// false: a sentence the on-device voice cannot speak is NOT read by the Apple voice; the reply stays on screen and
  /// [voiceUnavailable] turns true so the chat can say so.
  final bool _appleVoice;
  bool get appleVoiceBackup => _appleVoice;

  /// True after a sentence could not be spoken by the coach's own voice; false again once the voice is heard.
  final ValueNotifier<bool> voiceUnavailable = ValueNotifier<bool>(false);

  /// Without the Apple voice there is nothing to hand a slow sentence to, so the on-device voice gets longer to start:
  /// this long when its model is in memory, and [neuralSoloColdTimeout] when the model still has to be loaded.
  static Duration neuralSoloStartTimeout = const Duration(seconds: 8);
  static Duration neuralSoloColdTimeout = const Duration(seconds: 20);

  /// The on-device voice is never switched off for the session when it is the only voice: the next sentence tries again.
  void _markAudioFailed() {
    if (_appleVoice || !_neural) _audioFailed = true;
  }

  /// A sentence stays unspoken (on screen only). [keepGoing]: the next sentence of the reply is still tried.
  void _unspoken({required bool keepGoing, bool notice = true}) {
    if (notice) voiceUnavailable.value = true;
    _chunkEnded(ok: keepGoing);
  }

  /// Speak through the native audio path (ios/Runner/AppDelegate.swift),
  /// which renders the speech to PCM and reports its loudness so the
  /// avatar's jaw follows the real audio. Any failure of the native (Apple
  /// voice) path falls back to flutter_tts for the rest of the session.
  ///
  /// Off unless the build sets `--dart-define=DW_AVATAR_AUDIO_PATH=true`:
  /// it has not been tested on an iPhone yet, so App Store builds keep the
  /// flutter_tts path; TestFlight builds turn it on to test it
  /// (docs/avatar/TALKING_AVATARS.md).
  static bool useAudioPath = const bool.fromEnvironment('DW_AVATAR_AUDIO_PATH');
  /// How long to wait for the native path to start playing before giving
  /// up and speaking through flutter_tts instead.
  static Duration audioStartTimeout = const Duration(seconds: 3);

  /// The neural voice's budget per sentence (render + start of playback). A sentence not audible within it is spoken by
  /// the Apple voice instead, and two such misses in a row turn the neural voice off for the session.
  static Duration neuralStartTimeout = const Duration(milliseconds: 2500);

  /// True once repeated render/play failures switched the neural voice off until the app restarts (Settings says so).
  bool get neuralSwitchedOff => _neural && _audioFailed;

  /// The on-device neural voice, when this device has one (iPhone).
  NeuralSpeechAudioBackend? get neural {
    final audio = _audio;
    return audio is NeuralSpeechAudioBackend ? audio : null;
  }

  bool get _neural => _audio is NeuralSpeechAudioBackend;

  Timer? _audioWatchdog;

  /// How long after the end of the audio received so far (plus the output latency) the native path may stay silent
  /// before the utterance is ended here. Its "done" comes from the synthesizer's final empty buffer and the player's
  /// played-back callbacks; if one of them never comes, the reply would otherwise stay "speaking" and its next
  /// sentences would never be spoken.
  static Duration audioEndGrace = const Duration(milliseconds: 2500);
  Timer? _audioEndWatchdog;
  final Stopwatch _audioClock = Stopwatch();
  double _audioLatency = 0;
  double _audioKnownEnd = 0;

  /// Consecutive replies whose playback did not start in time. A cold
  /// Premium voice can be slow once, so the path is turned off only after
  /// [maxStartTimeouts] in a row.
  int _startTimeouts = 0;
  static const int maxStartTimeouts = 2;

  /// Before the native path has started even once this session, a slow start is a cold engine (measured on the iOS
  /// simulator: 6.4 s, then 2.7 s, for the first two utterances; warm ones 63-420 ms), not a broken path. So until the
  /// first start it may miss [audioStartTimeout] up to this many times in a row (each such reply is still spoken at once
  /// through flutter_tts) before it is turned off; after that, [maxStartTimeouts] applies.
  static const int maxColdStartTimeouts = 4;
  bool _audioEverStarted = false;

  final SpeechAudioBackend? _audio;
  @override
  void warmUp() {
    final audio = _audio;
    // The on-device model is loaded before the coach's first sentence. Nothing is rendered or spoken.
    if (audio is NeuralSpeechAudioBackend) unawaited(audio.warmUp());
  }

  StreamSubscription<SpeechAudioEvent>? _audioSub;
  bool _audioFailed = false;

  /// The flutter_tts utterance to play if the audio path fails before it
  /// starts (same text, voice, pitch and rate).
  Future<void> Function({bool notice})? _fallback;
  int _audioGeneration = -1;

  bool get _audioPathOn => _audio != null && (useAudioPath || _neural) && !_audioFailed;

  /// Stops listening to the native audio path (tests; the app keeps one
  /// service while it runs).
  @visibleForTesting
  Future<void> dispose() async {
    _audioWatchdog?.cancel();
    _audioEndWatchdog?.cancel();
    await _audioSub?.cancel();
    final audio = _audio;
    if (audio is NeuralSpeechAudioBackend) await audio.dispose();
  }

  void _wireTts() {
    final lip = lipSync;
    _tts.setStartHandler(() {
      if (!_ttsCurrent) return; // a replaced utterance
      _speaking.value = true;
      lip.started();
    });
    // AVSpeechSynthesizer reports each word as it starts (character range
    // in the spoken text); the avatar's mouth follows it.
    _tts.setProgressHandler((_, start, end, _) {
      if (_ttsCurrent) lip.word(start, end);
    });
    _tts.setCompletionHandler(() {
      if (!_ttsCurrent) return;
      _chunkEnded(ok: true);
    });
    _tts.setCancelHandler(() {
      if (!_ttsCurrent) return;
      _chunkEnded(ok: false);
    });
    _tts.setErrorHandler((_) {
      _chunkEnded(ok: false);
    });
  }

  // -- sentence by sentence ---------------------------------------------------

  /// Pause between chunks; replaced in tests to record or skip the waits.
  @visibleForTesting
  static Future<void> Function(Duration) pauseFor = (d) => Future<void>.delayed(d);

  Completer<bool>? _chunkDone;
  bool _lastChunk = true;

  /// The current chunk finished ([ok]) or was cut short. The lips rest; the
  /// speaking state stays on between the chunks of one reply and goes off
  /// after the last one (or after any interruption).
  void _chunkEnded({required bool ok}) {
    lipSync.end();
    if (_lastChunk || !ok) _speaking.value = false;
    final c = _chunkDone;
    _chunkDone = null;
    if (c != null && !c.isCompleted) c.complete(ok);
  }

  /// Unblocks a sequencer waiting on a replaced or stopped utterance.
  void _releaseChunk() {
    final c = _chunkDone;
    _chunkDone = null;
    if (c != null && !c.isCompleted) c.complete(false);
  }

  void _onAudioEvent(SpeechAudioEvent e) {
    if (_audioGeneration != _generation) return; // a stopped or replaced utterance
    switch (e) {
      case SpeechAudioStarted(:final latency):
        _audioWatchdog?.cancel();
        _startTimeouts = 0;
        _audioEverStarted = true;
        _fallback = null;
        voiceUnavailable.value = false;
        _speaking.value = true;
        lipSync.started(latency: latency);
        _audioClock
          ..reset()
          ..start();
        _audioLatency = latency;
        _armEndWatchdog();
      case SpeechAudioLevels(:final t0, :final hop, :final values):
        lipSync.addLevels(t0, hop, values);
        final end = t0 + values.length * hop;
        if (end > _audioKnownEnd) _audioKnownEnd = end;
        _armEndWatchdog();
      case SpeechAudioMarker(:final charStart, :final t):
        lipSync.addMarker(charStart, t);
      case SpeechAudioSynthesized():
        if (_reply case final reply?) {
          reply.renderReady = true;
          _preRenderUpcoming(reply);
        }
        lipSync.audioComplete();
        _armEndWatchdog();
      case SpeechAudioDone(:final interrupted, :final reason) when interrupted && reason == 'engine' && _fallback != null:
        // The audio engine was reset before anything was heard: speak this reply through flutter_tts (counted like
        // a start timeout, so two in a row turn the native path off).
        _audioFailure(replay: true, timeout: true);
      case SpeechAudioDone(:final interrupted):
        // Also after an interruption, a lost route, an engine reset or
        // backgrounding (then the rest of the reply is not spoken).
        _audioWatchdog?.cancel();
        _audioEndWatchdog?.cancel();
        _fallback = null;
        _audioClock.stop();
        _chunkEnded(ok: !interrupted);
      case final SpeechAudioError error:
        _audioFailure(
          replay: !error.started,
          countMiss: error is! NeuralSpeechError || error.countsAsMiss,
          notice: !(error is NeuralSpeechError && error.nothingToSay),
        );
    }
  }

  /// (Re)arms the end watchdog once playback has started: it fires [audioEndGrace] after the audio known so far
  /// should have been heard, and ends the utterance as if "done" had come (the next sentence follows).
  void _armEndWatchdog() {
    if (_fallback != null || !_audioClock.isRunning) return; // not started yet: the start watchdog covers it
    _audioEndWatchdog?.cancel();
    final heardAt = _audioKnownEnd + _audioLatency - _audioClock.elapsedMicroseconds / 1e6;
    final wait = Duration(microseconds: (math.max(0.0, heardAt) * 1e6).round()) + audioEndGrace;
    final gen = _audioGeneration;
    _audioEndWatchdog = Timer(wait, () {
      if (gen != _audioGeneration || gen != _generation) return;
      _audioGeneration = -1; // a late "done" changes nothing
      _audioClock.stop();
      unawaited(_audio?.stop().catchError((Object _) {}));
      _chunkEnded(ok: true);
    });
  }

  /// Mouth timing for the talking avatar (lib/avatar/): fed from the
  /// synthesizer's start, word-range and completion callbacks.
  @override
  final LipSyncDriver lipSync = LipSyncDriver();

  final FlutterTts _tts;
  List<Map<String, String>> _voices;
  final _speaking = ValueNotifier<bool>(false);
  final Map<String, Map<String, String>?> _chosen = {};

  /// Bumped by every [speak] and [stop]: a speak whose awaits are overtaken
  /// by a stop (or a newer speak) does not go on to start the audio.
  int _generation = 0;

  /// The generation of the utterance flutter_tts is currently speaking; its
  /// callbacks are ignored once a newer utterance has started.
  int _ttsGeneration = -1;

  bool get _ttsCurrent => _ttsGeneration == _generation;

  static Future<VoiceService> create() async {
    if (kIsWeb ||
        !(defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      return NoVoiceService();
    }
    try {
      final tts = FlutterTts();
      await tts.awaitSpeakCompletion(false);
      // No audio session is configured or activated here: launching the app
      // must not stop or duck the user's music, and must not touch the
      // microphone. The session is set up on the first [speak].
      final raw = await tts.getVoices;
      final voices = <Map<String, String>>[
        if (raw is List)
          for (final v in raw)
            if (v is Map) {for (final e in v.entries) '${e.key}': '${e.value}'},
      ];
      // No speech server exists and no other voice is used: the coaches speak with the on-device Supertonic 3 voices
      // only. A sentence that voice cannot speak stays on screen and the chat shows a notice; the Apple voice
      // (flutter_tts) never reads it.
      NeuralVoiceNotices.register();
      final neural = await createNeuralBackend(keepSession: () => DeviceSpeechService.audioSessionShared);
      final service = DeviceVoiceService._(tts, voices, neural);
      return service;
    } catch (_) {
      return NoVoiceService();
    }
  }

  @override
  bool get available => true;

  @override
  ValueListenable<bool> get speaking => _speaking;

  Map<String, String>? _voiceFor(Coach coach, CoachLanguage language) =>
      _chosen.putIfAbsent('${coach.id}/${language.name}', () {
        final v = pickVoiceDistinct(_voices, coach, language);
        // Which system voice each coach got on this device (Xcode console / device log; no user data), once per
        // change.
        final key = '${coach.id}/${language.name}';
        final described = v == null
            ? 'system default for ${language.locale}'
            : '${v['name']} (${v['locale']}, ${v['quality'] ?? '?'}, ${v['identifier'] ?? '?'})';
        if (_logged[key] != described) {
          _logged[key] = described;
          debugPrint('DateWise voice $key: $described');
        }
        return v;
      });

  /// [pickVoice], but a coach speaking the other language avoids the voice
  /// of that language's own same-gender coach when the device has another
  /// fitting voice (Ava answering in Spanish does not borrow Sofía's voice).
  /// With a single voice per language and gender they share it; pitch and
  /// rate still tell them apart.
  @visibleForTesting
  static Map<String, String>? pickVoiceDistinct(List<Map<String, String>> voices, Coach coach, CoachLanguage language) {
    if (language == coach.language) return pickVoice(voices, coach, language: language);
    final natives = Coaches.forLanguage(language).where((c) => c.gender == coach.gender);
    final taken = natives.isEmpty ? null : pickVoice(voices, natives.first, language: language);
    String id(Map<String, String> v) => v['identifier'] ?? '${v['name']}|${v['locale']}';
    return pickVoice(voices, coach, language: language, avoid: {if (taken != null) id(taken)});
  }

  /// The best installed voice for [coach] among [voices] (flutter_tts
  /// `getVoices` maps: name, locale, and on iOS also quality, gender and
  /// identifier). Order of preference:
  ///  1. a voice of the coach's gender (from the metadata, or else a known
  ///     voice name), trying the coach's locales in order (en-US; es-MX,
  ///     es-US, es-419); within a locale, Premium > Enhanced > default
  ///     quality, then known names;
  ///  2. any voice in those locales not known to be the other gender;
  ///  3. any conversational voice in those locales. Never select a novelty voice.
  /// Null when no voice matches the language (the default voice is used).
  /// [language] (default: the coach's own) is the language of the text: a
  /// coach answering in the other language gets a same-gender voice of it.
  @visibleForTesting
  static Map<String, String>? pickVoice(List<Map<String, String>> voices, Coach coach,
      {CoachLanguage? language, Set<String> avoid = const {}}) {
    // A Personal Voice is the user's own recording, never a coach voice.
    voices = [for (final v in voices) if (!isPersonalVoice(v)) v];
    final profile = CoachVoiceProfile.forLanguage(coach, language ?? coach.language);
    final want = coach.gender == CoachGender.female ? 'female' : 'male';

    String norm(String? s) => (s ?? '').replaceAll('_', '-').toLowerCase();
    bool inLocale(Map<String, String> v, String loc) {
      final l = norm(v['locale']);
      return loc.length == 2 ? l == loc || l.startsWith('$loc-') : l == loc.toLowerCase();
    }

    String baseName(Map<String, String> v) => (v['name'] ?? '').split(RegExp(r'[ (]')).first.toLowerCase();
    int nameRank(Map<String, String> v, List<String> names) {
      final n = baseName(v);
      for (var i = 0; i < names.length; i++) {
        if (names[i].toLowerCase() == n) return i;
      }
      return -1;
    }

    // true = coach's gender, false = other gender, null = unknown.
    bool? genderMatch(Map<String, String> v) {
      // Eloquence and novelty voices: their gender comes from the name, whatever the metadata says (iOS may report
      // them as unspecified).
      final basic = basicVoiceGender(v);
      if (basic != null) return basic == want;
      final g = norm(v['gender']);
      if (g.contains('female')) return want == 'female';
      if (g.contains('male')) return want == 'male';
      if (nameRank(v, profile.preferredNames) >= 0) return true;
      if (nameRank(v, profile.otherGenderNames) >= 0) return false;
      return null;
    }

    int quality(Map<String, String> v) => voiceQuality(v);

    // Premium and Enhanced voices (free downloads in iOS Settings) sound far
    // more natural, so quality comes first, then the coach's known names.
    int score(Map<String, String> v) {
      final rank = nameRank(v, profile.preferredNames);
      return quality(v) * 1000 + (rank >= 0 ? 100 - rank : 0) + basicVoiceRank(v);
    }

    Map<String, String>? best(bool Function(Map<String, String>) accept) {
      for (final loc in profile.locales) {
        final matches = voices.where((v) => inLocale(v, loc) && accept(v)).toList();
        if (matches.isEmpty) continue;
        matches.sort((a, b) => score(b).compareTo(score(a)));
        return matches.first;
      }
      return null;
    }

    bool free(Map<String, String> v) => !avoid.contains(v['identifier'] ?? '${v['name']}|${v['locale']}');
    // Eloquence voices (Flo, Sandy, Shelley, Reed, Eddy…) are installed on every iPhone and sound robotic: they are
    // used only when no other voice of the coach's gender exists.
    bool conversational(Map<String, String> v) => quality(v) > qualityEloquence;
    bool anyVoice(Map<String, String> v) => quality(v) > qualityNovelty;
    // A downloaded voice in a compatible accent beats a compact voice.
    bool preferredQuality(Map<String, String> v) => quality(v) >= qualityEnhanced;

    return best((v) => genderMatch(v) == true && preferredQuality(v) && free(v)) ??
        best((v) => genderMatch(v) == true && conversational(v) && free(v)) ??
        best((v) => genderMatch(v) == true && preferredQuality(v)) ??
        best((v) => genderMatch(v) == true && conversational(v)) ??
        best((v) => genderMatch(v) == null && conversational(v) && free(v)) ??
        best((v) => genderMatch(v) == null && conversational(v)) ??
        // A voice of the coach's gender, of any quality (even a robotic Eloquence one), before a voice of the other
        // gender: Diego speaks as Paulina only when the device has no male Spanish voice at all. The chat then
        // suggests downloading a better voice.
        best((v) => genderMatch(v) == true && anyVoice(v)) ??
        best(conversational) ??
        best(anyVoice);
  }

  static const _basicMale = {'reed', 'eddy', 'rocko', 'grandpa', 'fred', 'ralph', 'albert', 'junior', 'bahh', 'boing', 'trinoids', 'zarvox', 'whisper'};
  static const _basicFemale = {'flo', 'sandy', 'shelley', 'grandma', 'kathy', 'bells', 'jester', 'organ', 'superstar', 'bubbles', 'cellos', 'good news', 'bad news', 'wobble'};

  /// 'male' / 'female' for an Eloquence or novelty voice, from its name; null for any other voice.
  @visibleForTesting
  static String? basicVoiceGender(Map<String, String> v) {
    final q = voiceQuality(v);
    if (q != qualityEloquence && q != qualityNovelty) return null;
    final name = (v['name'] ?? '').split(RegExp(r'[(]')).first.trim().toLowerCase();
    if (_basicMale.contains(name)) return 'male';
    if (_basicFemale.contains(name)) return 'female';
    return null;
  }

  /// Among the basic (Eloquence / novelty) voices, the plainest first: Eddy and Reed, Flo, Sandy and Shelley before
  /// the character voices (Grandpa, Grandma, Rocko…). 0 for any other voice.
  @visibleForTesting
  static int basicVoiceRank(Map<String, String> v) {
    final q = voiceQuality(v);
    if (q != qualityEloquence && q != qualityNovelty) return 0;
    final name = (v['name'] ?? '').split(RegExp(r'[(]')).first.trim().toLowerCase();
    const plainest = ['eddy', 'reed', 'flo', 'sandy', 'shelley'];
    final i = plainest.indexOf(name);
    return i < 0 ? 0 : 60 - i;
  }

  /// A Personal Voice (iOS 17+, user-created): never offered as a coach voice.
  @visibleForTesting
  static bool isPersonalVoice(Map<String, String> v) {
    return (v['identifier'] ?? '').toLowerCase().contains('personalvoice') ||
        (v['isPersonalVoice'] ?? '').toLowerCase() == 'true';
  }

  static const qualityNovelty = 0, qualityEloquence = 1, qualityCompact = 2, qualityDefault = 3;
  static const qualityEnhanced = 4, qualityPremium = 5, qualitySiri = 6;

  /// How natural a system voice sounds, from AVSpeechSynthesisVoice's quality and identifier (flutter_tts getVoices):
  /// Siri (rarely offered to apps) > Premium > Enhanced (free downloads in iOS Settings) > default > compact >
  /// Eloquence (the robotic voices every iPhone ships: com.apple.eloquence.*) > novelty (Fred, Albert, Bells…).
  @visibleForTesting
  static int voiceQuality(Map<String, String> v) {
    final q = (v['quality'] ?? '').toLowerCase();
    final id = '${v['identifier'] ?? ''} ${v['name'] ?? ''}'.toLowerCase();
    if (id.contains('siri') || id.contains('neural')) return qualitySiri;
    if (q == 'premium' || id.contains('.premium.') || id.contains('(premium)')) return qualityPremium;
    if (q == 'enhanced' || id.contains('.enhanced.') || id.contains('(enhanced)')) return qualityEnhanced;
    if (id.contains('speech.synthesis.voice.')) return qualityNovelty;
    if (id.contains('.eloquence.')) return qualityEloquence;
    if (id.contains('compact.') || id.contains('(compact)')) return qualityCompact;
    return qualityDefault;
  }

  /// The system voice [coach] speaks with in their own language on this device (null: the language default), and
  /// whether it is a Premium or Enhanced one. Shown in Settings › More natural coach voices.
  ({String name, int quality})? voiceInUse(Coach coach) {
    final v = _voiceFor(coach, coach.language);
    if (v == null) return null;
    return (name: v['name'] ?? '', quality: voiceQuality(v));
  }

  /// Plain-text list of every installed English and Spanish voice (name, language, quality) and the voice each coach
  /// uses, for the Settings voice diagnostic (copyable).
  String voiceReport() {
    String label(int q) => switch (q) {
          >= qualitySiri => 'siri',
          qualityPremium => 'premium',
          qualityEnhanced => 'enhanced',
          qualityDefault => 'default',
          qualityCompact => 'compact',
          qualityEloquence => 'eloquence',
          _ => 'novelty',
        };
    final b = StringBuffer('Coach voices\n');
    for (final c in Coaches.all) {
      for (final lang in {c.language}) {
        final v = _voiceFor(c, lang);
        b.writeln('${c.name} (${lang.locale}): ${v == null ? 'system default' : '${v['name']} ${v['locale']} ${label(voiceQuality(v))}'}');
      }
    }
    b.writeln('\nInstalled voices (English and Spanish)');
    final list = [
      for (final v in _voices)
        if ((v['locale'] ?? '').toLowerCase().startsWith('en') || (v['locale'] ?? '').toLowerCase().startsWith('es')) v
    ]..sort((a, b) => '${a['locale']}${a['name']}'.compareTo('${b['locale']}${b['name']}'));
    for (final v in list) {
      b.writeln('${v['name']} | ${v['locale']} | ${label(voiceQuality(v))}${isPersonalVoice(v) ? ' | personal (not used)' : ''}');
    }
    if (list.isEmpty) b.writeln('(none reported)');
    final n = neural;
    if (n != null) {
      b.writeln('\nNatural voice (on this phone)');
      for (final v in NeuralVoices.all) {
        b.writeln('${v.id} ${v.name}: ${n.library.isInstalled(v) ? 'bundled' : 'MISSING from the app'}');
      }
      b.writeln(!_appleVoice
          ? 'The only voice the coaches speak with. A sentence it cannot speak stays on screen, with a notice.'
          : neuralSwitchedOff
              ? 'Switched off for this session after repeated problems (the phone voice is used).'
              : 'Used for a coach whose voice is installed; any sentence it cannot speak is spoken by the phone voice.');
    }
    return b.toString();
  }

  /// Whether [coach] has a Premium or Enhanced voice here (otherwise the chat suggests downloading one, once).
  bool hasNaturalVoice(Coach coach) => (voiceInUse(coach)?.quality ?? 0) >= qualityEnhanced;

  /// The voice last logged per coach and language, so a resume that re-reads the voices logs only a change.
  final Map<String, String> _logged = {};

  /// Reads the installed voices again (back from Settings after downloading a Premium voice): the next utterance
  /// uses the best one without restarting the app.
  Future<void> refreshVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return;
      _voices = <Map<String, String>>[
        for (final v in raw)
          if (v is Map) {for (final e in v.entries) '${e.key}': '${e.value}'},
      ];
      _chosen.clear();
    } catch (_) {}
  }

  Future<Map<String, String>?> _selectVoice(Coach coach, CoachLanguage language, int gen) async {
    final voice = _voiceFor(coach, language);
    if (voice != null && voice['name'] != null && voice['locale'] != null) {
      final selected = await _tts.setVoice({
        'name': voice['name']!,
        'locale': voice['locale']!,
        if (voice['identifier'] != null) 'identifier': voice['identifier']!,
      });
      if (gen != _generation) return null;
      if (selected != 0 && selected != false) return voice;
    }
    await _tts.setLanguage(language.locale);
    return null;
  }

  /// [text] (one piece of a reply) as spoken chunks. [replyLanguage] is the language of the reply so far.
  List<SpeechChunk> _chunksOf(String text, CoachLanguage replyLanguage) => _chunksOfText(text, replyLanguage);

  static List<SpeechChunk> _chunksOfText(String text, CoachLanguage replyLanguage) {
    final stripped = SpeechText.stripMarkup(text);
    final clean = stripped.split(RegExp(r'\n\s*\n')).map((paragraph) {
      final language = ReplyLanguage.detect(paragraph, fallback: replyLanguage);
      return SpeechText.normalize(paragraph, language);
    }).join('\n\n');
    return SpeechText.chunks(clean);
  }

  /// The reply being read aloud (by [speak] or [speakStreaming]).
  _ReplySpeech? _reply;

  @override
  Future<void> speak(String text, Coach coach) async {
    _reply?.cancel();
    final reply = _ReplySpeech(coach, ++_generation, null);
    _reply = reply;
    _addText(reply, text, done: true);
    await _startReply(reply);
  }

  @override
  Future<void> speakStreaming(String text, Coach coach, {required bool done, required Object key}) async {
    var reply = _reply;
    if (reply != null && identical(reply, _held) && reply.key == key && !reply.done) {
      // Paused by a possible barge-in: the text is queued; [resume] speaks it.
      _addText(reply, text, done: done);
      if (reply.resumePending && (reply.chunks.length > reply.heldAt || reply.done)) await resume();
      return;
    }
    if (reply != null && reply.key == key && (reply.gen != _generation || reply.done)) {
      // Stopped, replaced or already complete: never restarted from its first sentence.
      return;
    }
    if (reply == null || reply.key != key) {
      // Nothing of this reply can be spoken yet (no complete sentence, or only an emoji, a link or a stage
      // direction): wait. The reply starts with its first speakable chunk, so later text is never left unread.
      final next = _ReplySpeech(coach, _generation + 1, key);
      _addText(next, text, done: done);
      if (next.chunks.isEmpty) {
        if (done) {
          // The final reply has nothing speakable: it is over at once, so whenDone() reports it (true) instead of
          // an earlier, stopped reply, and the hands-free conversation listens again.
          _reply?.cancel();
          _generation = next.gen;
          _reply = next;
          next.end(true);
          _releaseChunk();
          _speaking.value = false;
          lipSync.end();
          await _stopEngines();
        }
        return;
      }
      _reply?.cancel();
      _generation = next.gen;
      _reply = next;
      await _startReply(next);
      return;
    }
    _addText(reply, text, done: done);
  }

  /// Adds the part of [text] (the whole reply so far) that is complete and not yet queued to [reply].
  void _addText(_ReplySpeech reply, String text, {required bool done}) {
    // The same normalization for the text so far and the final text, so they line up (startsWith below).
    final ready = done ? SpeechText.speakable(text) : SpeechText.streamingPrefix(text);
    if (ready.length > reply.consumed && ready.startsWith(reply.source)) {
      final piece = ready.substring(reply.consumed);
      final coach = reply.coach;
      // The reply's language so far: a coach answering in the other language is read in that language.
      final stripped = SpeechText.stripMarkup(ready);
      final replyLanguage = ReplyLanguage.detect(stripped, fallback: coach.language);
      final chunks = _chunksOf(piece, replyLanguage);
      if (chunks.isNotEmpty) {
        if (reply.chunks.isNotEmpty) {
          // The last queued chunk was the end of the text so far; now something follows it.
          final last = reply.chunks.removeLast();
          final gap = RegExp(r'^\s*').stringMatch(piece) ?? '';
          reply.chunks.add(SpeechChunk(last.text, SpeechText.streamGap(reply.source, gap)));
        }
        reply.chunks.addAll(chunks);
      }
      reply.source = ready;
    }
    reply.add(done: done);
    _preRenderUpcoming(reply);
  }

  void _preRenderUpcoming(_ReplySpeech reply) {
    final audio = _audio;
    final playing = reply.playing;
    final language = reply.playingLanguage;
    if (audio is! NeuralSpeechAudioBackend || reply.gen != _generation ||
        _audioGeneration != _generation || !reply.renderReady ||
        playing == null || language == null) {
      return;
    }
    var nextLanguage = language;
    for (var i = playing + 1; i < reply.chunks.length && i <= playing + NeuralSpeechAudioBackend.lookahead; i++) {
      final text = reply.chunks[i].text;
      nextLanguage = ReplyLanguage.detect(text, fallback: nextLanguage);
      audio.preRender(i, NeuralSpeechAudioBackend.voiceIdFor(reply.coach, nextLanguage), text);
    }
  }

  @override
  Future<bool> whenDone() => _reply?.finished ?? Future<bool>.value(true);

  Future<void> _startReply(_ReplySpeech reply) async {
    var continued = false;
    final owner = reply.gen;
    try {
      continued = await _beginReply(reply);
    } finally {
      // Ended before its sentence loop started (nothing to speak, stopped, or an engine error). A pause (and a resume
      // under a new generation) that landed while this start was still awaiting took the reply over: it is not over.
      if (!continued && reply.gen == owner && !identical(reply, _held)) reply.end(owner == _generation);
    }
  }

  /// Starts [reply]'s first chunk; true once the rest is handed to [_continueChunks], which ends the reply.
  Future<bool> _beginReply(_ReplySpeech reply) async {
    final gen = reply.gen;
    final chunks = reply.chunks;
    _releaseChunk();
    await _stopEngines();
    if (chunks.isEmpty || gen != _generation) return false;
    final coach = reply.coach;
    if (!_audioPathOn && _appleVoice) await _prepareAudioSession();
    if (gen != _generation) return false;
    final replyLanguage = ReplyLanguage.detect(SpeechText.stripMarkup(reply.source), fallback: coach.language);
    final language = ReplyLanguage.detect(chunks.first.text, fallback: replyLanguage);
    final voice = await _selectVoice(coach, language, gen);
    if (gen != _generation) return false;
    final profile = CoachVoiceProfile.of(coach);
    await _tts.setPitch(profile.pitch);
    await _tts.setSpeechRate(profile.rate);
    if (gen != _generation) return false;
    final started = _speakChunk(gen, reply, 0, voice, language, profile, coach);
    // Taken before awaiting: a short chunk can end before its start has been reported.
    final firstDone = _chunkDone;
    await started;
    unawaited(_continueChunks(gen, reply, coach, profile, voice, language, firstDone)
        .whenComplete(() {
      // A paused reply is not over: it goes on under a new generation ([resume]).
      if (reply.gen == gen) reply.end(gen == _generation);
    }));
    return true;
  }

  Future<void> _continueChunks(int gen, _ReplySpeech reply, Coach coach, CoachVoiceProfile profile,
      Map<String, String>? voice, CoachLanguage language, Completer<bool>? firstDone) async {
    var currentVoice = voice;
    var currentLanguage = language;
    var completer = firstDone;
    for (var i = 0;; i++) {
      final ok = completer == null ? false : await completer.future;
      if (!ok || gen != _generation) return;
      final waited = i + 1 >= reply.chunks.length;
      // Start the pause at actual playback completion, even if the next streamed
      // sentence has not arrived. Do not stack a second pause on a late sentence.
      final gap = reply.chunks[i].pause;
      final neuralPause = _audio is NeuralSpeechAudioBackend && _audioGeneration == gen && (!waited || !reply.done)
          ? pauseFor(gap == Duration.zero || gap == SpeechText.sentencePause
              ? NeuralSpeechAudioBackend.sentencePause
              : gap)
          : null;
      if (!await reply.waitFor(i + 1)) {
        // The reply ended with the chunk just spoken.
        if (gen == _generation) {
          _speaking.value = false;
          lipSync.end();
        }
        return;
      }
      if (gen != _generation) return;
      if (neuralPause != null) {
        await neuralPause;
      } else if (!waited) {
        await pauseFor(gap);
      }
      if (gen != _generation) return;
      final nextLanguage = ReplyLanguage.detect(reply.chunks[i + 1].text, fallback: currentLanguage);
      if (nextLanguage != currentLanguage) {
        currentVoice = await _selectVoice(coach, nextLanguage, gen);
        if (gen != _generation) return;
        currentLanguage = nextLanguage;
      }
      final started = _speakChunk(gen, reply, i + 1, currentVoice, currentLanguage, profile, coach);
      completer = _chunkDone;
      await started;
    }
  }

  /// Starts chunk [i] (returns once it has been handed to the synthesizer;
  /// its end arrives through [_chunkEnded]).
  Future<void> _speakChunk(int gen, _ReplySpeech reply, int i, Map<String, String>? voice, CoachLanguage language,
      CoachVoiceProfile profile, Coach coach) async {
    final text = reply.chunks[i].text;
    reply.renderReady = false;
    reply.playing = i;
    reply.playingLanguage = language;
    // Unknown while a streamed reply is still arriving: the speaking state then stays on until it ends.
    _lastChunk = reply.done && i == reply.chunks.length - 1;
    _chunkDone = Completer<bool>();
    lipSync.begin(text, language, rate: profile.rate);
    Future<void> viaTts({bool keepGoing = false, bool notice = true}) async {
      if (gen != _generation) return;
      if (!_appleVoice) {
        // Supertonic only: nothing else reads the sentence.
        _unspoken(keepGoing: keepGoing, notice: notice);
        return;
      }
      // The neural player must not release the audio session while the Apple voice is speaking.
      final yielding = _audio;
      if (yielding is NeuralSpeechAudioBackend) unawaited(yielding.yieldSession());
      await _prepareAudioSession();
      if (gen != _generation) return;
      // Canceled neural audio may have already sent its loudness timeline.
      // Apple speech needs a fresh plan tied to Apple's own word callbacks.
      lipSync.begin(text, language, rate: profile.rate);
      _ttsGeneration = gen;
      await _tts.speak(text);
    }

    // The neural voice speaks only when this coach's voice pack is on the device; otherwise the Apple voice does.
    final neuralNow = _audio;
    var neuralMissing = neuralNow is NeuralSpeechAudioBackend && !neuralNow.canSpeak(coach, language);
    if (neuralNow is NeuralSpeechAudioBackend && !neuralMissing) {
      // Immediate responses: a sentence whose model is not in memory yet is spoken by the Apple voice at once (no
      // waiting for a load); the model loads in the background, once, and the next sentence is neural.
      final id = NeuralSpeechAudioBackend.voiceIdFor(coach, language);
      if (!neuralNow.isWarm(id) && _appleVoice) {
        neuralNow.warmInBackground(id);
        neuralMissing = true;
      }
    }
    if (_audioPathOn && !neuralMissing) {
      _audioGeneration = gen;
      _fallback = ({bool notice = true}) => viaTts(keepGoing: true, notice: notice);
      _audioEndWatchdog?.cancel();
      _audioClock
        ..stop()
        ..reset();
      _audioLatency = 0;
      _audioKnownEnd = 0;
      // Nothing heard within the timeout (a silent failure): fall back. The native path sends the Apple voice
      // identifier, the on-device voice its own voice id.
      final audio = _audio!;
      final isNeural = audio is NeuralSpeechAudioBackend;
      _audioWatchdog?.cancel();
      final budget = !isNeural
          ? audioStartTimeout
          : _appleVoice
              ? neuralStartTimeout
              : (audio.isWarm(NeuralSpeechAudioBackend.voiceIdFor(coach, language)) ? neuralSoloStartTimeout : neuralSoloColdTimeout);
      _audioWatchdog = Timer(budget, () {
        if (_audioGeneration == _generation && _fallback != null) _audioFailure(replay: true, timeout: true);
      });
      try {
        if (isNeural) {
          await audio.speak(
            text: text,
            voice: NeuralSpeechAudioBackend.voiceIdFor(coach, language),
            language: language.locale,
            rate: profile.rate,
            pitch: profile.pitch,
            chunkIndex: i,
          );
        } else {
          await audio.speak(
            text: text,
            voice: voice?['identifier'],
            language: voice?['locale'] ?? language.locale,
            rate: profile.rate,
            pitch: profile.pitch,
          );
        }
        return;
      } catch (_) {
        // No native channel (MissingPluginException) or it refused: use
        // flutter_tts from now on.
        if (gen != _generation) return;
        _audioWatchdog?.cancel();
        _markAudioFailed();
        _fallback = null;
      }
    }
    await viaTts();
  }

  /// The native path failed: stop it, clear the speaking state, and (when
  /// nothing was heard yet) speak the same reply through flutter_tts. After
  /// an error the native path stays off for the session; after a start
  /// timeout only this reply falls back, unless it happens twice in a row.
  void _audioFailure({required bool replay, bool timeout = false, bool countMiss = true, bool notice = true}) {
    _audioWatchdog?.cancel();
    _audioEndWatchdog?.cancel();
    // Late events of this attempt (a "start" after the timeout) are ignored.
    _audioGeneration = -1;
    if (timeout || _neural) {
      // A neural sentence that was late or failed is spoken by the Apple voice; only repeated render/play misses
      // switch it off (a cold model load or a sentence with nothing to say is not a miss).
      if (countMiss) {
        _startTimeouts++;
        if (_startTimeouts >= (_audioEverStarted ? maxStartTimeouts : maxColdStartTimeouts)) _markAudioFailed();
      }
    } else {
      _markAudioFailed();
    }
    _speaking.value = false;
    lipSync.end();
    final fallback = _fallback;
    _fallback = null;
    if (replay && fallback != null) {
      unawaited(_audio?.stop().catchError((Object _) {}));
      fallback(notice: notice); // the chunk's end then arrives from flutter_tts (or at once, with no Apple voice)
    } else {
      if (!_appleVoice && notice) voiceUnavailable.value = true;
      _releaseChunk(); // nothing more is spoken
    }
  }

  Future<void> _stopAudio() async {
    try {
      await _audio?.stop();
    } catch (_) {
      _markAudioFailed();
    }
  }

  bool _sessionKeptOpen = false;

  /// Configures the iOS audio session only when the coach is about to speak:
  /// playback (no recording, so never a microphone prompt) that ducks and
  /// mixes with the user's own audio instead of stopping it. flutter_tts
  /// deactivates the session again when the utterance finishes. Set before
  /// every utterance, since speech recognition changes the category.
  Future<void> _prepareAudioSession() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      if (DeviceSpeechService.audioSessionShared) {
        // Hands-free: the microphone is open (AI LIVE duplex listener, voice-processing I/O). The coach speaks inside
        // that session; flutter_tts must neither change its category nor deactivate it when an utterance ends.
        await _tts.autoStopSharedSession(false);
        _sessionKeptOpen = true;
        return;
      }
      if (_sessionKeptOpen) {
        await _tts.autoStopSharedSession(true);
        _sessionKeptOpen = false;
      }
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        [
          IosTextToSpeechAudioCategoryOptions.mixWithOthers,
          IosTextToSpeechAudioCategoryOptions.duckOthers,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
        ],
        IosTextToSpeechAudioMode.spokenAudio,
      );
      await _tts.setSharedInstance(true);
    } catch (_) {
      // Speaking still works with the system's default session.
    }
  }

  /// The longest a native stop may take. On an iPhone the speech engine can fail to report that it stopped; an
  /// unbounded wait left the send button, the talk button and the next reply waiting for ever.
  static const engineStopWait = Duration(milliseconds: 1200);

  /// Stops the native audio path and flutter_tts together (not one after the other, so one that hangs cannot keep the
  /// other speaking), each bounded by [engineStopWait]. Errors are ignored: a stop that fails has nothing left to stop.
  Future<void> _stopEngines() => Future.wait([
        if (_audioPathOn) _stopAudio(),
        Future<void>(() => _tts.stop()),
      ].map((f) => f.timeout(engineStopWait, onTimeout: () {}).catchError((_) {})));

  /// The reply [pause] silenced (null when none), and where it goes on.
  _ReplySpeech? _held;

  @override
  String get speakingNow {
    final reply = _reply;
    if (reply == null || reply.isOver) return '';
    final i = identical(reply, _held) ? reply.heldAt : (reply.playing ?? 0);
    return [for (var k = i; k <= i + 1 && k < reply.chunks.length; k++) reply.chunks[k].text].join(' ');
  }

  @override
  Future<bool> pause() async {
    final reply = _reply;
    if (reply == null || reply.isOver || reply.canceled || reply.gen != _generation) return false;
    _held = reply;
    // The sentence is said again from its start only when it was cut off mid-speech; between two sentences the next one
    // is where she goes on.
    final playing = reply.playing;
    final midSpeech = _chunkDone != null && !_chunkDone!.isCompleted;
    reply.heldAt = playing == null ? 0 : (midSpeech ? playing : playing + 1);
    reply.gen = -1; // the running sequencer no longer owns the reply and must not end it
    _generation++; // silences it: every late audio event and chunk of the old generation is ignored
    _releaseChunk();
    _fallback = null;
    _audioWatchdog?.cancel();
    _audioEndWatchdog?.cancel();
    _speaking.value = false;
    lipSync.end();
    await _stopEngines();
    return true;
  }

  @override
  Future<void> resume() async {
    final reply = _held;
    _held = null;
    if (reply == null || reply.canceled || !identical(reply, _reply)) return;
    if (reply.chunks.length <= reply.heldAt) {
      // Everything queued was already said. The rest of a streamed reply is spoken when it arrives.
      if (reply.done) {
        reply.end(true);
      } else {
        reply.resumePending = true;
        _held = reply;
      }
      return;
    }
    reply.resumePending = false;
    // The sentence that was cut off is spoken again from its start; the queued ones follow.
    reply.chunks.removeRange(0, reply.heldAt);
    reply.playing = null;
    reply.gen = ++_generation;
    await _startReply(reply);
  }

  @override
  Future<void> stop() async {
    _generation++;
    _held = null;
    _reply?.cancel(); // wakes a sequencer waiting for more of a streamed reply
    _releaseChunk();
    _fallback = null;
    _audioWatchdog?.cancel();
    _audioEndWatchdog?.cancel();
    // The state is final before anything is awaited, so a stop that completes late cannot end a reply started since.
    _speaking.value = false;
    lipSync.end();
    await _stopEngines();
  }
}

/// One reply being read aloud: its chunks so far, and whether more may come (a streamed reply).
class _ReplySpeech {
  _ReplySpeech(this.coach, this.gen, this.key);

  final Coach coach;

  /// The generation that owns this reply; -1 while it is paused.
  int gen;

  /// The chunk that was playing when the reply was paused.
  int heldAt = 0;

  /// Resumed with nothing queued yet: speaks as soon as the next chunk of the streamed reply arrives.
  bool resumePending = false;
  bool get isOver => _finished.isCompleted;

  /// The message being read ([DeviceVoiceService.speakStreaming]); null for [DeviceVoiceService.speak].
  final Object? key;
  final chunks = <SpeechChunk>[];

  /// The reply text already cut into [chunks].
  String source = '';
  int get consumed => source.length;
  bool done = false;

  /// The chunk playing now.
  int? playing;
  CoachLanguage? playingLanguage;
  bool renderReady = false;
  Completer<void>? _more;

  /// More chunks (or the end) arrived: wakes [waitFor].
  void add({required bool done}) {
    if (done) this.done = true;
    final more = _more;
    _more = null;
    if (more != null && !more.isCompleted) more.complete();
  }

  /// Waits until chunk [i] exists (true) or the reply ended without it (false). Also returns when the reply is
  /// stopped; the caller then checks its generation.
  Future<bool> waitFor(int i) async {
    while (i >= chunks.length) {
      if (done || canceled) return false;
      await (_more ??= Completer<void>()).future;
    }
    return true;
  }

  /// Stopped: a waiting sequencer returns.
  bool canceled = false;
  void cancel() {
    canceled = true;
    add(done: false);
    end(false);
  }

  final _finished = Completer<bool>();

  /// See [VoiceService.whenDone].
  Future<bool> get finished => _finished.future;

  /// The reply is over: [spokenToTheEnd] false when it was stopped or replaced.
  void end(bool spokenToTheEnd) {
    if (!_finished.isCompleted) _finished.complete(spokenToTheEnd && !canceled);
  }
}
