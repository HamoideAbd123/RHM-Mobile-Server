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
5. Publishes `app-release.apk` and `app-release.apk.sha256` as a stable GitHub Release.

The updater ignores drafts and prereleases and requires those exact asset names. A workflow existing in the repository does not mean a stable release has been published. Verify the current release page and assets before claiming an update is available.

## Required protected signing secrets

The workflow expects:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

Never commit the keystore, `key.properties`, passwords or base64-encoded key material. Do not create a new signing identity merely because an existing key is unavailable. First verify the production APK currently installed on the target phone and preserve its signing certificate lineage.

## Integrity and authenticity

The updater obtains the APK and its SHA-256 sidecar from the same GitHub Release. SHA-256 detects corruption or mismatch but does not independently authenticate the publisher because both files share the same release trust boundary. APK signing and Android's signer-compatibility check provide the application authenticity/update control. Independently signed release-manifest metadata remains a future hardening item.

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
6. Verify the stable GitHub Release and both APK/checksum assets.
7. Let the app discover the release; the user reviews release notes and confirms installation in Android's installer.

Do not promise silent installation, exact background execution times, or guaranteed installation while the device is in battery-restricted background mode.


## Signed-manifest hardening candidate — PR #29

The merged main-branch updater currently performs strict release/asset validation, streamed and resumable APK download, SHA-256 integrity checking and installer handoff. SHA-256 and APK/checksum assets downloaded from the same GitHub Release are not, by themselves, independent publisher authentication.

PR [#29](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/29) adds a candidate release-authenticity layer:

1. The release workflow generates `app-release.manifest.json` with exact schema/version/tag/package/APK filename/size/SHA-256 fields.
2. The manifest is signed with a detached RSA/SHA-256 signature using the same protected production signing identity used for the APK.
3. The Android updater downloads the bounded manifest and signature, checks asset origins/sizes, verifies schema, tag, version, package ID, APK size and digest, and asks the native verifier to validate the detached signature using the candidate APK signing certificate.
4. Before opening Android's package installer, Kotlin PackageManager checks the candidate package ID and signing lineage against the currently installed package; verification fails closed if it cannot establish compatibility.
5. The APK is deleted when manifest/signature verification fails; the installer is not opened.

**Current status:** PR #29 is still an unmerged candidate. Exact-head CI #1042 is running on the current candidate head. Earlier failed CI attempts on stale heads exposed and fixed malformed Dart placement and an explicit `dart:typed_data` import for `BytesBuilder`; only the latest exact-head CI can establish build/test status.

This mechanism is not yet a production guarantee. Before publishing a stable tag, verify that the release workflow can access the user's existing protected keystore secrets, that the manifest signature verifies on the target Huawei Android device, that the APK signer lineage matches the existing installed production build, and that update-in-place preserves SQLite, local files, provider keys and preferences. Do not generate or rotate signing keys to work around missing secrets.

The final Android package installer still requires user approval on normal devices; the updater does not silently install or bypass PackageManager.
