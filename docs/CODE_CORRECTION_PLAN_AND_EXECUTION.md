# Code Correction Plan and Execution Report

**Verification date:** 2026-12-23

## 1. Scope

This report covers create, edit, delete, restore, cancel, retry, and conversation
mutation flows in the Flutter UI and embedded Android/Python runtime. It does not
authorize Git history changes, PR changes, branch deletion, signing changes,
package identity changes, or changes to the separate RHM Core repository.

The implementation follows the repository architecture:

- Flutter owns UI state and mutation controls.
- FastAPI remains loopback-only and bearer-authenticated.
- SQLite remains app-private.
- The pinned Core source pin remains unchanged.
- Provider credentials remain outside SQLite and application backups.

## 2. Baseline

Before changes:

- Working tree was clean on branch `literate-fishstick`.
- Pinned Python integration dependencies were not installed in the host environment.
- Flutter and Dart executables were not present in `PATH`.
- The Python suite initially could not import FastAPI/httpx until a temporary
  `/tmp/rhm-venv` environment was created.
- CI-pinned Ruff 0.17.8 was not present in the host environment.

The project status and audit documents were read before implementation:

- `docs/STATUS.md`
- `docs/ROADMAP.md`
- `docs/COMPREHENSIVE_APP_AUDIT_2026-12-17.md`
- `.agents/skills/rhm-android-runtime/SKILL.md`
- `.agents/skills/rhm-core-integration/SKILL.md`
- `.agents/skills/rhm-sqlite-migrations/SKILL.md`
- `.agents/skills/rhm-conversation-chat/SKILL.md`
- `.agents/skills/rhm-memory-system/SKILL.md`

## 3. Confirmed findings and fixes

### FLT-001: Duplicate project creation could be initiated repeatedly

**Files:** `mobile/lib/workspace/projects_screen.dart`

**Finding:** The create action was not locally locked after confirmation. A rapid
double activation or duplicate lifecycle callback could call `createProject`
more than once before the first request completed.

**Fix:** Added a `_creating` state, disabled the create button while the mutation
is active, and guaranteed that state and dialog controllers are released through
a `finally` block.

**Regression boundary:** Verify a single API create call for two rapid taps and
verify that failure leaves the screen recoverable.

### FLT-002: Task creation, status changes, edits, and deletion lacked one mutation lock

**Files:** `mobile/lib/workspace/tasks_screen.dart`

**Finding:** Rapid repeated activations could overlap create, status update,
edit, or delete operations. This could produce duplicate requests or allow UI
state from a failed operation to mix with a later successful operation.

**Fix:** Added `_mutating`, guard every mutating operation, disable the new-task
button during a mutation, and release the lock in `finally`.

**Regression boundary:** Verify create/update/delete duplicate suppression,
invalid input, failed requests, and mounted-state behavior.

### FLT-003: Memory create/edit/delete lacked mutation serialization

**Files:** `mobile/lib/workspace/memories_screen.dart`

**Finding:** Memory mutations had no shared in-progress guard. Overlapping actions
could create or delete stale records or update a list after its dialog was
closed.

**Fix:** Added `_mutating`, guarded create/edit/delete, disabled the create
button during a mutation, checked `mounted` after dialogs, and released state in
`finally`.

**Regression boundary:** Verify duplicate suppression, edit failure preservation,
delete confirmation, and stale dialog dismissal.

### FLT-004: Conversation create, rename, and delete could overlap

**Files:** `mobile/lib/features/chat/chat_screen_conversations.dart`

**Finding:** Conversation mutations were not guarded against overlapping calls,
and rename/delete accessed `_api` with a non-null assertion instead of preserving
the existing connection state guard.

**Fix:** Added `_loadingConversations` guards for create, rename, and delete,
captured a nullable API safely, checked `mounted` after confirmation, and
released the mutation state in `finally`.

**Regression boundary:** Verify double-create suppression, delete confirmation,
active-turn delete failure, and rename/list refresh after success.

### FLT-005: Partial pending-turn metadata could survive a secure-storage write failure

**Files:** `mobile/lib/features/chat/chat_screen_storage.dart`

**Finding:** Pending turn request data was written to multiple secure-storage keys
sequentially. A failure or process interruption could leave a partial record that
looked unrecoverable or restore only part of the retry metadata.

**Fix:** `_savePendingTurn` now clears all pending keys if any write fails.
`_restorePendingTurn` now clears all pending keys if only part of the core
request/prompt/conversation state is present.

