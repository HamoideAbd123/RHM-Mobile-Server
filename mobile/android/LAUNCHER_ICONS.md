# RHM Android launcher resources

- `mipmap-anydpi/ic_launcher.xml`: vector fallback for Android 6/7 devices supported by the app minimum SDK.
- `mipmap-anydpi-v26/ic_launcher.xml`: adaptive icon with separate background and foreground layers (Android 8+).
- `mipmap-anydpi-v33/ic_launcher.xml`: adaptive icon plus a monochrome themed layer (Android 13+).
- `drawable-nodpi/rhm_launcher_foreground.webp`: approved teal/cyan/emerald artwork, transparent and scaled to the adaptive safe zone.
- `drawable/rhm_launcher_monochrome.xml`: white vector silhouette for themed icons.
- `values/rhm_launcher_colors.xml`: shared deep-navy background color.

`prepare_android_project.sh` copies these checked-in resources into the generated Flutter Android app. Do not edit generated build output as the source of truth.
