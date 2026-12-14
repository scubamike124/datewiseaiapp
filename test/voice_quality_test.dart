// Ava's voice quality: the most natural installed system voice per coach
// (Premium > Enhanced > default > compact > Eloquence > novelty), never the
// robotic Eloquence voices every iPhone ships when a real one exists, text
// normalized before speaking, and the Premium-voice tip showing the voice in use.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/avatar/kokoro_audio_backend.dart';
import 'package:datewise_ai/avatar/premium_voice_tip.dart';
import 'package:datewise_ai/services/coach_limit_messages.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/speech_text.dart';
import 'package:datewise_ai/services/voice_service.dart';
import 'package:datewise_ai/theme/app_theme.dart';
import 'package:datewise_ai/l10n/l10n.dart';

import 'helpers.dart';

Map<String, String> _v(String name, String locale, String gender, String id, {String quality = 'default'}) =>
    {'name': name, 'locale': locale, 'gender': gender, 'quality': quality, 'identifier': id};

/// What a stock iPhone (iOS 17/18) lists before any download: compact voices, the Eloquence voices and novelty ones.
final _stockIphone = [
  _v('Samantha', 'en-US', 'female', 'com.apple.voice.compact.en-US.Samantha'),
  _v('Flo', 'en-US', 'female', 'com.apple.eloquence.en-US.Flo'),
  _v('Sandy', 'en-US', 'female', 'com.apple.eloquence.en-US.Sandy'),
  _v('Shelley', 'en-US', 'female', 'com.apple.eloquence.en-US.Shelley'),
  _v('Reed', 'en-US', 'male', 'com.apple.eloquence.en-US.Reed'),
  _v('Eddy', 'en-US', 'male', 'com.apple.eloquence.en-US.Eddy'),
  _v('Fred', 'en-US', 'male', 'com.apple.speech.synthesis.voice.Fred'),
  _v('Daniel', 'en-GB', 'male', 'com.apple.voice.compact.en-GB.Daniel'),
  _v('Paulina', 'es-MX', 'female', 'com.apple.voice.compact.es-MX.Paulina'),
  _v('Eddy', 'es-MX', 'male', 'com.apple.eloquence.es-MX.Eddy'),
  _v('Flo', 'es-MX', 'female', 'com.apple.eloquence.es-MX.Flo'),
];

