# RHM Android automatic updates

## What the app already does

The mobile client checks GitHub Releases when it starts, while it remains in the foreground every six hours, and through Android WorkManager about every twelve hours in the background. Android may defer background work because of battery and network policy, so the background interval is not an exact alarm.

Release discovery is independent of the embedded FastAPI server and does not need a server URL, device token, or AI-provider API key. When a stable release is found, RHM shows an in-app update prompt or a local notification. The app downloads the APK, resumes an interrupted transfer when possible, checks its declared size and SHA-256 checksum, and then opens Android's package installer.

Android still requires the user to confirm installation. A normal third-party app cannot silently replace itself on a non-rooted personal phone. On Android 8 and later, the user may also need to allow RHM to install unknown apps in Android settings.

## Production release pipeline

The workflow at `.github/workflows/mobile-release.yml` runs only for version tags such as `v0.1.14`. It:

1. Checks that the tag matches the version in `mobile/pubspec.yaml`.
2. Builds the app and runs Flutter and Kotlin checks.
3. Signs the production package `com.rhm.rhm_mobile` with the persistent upload key.
4. Verifies the APK signature and package identity.
5. Publishes `app-release.apk` and `app-release.apk.sha256` as a stable GitHub Release.

The updater intentionally accepts only a stable release containing those two exact asset names. Drafts and prereleases are ignored.

## One-time GitHub setup

A repository administrator must add these **Actions secrets** under repository Settings → Secrets and variables → Actions:

- `ANDROID_KEYSTORE_BASE64`: base64 encoding of the persistent JKS/keystore file.
- `ANDROID_KEYSTORE_PASSWORD`: keystore password.
- `ANDROID_KEY_ALIAS`: signing key alias.
- `ANDROID_KEY_PASSWORD`: signing key password.

Never commit the keystore, `key.properties`, passwords, or their base64 contents. The workflow creates them only in its temporary runner workspace.

The repository currently has no published stable mobile release, so the first production release needs a new long-lived signing key unless you already have a production keystore that must be preserved. Generate one on a trusted computer with Java's `keytool`:

```bash
keytool -genkeypair -v -keystore rhm-upload-key.jks -alias rhm-upload -keyalg RSA -keysize 2048 -validity 10000
base64 -w 0 rhm-upload-key.jks
```

Copy the base64 output directly into the `ANDROID_KEYSTORE_BASE64` Actions secret, then add the chosen store password, alias (`rhm-upload` in this example), and key password to the other three secrets. Do not paste the output into chat, issues, pull requests, or source files. On Windows PowerShell, produce the base64 value with `[Convert]::ToBase64String([IO.File]::ReadAllBytes("rhm-upload-key.jks"))`.

The signing key must be backed up securely outside GitHub. Losing it prevents future APKs from updating installations signed with that key.

## Important migration note for current test APKs

CI debug builds use the separate package ID `com.rhm.rhm_mobile.debug`. The production updater publishes `com.rhm.rhm_mobile`, signed with the persistent release key. Android treats these as different applications, and a debug signing certificate cannot be replaced by a production signing certificate through an in-place update.

Therefore, a phone currently using the CI debug APK must install the first production APK as a separate app. Its private SQLite data and secure-storage keys are not automatically transferred between those two package IDs. After the first production installation, subsequent releases can update that production app in place as long as the same signing key and package ID are preserved.

## Publishing a release

After the release workflow is merged and the four Actions secrets are configured:

1. Update `version:` in `mobile/pubspec.yaml` (increase the Android build number after the `+` too).
2. Commit and merge the reviewed change.
3. Create and push the matching tag, for example `git tag v0.1.14 && git push origin v0.1.14`.
4. Wait for the **RHM Android Production Release** workflow to publish the stable release.

The installed app then discovers it automatically. In Settings → Updates, the dedicated update page shows the installed version, automatic-check preference, last manual check, release notes, download progress, and a notification test. The user reviews the release notes and confirms the Android installation. Automatic checks default to enabled for existing installations; turning them off disables both foreground silent checks and the periodic background release check, while manual checks remain available.
