// Saved conversations, profile, plan and Coach memory are encrypted on the
// phone with a key only this device's Keychain / Keystore holds. These
// tests are the owner's security requirements for that data.
import 'dart:convert';
import 'dart:io';

import 'package:datewise_ai/services/secure_vault.dart';
import 'package:datewise_ai/services/storage_service.dart';
import 'package:datewise_ai/services/store_service.dart';
import 'package:datewise_ai/services/mock_ai_service.dart';
import 'package:datewise_ai/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// A Keychain / Keystore held in memory; [broken] makes it unreachable.
class _Keys implements VaultKeyStore {
  String? value;
  bool broken = false;
  int writes = 0;
  @override
  Future<String?> read() async => broken ? throw StateError('keychain unavailable') : value;
  @override
  Future<void> write(String v) async {
    if (broken) throw StateError('keychain unavailable');
    writes++;
    value = v;
  }

  @override
  Future<void> delete() async => value = null;
}

const _private = 'My ex Dana left in March and I still think about her';

Future<String> _everythingStored() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getKeys().map((k) => '$k=${prefs.get(k)}').join('\n');
}

Future<(AppState, StorageService)> _app(_Keys keys) async {
  final storage = await StorageService.create(keys: keys);
  return (AppState(storage: storage, ai: MockAIService(), store: FakeStoreService(entitled: true)), storage);
}

