# Legacy branch review and consolidation

**Review date:** 2026-12-22  
**Repository:** `HamoideAbd123/RHM-Mobile-Server`  
**Reviewed baseline:** `main` at `3c15e41366051e6b33237d977c5d1ce70cdeace5`  
**Review branch:** `review/legacy-branch-consolidation-2026-12-22`

## Objective and method

The remote branch inventory was compared against the reviewed `main` commit using GitHub's commit comparison data. The review then inspected current-vs-branch file contents and blob SHAs for the highest-value diverged candidates: Android updater, signing, Wi-Fi download guard, backup/restore, voice disclosure, chat-turn leases, pagination, Agent execution, API parity, and Python CI.

A branch being ahead of `main` is not proof that its code is missing from `main`: squash merges, cherry-picks, later fixes, and rebases can make the branch diverge while its effective feature is already present. Decisions below therefore rely on the actual file contents and current architecture, not branch names or ahead/behind counts alone.

## Consolidation result

**No unique, safe, unmerged feature from the inspected legacy candidates was suitable for copying into current `main`.** Their useful behavior is already present in the reviewed baseline, or their branch implementation is older and weaker than the current implementation. Re-copying those changes would create duplicate or regressive work.

This branch records the evidence and the disposition so that future cleanup or integration does not repeat the same review.

## Candidate review and disposition

| Legacy branch | Comparison against reviewed main | Finding | Disposition |
|---|---:|---|---|
| `feat/updater-wifi-download-guard-2026-12-19` | 15 ahead / 20 behind | `update_service.dart`, Update screen, updater tests, and manifest template match current main by blob SHA. The remaining Android activity version is older than main's current backup-passphrase checks. | Already integrated; do not copy. |
| `fix/voice-offline-recognition-disclosure-2026-12-19` | 11 ahead / 20 behind | Voice disclosure widget/test, voice chat integration, and settings screen match current main by blob SHA. | Already integrated; do not copy. |
| `fix/backup-restore-disclosure-tests-2026-12-19` | 24 ahead / 20 behind | Backup screen and test match current main by blob SHA; native runtime version is older than the shared validation helper on main. | Already integrated/superseded; do not copy. |
| `fix/backup-restore-disclosure-final-2026-12-19` | 22 ahead / 18 behind | The user-facing backup implementation is already present; current docs include the later atomic restore, credential exclusion, schema and recovery boundaries. | Superseded; do not copy. |
| `feature/cursor-pagination-projects-tasks-2026-12-19` | 45 ahead / 23 behind | Workspace client, projects/tasks screens, and pagination regression test match current main by blob SHA. Its backend snapshot still reports schema 0009 and predates Android schema 0010. | Already integrated; reject the stale backend snapshot. |
| `fix/android-chat-turn-leases-2026-12-20` | 9 ahead / 17 behind | The key ChatService, Android Core adapter and server regression-test files match current main by blob SHA. Current main carries the Android-specific 0010 migration, expiry/fencing and cancellation/retry behavior. | Already integrated; do not copy. |
| `feat/agent-readonly-runtime-v1-2026-12-18` | 83 ahead / 186 behind | The older executor passes a project name back into ChatService and lacks the current same-session owner/profile/project/grant revalidation at Tool Gateway dispatch. Current main also has additional race/revocation regression coverage. | Reject as weaker; retain current main implementation. |
| `feature/runtime-api-parity-audit-2026-12-17` | 13 ahead / 415 behind | The branch uses an older 0005 schema baseline, a fixed three-provider request constraint and pre-pagination API/client contracts. Current main has later SQLite migrations, dynamic provider registry, and cursor pagination. | Superseded; do not copy. |
| `chore/android-python-static-analysis-2026-12-19` | 10 ahead / 88 behind | Its workflow omits release-manifest signing and release-workflow guard tests already present in main. Its Android Core copy predates schema 0010 and current pagination/lease logic. | Superseded; keep current CI. |
| `feat/updater-signer-continuity-preflight-2026-12-18` | 23 ahead / 130 behind | The branch updater lacks current release metadata validation, redirect-chain controls, cancellation handling and the current Wi-Fi guard. Main contains later checks and broader tests. | Superseded; do not copy. |
| `feature/updater-signed-manifest-after-chat-merge-2026-12-18` | 25 ahead / 120 behind | The branch release workflow can mutate/overwrite an existing release and does not enforce the current main-ancestor, draft-first, immutable-release publication sequence. Its updater source is older than main. | Reject as weaker; retain current release workflow. |
| `feat/updater-signed-manifest-main-rebase-2026-12-18` | 6 ahead / 120 behind | The branch is an older updater snapshot. Current main includes later redirect, cancellation, metadata and release-integrity hardening. | Superseded; do not copy. |
| `fix/sqlite-schema-revision-cardinality-2026-12-19` | 15 ahead / 24 behind | The branch targets the old 0009 checkpoint. Current Android schema head is 0010 and the backup/runtime checks are aligned to that head. | Superseded; do not copy. |
| `test/provider-stream-cancellation-lifecycle-2026-12-19` | 3 ahead / 22 behind | The provider stream cancellation regression test has the same blob SHA on main. | Already integrated; do not copy. |
| `docs/mobile-status-sync-2026-12-22` | 7 ahead / 0 behind at review time | Current documentation reconciliation and Agent prompt-boundary work are tracked separately in PR #64. | Keep PR #64 separate until its exact-head CI completes. |
| `test/agent-prompt-marker-collision-2026-12-22` | Created during the preceding work; separate test branch | Adds a focused deterministic collision regression on top of the PR #64 prompt-boundary change. It has its own CI run and should not be folded into this branch audit. | Keep PR #65 separate until its exact-head CI completes. |

