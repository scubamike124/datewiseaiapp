// The coach's voice can be paused (silent at once) and resumed (from the sentence that was cut off) without ending
// the reply: used by barge-in, which pauses her at the first sign of voice and goes on when no words follow.
// Fake flutter_tts channel; no device.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/voice_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  late List<String> spoken;
  late int stops;
  final voices = [
    {'name': 'Ava', 'locale': 'en-US', 'gender': 'female', 'quality': 'enhanced', 'identifier': 'en.Ava'},
  ];

  setUp(() {
    spoken = [];
    stops = 0;
    DeviceVoiceService.useAudioPath = false;
    DeviceVoiceService.pauseFor = (_) async {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'speak') spoken.add('${call.arguments}');
      if (call.method == 'stop') stops++;
      return 1;
    });
  });
  tearDown(() {
    DeviceVoiceService.pauseFor = (d) => Future<void>.delayed(d);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> native(String method) async {
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage('flutter_tts', codec.encodeMethodCall(MethodCall(method)), (_) {});
    await Future<void>.delayed(Duration.zero);
  }

  test('pause silences at once, keeps the reply unfinished, and resume says the cut sentence again, then the rest', () async {
    final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
    await s.speak('First sentence here. Second one follows. Third one ends it.', Coaches.ava);
    await native('speak.onStart');
    await native('speak.onComplete'); // the second sentence is now being spoken
    await native('speak.onStart');
    expect(spoken, ['First sentence here.', 'Second one follows.']);
    var done = false;
    unawaited(s.whenDone().then((_) => done = true));

    expect(await s.pause(), isTrue);
    expect(s.speaking.value, isFalse, reason: 'silent at once');
    expect(stops, greaterThan(0), reason: 'the engine was told to stop');
    await native('speak.onCancel'); // the engine reports the cut utterance late: ignored
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(done, isFalse, reason: 'a paused reply is not finished');
    expect(spoken, hasLength(2), reason: 'nothing is spoken while paused');

    await s.resume();
    expect(spoken.skip(2).toList(), ['Second one follows.'], reason: 'the sentence that was cut off, from its start');
    await native('speak.onStart');
    expect(s.speaking.value, isTrue);
    await native('speak.onComplete');
    expect(spoken.last, 'Third one ends it.');
    await native('speak.onComplete');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(s.speaking.value, isFalse);
    expect(done, isTrue, reason: 'the reply is over once it has been spoken to the end');
    expect(await s.whenDone(), isTrue);
  });

  test('text that streams in while paused is queued and spoken after resume', () async {
    final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
    await s.speakStreaming('First sentence here. Second one', Coaches.ava, done: false, key: 'm1');
    await native('speak.onStart');
    expect(spoken, ['First sentence here.']);
    expect(await s.pause(), isTrue);
    await s.speakStreaming('First sentence here. Second one follows. Third one ends it.', Coaches.ava, done: false, key: 'm1');
    await s.speakStreaming('First sentence here. Second one follows. Third one ends it.', Coaches.ava, done: true, key: 'm1');
    expect(spoken, hasLength(1), reason: 'still silent');
    await s.resume();
    expect(spoken.last, 'First sentence here.');
    await native('speak.onComplete');
    expect(spoken.last, 'Second one follows.');
    await native('speak.onComplete');
    expect(spoken.last, 'Third one ends it.');
    await native('speak.onComplete');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await s.whenDone(), isTrue);
  });

  test('pause between two sentences continues with the next one instead of repeating the one already heard', () async {
    final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
    await s.speakStreaming('First sentence here. Second', Coaches.ava, done: false, key: 'm1');
    await native('speak.onStart');
    await native('speak.onComplete'); // first sentence heard; the next has not arrived
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await s.pause(), isTrue);
    await s.resume();
    expect(spoken, ['First sentence here.'], reason: 'nothing to say yet');
    var done = false;
    unawaited(s.whenDone().then((_) => done = true));
    await s.speakStreaming('First sentence here. Second one follows.', Coaches.ava, done: false, key: 'm1');
    await s.speakStreaming('First sentence here. Second one follows.', Coaches.ava, done: true, key: 'm1');
    expect(spoken, ['First sentence here.', 'Second one follows.']);
    await native('speak.onStart');
    await native('speak.onComplete');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(done, isTrue);
  });

  test('pause and resume while the first start is still awaiting do not end the reply early', () async {
    final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
    final gate = Completer<void>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'speak') spoken.add('${call.arguments}');
      if (call.method == 'stop') await gate.future; // the engine is slow to stop: the start is mid-await
      return 1;
    });
    unawaited(s.speak('First sentence here. Second one follows.', Coaches.ava));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    var done = false;
    unawaited(s.whenDone().then((_) => done = true));
    unawaited(s.pause());
    unawaited(s.resume());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(done, isFalse, reason: 'the stale start must not end the resumed reply');
    expect(spoken, ['First sentence here.'], reason: 'spoken once, by the resumed start');
    await native('speak.onStart');
    await native('speak.onComplete');
    await native('speak.onStart');
    await native('speak.onComplete');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(spoken, ['First sentence here.', 'Second one follows.']);
    expect(done, isTrue, reason: 'over only when the speech really ended');
  });

  test('stop after pause ends the reply for good: resume does nothing', () async {
    final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
    await s.speak('First sentence here. Second one follows.', Coaches.ava);
    await native('speak.onStart');
    final done = s.whenDone();
    expect(await s.pause(), isTrue);
    await s.stop();
    expect(await done, isFalse);
    await s.resume();
    expect(spoken, ['First sentence here.']);
    expect(s.speaking.value, isFalse);
  });

  test('nothing to pause when nothing is spoken, or the reply already ended', () async {
    final s = DeviceVoiceService.forTesting(FlutterTts(), voices);
    expect(await s.pause(), isFalse);
    await s.speak('Only one sentence.', Coaches.ava);
    await native('speak.onStart');
    await native('speak.onComplete');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await s.pause(), isFalse);
    await s.resume();
    expect(spoken, ['Only one sentence.']);
  });
}
