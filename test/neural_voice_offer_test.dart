// The chat's consent card for the coach's natural voice: shown only when the pack is missing, Download starts only
// that coach's voice, Not now is remembered, progress and cancel are visible, English and Spanish, cellular warning.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'package:datewise_ai/l10n/l10n.dart';

import 'package:datewise_ai/avatar/neural_voice_offer.dart';
import 'package:datewise_ai/avatar/neural_voice_sheet.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/services/neural_voice/neural_speech_audio_backend.dart';
import 'package:datewise_ai/services/neural_voice/neural_voice_library.dart';
import 'package:datewise_ai/services/neural_voice/neural_voices.dart';
import 'package:datewise_ai/services/voice_service.dart';

import 'helpers.dart';
import 'support/neural_fakes.dart';

class _Library extends FakeLibrary {
  final installs = <String>[];
  final states = <String, NeuralVoiceState>{};
  final canceled = <String>[];

  @override
  NeuralVoiceState stateOf(String id) => states[id] ?? super.stateOf(id);

  @override
  Future<bool> install(NeuralVoice voice) async {
    installs.add(voice.id);
    return true;
  }

  @override
  void cancel(String id) => canceled.add(id);

  void set(String id, NeuralVoiceState s) {
    states[id] = s;
    notifyListeners();
  }
}

