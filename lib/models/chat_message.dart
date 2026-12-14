enum MessageRole { user, coach }

/// How a coach reply ended. A reply that [failed] (the coach could not be
/// reached), was [stopped] (the user stopped it or left the chat mid-reply)
/// or was [interrupted] (the app closed or restarted mid-reply) is shown with
/// a "Try again" button and is never sent back to the model as history.
enum MessageStatus { ok, failed, stopped, interrupted }

/// Why a reply [MessageStatus.failed], when the app can tell. It picks the
/// notice shown under the reply; null shows the generic one.
enum ReplyFailure {
  /// HTTP 429: too many requests right now.
  busy,

  /// No connection (network error or timeout).
  offline,

  /// The coach backend is down (HTTP 5xx).
  server,
}

/// A single message within a coaching thread.
class ChatMessage {
  ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    this.hadPhoto = false,
    this.isStreaming = false,
    this.status = MessageStatus.ok,
    this.failedStatus,
    this.failedCode,
    this.failedRetryAt,
    this.failure,
    this.turnId,
    this.spoken = false,
    this.truncated = false,
  });

  final String id;
  final MessageRole role;
  String text;
  final DateTime createdAt;

  /// The message was a photo or a photo critique saved by v1.
  final bool hadPhoto;

  // Round-trip existing photo data locally. Coach requests build their own
  // text-only history and never serialize these fields.
  final Map<String, dynamic> _legacyPhoto = {};

  /// True while the coach reply is still streaming in.
  bool isStreaming;

  /// See [MessageStatus]. Persisted, so a failed reply can be retried after a
  /// restart.
  MessageStatus status;

  /// The HTTP status of a failed reply, when there was one. Persisted.
  int? failedStatus;

  /// The coach backend's refusal code (chat-v7, e.g. `DAILY_LIMIT`; see
  /// `CoachLimitCode`) of a failed reply, when it gave one. Persisted like
  /// [failedStatus]; it picks the localized limit notice.
  String? failedCode;

  /// When the backend said the refusal ends (from `Retry-After`), for a
  /// precise notice such as "back at 4:00 PM". Persisted like [failedCode].
  DateTime? failedRetryAt;

  /// See [ReplyFailure]. Persisted.
  ReplyFailure? failure;

  /// A user message only: the turn this message belongs to, when it repeats an earlier user message of the same turn
  /// (a hands-free double-send). Null means the message is its own turn ([requestTurnId] is then its [id]). Not
  /// persisted: the server forgets a turn after a short window anyway.
  final String? turnId;

  /// The `turnId` sent with a request answering this user message: the same for the app's retry of that request and
  /// for a double-send of the same turn, new for each new user turn.
  String get requestTurnId => turnId ?? id;

  /// A user message only: it was said aloud in a voice conversation, so the coach is asked for a spoken-length reply.
  /// Not persisted (only the newest turn's request needs it).
  final bool spoken;

  /// The reply ran into the backend's output cap and stops mid-thought: the chat offers "Continue".
  bool truncated;

  bool get isUser => role == MessageRole.user;

  /// A complete coach reply or a user message (what the model may see).
  bool get isComplete => !isStreaming && status == MessageStatus.ok;

  /// A v1 photo message with no text left to show.
  bool get isPhotoOnly => hadPhoto && text.trim().isEmpty;

  /// A reply saved while it was still streaming (the app was closed or
  /// crashed mid-reply) is stored, and reloads, as
  /// [MessageStatus.interrupted]: it is shown as interrupted with "Try
  /// again" and never sent as history.
  Map<String, dynamic> toJson() {
    final saved = isStreaming && status == MessageStatus.ok ? MessageStatus.interrupted : status;
    return {
      ..._legacyPhoto,
      'id': id,
      'role': role.name,
      'text': text,
      'createdAt': createdAt.toIso8601String(),
      if (hadPhoto) 'hadPhoto': true,
      if (truncated) 'truncated': true,
      if (saved != MessageStatus.ok) 'status': saved.name,
      if (saved == MessageStatus.failed && failedStatus != null) 'failedStatus': failedStatus,
      if (saved == MessageStatus.failed && failedCode != null) 'failedCode': failedCode,
      if (saved == MessageStatus.failed && failedRetryAt != null) 'failedRetryAt': failedRetryAt!.toUtc().toIso8601String(),
      if (saved == MessageStatus.failed && failure != null) 'failure': failure!.name,
    };
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String,
        role: MessageRole.values.firstWhere(
          (r) => r.name == json['role'],
          orElse: () => MessageRole.coach,
        ),
        text: json['text'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime(2026),
        truncated: json['truncated'] == true,
        hadPhoto: json['hadPhoto'] == true ||
            json['imageBase64'] != null ||
            (json['imageBase64s'] is List && (json['imageBase64s'] as List).isNotEmpty) ||
            json['analysis'] != null ||
            json['batchAnalysis'] != null,
        status: json['isStreaming'] == true
            ? MessageStatus.interrupted
            : MessageStatus.values.firstWhere(
                (s) => s.name == json['status'],
                orElse: () => MessageStatus.ok,
              ),
        failedStatus: json['failedStatus'] is int ? json['failedStatus'] as int : null,
        failedCode: _codeFrom(json['failedCode']),
        failedRetryAt: json['failedRetryAt'] is String ? DateTime.tryParse(json['failedRetryAt'] as String) : null,
        failure: ReplyFailure.values.where((f) => f.name == json['failure']).firstOrNull,
      ).._legacyPhoto.addEntries(
          json.entries.where((entry) => _legacyPhotoKeys.contains(entry.key)),
        );

  static const _legacyPhotoKeys = {
    'imageBase64',
    'imageBase64s',
    'analysis',
    'batchAnalysis',
  };

  /// Only an upper-case code (as the backend sends) is kept from storage.
  static String? _codeFrom(Object? v) =>
      v is String && RegExp(r'^[A-Z][A-Z0-9_]{0,39}$').hasMatch(v) ? v : null;
}
