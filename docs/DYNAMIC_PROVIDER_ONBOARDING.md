# Dynamic Cloud Provider Onboarding

## Goal

Replace the Android-only three-field credential dialog (Gemini, DeepSeek, OpenAI) with a provider onboarding flow. A user can paste a credential once; RHM identifies a provider only when it can do so safely, validates it against that provider, discovers models, stores the credential securely, and makes the provider selectable in Chat.

## UX contract

1. Settings > AI > Add provider opens one credential form, not a fixed set of provider fields.
2. The form accepts an API key and optionally a provider/base URL when identification is ambiguous or the provider is custom.
3. RHM performs local, non-network key-format hints first. A hint is never treated as proof of provider identity.
4. If exactly one supported provider can be identified confidently, RHM offers a single validation request to that provider. If ambiguous (for example, generic `sk-` keys), ask the user to choose the provider rather than sending the secret to multiple vendors.
5. After validation, discover the provider's model catalog where supported. Let the user choose a default model; retain a safe fallback model only when the provider's catalog endpoint is unavailable and the user explicitly supplies a model ID.
6. Save a provider profile with a stable provider ID, display name, adapter/protocol, endpoint, model list/default model, and a credential reference. The API/UI receives only redacted metadata, never the secret.
7. The chat provider/model picker refreshes immediately. New conversations use the newly selected profile; existing conversation history remains unchanged.
8. Users can test, rename, set default, rotate the key, and remove a provider. Removing a profile must not delete conversation history.

## Identification safety

- Never try a pasted key against a list of vendor endpoints. That would disclose the credential to unrelated services.
- Do not rely on a prefix alone for identity. Key formats change, and multiple providers may use similar prefixes.
- Use local format fingerprints only as hints. For ambiguous/unknown formats, request provider selection or custom endpoint details before any network request.
- Validation sends the credential only to the user-confirmed provider's official endpoint, with redirects disabled and strict timeouts.
- Never log keys, include them in exceptions, return them from APIs, or put them in SQLite/plain preferences.

## Architecture

- Flutter owns the form, progress, redacted status, model selection, and provider picker refresh.
- Android Keystore-backed secure storage owns credential persistence. Persist a provider profile containing a credential reference, not a credential value.
- Kotlin MethodChannel accepts a bounded list of profile records and secret values only for the active Python process. It must validate IDs/URLs/protocols and never echo values.
- Python owns provider validation, catalog discovery, runtime credential injection, and adapter selection. Reuse the existing Core provider/router contracts; do not create a second chat engine.
- SQLite may store non-secret provider metadata only if the Core schema requires it; secret values remain outside SQLite.
- The current `Literal["gemini", "deepseek", "openai"]` chat request constraint and hard-coded Android credential map are known blockers for arbitrary provider IDs. Replace them with validated stable IDs and a registry, while preserving an allowlist of supported adapters/protocols and preventing arbitrary local-network or private-address endpoints (SSRF).
- Initial extensible protocols: existing OpenAI-compatible Chat Completions adapter. Add other protocols only with dedicated tested adapters; do not infer protocol from a key.
- The default built-in profiles remain Gemini, DeepSeek, and OpenAI for one-tap selection, but are represented through the same registry as custom providers.

## Validation and acceptance tests

- Recognized Gemini key: one Google-only validation call, successful model discovery, key redacted.
- Recognized OpenAI key: one OpenAI-only validation call, successful model discovery, key redacted.
- Ambiguous `sk-` key: no network call until user selects a provider.
- Unknown key: no network call until user selects a built-in provider or supplies a custom endpoint.
- Invalid credentials, rate limits, timeouts, malformed catalogs, and offline mode return safe status categories; account billing limits may require an additional provider-specific diagnostic.
- Adding a validated provider updates the Chat picker without restarting the app. The current branch also supports renaming custom providers, rotating their API key only after successful model validation, and removing the profile/key while retaining conversation history. Each management operation updates the in-memory Python registry and secure-storage metadata with rollback on failure.
- App restart restores provider metadata and credentials from secure storage.
- Provider key never appears in SQLite, logs, diagnostics, HTTP responses, crash reports, or widget state.
- Custom endpoint validation rejects non-HTTPS public endpoints by default, localhost/private/link-local IPs, credentials in URLs, redirects, and unsupported protocols.
- Chat streaming and non-streaming calls route through the selected provider adapter; no implicit fallback to a different vendor.

