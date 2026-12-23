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
`mobile/android/python/python-tests/test_dynamic_provider_registry.py`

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

### Python integration

Command:

```text
PYTHONPATH=mobile/android/python python -m unittest discover -s mobile/android/python-tests -v
```

Result:

- 116 tests run.
- 116 tests passed.

The suite was run after the socket teardown and test changes.

### Pinned Python lint

Commands:

```text
ruff check --select E4,E7,E9,F mobile/android/python/rhm_android_*.py mobile/android/python/rhm_android_migrations mobile/android/python-tests scripts/*.py scripts/tests/*.py
ruff check --select F821,F823 mobile/android/python/rhm
```

Result:

- Both pinned Ruff gates passed.

### Release script tests

The following groups passed:

- Release workflow guards: 3 tests.
- Signed release manifest creation: 5 tests.
- JKS/PKCS12 signed-manifest signer: 1 test.

### Diff

`git diff --check` passed. Temporary Python `__pycache__` directories produced
by test execution were removed before handoff.

## 6. Validation not performed

The following could not be run in this environment:

- Flutter test suite.
- Flutter static analysis.
- Kotlin unit tests.
- Android ARM64 APK build.
- Physical-device behavior.
- Real provider credential and network behavior.
- Huawei/Android 10 process, permission, cancellation, and restore acceptance.

No passing CI, APK, production release, or physical-device result is inferred
from host verification.

## 7. Remaining implementation work

The current source changes should receive Flutter regression coverage for:

1. Double-tap create/update/delete suppression.
2. Failure preservation of project/task/memory data.
3. Conversation create/rename/delete overlap.
4. Partial secure-storage pending-turn recovery.
5. Repeated provider stream cancellation.

Before release, also retain the repository's target-device gates for backup,
restore, lifecycle interruption, provider credentials, and update in place.

## 8. Security and architecture review

- No bearer token or provider key was added to source, logs, SQLite, or UI output.
- No loopback or authentication policy was weakened.
- No local model, Ollama, PostgreSQL, 24/7 service, or LAN binding was introduced.
- No migration graph or Core source pin was changed.
- No production signing identity or application package ID was changed.
- No Git, branch, PR, tag, or release operation was performed.
