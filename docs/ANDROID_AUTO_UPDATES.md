# RHM Android automatic updates

## Runtime behavior

The updater discovers stable releases directly from the fixed GitHub Releases endpoint for `HamoideAbd123/RHM-Mobile-Server`. Discovery is independent of the embedded FastAPI server and does not send a local API token, device credential or AI-provider key.

The current client supports:

- A check on app launch and foreground/resume checks at the configured interval.
- A best-effort WorkManager check about every 12 hours when network connectivity is available. Android battery and network policy may defer it; this is not an exact alarm.
- An in-app update prompt and a dedicated local notification for a newly discovered stable version.
- Strict release tag, release-page, asset-name, HTTPS-origin and size validation.
- Streamed APK download to app-private temporary storage with progress, explicit cancellation and HTTP Range resume when the server supports it.
- APK ZIP-header and SHA-256 verification before the APK is handed to Android's package installer.
- A user-controlled automatic-check preference; disabling it prevents automatic foreground/background checks while a manual check remains available.

## Installation boundary

The updater does not install silently. It opens Android's package installer after verification, and the user confirms installation. Android enforces package and signer compatibility with an existing installation. On Android 8 and later, the user may need to allow RHM to install unknown apps in Android settings.

A debug APK uses `com.rhm.rhm_mobile.debug`; the production app uses `com.rhm.rhm_mobile`. They are separate Android applications, and their private app data is not automatically transferred between them.

## Production release workflow

The workflow at `.github/workflows/mobile-release.yml` runs for version tags such as `v0.1.14`. It:

1. Checks that the tag matches the version name in `mobile/pubspec.yaml`.
2. Builds the app and runs Flutter and Kotlin checks.
3. Requires the persistent signing secrets and signs the production package `com.rhm.rhm_mobile`.
4. Verifies APK package identity and signature.
5. Generates a canonical release manifest binding platform, ABI, channel, minimum supported version, dependencies, package ID, tag, version and the exact APK name/size/SHA-256.
6. Signs the exact manifest bytes with the persistent production APK signing identity.
7. Creates a draft Release, uploads the APK, SHA-256 sidecar, JSON manifest and detached signature, then publishes only after all four assets upload successfully. Tags must point to a commit already contained in `main`; existing Releases/assets are not overwritten.

The updater ignores drafts and prereleases and requires the exact four production assets: `app-release.apk`, `app-release.apk.sha256`, `app-release.manifest.json` and `app-release.manifest.json.sig`. A workflow existing in the repository does not mean a stable release has been published. Verify the current release page and all assets before claiming an update is available.

## Required protected signing secrets

The workflow expects:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Never commit the keystore, `key.properties`, passwords or base64-encoded key material. Do not create a new signing identity merely because an existing key is unavailable. First verify the production APK currently installed on the target phone and preserve its signing certificate lineage.

## Integrity and authenticity

The SHA-256 sidecar checks byte integrity but does not independently authenticate the publisher. The signed release manifest adds publisher authentication for release metadata; Android verifies the detached signature using the certificate embedded in the candidate APK, then checks that the candidate package and signer lineage can update the installed production app. These checks are complementary: the APK hash binds the exact bytes, the manifest signature authenticates the release metadata, and PackageManager enforces install compatibility.

## Optional Wi-Fi-only APK download guard

The Update Center provides a persisted **Download APK over Wi-Fi only** preference. When enabled, RHM asks the Android host to confirm that the active network advertises the Wi-Fi transport before requesting the APK checksum/download sequence. It checks again before accepting the first APK data chunk and at least once per approximately 1 MiB of received APK data, and again before fetching the signed manifest. If Android cannot confirm active Wi-Fi, the updater stops accepting APK chunks, retains only the resumable partial file and does not pass an APK to the installer.

This is a fail-closed application guard, not an OS-level network binding. Network transitions can occur while bytes are already in flight; the user-facing text explicitly discloses that data already in transit at the moment of a network change may still arrive before the next check. The guard applies to the APK download, not the small background release-metadata poll. WorkManager continues to use its connected-network constraint for that metadata notification task; it never starts an APK install in the background.

The Android manifest declares `ACCESS_NETWORK_STATE`; Android does not prompt the user for this normal permission. Missing plugin/native capability or an unknown network state is treated as “Wi-Fi not confirmed”. A VPN or unusual transport configuration may therefore fail closed instead of being assumed to be Wi-Fi.

## Device acceptance still required

- Wi-Fi loss and HTTP Range resume on the target phone.
- A bad or mismatching checksum is rejected and the incomplete APK is deleted.
- Installer handoff and required unknown-app install permission.
- Update-in-place from an existing production APK with the same package ID and signer.
- Preservation of SQLite, local file blobs, secure-storage provider keys and user preferences.
- Behavior when storage is low, the app is backgrounded, Android defers WorkManager or the process is killed.

## Publishing a release safely

1. Complete the release checklist in [RELEASE_AND_SIGNING.md](RELEASE_AND_SIGNING.md).
2. Increment `version:` in `mobile/pubspec.yaml` (including the Android build number after `+`).
3. Merge the reviewed source and ensure exact-commit CI passes.
4. Confirm the protected signing workflow has the original production keystore and expected signer fingerprint.
5. Create and push the matching `vX.Y.Z` tag only after physical-device acceptance.
6. Verify the stable GitHub Release and all four required assets: `app-release.apk`, `app-release.apk.sha256`, `app-release.manifest.json`, and `app-release.manifest.json.sig`.
7. Let the app discover the release; the user reviews release notes and confirms installation in Android's installer.

Do not promise silent installation, exact background execution times, or guaranteed installation while the device is in battery-restricted background mode.


## Signed-manifest hardening — merged in PR #44

The signed-updater implementation was merged through [PR #44](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44), replacing the stale PR #29/#42 candidates.

The manifest binds:
- Schema version, Android platform, `arm64-v8a` ABI and Stable channel.
- Minimum supported app version and explicit dependency list.
- Production package ID, release tag and semantic version.
- Exact APK filename, byte size and SHA-256 digest.

The release workflow signs the exact canonical JSON manifest bytes with a detached RSA/SHA-256 signature using the same protected production signing identity that signs the APK. The Android updater verifies the signature against the candidate APK's embedded X.509 certificate, validates package/version/platform/ABI/channel/dependencies/hash/size, then separately asks Android PackageManager to verify signer-lineage compatibility with the installed production package before opening the installer.

Download hardening now validates every HTTPS redirect target against the explicit GitHub asset-host allowlist before making the next request; it does not delegate redirect chains to the HTTP client. Checksum, manifest and signature responses are bounded and cancellable. APK streaming has a 45-second idle timeout, explicit cancellation, progress and HTTP Range resume; a transport failure preserves only the partial file so a verified retry can continue. Failed checksum, manifest or signature validation prevents installer handoff and removes the completed staged APK.

**Merged verification on 2026-12-19:** PR #44 was merged after exact-head CI [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) passed, including redirect-chain allowlist tests (with nonstandard-port rejection), host tests, manifest/JKS/PKCS12 signing, Flutter, Kotlin, ARM64 Debug APK, package identity and artifact upload. The current main commit also passed [main CI #50470054598](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50470054598).

**Production release remains blocked** until independent source/security review, confirmation that the protected Actions secrets contain the original production keystore, and a physical update-in-place test on the target phone. The test must preserve SQLite, local file blobs, secure provider credentials and preferences. Do not generate or rotate signing keys to work around missing secrets. The user must still approve Android's package installer; silent installation is not supported.
