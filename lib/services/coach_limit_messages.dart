import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/chat_message.dart';
import 'coach_usage.dart';

/// The notice under a reply that was not delivered, exactly as the chat shows
/// it (and as the coach says it aloud in a voice conversation): stopped,
/// interrupted, a known backend refusal (see [coachLimitMessage]) or the
/// busy / offline / server / generic notice.
String replyFailureNotice(AppLocalizations l,
        {required MessageStatus status, ReplyFailure? failure, String? code, DateTime? retryAt, DateTime? now}) =>
    switch (status) {
      MessageStatus.stopped => l.chatErrorStopped,
      MessageStatus.interrupted => l.chatErrorInterrupted,
      _ => coachLimitMessage(l, code, retryAt: retryAt, now: now) ??
          switch (failure) {
            ReplyFailure.busy => l.chatErrorBusy,
            ReplyFailure.offline => l.chatErrorOffline,
            ReplyFailure.server => l.chatErrorServer,
            null => l.chatErrorUnavailable,
          },
    };

/// The localized chat notice for a coach backend refusal code (see
/// [CoachLimitCode]), or null when the code is unknown or absent (the chat
/// then shows its generic "try again" notice). [retryAt] is when the backend
/// said the refusal ends (`Retry-After`); a used-up daily allowance then names
/// the local time it refills. [now] is for tests.
String? coachLimitMessage(AppLocalizations l, String? code, {DateTime? retryAt, DateTime? now}) => switch (code) {
      CoachLimitCode.dailyLimit => l.coachLimitDaily,
      CoachLimitCode.monthlyLimit => l.coachLimitMonthly,
      CoachLimitCode.rateLimited || CoachLimitCode.concurrencyLimit => l.coachLimitSlowDown,
      CoachLimitCode.serviceBudgetExhausted => _budgetUsedUp(l, retryAt, now ?? DateTime.now()),
      CoachLimitCode.guardUnavailable => l.coachLimitServiceProblem,
      CoachLimitCode.subscriptionExpired || CoachLimitCode.subscriptionRequired => l.coachLimitSubscriptionInactive,
      CoachLimitCode.subscriptionRevoked => l.coachLimitRevoked,
      CoachLimitCode.subscriptionInvalid => l.coachLimitVerify,
      CoachLimitCode.appUpdateRequired => l.coachLimitUpdateApp,
      CoachLimitCode.payloadTooLarge => l.coachLimitTooLong,
      CoachLimitCode.duplicateRequest => l.coachDuplicateRetry,
      _ => null,
    };

/// The localized soft notice for the `X-DateWise-Usage-Notice` value, or null.
String? coachUsageNotice(AppLocalizations l, String? notice) => switch (notice) {
      'approaching_daily_limit' => l.coachUsageNoticeDaily,
      'approaching_monthly_limit' => l.coachUsageNoticeMonthly,
      _ => null,
    };

/// Only a refill within a day is shown as a clock time (the daily allowance
/// refills at 00:00 UTC); otherwise the notice gives no time.
String _budgetUsedUp(AppLocalizations l, DateTime? retryAt, DateTime now) {
  if (retryAt == null || !retryAt.isAfter(now) || retryAt.difference(now) > const Duration(hours: 24)) {
    return l.coachLimitBudgetUsedUp;
  }
  String time;
  try {
    time = DateFormat.jm(l.localeName).format(retryAt.toLocal());
  } catch (_) {
    time = DateFormat.jm().format(retryAt.toLocal()); // locale data not loaded
  }
  // "a la 1:47" (one o'clock is singular in Spanish), "a las 4:00".
  return l.coachLimitBudgetUsedUpAt(RegExp(r'^1(?!\d)').hasMatch(time.trim()) ? 'one' : 'other', time);
}
