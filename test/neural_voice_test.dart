// The on-device neural voice, pieces that need no device: the voice catalog and its licenses, number spelling, the
// Spanish phonemizer (checked against espeak-ng output saved in test/fixtures), and the download / checksum / unpack
// of a voice pack (fake HTTP, real files, a real tar.bz2).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/english_text.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_library.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_notices.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_store.dart';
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

    test('a voice folder left by an earlier model under the same id is not "installed" (it is downloaded again)', () {
      final dir = Directory.systemTemp.createTempSync('neural_stale');
      addTearDown(() => dir.deleteSync(recursive: true));
      final v = NeuralVoices.enFemale;
      File('${dir.path}/${v.id}/model.onnx').createSync(recursive: true);
      File('${dir.path}/${v.id}/tokens.txt').writeAsStringSync('x');
      File('${dir.path}/lexicon-en-us.txt').writeAsStringSync('x');
      File('${dir.path}/lexicon-en-us.txt.ok').writeAsStringSync('x');
      final ready = File('${dir.path}/${v.id}/ready.json');
      final store = NeuralVoiceStore(root: dir);
      ready.writeAsStringSync('{"voice":"en_US-kristin-medium","archiveSha256":"c2206f572df2956c50b1ae3367eebce3853c663e890cba8048cd62b1e4dbe6c7"}');
      expect(store.isInstalled(v), isFalse, reason: 'the old Kristin pack must not speak as Ava');
      ready.writeAsStringSync('{"voice":"${v.name}","archiveSha256":"${v.archiveSha256}"}');
      expect(store.isInstalled(v), isTrue);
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

  group('voice pack download', () {
    late Directory dir;
    late Uint8List archiveBytes;
    late String archiveSha;

    NeuralVoice voice(String url, {String? sha, int? bytes, NeuralDownload? lexicon}) => NeuralVoice(
          id: 'es-m',
          language: CoachLanguage.es,
          gender: CoachGender.male,
          name: 'es_MX-test-medium',
          archiveUrl: url,
          archiveSha256: sha ?? archiveSha,
          archiveBytes: bytes ?? archiveBytes.length,
          modelName: 'es_MX-test-medium.onnx',
          locale: 'es-MX',
          espeakVoice: 'es-419',
          license: 'test',
          speed: 1.0,
          lexicon: lexicon,
        );

    setUp(() {
      dir = Directory.systemTemp.createTempSync('neural_store_test');
      final tar = Archive()
        ..addFile(ArchiveFile('vits-piper-test/es_MX-test-medium.onnx', 11, utf8.encode('onnx-bytes!')))
        ..addFile(ArchiveFile('vits-piper-test/tokens.txt', 6, utf8.encode('a 1\n b')))
        ..addFile(ArchiveFile('vits-piper-test/MODEL_CARD', 4, utf8.encode('card')))
        ..addFile(ArchiveFile('vits-piper-test/espeak-ng-data/es_dict', 5, utf8.encode('gpl!!')));
      archiveBytes = Uint8List.fromList(BZip2Encoder().encodeBytes(TarEncoder().encodeBytes(tar)));
      archiveSha = sha256.convert(archiveBytes).toString();
    });

    tearDown(() => dir.deleteSync(recursive: true));

    MockClient serving(Map<String, List<int>> files, {List<String>? requests, int status = 200}) => MockClient.streaming((req, _) async {
          requests?.add(req.url.toString());
          final body = files[req.url.toString()];
          if (body == null) return http.StreamedResponse(const Stream.empty(), 404);
          return http.StreamedResponse(Stream.fromIterable([body.sublist(0, body.length ~/ 2), body.sublist(body.length ~/ 2)]), status);
        });

    test('downloads, checks the pinned checksum, unpacks only the model and tokens, and marks the voice ready', () async {
      final v = voice('https://voices.example.test/pack.tar.bz2');
      final store = NeuralVoiceStore(root: dir, client: serving({v.archiveUrl: archiveBytes}));
      final states = <NeuralInstallPhase>[];
      store.addListener(() => states.add(store.stateOf(v.id).phase));
      expect(store.isInstalled(v), isFalse);

      expect(await store.install(v), isTrue);
      expect(store.isInstalled(v), isTrue);
      expect(store.stateOf(v.id).ready, isTrue);
      expect(states, containsAllInOrder([NeuralInstallPhase.downloading, NeuralInstallPhase.installing, NeuralInstallPhase.ready]));
      final paths = store.pathsOf(v)!;
      expect(File(paths.model).readAsStringSync(), 'onnx-bytes!');
      expect(File(paths.tokens).readAsStringSync(), 'a 1\n b');
      expect(Directory('${dir.path}/es-m/espeak-ng-data').existsSync(), isFalse, reason: 'the GPL espeak data is not kept');
      expect(File('${dir.path}/es-m.tar.bz2.part').existsSync(), isFalse, reason: 'the archive is deleted after unpacking');
      expect(Directory('${dir.path}/es-m.installing').existsSync(), isFalse);

      // A new store over the same folder finds it again.
      final again = NeuralVoiceStore(root: dir);
      expect(again.isInstalled(v), isTrue);
    });

    test('a download that does not match the pinned checksum is discarded and nothing is installed', () async {
      final tampered = Uint8List.fromList(archiveBytes)..[archiveBytes.length ~/ 2] ^= 0xff;
      final v = voice('https://voices.example.test/pack.tar.bz2');
      final store = NeuralVoiceStore(root: dir, client: serving({v.archiveUrl: tampered}));
      expect(await store.install(v), isFalse);
      final s = store.stateOf(v.id);
      expect(s.phase, NeuralInstallPhase.failed);
      expect(s.error, contains('checksum'));
      expect(s.failure, NeuralFailure.checksum);
      expect(store.isInstalled(v), isFalse);
      expect(dir.listSync().where((e) => !e.path.endsWith('.lock')), isEmpty, reason: 'no partial file is left behind');
    });

    test('plain HTTP is refused before any request is made', () async {
      final requests = <String>[];
      final v = voice('http://voices.example.test/pack.tar.bz2');
      final store = NeuralVoiceStore(root: dir, client: serving({v.archiveUrl: archiveBytes}, requests: requests));
      expect(await store.install(v), isFalse);
      expect(requests, isEmpty);
      expect(store.stateOf(v.id).error, contains('HTTPS'));
    });

    test('a server error leaves the voice not installed, and a retry works', () async {
      final v = voice('https://voices.example.test/pack.tar.bz2');
      final files = <String, List<int>>{};
      final store = NeuralVoiceStore(root: dir, client: serving(files));
      expect(await store.install(v), isFalse);
      expect(store.stateOf(v.id).phase, NeuralInstallPhase.failed);
      files[v.archiveUrl] = archiveBytes;
      expect(await store.install(v), isTrue);
      expect(store.isInstalled(v), isTrue);
    });

    test('a download far larger than the pinned size is stopped', () async {
      final v = voice('https://voices.example.test/pack.tar.bz2', bytes: 100);
      final big = Uint8List(3 << 20);
      final store = NeuralVoiceStore(root: dir, client: serving({v.archiveUrl: big}));
      expect(await store.install(v), isFalse);
      expect(store.stateOf(v.id).error, contains('larger'));
    });

    test('cancel stops a download and removes the partial file', () async {
      final v = voice('https://voices.example.test/pack.tar.bz2');
      final gate = Completer<void>();
      final client = MockClient.streaming((req, _) async {
        Stream<List<int>> body() async* {
          yield archiveBytes.sublist(0, 10);
          await gate.future;
          yield archiveBytes.sublist(10);
        }

        return http.StreamedResponse(body(), 200);
      });
      final store = NeuralVoiceStore(root: dir, client: client);
      final running = store.install(v);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(store.stateOf(v.id).phase, NeuralInstallPhase.downloading);
      store.cancel(v.id);
      gate.complete();
      expect(await running, isFalse);
      expect(store.stateOf(v.id).phase, NeuralInstallPhase.none, reason: 'canceled is not an error');
      expect(dir.listSync(), isEmpty);
    });

    test('the English lexicon is fetched and checked once and shared by both English voices', () async {
      final lexBytes = utf8.encode('hello || h ə l o ʊ\n');
      final lex = NeuralDownload(
          url: 'https://voices.example.test/lexicon-en-us.txt',
          sha256: sha256.convert(lexBytes).toString(),
          bytes: lexBytes.length,
          fileName: 'lexicon-en-us.txt');
      final requests = <String>[];
      final a = voice('https://voices.example.test/a.tar.bz2', lexicon: lex);
      final store = NeuralVoiceStore(
          root: dir, client: serving({a.archiveUrl: archiveBytes, lex.url: lexBytes}, requests: requests));
      expect(await store.install(a), isTrue);
      expect(store.pathsOf(a)!.lexicon, '${dir.path}/lexicon-en-us.txt');
      expect(requests, [lex.url, a.archiveUrl]);
      final merged = File('${dir.path}/lexicon-en-us.txt').readAsStringSync();
      expect(merged, startsWith('hello || h ə l o ʊ'));
      expect(merged, contains('\nor || ɔː ɹ\n'), reason: 'words the shipped lexicon lacks are added after its checksum is verified');

      // The second English voice finds the lexicon already verified: only its own pack is requested.
      final b = NeuralVoice(
          id: 'en-m',
          language: CoachLanguage.en,
          gender: CoachGender.male,
          name: 'es_MX-test-medium',
          archiveUrl: 'https://voices.example.test/b.tar.bz2',
          archiveSha256: archiveSha,
          archiveBytes: archiveBytes.length,
          modelName: 'es_MX-test-medium.onnx',
          locale: 'en-US',
          espeakVoice: 'en-us',
          license: 'test',
          speed: 1,
          lexicon: lex);
      final store2 = NeuralVoiceStore(root: dir, client: serving({b.archiveUrl: archiveBytes}, requests: requests));
      expect(await store2.install(b), isTrue);
      expect(requests.where((r) => r == lex.url), hasLength(1));
    });

    test('redirects are followed only over HTTPS, and not forever', () async {
      final v = voice('https://voices.example.test/pack.tar.bz2');
      final hops = <String>[];
      final client = MockClient.streaming((req, _) async {
        hops.add(req.url.toString());
        expect(req.followRedirects, isFalse, reason: 'redirects are handled by hand');
        if (req.url.host == 'voices.example.test') {
          return http.StreamedResponse(const Stream.empty(), 302, headers: {'location': 'https://cdn.example.test/blob'});
        }
        return http.StreamedResponse(Stream.value(archiveBytes), 200);
      });
      final store = NeuralVoiceStore(root: dir, client: client);
      expect(await store.install(v), isTrue);
      expect(hops, ['https://voices.example.test/pack.tar.bz2', 'https://cdn.example.test/blob']);

      final down = MockClient.streaming((req, _) async =>
          http.StreamedResponse(const Stream.empty(), 302, headers: {'location': 'http://cdn.example.test/blob'}));
      final s2 = NeuralVoiceStore(root: Directory.systemTemp.createTempSync('neural_redirect'), client: down);
      expect(await s2.install(v), isFalse);
      expect(s2.stateOf(v.id).error, contains('HTTPS'));

      final loop = MockClient.streaming((req, _) async =>
          http.StreamedResponse(const Stream.empty(), 302, headers: {'location': 'https://voices.example.test/again'}));
      final s3 = NeuralVoiceStore(root: Directory.systemTemp.createTempSync('neural_redirect'), client: loop);
      expect(await s3.install(v), isFalse);
      expect(s3.stateOf(v.id).error, contains('redirects'));
    });

    Uint8List packOf(Archive tar) => Uint8List.fromList(BZip2Encoder().encodeBytes(TarEncoder().encodeBytes(tar)));

    test('a hostile pack is refused: a path with .. or an absolute path installs nothing', () async {
      for (final evil in ['vits/../../model.onnx', '/etc/model.onnx']) {
        final bytes = packOf(Archive()
          ..addFile(ArchiveFile(evil, 4, utf8.encode('evil')))
          ..addFile(ArchiveFile('vits-piper-test/es_MX-test-medium.onnx', 3, utf8.encode('ok!')))
          ..addFile(ArchiveFile('vits-piper-test/tokens.txt', 3, utf8.encode('a 1'))));
        final root = Directory.systemTemp.createTempSync('neural_hostile');
        addTearDown(() => root.deleteSync(recursive: true));
        final v = voice('https://voices.example.test/pack.tar.bz2', sha: sha256.convert(bytes).toString(), bytes: bytes.length);
        final store = NeuralVoiceStore(root: root, client: serving({v.archiveUrl: bytes}));
        expect(await store.install(v), isFalse, reason: evil);
        expect(store.isInstalled(v), isFalse);
        expect(File('${root.path}/../model.onnx').existsSync(), isFalse);
      }
    });

    test('a symlink named model.onnx is not unpacked as the model', () async {
      final link = ArchiveFile('vits-piper-test/es_MX-test-medium.onnx', 0, <int>[])..symbolicLink = '/etc/passwd';
      final bytes = packOf(Archive()
        ..addFile(link)
        ..addFile(ArchiveFile('vits-piper-test/tokens.txt', 3, utf8.encode('a 1'))));
      final root = Directory.systemTemp.createTempSync('neural_link');
      addTearDown(() => root.deleteSync(recursive: true));
      final v = voice('https://voices.example.test/pack.tar.bz2', sha: sha256.convert(bytes).toString(), bytes: bytes.length);
      final store = NeuralVoiceStore(root: root, client: serving({v.archiveUrl: bytes}));
      expect(await store.install(v), isFalse);
      expect(store.isInstalled(v), isFalse);
      expect(store.stateOf(v.id).error, contains('model.onnx'));
    });

    test('remove deletes a voice', () async {
      final v = voice('https://voices.example.test/pack.tar.bz2');
      final store = NeuralVoiceStore(root: dir, client: serving({v.archiveUrl: archiveBytes}));
      await store.install(v);
      await store.remove(v);
      expect(store.isInstalled(v), isFalse);
      expect(store.stateOf(v.id).phase, NeuralInstallPhase.none);
    });
  });
}
