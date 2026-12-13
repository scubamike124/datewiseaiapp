// The bundled Kokoro clips cover every sentence of the fixed notices, per coach, in each coach's language and the
// coach's own voice from the voice map; Ava's are af_heart with the approved engine and settings.
//
// To (re)generate the clips: DW_DUMP_CLIP_SENTENCES=build/clip_sentences.json flutter test test/bundled_voice_clips_test.dart
// then python tool/tts/render_bundled_clips.py build/clip_sentences.json (see that script).
import 'dart:convert';
import 'dart:io';

import 'package:datewise_ai/avatar/bundled_voice_clips.dart';
import 'package:datewise_ai/avatar/bundled_voice_clips_data.dart';
import 'package:datewise_ai/avatar/kokoro_audio_backend.dart';
import 'package:datewise_ai/l10n/app_localizations.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/coach_kokoro_voices.dart';
import 'package:datewise_ai/services/voice_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The notices said aloud that have bundled clips: allowance and limits, connection and service errors, and the
/// "voice unavailable" notice (last).
List<String> bundledNotices(AppLocalizations l) => [
      l.coachLimitDaily,
      l.coachLimitMonthly,
      l.coachLimitSlowDown,
      l.coachLimitBudgetUsedUp,
      l.coachLimitServiceProblem,
      l.coachUsageNoticeDaily,
      l.coachUsageNoticeMonthly,
      l.chatErrorBusy,
      l.chatErrorOffline,
      l.chatErrorServer,
      l.chatErrorUnavailable,
      l.coachPlaybackUnavailable,
    ];

Map<String, Object> expectedClips() {
  final out = <String, Object>{};
  for (final id in ['ava', 'ethan', 'sofia', 'diego']) {
    final coach = Coaches.byId(id);
    final l = lookupAppLocalizations(Locale(coach.language.name));
    final v = CoachKokoroVoices.byCoach[id]!;
    final sentences = <String>{
      for (final n in bundledNotices(l)) ...DeviceVoiceService.kokoroSentences(n, coach.language),
    }.toList();
    out[id] = {
      'voice': v.voice,
      'lang': coach.language == CoachLanguage.es ? 'es' : 'en-us',
      'speed': KokoroSpeechAudioBackend.speedOf(v.voice, CoachVoiceProfile.of(coach).rate),
      'approved': v.approved,
      'sentences': sentences,
      'unavailable': DeviceVoiceService.kokoroSentences(l.coachPlaybackUnavailable, coach.language),
    };
  }
  return out;
}

void main() {
  final expected = expectedClips();
  final dump = Platform.environment['DW_DUMP_CLIP_SENTENCES'];
  if (dump != null && dump.isNotEmpty) {
    File(dump).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(expected));
  }

  test('voice map: Ava af_heart 1.0 (approved); Ethan am_michael 1.0, Sofía ef_dora 0.9, Diego em_alex 0.9', () {
    expect(CoachKokoroVoices.ava.voice, 'af_heart');
    expect(CoachKokoroVoices.ava.speed, 1.0);
    expect(CoachKokoroVoices.ava.approved, isTrue);
    expect(CoachVoiceProfile.ava.kokoroVoice, 'af_heart');
    for (final c in ['ethan', 'sofia', 'diego']) {
      expect(CoachKokoroVoices.byCoach[c]!.approved, isFalse, reason: '$c: recommended, not confirmed by the owner yet');
    }
    expect((CoachKokoroVoices.ethan.voice, CoachKokoroVoices.ethan.speed), ('am_michael', 1.0));
    expect((CoachKokoroVoices.sofia.voice, CoachKokoroVoices.sofia.speed), ('ef_dora', 0.9));
    expect((CoachKokoroVoices.diego.voice, CoachKokoroVoices.diego.speed), ('em_alex', 0.9));
    expect(CoachVoiceProfile.ethan.kokoroVoice, 'am_michael');
    expect(CoachVoiceProfile.sofia.kokoroVoice, 'ef_dora');
    expect(CoachVoiceProfile.diego.kokoroVoice, 'em_alex');
    // Every coach's live speed is the map's fixed speed (never the rate-derived fallback).
    for (final MapEntry(key: id, value: v) in CoachKokoroVoices.byCoach.entries) {
      expect(KokoroSpeechAudioBackend.speedOf(v.voice, CoachVoiceProfile.of(Coaches.byId(id)).rate), v.speed, reason: id);
    }
  });

  test('Spanish notice clips are statements, not yes/no questions (Kokoro keeps their ending flat)', () {
    for (final id in ['sofia', 'diego']) {
      for (final s in (expected[id]! as Map<String, Object>)['sentences']! as List<String>) {
        expect(s.contains('?') || s.contains('¿'), isFalse, reason: '$id: $s');
      }
    }
  });

  test('the speech server accepts every coach voice, language and speed (backend/kokoro_speech.mjs)', () {
    final server = File('backend/kokoro_speech.mjs').readAsStringSync();
    final min = double.parse(RegExp(r'SPEED_MIN = ([\d.]+)').firstMatch(server)!.group(1)!);
    final max = double.parse(RegExp(r'SPEED_MAX = ([\d.]+)').firstMatch(server)!.group(1)!);
    for (final MapEntry(key: id, value: v) in CoachKokoroVoices.byCoach.entries) {
      final lang = Coaches.byId(id).language == CoachLanguage.es ? 'es' : 'en-us';
      expect(server, contains("${v.voice}: '$lang'"), reason: '$id: ${v.voice} must be on the server allowlist');
      expect(v.speed! >= min && v.speed! <= max, isTrue, reason: '$id speed ${v.speed}');
    }
  });

  test('the clips were rendered with the approved engine, model and settings', () {
    expect(bundledClipEngine, contains('kokoro-onnx 0.6.1'));
    expect(bundledClipEngine, contains('6e742170d309016e5891a994e1ce1559c702a2ccd0075e67ef7157974f6406cb'));
    expect(bundledClipEngine, contains('bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d'));
  });

  for (final MapEntry(key: id, value: e as Map<String, Object>) in expected.entries) {
    test('$id: every sentence of the fixed notices has a clip in ${e['voice']} (${e['lang']})', () {
      final voice = e['voice']! as String;
      final missing = <String>[];
      for (final s in e['sentences']! as List<String>) {
        final clip = BundledVoiceClips.lookup(voice, s);
        if (clip == null) {
          missing.add(s);
          continue;
        }
        expect(File(clip.asset).existsSync(), isTrue, reason: clip.asset);
        expect(clip.asset, startsWith('assets/voice_clips/$id/'));
        expect(clip.mouth, isNotEmpty);
      }
      expect(missing, isEmpty, reason: 'rerun tool/tts/render_bundled_clips.py');
      expect(BundledVoiceClips.unavailableNotice(voice), e['unavailable']);
      expect(bundledClipSettings[voice], {'speed': e['speed'], 'lang': e['lang']},
          reason: 'clips rendered with the voice map\'s current settings');
    });
  }
}
