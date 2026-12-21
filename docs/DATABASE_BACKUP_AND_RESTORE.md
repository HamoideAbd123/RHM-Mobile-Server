# RHM Android full application backup and restore

**Implementation status:** merged in `main` (verified 2026-12-19)  
**Database:** app-private SQLite (`rhm_mobile_core.sqlite`)  
**Bundle format:** `rhm-application-backup-v1` inside encrypted `.rhmbak`  
**Supported schema:** `0009_android_agent_action_authorizations`

## What is included

A backup contains the complete local RHM data set needed by the standalone app:

- SQLite data: projects, tasks, Memory, conversations/messages, audit events, agent profiles, project grants, planned runs, approvals, multi-agent DAG plans and local file metadata.
- The binary contents of every file registered in the app-private local file repository.
- A manifest containing the schema revision, database SHA-256, file count, opaque storage keys, each file size and SHA-256.

Provider API keys and app Bearer tokens are deliberately excluded. Provider credentials remain in Android secure storage, outside SQLite. Signing keys, APK downloads, temporary picker files and transient runtime secrets are also excluded.

## Export flow

1. Kotlin checks the embedded server state and stops it before snapshotting.
2. Python uses SQLite's online backup API to create a consistent database snapshot.
3. The snapshot is checked using `PRAGMA integrity_check`, the complete required table set (including one-use Agent action authorizations), and exactly one row in `alembic_version` whose value is the supported Android head `0009_android_agent_action_authorizations`. Empty, unsupported or multi-head Alembic states are rejected.
4. Python verifies every local file registered in `local_files`: generated storage key, existence, size and SHA-256.
5. Python packages `database.sqlite`, `manifest.json` and `files/<opaque-storage-key>` entries into a bounded ZIP bundle. User filenames are not archive paths.
6. Kotlin encrypts the entire bundle with AES-256-GCM. The key is derived from the user-entered passphrase using PBKDF2-HMAC-SHA256 (600,000 iterations), a fresh 16-byte salt and a fresh 12-byte nonce. The format header and salt are authenticated data.
7. Android 10+ saves the encrypted file to `Downloads/RHM` with MediaStore. Older Android versions use the app-specific Documents directory.

## Restore flow

1. The user chooses a `.rhmbak` file with Android's document picker and supplies the passphrase.
2. Kotlin accepts only a selected file materialized in the app cache, validates the container header and decrypts into app-private temporary storage.
3. Python validates the ZIP structure, entry paths, entry count, total size, CRCs, manifest, database integrity, current migration revision, required table set and exact metadata/file-set correspondence.
4. Each file is written to a private staging directory with an opaque generated name and checked against its expected byte count and SHA-256.
5. Before replacing data, Python creates a consistent rollback snapshot of the current SQLite database and stages the previous local file directory.
6. The new file directory and database are swapped only after all bundle content has passed validation. If a replacement step fails, the previous database/file tree is restored.
7. The previous file directory is retained privately after successful restore as a recovery copy. The existing SQLite restore adapter also retains its pre-restore database recovery copy.

## File format and limits

- 8-byte encrypted container magic/version: `RHMBKP01`
- 16-byte PBKDF2 salt
- 12-byte AES-GCM nonce
- Ciphertext and 16-byte GCM authentication tag
- Inner ZIP format: `rhm-application-backup-v1`
- Maximum SQLite snapshot: 128 MiB
- Maximum full application bundle: 256 MiB
- Maximum individual local file: 10 MiB
- Maximum local files per bundle: 2,000
- Passphrase: 12–1,024 characters; not stored by the app

Wrong passwords, altered ciphertext, unknown format revisions, unsafe ZIP paths, duplicate entries, missing/extra files, inconsistent metadata, failed CRCs or SHA-256 mismatches must be rejected without changing current application data.

## Implementation files

