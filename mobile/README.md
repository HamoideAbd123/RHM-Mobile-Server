# RHM Flutter Android client

This folder contains the Flutter UI, Dart tests, Android build templates and the embedded local API client.

## Active runtime

- Flutter is the only mobile UI.
- Kotlin hosts Python through Chaquopy.
- FastAPI/Uvicorn listens only on `127.0.0.1:8765`.
- SQLite is stored under the Android app's private database directory.
- The Android build uses the pinned RHM Core source subset under `android/python/`.
- Chat generation uses Core `ChatService` and server-sent events.
- Cloud providers are Gemini, DeepSeek and OpenAI; local Ollama is excluded.
- Provider keys are stored with Android secure storage and passed to Python over a private MethodChannel. They are not stored in SQLite or returned by API routes.

The embedded server runs while the app is in use. It is not a boot-started or guaranteed always-on service. The active build does not depend on Termux, PRoot, PostgreSQL or a local model server.

## Build preparation

From the repository root:

```bash
bash scripts/prepare_android_core_source.sh
bash scripts/build_android_pydantic_core_wheel.sh
bash scripts/prepare_android_project.sh
cd mobile/build/rhm_mobile
flutter pub get
flutter test
flutter analyze
flutter build apk --debug --target-platform android-arm64
```

The Android project is generated from Flutter's current scaffold; build output is ignored. The preparation script refuses to overwrite an existing generated project directory.

## Current work status

Implementation is on `feature/android-python-dependency-poc-v2`, in Draft PR [#16](https://github.com/HamoideAbd123/RHM-Mobile-Server/pull/16). Do not merge it or change `main` without explicit approval. Physical-device testing, live provider verification and a successful latest-head ARM64 APK build remain release gates.

Legacy Termux source files remain for reference, but the generated APK no longer copies the Termux controller, boot receiver or foreground monitor service.
