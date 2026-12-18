# Android releases and signing continuity

**Review date:** 2026-12-18  
**Main SHA:** `5133a06ae4967de435cd563ad5e3624d824f7f44`  
**Main application version:** `0.1.14+15`  
**Production application ID:** `com.rhm.rhm_mobile`  
**CI debug application ID:** `com.rhm.rhm_mobile.debug`

## Current release state

Main's public mobile CI builds an ARM64 **debug** APK and verifies that it uses the separate debug package ID. A debug artifact is not a production release and must not be installed as an update over the production package.

The repository contains a production release workflow. Main still uses APK plus SHA-256 assets. There is no verified stable production release with an APK, checksum and independently signed release manifest in the public release endpoint. PR #29 proposes manifest signing and installed-signer preflight but is not yet merged.

## Signing continuity is mandatory

Android updates to an existing installation require the same application identity and a compatible signing certificate/signing lineage. A different keystore can make an update fail even when the APK contents are otherwise valid.

- Preserve the original production keystore and a secure backup.
- Never generate a replacement key merely to make CI pass or publish a first release without checking the installed app's signer.
- Never use the debug key for a production release.
- Verify the signer SHA-256 fingerprint against a trusted production APK or trusted recorded fingerprint before first production installation/update.
- Keep keystore bytes and passwords in protected GitHub Actions secrets or the approved private signing workflow only.
- Never paste signing material into chat, issues, pull requests, commits, logs or downloadable artifacts.

## Release workflow secrets

The production workflow expects:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

The secret values are not readable through repository source inspection; their existence and validity must be checked by an authorized repository administrator through GitHub Actions settings and a controlled release run.

## PR #29 — candidate signed release manifest

PR [#29](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/29) adds:

- A canonical JSON manifest binding schema version, semantic version, Git tag, production package ID, APK asset name, byte size and SHA-256.
- A detached `SHA256withRSA` signature generated with the same protected private-key alias as the production APK.
- Support for loading the existing PKCS12 or JKS keystore without exporting the private key.
- Signature self-verification in the release runner before publishing the manifest and signature as release assets.
- On-device verification of the detached signature using the certificate embedded in the candidate APK.
- Package ID and signing-lineage compatibility checks against the installed app before Android's installer is opened.
- Fail-closed behavior when the manifest, signature, package or signer does not match.

Exact-head CI #1042 is running on head `5555874` after a duplicate-import fix. Do not describe these controls as merged until PR #29 passes exact-head validation and is accepted.

## CI and package identities

- Public mobile CI runs Python/FastAPI/SQLite, Flutter tests and analysis, Kotlin tests, ARM64 Python wheel and Android ARM64 Debug packaging.
- Debug package must be `com.rhm.rhm_mobile.debug`.
- Production package must be `com.rhm.rhm_mobile`.
- A successful Debug CI artifact proves only that the Debug app builds. It does not prove production signing credentials are configured, a stable release exists or the installed production app can be updated in place.

## Device release checklist

1. Verify the currently installed production package ID and signer fingerprint from a trusted APK/device record.
2. Confirm the original long-lived production keystore is available in its protected location and has a secure backup.
3. Confirm the four required release secrets are configured in the authorized workflow.
4. Increment the app version and Android build number in `mobile/pubspec.yaml`.
5. Review and merge the source change; run tests and analysis on the exact release commit.
6. Create a matching protected `vX.Y.Z` tag only after device acceptance.
7. Verify the produced APK has package ID `com.rhm.rhm_mobile` and the expected signer fingerprint.
8. Verify the stable GitHub Release contains APK/checksum and, after PR #29 is merged, signed manifest/signature assets.
9. On a test device, update an existing production installation and verify SQLite, local files, secure-stored provider keys and preferences are preserved.
10. Record the release tag, commit, signer fingerprint, APK SHA-256 and device acceptance result without recording any secret.

## First-install and Debug migration note

The debug app `com.rhm.rhm_mobile.debug` is a different Android application from `com.rhm.rhm_mobile`. Installing Production alongside Debug does not automatically transfer Debug app data or secure storage. Plan a verified export/import or keep the two installations separate. Subsequent Production updates require the same production package ID and compatible signer identity.
