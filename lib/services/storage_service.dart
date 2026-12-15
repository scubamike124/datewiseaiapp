import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chat_thread.dart';
import '../models/tier.dart';
import '../models/coach.dart';
import '../models/user_profile.dart';
import '../models/weekly_plan.dart';
import 'secure_vault.dart';

/// On-device persistence (PRD: all data stays on the device,
/// no cloud). On web, [SharedPreferences] is backed by window.localStorage.
///
/// In the iPhone and Android apps everything personal (conversations,
/// profile, weekly plan, Coach memory and the v1 photo analyses) is stored
/// encrypted: see [SecureVault]. The key is in the Keychain / Keystore,
/// marked for this device only, so a backup or a copy of the app's files
/// cannot be read. Plain values from an earlier version are encrypted and
/// their plain copies removed the first time the app opens. Only settings
/// with no personal content (flags, the chosen coach, days used) stay plain.
class StorageService {
  StorageService(this._prefs);

  final SharedPreferences _prefs;

  /// Null on web (no Keychain there) and when a [StorageService] is built
  /// directly; then the protected values are read and written as before.
  SecureVault? _vault;
  VaultKeyStore? _keys;

  /// True when the Keychain / Keystore could not be reached at launch
  /// (for example before the phone's first unlock). Nothing personal is
  /// read, written in the clear or removed in that state: this session
  /// keeps its data in memory only and the stored data is left untouched.
  bool _locked = false;
  bool get protectedStorageLocked => _locked;

  /// The protected values, opened once at launch.
  final Map<String, String> _open = {};

  /// Slots that are stored encrypted (`dws_<slot>`; formerly `dw_<slot>`).
  static const protectedSlots = ['threads', 'profile', 'plan', 'memory_text', 'analysis_cache', 'batch_cache'];
  static String _plainKey(String slot) => 'dw_$slot';
  static String _sealedKey(String slot) => 'dws_$slot';
  bool get _protecting => _vault != null || _locked;

  String? _read(String slot) => _protecting ? _open[slot] : _prefs.getString(_plainKey(slot));

  Future<void> _write(String slot, String value) async {
    if (!_protecting) {
      await _prefs.setString(_plainKey(slot), value);
      return;
    }
    _open[slot] = value;
    final vault = _vault;
    if (vault != null) await _prefs.setString(_sealedKey(slot), vault.seal(slot, value));
  }

  Future<void> _erase(String slot) async {
    // Deleting always removes what is stored, even when it could not be opened.
    _open.remove(slot);
    await _prefs.remove(_sealedKey(slot));
    await _prefs.remove(_plainKey(slot));
  }

  /// A protected value as the app sees it (tests only).
  @visibleForTesting
  String? protectedValue(String slot) => _read(slot);

  Future<void> _unlock(VaultKeyStore keys) async {
    _keys = keys;
    final sealed = protectedSlots.any((slot) => _prefs.containsKey(_sealedKey(slot)));
    SecureVault? vault;
    try {
      vault = await SecureVault.open(keys, existing: sealed);
    } catch (_) {
      _locked = true;
      return;
    }
    if (vault == null) {
      // Encrypted data without this device's key: it was restored from a
      // backup or copied from another phone. It can never be opened, so it
      // is removed and the app starts clean.
      for (final slot in protectedSlots) {
        await _prefs.remove(_sealedKey(slot));
      }
      try {
        vault = await SecureVault.fresh(keys);
      } catch (_) {
        _locked = true;
        return;
      }
    }
    _vault = vault;
    for (final slot in protectedSlots) {
      final stored = _prefs.getString(_sealedKey(slot));
      if (stored != null) {
        try {
          _open[slot] = vault.unseal(slot, stored);
        } on VaultOpenError {
          // Changed or swapped on disk: refused, and removed.
          await _prefs.remove(_sealedKey(slot));
        }
      }
      // A plain value left by an earlier version: encrypt it, then remove
      // the plain copy. When both exist the encrypted one is the newer.
      final plain = _prefs.getString(_plainKey(slot));
      if (plain != null) {
        if (!_open.containsKey(slot)) {
          _open[slot] = plain;
          await _prefs.setString(_sealedKey(slot), vault.seal(slot, plain));
        }
        await _prefs.remove(_plainKey(slot));
      }
    }
  }

