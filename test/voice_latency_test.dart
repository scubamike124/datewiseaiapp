// Voice latency and Kokoro reliability (the build 55319 regression): the coach starts talking after the first
// sentence of a streamed reply instead of after the whole reply, the next sentence renders while one plays, a required
// Kokoro is retried on the next reply instead of staying silent for 30 s, and a streamed reply is read exactly once,
// in order, in English and Spanish for all four coaches. Fake renderer, fake player and a fake flutter_tts channel;
// no device, server or network.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:datewise_ai/avatar/kokoro_audio_backend.dart';
import 'package:datewise_ai/l10n/l10n.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/reply_options.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:datewise_ai/services/reply_language.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/speech_text.dart';
import 'package:datewise_ai/services/voice_service.dart';

/// A clip player whose clips "play" for [clip] after play().
class _TimedPlayer implements KokoroClipPlayer {
  _TimedPlayer(this.clock, {this.clip = const Duration(milliseconds: 150)});
  final Stopwatch clock;
  final Duration clip;
  final _playing = StreamController<bool>.broadcast();
  final plays = <int>[];
  final ends = <int>[];
  Timer? _end;

  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Future<void> load(Uri audioUrl) async {}
  @override
  Future<void> play() async {
    plays.add(clock.elapsedMilliseconds);
    scheduleMicrotask(() => _playing.add(true));
    _end = Timer(clip, () {
      ends.add(clock.elapsedMilliseconds);
      _playing.add(false);
    });
  }

  @override
  Future<void> stop() async => _end?.cancel();
}

/// A renderer that takes [render] per request, one at a time like the real one, and records what it was asked.
class _Renderer {
  _Renderer(this.clock, {this.render = const Duration(milliseconds: 100)});
  final Stopwatch clock;
  final Duration render;
  int status = 200;
  final requests = <Map<String, dynamic>>[];
  final sentAt = <int>[];
  Future<void> _queue = Future.value();

  http.Client get client => MockClient((request) {
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        sentAt.add(clock.elapsedMilliseconds);
        final done = _queue.then((_) => Future<void>.delayed(render));
        _queue = done;
        return done.then((_) => http.Response(
            jsonEncode({
              'timeline': {
                'fps': 25,
                'sentences': [
                  {'text': 'x', 'start_s': 0.0, 'duration_s': 0.1, 'mouth': [0.3, 0.5]},
                ],
              },
              'audio_url': '/clips/${requests.length}.wav',
            }),
            status));
      });
}

const _replyEn = "That's a great question. When you open with something specific from their profile, it shows you "
    'read it. Try asking about the hiking photo. Keep it light and let them lead.';

