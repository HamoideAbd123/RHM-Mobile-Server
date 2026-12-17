# RHM Android database backup and restore

**Implementation branch:** `feature/notion-spec-completion-2026-12-17`  
**Embedded database:** app-private SQLite (`rhm_mobile_core.sqlite`)  
**Format version:** `RHMBKP01`

## Design

The backup contains the app's SQLite database only. AI provider credentials are deliberately excluded because they are stored separately in Android secure storage, not in SQLite. The backup file is encrypted before it is written to shared storage.

1. The Kotlin host checks whether the embedded server is running and stops it before a restore or database-file snapshot.
2. Python uses SQLite's online backup API to create a consistent snapshot rather than copying a live database file.
3. The snapshot is checked with `PRAGMA integrity_check`, the supported Alembic revision, and the required RHM tables. The current backup compatibility allowlist is `0005_conversation_project_scope`.
4. Kotlin encrypts the snapshot using AES-256-GCM. The key is derived from the user-entered passphrase with PBKDF2-HMAC-SHA256 (600,000 iterations), a fresh 16-byte salt, and a fresh 12-byte nonce. The header and salt are authenticated as additional data.
5. Android 10+ stores the encrypted `.rhmbak` file in `Downloads/RHM` through MediaStore. Older Android versions use the app-specific Documents directory.
6. On restore, the selected file is copied by Android's document picker to the app cache. Kotlin validates the format and decrypts to a private temporary file. Python revalidates the SQLite snapshot before replacing the app database.
7. Before replacing a current database, Python creates a validated rollback copy using SQLite's online backup API (including committed WAL data). The actual replacement is performed using temporary files and atomic rename operations.

## File format

- 8-byte magic/version: `RHMBKP01`
- 16-byte random salt
- 12-byte random AES-GCM nonce
- Ciphertext followed by the 16-byte GCM authentication tag

The AES-GCM authenticated data is the magic/version header followed by the salt. Wrong passwords, altered headers, altered ciphertext and truncated files fail authentication and do not replace the current database.

## Limits and safety

- Maximum plaintext database snapshot: 128 MiB.
- Passphrase: 12–1024 characters. The app does not save it.
- The restore selector accepts the `.rhmbak` extension, but the backend also verifies the file magic, authenticated tag, database integrity, table set and Alembic revision.
- Only files materialized in the app's import cache are accepted by the native bridge; the bridge does not accept arbitrary filesystem paths.
- The server is stopped before the database file is replaced and the UI requests runtime reconnection afterwards.
- A failed decrypt or validation leaves the current database untouched. A successful restore keeps a private pre-restore recovery copy.
- Provider API keys, bearer tokens, Android signing material, notifications and downloaded APKs are not included.
- No cross-device synchronization is implemented by this feature. Users must transfer the encrypted file themselves and supply the passphrase on the target device.
- Backups from a different, unknown or newer schema revision are rejected rather than opened speculatively. Each intentional migration must update the compatibility policy and its tests.

## Current implementation files

- Python snapshot validation/export/restore: `mobile/android/python/rhm_android_server.py`
- Android encryption and MediaStore export/import: `mobile/android/kotlin/RhmEmbeddedPythonRuntime.kt.template`
- Private platform channel: `mobile/android/kotlin/MainActivity.kt.template`
- Flutter bridge: `mobile/lib/embedded_python_probe.dart`
- Settings screen: `mobile/lib/database_backup_screen.dart`
- Python integration tests: `mobile/android/python-tests/test_android_server.py`
- Kotlin crypto tests: `mobile/android/kotlin-test/RhmDatabaseBackupCryptoTest.kt.template`
- Flutter UI smoke test: `mobile/test/database_backup_screen_test.dart`

## Acceptance still required

- [ ] CI passes on the exact merge candidate, including Python integration, Flutter tests/analyze, Kotlin unit tests, and ARM64 debug packaging.
- [ ] Physical Android 10+ test confirms file creation in Downloads/RHM, export after an active chat, valid restore, wrong-password rejection, tampered-file rejection and recovery-copy preservation.
- [ ] Process death during export/restore leaves either the previous database or the fully restored database, not a partially written database.
- [ ] Test a near-limit 128 MiB backup on a low-memory device and monitor peak memory, duration and disk usage.
- [ ] Test restore from a document provider (Downloads / cloud document provider) on the target phone.