  static const _kTier = 'dw_tier';
  static const _kOnboarded = 'dw_onboarded';
  static const _kIntroSeen = 'dw_intro_seen';
  // The v1 app's photo analyses (`analysis_cache`, `batch_cache`) are kept
  // across an upgrade, now encrypted. Explicit deletion still clears them
  // alongside conversations.
  static const _kCoach = 'dw_coach';
  static const _kMemoryOn = 'dw_memory_on';
  static const _kActiveDays = 'dw_active_days';
  static const _kVoiceAvatarCollapsed = 'dw_voice_avatar_collapsed';
  static const _kVoiceTipShown = 'dw_voice_tip_shown';
  static const _kUnderage = 'dw_underage';
  static const _kAiConsent = 'dw_ai_consent';
  static const _kAiConsentVersion = 'dw_ai_consent_version';

  /// Version of the AI data-sharing consent text (`aiConsentBody`). Raise it
  /// whenever that text discloses something new, so everyone who agreed to
  /// an older text is asked again before anything more is sent.
  /// 1: the first text (stored as a plain `dw_ai_consent` flag, no version).
  /// 2: also discloses the country sent for crisis lines (re-test R3).
  static const aiConsentVersion = 2;

  /// [keys] is where the encryption key lives; the device's Keychain /
  /// Keystore unless a test supplies its own.
  static Future<StorageService> create({VaultKeyStore? keys}) async {
    final prefs = await SharedPreferences.getInstance();
    final storage = StorageService(prefs);
    if (!kIsWeb) await storage._unlock(keys ?? const DeviceVaultKeyStore());
    return storage;
  }

  // --- Tier ---------------------------------------------------------------

  SubscriptionTier? loadTier() {
    final id = _prefs.getString(_kTier);
    if (id == null) return null;
    return SubscriptionTier.fromId(id);
  }

  Future<void> saveTier(SubscriptionTier tier) =>
      _prefs.setString(_kTier, tier.name);

  bool get hasOnboarded => _prefs.getBool(_kOnboarded) ?? false;
  Future<void> setOnboarded() => _prefs.setBool(_kOnboarded, true);

  /// Set when the user said they are under 18 (the app then stays closed).
  bool get underage => _prefs.getBool(_kUnderage) ?? false;
  Future<void> setUnderage() => _prefs.setBool(_kUnderage, true);

  /// Set once the user agreed to share their messages with the AI provider
  /// (App Store Guideline 5.1.2(i)). Removed by "Delete my data".
  /// Only consent to the current text ([aiConsentVersion]) counts: an older
  /// agreement (no version stored, or a lower one) asks again.
  bool get aiConsent =>
      (_prefs.getBool(_kAiConsent) ?? false) && (_prefs.getInt(_kAiConsentVersion) ?? 1) >= aiConsentVersion;
  Future<void> setAiConsent() async {
    await _prefs.setInt(_kAiConsentVersion, aiConsentVersion);
    await _prefs.setBool(_kAiConsent, true);
  }

  /// Withdraws only that permission (You › Privacy); all other data stays.
  Future<void> clearAiConsent() async {
    await _prefs.remove(_kAiConsent);
    await _prefs.remove(_kAiConsentVersion);
  }

  // --- Intro slider (first-launch walkthrough) ----------------------------

  bool get hasSeenIntro => _prefs.getBool(_kIntroSeen) ?? false;
  Future<void> setIntroSeen() => _prefs.setBool(_kIntroSeen, true);

  // --- Coach --------------------------------------------------------------

  /// The coach new conversations start with, or null before the user picks
  /// one. Ids from the previous roster migrate (emily→ava, james→ethan,
  /// isabella→sofia, mateo→diego) and are re-saved under the new id.
  String? loadCoachId() {
    final raw = _prefs.getString(_kCoach);
    final id = Coaches.migrateId(raw);
    if (raw != null && id != null && id != raw) {
      _prefs.setString(_kCoach, id);
    }
    return id;
  }

  Future<void> saveCoachId(String id) => _prefs.setString(_kCoach, id);

  // --- Weekly plan --------------------------------------------------------

