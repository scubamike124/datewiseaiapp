import 'package:flutter/foundation.dart';

/// One coach's Kokoro voice: the preset sent to the renderer (and used for the bundled clips), its speed, and whether
/// the owner has approved it after listening.
@immutable
class CoachKokoroVoice {
  const CoachKokoroVoice({required this.voice, required this.speed, required this.approved, this.approvedSample});

  /// Kokoro v1.0 voice preset (voices-v1.0.bin).
  final String voice;

  /// Kokoro speed. Null keeps the older rate-derived speed (KokoroSpeechAudioBackend.speedFor) until the owner approves
  /// a voice for this coach.
  final double? speed;

  /// True once the owner approved this exact voice from a sample.
  final bool approved;

  /// The sample the owner approved (engine and settings are in tool/tts/render_bundled_clips.py).
  final String? approvedSample;
}

/// The per-coach Kokoro voice map: the one place to change a coach's voice.
///
/// Engine and settings are fixed for every coach and match the sample the owner approved for Ava: kokoro-onnx 0.6.1,
/// kokoro-v1.0.int8.onnx (sha256 6e742170...406cb), voices-v1.0.bin (sha256 bca610b8...f1fbf7d), espeak-ng phonemizer
/// (en-us / es-419), 24 kHz mono, one request per sentence, 380 ms between sentences.
///
/// Ava is approved (af_heart, speed 1.0). Ethan, Sofía and Diego are PLACEHOLDERS (their current presets, unchanged)
/// until the owner approves their samples: then each becomes a one-line change here, plus rerunning
/// tool/tts/render_bundled_clips.py for their bundled clips.
class CoachKokoroVoices {
  CoachKokoroVoices._();

  static const avaVoice = 'af_heart';
  static const ethanVoice = 'am_michael'; // PLACEHOLDER
  static const sofiaVoice = 'ef_dora'; // PLACEHOLDER
  static const diegoVoice = 'em_alex'; // PLACEHOLDER

  static const ava = CoachKokoroVoice(
      voice: avaVoice, speed: 1.0, approved: true, approvedSample: 'kokoro-int8_af_heart_ava_greeting.m4a');
  // PLACEHOLDER: not approved yet (sample pending owner review).
  static const ethan = CoachKokoroVoice(voice: ethanVoice, speed: null, approved: false);
  // PLACEHOLDER: not approved yet (sample pending owner review).
  static const sofia = CoachKokoroVoice(voice: sofiaVoice, speed: null, approved: false);
  // PLACEHOLDER: not approved yet (sample pending owner review).
  static const diego = CoachKokoroVoice(voice: diegoVoice, speed: null, approved: false);

  static const Map<String, CoachKokoroVoice> byCoach = {'ava': ava, 'ethan': ethan, 'sofia': sofia, 'diego': diego};

  /// The fixed speed of [voice] when its coach's voice is approved, else null.
  static double? speedOfVoice(String? voice) {
    for (final v in byCoach.values) {
      if (v.voice == voice) return v.speed;
    }
    return null;
  }
}