String? _pick(List<Map<String, String>> voices, Coach c) => DeviceVoiceService.pickVoice(voices, c)?['identifier'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('voice quality ranking', () {
    test('premium > enhanced > default > compact > Eloquence > novelty', () {
      int q(String id, [String quality = 'default']) =>
          DeviceVoiceService.voiceQuality({'name': 'x', 'identifier': id, 'quality': quality});
      final ranks = [
        q('com.apple.voice.premium.en-US.Ava', 'premium'),
        q('com.apple.voice.enhanced.en-US.Ava', 'enhanced'),
        q('com.apple.voice.default.en-US.Allison'),
        q('com.apple.voice.compact.en-US.Samantha'),
        q('com.apple.eloquence.en-US.Flo'),
        q('com.apple.speech.synthesis.voice.Fred'),
      ];
      expect(ranks, [for (var i = 0; i < ranks.length; i++) ranks[i]]..sort((a, b) => b.compareTo(a)));
      expect(ranks.toSet(), hasLength(ranks.length), reason: 'each tier is distinct');
      expect(q('com.apple.voice.super-compact.en-US.Samantha'), DeviceVoiceService.qualityCompact);
    });

    test('a stock iPhone: Ava speaks as Samantha, never as the robotic Eloquence Flo/Sandy/Shelley', () {
      expect(_pick(_stockIphone, Coaches.ava), 'com.apple.voice.compact.en-US.Samantha');
      expect(_pick(_stockIphone, Coaches.sofia), 'com.apple.voice.compact.es-MX.Paulina');
      expect(_pick(_stockIphone, Coaches.ethan), 'com.apple.eloquence.en-US.Eddy',
          reason: 'American English only: an en-US male voice (even an Eloquence one) beats the British Daniel (the owner heard '
              'a British Ethan); the chat then suggests downloading a better en-US voice');
      expect(_pick(_stockIphone, Coaches.diego), 'com.apple.eloquence.es-MX.Eddy',
          reason: 'with no real Spanish male voice, a male voice still beats Paulina');
    });

    test('Diego: a male Spanish voice of any quality before Paulina, whatever gender iOS reports for Eloquence', () {
      for (final reported in ['male', 'unspecified', '', 'female']) {
        final voices = [
          _v('Paulina', 'es-MX', 'female', 'com.apple.voice.compact.es-MX.Paulina'),
          _v('Eddy', 'es-MX', reported, 'com.apple.eloquence.es-MX.Eddy'),
          _v('Flo', 'es-MX', reported, 'com.apple.eloquence.es-MX.Flo'),
        ];
        expect(_pick(voices, Coaches.diego), 'com.apple.eloquence.es-MX.Eddy', reason: 'Eloquence gender "$reported"');
        expect(_pick(voices, Coaches.sofia), 'com.apple.voice.compact.es-MX.Paulina');
      }
      final noMale = [
        _v('Paulina', 'es-MX', 'female', 'com.apple.voice.compact.es-MX.Paulina'),
        _v('Flo', 'es-MX', 'unspecified', 'com.apple.eloquence.es-MX.Flo'),
      ];
      expect(_pick(noMale, Coaches.diego), 'com.apple.voice.compact.es-MX.Paulina', reason: 'only when no male voice exists');
      expect(DeviceVoiceService.basicVoiceGender(_v('Eddy', 'es-MX', 'female', 'com.apple.eloquence.es-MX.Eddy')), 'male');
      expect(DeviceVoiceService.basicVoiceGender(_v('Paulina', 'es-MX', 'female', 'com.apple.voice.compact.es-MX.Paulina')), isNull);
    });

    test('among basic voices: Eddy/Reed and Flo/Sandy/Shelley before Grandpa, Grandma and Rocko', () {
      final voices = [
        _v('Grandpa', 'es-MX', 'male', 'com.apple.eloquence.es-MX.Grandpa'),
        _v('Rocko', 'es-MX', 'male', 'com.apple.eloquence.es-MX.Rocko'),
        _v('Reed', 'es-MX', 'male', 'com.apple.eloquence.es-MX.Reed'),
        _v('Eddy', 'es-MX', 'male', 'com.apple.eloquence.es-MX.Eddy'),
        _v('Grandma', 'en-US', 'female', 'com.apple.eloquence.en-US.Grandma'),
        _v('Shelley', 'en-US', 'female', 'com.apple.eloquence.en-US.Shelley'),
        _v('Flo', 'en-US', 'female', 'com.apple.eloquence.en-US.Flo'),
      ];
      expect(_pick(voices, Coaches.diego), 'com.apple.eloquence.es-MX.Eddy');
      expect(_pick(voices.where((v) => v['name'] != 'Eddy').toList(), Coaches.diego), 'com.apple.eloquence.es-MX.Reed');
      expect(_pick(voices, Coaches.ava), 'com.apple.eloquence.en-US.Flo');
      expect(_pick(voices.where((v) => v['name'] != 'Flo' && v['name'] != 'Shelley').toList(), Coaches.ava),
          'com.apple.eloquence.en-US.Grandma', reason: 'only when nothing plainer exists');
    });

    test('the chosen voice is logged once per change, not on every resume', () async {
      final logs = <String>[];
      final saved = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) {
        if (m != null && m.startsWith('DateWise voice ava/en')) logs.add(m);
      };
      addTearDown(() => debugPrint = saved);
      var installed = [..._stockIphone];
      const channel = MethodChannel('flutter_tts');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'getVoices' ? installed : 1);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final s = DeviceVoiceService.forTesting(FlutterTts(), [..._stockIphone]);
      s.voiceInUse(Coaches.ava);
      s.voiceInUse(Coaches.ava);
      await s.refreshVoices();
      s.voiceInUse(Coaches.ava);
      await s.refreshVoices();
      s.voiceInUse(Coaches.ava);
      expect(logs, hasLength(1), reason: 'same voice after two resumes');
      installed = [...installed, _v('Ava', 'en-US', 'female', 'com.apple.voice.premium.en-US.Ava', quality: 'premium')];
      await s.refreshVoices();
      s.voiceInUse(Coaches.ava);
      expect(logs, hasLength(2));
      expect(logs.last, contains('com.apple.voice.premium.en-US.Ava'));
    });

    test('the server voice (Kokoro) is not a system voice: no Premium tip applies', () {
      final saved = DeviceVoiceService.useAudioPath;
      DeviceVoiceService.useAudioPath = true;
      addTearDown(() => DeviceVoiceService.useAudioPath = saved);
      final kokoro = DeviceVoiceService.forTesting(FlutterTts(), [..._stockIphone],
          audio: KokoroSpeechAudioBackend(baseUrl: Uri.parse('https://speech.example.test'), player: _Player()));
      expect(kokoro.usesServerVoice, isTrue);
      final system = DeviceVoiceService.forTesting(FlutterTts(), [..._stockIphone]);
      expect(system.usesServerVoice, isFalse);
    });

    test('a downloaded Premium or Enhanced voice wins, per language and gender', () {
      final voices = [
        ..._stockIphone,
        _v('Ava', 'en-US', 'female', 'com.apple.voice.premium.en-US.Ava', quality: 'premium'),
        _v('Zoe', 'en-US', 'female', 'com.apple.voice.enhanced.en-US.Zoe', quality: 'enhanced'),
        _v('Paulina', 'es-MX', 'female', 'com.apple.voice.enhanced.es-MX.Paulina', quality: 'enhanced'),
        _v('Evan', 'en-US', 'male', 'com.apple.voice.enhanced.en-US.Evan', quality: 'enhanced'),
      ];
      expect(_pick(voices, Coaches.ava), 'com.apple.voice.premium.en-US.Ava');
      expect(_pick(voices, Coaches.sofia), 'com.apple.voice.enhanced.es-MX.Paulina');
      expect(_pick(voices, Coaches.ethan), 'com.apple.voice.enhanced.en-US.Evan');
      final enhancedOnly = voices.where((v) => v['quality'] != 'premium').toList();
      expect(_pick(enhancedOnly, Coaches.ava), 'com.apple.voice.enhanced.en-US.Zoe');
    });

    test('voice in use and the Premium hint follow the installed voices; refreshVoices picks up a download', () async {
      const channel = MethodChannel('flutter_tts');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getVoices') {
          return [
            ..._stockIphone,
            _v('Ava', 'en-US', 'female', 'com.apple.voice.premium.en-US.Ava', quality: 'premium'),
          ];
        }
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final s = DeviceVoiceService.forTesting(FlutterTts(), [..._stockIphone]);
      expect(s.voiceInUse(Coaches.ava), (name: 'Samantha', quality: DeviceVoiceService.qualityCompact));
      expect(s.hasNaturalVoice(Coaches.ava), isFalse);
      await s.refreshVoices();
      expect(s.voiceInUse(Coaches.ava)?.name, 'Ava');
      expect(s.hasNaturalVoice(Coaches.ava), isTrue);
      expect(s.hasNaturalVoice(Coaches.sofia), isFalse);
    });
  });

  group('Spanish one o\'clock', () {
    final es = lookupAppLocalizations(const Locale('es'));
    final en = lookupAppLocalizations(const Locale('en'));
    String notice(AppLocalizations l, DateTime at) =>
        coachLimitMessage(l, CoachLimitCode.serviceBudgetExhausted, retryAt: at, now: DateTime(2026, 12, 13, 0, 30))!;

    test('the on-screen text says "a la 1" and "a las 4", matching the speech', () {
      final one = notice(es, DateTime(2026, 12, 13, 1, 47));
      expect(one, startsWith('Se agotó el cupo de coaching de hoy. Tu coach volverá a la 1'));
      expect(one, isNot(contains('a las 1')));
      expect(SpeechText.clean(one, CoachLanguage.es), contains('a la 1:47'));
      final four = notice(es, DateTime(2026, 12, 13, 16));
      expect(four, startsWith('Se agotó el cupo de coaching de hoy. Tu coach volverá a las 4'));
      final eleven = notice(es, DateTime(2026, 12, 13, 11));
      expect(eleven, contains('a las 11'));
      expect(notice(en, DateTime(2026, 12, 13, 1, 47)), startsWith("Today's coaching allowance is used up. Your coach will be back at 1"));
    });
  });

  group('text normalization before speaking', () {
    test('the allowance notice reads its time naturally (EN / ES)', () {
      expect(SpeechText.clean("Today's coaching allowance is used up. Your coach will be back at 4:00 PM.", CoachLanguage.en),
          endsWith('back at 4 p m.'));
      final es = SpeechText.clean('Se agotó el cupo de coaching de hoy. Tu coach volverá a las 1:47 AM.', CoachLanguage.es);
      expect(es, contains('a la 1:47 de la madrugada'));
      expect(SpeechText.clean('Tu coach volverá a las 10:30 PM.', CoachLanguage.es), contains('a las 10:30 de la noche'));
    });

    test('numbers joined to words, OK, markdown, emoji and links', () {
      expect(SpeechText.clean('Try a 1-day plan and a 3-step opener.', CoachLanguage.en), 'Try a 1 day plan and a 3 step opener.');
      expect(SpeechText.clean('OK, **you got this** 😊 https://example.com', CoachLanguage.en), 'okay, you got this');
      expect(SpeechText.clean('Plan de 1-día, ¿OK?', CoachLanguage.es), 'Plan de 1 día, ¿OK?');
    });
  });

  testWidgets('the Premium-voice tip names the voice the coach uses on this device', (t) async {
    final app = await makeState(prefs: onboardedPrefs());
    final voice = DeviceVoiceService.forTesting(FlutterTts(), [..._stockIphone]);
    await t.pumpWidget(wrap(
      app,
      MaterialApp(
        theme: AppTheme.dark,
        localizationsDelegates: localizationsDelegates,
        supportedLocales: AppLocales.supported,
        home: Builder(builder: (c) => TextButton(onPressed: () => showPremiumVoiceTip(c), child: const Text('open'))),
      ),
      voice: voice,
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text("Ava's voice on this device: Samantha (Standard)"), findsOneWidget);
    expect(find.textContaining('Accessibility › Spoken Content › Voices'), findsOneWidget);
  });
}

class _Player implements KokoroClipPlayer {
  final _playing = StreamController<bool>.broadcast();
  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Future<void> load(Uri audioUrl) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> stop() async {}
}
