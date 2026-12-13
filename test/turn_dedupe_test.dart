// chat-v8 turn dedupe (backend/worker.js TURN_ID, cost_guard.js DUPLICATE_REQUEST): every chat request carries a
// `turnId` (8-64 of [A-Za-z0-9_-]) that stays the same for the app's single automatic retry and for a hands-free
// double-send of the same user turn, and is new for each new user turn. A 409 DUPLICATE_REQUEST shows and says
// nothing: the first reply stands.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:datewise_ai/app.dart';
import 'package:datewise_ai/models/chat_message.dart';
import 'package:datewise_ai/models/coach.dart';
import 'package:datewise_ai/models/tier.dart';
import 'package:datewise_ai/models/user_profile.dart';
import 'package:datewise_ai/screens/shell.dart';
import 'package:datewise_ai/services/ai_service.dart';
import 'package:datewise_ai/services/backend_ai_service.dart';
import 'package:datewise_ai/services/coach_usage.dart';
import 'package:datewise_ai/services/storage_service.dart';
import 'package:datewise_ai/services/store_service.dart';
import 'package:datewise_ai/state/app_state.dart';

import 'helpers.dart';

const _sse = 'data: {"response":"Hello there."}\n\ndata: [DONE]\n\n';

/// Answers the reply of each call in order; records the history it was asked with.
class _ScriptedAI implements AIService {
  _ScriptedAI(this.script);
  final List<Stream<String> Function()> script;
  final calls = <List<ChatMessage>>[];

  static Stream<String> Function() ok(String text) => () => Stream.value(text);
  static Stream<String> Function() duplicate() => () => Stream.error(
      const CoachUnavailableException('http', statusCode: 409, code: CoachLimitCode.duplicateRequest, retryAfter: 20));

  @override
  Stream<String> streamReply({
    required List<ChatMessage> history,
    required SubscriptionTier tier,
    UserProfile? profile,
    Coach? coach,
  }) {
    calls.add(List.of(history));
    return script.removeAt(0)();
  }

  @override
  String get providerLabel => 'scripted';
}

ChatMessage _user(String id, String text, {String? turnId}) =>
    ChatMessage(id: id, role: MessageRole.user, text: text, createdAt: DateTime(2026), turnId: turnId);

Future<AppState> _state(AIService ai, {DateTime Function()? clock}) async {
  SharedPreferences.setMockInitialValues(
      {'dw_ai_consent': true, 'dw_ai_consent_version': StorageService.aiConsentVersion});
  final storage = await StorageService.create();
  return AppState(storage: storage, ai: ai, store: FakeStoreService(entitled: true), clock: clock);
}

