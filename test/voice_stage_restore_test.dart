import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:datewise_ai/avatar/coach_stage_avatar.dart';
import 'package:datewise_ai/screens/shell.dart';

import 'fake_duplex.dart';
import 'fake_voice.dart';
import 'helpers.dart';

void main() {
  for (final coach in ['ava', 'ethan', 'sofia', 'diego']) {
    testWidgets(
      '$coach shows the original voice portrait and keeps one live listener',
      (t) async {
        final voice = ScriptedVoice();
        final speech = DuplexFake();
        final app = await pumpApp(
          t,
          tab: AppTab.chat,
          voice: voice,
          speech: speech,
          prefs: onboardedPrefs(
            coach: coach,
            language: ['sofia', 'diego'].contains(coach) ? 'es' : 'en',
          ),
        );
        await t.tap(find.byKey(const ValueKey('voice-mode')));
        await t.pumpAndSettle();
        final stage = t.widget<CoachStageAvatar>(find.byType(CoachStageAvatar));
        expect(stage.coach.id, coach);
        expect(stage.lipSync, same(voice.lipSync));
        expect(find.byKey(const ValueKey('voice-caption')), findsNothing);
        await voice.speak('First phrase. Second phrase.', stage.coach);
        await t.pump();
        expect(find.byKey(const ValueKey('voice-caption')), findsNothing);
        voice.lipSync.addLevels(0, .01, List.filled(180, .1));
        await t.pump(const Duration(milliseconds: 210));
        expect(find.byKey(const ValueKey('voice-caption')), findsOneWidget);
        expect(find.text('First phrase.'), findsOneWidget);
        expect(find.text('First phrase. Second phrase.'), findsNothing);
        await t.tap(find.byKey(const ValueKey('toggle-captions')));
        await t.pump();
        expect(find.byKey(const ValueKey('voice-caption')), findsNothing);
        await t.tap(find.byKey(const ValueKey('toggle-captions')));
        await t.pump();
        expect(find.byKey(const ValueKey('voice-caption')), findsOneWidget);
        voice.finish();
        await t.pump();
        expect(find.byKey(const ValueKey('voice-caption')), findsNothing);
        await t.tap(find.byKey(const ValueKey('toggle-avatar')));
        await t.pump();
        expect(app.state.voiceAvatarCollapsed, isTrue);
        expect(find.byType(CoachStageAvatar), findsNothing);
        await t.tap(find.byKey(const ValueKey('toggle-avatar')));
        await t.pump();
        expect(find.byType(CoachStageAvatar), findsOneWidget);
        expect(speech.starts, 1);
        expect(speech.cancels, 0);
        await t.tap(find.byIcon(Icons.keyboard_alt_outlined));
        await t.pump();
        expect(find.byKey(const ValueKey('voice-stage-scroll')), findsNothing);
        expect(speech.cancels, 1);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('small screens with large text retain access to controls', (
    t,
  ) async {
    await pumpApp(
      t,
      size: const Size(375, 667),
      scale: 2,
      tab: AppTab.chat,
      voice: ScriptedVoice(),
      speech: DuplexFake(),
      prefs: onboardedPrefs(),
    );
    await t.tap(find.byKey(const ValueKey('voice-mode')));
    await t.pumpAndSettle();
    expect(find.byType(CoachStageAvatar), findsNothing);
    await t.tap(find.byKey(const ValueKey('toggle-avatar')));
    await t.pump();
    expect(find.byType(CoachStageAvatar), findsOneWidget);
    expect(
      find.byKey(const ValueKey('voice-stop')).hitTestable(),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
