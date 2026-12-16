import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:datewise_ai/main.dart' as app;
import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/neural_voice/pcm_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('clean install, native localized navigation and PCM interruption', (
    t,
  ) async {
    final dir = await getApplicationSupportDirectory();
    final spanish =
        File('${dir.path}/wg-es').existsSync() ||
        WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'es';
    Finder key(String id) => find.byKey(ValueKey(id));
    Future<void> waitFor(String id) async {
      final clock = Stopwatch()..start();
      while (key(id).evaluate().isEmpty &&
          clock.elapsed < const Duration(seconds: 45)) {
        await t.pump(const Duration(milliseconds: 250));
      }
      expect(key(id), findsOneWidget, reason: id);
      await t.pump(const Duration(milliseconds: 650));
    }

    Future<void> tap(String id) async {
      await waitFor(id);
      await t.ensureVisible(key(id));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(key(id));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
    }

    await app.main();
    await t.pump();
    await tap('get-started');
    await tap('goal-profile');
    await tap('onboarding-continue');
    await tap(spanish ? 'lang-es' : 'lang-en');
    await tap('onboarding-continue');
    await tap('age-confirm');
    await tap('onboarding-continue');
    await tap(spanish ? 'chat-sofia' : 'chat-ava');
    await tap('paywall-close');
    await waitFor('tab-home');
    await binding.convertFlutterSurfaceToImage();
    await t.pump();
    for (final tab in [
      AppTab.home,
      AppTab.coaches,
      AppTab.progress,
      AppTab.you,
    ]) {
      await tap('tab-${tab.name}');
      final context = t.element(key('tab-${tab.name}'));
      expect(context.read<ShellController>().tab, tab);
      expect(
        Localizations.localeOf(context).languageCode,
        spanish ? 'es' : 'en',
      );
      await t.pump(const Duration(seconds: 1));
      final png = await binding.takeScreenshot(tab.name);
      expect(png.length, greaterThan(20000));
      await File('${dir.path}/${tab.name}.png').writeAsBytes(png, flush: true);
    }
    // AudioTrack smoke check, separate from model inference and real microphone QA.
    final assets = await const MethodChannel(
      'datewise/pcm_player',
    ).invokeMethod<String>('voiceAssets');
    expect(assets, isNotNull);
    final player = ChannelPcmPlayer();
    final tone = Float32List.fromList(
      List.generate(
        22050,
        (i) => 0.03 * math.sin(2 * math.pi * 440 * i / 22050),
      ),
    );
    final first = await player.play(tone, 22050, keepSession: true);
    await player.stop();
    expect(await first.finished, isFalse);
    final next = await player.play(tone, 22050, keepSession: false);
    expect(await next.finished.timeout(const Duration(seconds: 8)), isTrue);
  }, timeout: const Timeout(Duration(minutes: 6)));
}
