# Security policy

## Never commit

- `.env` or environment dumps.
- RHM bearer tokens, model-provider keys, GitHub tokens, cookies or authorization headers.
- Android keystores, private keys, key passwords or `key.properties`.
- Production database files, user conversations, memory exports or personal backups.
- Device-local paths or account-specific configuration copied from private operational notes.

## Mobile client rules

- Use Android Keystore-backed secure storage for the app bearer token and model-provider API keys. Provider credentials remain on the user's device and are passed only to the embedded Python process through the narrow, private Kotlin bridge when the runtime is active.
- Keep GitHub release-signing credentials (production keystore and passwords) in protected GitHub Actions secrets; never ship them in the APK or store them in the app.
- Do not place any secret in Dart constants, assets, Gradle files, manifest metadata, ordinary preferences, SQLite, backup archives, API responses or build logs.
- Disable Android Auto Backup for protected credential state. The explicit `.rhmbak` export intentionally excludes provider keys and app bearer tokens.
- Disable redirect following on authenticated API requests so the bearer token is not forwarded to another host.
- Keep loopback-only HTTP separate from any future remote profile.
- Treat API responses, tool outputs and model-generated text as untrusted input.

## Runtime rules

- Kotlin runtime control must accept only fixed, reviewed operations; never expose an arbitrary shell interface.
- Start, stop, restart and diagnostic actions must be explicit and auditable.
- Redact secret values and sensitive prompt content from logs.
- Preserve user data during app updates. Database reset and destructive repair require explicit user approval and verified backups.
- A runtime health indicator must represent a successful authenticated health check, not merely a live process.

## Public repository rules

- Review generated artifacts before uploading them.
- Do not publish unsigned/debug builds as production updates.
- Preserve the existing Android application ID and signing identity for in-place updates.
- A public repository does not imply an open-source license; add a license only after making that decision.


## Current Android embedded runtime boundary

- Kotlin owns the Android app lifecycle and starts/stops the embedded CPython runtime through the in-process Chaquopy integration.
- The runtime hosts FastAPI on `127.0.0.1`, stores SQLite and local file blobs in app-private storage, and runs only while the app/runtime is in use.
- The current `mobile/android/AndroidManifest.xml.template` requests INTERNET, RECORD_AUDIO, POST_NOTIFICATIONS and REQUEST_INSTALL_PACKAGES. It does **not** request `com.termux.permission.RUN_COMMAND`, declare a Termux bridge, or provide a boot-persistent server service.
- The embedded Python runtime explicitly states that it is not registered as a boot service. Do not describe the current app as a Termux/PRoot/Debian integration or tell users they must enable Termux external apps.
- Historical Termux supervisor/health-monitor instructions from an older architecture are not part of the current Android target. They must not be copied into the APK or made prerequisites for RHM Mobile.
- Do not add arbitrary shell/command execution, root, stealth or Android security bypasses.
- The CI debug APK has a distinct `.debug` application ID and must not be treated as a release update.