Widget _screen(Widget body, String language) => MaterialApp(
      locale: Locale(language),
      localizationsDelegates: localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: body),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const tts = MethodChannel('flutter_tts');
  const pcm = MethodChannel('datewise/pcm_player');
  var mobile = false;

  setUp(() {
    mobile = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(tts, (c) async => 1);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pcm, (c) async => c.method == 'networkIsExpensive' ? mobile : null);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(tts, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pcm, null);
  });

  Future<(_Library, TestApp)> pump(WidgetTester tester, Coach coach, {Map<String, Object>? prefs}) async {
    final library = _Library();
    final backend = NeuralSpeechAudioBackend(library: library, synth: FakeSynth(), player: FakePlayer(), keepSession: () => false);
    final voice = DeviceVoiceService.forTesting(FlutterTts(), const [], audio: backend);
    final app = await makeState(prefs: prefs ?? onboardedPrefs(coach: coach.id, language: coach.language.name));
    await tester.pumpWidget(wrap(app, _screen(NeuralVoiceOffer(coach: coach), coach.language.name), voice: voice));
    await tester.pump();
    return (library, app);
  }

  testWidgets('English: the card names the coach, the size, and starts nothing until Download is tapped', (tester) async {
    final (library, _) = await pump(tester, Coaches.ava);
    expect(find.text('Ava can sound more natural'), findsOneWidget);
    expect(find.textContaining('Wi-Fi recommended'), findsOneWidget);
    expect(find.textContaining('74 MB'), findsOneWidget, reason: 'voice 67 MB + shared English list 6 MB');
    expect(library.installs, isEmpty, reason: 'nothing downloads without the tap');
    await tester.tap(find.byKey(const ValueKey('neural-offer-download')));
    await tester.pump();
    expect(library.installs, ['en-f'], reason: 'only this coach\'s voice');
  });

  testWidgets('Spanish: Sofía is offered her own Spanish voice, in Spanish', (tester) async {
    final (library, _) = await pump(tester, Coaches.sofia);
    expect(find.text('Sofía puede sonar más natural'), findsOneWidget);
    expect(find.text('Ahora no'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('neural-offer-download')));
    await tester.pump();
    expect(library.installs, ['es-f']);
  });

  testWidgets('progress and Cancel while downloading; the card goes away once the voice is installed', (tester) async {
    final (library, _) = await pump(tester, Coaches.ethan);
    library.set('en-m', const NeuralVoiceState(NeuralInstallPhase.downloading, progress: 0.42));
    await tester.pump();
    expect(find.text('Downloading 42%'), findsOneWidget);
    expect(find.byKey(const ValueKey('neural-offer-progress')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('neural-offer-cancel')));
    expect(library.canceled, ['en-m']);
    library.installed.add('en-m');
    library.set('en-m', const NeuralVoiceState(NeuralInstallPhase.ready));
    await tester.pump();
    expect(find.byKey(const ValueKey('neural-voice-offer')), findsNothing);
  });

  testWidgets('Not now is remembered: the card does not come back, in this or a later conversation', (tester) async {
    final (library, app) = await pump(tester, Coaches.diego);
    await tester.tap(find.byKey(const ValueKey('neural-offer-not-now')));
    await tester.pump();
    expect(find.byKey(const ValueKey('neural-voice-offer')), findsNothing);
    expect(app.state.neuralVoiceDeclined, isTrue);
    expect(app.storage.neuralVoiceDeclined, isTrue);
    expect(library.installs, isEmpty);
    // A fresh screen over the same storage stays hidden.
    final again = await pump(tester, Coaches.diego, prefs: {...onboardedPrefs(coach: 'diego', language: 'es'), 'dw_neural_voice_declined': true});
    expect(find.byKey(const ValueKey('neural-voice-offer')), findsNothing);
    expect(again.$1.installs, isEmpty);
  });

  testWidgets('a mobile-data connection gets a warning with the size', (tester) async {
    mobile = true;
    await pump(tester, Coaches.ava);
    await tester.pump();
    expect(find.byKey(const ValueKey('neural-offer-mobile-data')), findsOneWidget);
    expect(find.textContaining('mobile data'), findsOneWidget);
  });

  testWidgets('a failed download says why and offers to try again', (tester) async {
    final (library, _) = await pump(tester, Coaches.ava);
    await tester.tap(find.byKey(const ValueKey('neural-offer-download')));
    await tester.pump();
    library.set('en-f', const NeuralVoiceState(NeuralInstallPhase.failed, error: 'the download was interrupted', failure: NeuralFailure.interrupted));
    await tester.pump();
    expect(find.textContaining('Could not download: the connection was interrupted'), findsOneWidget);
    expect(find.byKey(const ValueKey('neural-offer-download')), findsOneWidget);
    // Not now works on a failed card too: it goes away (retry stays in Settings).
    await tester.tap(find.byKey(const ValueKey('neural-offer-not-now')));
    await tester.pump();
    expect(find.byKey(const ValueKey('neural-voice-offer')), findsNothing);
  });

  testWidgets('a failure is said in Spanish in the Spanish UI (no raw English)', (tester) async {
    final (library, _) = await pump(tester, Coaches.sofia);
    await tester.tap(find.byKey(const ValueKey('neural-offer-download')));
    await tester.pump();
    library.set('es-f', const NeuralVoiceState(NeuralInstallPhase.failed, error: 'the download was interrupted', failure: NeuralFailure.interrupted));
    await tester.pump();
    expect(find.textContaining('No se pudo descargar: se interrumpió la conexión'), findsOneWidget);
    expect(find.textContaining('interrupted'), findsNothing);
  });

  testWidgets('Download is disabled while any voice is downloading (no silent queued second install)', (tester) async {
    final (library, _) = await pump(tester, Coaches.ava);
    library.set('en-m', const NeuralVoiceState(NeuralInstallPhase.downloading, progress: 0.1)); // another voice, e.g. from Settings
    await tester.pump();
    expect(tester.widget<TextButton>(find.byKey(const ValueKey('neural-offer-download'))).onPressed, isNull,
        reason: 'the chat card cannot start a second install');
    library.set('en-m', const NeuralVoiceState(NeuralInstallPhase.downloading, progress: 0.1));
    await tester.pumpWidget(wrap((await makeState(prefs: onboardedPrefs())), _screen(NeuralVoiceCard(library: library), 'en')));
    await tester.pump();
    final buttons = tester.widgetList<TextButton>(find.byKey(const ValueKey('neural-voice-action-ava')));
    expect(buttons.single.onPressed, isNull, reason: 'Ava\'s Download is disabled while Ethan\'s voice downloads');
  });

  testWidgets('opening the conversation warms the coach\'s voice when its pack is installed', (tester) async {
    final library = _Library()..installed.add('en-f');
    final synth = FakeSynth();
    final backend = NeuralSpeechAudioBackend(library: library, synth: synth, player: FakePlayer(), keepSession: () => false);
    final voice = DeviceVoiceService.forTesting(FlutterTts(), const [], audio: backend);
    final app = await makeState(prefs: onboardedPrefs());
    await tester.pumpWidget(wrap(app, _screen(NeuralVoiceOffer(coach: Coaches.ava), 'en'), voice: voice));
    await tester.pump();
    await tester.pump();
    expect(synth.loaded, {'en-f'});
    expect(synth.loadCalls, 1);
  });

  testWidgets('no neural voice on this device (Android, web): no card', (tester) async {
    final app = await makeState(prefs: onboardedPrefs());
    final voice = DeviceVoiceService.forTesting(FlutterTts(), const []);
    await tester.pumpWidget(wrap(app, _screen(NeuralVoiceOffer(coach: Coaches.ava), 'en'), voice: voice));
    await tester.pump();
    expect(find.byKey(const ValueKey('neural-voice-offer')), findsNothing);
  });

  testWidgets('Settings card says when the natural voice was switched off for the session', (tester) async {
    final app = await makeState(prefs: onboardedPrefs());
    await tester.pumpWidget(wrap(app, _screen(NeuralVoiceCard(library: _Library(), switchedOff: true), 'en')));
    await tester.pump();
    expect(find.byKey(const ValueKey('neural-voice-switched-off')), findsOneWidget);
    expect(find.textContaining('switched off for this session'), findsOneWidget);
  });
}
