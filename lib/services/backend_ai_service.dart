import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;

import '../models/chat_message.dart';
import '../models/coach.dart';
import '../models/reply_options.dart';
import '../models/tier.dart';
import '../models/user_profile.dart';
import 'owner_access.dart';
import 'ai_service.dart';
import 'coach_usage.dart';
import 'persona.dart';

/// Thrown when the coach backend cannot produce a reply: network error,
/// timeout, a non-200 response or an empty stream. The chat shows a friendly,
/// localized notice with "Try again"; the user's message is kept.
class CoachUnavailableException implements Exception {
  const CoachUnavailableException(this.reason,
      {this.statusCode, this.code, this.retryAfter, this.entitlementRefreshed = false});
  final String reason;
  final int? statusCode;

  /// True when [BackendAIService] already re-read the StoreKit entitlement
  /// for this reply (refresh-once, see [CoachLimitCode.refreshable]), so the
  /// app does not read it a second time (code review m4).
  final bool entitlementRefreshed;

  CoachUnavailableException _refreshed() => CoachUnavailableException(reason,
      statusCode: statusCode, code: code, retryAfter: retryAfter, entitlementRefreshed: true);

  /// The backend's refusal code (chat-v7), e.g. `DAILY_LIMIT`; see [CoachLimitCode].
  final String? code;

  /// Seconds until a retry can succeed, from `Retry-After`, when given.
  final int? retryAfter;
  @override
  String toString() => 'CoachUnavailableException($reason${statusCode == null ? '' : ', HTTP $statusCode'})';
}

/// Talks to the secure DateWise coach backend (a Cloudflare Worker,
/// `backend/worker.js`). The app holds no API keys: it only knows the
/// Worker's public HTTPS URL, and the model runs server-side.
///
/// Chat request: `POST {messages:[{role,content}...], coachId, profile,
/// tier}`, with the StoreKit 2 entitlement JWS in `X-DateWise-Entitlement`
/// when there is one. chat-v6 reads only `messages` (system prompt first);
/// chat-v7 also checks the entitlement, enforces fair-use caps and refuses
/// with `{"error": …, "code": …}` (see [CoachLimitCode]).
///
/// Reply: Server-Sent Events, `data: {"response":"…"}` lines ending with
/// `data: [DONE]` (Workers AI format; OpenAI-style `choices[0].delta.content`
/// is accepted too).
class BackendAIService implements AIService {
  BackendAIService({
    required this.endpoint,
    http.Client Function()? clientFactory,
    this.connectTimeout = const Duration(seconds: 30),
    this.idleTimeout = const Duration(seconds: 30),
    this.retryDelay = const Duration(seconds: 1),
  }) : _clientFactory = clientFactory ?? http.Client.new {
    final uri = Uri.parse(endpoint);
    if (uri.scheme != 'https') {
      throw ArgumentError.value(endpoint, 'endpoint', 'The coach backend must use HTTPS');
    }
  }

  final String endpoint;
  final http.Client Function() _clientFactory;

  Map<String, String> _coachHeaders(String accept) => {
    'Content-Type': 'application/json',
    'Accept': accept,
    if (EntitlementToken.current case final token?) 'X-DateWise-Entitlement': token,
    if (EntitlementToken.playToken case final play?) 'X-DateWise-Play': play,
    if (OwnerAccess.token case final token?) 'X-DateWise-Owner': token,
  };

