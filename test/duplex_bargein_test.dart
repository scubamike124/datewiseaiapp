// Interruption (barge-in) on the hands-free conversation: loudness alone never cancels a reply. The coach is paused at
// the first sign of voice (silent at once), the reply is kept, and only recognized words (not her own voice) cancel it;
// with no words she goes on by herself. The native side is the DuplexFake; real noise and echo need the iPhone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/barge_in.dart';

import 'fake_duplex.dart';
import 'fake_voice.dart';
import 'helpers.dart';

void main() {
  Future<(TestApp, DuplexFake, ScriptedVoice)> open(WidgetTester t) async {
    final speech = DuplexFake();
    final voice = ScriptedVoice();
    final app = await pumpApp(t, tab: AppTab.chat, speech: speech, voice: voice, prefs: onboardedPrefs());
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await t.pumpAndSettle();
    await t.pump();
    return (app, speech, voice);
  }

  ChatMessage lastReply(TestApp app) => app.state.activeThread!.messages.lastWhere((m) => !m.isUser);
  List<String> users(TestApp app) => app.state.activeThread!.messages.where((m) => m.isUser).map((m) => m.text).toList();

  /// A turn answered, the coach speaking it.
  Future<void> speaking(WidgetTester t, TestApp app, DuplexFake speech, ScriptedVoice voice) async {
    speech.say('First question', 1);
    await settleReply(t, app.state);
    expect(voice.speaking.value, isTrue);
  }

  testWidgets('voice with no words (a cough, noise): the coach is silent at once, the reply is not canceled, she goes on by herself', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);

    speech.turnStart(interrupted: true);
    await t.pump(const Duration(milliseconds: 20));
    expect(voice.paused, isTrue, reason: 'silent at once');
    expect(voice.speaking.value, isFalse);
    expect(lastReply(app).status, MessageStatus.ok, reason: 'not canceled, not marked stopped');

    await t.pump(BargeIn.window + const Duration(milliseconds: 100));
    expect(voice.resumes, 1, reason: 'no words: she goes on automatically');
    expect(voice.speaking.value, isTrue);
    expect(lastReply(app).status, MessageStatus.ok);
    expect(speech.starts, 1, reason: 'hands-free keeps going, one microphone');
    expect(speech.cancels, 0);
    expect(users(app), ['First question']);

    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 1', reason: 'the listener still hears when she is done');
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('filler sounds (uh, hmm) recognized from a cough do not confirm', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    speech.turnStart(interrupted: true);
    speech.partial('uh');
    speech.partial('hmm');
    await t.pump(BargeIn.window + const Duration(milliseconds: 100));
    expect(voice.resumes, 1);
    expect(lastReply(app).status, MessageStatus.ok);
    voice.finish();
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('real words while she speaks: she stays silent, the old reply is canceled and the new turn is answered', (t) async {
    final (app, speech, voice) = await open(t);
    speech.say('First question', 1);
    await t.pump(const Duration(milliseconds: 40));
    expect(app.state.isResponding, isTrue, reason: 'the reply is still streaming');

    speech.turnStart(interrupted: true);
    speech.partial('actually can we talk about something different');
    await t.pump(const Duration(milliseconds: 20));
    expect(lastReply(app).status, MessageStatus.stopped, reason: 'confirmed by words: canceled');
    expect(voice.speaking.value, isFalse);

    speech.say('Actually can we talk about something different', 2, interrupted: true);
    await settleReply(t, app.state);
    expect(users(app), ['First question', 'Actually can we talk about something different']);
    expect(voice.resumes, 0, reason: 'the old reply is never resumed');
    expect(lastReply(app).status, MessageStatus.ok);
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 2');
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('words that arrive after the pause window still stop her and cancel the reply', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    speech.turnStart(interrupted: true);
    await t.pump(BargeIn.window + const Duration(milliseconds: 100));
    expect(voice.resumes, 1);

    speech.partial('wait I have a question about the date');
    await t.pump(const Duration(milliseconds: 20));
    expect(voice.speaking.value, isFalse, reason: 'real words stop her even after she went on');
    speech.say('Wait I have a question about the date', 2, interrupted: true);
    await settleReply(t, app.state);
    expect(users(app), ['First question', 'Wait I have a question about the date']);
    voice.finish();
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('her own voice coming back through the microphone does not confirm and is not sent', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    final words = lastReply(app).text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    expect(words.length, greaterThan(4), reason: 'the mock reply has enough words to echo');
    final echo = words.take(6).join(' ');

    speech.turnStart(interrupted: true);
    speech.partial(echo);
    await t.pump(const Duration(milliseconds: 20));
    expect(lastReply(app).status, MessageStatus.ok);
    expect(voice.paused, isTrue, reason: 'still paused, waiting for words that are not hers');

    speech.say(echo, 2, interrupted: true);
    await t.pump(const Duration(milliseconds: 50));
    expect(users(app), ['First question'], reason: 'her own voice is never sent as a turn');
    expect(voice.resumes, 1, reason: 'she goes on');
    expect(speech.events, contains('started 2'), reason: 'the listener hears she is speaking again');
    voice.finish();
    await t.pump(const Duration(milliseconds: 50));
    expect(speech.events.last, 'finished 2');
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('after a pause with no words the same noise does not pause her again for a while', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    speech.turnStart(interrupted: true);
    await t.pump(BargeIn.window + const Duration(milliseconds: 100));
    expect(voice.pauses, 1);
    speech.turnStart(); // the listener now reports plain turn starts
    await t.pump(const Duration(milliseconds: 100));
    expect(voice.pauses, 1, reason: 'cool-down');
    await t.pump(BargeIn.cooldown);
    speech.turnStart();
    await t.pump(const Duration(milliseconds: 20));
    expect(voice.pauses, 2, reason: 'later voice pauses her again');
    voice.finish();
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('the app going inactive while she is paused releases the microphone and she does not come back', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    speech.turnStart(interrupted: true);
    await t.pump(const Duration(milliseconds: 20));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump(const Duration(milliseconds: 100));
    expect(speech.cancels, 1, reason: 'the microphone is released');
    expect(voice.speaking.value, isFalse);
    await t.pump(BargeIn.window + BargeIn.cooldown);
    expect(voice.speaking.value, isFalse, reason: 'nothing resumes while the app is away');
    expect(voice.resumes, 0, reason: 'a pause is dropped, never resumed, when listening ends');
  });

  testWidgets('a lost microphone while she is paused ends the pause without resuming her', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    speech.turnStart(interrupted: true);
    await t.pump(const Duration(milliseconds: 20));
    expect(voice.paused, isTrue);
    speech.lose();
    await t.pump(BargeIn.window + BargeIn.cooldown);
    expect(voice.resumes, 0);
    expect(voice.paused, isFalse, reason: 'the paused reply was dropped');
  });

  testWidgets('deleting all conversations while she is paused drops the pause without resuming her', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    speech.turnStart(interrupted: true);
    await t.pump(const Duration(milliseconds: 20));
    expect(voice.paused, isTrue);
    await app.state.deleteAllConversations();
    await t.pump(BargeIn.window + BargeIn.cooldown);
    expect(voice.resumes, 0);
    expect(voice.speaking.value, isFalse);
    expect(voice.paused, isFalse);
  });

  testWidgets('the first one or two words of her own current sentence do not cancel the reply', (t) async {
    final (app, speech, voice) = await open(t);
    speech.say('First question', 1);
    await t.pump(const Duration(milliseconds: 40));
    expect(app.state.isResponding, isTrue);
    await settleReply(t, app.state);
    voice.sayingNow = 'Your next step is simple.';
    speech.turnStart(interrupted: true);
    speech.partial('your next');
    await t.pump(const Duration(milliseconds: 20));
    expect(lastReply(app).status, MessageStatus.ok, reason: 'her own leaked words never cancel');
    expect(voice.paused, isTrue);
    await t.pump(BargeIn.window + const Duration(milliseconds: 100));
    expect(voice.resumes, 1);
    voice.finish();
    await t.pump(const Duration(seconds: 4));
  });

  for (final word in ['wait', 'no', 'stop', 'para', 'espera', 'no espera', 'hold on']) {
    testWidgets('a short real interruption "$word" stops her even when her reply contains that word', (t) async {
      final (app, speech, voice) = await open(t);
      await speaking(t, app, speech, voice);
      speech.turnStart(interrupted: true);
      speech.partial(word);
      await t.pump(const Duration(milliseconds: 20));
      expect(voice.speaking.value, isFalse);
      expect(voice.resumes, 0);
      speech.say(word, 2, interrupted: true);
      await settleReply(t, app.state);
      expect(users(app), ['First question', word], reason: 'the final is sent, not dropped as an echo');
      voice.finish();
      await t.pump(const Duration(seconds: 4));
    });
  }

  testWidgets('Stop while a reply is streaming and the voice detector fired cancels at once and she stays silent', (t) async {
    final (app, speech, voice) = await open(t);
    speech.say('First question', 1);
    await t.pump(const Duration(milliseconds: 40));
    expect(app.state.isResponding, isTrue);
    speech.turnStart(interrupted: true);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump(const Duration(milliseconds: 5));
    expect(lastReply(app).status, MessageStatus.stopped, reason: 'an explicit stop still shows stopped');
    expect(voice.speaking.value, isFalse);
    await t.pump(BargeIn.window + BargeIn.cooldown);
    expect(voice.speaking.value, isFalse);
    expect(voice.resumes, 0);
  });

  testWidgets('Stop while she is paused keeps her silent: she never goes on after an explicit stop', (t) async {
    final (app, speech, voice) = await open(t);
    await speaking(t, app, speech, voice);
    speech.turnStart(interrupted: true);
    await t.pump(const Duration(milliseconds: 20));
    expect(voice.paused, isTrue);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump(BargeIn.window + BargeIn.cooldown);
    expect(voice.speaking.value, isFalse);
    expect(voice.paused, isFalse);
  });

  group('BargeIn', () {
    test('words need real letters, not fillers', () {
      expect(BargeIn.hasWords('uh'), isFalse);
      expect(BargeIn.hasWords('hmm uh'), isFalse);
      expect(BargeIn.hasWords(''), isFalse);
      expect(BargeIn.hasWords('wait'), isTrue);
      expect(BargeIn.hasWords('no'), isTrue);
      expect(BargeIn.hasWords('espera un momento'), isTrue);
    });

    test('short real interruptions are never taken for her voice, even when her text contains the word', () {
      const en = 'Wait for them to answer. Do not stop listening; no rush, hold on to the topic.';
      const es = 'Espera su respuesta. No espera mucho, para ellos es normal; para y escucha.';
      for (final w in ['wait', 'no', 'stop', 'hold on', 'hang on']) {
        expect(BargeIn.confirms(w, en), isTrue, reason: w);
      }
      for (final w in ['para', 'espera', 'no espera', 'un momento']) {
        expect(BargeIn.confirms(w, es), isTrue, reason: w);
      }
    });

    test('one or two words: her own current sentence is not the user, listed interruptions and other words are', () {
      const en = 'Wait for them to answer. What do you think of your next move? Tell me more later.';
      const es = 'Espera su respuesta. ¿Qué te parece tu próximo paso? Para ellos es normal.';
      // Her current and next sentence: the leaked first partials of her own voice.
      expect(BargeIn.confirms('your next', en, speakingNow: 'What do you think of your next move? Tell me more later.'), isFalse);
      expect(BargeIn.confirms('what do', en, speakingNow: 'What do you think of your next move?'), isFalse);
      expect(BargeIn.confirms('tu próximo', es, speakingNow: '¿Qué te parece tu próximo paso?'), isFalse);
      // Listed interruptions confirm even when she is saying that very word.
      for (final w in ['wait', 'no', 'Wait!', 'hold on', 'actually', 'excuse me']) {
        expect(BargeIn.confirms(w, en, speakingNow: 'Wait for them to answer. No rush, hold on, actually.'), isTrue, reason: w);
      }
      for (final w in ['espera', 'para', 'Perdón', 'un momento', 'no espera', 'pará']) {
        expect(BargeIn.confirms(w, es, speakingNow: 'Espera su respuesta. Para ellos, no, perdón, un momento, pará.'), isTrue, reason: w);
      }
      // Other real words that are not in what she is saying now.
      expect(BargeIn.confirms('really', en, speakingNow: 'What do you think of your next move?'), isTrue);
      expect(BargeIn.confirms('tell me', en, speakingNow: 'What do you think of your next move?'), isTrue);
      expect(BargeIn.confirms('cuéntame', es, speakingNow: '¿Qué te parece tu próximo paso?'), isTrue);
      // 3+ words keep the alignment rule.
      expect(BargeIn.confirms('what do you think', en, speakingNow: ''), isFalse);
    });

    test('echo with one misheard word is still her voice', () {
      const coach = 'Start with a simple question about their weekend, then listen and follow up.';
      expect(BargeIn.isEcho('start with a simple question', coach), isTrue);
      expect(BargeIn.isEcho('start with a simple answer', coach), isTrue, reason: '5 words, one wrong');
      expect(BargeIn.isEcho('start with the simple question about', coach), isTrue, reason: '6 words, one wrong');
      expect(BargeIn.isEcho('about their weekend', coach), isTrue);
      expect(BargeIn.isEcho('about her weekend then', coach), isTrue, reason: '4 words, one wrong');
      expect(BargeIn.isEcho('can we talk about something', coach), isFalse);
      expect(BargeIn.isEcho('a simple question', 'Ask a simple question first. A simple question works.'), isTrue);
    });

    test('echo: a run of the coach\'s words, or most of its word pairs', () {
      const coach = 'Start with a simple question about their weekend, then listen and follow up.';
      expect(BargeIn.isEcho('about their weekend then listen', coach), isTrue);
      expect(BargeIn.isEcho('start with a simple question about the weekend then listen', coach), isTrue, reason: 'one misheard word');
      expect(BargeIn.isEcho('can we talk about something else', coach), isFalse);
      expect(BargeIn.confirms('hold on I disagree', coach), isTrue);
      expect(BargeIn.confirms('simple question', coach), isFalse, reason: 'two words of her own sentence');
    });
  });
}
