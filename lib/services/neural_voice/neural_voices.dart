import 'package:flutter/foundation.dart';

import '../../models/coach.dart';

/// The one voice model every coach speaks with: Supertonic 3 (Supertone Inc.; program MIT, model OpenRAIL-M), run on
/// the phone by sherpa-onnx. The pack is bundled inside the app (`assets/voices/supertonic-3`):
/// `tool/voices/fetch_voices.py` fetches it over HTTPS at build time and checks it against the pinned SHA-256 and size
/// below; nothing is downloaded on the phone.
///
/// The pack is the publisher's model and its ten built-in voices as packaged by the sherpa-onnx project (the two large
/// parts stored as 8-bit numbers, which makes the app about 250 MB smaller). The voice data inside it was compared with
/// the publisher's files and is identical (docs/voice/NEURAL_VOICE.md).
class NeuralPack {
  NeuralPack._();

  /// The folder under `assets/voices` that holds the files.
  static const folder = 'supertonic-3';

  static const archiveUrl =
      'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2';
  static const archiveSha256 = '82fa96f91c4ef8abaae3a14a3f4153facf88bed821d1f7331cec2700f432c427';
  static const archiveBytes = 128774318;

  static const durationPredictor = 'duration_predictor.int8.onnx';
  static const textEncoder = 'text_encoder.int8.onnx';
  static const vectorEstimator = 'vector_estimator.int8.onnx';
  static const vocoder = 'vocoder.int8.onnx';
  static const ttsJson = 'tts.json';
  static const unicodeIndexer = 'unicode_indexer.bin';
  static const voiceStyle = 'voice.bin';

  /// Every file the model needs, as named inside the pack.
  static const files = [durationPredictor, textEncoder, vectorEstimator, vocoder, ttsJson, unicodeIndexer, voiceStyle];

  /// Quality steps per sentence: the publisher's default, the setting of the samples the owner approved.
  static const steps = 8;

  static const license = 'Supertonic 3 by Supertone Inc.: program MIT License, model and built-in voices BigScience Open RAIL-M License';
}

/// One coach voice: a built-in voice of the Supertonic 3 model and the language it reads.
@immutable
class NeuralVoice {
  const NeuralVoice({
    required this.id,
    required this.language,
    required this.gender,
    required this.style,
    required this.speakerId,
    required this.locale,
    required this.speed,
  });

  /// `en-f`, `en-m`, `es-f`, `es-m`.
  final String id;
  final CoachLanguage language;
  final CoachGender gender;

  /// The publisher's name of the built-in voice: `F1`..`F5`, `M1`..`M5`.
  final String style;

  /// Where that voice sits inside the pack's `voice.bin` (F1..F5 are 0..4, M1..M5 are 5..9; checked against the
  /// publisher's voice files).
  final int speakerId;

  /// The accent the voice is meant to have: `en-US` or `es-MX`.
  final String locale;

  /// Speaking speed passed to the model: 1.05, the pace of the samples the owner approved.
  final double speed;

  /// The name shown in notices and diagnostics.
  String get name => 'Supertonic 3 voice $style';

  /// The language code the model is told to read in.
  String get lang => language == CoachLanguage.en ? 'en' : 'es';

  String get license => NeuralPack.license;
}

/// The four voices the owner approved by ear (2026-12-14), one per language and gender, and which coach speaks with
/// which: Ava F2, Ethan M4, Sofía F1, Diego M1.
///
/// A coach speaking the other language uses that language's voice of the same gender, exactly as the Apple voices
/// do ([CoachVoiceProfile.forLanguage]): Ava reads Spanish with the Spanish female voice (Sofía's).
class NeuralVoices {
  NeuralVoices._();

  static const enFemale = NeuralVoice(
      id: 'en-f', language: CoachLanguage.en, gender: CoachGender.female, style: 'F2', speakerId: 1, locale: 'en-US', speed: 1.05);
  static const enMale = NeuralVoice(
      id: 'en-m', language: CoachLanguage.en, gender: CoachGender.male, style: 'M4', speakerId: 8, locale: 'en-US', speed: 1.05);
  static const esFemale = NeuralVoice(
      id: 'es-f', language: CoachLanguage.es, gender: CoachGender.female, style: 'F1', speakerId: 0, locale: 'es-MX', speed: 1.05);
  static const esMale = NeuralVoice(
      id: 'es-m', language: CoachLanguage.es, gender: CoachGender.male, style: 'M1', speakerId: 5, locale: 'es-MX', speed: 1.05);

  static const all = [enFemale, enMale, esFemale, esMale];

  static NeuralVoice? byId(String? id) {
    for (final v in all) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// The voice [coach] uses when speaking [language].
  static NeuralVoice forCoach(Coach coach, CoachLanguage language) =>
      all.firstWhere((v) => v.language == language && v.gender == coach.gender);

  /// The voice a coach uses in their own language.
  static NeuralVoice ownVoice(Coach coach) => forCoach(coach, coach.language);
}