  Future<Map<String, dynamic>> reviewPhoto(List<int> image, {required bool spanish}) async {
    final client = _clientFactory();
    try {
      final request = http.Request('POST', Uri.parse(endpoint).resolve('/photo'))
        ..followRedirects = false
        ..headers.addAll(_coachHeaders('application/json'))
        ..body = jsonEncode({'imageBase64': base64Encode(image), 'language': spanish ? 'es' : 'en'});
      final response = await client.send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        throw CoachUnavailableException('photo review', statusCode: response.statusCode);
      }
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  /// Time allowed until the response headers arrive.
  final Duration connectTimeout;

  /// Longest silence allowed between two chunks of the stream.
  final Duration idleTimeout;

  /// Wait before the single automatic retry (see [streamReply]).
  final Duration retryDelay;

  /// The newest complete turns sent as history. The Worker keeps the same
  /// number (MAX_CHAT_MESSAGES), so older turns would only cost upload bytes.
  static const int maxHistoryTurns = 24;

  /// Longest text sent per turn, as the Worker trims it (`coach_prompts.js`,
  /// 6,000 characters). The composer has the same limit.
  static const int maxMessageChars = 6000;

  /// Most bytes an older turn (every turn but the newest) takes in the
  /// request body, counted as UTF-8 after JSON escaping. Characters cap a
  /// turn at 6,000, but 6,000 CJK characters are 18 KB and 24 of them nearly
  /// reach the Worker's 256 KB body cap (`MAX_CHAT_BODY_BYTES`). With 23
  /// older turns at this cap plus the newest turn in full (at worst 6,000
  /// characters × 6 escaped bytes = 36 KB) and the ~5 KB system prompt, the
  /// body stays under about 230 KB whatever the text (re-test m3).
  static const int maxHistoryTurnBytes = 8000;

  /// At most this many HTTP requests per reply, whatever the reason for the
  /// second one: the transient-failure retry in [streamReply] and the
  /// refresh-once retry after a `SUBSCRIPTION_*` refusal share this budget,
  /// so they never stack.
  static const int maxRequestsPerReply = 2;

  /// Statuses worth one automatic retry: the Worker or Workers AI is briefly
  /// unavailable.
  static const Set<int> retryableStatuses = {502, 503, 504};

  @override
  String get providerLabel => 'DateWise coach · secure backend';

  /// Streams the coach's reply token by token. Errors surface as
  /// [CoachUnavailableException] (never as fake coaching text). Canceling
  /// the subscription closes the HTTP client at once, which aborts the
  /// request wherever it is (connecting, waiting for headers or streaming),
  /// so `cancel()` never waits for a timeout.
  @override
  Stream<String> streamReply({
    required List<ChatMessage> history,
    required SubscriptionTier tier,
    UserProfile? profile,
    Coach? coach,
  }) {
    final payload = jsonEncode(buildPayload(history, tier, profile, coach));
    late final StreamController<String> out;
    http.Client? client;
    var canceled = false;

    /// One request. Returns normally when the reply is complete; throws
    /// [CoachUnavailableException]. Sets [emitted] once a token went out.
    var emitted = false;

    /// HTTP requests made for this reply so far (see [maxRequestsPerReply]).
    var sends = 0;
    Future<void> attempt() async {
      final c = client = _clientFactory();
      try {
        Future<http.StreamedResponse> send() async {
          sends++;
          final req = http.Request('POST', Uri.parse(endpoint))
            ..headers.addAll(_coachHeaders('text/event-stream'))
            ..body = payload;
          try {
            return await c.send(req).timeout(connectTimeout);
          } on TimeoutException {
            throw const CoachUnavailableException('timeout');
          } catch (e) {
            throw CoachUnavailableException('network: $e');
          }
        }

        Future<CoachUnavailableException> refusal(http.StreamedResponse res) async {
          // Read (a bounded amount of) the error body so the connection is freed.
          final body = await res.stream
              .bytesToString()
              .timeout(const Duration(seconds: 5), onTimeout: () => '');
          return CoachUnavailableException('http',
              statusCode: res.statusCode,
              code: errorCodeFrom(body),
              retryAfter: int.tryParse(res.headers['retry-after'] ?? ''));
        }

        var res = await send();
        if (canceled) return;
        if (res.statusCode != 200) {
          final error = await refusal(res);
          final refresh = EntitlementToken.refresher;
          // An expired or invalid token may only be stale (a renewal not yet
          // read): re-read the entitlement once and retry once, if this reply
          // still has a request left (see [maxRequestsPerReply]).
          if (!CoachLimitCode.refreshable.contains(error.code) || refresh == null || sends >= maxRequestsPerReply) {
            throw error;
          }
          try {
            await refresh().timeout(const Duration(seconds: 10));
          } catch (_) {
            throw error._refreshed();
          }
          if (canceled) return;
          res = await send();
          if (canceled) return;
          if (res.statusCode != 200) throw (await refusal(res))._refreshed();
        }
        CoachUsage.state.value = CoachUsageState.fromHeaders(res.headers);

        try {
          await for (final token in parseSse(res.stream.timeout(idleTimeout))) {
            if (canceled) return;
            emitted = true;
            out.add(token);
          }
        } on CoachUnavailableException {
          rethrow;
        } on TimeoutException {
          throw const CoachUnavailableException('timeout');
        } catch (e) {
          throw CoachUnavailableException('stream: $e');
        }
        if (!emitted) throw const CoachUnavailableException('empty');
      } finally {
        c.close();
      }
    }

    Future<void> run() async {
      try {
        try {
          await attempt();
        } on CoachUnavailableException catch (e) {
          // One automatic retry for a transient failure, and only before the
          // first token: a reply that has started is never sent twice.
          // A coded refusal (chat-v7 guard, e.g. a 503 SERVICE_BUDGET_EXHAUSTED)
          // is deliberate, not an outage, so it is not retried here.
          final transient =
              e.reason.startsWith('network') || (e.code == null && retryableStatuses.contains(e.statusCode));
          if (canceled || emitted || !transient || sends >= maxRequestsPerReply) rethrow;
          await Future<void>.delayed(retryDelay);
          if (canceled) return;
          await attempt();
        }
      } catch (e) {
        if (!canceled) out.addError(e);
      } finally {
        if (!canceled) await out.close();
      }
    }

    out = StreamController<String>(
      onListen: run,
      onCancel: () {
        // Synchronous: aborts the in-flight request and returns immediately.
        canceled = true;
        client?.close();
      },
    );
    return out.stream;
  }

  /// Parses a Server-Sent Events byte stream into reply tokens. Handles
  /// `\n`, `\r\n` and `\r` line endings, events and UTF-8 characters split
  /// across chunks, `data:` with or without a space, comments/keep-alives,
  /// a final line without a newline, and stops at `data: [DONE]`. An
  /// in-stream `{"error": …}` event throws [CoachUnavailableException], and
  /// so does a stream that ends without `[DONE]` (the reply was cut off).
  static Stream<String> parseSse(Stream<List<int>> bytes) async* {
    final lines = bytes.transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue; // comments, event:, id:, blanks
      var data = line.substring(5);
      if (data.startsWith(' ')) data = data.substring(1);
      data = data.trim();
      if (data.isEmpty) continue;
      if (data == '[DONE]') return;
      final token = tokenFrom(data);
      if (token != null && token.isNotEmpty) yield token;
    }
    // Reached only when [DONE] never arrived: a proxy, a Worker crash or a
    // cut stream that still closed cleanly. Never save it as complete.
    throw const CoachUnavailableException('truncated');
  }

