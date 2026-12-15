import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';

/// Where the vault's key lives: the iOS Keychain / Android Keystore in the
/// app, memory in tests.
abstract class VaultKeyStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

/// The device's own protected key storage.
///
/// iOS: a Keychain item readable only after the first unlock and marked
/// "this device only", so it is never part of an iCloud or computer backup
/// and never moves to another phone. Android: a value encrypted with a key
/// held by the Android Keystore (EncryptedSharedPreferences).
class DeviceVaultKeyStore implements VaultKeyStore {
  const DeviceVaultKeyStore();

  static const _name = 'dw_vault_key_v1';
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<String?> read() => _s.read(key: _name);
  @override
  Future<void> write(String value) => _s.write(key: _name, value: value);
  @override
  Future<void> delete() => _s.delete(key: _name);
}

/// Thrown when a stored value cannot be opened with this device's key
/// (changed, damaged, or copied from another phone or a backup).
class VaultOpenError implements Exception {
  const VaultOpenError();
}

/// Encrypts what DateWise keeps on the phone (conversations, profile, plan,
/// Coach memory) with ChaCha20-Poly1305 under a random 256-bit key that
/// only this device's Keychain / Keystore holds.
///
/// A copy of the stored data without that key (a backup, another phone, a
/// file pulled off the device) is unreadable, and a changed or swapped
/// value is refused rather than opened.
class SecureVault {
  SecureVault._(this._key);

  final Uint8List _key;
  static final _random = Random.secure();

  static Uint8List _bytes(int n) => Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

  /// Opens the vault with the device's key. [existing] says whether
  /// encrypted data is already stored: without it a first key is created;
  /// with it a missing key means the data came from somewhere else and
  /// null is returned (the caller discards that data and calls [fresh]).
  /// Throws when the Keychain / Keystore itself cannot be reached.
  static Future<SecureVault?> open(VaultKeyStore store, {required bool existing}) async {
    final saved = await store.read();
    if (saved != null) {
      try {
        final key = base64Decode(saved);
        if (key.length == 32) return SecureVault._(key);
      } catch (_) {/* fall through: an unusable key is treated as missing */}
    }
    if (existing) return null;
    return fresh(store);
  }

  /// Creates and stores a new key, replacing any earlier one. Everything
  /// encrypted under the earlier key becomes permanently unreadable.
  static Future<SecureVault> fresh(VaultKeyStore store) async {
    final key = _bytes(32);
    await store.write(base64Encode(key));
    return SecureVault._(key);
  }

  /// Encrypts [text] for the slot [name]. The result opens only under the
  /// same name, so one stored value cannot be put in another's place.
  String seal(String name, String text) {
    final nonce = _bytes(12);
    final cipher = ChaCha20Poly1305(ChaCha7539Engine(), Poly1305())
      ..init(true, AEADParameters(KeyParameter(_key), 128, nonce, Uint8List.fromList(utf8.encode(name))));
    final plain = Uint8List.fromList(utf8.encode(text));
    final out = Uint8List(cipher.getOutputSize(plain.length));
    final n = cipher.processBytes(plain, 0, plain.length, out, 0);
    final m = cipher.doFinal(out, n);
    return base64Encode(Uint8List.fromList([...nonce, ...out.sublist(0, n + m)]));
  }

  /// Opens a value written by [seal]; throws [VaultOpenError] when it was
  /// changed, belongs to another slot, or was encrypted under another key.
  String unseal(String name, String sealed) {
    try {
      final raw = base64Decode(sealed);
      if (raw.length < 12 + 16) throw const VaultOpenError();
      final cipher = ChaCha20Poly1305(ChaCha7539Engine(), Poly1305())
        ..init(false, AEADParameters(KeyParameter(_key), 128, raw.sublist(0, 12), Uint8List.fromList(utf8.encode(name))));
      final body = raw.sublist(12);
      final out = Uint8List(cipher.getOutputSize(body.length));
      final n = cipher.processBytes(body, 0, body.length, out, 0);
      final m = cipher.doFinal(out, n);
      return utf8.decode(out.sublist(0, n + m));
    } catch (_) {
      throw const VaultOpenError();
    }
  }
}
