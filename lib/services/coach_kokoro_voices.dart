import 'package:flutter/foundation.dart';

/// One coach's Kokoro voice: the preset sent to the renderer (and used for the bundled clips), its speed, and whether
/// the owner has approved it after listening.
@immutable
class CoachKokoroVoice {
  const CoachKokoroVoice({required this.voice, required this.speed, required this.approved, this.approvedSample});

  /// Kokoro v1.0 voice preset (voices-v1.0.bin).
  final String voice;

  /// Kokoro speed. Null falls back to the older rate-derived speed (KokoroSpeechAudioBackend.speedFor).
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
/// Ava is approved by the owner (af_heart, speed 1.0). Ethan, Sofía and Diego use the recommended picks from the
/// four-coach listening page (same engine and settings): am_michael 1.0, ef_dora 0.9 and em_alex 0.9. They are not
/// marked approved until the owner confirms them by ear. To change a coach: edit its one line below, then rerun
/// tool/tts/render_bundled_clips.py (and add a new preset to backend/kokoro/server.mjs's allowlist).
class CoachKokoroVoices {
  CoachKokoroVoices._();

  static const avaVoice = 'af_heart';
  static const ethanVoice = 'am_michael';
  static const sofiaVoice = 'ef_dora';
  static const diegoVoice = 'em_alex';

  static const ava = CoachKokoroVoice(
      voice: avaVoice, speed: 1.0, approved: true, approvedSample: 'kokoro-int8_af_heart_ava_greeting.m4a');
  // Recommended (four-coach page): American male, mid-low, clear and steady.
  static const ethan = CoachKokoroVoice(voice: ethanVoice, speed: 1.0, approved: false);
  // Recommended (four-coach page): Latin American Spanish female, warm; 0.9 keeps it unhurried.
  static const sofia = CoachKokoroVoice(voice: sofiaVoice, speed: 0.9, approved: false);
  // Recommended (four-coach page): Latin American Spanish male, calm; 0.9 keeps it unhurried.
  static const diego = CoachKokoroVoice(voice: diegoVoice, speed: 0.9, approved: false);

  static const Map<String, CoachKokoroVoice> byCoach = {'ava': ava, 'ethan': ethan, 'sofia': sofia, 'diego': diego};

  /// The fixed speed of [voice] from this map, else null.
  static double? speedOfVoice(String? voice) {
    for (final v in byCoach.values) {
      if (v.voice == voice) return v.speed;
    }
    return null;
  }
}
