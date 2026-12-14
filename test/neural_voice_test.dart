// The on-device neural voice, pieces that need no device: the voice catalog and its licenses, number spelling, the
// Spanish phonemizer (checked against espeak-ng output saved in test/fixtures), and the bundling of the voice models
// inside the app (assets/voices, fetched at build time).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/bundled_voices.dart';
import 'package:datewise_ai/services/neural_voice/english_text.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_notices.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/neural_voice/spanish_phonemizer.dart';
import 'package:datewise_ai/services/neural_voice/spoken_numbers.dart';

void main() {
  group('catalog', () {
    test('every coach has a voice in both languages, and the four coaches sound different in their own language', () {
      for (final coach in Coaches.all) {
        for (final language in CoachLanguage.values) {
          final v = NeuralVoices.forCoach(coach, language);
          expect(v.language, language);
          expect(v.gender, coach.gender, reason: '${coach.id} keeps their gender in ${language.name}');
        }
      }
      final own = {for (final c in Coaches.all) c.id: '${NeuralVoices.ownVoice(c).name}#${NeuralVoices.ownVoice(c).speakerId}'};
      expect(own.values.toSet(), hasLength(4), reason: 'four coaches, four different voices: $own');
      // Ava reads Spanish with Sofía's voice, Ethan with Diego's (as the Apple voices do).
      expect(NeuralVoices.forCoach(Coaches.ava, CoachLanguage.es).id, NeuralVoices.ownVoice(Coaches.sofia).id);
      expect(NeuralVoices.forCoach(Coaches.ethan, CoachLanguage.es).id, NeuralVoices.ownVoice(Coaches.diego).id);
    });

    test('downloads are HTTPS with a pinned SHA-256, and no voice is non-commercial', () {
      for (final v in NeuralVoices.all) {
        expect(v.uri.scheme, 'https');
        expect(v.archiveSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(v.archiveBytes, greaterThan(10 << 20));
        expect(v.license, isNotEmpty);
        expect(v.license.toUpperCase(), isNot(contains('NC')), reason: '${v.name}: Piper CC BY-NC voices are not allowed');
        expect(v.speed, inInclusiveRange(0.7, 1.2));
        final lex = v.lexicon;
        if (lex != null) {
          expect(Uri.parse(lex.url).scheme, 'https');
          expect(lex.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        }
      }
      expect(NeuralVoices.byId('en-f')!.name, 'en_US-arctic-medium');
      expect(NeuralVoices.byId('nope'), isNull);
    });
  });

  group('accent pins (the owner heard British English coaches: keep the table American and Latin American)', () {
    // The voice table as verified on 2026-12-14 (docs/voice/NEURAL_VOICE.md, "Accent evidence").
    const table = {
      'en-f': ('en_US-arctic-medium', 4, 'en-US', 'en-us', 'clb'),
      'en-m': ('en_US-arctic-medium', 1, 'en-US', 'en-us', 'rms'),
      'es-f': ('es_MX-claude-high', 0, 'es-MX', 'es-419', ''),
      'es-m': ('es_MX-ald-medium', 0, 'es-MX', 'es-419', ''),
    };

    test('each voice is exactly the verified model, speaker, locale and espeak voice', () {
      expect(NeuralVoices.all.map((v) => v.id), unorderedEquals(table.keys));
      for (final v in NeuralVoices.all) {
        final (name, sid, locale, espeak, speaker) = table[v.id]!;
        expect(v.name, name, reason: v.id);
        expect(v.speakerId, sid, reason: '${v.id}: the speaker inside the model');
        expect(v.locale, locale, reason: v.id);
        expect(v.espeakVoice, espeak, reason: v.id);
        expect(v.license, contains(speaker), reason: v.id);
        expect(v.archiveUrl, contains('vits-piper-$name.tar.bz2'));
        expect(v.modelName, '$name.onnx');
      }
    });

    test('no British, Australian or European-Spanish model, and no model trained on espeak\'s British default "en" voice', () {
      for (final v in NeuralVoices.all) {
        final lower = '${v.name} ${v.archiveUrl} ${v.locale}'.toLowerCase().replaceAll('-', '_');
        for (final bad in ['en_gb', 'en_au', 'es_es', 'es_ar', 'cori', 'alba', 'alan', 'northern_english', 'kristin', 'john', 'norman', 'ljspeech', 'joe', 'lessac']) {
          expect(lower, isNot(contains(bad)), reason: '${v.id} must not use $bad');
        }
        expect(v.name, startsWith(v.language == CoachLanguage.en ? 'en_US-' : 'es_MX-'));
        expect(v.locale, v.language == CoachLanguage.en ? 'en-US' : 'es-MX');
        expect(v.espeakVoice, v.language == CoachLanguage.en ? 'en-us' : 'es-419',
            reason: '${v.name}: espeak "en" is British RP; "es" is Spain. The app feeds en-us / es-419 phonemes.');
      }
    });

    test('the two English coaches are two speakers of one model; the pack is pinned', () {
      final f = NeuralVoices.enFemale, m = NeuralVoices.enMale;
      expect(f.archiveSha256, m.archiveSha256);
      expect(f.speakerId, isNot(m.speakerId));
      expect(f.archiveSha256, 'caf83305b2fecc84491e9581f31ef2c81d4e1dacb8b76a4e481ad3fb6d4bf25c');
      expect(f.archiveBytes, 80255511);
      expect(f.license, allOf(contains('CMU ARCTIC'), contains('CC BY 4.0'), contains('Hi-Fi TTS')));
    });

    test('a bundled voice counts as installed only with its model, tokens and (English) word list inside the app', () {
      final dir = Directory.systemTemp.createTempSync('bundled_voices');
      addTearDown(() => dir.deleteSync(recursive: true));
      final library = BundledVoices(dir.path);
      for (final v in NeuralVoices.all) {
        expect(library.isInstalled(v), isFalse, reason: '${v.id}: an empty bundle (the Apple voice speaks)');
      }
      void put(String rel, [String text = 'x']) => (File('${dir.path}/$rel')..createSync(recursive: true)).writeAsStringSync(text);
      for (final name in {for (final v in NeuralVoices.all) v.name}) {
        put('$name/model.onnx');
        put('$name/tokens.txt');
      }
      expect(library.isInstalled(NeuralVoices.esMale), isTrue);
      expect(library.isInstalled(NeuralVoices.esFemale), isTrue);
      expect(library.isInstalled(NeuralVoices.enFemale), isFalse, reason: 'English also needs the word list');
      put('lexicon/${NeuralVoices.englishLexicon.fileName}');
      for (final v in NeuralVoices.all) {
        expect(library.isInstalled(v), isTrue, reason: v.id);
      }
      final enF = library.pathsOf(NeuralVoices.enFemale)!, enM = library.pathsOf(NeuralVoices.enMale)!;
      expect(enF.model, enM.model, reason: 'Ava and Ethan share one bundled model (two speaker ids)');
      expect(enF.model, endsWith('en_US-arctic-medium/model.onnx'));
      put('es_MX-ald-medium/model.onnx', '');
      expect(library.isInstalled(NeuralVoices.esMale), isFalse, reason: 'an empty model file is not a voice');
    });

    test('the build bundles exactly the cataloged voices: pubspec assets, fetch script, ignore rules and every iOS build job', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final name in {for (final v in NeuralVoices.all) v.name}) {
        expect(pubspec, contains('- assets/voices/$name/'));
        expect(File('assets/voices/$name/.gitkeep').existsSync(), isTrue, reason: 'the folder exists even before the voices are fetched');
      }
      expect(pubspec, contains('- assets/voices/lexicon/'));
      expect(File('.gitignore').readAsStringSync(), contains('assets/voices/*/*'), reason: 'the model files are never committed');
      final fetch = File('tool/voices/fetch_voices.py').readAsStringSync();
      expect(fetch, contains('neural_voices.dart'), reason: 'one source of truth for URL, SHA-256 and size');
      for (final name in ['ios-build.yml', 'ios-sim-release-e2e.yml']) {
        final text = File('.github/workflows/$name').readAsStringSync();
        expect(text, contains('tool/voices/fetch_voices.py'), reason: '$name builds the iOS app with the voices: it must fetch them first');
        expect(text, contains('--check-app'), reason: '$name must prove the voices are inside the built app');
      }
      final build = File('.github/workflows/ios-build.yml').readAsStringSync();
      expect(RegExp(r'fetch_voices\.py\n').allMatches(build).length + RegExp(r'fetch_voices\.py --check-app').allMatches(build).length, greaterThanOrEqualTo(4),
          reason: 'both the unsigned and the signed job fetch and check');
      expect(build, contains('INTERNAL TESTFLIGHT ONLY'), reason: 'the Sofia voice release guard');
    });

    test('no download or consent UI is left: the voices are inside the app', () {
      final banned = ['NeuralVoiceOffer', 'showNeuralVoiceSheet', 'neuralVoiceDownload', 'neuralOfferNotNow', 'dw_neural_voice_declined', 'NeuralVoiceStore'];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') || f.path.endsWith('.arb'))) {
        final text = f.readAsStringSync();
        for (final b in banned) {
          expect(text, isNot(contains(b)), reason: '${f.path} still has $b');
        }
      }
    });

    test('offline: no voice file imports a network library', () {
      for (final f in Directory('lib/services/neural_voice').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        expect(f.readAsStringSync(), isNot(anyOf(contains('package:http'), contains('HttpClient'), contains('dart:io\' show Socket'), contains('WebSocket'), contains('Uri.https'))),
            reason: '${f.path} must not touch the network');
      }
    });
  });

  test('the NOTICE file matches the in-app notices and names every voice, ONNX Runtime and sherpa-onnx', () {
    final notice = File('NOTICE').readAsStringSync();
    expect(notice, 'Third-party notices for the DateWise natural coach voice\n\n${NeuralVoiceNotices.text}');
    for (final v in NeuralVoices.all) {
      expect(notice, contains(v.name));
    }
    expect(notice, allOf(contains('sherpa-onnx'), contains('ONNX Runtime'), contains('CMU Pronouncing Dictionary'), contains('Misaki')));
  });

  group('spoken numbers', () {
    test('English', () {
      String en(String t) => SpokenNumbers.expand(t, spanish: false).replaceAll(RegExp(r'\s+'), ' ').trim();
      expect(en('Try 3 things'), 'Try three things');
      expect(en('about 25% of people'), 'about twenty five percent of people');
      expect(en('in 2024.'), 'in two thousand twenty four .');
      expect(en('a 1.5 hour date'), 'a one point five hour date');
    });
    test('Spanish', () {
      String es(String t) => SpokenNumbers.expand(t, spanish: true).replaceAll(RegExp(r'\s+'), ' ').trim();
      expect(es('Tengo 3 citas'), 'Tengo tres citas');
      expect(es('25 años'), 'veinticinco años');
      expect(es('Tiene 1 cita'), 'Tiene un cita'); // masculine short form: gender is not known here
      expect(es('Solo el 1.'), 'Solo el uno .');
      expect(es('132 días'), 'ciento treinta y dos días');
      expect(es('2024'), 'dos mil veinticuatro');
      expect(es('50%'), 'cincuenta por ciento');
    });
  });

  group('English text', () {
    test('digits are spelled and a possessive the word list lacks loses its s; real contractions keep theirs', () {
      expect(EnglishText.prepare("Try 3 of today's tips & let's go, it's fine."), "Try three of today tips and let's go, it's fine.");
      expect(EnglishText.prepare('Don\u2019t worry about Ava\u2019s voice.'), "Don't worry about Ava voice.");
    });
  });

  group('Spanish phonemizer', () {
    String ph(String t) => SpanishPhonemizer.phonemizeToString(t);

    test('matches espeak-ng on sentences checked by hand', () {
      expect(ph('Hola, ¿cómo estás?'), 'ˈola, kˈomo estˈas?');
      expect(ph('Quiero que hablemos de tu cita.'), 'kjˈeɾo ke aβlˈemos ðe tu sˈita.');
      expect(ph('El perro corre rápido'), 'el pˈero kˈore rˈapiðo');
      expect(ph('Mañana por la noche'), 'maɲˈana poɾ la nˈotʃe');
    });

    test('numbers are spelled out, empty and symbol-only input makes no sentences', () {
      expect(ph('Tengo 3 citas'), 'tˈeŋɡo tɾˈes sˈitas');
      expect(SpanishPhonemizer.phonemize(''), isEmpty);
      expect(SpanishPhonemizer.phonemize('¿¡ ... **'), isEmpty);
    });

    test('splits sentences and returns code points', () {
      final s = SpanishPhonemizer.phonemize('Hola. ¿Qué tal? Bien.');
      expect(s, hasLength(3));
      expect(String.fromCharCodes(s.first), 'ˈola.');
      expect(s.every((x) => x.isNotEmpty), isTrue);
    });

    test('stays within 94 percent of espeak-ng on held-out coach-style sentences (no secondary stress, e/o quality)', () {
      final data = jsonDecode(File('test/fixtures/neural_es_espeak_holdout.json').readAsStringSync()) as List;
      String loose(String s) => s.replaceAll('ˌ', '').replaceAll('ɛ', 'e').replaceAll('ɔ', 'o');
      var words = 0, strict = 0, looseOk = 0;
      for (final item in data) {
        final ref = (item[1] as List).cast<String>().join(' ').split(' ');
        final mine = ph(item[0] as String).split(' ');
        expect(mine.length, ref.length, reason: 'word count of: ${item[0]}');
        for (var i = 0; i < ref.length; i++) {
          words++;
          if (ref[i] == mine[i]) strict++;
          if (loose(ref[i]) == loose(mine[i])) looseOk++;
        }
      }
      expect(words, greaterThan(300));
      expect(strict / words, greaterThan(0.94), reason: 'strict $strict/$words');
      expect(looseOk / words, greaterThan(0.97), reason: 'loose $looseOk/$words');
    });
  });

}