  /// The `code` of a chat-v7 refusal body (`{"error": …, "code": "DAILY_LIMIT"}`), or null.
  @visibleForTesting
  static String? errorCodeFrom(String body) {
    if (body.length > 4096) return null;
    try {
      final obj = jsonDecode(body);
      if (obj is Map && obj['code'] is String) return obj['code'] as String;
    } catch (_) {}
    return null;
  }

  /// What [parseSse] yields when the Worker says the reply ran into the output cap (never shown as text).
  static const String truncatedMark = '\u0001truncated';

  /// The text in one SSE `data:` payload, or null for keep-alives and
  /// non-JSON lines.
  @visibleForTesting
  static String? tokenFrom(String data) {
    Object? obj;
    try {
      obj = jsonDecode(data);
    } catch (_) {
      return null;
    }
    if (obj is! Map) return null;
    if (obj['truncated'] == true) return truncatedMark;
    if (obj['error'] != null) throw CoachUnavailableException('stream error: ${obj['error']}');
    final r = obj['response'];
    if (r is String) return r;
    final choices = obj['choices'];
    if (choices is List && choices.isNotEmpty && choices.first is Map) {
      final delta = (choices.first as Map)['delta'];
      if (delta is Map && delta['content'] is String) return delta['content'] as String;
    }
    return null;
  }

  /// The chat request body. `coachId` and the structured `profile` let a
  /// later Worker build the coach's system prompt itself (it then ignores
  /// ours); the system message stays so an older Worker keeps working.
  @visibleForTesting
  Map<String, Object> buildPayload(
    List<ChatMessage> history,
    SubscriptionTier tier,
    UserProfile? profile, [
    Coach? coach,
  ]) =>
      {
        'tier': tier.name,
        'coachId': (coach ?? Coaches.fallback).id,
        if (profile != null) 'profile': profile.toJson(),
        if (turnIdFor(history) case final turnId?) 'turnId': turnId,
        'messages': buildMessages(history, tier, profile, coach),
      };

  /// The server's turn-id format (backend/worker.js TURN_ID).
  static final RegExp turnIdPattern = RegExp(r'^[A-Za-z0-9_-]{8,64}$');

  /// The `turnId` of a chat request: the newest user message's [ChatMessage.requestTurnId]. The payload is built once
  /// per reply, so the single automatic retry (502/503/504, network) sends the same id; a double-send of the same turn
  /// shares it too, and each new user message brings a new one. The server then serves and charges a turn once
  /// (409 DUPLICATE_REQUEST for a repeat). Null when there is no user message or the id has another format.
  @visibleForTesting
  static String? turnIdFor(List<ChatMessage> history) {
    final user = history.where((m) => m.isUser).lastOrNull;
    final id = user?.requestTurnId;
    return id != null && turnIdPattern.hasMatch(id) ? id : null;
  }