**Regression boundary:** Simulate failure after one, several, or all pending
secure-storage writes. Partial state must not become a retry candidate.

### PY-001: Stream response teardown could leave a blocked socket read unreliable

**Files:** `mobile/android/python/rhm/core/providers.py`,
`mobile/android/python-tests/test_dynamic_provider_registry.py`

**Finding:** The real-socket cancellation regression was intermittently failing
because response teardown depended on `response.close()` alone to wake a
synchronous blocked stream read.

**Fix:** `_interrupt_stream_response` now first shuts down the HTTPX network
socket, then closes it before the normal response close fallback. The real-socket
test now records stream-close completion deterministically.

**Regression boundary:** The isolated test passed five consecutive runs.

## 4. Changes made

| Area | File | Change |
|---|---|---|
| Projects | `mobile/lib/workspace/projects_screen.dart` | Added create mutation lock |
| Tasks | `mobile/lib/workspace/tasks_screen.dart` | Added shared mutation lock for create/update/edit/delete |
| Memory | `mobile/lib/workspace/memories_screen.dart` | Added shared mutation lock and mounted checks |
| Conversations | `mobile/lib/features/chat/chat_screen_conversations.dart` | Added create/rename/delete overlap guards |
| Chat retry | `mobile/lib/features/chat/chat_screen_storage.dart` | Added rollback for partial pending-turn metadata |
| Provider stream | `mobile/android/python/rhm/core/providers.py` | Hardened transport socket teardown |
| Regression test | `mobile/android/python-tests/test_dynamic_provider_registry.py` | Made real-socket close assertion deterministic |

No SQLAlchemy model, Alembic migration, Core source pin, API route, signing asset,
application ID, provider secret, or bearer token was changed.

## 5. Validation performed

### Local host verification

The initial host-side Python run completed before the three PR-specific provider
regression tests were added:

- 116 tests run.
- 116 tests passed.

Both pinned Ruff gates passed. Release workflow guard, signed-manifest, and
JKS/PKCS12 signer test groups also passed. `git diff --check` and the local
credential-pattern scan passed.

### GitHub Actions validation

The PR CI workflow completed successfully on the provider-recovery branch.
The workflow validated the integrated PR source and reported:

- Python integration suite: 119 tests passed.
- Both pinned Ruff checks passed.
- Flutter unit and widget tests passed.
- Flutter static analysis passed.
- Kotlin runtime registry unit tests passed.
- Android ARM64 debug APK build and package identity verification passed.
- The test APK and Android ARM64 Python wheel artifacts were uploaded.
- Core Android source verification and Android release-signing configuration
  checks passed.

The CI-produced Android test artifact is
`rhm-mobile-android-arm64-debug`. This is a debug/test build, not a signed
production release.

## 6. Validation not performed

The following still require a real supported Android device or live service:

- Physical-device behavior, including Huawei/Android 10 lifecycle and permission
  handling.
- A real provider credential and network-backed chat request.
- Backup/restore and update-in-place acceptance on the target device.

CI success proves the automated checks and build completed; it does not claim
that live provider access or physical-device acceptance has occurred.

## 7. Remaining implementation work

Before calling this change fully device-accepted, retain the target-device gates
for backup, restore, lifecycle interruption, provider credentials, stream
cancellation, and update-in-place behavior. No live provider key is required
for the automated regression tests.


### Follow-up correction: serialize UI actions before confirmation dialogs

A final review found that several mutation guards were acquired only after an input or
confirmation dialog closed. A rapid second tap could therefore open another dialog
before the first action became locked. The project, task, memory, and conversation
create/edit/delete flows now acquire their existing screen-level guard before showing
the dialog and release it in `finally`, including cancellation and request failure.
This keeps the guard active from the first user action through dialog dismissal and
server completion. Exact-head CI is required to validate this follow-up change.

## 8. Security and architecture review

- No bearer token or provider key was added to source, logs, SQLite, or UI output.
- No loopback or authentication policy was weakened.
- No local model, Ollama, PostgreSQL, 24/7 service, or LAN binding was introduced.
- No migration graph or Core source pin was changed.
- No production signing identity or application package ID was changed.


### Consolidation follow-up — PR #71 loopback/API remediation

PR #71 was merged into `main` as `a848971d4f311c5e556b185a7719e72e78ce7028`. Its loopback port corrections (`127.0.0.1:8765`), API-client default, control-center and connection-dialog hints, runtime health template, and API contract status corrections are included in this consolidated branch. The exact consolidated branch head must pass the full Mobile CI workflow before PR #70 is merged or a test APK is distributed.
