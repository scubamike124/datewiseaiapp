// The neural voice inside DeviceVoiceService: it speaks a sentence only when its voice pack is on the device, falls back
// to the Apple voice (flutter_tts) for that sentence when the voice is missing, fails or is too slow (2.5 s budget),
// is flushed by stop() (barge-in), and is turned off for the session after repeated misses.


import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_factory.dart';
import 'package:datewise_ai/services/neural_voice/pcm_player.dart';
import 'package:datewise_ai/services/voice_service.dart';

import 'support/neural_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<MethodCall> calls;
  late FakeLibrary library;
  late FakeSynth synth;
  late FakePlayer player;
  late NeuralSpeechAudioBackend backend;
  late DeviceVoiceService service;
  var keepSession = false;
  final savedPause = DeviceVoiceService.pauseFor;
  final savedBudget = DeviceVoiceService.neuralStartTimeout;

  final appleVoices = [
    {'name': 'Ava', 'locale': 'en-US', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.en-US.Ava'},
    {'name': 'Paulina', 'locale': 'es-MX', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'com.apple.voice.enhanced.es-MX.Paulina'},
  ];

  Iterable<String> appleSpoken() => calls.where((c) => c.method == 'speak').map((c) => c.arguments as String);

  setUp(() {
    calls = [];
    keepSession = false;
    DeviceVoiceService.useAudioPath = false; // the neural path does not need the TestFlight flag
    DeviceVoiceService.pauseFor = (_) async {};
    DeviceVoiceService.neuralStartTimeout = const Duration(milliseconds: 2500);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return 1;
    });
    library = FakeLibrary();
    synth = FakeSynth();
    player = FakePlayer();
    backend = NeuralSpeechAudioBackend(library: library, synth: synth, player: player, keepSession: () => keepSession);
    service = DeviceVoiceService.forTesting(FlutterTts(), appleVoices, audio: backend);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    DeviceVoiceService.pauseFor = savedPause;
    DeviceVoiceService.neuralStartTimeout = savedBudget;
    await service.dispose();
  });

  test('voice pack not on the device: the Apple voice speaks, the neural voice is never asked', () async {
    await service.speak('Hi, I am Ava.', Coaches.ava);
    await pumpEventQueue();
    expect(appleSpoken(), ['Hi, I am Ava.']);
    expect(synth.calls, isEmpty);
    expect(player.played, isEmpty);
  });

  test('voice pack installed: neural audio plays through the player, flutter_tts is not used, the jaw follows the audio', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    await service.speak('Hi, I am Ava.', Coaches.ava);
    await pumpEventQueue();
    expect(appleSpoken(), isEmpty);
    expect(synth.calls.single.voice, 'en-f');
    expect(synth.calls.single.text, 'Hi, I am Ava.');
    expect(player.played.single.rate, 22050);
    expect(service.speaking.value, isTrue);
    expect(service.lipSync.hasAudio, isTrue, reason: 'measured loudness reaches the avatar');
    expect(backend.lastRealTimeFactor, isNotNull);
    player.finish();
    await pumpEventQueue();
    expect(service.speaking.value, isFalse);
    expect(await service.whenDone(), isTrue);
  });

  test('each coach gets their own voice; both languages are passed as text, without marks that must not be read', () async {
    library.installed.addAll(['en-f', 'en-m', 'es-f', 'es-m']);
    synth.loaded.addAll(['en-f', 'en-m', 'es-f', 'es-m']);
    await service.speak('Try **3** things today.', Coaches.ethan);
    await pumpEventQueue();
    player.finish();
    await pumpEventQueue();
    await service.speak('Hola, ¿cómo estás?', Coaches.diego);
    await pumpEventQueue();
    player.finish();
    await pumpEventQueue();
    await service.speak('Hola, ¿cómo estás?', Coaches.ava); // Ava answering in Spanish: the Spanish female voice
    await pumpEventQueue();
    expect(synth.calls.map((c) => c.voice), ['en-m', 'es-m', 'es-f']);
    expect(synth.calls[0].text, 'Try 3 things today.');
    expect(synth.calls[1].text, 'Hola, ¿cómo estás?');
    expect(synth.calls[2].text, 'Hola, ¿cómo estás?');
  });

  test('the player is told to leave the audio session alone while the hands-free microphone owns it', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    keepSession = true;
    await service.speak('Hi there.', Coaches.ava);
    await pumpEventQueue();
    expect(player.played.single.keepSession, isTrue);
    expect(calls.where((c) => c.method == 'setIosAudioCategory'), isEmpty, reason: 'no second audio session setup');
  });

  test('a sentence the neural voice cannot render is spoken by the Apple voice, and the next one is neural again', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    synth.fail = true;
    await service.speak('First sentence here. Second sentence here.', Coaches.ava);
    await pumpEventQueue();
    expect(appleSpoken(), ['First sentence here.'], reason: 'fell back for the failed sentence');
    // The Apple utterance ends; the next sentence goes to the neural voice again.
    synth.fail = false;
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage('flutter_tts', codec.encodeMethodCall(const MethodCall('speak.onStart')), (_) {});
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage('flutter_tts', codec.encodeMethodCall(const MethodCall('speak.onComplete')), (_) {});
    await pumpEventQueue();
    expect(synth.calls.map((c) => c.text), ['First sentence here.', 'Second sentence here.']);
    expect(player.played, hasLength(1));
  });

  test('a sentence not audible within the 2.5 s budget is spoken by the Apple voice and the late audio is dropped', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    DeviceVoiceService.neuralStartTimeout = const Duration(milliseconds: 60);
    synth.loaded.add('en-f'); // warm: the short budget applies
    synth.delay = const Duration(milliseconds: 300);
    await service.speak('This takes too long.', Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(appleSpoken(), ['This takes too long.']);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(player.played, isEmpty, reason: 'the late neural audio must not play over the Apple voice');
  });

  test('the render budget is 2.5 seconds', () {
    expect(savedBudget, const Duration(milliseconds: 2500));
  });

  test('a cold model: the first sentence is spoken by the Apple voice AT ONCE, the model loads in the background once, the next sentence is neural', () async {
    library.installed.add('en-f'); // installed, but not in memory
    synth.loadDelay = const Duration(milliseconds: 300);
    final watch = Stopwatch()..start();
    await service.speak('First sentence, cold model.', Coaches.ava);
    await pumpEventQueue();
    expect(appleSpoken(), ['First sentence, cold model.']);
    expect(watch.elapsedMilliseconds, lessThan(200), reason: 'no waiting for the load (neither 2.5 s nor a longer cold budget)');
    expect(synth.calls, isEmpty, reason: 'nothing was rendered for it');
    // A second sentence while the load is still running does not start another load.
    await service.speak('Second sentence while loading.', Coaches.ava);
    await pumpEventQueue();
    expect(synth.loadCalls, 1, reason: 'one background load, not one per sentence');
    expect(appleSpoken(), hasLength(2));
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(backend.isWarm('en-f'), isTrue);
    synth.loadDelay = Duration.zero;
    await service.speak('Third sentence, warm.', Coaches.ava);
    await pumpEventQueue();
    expect(synth.calls.map((c) => c.text), ['Third sentence, warm.']);
    expect(player.played, hasLength(1));
    expect(appleSpoken(), hasLength(2), reason: 'the neural voice took over');
  });

  test('a failed model load is retried later and never switches the neural voice off', () async {
    library.installed.add('en-f');
    synth.loads = false;
    for (var i = 0; i < 6; i++) {
      await service.speak('Cold sentence number $i.', Coaches.ava);
      await pumpEventQueue();
    }
    expect(appleSpoken(), hasLength(6));
    expect(service.neuralSwitchedOff, isFalse);
    synth.loads = true;
    backend.warmInBackground('en-f');
    await pumpEventQueue();
    await service.speak('Now it works.', Coaches.ava);
    await pumpEventQueue();
    expect(player.played, hasLength(1));
  });

  test('sentences with nothing to say are never counted against the neural voice', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    synth.empty = true;
    for (var i = 0; i < 6; i++) {
      await service.speak('Empty sentence number $i.', Coaches.ava);
      await pumpEventQueue();
    }
    synth.empty = false;
    final before = synth.calls.length;
    await service.speak('Now it works.', Coaches.ava);
    await pumpEventQueue();
    expect(synth.calls.length, before + 1, reason: 'still asked: never switched off');
    expect(service.neuralSwitchedOff, isFalse);
  });

  test('a render that returns nothing because the model was unloaded meanwhile is not a miss', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    synth.unloadOnSynth = true; // the model disappears while rendering (memory warning, another voice)
    final events = <Object>[];
    backend.events.listen(events.add);
    await backend.speak(text: 'Rendered while unloaded.', voice: 'en-f', language: 'en-US', rate: 0.45, pitch: 1);
    await pumpEventQueue();
    expect((events.single as NeuralSpeechError).countsAsMiss, isFalse);
  });

  test('the Apple voice taking over tells the player to give up the audio session', () async {
    await service.speak('Apple speaks.', Coaches.ava);
    await pumpEventQueue();
    expect(player.yields, 1);
  });

  test('memory pressure frees the model', () async {
    backend.didHaveMemoryPressure();
    await pumpEventQueue();
    expect(synth.unloads, 1);
  });

  test('text with nothing speakable (an emoji) is reported as a non-miss', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    final events = <Object>[];
    backend.events.listen(events.add);
    await backend.speak(text: '😀', voice: 'en-f', language: 'en-US', rate: 0.45, pitch: 1);
    await pumpEventQueue();
    final e = events.single as NeuralSpeechError;
    expect(e.countsAsMiss, isFalse);
    expect(synth.calls, isEmpty);
  });

  test('a player that cannot start falls back to the Apple voice', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    player.throwOnPlay = true;
    await service.speak('Playback is broken.', Coaches.ava);
    await pumpEventQueue();
    expect(appleSpoken(), ['Playback is broken.']);
  });

  test('stop() (barge-in) flushes the neural voice at once', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    await service.speak('A long answer that the person interrupts.', Coaches.ava);
    await pumpEventQueue();
    expect(service.speaking.value, isTrue);
    await service.stop();
    expect(player.stops, greaterThanOrEqualTo(1));
    expect(service.speaking.value, isFalse);
    // Audio that was still being rendered when the person interrupted never plays.
    synth.delay = const Duration(milliseconds: 100);
    final before = player.played.length;
    await service.speak('Another answer.', Coaches.ava);
    await service.stop();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(player.played.length, before);
  });

  test('after a successful sentence, two failures in a row turn the neural voice off for the session', () async {
    library.installed.add('en-f');
    synth.loaded.add('en-f');
    await service.speak('It works.', Coaches.ava);
    await pumpEventQueue();
    player.finish();
    await pumpEventQueue();
    synth.fail = true;
    for (final text in ['One miss.', 'Two misses.']) {
      await service.speak(text, Coaches.ava);
      await pumpEventQueue();
    }
    expect(appleSpoken(), ['One miss.', 'Two misses.']);
    final asked = synth.calls.length;
    synth.fail = false;
    await service.speak('Now it would work, but it is off.', Coaches.ava);
    await pumpEventQueue();
    expect(synth.calls.length, asked, reason: 'not asked again this session');
    expect(appleSpoken().last, 'Now it would work, but it is off.');
  });

  test('warmUp loads the voice before the first sentence', () async {
    library.installed.addAll(['es-f']);
    service.warmUp();
    await pumpEventQueue();
    expect(synth.loaded, {'es-f'});
  });

  test('Android and the web have no neural voice: the factory returns null', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(await createNeuralBackend(keepSession: () => false), isNull);
  });

  test('levels are the RMS loudness of the audio, one value per 10 ms', () {
    final samples = Float32List.fromList([for (var i = 0; i < 441; i++) i < 220 ? 0.5 : -0.5]);
    final levels = NeuralSpeechAudioBackend.levelsOf(samples, 220);
    expect(levels, hasLength(3));
    expect(levels[0], closeTo(0.5, 1e-6));
    expect(levels[2], closeTo(0.5, 1e-6));
  });

  test('PCM completion belongs to the playback ID even while a stop acknowledgement is pending', () async {
    const pcm = MethodChannel('datewise/test_pcm_completion');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final stopAck = Completer<void>();
    messenger.setMockMethodCallHandler(pcm, (call) async {
      if (call.method == 'stop') await stopAck.future;
      return call.method == 'play' ? 0.02 : null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(pcm, null);
      pcm.setMethodCallHandler(null);
    });

    final player = ChannelPcmPlayer(pcm);
    final first = await player.play(Float32List(1), 22050, keepSession: true);
    final stopping = player.stop();
    final next = await player.play(Float32List(1), 22050, keepSession: true);
    stopAck.complete();
    await stopping;
    expect(await first.finished, isFalse);

    await messenger.handlePlatformMessage(
      pcm.name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('ended', {'id': 1, 'completed': true})),
      (_) {},
    );
    expect(await next.finished.timeout(const Duration(seconds: 2)), isTrue);
    final elapsed = next.elapsed;
    await pumpEventQueue();
    expect(next.elapsed, elapsed, reason: 'the playback timer stops at the native completion callback');
  });

  test('WAV bytes: 16-bit mono PCM with a correct header', () {
    final wav = wavBytes(Float32List.fromList([0, 1, -1, 0.5]), 22050);
    expect(wav.length, 44 + 8);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    final data = ByteData.sublistView(wav);
    expect(data.getUint32(24, Endian.little), 22050);
    expect(data.getInt16(46, Endian.little), 32767);
    expect(data.getInt16(48, Endian.little), -32767);
  });
}
