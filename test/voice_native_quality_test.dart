// Native-voice quality: the highest installed quality per coach and language (Premium > Enhanced > default), known
// natural names first, Personal Voices never, and the copyable voice report.

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/voice_service.dart';

Map<String, String> _v(String name, String locale, String gender, String id, [String quality = 'default']) =>
    {'name': name, 'locale': locale, 'gender': gender, 'quality': quality, 'identifier': id};

String? _pick(List<Map<String, String>> voices, Coach c) => DeviceVoiceService.pickVoice(voices, c)?['identifier'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final compact = [
    _v('Samantha', 'en-US', 'female', 'com.apple.voice.compact.en-US.Samantha'),
    _v('Aaron', 'en-US', 'male', 'com.apple.voice.compact.en-US.Aaron'),
    _v('Paulina', 'es-MX', 'female', 'com.apple.voice.compact.es-MX.Paulina'),
    _v('Juan', 'es-MX', 'male', 'com.apple.voice.compact.es-MX.Juan'),
  ];

  test('Premium beats Enhanced beats Compact for each of the four coaches', () {
    final enhanced = [
      ...compact,
      _v('Zoe', 'en-US', 'female', 'com.apple.voice.enhanced.en-US.Zoe', 'enhanced'),
      _v('Evan', 'en-US', 'male', 'com.apple.voice.enhanced.en-US.Evan', 'enhanced'),
      _v('Paulina', 'es-MX', 'female', 'com.apple.voice.enhanced.es-MX.Paulina', 'enhanced'),
      _v('Jorge', 'es-ES', 'male', 'com.apple.voice.enhanced.es-ES.Jorge', 'enhanced'),
    ];
    expect(_pick(enhanced, Coaches.ava), 'com.apple.voice.enhanced.en-US.Zoe');
    expect(_pick(enhanced, Coaches.ethan), 'com.apple.voice.enhanced.en-US.Evan');
    expect(_pick(enhanced, Coaches.sofia), 'com.apple.voice.enhanced.es-MX.Paulina');
    expect(_pick(enhanced, Coaches.diego), 'com.apple.voice.compact.es-MX.Juan',
        reason: 'Latin-American Spanish stays ahead of es-ES when an es-MX voice of the gender exists');
    final premium = [
      ...enhanced,
      _v('Ava', 'en-US', 'female', 'com.apple.voice.premium.en-US.Ava', 'premium'),
      _v('Juan', 'es-MX', 'male', 'com.apple.voice.premium.es-MX.Juan', 'premium'),
    ];
    expect(_pick(premium, Coaches.ava), 'com.apple.voice.premium.en-US.Ava');
    expect(_pick(premium, Coaches.diego), 'com.apple.voice.premium.es-MX.Juan');
  });

  test('a known natural name wins within the same quality (Ava, then Zoe, before Samantha)', () {
    final voices = [
      _v('Samantha', 'en-US', 'female', 'com.apple.voice.enhanced.en-US.Samantha', 'enhanced'),
      _v('Zoe', 'en-US', 'female', 'com.apple.voice.enhanced.en-US.Zoe', 'enhanced'),
      _v('Ava', 'en-US', 'female', 'com.apple.voice.enhanced.en-US.Ava', 'enhanced'),
    ];
    expect(_pick(voices, Coaches.ava), 'com.apple.voice.enhanced.en-US.Ava');
    expect(_pick(voices.sublist(0, 2), Coaches.ava), 'com.apple.voice.enhanced.en-US.Zoe');
  });

  test('a Personal Voice is never a coach voice, even at Premium quality', () {
    final voices = [
      ...compact,
      _v('My Voice', 'en-US', 'female', 'com.apple.speech.personalvoice.ABC', 'premium'),
      {..._v('Mine', 'en-US', 'female', 'x.mine', 'premium'), 'isPersonalVoice': 'true'},
    ];
    expect(_pick(voices, Coaches.ava), 'com.apple.voice.compact.en-US.Samantha');
    expect(DeviceVoiceService.isPersonalVoice(voices[4]), isTrue);
    expect(DeviceVoiceService.isPersonalVoice(compact.first), isFalse);
  });

  test('novelty voices are not chosen while a conversational voice exists', () {
    final voices = [
      ...compact,
      _v('Bubbles', 'en-US', 'female', 'com.apple.speech.synthesis.voice.Bubbles'),
      _v('Fred', 'en-US', 'male', 'com.apple.speech.synthesis.voice.Fred'),
    ];
    expect(_pick(voices, Coaches.ava), 'com.apple.voice.compact.en-US.Samantha');
    expect(_pick(voices, Coaches.ethan), 'com.apple.voice.compact.en-US.Aaron');
  });

  test('the voice report lists the installed EN/ES voices with quality and each coach\'s voice', () {
    final s = DeviceVoiceService.forTesting(FlutterTts(), [
      ...compact,
      _v('Ava', 'en-US', 'female', 'com.apple.voice.premium.en-US.Ava', 'premium'),
      _v('Thomas', 'fr-FR', 'male', 'com.apple.voice.compact.fr-FR.Thomas'),
    ]);
    final r = s.voiceReport();
    expect(r, contains('Ava (en-US): Ava en-US premium'));
    expect(r, contains('Diego (es-MX): Juan es-MX compact'));
    expect(r, contains('Paulina | es-MX | compact'));
    expect(r, isNot(contains('Thomas')), reason: 'only English and Spanish voices');
  });
}
