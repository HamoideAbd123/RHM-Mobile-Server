# RHM Android automatic updates

## Runtime behavior in main

The updater discovers stable releases directly from the fixed GitHub Releases endpoint for `HamoideAbd123/RHM-Mobile-Server`. Discovery is independent of embedded FastAPI and does not send the local API token, device credentials or AI-provider key.

Main currently supports:

- A check on app launch and foreground/resume checks at the configured interval.
- A best-effort WorkManager check about every 12 hours when connectivity is available. Android policy may defer it; this is not an exact alarm.
- An in-app update prompt and local notification for a newly discovered stable version.
- Release tag, release page, asset name, HTTPS origin and size validation.
- Streamed APK download to app-private temporary storage with progress, explicit cancellation and HTTP Range resume when supported.
- APK ZIP-header and SHA-256 verification before handing the APK to Android's package installer.
- User-controlled automatic-check preference; disabling it prevents automatic foreground/background checks while a manual check remains available.

## Candidate security hardening — PR #29

PR [#29](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/29) is open and is not yet part of main. It adds a stronger release-authentication design:

1. A canonical JSON manifest binds the semantic version, tag name, production package ID, APK asset name, byte size and SHA-256 digest.
2. The release workflow signs the exact manifest bytes with the same protected private-key alias used for the production APK.
3. Android verifies the detached RSA/SHA-256 signature using the X.509 certificate embedded in the candidate APK.
4. The client verifies the strict manifest schema and matches its version/tag/package/size/digest to GitHub release metadata and the downloaded APK.
5. A separate Android PackageManager preflight checks candidate package ID and signer continuity with the currently installed production app.
6. The client refuses installer handoff when manifest/signature/signer verification is missing, malformed or mismatched.

The candidate exact-head CI #1042 is running after a Flutter analyzer duplicate-import fix. The preceding CI #1036 passed all Flutter tests but failed analysis on a duplicated `dart:typed_data` import; that duplicate has been removed. Do not treat the candidate manifest as merged or published until exact-head CI, code review and protected signing-workflow validation pass.

## Installation boundary

The updater does not install silently. It opens Android's package installer after verification, and the user confirms installation. Android enforces package and signer compatibility with an existing installation. On Android 8 and later, the user may need to allow RHM to install unknown apps in Android settings.

A debug APK uses `com.rhm.rhm_mobile.debug`; the production app uses `com.rhm.rhm_mobile`. They are separate Android applications, and their private app data is not automatically transferred.

## Production release workflow and secrets

The workflow expects the protected GitHub Actions secrets:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

The values are not readable through repository source inspection. Their existence and validity must be checked by an authorized repository administrator and a controlled release run. Never commit the keystore, `key.properties`, passwords or base64-encoded key material. Do not create a replacement signing identity merely because the existing key is unavailable.

## Device acceptance still required

- Wi-Fi loss and HTTP Range resume on the target phone.
- A bad checksum, altered manifest or invalid signature is rejected and the incomplete APK is deleted.
- Candidate signer mismatch is rejected before installer handoff.
- Installer approval and unknown-app installation permission.
- Update-in-place from an existing production APK with the same package ID and compatible signer lineage.
- Preservation of SQLite, local file blobs, secure-storage provider keys and user preferences.
- Low storage, backgrounding, process death and WorkManager deferral behavior.

## Publishing a release safely

1. Complete [RELEASE_AND_SIGNING.md](RELEASE_AND_SIGNING.md).
2. Increment `version:` in `mobile/pubspec.yaml` including the Android build number after `+`.
3. Merge reviewed source and ensure exact-commit CI passes.
4. Confirm the protected workflow has the original production keystore and expected signer fingerprint.
5. Create/push the matching `vX.Y.Z` tag only after physical-device acceptance.
6. Verify the stable release assets: APK, checksum, canonical manifest and detached signature.
7. Let the app discover the release; the user reviews release notes and confirms installation in Android's installer.

Do not promise silent installation, exact background execution times, or guaranteed installation while Android is battery-restricting the app.