## Delivery sequence

1. Introduce provider profile and credential-reference models plus a dynamic secure-storage repository.
2. Implement safe local key hints and the single-destination validation/catalog API.
3. Implement the Flutter add-provider flow and redacted provider cards.
4. Extend Kotlin/Python bridge and Core provider registry to support dynamic IDs and OpenAI-compatible profiles.
5. Wire live provider/model selection into Chat, add migration only if non-secret metadata must be persisted, and test upgrade compatibility.
6. Run Python, Flutter, Kotlin, and Android ARM64 CI; then test on the user's phone with a key they enter locally.

## Baseline before implementation

At the time this proposal was written, the Android app used fixed Gemini, DeepSeek, and OpenAI credential fields and a fixed credential bridge. The initial implementation in this branch replaces that add-provider flow with the first dynamic registry slice described below.

## Implemented in the PR branch

The current branch implements the first Android delivery slice:

- One API-key entry flow replaces the fixed three-field dialog for adding credentials.
- Local format hints recognize Google API keys beginning with `AIza` and OpenAI project keys beginning with `sk-proj-`. Generic `sk-` keys remain ambiguous and require explicit provider selection; the key is never tried against multiple vendors.
- Built-in Gemini, OpenAI, and DeepSeek credentials are validated through their configured model-list endpoint before the secure-storage value is replaced.
- Custom OpenAI-compatible providers can be added with a display name, API key, and HTTPS base URL. Custom profiles are limited to eight and have stable IDs.
- Credentials are stored separately in Android secure storage, passed to Python through the private Kotlin bridge, and held only in the Python process memory. Profile metadata is stored without credentials.
- Provider discovery returns a display name and model catalog. The Core ModelRouter and OpenAI-compatible adapter accept registered custom provider IDs.
- The chat and settings provider pickers show provider display names and select the first discovered model after a successful add.
- Python and Flutter tests cover registry validation, routing, bridge redaction, and the credential bridge contract.

## Current limitations / acceptance gates

- Custom providers must implement the OpenAI-compatible `GET /models` and `POST /chat/completions` protocol. Other protocols (Anthropic Messages, native Gemini API, etc.) require dedicated adapters and are not claimed as supported by this slice.
- Automatic identification is best-effort: AIza and sk-proj prefixes are hints; generic sk- keys require a provider choice. Provider selection plus a successful models request is the actual confirmation.
- Custom endpoints are restricted to HTTPS hostnames; loopback, literal IP, local suffixes, credentials in the URL, query strings, and fragments are rejected. The configuration save path performs syntax checks only, so the Android local runtime can still start while offline.
- At discovery and request time, every DNS answer must be globally routable; the selected IP is pinned for model discovery and chat while the configured hostname is retained for the HTTP Host header and TLS SNI. Redirects are disabled and HTTPX environment proxies are bypassed for this transport. This closes the previous application-level DNS-rebinding resolution gap; deployment-level egress controls remain defense in depth.
- Dynamic model catalogs are cached for 30 seconds using provider ID, endpoint and a one-way credential fingerprint; the credential itself is not placed in the cache key.
- CI and physical-device verification must pass before treating this as a release-ready feature. CI does not validate any user's live API key.

## Provider model registry contract — 2026-12-18

The Android `GET /providers` response now adds an adapter descriptor and a model-catalog record for each discovered model ID.

- Provider-level adapter features describe only what the current Android OpenAI-compatible Chat Completions adapter implements: text chat and SSE streaming are implemented; tool dispatch, structured output, vision inputs, embeddings and audio are not exposed by this adapter.
- A model-list endpoint generally returns IDs, not reliable per-model capability metadata. The registry therefore marks discovered models as `identifier_only`, leaves model-specific capabilities and context limits unknown, and does not infer support from model names.
- The existing `models: string[]` response is preserved for older clients. The new `adapter` and `model_catalog` fields are additive.
- The registry contains no API keys, authorization headers, endpoint credentials or secret-derived cache values.
- Flutter parses the additive metadata while remaining compatible with runtimes that return only the legacy fields.