void main() {
  test('a conversation, the profile, the plan and Coach memory are never stored readable', () async {
    SharedPreferences.setMockInitialValues({...onboardedPrefs(), 'dw_memory_on': true});
    final keys = _Keys();
    final (state, storage) = await _app(keys);
    await state.sendMessage(_private);
    await state.saveMemory('Dana is my ex');
    await state.togglePlanItem(0);

    final stored = await _everythingStored();
    expect(stored, isNot(contains('Dana')));
    expect(stored, isNot(contains('March')));
    expect(stored, isNot(contains('"goals"')), reason: 'profile');
    expect(stored, isNot(contains('"messages"')), reason: 'conversations');
    final prefs = await SharedPreferences.getInstance();
    for (final slot in ['threads', 'profile', 'plan', 'memory_text']) {
      expect(prefs.getString('dw_$slot'), isNull, reason: 'plain $slot');
      expect(prefs.getString('dws_$slot'), isNotNull, reason: 'encrypted $slot');
    }
    // The key is 256 bits, in the Keychain / Keystore only.
    expect(base64Decode(keys.value!).length, 32);
    expect(stored, isNot(contains(keys.value!)));
    // And the app itself still reads all of it after a restart.
    final again = await StorageService.create(keys: keys);
    expect(jsonEncode(again.loadThreads().map((t) => t.toJson()).toList()), contains('Dana'));
    expect(again.memoryText, 'Dana is my ex');
    expect(again.loadProfile(), isNotNull);
    expect(storage.protectedStorageLocked, isFalse);
  });

  test('data saved by the earlier version is encrypted on first launch and the plain copies removed', () async {
    SharedPreferences.setMockInitialValues({
      ...onboardedPrefs(),
      'dw_memory_text': 'Dana is my ex',
      'dw_threads': '[{"id":"t1","title":"Dana","createdAt":"2026-11-01T10:00:00.000","updatedAt":"2026-11-01T10:00:00.000","coachId":"ava","messages":[]}]',
      'dw_analysis_cache': '[{"key":"photo of Dana"}]',
    });
    final storage = await StorageService.create(keys: _Keys());
    expect(storage.loadThreads().single.title, 'Dana');
    expect(storage.memoryText, 'Dana is my ex');
    expect(storage.protectedValue('analysis_cache'), contains('photo of Dana'));
    expect(await _everythingStored(), isNot(contains('Dana')));
  });

  test('a backup restored on another phone (the data without the key) shows nothing and is removed', () async {
    SharedPreferences.setMockInitialValues({...onboardedPrefs(), 'dw_memory_on': true});
    final (state, _) = await _app(_Keys());
    await state.sendMessage(_private);
    await state.saveMemory('Dana is my ex');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('dws_threads'), isNotNull);

    // Same stored data, a Keychain that never held the key.
    final other = await StorageService.create(keys: _Keys());
    expect(other.loadThreads(), isEmpty);
    expect(other.memoryText, isEmpty);
    expect(other.loadProfile(), isNull);
    for (final slot in StorageService.protectedSlots) {
      expect(prefs.getString('dws_$slot'), isNull, reason: slot);
    }
  });

  test('data encrypted under another key, changed on disk, or moved to another slot is refused', () async {
    SharedPreferences.setMockInitialValues({...onboardedPrefs(), 'dw_memory_on': true});
    final keys = _Keys();
    final (state, _) = await _app(keys);
    await state.sendMessage(_private);
    await state.saveMemory('Dana is my ex');
    final prefs = await SharedPreferences.getInstance();
    final threads = prefs.getString('dws_threads')!;

    // Another key.
    final wrong = _Keys()..value = base64Encode(List.filled(32, 7));
    expect((await StorageService.create(keys: wrong)).loadThreads(), isEmpty);

    // One character changed.
    final i = threads.length ~/ 2;
    await prefs.setString('dws_threads', threads.replaceRange(i, i + 1, threads[i] == 'A' ? 'B' : 'A'));
    await prefs.setString('dws_memory_text', threads); // the conversations put where the memory note goes
    final tampered = await StorageService.create(keys: keys);
    expect(tampered.loadThreads(), isEmpty);
    expect(tampered.memoryText, isEmpty);
  });

  test('each save uses a new nonce: the same text never encrypts to the same bytes', () async {
    final vault = await SecureVault.fresh(_Keys());
    final a = vault.seal('threads', _private);
    final b = vault.seal('threads', _private);
    expect(a, isNot(b));
    expect(vault.unseal('threads', a), _private);
    expect(() => vault.unseal('profile', a), throwsA(isA<VaultOpenError>()));
  });

  test('"Delete all conversations" removes them from the phone; they do not come back', () async {
    SharedPreferences.setMockInitialValues(onboardedPrefs());
    final keys = _Keys();
    final (state, _) = await _app(keys);
    await state.sendMessage(_private);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('dws_threads'), isNotNull);

    await state.deleteAllConversations();
    expect(state.threads, isEmpty);
    expect(prefs.getString('dws_threads'), isNull);
    expect(prefs.getString('dw_threads'), isNull);
    final again = await StorageService.create(keys: keys);
    expect(again.loadThreads(), isEmpty);
    expect(again.loadProfile(), isNotNull, reason: 'settings and profile are kept');
  });

  test('deleting one conversation removes it from what is stored', () async {
    SharedPreferences.setMockInitialValues(onboardedPrefs());
    final keys = _Keys();
    final (state, _) = await _app(keys);
    await state.sendMessage(_private);
    await state.deleteThread(state.activeThread!.id);
    final again = await StorageService.create(keys: keys);
    expect(jsonEncode(again.loadThreads().map((t) => t.toJson()).toList()), isNot(contains('Dana')));
  });

  // DateWise has no accounts, so there is no "sign out". The way one person
  // hands the phone or the app to another is "Delete my data", which
  // returns the app to the welcome screen.
  test('after "Delete my data" the next person finds nothing, and an old backup can never be opened', () async {
    SharedPreferences.setMockInitialValues({...onboardedPrefs(), 'dw_memory_on': true});
    final keys = _Keys();
    final (state, _) = await _app(keys);
    await state.sendMessage(_private);
    await state.saveMemory('Dana is my ex');
    final prefs = await SharedPreferences.getInstance();
    // What a backup taken before the deletion would hold.
    final backup = {for (final slot in StorageService.protectedSlots) slot: prefs.getString('dws_$slot')};
    final oldKey = keys.value;

    await state.deleteMyData();

    expect(prefs.getKeys().where((k) => k.startsWith('dw_') || k.startsWith('dws_')), isEmpty);
    expect(keys.value, isNot(oldKey), reason: 'the old key is destroyed');
    final next = await StorageService.create(keys: keys);
    expect(next.loadThreads(), isEmpty);
    expect(next.loadProfile(), isNull);
    expect(next.memoryText, isEmpty);
    expect(next.hasOnboarded, isFalse);

    // The first person's backup, restored onto the phone the next person now uses.
    for (final e in backup.entries) {
      if (e.value != null) await prefs.setString('dws_${e.key}', e.value!);
    }
    final restored = await StorageService.create(keys: keys);
    expect(restored.loadThreads(), isEmpty);
    expect(restored.memoryText, isEmpty);
    expect(restored.loadProfile(), isNull);
  });

  test('the 18+ block survives "Delete my data"', () async {
    SharedPreferences.setMockInitialValues({'dw_underage': true});
    final storage = await StorageService.create(keys: _Keys());
    await storage.clearAll();
    expect(storage.underage, isTrue);
  });

  test('when the Keychain cannot be reached nothing is written readable and nothing stored is lost', () async {
    SharedPreferences.setMockInitialValues({...onboardedPrefs(), 'dw_memory_on': true});
    final keys = _Keys();
    final (state, _) = await _app(keys);
    await state.sendMessage(_private);
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getString('dws_threads');

    keys.broken = true;
    final (locked, storage) = await _app(keys);
    expect(storage.protectedStorageLocked, isTrue);
    expect(locked.threads, isEmpty);
    await locked.sendMessage('Second secret about Dana');
    await locked.saveMemory('Dana again');
    expect(await _everythingStored(), isNot(contains('Dana')));
    expect(prefs.getString('dws_threads'), before, reason: 'the stored conversations are untouched');
    expect(keys.writes, 1, reason: 'no replacement key was written');

    keys.broken = false;
    final back = await StorageService.create(keys: keys);
    expect(jsonEncode(back.loadThreads().map((t) => t.toJson()).toList()), contains('March'));
  });

  test('deleting still works while the Keychain cannot be reached', () async {
    SharedPreferences.setMockInitialValues(onboardedPrefs());
    final keys = _Keys();
    final (state, _) = await _app(keys);
    await state.sendMessage(_private);
    keys.broken = true;
    final (locked, _) = await _app(keys);
    await locked.deleteAllConversations();
    expect((await SharedPreferences.getInstance()).getString('dws_threads'), isNull);
  });

  test('no app code reads or writes a protected value except through the vault', () {
    final plain = RegExp(r"""['"]dw_(threads|profile|plan|memory_text|analysis_cache|batch_cache)['"]""");
    final offenders = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && plain.hasMatch(f.readAsStringSync()))
        .map((f) => f.path)
        .toList();
    expect(offenders, isEmpty);
  });

  test('Android never backs the app up or transfers its data to another device', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
    final rules = File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync();
    expect('<exclude domain="sharedpref" />'.allMatches(rules).length, 2);
  });

  test('the key is kept for this device only (never iCloud Keychain, never a backup)', () {
    final source = File('lib/services/secure_vault.dart').readAsStringSync();
    expect(source, contains('KeychainAccessibility.first_unlock_this_device'));
    expect(source, contains('encryptedSharedPreferences: true'));
  });
}
