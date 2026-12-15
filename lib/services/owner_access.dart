import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_config.dart';

/// Owner-only premium access (docs/OWNER_ACCESS.md). The owner enters a code in the hidden Store status sheet;
/// the coach Worker returns a signed 30-day token bound to a random device id. The token is sent as
/// `X-DateWise-Owner`; the Worker treats it as a premium entitlement with the normal limits. It is not a
/// purchase and changes nothing for customers. The token is never logged or shown.
class OwnerAccess extends ChangeNotifier {
  OwnerAccess._();
  static final OwnerAccess instance = OwnerAccess._();

  /// Compiled in only for internal TestFlight builds (`--dart-define=DW_OWNER_ACCESS=true`). Public builds leave
  /// it false: the feature is inert and its button is not shown (Apple 3.1.1 / 2.3.1; docs/OWNER_ACCESS.md).
  static const bool enabled = bool.fromEnvironment('DW_OWNER_ACCESS');

  static const _kToken = 'owner_token_v1';
  static const _kDevice = 'owner_device_v1';
  static const _renewBefore = Duration(days: 10);

  /// Keychain (iOS) / Keystore (Android) storage. Tests replace it with [useStore].
  static OwnerStore _store = KeychainOwnerStore();

  /// Test seam: swap the storage backend.
  @visibleForTesting
  static void useStore(OwnerStore s) => _store = s;

  // Serialize Keychain operations only. Deletion invalidates outstanding
  // requests immediately, without waiting for a network timeout.
  int _epoch = 0;
  Future<void>? _pending;
  static const _erasePending = 'owner_erase_pending';

  Future<T> _serial<T>(Future<T> Function() operation) {
    // Do not retain a completed future across sessions or async zones.
    final task = (_pending ?? Future<void>.value()).then((_) => operation());
    late final Future<void> tail;
    void release() {
      if (identical(_pending, tail)) _pending = null;
    }
    tail = task.then<void>((_) => release(), onError: (Object _) => release());
    _pending = tail;
    return task;
  }

  String? _token;
  DateTime? _expires;

  /// The token to send, or null (none, or expired on this device, or the feature is compiled out).
  static String? get token => instance.active ? instance._token : null;

  bool get active => enabled && _token != null && _expires != null && _expires!.isAfter(DateTime.now());

  /// Reads a saved token at launch and renews it when it is close to the end. Also moves a token saved by an
  /// earlier build (SharedPreferences) into the Keychain.
  Future<void> load({String? baseUrl, http.Client? client}) async {
    if (!enabled) {
      await eraseDeviceAccess();
      return;
    }
    final epoch = _epoch;
    try {
      final saved = await _serial(() async {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(_erasePending) == true) {
          await _purge();
          return null;
        }
        await _migrate();
        return _store.read(_kToken);
      });
      if (epoch != _epoch) return;
      _token = saved;
      _expires = _parseExpiry(saved);
      if (!active) _token = null;
      notifyListeners();
      if (active && _expires!.difference(DateTime.now()) < _renewBefore) {
        await _call('/owner/renew', {'token': _token}, epoch, baseUrl: baseUrl, client: client);
      }
    } catch (_) {
      /* owner access is optional; never block launch */
    }
  }

  /// Redeems [code]. Returns true when the Worker accepted it.
  Future<bool> redeem(String code, {String? baseUrl, http.Client? client}) async {
    if (!enabled) return false;
    try {
      final epoch = _epoch;
      final dev = await _serial(() async {
        if ((await SharedPreferences.getInstance()).getBool(_erasePending) == true) {
          await _purge();
        }
        var id = await _store.read(_kDevice);
        if (id == null) {
          final r = Random.secure();
          id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
          await _store.write(_kDevice, id);
        }
        return id;
      });
      if (epoch != _epoch) return false;
      return await _call('/owner/redeem', {'code': code.trim(), 'deviceId': dev}, epoch,
          baseUrl: baseUrl, client: client);
    } catch (_) {
      return false;
    }
  }

  /// Signing out preserves the device ID for the owner's usage limits.
  Future<void> clear() => _reset(() => _store.delete(_kToken));

  /// Full device deletion also removes legacy preferences and the device ID.
  Future<void> eraseDeviceAccess() => _reset(_purge);

  Future<void> _purge() async {
    final prefs = await SharedPreferences.getInstance();
    // Retry at launch if protected storage was temporarily unavailable.
    await prefs.setBool(_erasePending, true);
    await Future.wait([
      for (final key in [_kToken, _kDevice]) ...[
        prefs.remove(key).then<void>((removed) {
          if (!removed) throw StateError('Owner preferences unavailable');
        }),
        _store.delete(key),
      ],
    ]);
    await prefs.remove(_erasePending);
  }

  Future<void> _reset(Future<void> Function() erase) async {
    _epoch++;
    _token = null;
    _expires = null;
    try {
      await _serial(erase);
    } catch (_) {}
    notifyListeners();
  }

  /// One-time move of the earlier SharedPreferences copy into the Keychain, then the old copy is removed.
  Future<void> _migrate() async {
    final p = await SharedPreferences.getInstance();
    final old = p.getString(_kToken);
    if (old != null) {
      // Never overwrite a newer token already in the Keychain; the old copy is only removed.
      if (await _store.read(_kToken) == null) await _store.write(_kToken, old);
      await p.remove(_kToken);
    }
    final oldDev = p.getString(_kDevice);
    if (oldDev != null) {
      if (await _store.read(_kDevice) == null) await _store.write(_kDevice, oldDev);
      await p.remove(_kDevice);
    }
  }

  Future<bool> _call(String path, Map<String, Object?> body, int epoch, {String? baseUrl, http.Client? client}) async {
    final base = Uri.parse(baseUrl ?? AIConfig.coachBackendUrl.trim());
    if (base.scheme != 'https') return false;
    final c = client ?? http.Client();
    try {
      final res = await c
          .post(base.replace(path: path, query: ''), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return false;
      final t = (jsonDecode(res.body) as Map)['token'];
      if (t is! String || _parseExpiry(t) == null) return false;
      if (epoch != _epoch) return false;
      await _serial(() => _store.write(_kToken, t));
      if (epoch != _epoch) return false;
      _token = t;
      _expires = _parseExpiry(t);
      notifyListeners();
      return true;
    } finally {
      if (client == null) c.close();
    }
  }

  /// Token format `o1.<device>.<expSeconds>.<sig>`; the Worker is the one that verifies it.
  static DateTime? _parseExpiry(String? t) {
    final parts = t?.split('.');
    final s = parts != null && parts.length == 4 && parts[0] == 'o1' ? int.tryParse(parts[2]) : null;
    return s == null ? null : DateTime.fromMillisecondsSinceEpoch(s * 1000);
  }
}

/// Storage seam: the Keychain in the app, memory in tests.
abstract class OwnerStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class KeychainOwnerStore implements OwnerStore {
  // Readable only after the first unlock on this device; never synced to iCloud Keychain.
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}
