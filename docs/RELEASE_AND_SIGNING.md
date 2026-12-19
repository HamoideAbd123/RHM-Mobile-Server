# Android releases and signing continuity

**Review date:** 2026-12-19  
**Main application version:** `0.1.14+15` (`mobile/pubspec.yaml`)  
**Production application ID:** `com.rhm.rhm_mobile`  
**CI debug application ID:** `com.rhm.rhm_mobile.debug`

## Current release state

The public mobile CI workflow builds an ARM64 **debug** APK and verifies that it uses the separate debug package ID. A debug artifact is not a production release and must not be installed as an update over the production package.

The repository contains a production release workflow at `.github/workflows/mobile-release.yml`. It triggers on a matching `vMAJOR.MINOR.PATCH` tag whose commit is already contained in `main`, requires the four protected Actions signing secrets, builds the ARM64 production APK, verifies package identity and APK signature, creates a canonical release manifest binding package/platform/ABI/channel/version/minimum version and APK name/size/SHA-256, and signs the exact manifest bytes with the same production APK signing identity. It uploads four assets: `app-release.apk`, `app-release.apk.sha256`, `app-release.manifest.json` and `app-release.manifest.json.sig`, publishing the release only after all assets upload successfully.

A workflow definition is not proof that a release has been published. The repository's GitHub Releases API currently returns `404` for `/releases/latest`; the observed release list contains only a draft prerelease with no assets. There is therefore no published stable release that the app updater can currently discover. No production signing-secrets validity has been verified in this review. Before distributing an APK, check the actual GitHub Release, its tag, all four required assets, APK package ID and signer certificate. The current app version remains `0.1.14+15`; no production tag or version bump is created by this documentation review.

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

The updater accepts a stable semantic-version release with exactly four required assets: `app-release.apk`, `app-release.apk.sha256`, `app-release.manifest.json` and `app-release.manifest.json.sig`. It validates the fixed GitHub release/asset URLs and every HTTPS redirect hop against an explicit GitHub asset-host allowlist before contacting the next host. Responses are bounded; the APK streams to app-private temporary storage with progress, cancellation and HTTP Range resume. The updater checks the APK ZIP header and exact size, verifies SHA-256, validates the canonical manifest's schema/package/platform/ABI/channel/version/minimum-version/dependency/hash/size fields, then asks Android's native layer to verify the detached RSA/SHA-256 manifest signature using the X.509 certificate embedded in the candidate APK. Before installer handoff it separately checks that the candidate package/signing lineage is compatible with the installed production app. Android PackageManager remains the final installation authority.

SHA-256 detects byte mismatch but does not independently authenticate a publisher when the digest is delivered from the same release source. The merged PR [#44](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/44) adds a detached signed release manifest: the exact APK bytes are bound by the manifest digest and size, and the manifest signature is checked against the candidate APK's embedded X.509 signing certificate. The updater then separately checks candidate-to-installed signing-lineage compatibility before opening Android's installer. The signature is therefore rooted in the APK certificate, while PackageManager enforces the actual update compatibility; these checks do not prove that the protected production keystore secrets are correctly configured or that a release has been published. Exact-head CI [#50465011772](https://github.com/HamoideAbd123/RHM-Mobile-Server/actions/runs/50465011772) passed the merged updater test/build workflow.

Android displays its package installer and requires user approval on ordinary personal devices. RHM does not silently install or replace itself. The Update Center also offers an optional Wi-Fi-only APK download guard; it checks the active Android network before and during APK transfer and fails closed when Wi-Fi cannot be confirmed. This is an application-level guard, not OS-level network binding, and a small amount of data already in flight may arrive before a network change is detected.

## Release checklist

1. Verify the currently installed production package ID and signer fingerprint from a trusted APK/device record.
2. Confirm the original long-lived production keystore is available in its protected location and has a secure backup.
3. Confirm the four required release secrets are configured in the authorized workflow.
4. Increase the app version and Android build number in `mobile/pubspec.yaml`.
5. Review and merge the source change; run tests and analysis on the exact release commit.
6. Create a matching protected `vX.Y.Z` tag only after device acceptance.
7. Verify the produced APK has package ID `com.rhm.rhm_mobile` and the expected signer fingerprint.
8. Verify the GitHub Release contains all four assets (`app-release.apk`, checksum, signed manifest and detached signature); confirm the manifest signature, APK hash/size and signer fingerprint.
9. On a test device, update an existing installation and verify SQLite, local files, secure-stored provider keys and preferences are preserved.
10. Record the release tag, commit, signer fingerprint, APK SHA-256 and device acceptance result without recording any secret.

## First-install and debug migration note

The debug app `com.rhm.rhm_mobile.debug` is a different Android application from `com.rhm.rhm_mobile`. Installing production alongside debug does not automatically transfer the debug app's private SQLite database or secure storage. Plan a verified export/import or keep the two installations separate. Once production is installed, subsequent updates require the same production package ID and signing identity.


## Source-level updater review — 2026-12-19

A source-level review of `mobile/lib/update_service.dart`, `mobile/android/kotlin/MainActivity.kt.template`, `mobile/test/update_service_test.dart`, `.github/workflows/mobile-release.yml`, and the manifest tooling found the following security sequence:

1. The release API is fixed to this repository and receives no app bearer token or provider credential. Only a stable, non-draft, non-prerelease semantic-version release is accepted.
2. Asset names, original GitHub paths, HTTPS scheme, port 443, host, duplicates and maximum sizes are validated.
3. Redirects are handled manually, with each next target checked against the explicit GitHub asset-host allowlist before the request is made. Per-request automatic redirect following is disabled.
4. The downloaded APK size, ZIP header and SHA-256 are verified. The bounded manifest is parsed with strict root and APK keys and checked against the selected release and exact downloaded APK bytes.
5. Android verifies the detached RSA/SHA-256 manifest signature using the certificate parsed from the candidate APK. A separate native preflight checks package identity and signer compatibility with the installed application before the installer is opened.
6. Invalid, mismatched or partially verified completed APKs are not passed to the installer; verification failures remove the staged completed APK. Existing interrupted partial downloads are only resumed after HTTP Range/content-range checks and a full final digest verification.

Automated regression coverage includes untrusted and nonstandard-port redirect rejection before contacting the destination, allowlisted redirect success, invalid signature and manifest digest rejection, unsupported platform/ABI/channel/minimum version rejection, installed-signer mismatch/fail-closed behavior, cancellation, Range resume and checksum failure. The JKS/PKCS12 signing tool tests self-verification of the generated signature.

**Review boundary:** this is an internal source-level review, not an independent third-party security audit. A separate reviewer should assess the updater and signing workflow before a production release. The repository cannot expose protected GitHub Actions secret values; only an authorized administrator can verify their existence and test the original production signing identity. Physical update-in-place on the target phone, preserving SQLite/files/credentials/preferences, also remains untested. Keep the independent review, original signer confirmation and device acceptance as open release gates.
