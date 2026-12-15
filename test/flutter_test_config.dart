import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Every test gets an empty in-memory Keychain, so [StorageService.create]
/// encrypts in tests exactly as it does on a phone.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // ignore: invalid_use_of_visible_for_testing_member
  FlutterSecureStorage.setMockInitialValues({});
  await testMain();
}