- SQLite snapshot and full application package: `mobile/android/python/rhm_android_server.py`
- Local file repository and metadata: `mobile/android/python/rhm_android_files.py`
- Native AES-GCM/PBKDF2 and MediaStore: `mobile/android/kotlin/RhmEmbeddedPythonRuntime.kt.template`
- Private MethodChannel: `mobile/android/kotlin/MainActivity.kt.template`
- Flutter bridge and settings screen: `mobile/lib/embedded_python_probe.dart`, `mobile/lib/database_backup_screen.dart`
- Python tests: `mobile/android/python-tests/test_android_server.py`
- Kotlin crypto tests: `mobile/android/kotlin-test/RhmDatabaseBackupCryptoTest.kt.template`
- Flutter screen tests: `mobile/test/database_backup_screen_test.dart`

## Alembic revision validation

A backup candidate must contain exactly one Alembic revision row. Merely finding one supported revision is not enough: a database with multiple heads can reflect an incomplete or divergent migration state. The Android validator reads every row from `alembic_version`, rejects zero or multiple rows, and then checks the sole revision against the supported Android schema head. A regression test inserts a second revision into an otherwise valid snapshot and verifies that restore preflight refuses it before replacing live data.

## Acceptance checklist

- [x] The merged backup implementation passed Python integration, Flutter tests/analyze, Kotlin unit tests and ARM64 debug packaging on main SHA `b7e4ee5d42ff693cb45b698824c9cb352d186796` ([CI #50470054598](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50470054598)).
- [ ] Android 10+ phone test confirms full backup contains the SQLite records and local file blobs.
- [ ] Restore on the same phone recovers projects, conversations, agent data and file contents.
- [ ] Restore onto a second clean app installation/device recovers the same app data without provider keys.
- [ ] Wrong passphrase, altered encrypted bytes, missing ZIP file, wrong file hash and unsupported schema are rejected before replacement.
- [ ] Process death during export/restore leaves the previous data or the fully restored data, never a half-written state.
- [ ] Near-limit bundle and low-memory testing is performed on the target device.
- [ ] The user saves the passphrase separately; support cannot recover an encrypted backup without it.

The backup/restore implementation is merged. PR #46 adds seeded regression coverage for data preservation from both Alembic migration branches through `0009_android_agent_action_authorizations`; PR #49 hardens backup validation to require exactly one supported Alembic revision row and reject empty, unsupported or multi-head states. The original integrated implementation passed the full CI workflow on main SHA `b7e4ee5d42ff693cb45b698824c9cb352d186796` ([run #50470054598](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50470054598)). The current main SHA is `0e7c81de31e0c27b3053473fd0630258a638f76a`; post-PR #59 workflow [#50528896689](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50528896689) is still running, with Python static analysis passed and Flutter/Android ARM64 building the Python wheel. PR #59 exact-head CI [#50527603911](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50527603911) passed both jobs. Physical Android acceptance remains open, including wrong-passphrase/tamper rejection, interrupted export/restore, clean-install restore and file-blob integrity.


## Native passphrase validation

The same native Kotlin validator is used by the private MethodChannel and the backup/restore runtime. It accepts lengths from 12 through 1,024 characters inclusive and rejects values outside that range before starting file or database work. The Flutter layer provides distinct user messages for both boundaries. A Kotlin unit test covers lengths 11, 12, 1,024 and 1,025 so the UI/native limits cannot drift silently.


## Android schema 0010 backup compatibility candidate — PR #62 (Draft)

The current `main` release remains on `0009_android_agent_action_authorizations` until PR #62 is reviewed and merged. The proposed Android lease revision `0010_android_conversation_turn_leases` must preserve backups created by that immediately preceding release.

- The candidate validator accepts exactly the current 0010 schema and the immediately previous 0009 schema.
- A 0010 snapshot must contain all four conversation lease columns. A 0009 snapshot is checked against the previous schema/table contract and does not need lease columns that did not exist in that release.
- Restoring a valid 0009 application archive replaces the database/file tree atomically; on the next normal Android runtime initialization, the Android-owned Alembic chain upgrades the restored database from 0009 to 0010.
- Empty, unknown, older-than-0009 and multi-head schemas remain rejected. Core/PostgreSQL migrations are not part of this Android migration chain.
- Regression coverage: `test_legacy_0009_application_backup_restores_and_migrates_to_0010` builds a populated 0009 application archive from a disposable test database, restores it and verifies project/conversation data after migration to 0010.

This is candidate behavior in Draft PR #62, not yet in `main`. Its exact-head CI and physical-device acceptance must pass before release.
