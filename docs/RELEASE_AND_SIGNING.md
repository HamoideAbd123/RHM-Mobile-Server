# Android releases and signing continuity

**Review date:** 2026-12-18  
**Main application version:** `0.1.14+15` (`mobile/pubspec.yaml`)  
**Production application ID:** `com.rhm.rhm_mobile`  
**CI debug application ID:** `com.rhm.rhm_mobile.debug`

## Current release state

The public mobile CI workflow builds an ARM64 **debug** APK and verifies that it uses the separate debug package ID. A debug artifact is not a production release and must not be installed as an update over the production package.

The repository contains a production release workflow at `.github/workflows/mobile-release.yml`. It triggers on a matching `vMAJOR.MINOR.PATCH` tag, requires four Actions secrets, builds the ARM64 release, verifies package identity and APK signature, then publishes `app-release.apk` and `app-release.apk.sha256`.

A workflow definition is not proof that a release has been published. At the latest documented verification on 2026-12-18, no stable release asset set had been verified. Before distributing an APK, check the actual GitHub Release, its tag, both expected assets, APK package ID and signer certificate.

## Signing continuity is mandatory

Android updates to an existing installation require the same application identity and a compatible signing certificate/signing lineage. A different keystore can make an update fail, even when the APK contents are otherwise valid.

- Preserve the original production keystore and its backup.
- Never generate a replacement key merely to make CI pass or publish a first release without checking the installed app's signer.
- Never use the debug key for a production release.
- Verify the signer SHA-256 fingerprint against a trusted production APK or trusted recorded fingerprint before the first production install/update.
- Keep keystore bytes and passwords in protected GitHub Actions secrets or the approved private signing workflow only.
- Never paste signing material into chat, issues, pull requests, commits, logs or downloadable artifacts.

## Release workflow secrets

The public repository's production workflow expects:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

The secret values are not readable through repository source inspection; their existence and validity must be verified by a repository administrator through GitHub Actions settings and a controlled release run.

Do not copy the keystore into this public repository. If the existing production identity is held by a separate private signing workflow, keep that workflow private and grant it only the permissions needed to build and publish the reviewed mobile source.

## CI and package identities

- Public mobile CI runs signing-configuration checks, Python/FastAPI/SQLite tests, Flutter tests and analysis, Kotlin tests, and Android ARM64 debug packaging.
- The debug package must be exactly `com.rhm.rhm_mobile.debug`.
- The production package must be exactly `com.rhm.rhm_mobile`.
- A successful debug CI artifact proves that the debug app builds; it does not prove production signing credentials are configured, a stable release exists, or an installed production app can be updated in place.

## Independent app updater

The app updater reads stable release metadata from the fixed public repository `HamoideAbd123/RHM-Mobile-Server`. Discovery does not depend on the embedded FastAPI server, local bearer token or AI-provider credentials.

The updater accepts a stable semantic-version release with exactly the expected `app-release.apk` and `app-release.apk.sha256` assets. It validates trusted release and asset URLs, enforces size bounds, streams the APK to app-private temporary storage, supports HTTP Range resume, validates the APK ZIP header and checks SHA-256 before handing the file to Android's installer.

SHA-256 detects accidental or malicious file mismatch only when the expected digest is trusted. Because the checksum is delivered from the same release source, it does not independently authenticate the publisher. APK signing-certificate continuity remains the Android authenticity and update-compatibility control. A future signed release manifest is a separate hardening item.

Android displays its package installer and requires user approval on ordinary personal devices. RHM does not silently install or replace itself. The Update Center also offers an optional Wi-Fi-only APK download guard; it checks the active Android network before and during APK transfer and fails closed when Wi-Fi cannot be confirmed. This is an application-level guard, not OS-level network binding, and a small amount of data already in flight may arrive before a network change is detected.

## Release checklist

1. Verify the currently installed production package ID and signer fingerprint from a trusted APK/device record.
2. Confirm the original long-lived production keystore is available in its protected location and has a secure backup.
3. Confirm the four required release secrets are configured in the authorized workflow.
4. Increase the app version and Android build number in `mobile/pubspec.yaml`.
5. Review and merge the source change; run tests and analysis on the exact release commit.
6. Create a matching protected `vX.Y.Z` tag only after device acceptance.
7. Verify the produced APK has package ID `com.rhm.rhm_mobile` and the expected signer fingerprint.
8. Verify the GitHub Release contains both expected assets and that the checksum matches the APK.
9. On a test device, update an existing installation and verify SQLite, local files, secure-stored provider keys and preferences are preserved.
10. Record the release tag, commit, signer fingerprint, APK SHA-256 and device acceptance result without recording any secret.

## First-install and debug migration note

The debug app `com.rhm.rhm_mobile.debug` is a different Android application from `com.rhm.rhm_mobile`. Installing production alongside debug does not automatically transfer the debug app's private SQLite database or secure storage. Plan a verified export/import or keep the two installations separate. Once production is installed, subsequent updates require the same production package ID and signing identity.
