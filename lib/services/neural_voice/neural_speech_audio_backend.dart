import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../avatar/speech_audio.dart';
import '../../models/coach.dart';
import 'neural_synth.dart';
import 'neural_voice_library.dart';
import 'neural_voices.dart';
import 'pcm_player.dart';
import 'speech_text.dart';

/// A sentence the on-device neural voice could not speak.
class NeuralSpeechError extends SpeechAudioError {
  const NeuralSpeechError(super.message, {super.started, this.countsAsMiss = true, this.nothingToSay = false});
  final bool countsAsMiss;

  /// The sentence had nothing to pronounce (an emoji, only symbols): no voice was needed, so no notice is shown.
  final bool nothingToSay;
}

typedef _SentenceRender = ({NeuralAudio? audio, int milliseconds, NeuralSpeechError? error});

/// Renders at most one sentence ahead. Only [speak] starts audio or publishes
/// avatar events, so pre-rendering never changes ownership of the audio session.
class NeuralSpeechAudioBackend with WidgetsBindingObserver implements SpeechAudioBackend {
  NeuralSpeechAudioBackend({
    required this.library,
    required NeuralSynth synth,
    required PcmPlayer player,
    required bool Function() keepSession,
  })  : _synth = synth,
        _player = player,
        _keepSession = keepSession {
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {} // no binding (a plain Dart run)
  }

  /// The voice models inside the app.
  final NeuralVoiceLibrary library;
  final NeuralSynth _synth;
  final PcmPlayer _player;
  final bool Function() _keepSession;
  final _events = StreamController<SpeechAudioEvent>.broadcast();
  int _gen = 0;
  String? _lastVoice;
  ({String voice, String text, Future<_SentenceRender> render})? _next;
  int _renderEpoch = 0;
  Stopwatch? _sinceCompletion;

  /// Time from PCM start acknowledgement to the player's completion callback.
  int? lastPlaybackMillis;

  /// Time from the previous normal completion to the next start acknowledgement.
  int? lastGapMillis;

  /// Seconds to render one second of speech for the latest sentence (real-time factor; below 1 is faster than
  /// real time) and the milliseconds it took, for diagnostics. Null before the first sentence.
  double? lastRealTimeFactor;
  int? lastRenderMillis;

  @override
  Stream<SpeechAudioEvent> get events => _events.stream;

  /// Free the model when the system is short of memory (it is loaded again on the next sentence; that sentence is
  /// spoken by the Apple voice if the load is slow).
  @override
  void didHaveMemoryPressure() {
    _warming.clear();
    _clearPrefetch();
    unawaited(_synth.unloadAll());
  }

  /// Whether [voiceId]'s model is in memory: a sentence then starts fast, and gets the short (2.5 s) budget.
  bool isWarm(String voiceId) => _synth.isLoaded(voiceId);

  /// The Apple voice is about to speak: the player must not release the audio session under it.
  Future<void> yieldSession() => _player.yieldSession();

  /// True when [coach] speaking [language] has its neural voice on the device. Anything else is spoken by Apple.
  bool canSpeak(Coach coach, CoachLanguage language) => library.isInstalled(NeuralVoices.forCoach(coach, language));

  /// The voice id [DeviceVoiceService] sends in `speak(voice:)`.
  static String voiceIdFor(Coach coach, CoachLanguage language) => NeuralVoices.forCoach(coach, language).id;

  /// Loads the voice used last (or the first installed one) so the first sentence of the conversation does not pay
  /// for the model load. Cheap when it is loaded already.
  final _warming = <String>{};

  /// Starts loading [voiceId]'s model in the background, once (not per sentence). The sentence that found the model
  /// cold is spoken by the Apple voice at once; the neural voice takes over from the next sentence.
  void warmInBackground(String voiceId) {
    final voice = NeuralVoices.byId(voiceId);
    if (voice == null || _synth.isLoaded(voiceId) || !_warming.add(voiceId)) return;
    final paths = library.pathsOf(voice);
    if (paths == null) {
      _warming.remove(voiceId);
      return;
    }
    unawaited(_synth.load(voice, paths).whenComplete(() => _warming.remove(voiceId)));
  }

  Future<void> warmUp() async {
    final voice = NeuralVoices.byId(_lastVoice) ??
        NeuralVoices.all.cast<NeuralVoice?>().firstWhere((v) => library.isInstalled(v!), orElse: () => null);
    if (voice == null || _synth.isLoaded(voice.id)) return;
    final paths = library.pathsOf(voice);
    if (paths != null) await _synth.load(voice, paths);
  }

  void preRenderNext(String voice, String text) {
    if (_next != null) return;
    final model = NeuralVoices.byId(voice);
    if (model == null || !_synth.isLoaded(voice) || !library.isInstalled(model)) return;
    _next = (voice: voice, text: text, render: _render(model, text, _renderEpoch));
  }

  void _clearPrefetch() {
    _next = null;
    _renderEpoch++;
  }

