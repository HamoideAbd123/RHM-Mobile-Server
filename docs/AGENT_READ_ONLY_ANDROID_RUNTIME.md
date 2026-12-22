# Android read-only Agent runtime v1

**State:** merged baseline on Mobile `main` (PR [#26](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/26)); latest verified main is `3c15e41366051e6b33237d977c5d1ce70cdeace5`. The current workflow still requires target-device acceptance; a CI Debug APK is not a production release.  
**Core source pin:** `fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f`.  
**SQLite revision:** `0010_android_conversation_turn_leases` (Android-specific migration after `0009_android_agent_action_authorizations`; it does not reuse the separate Core migration graph).

## Scope

This is a deliberately narrow first execution vertical slice. It is not the general Core AgentLoop and it does not execute a planner-selected sequence of tools.

A user creates an Agent profile, grants it `project.read` and `project.context` for one project, creates a planned run, then confirms that exact run in the Flutter UI. The Android server performs one fixed read-only project-context retrieval through the pinned Core Tool Registry and Tool Gateway, then asks the selected cloud provider to summarize that context. The server does not accept a tool name or arguments from the caller.

## Execution contract

1. `POST /agent-runs` creates a durable `planned` record after checking the enabled profile, project and explicit grant.
2. `POST /agent-runs/{run_id}/execute` accepts only `{"confirm": true}`. Extra caller-supplied fields are rejected.
3. The server transitions the run to `running` with a compare-and-set update and enforces one active run for the Android owner.
4. It reloads the profile, project and grant, then intersects capabilities and tools. The only accepted capability/tool pair is `project.read` / `project.context`.
5. It issues a short-lived process-HMAC action envelope bound to owner, project, agent, run, exact tool, and canonical argument hash. The envelope is single-use and is never accepted from the client.
6. It revalidates the run and grant immediately before dispatch. Only the pinned Core `ToolRegistry` / `Tool Gateway` can invoke `project.context`; no other `ToolSpec` is reachable from this executor.
7. It revalidates the same enabled profile and project grant once more immediately before sending retrieved context to the selected cloud provider. A revocation between retrieval and cloud submission blocks the provider call.
8. Project-context output is treated as untrusted data. A final single cloud completion is generated with the profile's selected provider/model, no cross-provider fallback, and a profile-bounded HTTP timeout of at most 120 seconds. The normal ChatService global/relevant-memory search is disabled for this path: it would otherwise add unscoped global memories even when a project is selected. Only the explicitly granted project's context (including memories attached to that project) is supplied.
9. The final text, state transition and audit event are persisted. A failed provider or invalid result is stored as a safe failure record.
10. Startup recovery marks any `queued`, `assigned` or `running` run left by a process interruption as failed. It never silently replays a potentially billable provider request.

## Security boundaries

- FastAPI is still bound to `127.0.0.1` and requires the per-process bearer token.
- Project, profile, grant, owner and run scope are revalidated at execution time and again before the tool call.
- The endpoint does not accept caller-selected tool identifiers, free-form tool arguments, scripts, file paths, HTTP targets or MCP method names.
- The Android executor hard-codes `project.context`; tool policy independently requires read-only risk and membership in the Core read-only allowlist.
- Local Ollama execution is rejected. The final model call uses cloud-provider routing only.
- Prior `AgentApproval` decisions are not execution tokens. Every run needs its own explicit confirmation.
- One run may execute at a time. Cancellation is cooperative between the read-only tool and provider stages; an in-flight HTTP request is bounded by its provider timeout and may finish before the cancellation is observed.
- No agent tool is permitted to write project/task/memory data, mutate files, send messages, control the device, launch shell commands or call external services.

## SQLite and source pin

- Migration `0008_android_readonly_agent_runtime` normalizes legacy `read_project` profile/grant identifiers to the fixed `project.context` tool name.
- `AndroidCoreStore.initialize()` upgrades through Android revision `0010_android_conversation_turn_leases`. Revision 0008 normalizes the tool identifier; revision 0009 persists one-use run-scoped action authorization; revision 0010 adds SQLite-backed conversation turn leases. The Core/PostgreSQL migration graph remains separate.
- The source-preparation check explicitly verifies the pinned Core `tool_gateway.py`, `tool_registry.py` and Android read-only `service.py` facade.
- Backup validation accepts the new supported schema revision and retains the existing encrypted backup policy. Provider keys and process bearer tokens remain excluded.

## Validation added

- Confirmed read-only execution returns and persists a result.
- Missing confirmation leaves the run planned.
- Revoking a project grant after run start blocks the tool before invocation.
- Revoking a project grant after the read but before cloud submission blocks the provider request.
- Local Ollama profiles are rejected.
- Caller-supplied tool names/arguments are rejected by the API schema.
- Only one run can be active.
- Running cancellation cannot be overwritten by a late completion.
- Cancellation while the provider request is in flight discards the late result.
- Interrupted runs are failed and not replayed.
- Action-envelope argument binding, expiration, signature and replay checks.
- Provider request timeout is bounded and normalized separately from network errors.
- The Agent provider request excludes unscoped global memories while retaining memories attached to the explicitly granted project.
- An adversarial prompt-boundary regression test confirms that hostile project-context text remains inside the explicitly delimited untrusted JSON section and does not replace the fixed read-only policy.
- Flutter confirms the exact read-only scope before POSTing execution and displays the persisted result.

## Explicitly deferred

This runtime does not deliver the general AgentLoop, LLM tool selection, multi-step agent reasoning, parallel multi-agent scheduling, durable task queues, external MCP transport, MCP resources/prompts, write-capable tools, tool approvals for side effects, arbitrary integrations or background execution. Those require separate design, threat-model review, implementation and acceptance gates. The read-only v1 must not be advertised as general autonomous-agent execution.
