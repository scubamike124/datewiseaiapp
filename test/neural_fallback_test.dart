// The neural voice inside DeviceVoiceService: it speaks a sentence only when its voice pack is on the device, falls back
// to the Apple voice (flutter_tts) for that sentence when the voice is missing, fails or is too slow (2.5 s budget),
// is flushed by stop() (barge-in), and is turned off for the session after repeated misses.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/neural_synth.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_factory.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_library.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/neural_voice/pcm_player.dart';
import 'package:datewise_ai/services/voice_service.dart';

class FakeLibrary extends ChangeNotifier implements NeuralVoiceLibrary {
  final installed = <String>{};

  @override
  bool isInstalled(NeuralVoice voice) => installed.contains(voice.id);

  @override
  NeuralVoicePaths? pathsOf(NeuralVoice voice) =>
      installed.contains(voice.id) ? NeuralVoicePaths(model: '/m/${voice.id}.onnx', tokens: '/m/tokens.txt') : null;

  @override
  NeuralVoiceState stateOf(String id) => NeuralVoiceState(installed.contains(id) ? NeuralInstallPhase.ready : NeuralInstallPhase.none);

  @override
  Future<bool> install(NeuralVoice voice) async => installed.add(voice.id);

  @override
  void cancel(String id) {}

  @override
  Future<void> remove(NeuralVoice voice) async => installed.remove(voice.id);
}

class FakeSynth implements NeuralSynth {
  final calls = <({String voice, String text, List<List<int>>? phonemes})>[];
  Duration delay = Duration.zero;
  bool fail = false;
  bool loads = true;
  final loaded = <String>{};

  @override
  Future<bool> load(NeuralVoice voice, NeuralVoicePaths paths) async {
    if (loads) loaded.add(voice.id);
    return loads;
  }

  @override
  bool isLoaded(String voiceId) => loaded.contains(voiceId);

  @override
  Future<NeuralAudio?> synthesize(NeuralVoice voice, {required String text, List<List<int>>? phonemes}) async {
    calls.add((voice: voice.id, text: text, phonemes: phonemes));
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (fail) return null;
    final samples = Float32List.fromList([for (var i = 0; i < 22050; i++) 0.3 * math.sin(i * 0.05)]);
    return NeuralAudio(samples, 22050);
  }

  @override
  Future<void> dispose() async {}
}

class FakePlayer implements PcmPlayer {
  final played = <({int samples, int rate, bool keepSession})>[];
  int stops = 0;
  bool throwOnPlay = false;
  Completer<bool>? _current;

  /// Ends the sentence that is playing.
  void finish({bool completed = true}) => _current?.complete(completed);

  @override
  Future<PcmPlayback> play(Float32List samples, int sampleRate, {required bool keepSession}) async {
    if (throwOnPlay) throw PlatformException(code: 'play');
    played.add((samples: samples.length, rate: sampleRate, keepSession: keepSession));
    final c = _current = Completer<bool>();
    return PcmPlayback(latency: 0.02, finished: c.future);
  }

  @override
  Future<void> stop() async {
    stops++;
    final c = _current;
    if (c != null && !c.isCompleted) c.complete(false);
  }
}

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

  test('each coach gets their own voice; Spanish is phonemized, English is passed as text; digits are spelled', () async {
    library.installed.addAll(['en-f', 'en-m', 'es-f', 'es-m']);
    await service.speak('Try 3 things today.', Coaches.ethan);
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
    expect(synth.calls[0].text.replaceAll(RegExp(r'\s+'), ' '), 'Try three things today.');
    expect(synth.calls[0].phonemes, isNull);
    expect(synth.calls[1].text, isEmpty);
    expect(String.fromCharCodes(synth.calls[1].phonemes!.first), 'ˈola, kˈomo estˈas?');
  });

  test('the player is told to leave the audio session alone while the hands-free microphone owns it', () async {
    library.installed.add('en-f');
    keepSession = true;
    await service.speak('Hi there.', Coaches.ava);
    await pumpEventQueue();
    expect(player.played.single.keepSession, isTrue);
    expect(calls.where((c) => c.method == 'setIosAudioCategory'), isEmpty, reason: 'no second audio session setup');
  });

  test('a sentence the neural voice cannot render is spoken by the Apple voice, and the next one is neural again', () async {
    library.installed.add('en-f');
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
    DeviceVoiceService.neuralStartTimeout = const Duration(milliseconds: 60);
    synth.delay = const Duration(milliseconds: 300);
    await service.speak('This takes too long.', Coaches.ava);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(appleSpoken(), ['This takes too long.']);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(player.played, isEmpty, reason: 'the late neural audio must not play over the Apple voice');
  });

  test('the budget is 2.5 seconds', () {
    expect(savedBudget, const Duration(milliseconds: 2500));
  });

  test('a player that cannot start falls back to the Apple voice', () async {
    library.installed.add('en-f');
    player.throwOnPlay = true;
    await service.speak('Playback is broken.', Coaches.ava);
    await pumpEventQueue();
    expect(appleSpoken(), ['Playback is broken.']);
  });

  test('stop() (barge-in) flushes the neural voice at once', () async {
    library.installed.add('en-f');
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
