// QA: data deletion, Coach memory consent, the 18+ gate, and consistency of
// the privacy disclosures (in-app policy, PrivacyInfo.xcprivacy, App Store
// privacy answers) with what the app and the backend actually do.
//
// Defects are listed in docs/qa/SUBSCRIPTION_PRIVACY_REPORT.md; the D5 test
// (memory OFF deletes the note) now runs unskipped.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:datewise_ai/content/legal_text.dart';
import 'package:datewise_ai/content/support_text.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/tier.dart';
import 'package:datewise_ai/models/user_profile.dart';
import 'package:datewise_ai/services/ai_service.dart';
import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/speech_service.dart';
import 'package:datewise_ai/services/storage_service.dart';
import 'package:datewise_ai/services/store_service.dart';
import 'package:datewise_ai/state/app_state.dart';

import 'helpers.dart';

/// Records every request the coach backend would receive.
class _RecordingAI implements AIService {
  final payloads = <Map<String, Object>>[];
  final _backend = BackendAIService(endpoint: 'https://example.invalid');
  @override
  String get providerLabel => 'recording';
  @override
  Stream<String> streamReply({
    required List<ChatMessage> history,
    required SubscriptionTier tier,
    UserProfile? profile,
    Coach? coach,
  }) {
    payloads.add(_backend.buildPayload(history, tier, profile, coach));
    return Stream.fromIterable(['Sure.']);
  }

  String get lastJson => jsonEncode(payloads.last);
}

Future<(AppState, _RecordingAI, StorageService)> _make(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final storage = await StorageService.create();
  final ai = _RecordingAI();
  final state = AppState(storage: storage, ai: ai, store: FakeStoreService(entitled: true));
  return (state, ai, storage);
}

class _SpyingSpeech extends NoSpeechService {
  int readyCalls = 0;
  int starts = 0;
  @override
  bool get available => true;
  @override
  Future<bool> ensureReady() async {
    readyCalls++;
    return true;
  }

  @override
  Future<SpeechStart> start({
    required String localeId,
    List<String> fallbackLocales = const [],
    required void Function(String words) onWords,
    void Function()? onUnsupported,
    void Function(String words)? onEnded,
  }) async {
    starts++;
    return SpeechStart.started;
  }
}

const _secret = 'I am 31 and shy, on Zoosk';