void main() {
  group('BackendAIService sends turnId', () {
    final service = BackendAIService(endpoint: 'https://example.workers.dev');

    test('the newest user message id, in the server format', () {
      const id = '0f8fad5b-d9cb-469f-a165-70867728950e'; // a uuid v4, as the app makes them
      final payload = service.buildPayload([_user('old-message-1', 'Hi'), _user(id, 'And now?')], SubscriptionTier.magnet, null);
      expect(payload['turnId'], id);
      expect(BackendAIService.turnIdPattern.hasMatch(payload['turnId']! as String), isTrue);
    });

    test('a double-send of the same turn shares the first message\'s turn id', () {
      final payload = service.buildPayload(
          [_user('first-turn-1', 'Yes'), _user('second-copy-2', 'Yes', turnId: 'first-turn-1')], SubscriptionTier.magnet, null);
      expect(payload['turnId'], 'first-turn-1');
    });

    test('a new user turn has a new id; no user message or a malformed id sends none', () {
      final a = service.buildPayload([_user('turn-aaaa-1', 'One')], SubscriptionTier.magnet, null)['turnId'];
      final b = service.buildPayload([_user('turn-aaaa-1', 'One'), _user('turn-bbbb-2', 'Two')], SubscriptionTier.magnet, null)['turnId'];
      expect(a, isNot(b));
      expect(service.buildPayload(const [], SubscriptionTier.magnet, null).containsKey('turnId'), isFalse);
      expect(service.buildPayload([_user('short', 'x')], SubscriptionTier.magnet, null).containsKey('turnId'), isFalse);
      expect(service.buildPayload([_user('has space in it', 'x')], SubscriptionTier.magnet, null).containsKey('turnId'), isFalse);
    });

    test('the single automatic retry after a 502 sends the same turnId', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        return bodies.length == 1 ? http.Response('{"error":"bad gateway"}', 502) : http.Response(_sse, 200);
      });
      final ai = BackendAIService(endpoint: 'https://example.workers.dev', clientFactory: () => client, retryDelay: Duration.zero);
      final reply = await ai.streamReply(history: [_user('turn-retry-1', 'Hi')], tier: SubscriptionTier.magnet).join();
      expect(reply, 'Hello there.');
      expect(bodies, hasLength(2));
      expect(bodies[0]['turnId'], 'turn-retry-1');
      expect(bodies[1]['turnId'], bodies[0]['turnId']);
    });

    test('409 DUPLICATE_REQUEST is not retried and carries its code', () async {
      var requests = 0;
      final client = MockClient((req) async {
        requests++;
        return http.Response('{"error":"duplicate","code":"DUPLICATE_REQUEST"}', 409, headers: {'retry-after': '20'});
      });
      final ai = BackendAIService(endpoint: 'https://example.workers.dev', clientFactory: () => client, retryDelay: Duration.zero);
      await expectLater(
        ai.streamReply(history: [_user('turn-dup-01', 'Hi')], tier: SubscriptionTier.magnet).join(),
        throwsA(isA<CoachUnavailableException>()
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.code, 'code', CoachLimitCode.duplicateRequest)),
      );
      expect(requests, 1);
    });
  });

  group('AppState', () {
    test('each new user turn gets a new turn id; the same words within moments reuse it', () async {
      var now = DateTime(2026, 12, 13, 10);
      final ai = _ScriptedAI([_ScriptedAI.ok('First reply.'), _ScriptedAI.ok('Second.'), _ScriptedAI.ok('Third.')]);
      final state = await _state(ai, clock: () => now);
      await state.sendMessage('Yes');
      now = now.add(const Duration(seconds: 3));
      await state.sendMessage('Yes'); // a hands-free double-send of the same turn
      now = now.add(const Duration(minutes: 1));
      await state.sendMessage('Yes'); // later: a new turn, even with the same words
      final turns = [for (final call in ai.calls) BackendAIService.turnIdFor(call)];
      expect(turns[0], isNotNull);
      expect(turns[1], turns[0], reason: 'double-send: same turn');
      expect(turns[2], isNot(turns[0]), reason: 'a new turn');
    });

    test('a retry of a failed reply keeps the turn id', () async {
      final ai = _ScriptedAI([
        () => Stream.error(const CoachUnavailableException('timeout')),
        _ScriptedAI.ok('Here it is.'),
      ]);
      final state = await _state(ai);
      await state.sendMessage('Help me with an opener');
      expect(state.canRetry, isTrue);
      await state.retryLastReply();
      expect(BackendAIService.turnIdFor(ai.calls[1]), BackendAIService.turnIdFor(ai.calls[0]));
    });

    test('409 DUPLICATE_REQUEST: nothing shown, the first reply stands, the copy is dropped', () async {
      var now = DateTime(2026, 12, 13, 10);
      final ai = _ScriptedAI([_ScriptedAI.ok('First reply.'), _ScriptedAI.duplicate()]);
      final state = await _state(ai, clock: () => now);
      await state.sendMessage('Okay thanks');
      now = now.add(const Duration(seconds: 2));
      await state.sendMessage('Okay thanks');
      final messages = state.activeThread!.messages.where((m) => m.id != 'greeting').toList();
      final real = messages.where((m) => m.isUser || m.text == 'First reply.').toList();
      expect(real.map((m) => m.text), ['Okay thanks', 'First reply.']);
      expect(messages.last.text, 'First reply.');
      expect(messages.where((m) => m.status != MessageStatus.ok), isEmpty, reason: 'no failed reply, no notice');
      expect(state.duplicateTurnsDropped.value, 1);
      expect(state.isResponding, isFalse);
      expect(state.canRetry, isFalse);
    });
  });

  testWidgets('409 DUPLICATE_REQUEST shows no notice, no "Try again" and keeps the first reply on screen', (tester) async {
    setSurface(tester, const Size(390, 844), 1);
    SharedPreferences.setMockInitialValues(onboardedPrefs());
    final storage = await StorageService.create();
    final store = FakeStoreService(entitled: true);
    final ai = _ScriptedAI([_ScriptedAI.ok('First reply.'), _ScriptedAI.duplicate()]);
    final app = TestApp(AppState(storage: storage, ai: ai, store: store), store, storage);
    await tester.pumpWidget(wrap(app, const DateWiseApp(initialTab: AppTab.chat)));
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      await tester.enterText(find.byKey(const ValueKey('composer')), 'Sounds good');
      await tester.tap(find.byKey(const ValueKey('send')));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('reply-failed-notice')), findsNothing);
    expect(find.byKey(const ValueKey('retry')), findsNothing);
    expect(find.textContaining('First reply.'), findsOneWidget);
    expect(find.text('Sounds good'), findsOneWidget, reason: 'the double-sent copy is dropped');
  });
}