  @override
  Future<void> speak({required String text, String? voice, required String language, required double rate, required double pitch}) async {
    final gen = ++_gen;
    _lastVoice = voice;
    final next = _next;
    _next = null;
    final render = next != null && next.voice == voice && next.text == text
        ? next.render
        : _render(NeuralVoices.byId(voice), text, _renderEpoch);
    unawaited(_run(gen, render));
  }

  @override
  Future<void> stop() async {
    _gen++;
    _clearPrefetch();
    _sinceCompletion = null;
    await _player.stop();
  }

  void _emit(int gen, SpeechAudioEvent e) {
    if (gen == _gen && !_events.isClosed) _events.add(e);
  }

  Future<_SentenceRender> _render(NeuralVoice? voice, String text, int epoch) async {
    _SentenceRender failed(NeuralSpeechError error) => (audio: null, milliseconds: 0, error: error);
    try {
      final paths = voice == null ? null : library.pathsOf(voice);
      if (voice == null || paths == null) {
        return failed(const NeuralSpeechError('neural voice is not installed', countsAsMiss: false));
      }
      final spoken = NeuralSpeechText.prepare(text);
      if (spoken.isEmpty) {
        return failed(const NeuralSpeechError('nothing speakable', countsAsMiss: false, nothingToSay: true));
      }
      if (!_synth.isLoaded(voice.id) && !await _synth.load(voice, paths)) {
        return failed(const NeuralSpeechError('neural voice could not be loaded', countsAsMiss: false));
      }
      if (epoch != _renderEpoch) {
        return failed(const NeuralSpeechError('neural render canceled', countsAsMiss: false));
      }
      final clock = Stopwatch()..start();
      final rendered = await _synth.synthesize(voice, text: spoken);
      clock.stop();
      if (rendered == null) {
        return failed(NeuralSpeechError('neural voice failed to render', countsAsMiss: _synth.isLoaded(voice.id)));
      }
      if (rendered.samples.isEmpty) {
        return failed(const NeuralSpeechError('neural voice made no audio', countsAsMiss: false));
      }
      return (
        audio: NeuralAudio(atSpeakingLevel(rendered.samples), rendered.sampleRate),
        milliseconds: clock.elapsedMilliseconds,
        error: null,
      );
    } catch (e) {
      return failed(NeuralSpeechError('$e'));
    }
  }

  Future<void> _run(int gen, Future<_SentenceRender> render) async {
    var started = false;
    try {
      final result = await render;
      if (gen != _gen) return;
      if (result.error case final error?) return _emit(gen, error);
      final audio = result.audio!;
      lastRenderMillis = result.milliseconds;
      lastRealTimeFactor = audio.seconds == 0 ? null : result.milliseconds / 1000 / audio.seconds;

      final hop = math.max(1, (audio.sampleRate * 0.01).round());
      _emit(gen, SpeechAudioLevels(0, hop / audio.sampleRate, levelsOf(audio.samples, hop)));
      _emit(gen, const SpeechAudioSynthesized());

      final playback = await _player.play(audio.samples, audio.sampleRate, keepSession: _keepSession());
      // stop() already told the player to stop. A late acknowledgement must not stop newer audio.
      if (gen != _gen) return;
      lastGapMillis = _sinceCompletion?.elapsedMilliseconds;
      _sinceCompletion = null;
      started = true;
      _emit(gen, SpeechAudioStarted(latency: playback.latency));
      final completed = await playback.finished;
      if (gen != _gen) return;
      lastPlaybackMillis = playback.elapsed.inMilliseconds;
      if (completed) _sinceCompletion = Stopwatch()..start();
      debugPrint('DateWise neural playback: synthesis=$lastRenderMillis ms, '
          'playback=$lastPlaybackMillis ms, previous gap=$lastGapMillis ms, completed=$completed');
      _emit(gen, SpeechAudioDone(interrupted: !completed));
    } catch (e) {
      _emit(gen, NeuralSpeechError('$e', started: started));
    }
  }

  /// The model's output is quiet: brought up to a normal speaking level (peak 0.9, at most four times louder) without
  /// clipping, the same rule as the web preview the owner approved.
  @visibleForTesting
  static Float32List atSpeakingLevel(Float32List samples) {
    var peak = 0.0;
    for (final s in samples) {
      if (s.abs() > peak) peak = s.abs();
    }
    if (peak <= 0) return samples;
    final gain = math.min(4.0, 0.9 / peak);
    final out = Float32List(samples.length);
    for (var i = 0; i < samples.length; i++) {
      out[i] = samples[i] * gain;
    }
    return out;
  }

  /// RMS loudness of [samples], one value per [hop] samples (what the avatar's jaw follows).
  @visibleForTesting
  static List<double> levelsOf(Float32List samples, int hop) {
    final out = <double>[];
    for (var i = 0; i < samples.length; i += hop) {
      final end = math.min(samples.length, i + hop);
      var sum = 0.0;
      for (var k = i; k < end; k++) {
        sum += samples[k] * samples[k];
      }
      out.add(math.sqrt(sum / (end - i)));
    }
    return out;
  }

  Future<void> dispose() async {
    _gen++;
    _clearPrefetch();
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    await _synth.dispose();
    await _events.close();
  }
}