/// The only files allowed to touch the file system: the natural voice's read of its bundled model files and the removal
/// of the old downloaded copies (folder lookup). The voices are public model files inside the app; nothing the person
/// says or types is ever written to a file.
const _voicePackFiles = {
  'lib/services/neural_voice/bundled_voices.dart',
  'lib/services/neural_voice/neural_voice_factory_io.dart',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Delete my data', () {
    test('clears every DateWise key: chats, profile, plan, memory, stats, legacy caches', () async {
      final (state, _, storage) = await _make({
        ...onboardedPrefs(),
        'dw_memory_on': true,
        'dw_memory_text': _secret,
        'dw_active_days': ['2026-11-20', '2026-11-21'],
        'dw_tier': 'magnet',
        'dw_intro_seen': true,
        'dw_analysis_cache': '[{"key":"x"}]',
        'dw_batch_cache': '[]',
      });
      await state.sendMessage('my first date is Friday');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await state.togglePlanItem(0);
      final prefs = await SharedPreferences.getInstance();
      expect(storage.protectedValue('threads'), contains('Friday'));
      expect(storage.protectedValue('plan'), isNotNull);
      expect(prefs.getString('dws_threads'), isNotNull);

      await state.deleteMyData();

      final left = prefs.getKeys().where((k) => k.startsWith('dw_') || k.startsWith('dws_')).toList();
      expect(left, isEmpty, reason: 'left behind: $left');
      expect(state.threads, isEmpty);
      expect(state.memoryText, isEmpty);
      expect(state.memoryEnabled, isFalse);
      expect(state.plan, isNull);
      expect(state.profile, isNull);
      expect(state.daysUsed, 0);
      expect(state.onboarded, isFalse);

      // A fresh launch on the same prefs finds nothing.
      final again = AppState(storage: await StorageService.create(), ai: _RecordingAI());
      expect(again.threads, isEmpty);
      expect(again.memoryText, isEmpty);
      expect(again.onboarded, isFalse);
    });

    test('the app writes no keys outside the dw_ prefix and no files', () {
      // clearAll() removes only dw_ keys, so every key the app writes must use it.
      final src = File('lib/services/storage_service.dart').readAsStringSync();
      final keys = RegExp(r"static const _k\w+ = '([^']+)'").allMatches(src).map((m) => m[1]!).toList();
      expect(keys, isNotEmpty);
      expect(keys.where((k) => !k.startsWith('dw_')), isEmpty);
      final lib = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          // The on-device neural voice (the two files in _voicePackFiles) is the one exception: it reads the public voice models
          // inside the app (no user data) and deletes the old downloaded copies of earlier builds. Nothing the person says or
          // types is ever written to a file.
          .where((f) => f.path.endsWith('.dart') && !f.path.contains('/l10n/') && !_voicePackFiles.contains(f.path))
          .map((f) => f.readAsStringSync())
          .join('\n');
      expect(lib.contains('SharedPreferences.getInstance'), isTrue);
      expect(RegExp(r"\bFile\(|Directory\(|path_provider|getTemporaryDirectory|sqflite|\bhive\b").hasMatch(lib), isFalse,
          reason: 'no cached files exist, so none need deleting');
      // path_provider is used only by the neural voice's folder lookup.
      final users = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && f.readAsStringSync().contains('package:path_provider'))
          .map((f) => f.path)
          .toList();
      expect(users, ['lib/services/neural_voice/neural_voice_factory_io.dart']);
    });

    test('the 18+ block survives Delete my data', () async {
      final (state, _, _) = await _make(onboardedPrefs());
      await state.markUnderage();
      await state.deleteMyData();
      final again = AppState(storage: await StorageService.create(), ai: _RecordingAI());
      expect(again.underageBlocked, isTrue);
      expect(
        await again.completeOnboarding(goals: const [], language: CoachLanguage.en, coachId: 'ava', adultConfirmed: true),
        isFalse,
      );
    });
  });

  group('Coach memory consent', () {
    test('OFF by default: a saved note is never sent', () async {
      final (state, ai, _) = await _make(onboardedPrefs());
      expect(state.memoryEnabled, isFalse);
      await state.saveMemory(_secret);
      await state.sendMessage('hi');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(ai.lastJson.contains('Zoosk'), isFalse);
      expect((ai.payloads.last['profile'] as Map).containsKey('memory'), isFalse);
    });

    test('ON: the note goes in the profile and the system prompt', () async {
      final (state, ai, _) = await _make(onboardedPrefs());
      await state.setMemoryEnabled(true);
      await state.saveMemory(_secret);
      await state.sendMessage('hi');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect((ai.payloads.last['profile'] as Map)['memory'], _secret);
      final system = (ai.payloads.last['messages'] as List).first as Map;
      expect(system['content'], contains(_secret));
    });

    test('switched OFF again: the note is no longer sent', () async {
      final (state, ai, _) = await _make({...onboardedPrefs(), 'dw_memory_on': true, 'dw_memory_text': _secret});
      await state.setMemoryEnabled(false);
      await state.sendMessage('hi');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(ai.lastJson.contains('Zoosk'), isFalse);
    });

    test('the app never writes to memory by itself (only the user does)', () async {
      final (state, _, storage) = await _make({...onboardedPrefs(), 'dw_memory_on': true});
      await state.sendMessage('I live in Austin and I am 34');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(state.memoryText, isEmpty);
      expect(storage.protectedValue('memory_text'), anyOf(isNull, isEmpty));
    });

    test('switching memory OFF deletes the stored note', () async {
      final (state, _, storage) = await _make({...onboardedPrefs(), 'dw_memory_on': true, 'dw_memory_text': _secret});
      await state.setMemoryEnabled(false);
      expect(state.memoryText, isEmpty);
      expect(storage.protectedValue('memory_text'), anyOf(isNull, isEmpty));
      // A fresh launch finds no note either, and nothing readable is stored.
      expect((await StorageService.create()).memoryText, isEmpty);
      expect((await SharedPreferences.getInstance()).getKeys().join(), isNot(contains(_secret)));
    });

    test('requests carry no identifiers: only tier, coachId, profile, turnId and messages', () async {
      final (state, ai, _) = await _make(onboardedPrefs());
      await state.sendMessage('hi');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(ai.payloads.last.keys.toSet(), {'tier', 'coachId', 'profile', 'turnId', 'messages'});
      // The turn id is the random id of the user's newest message (turn dedupe), never a user or device identifier.
      final userIds = [for (final m in state.activeThread!.messages) if (m.isUser) m.id];
      expect(ai.payloads.last['turnId'], userIds.last);
      final profile = ai.payloads.last['profile'] as Map;
      // The device country is sent only as one of four crisis-line regions (compliance F1), never more precise.
      expect(profile.keys.toSet().difference({'country'}), {'goals', 'language'});
      if (profile.containsKey('country')) expect(profile['country'], isIn(['US', 'CA', 'MX', 'ES']));
    });
  });

  group('privacy disclosures are consistent', () {
    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
    final metadata = File('docs/appstore/metadata.md').readAsStringSync();
    final body = manifest.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

    test('PrivacyInfo.xcprivacy: no tracking, three collected types (none linked), UserDefaults CA92.1', () {
      expect(RegExp(r'<key>NSPrivacyTracking</key>\s*<false/>').hasMatch(body), isTrue);
      expect(RegExp(r'<key>NSPrivacyTrackingDomains</key>\s*<array/>').hasMatch(body), isTrue);
      final types = RegExp(r'<string>(NSPrivacyCollectedDataType\w+)</string>')
          .allMatches(body)
          .map((m) => m[1])
          .where((t) => !t!.startsWith('NSPrivacyCollectedDataTypePurpose'))
          .toSet();
      expect(types, {
        'NSPrivacyCollectedDataTypeOtherUserContent',
        'NSPrivacyCollectedDataTypePurchaseHistory',
        'NSPrivacyCollectedDataTypeProductInteraction',
      });
      expect(RegExp(r'<key>NSPrivacyCollectedDataTypeLinked</key>\s*<true/>').hasMatch(body), isFalse);
      expect(RegExp(r'<key>NSPrivacyCollectedDataTypeTracking</key>\s*<true/>').hasMatch(body), isFalse);
      final purposes = RegExp(r'<string>(NSPrivacyCollectedDataTypePurpose\w+)</string>').allMatches(body).map((m) => m[1]).toSet();
      expect(purposes, {'NSPrivacyCollectedDataTypePurposeAppFunctionality'});
      expect(RegExp(r'NSPrivacyAccessedAPICategoryUserDefaults</string>\s*<key>NSPrivacyAccessedAPITypeReasons</key>\s*<array>\s*<string>CA92.1</string>')
          .hasMatch(body), isTrue);
      final project = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(project, contains('PrivacyInfo.xcprivacy in Resources'), reason: 'the manifest ships in the bundle');
    });

    test('App Store privacy answers match the manifest', () {
      expect(metadata, contains('| User Content › Other User Content'));
      expect(metadata, contains('| Purchases › Purchase History (the App Store-signed StoreKit transaction'));
      expect(metadata, contains('| Usage Data › Product Interaction (anonymous counts of coach replies'));
      expect(RegExp(r'\| Purchases › Purchase History [^\n]*\| Yes \| No \| No \| App Functionality \|').hasMatch(metadata), isTrue);
      expect(RegExp(r'\| Usage Data › Product Interaction [^\n]*\| Yes \| No \| No \| App Functionality \|').hasMatch(metadata), isTrue);
      expect(metadata, contains('**Data Not Linked to You**: User Content, Purchases, Usage\nData.'));
      expect(metadata, contains('Audio Data'), reason: 'audio is explicitly not collected');
    });

    test('the stated ASSN retention matches the backend (35 days)', () {
      final guard = File('backend/cost_guard.js').readAsStringSync();
      expect(guard, contains('export const ASSN_RETENTION_DAYS = 35;'));
      expect(manifest, contains('deleted 35 days after the'));
      expect(metadata, contains('deleted 35 days after the paid or grace period ends'));
    });

    test('the privacy policy says what is sent, and nothing more is sent', () {
      for (final policy in [kPrivacyPolicy]) {
        expect(policy, contains('no advertising, analytics, or tracking'));
        expect(policy, contains('only when Coach memory is on'));
        expect(policy, contains('not stored on our servers'));
        expect(policy, contains('aged 18 and over'));
      }
      expect(kPrivacyPolicyEs, contains('no contiene publicidad, analítica ni rastreo'));
      // What the server receives and keeps (chat-v7 cost guard), in both languages.
      for (final phrase in [
        "Apple's signed proof of your subscription (the StoreKit transaction)",
        "verifies it with Apple's certificates",
        "one-way salted hash of the subscription's transaction ID",
        'not linked to your identity',
        'hash of your network identifier',
        'status as a hash',
        'No conversation content is stored',
        'daily reply counts reset every day',
        'monthly counts are kept for the current month only',
        'rate-limit entries are short-lived',
        // ASSN state (backend/cost_guard.js ASSN_RETENTION_DAYS = 35).
        'renewal and billing-grace end dates, keyed by a hash',
        'deleted 35 days after the paid period or grace period ends',
      ]) {
        expect(kPrivacyPolicy, contains(phrase), reason: phrase);
      }
      for (final phrase in [
        'prueba firmada por Apple de tu suscripción (la transacción de StoreKit)',
        'certificados de Apple',
        'hash unidireccional con sal del ID de transacción',
        'no están vinculados a tu identidad',
        'identificador de red',
        'como un hash del ID de transacción',
        'No guardamos ningún contenido de tus conversaciones',
        'se reinician cada día',
        'solo durante el mes en curso',
        'duran poco',
        'fechas de fin de la renovación y del período de gracia, con un hash',
        'se eliminan 35 días después',
      ]) {
        expect(kPrivacyPolicyEs, contains(phrase), reason: phrase);
      }
      expect(kTermsOfService, contains('Coaching chat is available only with this paid subscription.'));
      expect(kTermsOfService, contains('auto-renewable monthly subscription'));
      // Nothing beyond what the policy lists is sent (see the identifiers test).
      final deps = File('pubspec.yaml').readAsStringSync();
      for (final sdk in ['firebase', 'analytics', 'sentry', 'crashlytics', 'amplitude', 'mixpanel', 'adjust', 'appsflyer', 'facebook', 'admob', 'device_info', 'advertising_id']) {
        expect(deps.toLowerCase().contains(sdk), isFalse, reason: sdk);
      }
    });

    test('Info.plist explains microphone and speech use, and declares exempt encryption', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('NSMicrophoneUsageDescription'));
      expect(plist, contains('NSSpeechRecognitionUsageDescription'));
      expect(RegExp(r'<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>').hasMatch(plist), isTrue);
      // The microphone string matches the privacy policy: one tap starts the conversation; no hold-to-talk anywhere.
      expect(plist, contains('hands-free voice conversation you start with a tap'));
      expect(plist, contains('No audio is recorded or stored'));
      expect(File('ios/Runner/en.lproj/InfoPlist.strings').readAsStringSync(),
          contains('hands-free voice conversation you start with a tap'));
      expect(File('ios/Runner/es.lproj/InfoPlist.strings').readAsStringSync(),
          contains('conversación de voz manos libres que inicias con un toque'));
      for (final text in [plist, kPrivacyPolicy, kPrivacyPolicyEs, kSupportPage, kSupportPageEs]) {
        expect(RegExp(r'hold the talk button|hold to talk|mantienes presionado|mantén presionado', caseSensitive: false).hasMatch(text), isFalse);
      }
    });
  });

  group('backend stores no conversation content', () {
    final worker = File('backend/worker.js').readAsStringSync();
    final wrangler = File('backend/wrangler.toml').readAsStringSync();

    test('no raw logging, conversation storage or outbound third-party calls', () {
      expect(RegExp(r'console\.(log|info|warn|error|debug)').hasMatch(worker), isFalse);
      final bindings = RegExp(r'env\.([A-Z_][A-Z0-9_]*)').allMatches(worker).map((m) => m[1]).toSet();
      expect(bindings, {'AI', 'ALLOW_AGREE', 'BOUNDED_STAGING_QA', 'CHAT_MODEL', 'STAGING_PROBE_TOKEN'});
      expect(worker, contains('logStagingProviderFailure(env);'), reason: 'only categorical provider outcomes');
      expect(RegExp(r'\bfetch\(\s*["`h]').hasMatch(worker), isFalse, reason: 'no outbound fetch to another service');
      for (final k in ['kv_namespaces', 'd1_databases', 'r2_buckets', 'queues', 'analytics_engine', 'logpush']) {
        expect(wrangler.contains(k), isFalse, reason: k);
      }
      final observations = RegExp(r'^\[.*observability.*\]$', multiLine: true)
          .allMatches(wrangler).map((match) => match[0]);
      expect(observations, ['[env.staging.observability.logs]']);
      expect(wrangler, contains('[env.staging.observability.logs]\nenabled = true\ninvocation_logs = false\npersist = false'));
    });

    test('chat-v7 cost guard: every chat request passes admit() before the model', () {
      final guard = File('backend/cost_guard.js').readAsStringSync();
      expect(worker, contains('chat-v7'));
      expect(guard, contains("GUARD_VERSION = 'chat-v7-cost-guard'"));
      // The guard (fair-use caps, budget, entitlement) runs before Workers AI.
      final handler = worker.indexOf('async function handleChat(');
      final gate = worker.indexOf('await admit(', handler);
      final model = worker.indexOf('runChatStream(env', handler);
      expect(handler, greaterThan(0));
      expect(gate, greaterThan(handler));
      expect(model, greaterThan(gate), reason: 'admit() comes before the model call');
      expect(worker, contains("if (gate.response) return gate.response;"));
      // The StoreKit 2 JWS is verified offline and refusals carry codes.
      expect(guard, contains('checkEntitlement(jws'));
      for (final code in ['SUBSCRIPTION_EXPIRED', 'SUBSCRIPTION_REVOKED', 'SUBSCRIPTION_INVALID', 'SUBSCRIPTION_REQUIRED', 'DAILY_LIMIT', 'MONTHLY_LIMIT']) {
        expect(guard, contains(code), reason: code);
      }
      // A v2 request (coachId or token) without a valid token is refused with
      // 403 SUBSCRIPTION_REQUIRED whatever REQUIRE_SUBSCRIPTION says; that
      // switch only governs the token-less v1 (legacy) requests. Production is
      // fully enforced since 2026-11-23 (owner): v1 off, no anonymous budget.
      expect(worker, contains('requireToken: !legacy'));
      expect(guard, contains('requireToken || cfg.REQUIRE_SUBSCRIPTION'));
      final prod = wrangler.substring(0, wrangler.indexOf('[env.staging]'));
      for (final v in ['REQUIRE_SUBSCRIPTION = "1"', 'LEGACY_CLIENTS = "0"', 'ANON_NEURON_BUDGET = "0"']) {
        expect(prod, contains(v));
      }
      expect(wrangler, contains('v2 chat requests (a coachId or the X-DateWise-Entitlement header) always need'));
      expect(guard, contains("return { response: guardError('SUBSCRIPTION_REQUIRED', cors) };"));
    });
  });

  testWidgets('non-subscriber: voice from Home opens the paywall, never the microphone', (tester) async {
    final speech = _SpyingSpeech();
    final app = await pumpApp(tester, prefs: onboardedPrefs(), entitled: false, speech: speech);
    expect(find.byKey(const ValueKey('paywall')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('paywall-close')));
    await tester.pumpAndSettle();
    expect(app.state.canChat, isFalse);
    await tester.ensureVisible(find.byKey(const ValueKey('home-voice')));
    await tester.tap(find.byKey(const ValueKey('home-voice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('paywall')), findsOneWidget);
    expect(speech.readyCalls, 0, reason: 'no permission prompt, no listening');
    expect(speech.starts, 0);
  });

  testWidgets('paywall shows the StoreKit-localized price as is (e.g. 19,99 €), never \$19.99', (tester) async {
    await pumpApp(tester, prefs: onboardedPrefs(), store: FakeStoreService(price: '19,99 €'));
    expect(find.byKey(const ValueKey('paywall')), findsOneWidget);
    final price = tester.widget<Text>(find.byKey(const ValueKey('paywall-price'))).data;
    expect(price, '19,99 €');
    expect(find.text('Subscribe for 19,99 €/month'), findsOneWidget);
    final d = tester.widget<Text>(find.byKey(const ValueKey('paywall-disclosure'))).data!;
    expect(d, contains('renews automatically every month at 19,99 €'));
    expect(d, isNot(contains(r'$')));
    for (final k in ['paywall-restore', 'paywall-terms', 'paywall-privacy']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
  });

  testWidgets('Spanish paywall shows the StoreKit string verbatim (US\$19.99); no other price renders', (tester) async {
    await pumpApp(tester, prefs: spanishPrefs(), store: FakeStoreService(price: 'US\$19.99'));
    expect(find.byKey(const ValueKey('paywall')), findsOneWidget);
    final price = tester.widget<Text>(find.byKey(const ValueKey('paywall-price'))).data;
    expect(price, 'US\$19.99');
    expect(find.text('Suscribirme por US\$19.99/mes'), findsOneWidget);
    final d = tester.widget<Text>(find.byKey(const ValueKey('paywall-disclosure'))).data!;
    expect(d, startsWith('US\$19.99/mes.'));
    expect(d, contains('cada mes por US\$19.99'));
    // Every price-like string on screen is exactly StoreKit's string.
    final priceLike = RegExp(r'\d+[.,]\d\d(?!\d)');
    for (final w in tester.widgetList<Text>(find.byType(Text))) {
      final t = w.data ?? w.textSpan?.toPlainText() ?? '';
      for (final m in priceLike.allMatches(t)) {
        expect(m.group(0), '19.99', reason: t);
        expect(t.substring(0, m.start), endsWith('US\$'), reason: 'currency comes from StoreKit: $t');
      }
    }
  });

  testWidgets('a StoreKit price different from the fake default is shown instead of it (nothing hard-coded wins)', (tester) async {
    await pumpApp(tester, prefs: onboardedPrefs(), store: FakeStoreService(price: '£18.99'));
    expect(tester.widget<Text>(find.byKey(const ValueKey('paywall-price'))).data, '£18.99');
    expect(find.text('Subscribe for £18.99/month'), findsOneWidget);
    expect(find.textContaining('19.99'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
  });
}
