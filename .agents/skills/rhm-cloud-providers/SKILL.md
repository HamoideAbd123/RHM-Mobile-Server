---
name: rhm-cloud-providers
description: Integrate and secure cloud LLM providers in RHM while preserving Core routing and protecting Android credentials.
---

# RHM Cloud Providers

Use for Gemini, DeepSeek, OpenAI, model routing, provider configuration, credential storage, and provider tests.

## Provider architecture
- Reuse pinned Core provider adapters and ModelRouter; do not create a separate provider-routing system in Flutter.
- Android runtime is cloud-provider-only. Disable Ollama, local model discovery, and local inference.
- Enable providers intentionally; do not silently change selected provider/model or fallback policy.
- Keep provider configuration behind the Python service boundary.

## Credential security
- Never hardcode API keys or commit them to source, tests, fixtures, CI logs, crash reports, or docs.
- Never store provider keys in SQLite, ordinary preferences, Flutter state, API responses, or diagnostics.
- Use Android Keystore-backed encryption through the secure-storage boundary. Decrypt only when needed and pass secrets only into the running Python process through a narrow interface.
- Redact authorization headers, keys, and sensitive payloads from logs and exceptions.
- Never send credentials to analytics or unrelated services.

## Reliability and cost controls
- Apply timeouts, bounded retries, cancellation, and safe handling of rate limits/provider outages.
- Do not retry non-idempotent operations blindly.
- Make provider/model selection and fallback observable without exposing secrets.
- Keep CI tests offline and deterministic with mocked adapters; never require live credentials.

## Validation
Test missing/invalid credentials, key redaction, timeout, rate limiting, network failure, cancellation, fallback, and mocked success. Verify Android cloud-only configuration cannot select local Ollama.
