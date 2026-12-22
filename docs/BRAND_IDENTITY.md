# RHM Brand Identity

## Approved direction
- Mark: abstract geometric interwoven loop with a four-point inner spark; no letterform and no Android mascot.
- Primary palette: teal, cyan and emerald green on deep navy (`#06121F`).
- Gradient anchors: cyan `#35E5ED`, teal `#00B9D5`, emerald `#08D79B`, and mint `#75F59A`.
- Usage: keep the same mark and palette across Android, web, favicon and PWA assets.
- Do not redraw the mark differently per platform or add text inside the app icon.

## Master asset
- `mobile/assets/branding/rhm-symbol.svg` is the scalable vector brand source.
- Keep clear space around the symbol and preserve its square aspect ratio.
- Do not stretch, crop the loop, or place it on low-contrast backgrounds.

## Android launcher icon
- Source resources live under `mobile/android/res/` and are copied by `scripts/prepare_android_project.sh` after Flutter generates the Android project.
- Android 8.0/API 26 and newer use `mipmap-anydpi-v26/ic_launcher.xml`, with a separate navy background and transparent foreground artwork.
- Android 13/API 33 and newer use the same adaptive icon plus the white vector monochrome layer for themed icons.
- Android versions below API 26 use the vector fallback in `mipmap-anydpi/ic_launcher.xml`.
- Keep the foreground artwork within the central adaptive-icon safe area; do not bake the background into the foreground layer.
- The manifest uses the same launcher resource for `android:icon` and `android:roundIcon`.

## Status
The geometric mark and teal/cyan/emerald palette were approved by the product owner. Adaptive, monochrome and legacy fallback launcher resources are now part of the checked-in Android build inputs; CI and visual device acceptance remain separate gates.
