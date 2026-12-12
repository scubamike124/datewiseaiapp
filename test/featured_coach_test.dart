import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/screens/welcome_screen.dart';
import 'package:datewise_ai/widgets/dw.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  for (final language in ['en', 'es']) {
    testWidgets('welcome features Ava in $language', (tester) async {
      await pumpScreen(tester, const WelcomeScreen(), locale: Locale(language));
      final portraits = tester.widgetList<CoachImage>(find.byType(CoachImage));
      expect(portraits, isNotEmpty);
      expect(portraits.map((portrait) => portrait.coach.id), everyElement('ava'));
    });
  }

  testWidgets('Home features Ava and preserves the selected coach', (tester) async {
    final app = await pumpApp(tester, prefs: onboardedPrefs(coach: 'ethan'));
    final hero = tester.widget<CoachImage>(
      find.byKey(const ValueKey('home-featured-portrait')),
    );

    expect(hero.coach, Coaches.ava);
    expect(app.state.selectedCoach, Coaches.ethan);
    expect(find.textContaining('Ethan is ready'), findsOneWidget);
    expect(Coaches.all.map((coach) => coach.id), ['ava', 'ethan', 'sofia', 'diego']);
  });
}
