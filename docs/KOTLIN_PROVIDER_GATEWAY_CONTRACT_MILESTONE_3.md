# Kotlin Provider Gateway Contract — Milestone 3

**Status:** contract implementation pushed; CI verification pending.  
**Branch:** `feature/kotlin-provider-gateway-contract`  
**Base:** `feature/kotlin-runtime-service-registry`

## Included

- Provider IDs for Gemini, OpenAI, DeepSeek and Ollama.
- Model-level capability metadata: chat, streaming, tool calling, structured output, vision, embeddings, audio input and audio output.
- Provider-neutral message, request, response and token-usage data models.
- Normalized safe provider error categories.
- Adapter and Gateway interfaces with suspendable completion and streaming.
- Explicit provider selection only; no automatic provider fallback or hidden model substitution.
- Request/response consistency validation.
- Contract tests using fake adapters only.

## Security and policy boundaries

- No API keys, provider credentials, real HTTP clients or live API calls are included.
- Adapter implementations must normalize transport failures and must not expose response bodies or credential values.
- Coroutine cancellation must propagate; adapters must not convert cancellation into an ordinary provider error.
- Capabilities are model-specific, not inferred from provider brand.
- This contract does not decide routing priority, price policy, privacy policy, or fallback consent.
- The existing Python Core remains unchanged and continues to serve the current application.

## Deliberate non-goals

- No concrete Gemini/OpenAI/DeepSeek/Ollama adapters.
- No Android Keystore credential implementation yet.
- No registration of a live provider service in the runtime registry.
- No chat history, database, memory, agent, MCP, or UI integration.
- No database migration or Termux behavior change.

## Validation gates

- [ ] Kotlin JVM contract tests pass.
- [ ] Flutter tests and static analysis pass.
- [ ] Android ARM64 debug APK builds.
- [ ] No provider network calls or secrets in CI.
- [ ] Review verifies cancellation propagation and safe error metadata.

## Next implementation slice

After this contract passes CI, implement one mockable transport adapter boundary and Android secure-credential-store interface. Only then add a single provider adapter behind explicit configuration. Do not enable provider selection or fallback until routing policy has been reconciled with the current Python Core behavior.