  WeeklyPlan? loadPlan() {
    final raw = _read('plan');
    if (raw == null || raw.isEmpty) return null;
    try {
      return WeeklyPlan.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> savePlan(WeeklyPlan plan) => _write('plan', jsonEncode(plan.toJson()));

  // --- Coach memory (OFF by default) --------------------------------------

  bool get memoryEnabled => _prefs.getBool(_kMemoryOn) ?? false;
  Future<void> setMemoryEnabled(bool on) => _prefs.setBool(_kMemoryOn, on);

  /// Whether the user hid the avatar in the voice conversation; null when
  /// they never chose (the screen then picks by its size). Removed by
  /// [clearAll] with the other `dw_` keys.
  bool? get voiceAvatarCollapsed => _prefs.getBool(_kVoiceAvatarCollapsed);

  /// The one-time "download a Premium voice" tip was shown.
  bool get voiceTipShown => _prefs.getBool(_kVoiceTipShown) ?? false;
  Future<void> setVoiceTipShown() => _prefs.setBool(_kVoiceTipShown, true);
  Future<void> setVoiceAvatarCollapsed(bool collapsed) => _prefs.setBool(_kVoiceAvatarCollapsed, collapsed);

  String get memoryText => _read('memory_text') ?? '';
  Future<void> saveMemoryText(String text) => _write('memory_text', text);

  // --- Days used (for the streak) -----------------------------------------

  Set<String> loadActiveDays() =>
      (_prefs.getStringList(_kActiveDays) ?? const <String>[]).toSet();

  Future<void> saveActiveDays(Set<String> days) {
    final sorted = days.toList()..sort();
    // Keep the last year only; the streak never needs more.
    final kept = sorted.length > 366 ? sorted.sublist(sorted.length - 366) : sorted;
    return _prefs.setStringList(_kActiveDays, kept);
  }

  // --- Upgrade from v1 (1.0.x) ------------------------------------------

  /// Existing users complete the new onboarding once. The previous profile
  /// and conversations stay on the device through the update.
  void migrateFromV1() {
    if (hasOnboarded && loadProfile() == null) _prefs.setBool(_kOnboarded, false);
  }

  // --- User profile -------------------------------------------------------

  Map<String, dynamic>? _storedProfile() {
    final raw = _read('profile');
    if (raw == null || raw.isEmpty) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  UserProfile? loadProfile() {
    final stored = _storedProfile();
    if (stored == null || !stored.containsKey('goals') || !stored.containsKey('language')) return null;
    try {
      return UserProfile.fromJson(stored);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveProfile(UserProfile profile) {
    final previous = _storedProfile() ?? {};
    return _write('profile', jsonEncode({
      for (final key in legacyProfileKeys)
        if (previous.containsKey(key)) key: previous[key],
      ...profile.toJson(),
    }));
  }

  // --- Threads ------------------------------------------------------------

  List<ChatThread> loadThreads() {
    final raw = _read('threads');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => ChatThread.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveThreads(List<ChatThread> threads) {
    final raw = jsonEncode(threads.map((t) => t.toJson()).toList());
    return _write('threads', raw);
  }

  /// Deletes every conversation (and any v1 photo cache), keeping settings.
  Future<void> clearConversations() async {
    await _erase('threads');
    await _erase('analysis_cache');
    await _erase('batch_cache');
  }

  /// "Delete my data": removes everything DateWise stored on this device
  /// (every `dw_` key: conversations, profile, plan, memory, stats and the
  /// legacy subscription-tier flag). The 18+ block survives, so "Delete my
  /// data" cannot be used to get around it.
  Future<void> clearAll() async {
    final blocked = underage;
    _open.clear();
    for (final key in _prefs.getKeys().toList()) {
      if (key.startsWith('dw_') || key.startsWith('dws_')) await _prefs.remove(key);
    }
    // The key goes too, so anything encrypted under it (in a backup, say)
    // can never be opened again; later data gets a new key.
    final keys = _keys;
    if (keys != null) {
      try {
        _vault = await SecureVault.fresh(keys);
        _locked = false;
      } catch (_) {
        _vault = null;
        _locked = true;
      }
    }
    if (blocked) await setUnderage();
  }
}
