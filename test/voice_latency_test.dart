// Voice latency and streamed replies: the coach starts talking after the first sentence of a streamed reply instead of
// after the whole reply, and a streamed reply is read exactly once, in order, in English and Spanish for all four
// coaches. A fake audio backend and a fake flutter_tts channel; no device, server or network.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/avatar/speech_audio.dart';
import 'package:datewise_ai/l10n/l10n.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/reply_options.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/reply_language.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/speech_text.dart';
import 'package:datewise_ai/services/voice_service.dart';

/// An audio backend on the device: every sentence it is given "plays" for [clip], and it records what it was asked.
class _Audio implements SpeechAudioBackend {
  _Audio(this.clock, {this.clip = const Duration(milliseconds: 150)});
  final Stopwatch clock;
  final Duration clip;
  final _events = StreamController<SpeechAudioEvent>.broadcast();
  final requests = <String>[];
  final plays = <int>[];
  final ends = <int>[];
  Timer? _end;

  @override
  Stream<SpeechAudioEvent> get events => _events.stream;

  @override
  Future<void> speak({required String text, String? voice, required String language, required double rate, required double pitch}) async {
    requests.add(text);
    plays.add(clock.elapsedMilliseconds);
    scheduleMicrotask(() => _events.add(const SpeechAudioStarted()));
    _end = Timer(clip, () {
      ends.add(clock.elapsedMilliseconds);
      _events.add(const SpeechAudioDone());
    });
  }

  @override
  Future<void> stop() async => _end?.cancel();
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      ttsCalls.add(call.method);
      if (call.method == 'speak') ttsSpoken.add('${call.arguments}');
      return 1;
    });
  });

  tearDown(() {
    DeviceVoiceService.useAudioPath = false;
    DeviceVoiceService.pauseFor = (d) => Future<void>.delayed(d);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  (DeviceVoiceService, _Audio) device({Duration clip = const Duration(milliseconds: 150)}) {
    final audio = _Audio(Stopwatch()..start(), clip: clip);
    return (DeviceVoiceService.forTesting(FlutterTts(), deviceVoices, audio: audio), audio);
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
      final (voice, audio) = device();
      final replyMs = await stream(voice, _replyEn, Coaches.ava);
      await _until(() => audio.plays.isNotEmpty);
      // The first sentence ("That's a great question.") is complete after 5 words = 125 ms (plus one word to see the
      // boundary). Budget: that, plus 250 ms slack for the fakes.
      expect(audio.plays.first, lessThan(150 + 250),
          reason: 'first audio at ${audio.plays.first} ms; the whole reply took $replyMs ms to arrive');
      expect(audio.plays.first, lessThan(replyMs), reason: 'build 55319 waited for the whole reply');
      expect(audio.requests.first, "That's a great question.");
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
      test('${coach.name}: same sentences as the complete reply, each one once', () async {
        final (wholeVoice, whole) = device(clip: const Duration(milliseconds: 5));
        await wholeVoice.speak(parseReply(entry.value).body, coach);
        await _until(() => whole.ends.length == whole.requests.length && whole.requests.isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final expected = whole.requests.join(' ');

        final (streamedVoice, streamed) = device(clip: const Duration(milliseconds: 5));
        await stream(streamedVoice, entry.value, coach, every: const Duration(milliseconds: 2));
        await _until(() => streamed.ends.length == streamed.requests.length && streamed.requests.isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final spoken = [...streamed.requests];

        String words(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
        expect(words(spoken.join(' ')), words(expected), reason: 'spoken pieces: $spoken');
        expect(spoken.join(' '), isNot(contains('OPTIONS')));
        expect(spoken.join(' '), isNot(contains('Borrador')));
        expect(ttsCalls.where((c) => c == 'speak'), isEmpty);
        await wholeVoice.stop();
        await streamedVoice.stop();
      });
    }

    test('a stopped reply is not restarted by the rest of its stream', () async {
      final (voice, audio) = device();
      await voice.speakStreaming('First sentence. Second', Coaches.ava, done: false, key: 'm1');
      await _until(() => audio.requests.isNotEmpty);
      await voice.stop();
      final asked = audio.requests.length;
      await voice.speakStreaming('First sentence. Second sentence. Third', Coaches.ava, done: false, key: 'm1');
      await voice.speakStreaming('First sentence. Second sentence. Third one.', Coaches.ava, done: true, key: 'm1');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(audio.requests.length, asked);
      // The next message is read normally.
      await voice.speakStreaming('A new reply. More', Coaches.ava, done: false, key: 'm2');
      await _until(() => audio.requests.length > asked);
      expect(audio.requests.last, 'A new reply.');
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

  Future<List<String>> spokenBy(_Audio audio) async {
    await _until(() => audio.requests.isNotEmpty && audio.ends.length == audio.requests.length);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await _until(() => audio.ends.length == audio.requests.length);
    return [...audio.requests];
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
        final (voice, audio) = device(clip: const Duration(milliseconds: 2));
        await streamPieces(voice, optionsReply, Coaches.ava, size: size);
        final spoken = await spokenBy(audio);
        expect(spoken, ['Great question.', 'Try this.'], reason: 'pieces of $size');
        await voice.stop();
      }
    });

    test('B2: a reply that starts with nothing speakable is still read from its first speakable sentence', () async {
      for (final start in ['😀😀', 'https://example.com/trail', '(laughs)', '---']) {
        final (voice, audio) = device(clip: const Duration(milliseconds: 2));
        await streamPieces(voice, '$start\n\nHello there. How are you today? Fine.', Coaches.ava, size: 4);
        expect(await spokenBy(audio), ['Hello there.', 'How are you today?', 'Fine.'], reason: start);
        await voice.stop();
      }
      // Nothing speakable at all: nothing is asked for, and nothing waits forever.
      final (voice, audio) = device();
      await streamPieces(voice, '😀 🎉', Coaches.ava, size: 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(audio.requests, isEmpty);
      expect(voice.speaking.value, isFalse);
    });

    test('N4: carriage returns in the final text do not drop the end of a streamed reply', () async {
      final (voice, audio) = device(clip: const Duration(milliseconds: 2));
      const reply = 'First line here.\r\n\r\nSecond line here. Third one ends it.';
      await streamPieces(voice, reply, Coaches.ava, size: 5);
      expect(await spokenBy(audio), ['First line here.', 'Second line here.', 'Third one ends it.']);
      await voice.stop();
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
  });

  group('coach voices (four coaches, both languages)', () {
    test('each coach has its own approved Supertonic 3 voice, native to the coach language', () {
      final expected = {
        Coaches.ava: ('F2', 1, 'en-US'),
        Coaches.ethan: ('M4', 8, 'en-US'),
        Coaches.sofia: ('F1', 0, 'es-MX'),
        Coaches.diego: ('M1', 5, 'es-MX'),
      };
      for (final MapEntry(key: coach, value: (style, speaker, locale)) in expected.entries) {
        final voice = NeuralVoices.ownVoice(coach);
        expect((voice.style, voice.speakerId, voice.locale), (style, speaker, locale), reason: coach.name);
        expect((voice.language, voice.gender), (coach.language, coach.gender), reason: coach.name);
        expect(voice.speed, 1.05, reason: coach.name);
      }
      expect({for (final c in Coaches.all) NeuralVoices.ownVoice(c).speakerId}.length, 4);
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