Future<void> _until(bool Function() done, {Duration timeout = const Duration(seconds: 5)}) async {
  final clock = Stopwatch()..start();
  while (!done()) {
    if (clock.elapsed > timeout) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<String> ttsCalls;
  late List<String> ttsSpoken;
  final deviceVoices = [
    {'name': 'Ava', 'locale': 'en-US', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'en.Ava'},
    {'name': 'Paulina', 'locale': 'es-MX', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'es.Paulina'},
  ];

  setUp(() {
    ttsCalls = [];
    ttsSpoken = [];
    DeviceVoiceService.useAudioPath = true;
    DeviceVoiceService.pauseFor = (_) async {};
    EntitlementToken.update('test-entitlement');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      ttsCalls.add(call.method);
      if (call.method == 'speak') ttsSpoken.add('${call.arguments}');
      return 1;
    });
  });

  tearDown(() {
    DeviceVoiceService.useAudioPath = false;
    DeviceVoiceService.pauseFor = (d) => Future<void>.delayed(d);
    DeviceVoiceService.requireKokoro = false;
    DeviceVoiceService.kokoroStartTimeout = const Duration(seconds: 10);
    DeviceVoiceService.kokoroRetryDelay = const Duration(seconds: 30);
    EntitlementToken.update(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  (DeviceVoiceService, _Renderer, _TimedPlayer, Stopwatch) kokoro({
    Duration render = const Duration(milliseconds: 100),
    Duration clip = const Duration(milliseconds: 150),
  }) {
    final clock = Stopwatch()..start();
    final renderer = _Renderer(clock, render: render);
    final player = _TimedPlayer(clock, clip: clip);
    final backend = KokoroSpeechAudioBackend(
        baseUrl: Uri.parse('https://speech.example.test'), player: player, client: renderer.client);
    final voice = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: backend);
    return (voice, renderer, player, clock);
  }

  /// Streams [reply] word by word, one word every [every], to [voice] as the chat screen does.
  Future<int> stream(DeviceVoiceService voice, String reply, Coach coach,
      {Duration every = const Duration(milliseconds: 25), Object key = 'm1'}) async {
    final words = reply.split(' ');
    var text = '';
    final clock = Stopwatch()..start();
    for (final word in words) {
      text = text.isEmpty ? word : '$text $word';
      await voice.speakStreaming(text, coach, done: false, key: key);
      await Future<void>.delayed(every);
    }
    await voice.speakStreaming(parseReply(text).body, coach, done: true, key: key);
    return clock.elapsedMilliseconds;
  }

  group('latency budget (fakes)', () {
    test('the first sentence plays while the rest of the reply is still arriving', () async {
      final (voice, renderer, player, clock) = kokoro();
      final replyMs = await stream(voice, _replyEn, Coaches.ava);
      await _until(() => player.plays.isNotEmpty);
      // The first sentence ("That's a great question.") is complete after 5 words = 125 ms (plus one word to see the
      // boundary). Budget: that, plus one 100 ms render, plus 150 ms slack for the fakes.
      expect(player.plays.first, lessThan(150 + 100 + 150),
          reason: 'first audio at ${player.plays.first} ms; the whole reply took $replyMs ms to arrive');
      expect(player.plays.first, lessThan(replyMs), reason: 'build 55319 waited for the whole reply');
      expect(renderer.requests.first['text'], "That's a great question.");
      await voice.stop();
    });

    test('the next sentence renders while the current one plays (no render gap between sentences)', () async {
      final (voice, renderer, player, clock) =
          kokoro(render: const Duration(milliseconds: 200), clip: const Duration(milliseconds: 250));
      await voice.speak('One short line. Then another line. And a third line.', Coaches.ethan);
      await _until(() => player.ends.length == 3);
      // The second request goes out right after the first, not after the first clip has ended.
      expect(renderer.sentAt[1], lessThan(player.ends.first));
      // Three renders back to back would be 3 x (200 + 250) = 1350 ms; pipelined: 200 + 3 x 250 plus slack.
      expect(player.ends.last, lessThan(1150), reason: 'clips ended at ${player.ends}');
      // Gap between the end of one clip and the start of the next stays small.
      for (var i = 1; i < 3; i++) {
        expect(player.plays[i] - player.ends[i - 1], lessThan(120), reason: 'gap before sentence ${i + 1}');
      }
      await voice.stop();
    });

    test('Kokoro is retried on the next reply, never replaced by Apple (build 55319 stayed silent for 30 s)', () async {
      final (voice, renderer, player, clock) = kokoro();
      renderer.status = 503;
      await voice.speak('First reply.', Coaches.ava);
      await _until(() => renderer.requests.length == 1);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(renderer.requests, hasLength(1), reason: 'the "voice unavailable" notice is a bundled clip, not a render');
      expect(ttsCalls.where((c) => c == 'speak'), isEmpty, reason: 'no Apple voice in place of Kokoro');
      renderer.status = 200;
      await voice.speak('Second reply.', Coaches.ava);
      await _until(() => player.plays.isNotEmpty);
      expect(renderer.requests.last['text'], 'Second reply.');
      await voice.stop();
    });

    test('Kokoro (no Apple fallback) waits long enough for a cold renderer before giving up', () {
      expect(DeviceVoiceService.kokoroStartTimeout, const Duration(seconds: 10));
      final source = File('lib/services/voice_service.dart').readAsStringSync();
      expect(source, contains('static Duration kokoroStartTimeout = const Duration(seconds: 10);'));
    });

    test('the long first sentence of a reply is cut at a comma so its first audio renders fast', () async {
      final (voice, renderer, player, clock) = kokoro();
      const long = 'When you open with something specific from their profile, it shows you actually read it and care. '
          'Try that.';
      await voice.speak(long, Coaches.ava);
      await _until(() => renderer.requests.length >= 2);
      expect(renderer.requests.first['text'], 'When you open with something specific from their profile,');
      expect(renderer.requests[1]['text'], 'it shows you actually read it and care.');
      await voice.stop();
    });
  });

  group('streamed replies are read exactly once, in order', () {
    final replies = <Coach, String>{
      Coaches.ava: "Love that you're asking. Dr. Lee said it best: be curious. Here's a draft you can send.\n\n"
          '1. Ask about the trip.\n2. Share one detail of yours.\n\nOPTIONS: Draft | "Hey! That trail looks unreal. '
          'Where was it?"',
      Coaches.ethan: "Easy fix. Don't overthink it, just ask her what she's up to this weekend. Keep it short.",
      Coaches.sofia: '¡Qué buena pregunta! ¿Ya le escribiste algo? Prueba con algo sencillo y cercano, por ejemplo '
          'sobre su perro. La Sra. Gómez diría lo mismo.\n\nOPTIONS: Borrador | "¡Hola! ¿Cómo se llama tu perro?"',
      Coaches.diego: 'Vamos por partes. Primero, nombra lo que sí puedes controlar. Después, propón un plan concreto '
          'para el sábado.',
    };

    for (final entry in replies.entries) {
      final coach = entry.key;
      test('${coach.name}: same sentences as the complete reply, the coach voice, the reply language', () async {
        final whole = kokoro(render: const Duration(milliseconds: 5), clip: const Duration(milliseconds: 5));
        await whole.$1.speak(parseReply(entry.value).body, coach);
        await _until(() => whole.$3.ends.length == whole.$2.requests.length && whole.$2.requests.isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final expected = whole.$2.requests.map((r) => r['text']).join(' ');

        final streamed = kokoro(render: const Duration(milliseconds: 5), clip: const Duration(milliseconds: 5));
        await stream(streamed.$1, entry.value, coach, every: const Duration(milliseconds: 2));
        await _until(() => streamed.$3.ends.length == streamed.$2.requests.length && streamed.$2.requests.isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final spoken = streamed.$2.requests.map((r) => r['text'] as String).toList();

        String words(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
        expect(words(spoken.join(' ')), words(expected), reason: 'spoken pieces: $spoken');
        expect(spoken.join(' '), isNot(contains('OPTIONS')));
        expect(spoken.join(' '), isNot(contains('Borrador')));
        for (final r in streamed.$2.requests) {
          expect(r['voice'], CoachVoiceProfile.of(coach).kokoroVoice);
          expect(r['lang'], coach.language == CoachLanguage.es ? 'es' : 'en-us');
        }
        expect(ttsCalls.where((c) => c == 'speak'), isEmpty);
        await whole.$1.stop();
        await streamed.$1.stop();
      });
    }

    test('a stopped reply is not restarted by the rest of its stream', () async {
      final (voice, renderer, player, clock) = kokoro();
      await voice.speakStreaming('First sentence. Second', Coaches.ava, done: false, key: 'm1');
      await _until(() => renderer.requests.isNotEmpty);
      await voice.stop();
      final asked = renderer.requests.length;
      await voice.speakStreaming('First sentence. Second sentence. Third', Coaches.ava, done: false, key: 'm1');
      await voice.speakStreaming('First sentence. Second sentence. Third one.', Coaches.ava, done: true, key: 'm1');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(renderer.requests.length, asked);
      // The next message is read normally.
      await voice.speakStreaming('A new reply. More', Coaches.ava, done: false, key: 'm2');
      await _until(() => renderer.requests.length > asked);
      expect(renderer.requests.last['text'], 'A new reply.');
      await voice.stop();
    });
  });

  /// Streams [reply] in pieces of [size] characters (so pieces split inside words, "OPTIONS" and line breaks), then
  /// sends the final text as is ([finalText], default [reply]).
  Future<void> streamPieces(DeviceVoiceService voice, String reply, Coach coach,
      {int size = 3, String? finalText, Object key = 'p1'}) async {
    for (var end = size; end < reply.length; end += size) {
      await voice.speakStreaming(reply.substring(0, end), coach, done: false, key: key);
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await voice.speakStreaming(finalText ?? reply, coach, done: true, key: key);
  }

  Future<List<String>> spokenBy(_Renderer renderer, _TimedPlayer player) async {
    await _until(() => renderer.requests.isNotEmpty && player.ends.length == renderer.requests.length);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _until(() => player.ends.length == renderer.requests.length);
    return [for (final r in renderer.requests) r['text'] as String];
  }

  group('review fixes', () {
    const optionsReply = 'Great question. Try this.\n\nOPTIONS: Safe | "That trail looks unreal. Where was it?" || '
        'Playful | "Hi."\n';

    test('B1: the OPTIONS line is never spoken, even with a line break after it and pieces split inside it', () async {
      expect(SpeechText.streamingPrefix(optionsReply), 'Great question.');
      expect(SpeechText.streamingPrefix('$optionsReply More text. And more'), 'Great question.');
      expect(SpeechText.streamingPrefix('Great question. Try this.\nOPT'), 'Great question.');
      expect(SpeechText.speakable(optionsReply), 'Great question. Try this.');
      for (final size in [1, 2, 3, 7, 11]) {
        final (voice, renderer, player, _) =
            kokoro(render: const Duration(milliseconds: 2), clip: const Duration(milliseconds: 2));
        await streamPieces(voice, optionsReply, Coaches.ava, size: size);
        final spoken = await spokenBy(renderer, player);
        expect(spoken, ['Great question.', 'Try this.'], reason: 'pieces of $size');
        await voice.stop();
      }
    });

    test('B2: a reply that starts with nothing speakable is still read from its first speakable sentence', () async {
      for (final start in ['😀😀', 'https://example.com/trail', '(laughs)', '---']) {
        final (voice, renderer, player, _) =
            kokoro(render: const Duration(milliseconds: 2), clip: const Duration(milliseconds: 2));
        await streamPieces(voice, '$start\n\nHello there. How are you today? Fine.', Coaches.ava, size: 4);
        expect(await spokenBy(renderer, player), ['Hello there.', 'How are you today?', 'Fine.'], reason: start);
        await voice.stop();
      }
      // Nothing speakable at all: nothing is asked for, and nothing waits forever.
      final (voice, renderer, _, _) = kokoro();
      await streamPieces(voice, '😀 🎉', Coaches.ava, size: 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(renderer.requests, isEmpty);
      expect(voice.speaking.value, isFalse);
    });

    test('N4: carriage returns in the final text do not drop the end of a streamed reply', () async {
      final (voice, renderer, player, _) =
          kokoro(render: const Duration(milliseconds: 2), clip: const Duration(milliseconds: 2));
      const reply = 'First line here.\r\n\r\nSecond line here. Third one ends it.';
      await streamPieces(voice, reply, Coaches.ava, size: 5);
      expect(await spokenBy(renderer, player), ['First line here.', 'Second line here.', 'Third one ends it.']);
      await voice.stop();
    });

    test('N3: a prefetched render that failed is asked for again, not treated as a failure', () async {
      final clock = Stopwatch()..start();
      final player = _TimedPlayer(clock);
      var calls = 0;
      final backend = KokoroSpeechAudioBackend(
        baseUrl: Uri.parse('https://speech.example.test'),
        player: player,
        client: MockClient((request) async {
          calls++;
          if (calls == 1) return http.Response('{"error":"speech_unavailable"}', 503);
          return http.Response(
              jsonEncode({
                'timeline': {
                  'fps': 25,
                  'sentences': [
                    {'text': 'x', 'start_s': 0.0, 'duration_s': 0.1, 'mouth': [0.3]},
                  ],
                },
                'audio_url': '/clips/a.wav',
              }),
              200);
        }),
      );
      addTearDown(backend.dispose);
      backend.prefetch('Hola.', 'ef_dora', 'es-MX', .45);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await backend.speak(text: 'Hola.', voice: 'ef_dora', language: 'es-MX', rate: .45, pitch: 1);
      expect(calls, 2);
      expect(player.plays, hasLength(1));
    });

    test('N5: the Apple voice reads a streamed reply in order, each sentence once, like the complete reply', () async {
      DeviceVoiceService.useAudioPath = false;
      Future<void> native(String method) async {
        const codec = StandardMethodCodec();
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage('flutter_tts', codec.encodeMethodCall(MethodCall(method)), (_) {});
        await Future<void>.delayed(Duration.zero);
      }

      Future<List<String>> finish() async {
        for (var i = 0; i < 20; i++) {
          await native('speak.onComplete');
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
        final out = [...ttsSpoken];
        ttsSpoken.clear();
        return out;
      }

      const replies = [
        "That's a great question. When you open with something specific, it shows you read it. Keep it light.",
        '¡Qué buena pregunta! ¿Ya le escribiste algo? Prueba con algo sencillo.\n\nOPTIONS: Borrador | "¡Hola! ¿Qué tal?"',
      ];
      for (final reply in replies) {
        final coach = reply.startsWith('¡') ? Coaches.sofia : Coaches.ava;
        final whole = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices);
        await whole.speak(parseReply(reply).body, coach);
        final expected = await finish();
        await whole.stop();

        final streamed = DeviceVoiceService.forTesting(FlutterTts(), deviceVoices);
        // The Apple voice finishes each sentence while the reply is still arriving.
        final words = reply.split(' ');
        for (var i = 1; i <= words.length; i++) {
          await streamed.speakStreaming(words.take(i).join(' '), coach, done: false, key: 'a');
          await native('speak.onComplete');
        }
        await streamed.speakStreaming(parseReply(reply).body, coach, done: true, key: 'a');
        final got = await finish();
        expect(got, expected);
        expect(got.toSet(), hasLength(got.length), reason: 'no sentence twice');
        expect(got.join(' '), isNot(contains('Borrador')));
        await streamed.stop();
      }
    });
  });

  group('SpeechText streaming helpers', () {
    test('only complete sentences are ready while a reply arrives', () {
      expect(SpeechText.streamingPrefix('Hello there'), '');
      expect(SpeechText.streamingPrefix('Hello there.'), '', reason: 'the next sentence has not started yet');
      expect(SpeechText.streamingPrefix('Hello there. How'), 'Hello there.');
      expect(SpeechText.streamingPrefix('**Try this.** Then'), '**Try this.**');
      expect(SpeechText.streamingPrefix('¡Hola! ¿Qué'), '¡Hola!');
      expect(SpeechText.streamingPrefix('Talk to Dr. Lee'), '', reason: 'not after an abbreviation');
      expect(SpeechText.streamingPrefix('Steps:\n\n1. Ask'), 'Steps:', reason: 'not after a list number');
      expect(SpeechText.streamingPrefix('Done. Here it is.\nOPTIONS: Draft | "Hi. How'), 'Done.');
      expect(SpeechText.streamingPrefix('Done. Here it is.\nOP'), 'Done.');
    });

    test('quickStart cuts only a long first chunk, at a clause, keeping both pieces readable', () {
      final short = [const SpeechChunk('Short one.', Duration.zero)];
      expect(SpeechText.quickStart(short), same(short));
      final cut = SpeechText.quickStart(
          [const SpeechChunk('Cuando empiezas con algo concreto de su perfil, demuestras que de verdad lo leíste.', Duration.zero)]);
      expect(cut.map((c) => c.text), ['Cuando empiezas con algo concreto de su perfil,', 'demuestras que de verdad lo leíste.']);
      expect(cut.first.pause, SpeechText.clausePause);
    });
  });

  group('coach voices (four coaches, both languages)', () {
    test('each coach has its own Kokoro preset, native to the coach language, at a natural speed', () {
      final expected = {
        Coaches.ava: ('af_heart', CoachLanguage.en),
        Coaches.ethan: ('am_michael', CoachLanguage.en),
        Coaches.sofia: ('ef_dora', CoachLanguage.es),
        Coaches.diego: ('em_alex', CoachLanguage.es),
      };
      for (final MapEntry(key: coach, value: (preset, language)) in expected.entries) {
        final profile = CoachVoiceProfile.of(coach);
        expect(profile.kokoroVoice, preset, reason: coach.name);
        expect(coach.language, language, reason: coach.name);
        // Kokoro: a = American English, e = Spanish; f / m = the coach's gender.
        expect(preset[0], language == CoachLanguage.es ? 'e' : 'a', reason: coach.name);
        expect(preset[1], coach.gender == CoachGender.female ? 'f' : 'm', reason: coach.name);
        final speed = KokoroSpeechAudioBackend.speedOf(preset, profile.rate);
        expect(speed, inInclusiveRange(0.8, 1.0), reason: '${coach.name} speed $speed');
      }
      expect({for (final c in Coaches.all) CoachVoiceProfile.of(c).kokoroVoice}.length, 4);
    });

    test('the renderer reads Spanish with the Latin American phonemizer and knows every coach preset', () {
      final render = File('backend/kokoro/render.py').readAsStringSync();
      expect(render, contains('"es-419" if request["lang"] == "es"'));
      final contract = File('backend/kokoro_speech.mjs').readAsStringSync();
      for (final c in Coaches.all) {
        expect(contract, contains("${CoachVoiceProfile.of(c).kokoroVoice}:"));
      }
    });
  });

  group('Spanish speech recognition and localization (kept from build 55319)', () {
    test('Spanish coaches listen in Latin American Spanish first, with regional fallbacks', () {
      expect(SpeechService.localesFor(CoachLanguage.es), ['es-MX', 'es-US', 'es-ES', 'es']);
      expect(SpeechService.localesFor(Coaches.sofia.language).first, 'es-MX');
      expect(SpeechService.localesFor(Coaches.diego.language).first, 'es-MX');
      // iOS lists locales with a hyphen, Android with an underscore: both are matched and kept as the device spells
      // them.
      expect(SpeechService.pickLocale(['en-US', 'es-US', 'es-MX'], SpeechService.localesFor(CoachLanguage.es)), 'es-MX');
      expect(SpeechService.pickLocale(['es_US'], SpeechService.localesFor(CoachLanguage.es)), 'es_US');
      expect(SpeechService.pickLocale(['es-419'], SpeechService.localesFor(CoachLanguage.es)), 'es-419');
    });

    test('the microphone follows the language the user last spoke', () {
      ChatMessage user(String text) =>
          ChatMessage(id: text, role: MessageRole.user, text: text, createdAt: DateTime(2026));
      expect(ReplyLanguage.forMic(Coaches.sofia, const []), CoachLanguage.es);
      expect(ReplyLanguage.forMic(Coaches.ava, [user('Hola, ¿me ayudas con mi perfil de citas?')]), CoachLanguage.es);
      expect(ReplyLanguage.forMic(Coaches.diego, [user('Can you help me with my dating profile?')]), CoachLanguage.en);
    });

    test('voice notices are shown in the language being recognized', () {
      final es = lookupAppLocalizations(AppLocales.of(CoachLanguage.es));
      final en = lookupAppLocalizations(AppLocales.of(CoachLanguage.en));
      expect(es.voiceNoSpeech, 'No te escuché. Toca el micrófono e inténtalo de nuevo.');
      for (final (a, b) in [
        (es.voiceNoSpeech, en.voiceNoSpeech),
        (es.coachPlaybackUnavailable, en.coachPlaybackUnavailable),
        (es.voiceLanguageUnsupported, en.voiceLanguageUnsupported),
        (es.voiceRecognitionUnavailable, en.voiceRecognitionUnavailable),
      ]) {
        expect(a, isNot(b));
      }
      final chat = File('lib/screens/chat_screen.dart').readAsStringSync();
      expect(chat, contains('lookupAppLocalizations(AppLocales.of('));
      expect(chat, contains('ReplyLanguage.forMic(_state.selectedCoach, _state.activeThread?.messages'));
    });

    test('iOS continuous dictation preserves locale and Apple recognition availability', () {
      final speech = File('lib/services/speech_service.dart').readAsStringSync();
      expect(speech, contains("invokeMethod<Object?>('start', locale.replaceAll('_', '-'))"));
      // The recognition loop is AI LIVE's duplex listener; the locale comes from Dart and on-device mode is used only
      // where the device supports it for that locale.
      final swift = File('ios/Runner/AmberDuplexListener.swift').readAsStringSync();
      expect(swift, contains('SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))'));
      expect(swift, isNot(contains('requiresOnDeviceRecognition = true')));
      expect(swift, contains('requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition'));
    });
  });
}
