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

/// The on-device neural voice, behind the same [SpeechAudioBackend] contract as the other speech-audio paths, so
/// [DeviceVoiceService], the lip-sync driver, the sentence sequencer and barge-in are unchanged.
///
/// One sentence at a time: render it (a few hundred milliseconds), send its measured loudness to the avatar, play it.
/// The service gives each sentence a start budget ([DeviceVoiceService.neuralStartTimeout], 2.5 s); a sentence whose
/// voice is missing, not ready in time or failed is spoken by the Apple voice instead, one sentence at a time.
///
/// Audio plays through the app's existing audio session ([PcmPlayer] never changes its category when [keepSession]
/// says the hands-free microphone owns it), so there is still exactly one microphone engine.
/// A sentence the neural voice could not speak. [countsAsMiss] is false when it was not the voice's fault (a cold model
/// that was still loading, or nothing speakable such as an emoji): the Apple voice speaks that sentence and the neural
/// voice is not marked as failing.
class NeuralSpeechError extends SpeechAudioError {
  const NeuralSpeechError(super.message, {super.started, this.countsAsMiss = true, this.nothingToSay = false});
  final bool countsAsMiss;

  /// The sentence had nothing to pronounce (an emoji, only symbols): no voice was needed, so no notice is shown.
  final bool nothingToSay;
}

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

  @override
  Future<void> speak({required String text, String? voice, required String language, required double rate, required double pitch}) async {
    final gen = ++_gen;
    _lastVoice = voice;
    unawaited(_run(gen, NeuralVoices.byId(voice), text));
  }

  @override
  Future<void> stop() async {
    _gen++;
    await _player.stop();
  }

  void _emit(int gen, SpeechAudioEvent e) {
    if (gen == _gen && !_events.isClosed) _events.add(e);
  }

  Future<void> _run(int gen, NeuralVoice? voice, String text) async {
    var started = false;
    try {
      final paths = voice == null ? null : library.pathsOf(voice);
      if (voice == null || paths == null) {
        return _emit(gen, const NeuralSpeechError('neural voice is not installed', countsAsMiss: false));
      }
      final spoken = NeuralSpeechText.prepare(text);
      // Nothing to say (an emoji, only symbols): the Apple voice handles the sentence; this is not a failure.
      if (spoken.isEmpty) {
        return _emit(gen, const NeuralSpeechError('nothing speakable', countsAsMiss: false, nothingToSay: true));
      }
      final clock = Stopwatch()..start();
      final cold = !_synth.isLoaded(voice.id);
      if (!await _synth.load(voice, paths)) {
        // A load that fails or is slow is the cold start, not a render failure: it is counted only when warm.
        return _emit(gen, NeuralSpeechError('neural voice could not be loaded', countsAsMiss: !cold));
      }
      if (gen != _gen) return;
      final rendered = await _synth.synthesize(voice, text: spoken);
      if (gen != _gen) return;
      // Null because the model was unloaded or replaced meanwhile (memory warning, another voice) is not a failure.
      if (rendered == null) return _emit(gen, NeuralSpeechError('neural voice failed to render', countsAsMiss: _synth.isLoaded(voice.id)));
      final audio = NeuralAudio(atSpeakingLevel(rendered.samples), rendered.sampleRate);
      if (audio.samples.isEmpty) return _emit(gen, const NeuralSpeechError('neural voice made no audio', countsAsMiss: false));
      lastRenderMillis = clock.elapsedMilliseconds;
      lastRealTimeFactor = audio.seconds == 0 ? null : clock.elapsedMilliseconds / 1000 / audio.seconds;
      debugPrint('DateWise neural voice ${voice.id}: $lastRenderMillis ms for ${audio.seconds.toStringAsFixed(2)} s of speech');

      final hop = math.max(1, (audio.sampleRate * 0.01).round());
      _emit(gen, SpeechAudioLevels(0, hop / audio.sampleRate, levelsOf(audio.samples, hop)));
      _emit(gen, const SpeechAudioSynthesized());

      final playback = await _player.play(audio.samples, audio.sampleRate, keepSession: _keepSession());
      if (gen != _gen) {
        unawaited(_player.stop());
        return;
      }
      started = true;
      _emit(gen, SpeechAudioStarted(latency: playback.latency));
      final completed = await playback.finished;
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
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    await _synth.dispose();
    await _events.close();
  }
}