## Older branch families not selected

The remaining older refs fall into one of these groups:

- **Behind-only refs:** no unique commits relative to the reviewed main according to GitHub's comparison result. They are not integration candidates.
- **Historical UI/runtime prototypes:** earlier Termux/PRoot, standalone-runtime, boot-service, or Kotlin host experiments that have been replaced by the current embedded Android runtime architecture.
- **Earlier chat/voice cancellation and push-to-talk branches:** their intended user-facing behavior is represented by the merged Chat cancellation/PTT implementation and the current lease-aware persistence path. Old snapshots must not replace the current implementation.
- **Old provider/onboarding branches:** provider hints, cloud-only configuration and capability registry work must be read from current main; older fixed-provider branches must not be reintroduced.
- **Historical status/traceability docs:** these are snapshots, not authoritative current state. Use `docs/STATUS.md`, `docs/ARCHITECTURE.md` and the current Notion priority ledger instead.

## Guardrails retained

1. Keep the Mobile and private Core repositories separate. Do not copy private Core history or change the pinned Core source while reviewing Mobile refs.
2. Preserve Android SQLite migration 0010 and its migration/backup compatibility checks. Do not restore branch snapshots ending at 0009.
3. Preserve current provider credential handling, the private Kotlin bridge, and the prohibition on storing API keys in SQLite, ordinary preferences, backups or logs.
4. Preserve Agent's read-only allowlist and the current owner/project/grant revalidation. Prompt text is defense-in-depth, never the authorization boundary.
5. Preserve the current signed release manifest, certificate continuity checks, redirect allowlist, immutable release publication and Wi-Fi-only download guard.
6. Do not force-push, delete refs, reset history, or merge a divergent old branch as a whole merely to reduce the branch count.
7. Do not mark CI, device acceptance, live provider checks or production release acceptance complete without observed evidence.

## Remaining state

- This is a documentation-only review branch. It intentionally contains no cherry-picks from stale or duplicate code.
- No legacy branch was deleted, force-pushed, or merged by this review.
- PR #64 and PR #65 remain independent pending exact-head CI; neither is represented as merged here.
- The CI test artifact is not a production release and does not satisfy physical-device acceptance.

## Reproducible decision rule

Before using any remaining old branch, compare its exact current tip to current `main`, inspect each changed file against the main blob, verify architecture/migration/security compatibility, and run the relevant regression suite on the resulting exact commit. Reuse a feature when its behavior is already on main; port only a minimal, still-missing change with a targeted test.
