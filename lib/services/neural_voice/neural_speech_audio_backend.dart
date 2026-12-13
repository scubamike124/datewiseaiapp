import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../avatar/speech_audio.dart';
import '../../models/coach.dart';
import 'english_text.dart';
import 'neural_synth.dart';
import 'neural_voice_library.dart';
import 'neural_voices.dart';
import 'pcm_player.dart';
import 'spanish_phonemizer.dart';

/// The on-device neural voice, behind the same [SpeechAudioBackend] contract as the other speech-audio paths, so
/// [DeviceVoiceService], the lip-sync driver, the sentence sequencer and barge-in are unchanged.
///
/// One sentence at a time: render it (a few hundred milliseconds), send its measured loudness to the avatar, play it.
/// The service gives each sentence a start budget ([DeviceVoiceService.neuralStartTimeout], 2.5 s); a sentence whose
/// voice is missing, not ready in time or failed is spoken by the Apple voice instead, one sentence at a time.
///
/// Audio plays through the app's existing audio session ([PcmPlayer] never changes its category when [keepSession]
/// says the hands-free microphone owns it), so there is still exactly one microphone engine.
class NeuralSpeechAudioBackend implements SpeechAudioBackend {
  NeuralSpeechAudioBackend({
    required this.library,
    required NeuralSynth synth,
    required PcmPlayer player,
    required bool Function() keepSession,
  })  : _synth = synth,
        _player = player,
        _keepSession = keepSession;

  /// The voice packs on this device (the Settings card downloads into it).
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

  /// True when [coach] speaking [language] has its neural voice on the device. Anything else is spoken by Apple.
  bool canSpeak(Coach coach, CoachLanguage language) => library.isInstalled(NeuralVoices.forCoach(coach, language));

  /// The voice id [DeviceVoiceService] sends in `speak(voice:)`.
  static String voiceIdFor(Coach coach, CoachLanguage language) => NeuralVoices.forCoach(coach, language).id;

  /// Loads the voice used last (or the first installed one) so the first sentence of the conversation does not pay
  /// for the model load. Cheap when it is loaded already.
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
      if (voice == null || paths == null) return _emit(gen, const SpeechAudioError('neural voice is not installed'));
      final clock = Stopwatch()..start();
      if (!await _synth.load(voice, paths)) return _emit(gen, const SpeechAudioError('neural voice could not be loaded'));
      if (gen != _gen) return;
      final spanish = voice.language == CoachLanguage.es;
      final audio = await _synth.synthesize(
        voice,
        text: spanish ? '' : EnglishText.prepare(text),
        phonemes: spanish ? SpanishPhonemizer.phonemize(text) : null,
      );
      if (gen != _gen) return;
      if (audio == null || audio.samples.isEmpty) return _emit(gen, const SpeechAudioError('neural voice made no audio'));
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
      _emit(gen, SpeechAudioError('$e', started: started));
    }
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
    await _synth.dispose();
    await _events.close();
  }
}
