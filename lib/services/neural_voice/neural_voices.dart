import 'package:flutter/foundation.dart';

import '../../models/coach.dart';

/// One on-device neural voice: a Piper model (MIT-licensed engine, sherpa-onnx runtime, Apache-2.0) and the pinned archive it
/// is built from. The models are bundled inside the app (`assets/voices`): `tool/voices/fetch_voices.py` fetches the
/// archive over HTTPS at build time and checks it against the pinned SHA-256 and size below; nothing is downloaded on the
/// phone.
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
    required this.locale,
    required this.espeakVoice,
    required this.license,
    required this.speed,
    this.speakerId = 0,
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

  /// The accent the voice is meant to have: `en-US` or `es-MX` (never `en-GB`, never Spain's `es-ES`). Pinned by
  /// test/neural_voice_test.dart so a British or European model cannot silently return.
  final String locale;

  /// The espeak-ng voice the model was TRAINED with (`espeak.voice` in its `.onnx.json`): `en-us` and `es-419`. A model
  /// trained with the plain `en` voice (espeak's British default: Piper's kristin, john, norman, ljspeech) is not used:
  /// its output is non-rhotic ("car" without the r), and the app's lexicon feeds American phonemes (en-us) to the model.
  final String espeakVoice;

  /// The license of the voice's training data, from its MODEL_CARD.
  final String license;

  /// Speaking speed passed to the model (1.0 = the voice's own pace). Measured on the host (test/neural_voice_host_test.dart):
  /// at 1.0 the voices read 150-215 words a minute (Joe the fastest); these values bring the long sentences to about
  /// 150-160, the pace the owner chose for the Apple voices. A first guess to be set by ear.
  final double speed;

  /// The speaker inside a multi-speaker model (sherpa-onnx `sid`); 0 for a single-speaker model.
  final int speakerId;

  /// English only: the word-to-phoneme list sherpa-onnx uses instead of the (GPL) espeak-ng phonemizer.
  final NeuralDownload? lexicon;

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

  /// Ava and Ethan are two speakers of ONE multi-speaker model, `en_US-arctic-medium` (18 speakers; trained with the
  /// `en-us` espeak voice; fine-tuned from the Hi-Fi TTS reader-92 base, CC BY 4.0), each pack installed per coach.
  /// The speakers are CMU ARCTIC `clb` (American female) and `rms` (American male), two of the seven original ARCTIC
  /// speakers, whose CMU license allows any use, commercial included. Accent evidence (rhotic r, American "bath" vowel
  /// measured on the host) is in docs/voice/NEURAL_VOICE.md. These replaced en_US-kristin-medium (trained with espeak's
  /// British-default `en` voice; measured non-rhotic) and en_US-joe-medium (fine-tuned from the excluded lessac voice).
  static const enFemale = NeuralVoice(
    id: 'en-f',
    language: CoachLanguage.en,
    gender: CoachGender.female,
    name: 'en_US-arctic-medium',
    archiveUrl: '$_release/vits-piper-en_US-arctic-medium.tar.bz2',
    archiveSha256: 'caf83305b2fecc84491e9581f31ef2c81d4e1dacb8b76a4e481ad3fb6d4bf25c',
    archiveBytes: 80255511,
    modelName: 'en_US-arctic-medium.onnx',
    locale: 'en-US',
    espeakVoice: 'en-us',
    license: 'CMU ARCTIC speaker clb (Copyright 2004 Carnegie Mellon University, free for any purpose, commercial or otherwise; '
        'notice retained), model fine-tuned from Hi-Fi TTS reader 92 (CC BY 4.0, NVIDIA Hi-Fi Multi-Speaker English TTS Dataset)',
    speed: 0.88,
    speakerId: 4,
    lexicon: englishLexicon,
  );

  static const enMale = NeuralVoice(
    id: 'en-m',
    language: CoachLanguage.en,
    gender: CoachGender.male,
    name: 'en_US-arctic-medium',
    archiveUrl: '$_release/vits-piper-en_US-arctic-medium.tar.bz2',
    archiveSha256: 'caf83305b2fecc84491e9581f31ef2c81d4e1dacb8b76a4e481ad3fb6d4bf25c',
    archiveBytes: 80255511,
    modelName: 'en_US-arctic-medium.onnx',
    locale: 'en-US',
    espeakVoice: 'en-us',
    license: 'CMU ARCTIC speaker rms (Copyright 2004 Carnegie Mellon University, free for any purpose, commercial or otherwise; '
        'notice retained), model fine-tuned from Hi-Fi TTS reader 92 (CC BY 4.0, NVIDIA Hi-Fi Multi-Speaker English TTS Dataset)',
    speed: 0.9,
    speakerId: 1,
    lexicon: englishLexicon,
  );

  /// RELEASE BLOCKER: es_MX-claude-high is INTERNAL-TESTFLIGHT-ONLY until its license lineage is cleared (its MODEL_CARD
  /// says only "See URL"; the base checkpoint is not documented). It must NOT ship in an external TestFlight, App Store
  /// or any public build: swap this entry (or get a written lineage answer) first. The model is inside the app binary now;
  /// the signed workflow (.github/workflows/ios-build.yml) fails a production build and labels every signed build "INTERNAL
  /// TESTFLIGHT ONLY", and docs/voice/NEURAL_VOICE.md has the release checklist.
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
    locale: 'es-MX',
    espeakVoice: 'es-419',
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
    locale: 'es-MX',
    espeakVoice: 'es-419',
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

  /// The voice a coach uses in their own language .
  static NeuralVoice ownVoice(Coach coach) => forCoach(coach, coach.language);
}
