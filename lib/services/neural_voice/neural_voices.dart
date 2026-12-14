import 'package:flutter/foundation.dart';

import '../../models/coach.dart';

/// One on-device neural voice: a Piper model (MIT-licensed engine, sherpa-onnx runtime, Apache-2.0) and where its
/// voice pack is downloaded from. The app bundles none of them: a pack is fetched once, over HTTPS, and checked
/// against the pinned SHA-256 before it is unpacked.
///
/// Licenses were read from each voice's MODEL_CARD in rhasspy/piper-voices; only voices whose training data allows
/// commercial use are listed (Piper's popular `ryan`, `hfc_*` and `l2arctic` voices are CC BY-NC and are NOT used).
@immutable
class NeuralVoice {
  const NeuralVoice({
    required this.id,
    required this.language,
    required this.gender,
    required this.name,
    required this.archiveUrl,
    required this.archiveSha256,
    required this.archiveBytes,
    required this.modelName,
    required this.license,
    required this.speed,
    this.lexicon,
  });

  /// `en-f`, `en-m`, `es-f`, `es-m`.
  final String id;
  final CoachLanguage language;
  final CoachGender gender;

  /// The Piper voice name, e.g. `en_US-kristin-medium`.
  final String name;

  /// The sherpa-onnx voice pack (`vits-piper-<name>.tar.bz2`: the ONNX model, tokens.txt, MODEL_CARD).
  final String archiveUrl;
  final String archiveSha256;
  final int archiveBytes;

  /// The model file inside the pack, `<name>.onnx`.
  final String modelName;

  /// The license of the voice's training data, from its MODEL_CARD.
  final String license;

  /// Speaking speed passed to the model (1.0 = the voice's own pace). Measured on the host (test/neural_voice_host_test.dart):
  /// at 1.0 the voices read 150-215 words a minute (Joe the fastest); these values bring the long sentences to about
  /// 150-160, the pace the owner chose for the Apple voices. A first guess to be set by ear.
  final double speed;

  /// English only: the word-to-phoneme list sherpa-onnx uses instead of the (GPL) espeak-ng phonemizer.
  final NeuralDownload? lexicon;

  /// Bytes to download for this voice (pack, plus the lexicon the first time).
  int get downloadBytes => archiveBytes + (lexicon?.bytes ?? 0);

  Uri get uri => Uri.parse(archiveUrl);
}

/// A single pinned file (the English lexicon).
@immutable
class NeuralDownload {
  const NeuralDownload({required this.url, required this.sha256, required this.bytes, required this.fileName});
  final String url;
  final String sha256;
  final int bytes;
  final String fileName;
}

/// The four voices (one per language and gender) and which coach speaks with which.
///
/// A coach speaking the other language uses that language's voice of the same gender, exactly as the Apple voices
/// do ([CoachVoiceProfile.forLanguage]): Ava reads Spanish with the Spanish female voice (Sofía's).
class NeuralVoices {
  NeuralVoices._();

  static const _release = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models';

  /// `lexicon-en-us.txt` from the same release: 168,662 lines, data from the Misaki word lists (Apache-2.0) plus
  /// CMUdict, phonemized offline with espeak-ng; the app ships no espeak code.
  static const englishLexicon = NeuralDownload(
    url: '$_release/lexicon-en-us.txt',
    sha256: '8b67ae549a465eee78f92ecb74644ad90c3c58ce65f19c68baf85878a10ef73a',
    bytes: 6305773,
    fileName: 'lexicon-en-us.txt',
  );

  /// Words the shipped lexicon lacks but the coaches use all the time ("or" and "her" are missing from it; a word
  /// not in the list is silently skipped). Appended to the lexicon after its checksum has been verified; phoneme
  /// strings copied from neighbouring entries ("for", "fur", "date", "wise", "hosted").
  static const englishLexiconSupplement = '''
or || ɔː ɹ
her || h ɜː
datewise || dˈ e ɪ t w ˌ a ɪ z
ghosted || ɡˈ o ʊ s t ᵻ d
ghosting || ɡˈ o ʊ s t ɪ ŋ
''';

  static const enFemale = NeuralVoice(
    id: 'en-f',
    language: CoachLanguage.en,
    gender: CoachGender.female,
    name: 'en_US-kristin-medium',
    archiveUrl: '$_release/vits-piper-en_US-kristin-medium.tar.bz2',
    archiveSha256: 'c2206f572df2956c50b1ae3367eebce3853c663e890cba8048cd62b1e4dbe6c7',
    archiveBytes: 67259230,
    modelName: 'en_US-kristin-medium.onnx',
    license: 'Public domain (LibriVox recordings)',
    speed: 0.95,
    lexicon: englishLexicon,
  );

  static const enMale = NeuralVoice(
    id: 'en-m',
    language: CoachLanguage.en,
    gender: CoachGender.male,
    name: 'en_US-joe-medium',
    archiveUrl: '$_release/vits-piper-en_US-joe-medium.tar.bz2',
    archiveSha256: '261b903a1fb2ce621e2b5b14233cd41223c3b9f9590f896c11daee4df22d9bd3',
    archiveBytes: 67169394,
    modelName: 'en_US-joe-medium.onnx',
    license: 'CC0 (OHF-Voice voice-datasets)',
    speed: 0.78,
    lexicon: englishLexicon,
  );

  /// RELEASE BLOCKER: es_MX-claude-high is INTERNAL-TESTFLIGHT-ONLY until its license lineage is cleared (its MODEL_CARD
  /// says only "See URL"; the base checkpoint is not documented). It must NOT ship in an external TestFlight, App Store
  /// or any public build: swap this entry (or get a written lineage answer) first. There is no build flag for external
  /// releases in this repository to enforce it, so this comment and docs/voice/NEURAL_VOICE.md are the guard.
  /// Lineage undocumented: internal TestFlight only. The license-clean candidate and the swap steps are in
  /// docs/voice/NEURAL_VOICE.md ("Sofía's voice: license-clean female replacement research").
  static const esFemale = NeuralVoice(
    id: 'es-f',
    language: CoachLanguage.es,
    gender: CoachGender.female,
    name: 'es_MX-claude-high',
    archiveUrl: '$_release/vits-piper-es_MX-claude-high.tar.bz2',
    archiveSha256: 'ec33fb689c248fe64810aab564cba97babf0f506672cfd404928d46e751a4721',
    archiveBytes: 67207890,
    modelName: 'es_MX-claude-high.onnx',
    license: 'Apache-2.0 (HirCoir Piper-TTS-Spanish dataset)',
    speed: 0.92,
  );

  static const esMale = NeuralVoice(
    id: 'es-m',
    language: CoachLanguage.es,
    gender: CoachGender.male,
    name: 'es_MX-ald-medium',
    archiveUrl: '$_release/vits-piper-es_MX-ald-medium.tar.bz2',
    archiveSha256: 'c60cf7bc853eb01a875fba0756523fecf9d9f46c763b19785d223fc981fb4fb6',
    archiveBytes: 67196497,
    modelName: 'es_MX-ald-medium.onnx',
    license: 'Unlicense / public domain (Ald Mexican Spanish speech dataset)',
    speed: 0.95,
  );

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

  /// The voice a coach uses in their own language (the one the download card offers first).
  static NeuralVoice ownVoice(Coach coach) => forCoach(coach, coach.language);
}
