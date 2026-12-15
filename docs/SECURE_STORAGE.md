# Saved data on the phone

What DateWise keeps on the device and how it is protected. Code: `lib/services/secure_vault.dart`,
`lib/services/storage_service.dart`. Tests: `test/secure_storage_test.dart`.

- Encrypted: conversations, profile, weekly plan, Coach memory and the v1 photo analyses
  (`dws_<slot>` values). Cipher: ChaCha20-Poly1305, a new random nonce per save, the slot name as
  associated data (a value cannot be moved to another slot; a changed value is refused).
- Key: random 256 bits, created on the phone, stored only in the iOS Keychain
  (`first_unlock_this_device`: not in iCloud Keychain, not in backups, not transferable) or, on Android,
  under an Android Keystore key (EncryptedSharedPreferences).
- Backups: the encrypted values may be copied by an iOS backup, but the key never is, so a restored
  copy cannot be opened; the app removes it and starts clean. Android backups and device transfer are
  switched off in the manifest.
- Upgrade: plain values written by earlier versions are encrypted on first launch and the plain copies removed.
- Deleting: "Delete all conversations" and deleting one conversation remove the stored data. "Delete my
  data" removes everything and replaces the key, so data encrypted earlier can never be opened again.
- No accounts: the app has no sign-in, so there is no sign-out. "Delete my data" is how the app is
  handed to another person.
- Keychain unreachable at launch: nothing personal is read or written readable, stored data is left
  untouched, and that session keeps its data in memory only.
- Web build: no Keychain exists there; values stay as before (the web build is not the shipped app).
- Not encrypted (no personal content): onboarding and consent flags, chosen coach, days used.
