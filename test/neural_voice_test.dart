// The on-device neural voice, pieces that need no device: the voice catalog and its license, the text shaping, and the
// bundling of the voice model inside the app (assets/voices, fetched at build time).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/bundled_voices.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_notices.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/neural_voice/speech_text.dart';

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
      final own = {for (final c in Coaches.all) c.id: NeuralVoices.ownVoice(c).speakerId};
      expect(own.values.toSet(), hasLength(4), reason: 'four coaches, four different voices: $own');
      // Ava reads Spanish with Sofía's voice, Ethan with Diego's (as the Apple voices do).
      expect(NeuralVoices.forCoach(Coaches.ava, CoachLanguage.es).id, NeuralVoices.ownVoice(Coaches.sofia).id);
      expect(NeuralVoices.forCoach(Coaches.ethan, CoachLanguage.es).id, NeuralVoices.ownVoice(Coaches.diego).id);
    });

    test('the pack is HTTPS with a pinned SHA-256, and its license allows commercial use', () {
      expect(Uri.parse(NeuralPack.archiveUrl).scheme, 'https');
      expect(NeuralPack.archiveSha256, '82fa96f91c4ef8abaae3a14a3f4153facf88bed821d1f7331cec2700f432c427');
      expect(NeuralPack.archiveBytes, 128774318);
      expect(NeuralPack.archiveUrl, contains('sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2'));
      expect(NeuralPack.files, hasLength(7));
      expect(NeuralPack.license, allOf(contains('MIT'), contains('Open RAIL-M')));
      expect(NeuralPack.license.toLowerCase(), isNot(anyOf(contains('by-nc'), contains('noncommercial'), contains('non-commercial'))));
      expect(NeuralVoices.byId('nope'), isNull);
    });
  });

  group('the voices the owner approved by ear (2026-12-14)', () {
    // Coach voice, the publisher's voice name, its place in the pack's voice.bin, the language code and the locale.
    const table = {
      'en-f': ('F2', 1, 'en', 'en-US'), // Ava
      'en-m': ('M4', 8, 'en', 'en-US'), // Ethan
      'es-f': ('F1', 0, 'es', 'es-MX'), // Sofía
      'es-m': ('M1', 5, 'es', 'es-MX'), // Diego
    };

    test('each coach voice is exactly the approved voice, at the approved pace and quality steps', () {
      expect(NeuralVoices.all.map((v) => v.id), unorderedEquals(table.keys));
      for (final v in NeuralVoices.all) {
        final (style, sid, lang, locale) = table[v.id]!;
        expect(v.style, style, reason: v.id);
        expect(v.speakerId, sid, reason: '${v.id}: the voice inside the pack');
        // F1..F5 are 0..4 and M1..M5 are 5..9 in the pack (compared with the publisher's voice files).
        expect(v.speakerId, (style.startsWith('F') ? 0 : 5) + int.parse(style.substring(1)) - 1);
        expect(v.lang, lang, reason: v.id);
        expect(v.locale, locale, reason: v.id);
        expect(v.speed, 1.05, reason: 'the pace of the approved samples');
      }
      expect(NeuralPack.steps, 8, reason: 'the quality setting of the approved samples');
      expect(NeuralVoices.ownVoice(Coaches.ava).style, 'F2');
      expect(NeuralVoices.ownVoice(Coaches.ethan).style, 'M4');
      expect(NeuralVoices.ownVoice(Coaches.sofia).style, 'F1');
      expect(NeuralVoices.ownVoice(Coaches.diego).style, 'M1', reason: 'not M4: that is Ethan (owner decision)');
    });

    test('a bundled voice counts as installed only with every model file inside the app', () {
      final dir = Directory.systemTemp.createTempSync('bundled_voices');
      addTearDown(() => dir.deleteSync(recursive: true));
      final library = BundledVoices(dir.path);
      void put(String name, [String text = 'x']) =>
          (File('${dir.path}/${NeuralPack.folder}/$name')..createSync(recursive: true)).writeAsStringSync(text);
      for (final name in NeuralPack.files.skip(1)) {
        put(name);
      }
      for (final v in NeuralVoices.all) {
        expect(library.isInstalled(v), isFalse, reason: '${v.id}: one file is missing (the Apple voice speaks)');
      }
      put(NeuralPack.files.first);
      for (final v in NeuralVoices.all) {
        expect(library.isInstalled(v), isTrue, reason: v.id);
      }
      expect(library.pathsOf(NeuralVoices.enFemale)!.vocoder, library.pathsOf(NeuralVoices.esMale)!.vocoder,
          reason: 'the four coaches share one bundled model');
      expect(library.pathsOf(NeuralVoices.enFemale)!.voiceStyle, endsWith('supertonic-3/voice.bin'));
      put(NeuralPack.voiceStyle, '');
      expect(library.isInstalled(NeuralVoices.esMale), isFalse, reason: 'an empty file is not a voice');
    });

    test('the build bundles exactly the cataloged model: pubspec assets, fetch script, ignore rules and every iOS build job', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('- assets/voices/${NeuralPack.folder}/'));
      expect(RegExp(r'- assets/voices/').allMatches(pubspec), hasLength(1), reason: 'no earlier voice model is left in the app');
      expect(File('assets/voices/${NeuralPack.folder}/.gitkeep').existsSync(), isTrue, reason: 'the folder exists even before the model is fetched');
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
    expect(notice, allOf(contains('sherpa-onnx'), contains('ONNX Runtime'), contains('Supertone Inc.'), contains('BigScience Open RAIL-M License'),
        contains('Attachment A'), contains('MIT License')));
    for (final gone in ['Piper', 'CMU ARCTIC', 'claude-high', 'K' 'okoro']) {
      expect(notice, isNot(contains(gone)), reason: 'the earlier voices are not in the app any more');
    }
  });

  group('text shaping', () {
    test('marks written for the eye are not read aloud; words, numbers and both languages pass through', () {
      expect(NeuralSpeechText.prepare('Try **3** of today\u2019s tips & let\u2019s go \u{1F60A}.'), "Try 3 of today's tips and let's go.");
      expect(NeuralSpeechText.prepare('Hola, ¿cómo estás? Tienes 3 opciones.'), 'Hola, ¿cómo estás? Tienes 3 opciones.');
      expect(NeuralSpeechText.prepare('# Step_one: ask \u2014 then listen'), 'Step one: ask - then listen');
    });

    test('emoji or symbols alone are nothing to say', () {
      for (final t in ['', '   ', '\u{1F60A}', '\u{1F60A}\u{2764}\u{FE0F}', '¿¡ ... **', '\u2014']) {
        expect(NeuralSpeechText.prepare(t), isEmpty, reason: '"$t"');
      }
    });
  });

  test('quiet model output is brought up to a speaking level without clipping', () {
    final out = NeuralSpeechAudioBackend.atSpeakingLevel(Float32List.fromList([0.0, 0.3, -0.45, 0.1]));
    expect(out[2], closeTo(-0.9, 1e-6));
    expect(out[1], closeTo(0.6, 1e-6));
    final faint = NeuralSpeechAudioBackend.atSpeakingLevel(Float32List.fromList([0.01, -0.02]));
    expect(faint[1], closeTo(-0.08, 1e-6), reason: 'never more than four times louder');
    expect(NeuralSpeechAudioBackend.atSpeakingLevel(Float32List(3)), everyElement(0));
  });

  test('edge trimming keeps quiet speech, safety margins and internal pauses', () {
    final samples = Float32List(2000)
      ..[500] = 0.002
      ..[600] = 0.5
      ..[1200] = -0.002;
    final trimmed = NeuralSpeechAudioBackend.trimEdgePadding(samples, 1000);
    expect(trimmed, orderedEquals(samples.sublist(460, 1241)));
    expect(NeuralSpeechAudioBackend.trimEdgePadding(Float32List(100), 1000), hasLength(100));
  });

}
