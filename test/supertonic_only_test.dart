// Owner rule: the coaches speak with their Supertonic 3 voices only. In the app (no Apple voice backup) a sentence the
// on-device voice cannot speak is never read by the Apple voice (flutter_tts): the reply stays on screen, the service
// reports the voice as unavailable so the chat can say so, the conversation goes on, and the next sentence tries again.

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/voice_service.dart';

import 'support/neural_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<MethodCall> calls;
  late FakeLibrary library;
  late FakeSynth synth;
  late FakePlayer player;
  late DeviceVoiceService service;
  final savedPause = DeviceVoiceService.pauseFor;

  Iterable<String> appleSpoken() => calls.where((c) => c.method == 'speak').map((c) => '${c.arguments}');

  setUp(() {
    calls = [];
    DeviceVoiceService.useAudioPath = false;
    DeviceVoiceService.pauseFor = (_) async {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return 1;
    });
    library = FakeLibrary()..installed.addAll([for (final v in NeuralVoices.all) v.id]);
    synth = FakeSynth();
    player = FakePlayer();
    final backend = NeuralSpeechAudioBackend(library: library, synth: synth, player: player, keepSession: () => false);
    service = DeviceVoiceService.forTesting(FlutterTts(), const [], audio: backend, appleVoice: false);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    DeviceVoiceService.pauseFor = savedPause;
    await service.dispose();
  });

  test('the app creates its voice service without the Apple voice backup', () {
    final src = File('lib/services/voice_service.dart').readAsStringSync();
    expect(src, contains('DeviceVoiceService._(this._tts, this._voices, this._audio, {bool appleVoice = false})'));
    expect(src, contains('final service = DeviceVoiceService._(tts, voices, neural);'));
    expect(service.appleVoiceBackup, isFalse);
  });

  test('all four coaches are spoken by their own Supertonic 3 voice, never by the Apple voice', () async {
    for (final coach in Coaches.all) {
      await service.speak(coach.language == CoachLanguage.es ? 'Hola, ¿cómo estás hoy?' : 'Hello, how are you today?', coach);
      await pumpEventQueue();
      player.finish();
      await pumpEventQueue();
    }
    expect(synth.calls.map((c) => c.voice).toSet(), {for (final c in Coaches.all) NeuralVoices.ownVoice(c).id});
    expect(player.played, hasLength(Coaches.all.length));
    expect(appleSpoken(), isEmpty);
    expect(service.voiceUnavailable.value, isFalse);
  });

  test('a model that is not in memory yet is waited for, not replaced by the Apple voice', () async {
    synth.loadDelay = const Duration(milliseconds: 50);
    await service.speak('Hi, I am Ava.', Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(player.played, hasLength(1));
    expect(appleSpoken(), isEmpty);
    expect(service.voiceUnavailable.value, isFalse);
  });

  test('a sentence that fails stays unspoken with a notice; the reply ends so listening resumes; the next reply speaks', () async {
    synth.fail = true;
    await service.speak('Hi, I am Ava.', Coaches.ava);
    final done = service.whenDone();
    await pumpEventQueue();
    expect(await done, isTrue, reason: 'the hands-free conversation listens again');
    expect(appleSpoken(), isEmpty);
    expect(service.voiceUnavailable.value, isTrue);
    expect(service.speaking.value, isFalse);

    synth.fail = false;
    await service.speak('Still here.', Coaches.ava);
    await pumpEventQueue();
    expect(player.played, hasLength(1), reason: 'the voice is not switched off for the session');
    expect(service.voiceUnavailable.value, isFalse);
    expect(appleSpoken(), isEmpty);
  });

  test('repeated failures never switch the voice off or bring the Apple voice in', () async {
    synth.fail = true;
    for (var i = 0; i < 6; i++) {
      await service.speak('Sentence $i.', Coaches.ethan);
      await pumpEventQueue();
    }
    synth.fail = false;
    await service.speak('Back again.', Coaches.ethan);
    await pumpEventQueue();
    expect(player.played, hasLength(1));
    expect(appleSpoken(), isEmpty);
  });

  test('a voice missing from the app: nothing is spoken, a notice is raised, the Apple voice stays silent', () async {
    library.installed.clear();
    await service.speak('Hola, soy Sofía.', Coaches.sofia);
    final done = service.whenDone();
    await pumpEventQueue();
    expect(await done, isTrue);
    expect(appleSpoken(), isEmpty);
    expect(player.played, isEmpty);
    expect(service.voiceUnavailable.value, isTrue);
  });

  test('a sentence with nothing to pronounce raises no notice', () async {
    synth.loaded.add(NeuralVoices.ownVoice(Coaches.ava).id);
    await service.speak('😊', Coaches.ava);
    await pumpEventQueue();
    expect(appleSpoken(), isEmpty);
    expect(service.voiceUnavailable.value, isFalse);
  });

  test('a sentence that never starts is given up after the longer budget, with a notice and no Apple voice', () {
    fakeAsync((async) {
      synth.loaded.add(NeuralVoices.ownVoice(Coaches.diego).id);
      synth.delay = const Duration(minutes: 1);
      service.speak('Hola, soy Diego.', Coaches.diego);
      async.elapse(const Duration(seconds: 3));
      expect(service.voiceUnavailable.value, isFalse, reason: 'the old 2.5 s hand-over to the Apple voice is gone');
      async.elapse(DeviceVoiceService.neuralSoloStartTimeout);
      expect(service.voiceUnavailable.value, isTrue);
      expect(appleSpoken(), isEmpty);
      async.elapse(const Duration(minutes: 2));
    });
  });

  test('pre-renders two upcoming sentences and waits for playback completion and a natural pause', () async {
    final pause = Completer<void>();
    final requestedPauses = <Duration>[];
    DeviceVoiceService.pauseFor = (duration) {
      requestedPauses.add(duration);
      return pause.future;
    };
    await service.speak('First sentence. Second sentence. Second sentence. Fourth sentence.', Coaches.ava);
    await pumpEventQueue();
    expect(player.played, hasLength(1));
    expect(synth.calls.map((call) => call.text), ['First sentence.', 'Second sentence.', 'Second sentence.']);
    expect(requestedPauses, isEmpty, reason: 'the inter-sentence pause begins at actual completion');

    player.finish();
    await pumpEventQueue();
    expect(requestedPauses.single.inMilliseconds, inInclusiveRange(300, 450));
    expect(player.played, hasLength(1), reason: 'prepared audio must wait for the pause');
    pause.complete();
    await pumpEventQueue();
    expect(player.played, hasLength(2));
    expect(synth.calls.map((call) => call.text), ['First sentence.', 'Second sentence.', 'Second sentence.', 'Fourth sentence.']);
    expect(appleSpoken(), isEmpty);
    await service.stop();
  });

  test('pre-renders a sentence arriving during playback and discards it on interruption', () async {
    final key = Object();
    await service.speakStreaming('First sentence. S', Coaches.ava, done: false, key: key);
    await pumpEventQueue();
    expect(player.played, hasLength(1));

    synth.delay = const Duration(milliseconds: 20);
    await service.speakStreaming('First sentence. Second sentence.', Coaches.ava, done: true, key: key);
    await Future<void>.delayed(Duration.zero);
    expect(synth.calls.map((call) => call.text), ['First sentence.', 'Second sentence.']);

    await service.stop();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(player.played, hasLength(1));
    expect(service.speaking.value, isFalse);
  });

  test('stop() silences the coach at once (interruption and privacy shutdown)', () async {
    synth.loaded.add(NeuralVoices.ownVoice(Coaches.ava).id);
    await service.speak('One. Two. Three.', Coaches.ava);
    await pumpEventQueue();
    expect(service.speaking.value, isTrue);
    await service.stop();
    expect(service.speaking.value, isFalse);
    expect(player.stops, greaterThan(0));
    await pumpEventQueue();
    expect(player.played, hasLength(1), reason: 'the queued sentences are not spoken after a stop');
    expect(appleSpoken(), isEmpty);
  });
}
