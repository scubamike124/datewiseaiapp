// One coach, one identity everywhere: the profile (name, gender, language), the portrait and avatar assets, the
// pilot clip, the Kokoro voice (gender and language of the preset), the bundled notice clips, the recognizer and
// speech locales, the greeting text and the server's coach list (backend/coach_prompts.js) all agree.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:datewise_ai/avatar/bundled_voice_clips_data.dart';
import 'package:datewise_ai/avatar/coach_clips.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/coach_kokoro_voices.dart';
import 'package:datewise_ai/services/reply_language.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/voice_service.dart';

void main() {
  final server = File('backend/coach_prompts.js').readAsStringSync();
  final expected = {
    'ava': ('Ava', CoachGender.female, CoachLanguage.en),
    'ethan': ('Ethan', CoachGender.male, CoachLanguage.en),
    'sofia': ('Sofía', CoachGender.female, CoachLanguage.es),
    'diego': ('Diego', CoachGender.male, CoachLanguage.es),
  };

  for (final coach in Coaches.all) {
    group(coach.id, () {
      final (name, gender, language) = expected[coach.id]!;
      final voice = CoachKokoroVoices.byCoach[coach.id]!;

      test('profile: $name, ${gender.name}, ${language.code}', () {
        expect((coach.name, coach.gender, coach.language), (name, gender, language));
      });

      test('portrait, avatar frames, pilot clip and bundled clips exist under the coach id', () {
        for (final path in [coach.heroAsset, coach.avatarAsset, 'assets/avatar/${coach.id}/manifest.json']) {
          expect(File(path).existsSync(), isTrue, reason: path);
        }
        final clip = CoachClips.referenceFor(coach.id)!;
        expect(File(clip.asset).existsSync(), isTrue);
        expect(clip.language, language);
        final clips = bundledClipData.entries.where((e) => e.key.startsWith('${voice.voice}|'));
        expect(clips, isNotEmpty);
        for (final e in clips) {
          expect(e.value.asset, startsWith('assets/voice_clips/${coach.id}/'), reason: e.key);
        }
      });

      test('the Kokoro voice matches the gender and language (${voice.voice})', () {
        // Kokoro v1.0 preset names: language letter (a/b English, e Spanish), then f(emale) or m(ale).
        final lang = voice.voice[0];
        final sex = voice.voice[1];
        expect(language == CoachLanguage.es ? lang == 'e' : (lang == 'a' || lang == 'b'), isTrue, reason: voice.voice);
        expect(sex, gender == CoachGender.female ? 'f' : 'm', reason: voice.voice);
        expect(CoachVoiceProfile.of(coach).kokoroVoice, voice.voice);
        expect(bundledClipSettings[voice.voice]!['lang'], language == CoachLanguage.es ? 'es' : 'en-us');
      });

      test('recognizer and speech locales follow the language (${language.locale})', () {
        expect(SpeechService.localesFor(language).first, language.locale);
        expect(CoachVoiceProfile.of(coach).locales.first, language.locale);
        expect(language.locale, language == CoachLanguage.es ? 'es-MX' : 'en-US');
      });

      test('greeting and voice intro name the coach, in the coach language', () {
        expect(coach.greeting, contains('**$name**'));
        expect(coach.voiceIntro, contains(name));
        expect(ReplyLanguage.detect(coach.greeting.replaceAll('**', ''), fallback: language == CoachLanguage.en ? CoachLanguage.es : CoachLanguage.en),
            language);
        expect(coach.aiLabel, language == CoachLanguage.es ? startsWith('Coach de citas con IA') : startsWith('AI dating coach'));
      });

      test('the server has the same name and language', () {
        final block = RegExp('  ${coach.id}: \\{\\n    name: \'([^\']+)\',\\n    lang: \'(en|es)\'').firstMatch(server);
        expect(block, isNotNull);
        expect(block![1], name);
        expect(block[2], language.name);
      });
    });
  }

  test('four different voices, one per coach', () {
    expect(CoachKokoroVoices.byCoach.values.map((v) => v.voice).toSet(), hasLength(4));
  });
}