This is the first Provider Gateway P0 slice, not completion of all provider integrations. The accepted Android priority is Gemini, then OpenAI, then DeepSeek; registered custom providers follow unless explicitly selected. Hard-coded Gemini model IDs were removed so routing uses the live catalog or the user's explicit model selection. Legacy turns lacking provider/model metadata are labelled `unknown` rather than assigned an invented model. Separate Gemini, OpenAI and DeepSeek adapter contract verification, timeout/cancellation behavior and live phone acceptance remain required.


## Provider-declared model metadata — 2026-12-18

The model catalog parser now preserves a bounded, allowlisted subset of fields when a provider actually returns them:

- Display name.
- Context window and maximum output tokens.
- Input/output modalities.
- Supported reasoning-effort levels and default level.
- Simple protocol-specific metadata returned under `api_capabilities`.

The registry marks these entries `provider_declared`; fields not returned remain unknown. Catalogs that return only IDs remain `identifier_only`. Model metadata is never inferred from model-name strings.

**Important boundary:** provider-declared model metadata is informational. It does not change the Android adapter contract or authorize an operation. The current RHM Android adapter still implements text Chat Completions and SSE streaming only; tool dispatch, structured output, vision, embeddings and audio remain unimplemented in this adapter.

Current official references reviewed for this decision:

- DeepSeek model-list API: https://api-docs.deepseek.com/api/list-models/ — documents model IDs, display names, context/output limits, modalities, effort levels and protocol capability metadata.
- DeepSeek Chat Completions API: https://api-docs.deepseek.com/api/create-chat-completion/ — documents `POST /chat/completions` and SSE streaming.
- Google Gemini OpenAI compatibility: https://docs.cloud.google.com/gemini/platform/models/start/openai — describes using OpenAI-compatible Chat Completions with Gemini.
- OpenAI Chat Completions: https://developers.openai.com/api/reference/chat-completions/overview/ — the endpoint remains documented; OpenAI recommends evaluating Responses API for new integrations. RHM does not silently equate the Responses and Chat Completions protocols.

The Android model picker displays provider-declared display names, context/output limits and modalities where available, alongside an explicit note that those declarations do not imply current RHM adapter support.

## Provider selection and fallback contract — 2026-12-18

- Default Android provider priority is Gemini → OpenAI → DeepSeek.
- When no model is explicitly selected, routing chooses one model ID from the first eligible provider. It does not silently try alternate models after a failure.
- Cross-provider fallback is only available when both the individual chat request and the application policy explicitly enable it.
- A selected provider/model failure is surfaced as an error by default; RHM does not switch to another billable service without opt-in.
- Explicit provider fallback is now supported only when both the individual chat request and the app setting `rhm_cloud_fallback_enabled` are true; otherwise exactly one provider/model route is returned.

- Android provider catalog discovery uses a bounded mobile-friendly HTTP timeout (5s connect / 10s read / 5s write / 5s pool). Only successful catalogs are cached for 30 seconds; timeout, authentication and network failures are not cached for the full TTL so a repaired connection or rotated key can be retried immediately.
- Android Settings exposes an explicit “allow alternate cloud provider” switch. It is off by default, is stored through secure storage, and is applied to the running Python process through the private Kotlin bridge. Each chat request separately records the same opt-in so a retry after process death preserves the original routing/idempotency contract.
- When the selected provider is unavailable during discovery, the router may use available alternatives only when both the saved app policy and the individual request explicitly enable fallback. It never silently changes provider by default.


## Local API-key format hints — 2026-12-19

The Android onboarding flow keeps local prefix recognition deliberately narrow and testable in `mobile/lib/provider_key_detection.dart`:

- `AIza` is a Gemini-like format hint; it does not authenticate the credential.
- `sk-proj-` is an OpenAI project-key format hint; it does not authenticate the credential.
- Generic `sk-`, DeepSeek-like unknown formats and all other unknown strings remain ambiguous and require the user to select the provider.
- Prefix matching is case-sensitive and trims surrounding whitespace only.
- The selected/hinted provider is contacted once for its own model-catalog validation. Never probe the same secret against multiple vendor endpoints.

Pure Dart tests cover the recognized hints, generic/unknown formats, case sensitivity and whitespace. PR [#48](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/48) merged the helper and tests; exact-head CI [#50465580412](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465580412) passed. PR [#50](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/50) also merged a regression test proving that Android provider discovery/routing is cloud-only and does not invoke local Ollama discovery; exact-head CI [#50466730747](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50466730747) passed. These are automated checks, not proof of live credentials or phone acceptance.