  /// Builds the OpenAI-style message list for the worker: a system prompt
  /// (DateWise persona + the user's profile) followed by the newest
  /// [maxHistoryTurns] complete turns of the conversation.
  @visibleForTesting
  List<Map<String, String>> buildMessages(
    List<ChatMessage> history,
    SubscriptionTier tier,
    UserProfile? profile, [
    Coach? coach,
  ]) {
    final messages = <Map<String, String>>[
      {
        'role': 'system',
        'content': CoachPersona.systemPrompt(tier, profile: profile, coach: coach),
      },
    ];
    final turns = <Map<String, String>>[];
    for (final m in history) {
      if (!m.isComplete) continue; // failed / stopped / streaming replies
      var text = m.text.trim();
      if (text.isEmpty) {
        // A photo turn saved by v1 (the photo itself is no longer kept):
        // a placeholder keeps the turns in order for the model.
        if (!m.hadPhoto) continue;
        text = m.isUser ? '[shared a photo for review]' : '[gave a photo critique]';
      }
      // The Worker keeps at most [maxMessageChars] per turn; capping here too
      // keeps one very long paste from making every later request too large
      // (code review m3).
      if (text.length > maxMessageChars) {
        // Never split an emoji's surrogate pair.
        var end = maxMessageChars;
        if (_isHighSurrogate(text.codeUnitAt(end - 1))) end--;
        text = text.substring(0, end);
      }
      turns.add({'role': m.isUser ? 'user' : 'assistant', 'content': text});
    }
    // Notes for the newest user turn (the app's, never the user's words; the model is told not to mention them).
    final note = turnNote(history);
    if (note != null && turns.isNotEmpty && turns.last['role'] == 'user') {
      turns.last['content'] = '${turns.last['content']}\n\n$note';
    }
    final recent = turns.skip(math.max(0, turns.length - maxHistoryTurns)).toList();
    // Older turns are also capped in bytes, so long CJK or emoji text cannot
    // push the body past the Worker's cap; the newest turn is sent in full.
    for (var i = 0; i < recent.length - 1; i++) {
      recent[i]['content'] = capJsonBytes(recent[i]['content']!, maxHistoryTurnBytes);
    }
    messages.addAll(recent);
    return messages;
  }

  /// How a spoken turn is answered (the app asks for it; the Worker's prompt knows nothing of voice).
  static const String spokenNote =
      '(App note, not from the user, never mention it: this is a spoken conversation, so answer in one to three short plain sentences with no lists or markdown. For a profile, bio or message request still ask the 3 to 5 short questions first in one message; then give the full draft on lines starting with "> ", after one or two short sentences summarizing it. The draft is shown on screen, so only the summary is spoken.)';

  /// Longest tail of a cut-off reply the model is shown.
  static const int cutOffTailChars = 160;

  /// The app note for the newest user turn, or null: after a reply that was cut off (stopped, interrupted or failed
  /// part-way, which the history leaves out) it says what the coach was saying, so the coach can resume or sum up
  /// when asked and otherwise just answers; for a spoken turn it asks for a spoken-length reply.
  @visibleForTesting
  static String? turnNote(List<ChatMessage> history) {
    final user = history.lastIndexWhere((m) => m.isUser);
    if (user < 0) return null;
    final parts = <String>[];
    final before = history.sublist(0, user).where((m) => !m.isUser).lastOrNull;
    final cut = before != null && (before.status != MessageStatus.ok || before.isStreaming);
    if (cut) {
      final said = parseReply(before.text).body.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (said.isNotEmpty) {
        var tail = said.length > cutOffTailChars ? said.substring(said.length - cutOffTailChars) : said;
        if (said.length > cutOffTailChars) tail = '…${tail.substring(tail.indexOf(' ') + 1)}';
        tail = tail.replaceAll('"', "'");
        parts.add(
            '(App note, not from the user, never mention it: your previous reply was cut off before I heard it all. It ended with: "$tail". If I ask you to go on, repeat or sum up, do so in one or two sentences; otherwise just answer my new message.)');
      }
    }
    if (history[user].spoken) parts.add(spokenNote);
    return parts.isEmpty ? null : parts.join('\n');
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;

  /// The bytes [text] takes inside the JSON body (UTF-8, escaped, no quotes).
  static int _jsonBytes(String text) => utf8.encode(jsonEncode(text)).length - 2;

  /// [text] trimmed, on whole code points, to at most [maxBytes] bytes as
  /// sent in the JSON body.
  @visibleForTesting
  static String capJsonBytes(String text, int maxBytes) {
    if (_jsonBytes(text) <= maxBytes) return text;
    final runes = text.runes.toList();
    var lo = 0, hi = runes.length;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_jsonBytes(String.fromCharCodes(runes, 0, mid)) <= maxBytes) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return String.fromCharCodes(runes, 0, lo);
  }
}
