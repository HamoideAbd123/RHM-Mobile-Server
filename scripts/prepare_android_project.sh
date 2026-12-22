#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
MOBILE_DIR="${REPO_ROOT}/mobile"
ANDROID_PROJECT="${MOBILE_DIR}/build/rhm_mobile"

command -v flutter >/dev/null 2>&1 || {
  echo "Flutter is required. Install Flutter 3.47+ and retry." >&2
  exit 1
}
command -v python3 >/dev/null 2>&1 || {
  echo "Python 3 is required to prepare the Android manifest." >&2
  exit 1
}

if [[ -e "${ANDROID_PROJECT}" ]]; then
  echo "Refusing to overwrite generated directory: ${ANDROID_PROJECT}" >&2
  echo "Move or remove that generated directory yourself, then rerun this script." >&2
  exit 1
fi

mkdir -p "$(dirname -- "${ANDROID_PROJECT}")"
flutter create --platforms=android --org com.rhm --project-name rhm_mobile "${ANDROID_PROJECT}"

cp "${MOBILE_DIR}/pubspec.yaml" "${ANDROID_PROJECT}/pubspec.yaml"

# Flutter resolves asset paths relative to the generated project root. The
# source mobile tree is separate, so stage registered assets into that root.
FLUTTER_ASSET_SOURCE="${MOBILE_DIR}/assets"
FLUTTER_ASSET_DEST="${ANDROID_PROJECT}/assets"
if grep -Eq '^[[:space:]]*-[[:space:]]+assets/' "${MOBILE_DIR}/pubspec.yaml"; then
  if [[ ! -d "${FLUTTER_ASSET_SOURCE}" ]]; then
    echo "pubspec.yaml registers Flutter assets but ${FLUTTER_ASSET_SOURCE} is missing." >&2
    exit 1
  fi
  mkdir -p "${FLUTTER_ASSET_DEST}"
  cp -a "${FLUTTER_ASSET_SOURCE}/." "${FLUTTER_ASSET_DEST}/"
fi
cp "${MOBILE_DIR}/analysis_options.yaml" "${ANDROID_PROJECT}/analysis_options.yaml"
mkdir -p "${ANDROID_PROJECT}/lib" "${ANDROID_PROJECT}/test"
cp -a "${MOBILE_DIR}/lib/." "${ANDROID_PROJECT}/lib/"
rm -f "${ANDROID_PROJECT}/test/widget_test.dart"
cp -a "${MOBILE_DIR}/test/." "${ANDROID_PROJECT}/test/"

ANDROID_APP="${ANDROID_PROJECT}/android/app"
mkdir -p "${ANDROID_APP}/src/main/res/xml"
cp "${MOBILE_DIR}/android/AndroidManifest.xml.template" "${ANDROID_APP}/src/main/AndroidManifest.xml"
cp "${MOBILE_DIR}/android/network_security_config.xml.template" "${ANDROID_APP}/src/main/res/xml/network_security_config.xml"

# Copy the checked-in launcher resources after Flutter generates its Android host.
# API 26+ resolves the adaptive icon; API 33+ adds its monochrome themed layer.
LAUNCHER_RESOURCE_SOURCE="${MOBILE_DIR}/android/res"
if [[ ! -d "${LAUNCHER_RESOURCE_SOURCE}" ]]; then
  echo "Missing checked-in Android launcher resources: ${LAUNCHER_RESOURCE_SOURCE}" >&2
  exit 1
fi
cp -a "${LAUNCHER_RESOURCE_SOURCE}/." "${ANDROID_APP}/src/main/res/"

for launcher_resource in \
  mipmap-anydpi/ic_launcher.xml \
  mipmap-anydpi-v26/ic_launcher.xml \
  mipmap-anydpi-v33/ic_launcher.xml \
  drawable-nodpi/rhm_launcher_foreground.webp \
  drawable/rhm_launcher_monochrome.xml; do
  if [[ ! -s "${ANDROID_APP}/src/main/res/${launcher_resource}" ]]; then
    echo "Android launcher resource was not staged: ${launcher_resource}" >&2
    exit 1
  fi
done

# This target is an app-hosted, foreground-use runtime. Reject accidental
# reintroduction of Termux integration, boot receivers, or a second server service.
if grep -Eq 'com[.]termux|RhmRuntimeService|RhmBootReceiver|RECEIVE_BOOT_COMPLETED|FOREGROUND_SERVICE' \
  "${ANDROID_APP}/src/main/AndroidManifest.xml"; then
  echo "Legacy Termux/boot-service declarations are forbidden in the embedded-server APK." >&2
  exit 1
fi
KOTLIN_SOURCE="${MOBILE_DIR}/android/kotlin"
KOTLIN_PACKAGE_DIR="${ANDROID_APP}/src/main/kotlin/com/rhm/rhm_mobile"
mkdir -p "${KOTLIN_PACKAGE_DIR}"
cp "${KOTLIN_SOURCE}/MainActivity.kt.template" "${KOTLIN_PACKAGE_DIR}/MainActivity.kt"
cp "${KOTLIN_SOURCE}/RhmRuntimeServiceRegistry.kt.template" "${KOTLIN_PACKAGE_DIR}/RhmRuntimeServiceRegistry.kt"
cp "${KOTLIN_SOURCE}/RhmNativeRuntimeBridge.kt.template" "${KOTLIN_PACKAGE_DIR}/RhmNativeRuntimeBridge.kt"
cp "${KOTLIN_SOURCE}/RhmEmbeddedPythonRuntime.kt.template" "${KOTLIN_PACKAGE_DIR}/RhmEmbeddedPythonRuntime.kt"

for legacy_source in RhmRuntimeService.kt RhmBootReceiver.kt RhmTermuxRuntimeController.kt RhmHealthTokenStore.kt; do
  if [[ -e "${KOTLIN_PACKAGE_DIR}/${legacy_source}" ]]; then
    echo "Legacy Android runtime source was copied into the embedded APK: ${legacy_source}" >&2
    exit 1
  fi
done
PYTHON_SOURCE="${MOBILE_DIR}/android/python"
mkdir -p "${ANDROID_APP}/src/main/python"
cp -a "${PYTHON_SOURCE}/." "${ANDROID_APP}/src/main/python/"

# Alembic ScriptDirectory needs real filesystem paths. Chaquopy packages Python
# modules from the APK, so stage the exact Core migration scripts as Android
# assets; the Kotlin host copies them into app-private filesDir before startup.
MIGRATION_ASSET_DIR="${ANDROID_APP}/src/main/assets/rhm_migrations"
mkdir -p "${MIGRATION_ASSET_DIR}/versions"
cp "${PYTHON_SOURCE}/rhm_android_migrations/env.py" "${MIGRATION_ASSET_DIR}/env.py"
cp -a "${PYTHON_SOURCE}/rhm_android_migrations/versions/." \
  "${MIGRATION_ASSET_DIR}/versions/"

PYTHON_WHEEL_SOURCE="${MOBILE_DIR}/android/python-wheels"
PYTHON_WHEEL_DEST="${ANDROID_APP}/python-wheels"
PYTHON_WHEEL="${PYTHON_WHEEL_SOURCE}/pydantic_core-2.50.2-cp313-cp313-android_24_arm64_v8a.whl"
if [[ ! -f "${PYTHON_WHEEL}" ]]; then
  echo "Missing Android pydantic-core wheel. Run scripts/build_android_pydantic_core_wheel.sh first." >&2
  exit 1
fi
mkdir -p "${PYTHON_WHEEL_DEST}"
cp "${PYTHON_WHEEL}" "${PYTHON_WHEEL_DEST}/"

KOTLIN_TEST_SOURCE="${MOBILE_DIR}/android/kotlin-test"
KOTLIN_TEST_DIR="${ANDROID_APP}/src/test/java/com/rhm/rhm_mobile"
mkdir -p "${KOTLIN_TEST_DIR}"
cp "${KOTLIN_TEST_SOURCE}/RhmRuntimeServiceRegistryTest.kt.template" "${KOTLIN_TEST_DIR}/RhmRuntimeServiceRegistryTest.kt"
cp "${KOTLIN_TEST_SOURCE}/RhmDatabaseBackupCryptoTest.kt.template" "${KOTLIN_TEST_DIR}/RhmDatabaseBackupCryptoTest.kt"
python3 - "${ANDROID_APP}/src/main/AndroidManifest.xml" "${ANDROID_APP}/build.gradle.kts" "${ANDROID_PROJECT}" <<'PY'
from pathlib import Path
import os
import sys

manifest_path = Path(sys.argv[1])
gradle_path = Path(sys.argv[2])
android_project = Path(sys.argv[3])

# Isolated embedded-Python dependency proof. This is not the production runtime yet.
settings_path = android_project / "android" / "settings.gradle.kts"
settings_text = settings_path.read_text(encoding="utf-8")
if "mavenCentral()" not in settings_text:
    raise SystemExit("Generated settings.gradle.kts must include mavenCentral() for Chaquopy")

# Declare the Chaquopy plugin version at the generated Android root project.
# Flutter's Kotlin DSL scaffold may have no plugins block, so prepend one.
root_gradle_path = android_project / "android" / "build.gradle.kts"
root_gradle_text = root_gradle_path.read_text(encoding="utf-8")
chaquopy_plugin = 'id("com.chaquo.python") version "17.2.0" apply false'
if chaquopy_plugin not in root_gradle_text:
    root_gradle_text = (
        "plugins {\n"
        "    " + chaquopy_plugin + "\n"
        "}\n\n"
        + root_gradle_text
    )
    root_gradle_path.write_text(root_gradle_text, encoding="utf-8")
text = manifest_path.read_text(encoding="utf-8")
permission = '    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />\n'
if "android.permission.REQUEST_INSTALL_PACKAGES" not in text:
    anchor = '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />\n'
    if anchor not in text:
        raise SystemExit("Could not locate the permission insertion point in AndroidManifest.xml")
    text = text.replace(anchor, anchor + permission, 1)

application = '<application\n'
replacement = '<application\n        android:networkSecurityConfig="@xml/network_security_config"\n'
if 'android:networkSecurityConfig=' not in text:
    if application not in text:
        raise SystemExit("Could not locate the application element in AndroidManifest.xml")
    text = text.replace(application, replacement, 1)

required = (
    'android:allowBackup="false"',
    'android:fullBackupContent="false"',
    'android:usesCleartextTraffic="false"',
    'android:networkSecurityConfig="@xml/network_security_config"',
    'android.permission.REQUEST_INSTALL_PACKAGES',
    'android.permission.ACCESS_NETWORK_STATE',
)
missing = [item for item in required if item not in text]
if missing:
    raise SystemExit(f"Android manifest is missing required security settings: {missing}")

manifest_path.write_text(text, encoding="utf-8")

# Preserve the Gradle DSL generated by the Flutter stable channel.
# The imported legacy template uses deprecated AGP/Kotlin DSL APIs.
gradle_text = gradle_path.read_text(encoding="utf-8")

# Apply Chaquopy to the generated Android app module.
if 'id("com.chaquo.python")' not in gradle_text:
    android_plugin_anchor = '    id("com.android.application")\n'
    if android_plugin_anchor not in gradle_text:
        raise SystemExit("Could not locate Android application plugin for Chaquopy")
    gradle_text = gradle_text.replace(
        android_plugin_anchor,
        android_plugin_anchor + '    id("com.chaquo.python")\n',
        1,
    )

# Python 3.13 is currently supported by Chaquopy 17.2 on ARM64 / minSdk 24.
abi_filter_line = '        ndk { abiFilters.clear(); abiFilters.add("arm64-v8a") }'
if 'abiFilters.clear(); abiFilters.add("arm64-v8a")' not in gradle_text:
    default_config_anchor = "    defaultConfig {\n"
    if default_config_anchor not in gradle_text:
        raise SystemExit("Could not locate defaultConfig for Chaquopy ABI filter")
    gradle_text = gradle_text.replace(
        default_config_anchor,
        default_config_anchor + abi_filter_line + "\n",
        1,
    )

# Test only the Android candidate dependency set. PostgreSQL, MCP, cryptography,
# CLI tools and Uvicorn's optional native speedups are intentionally excluded.
if "chaquopy {" not in gradle_text:
    flutter_anchor = "flutter {\n"
    if flutter_anchor not in gradle_text:
        raise SystemExit("Could not locate flutter block for Chaquopy configuration")
    chaquopy_block = (
        "chaquopy {\n"
        "    defaultConfig {\n"
        "        version = \"3.13\"\n"
        "        buildPython(\"python3.13\")\n"
        "        pip {\n"
        "            options(\"--find-links\", \"python-wheels\")\n"
        "            install(\"pydantic-core==2.50.2\")\n"
        "            install(\"fastapi==0.162.0\")\n"
        "            install(\"uvicorn==0.54.0\")\n"
        "            install(\"sqlalchemy==2.1.8\")\n"
        "            install(\"alembic==1.20.1\")\n"
        "            install(\"pydantic==2.14.2\")\n"
        "            install(\"pydantic-settings==2.16.2\")\n"
        "            install(\"httpx==0.28.1\")\n"
        "            install(\"python-dotenv==1.2.4\")\n"
        "        }\n"
        "    }\n"
        "}\n\n"
    )
    gradle_text = gradle_text.replace(flutter_anchor, chaquopy_block + flutter_anchor, 1)

# Give debug builds a separate Android identity so testers never overwrite
# the installed signed release with an APK signed by the CI debug key.
if 'applicationIdSuffix = ".debug"' not in gradle_text:
    android_anchor = "android {"
    if android_anchor not in gradle_text:
        raise SystemExit("Could not locate the generated android block for debug applicationIdSuffix")
    debug_block = """android {
    buildTypes {
        getByName("debug") {
            applicationIdSuffix = ".debug"
        }
    }
"""
    gradle_text = gradle_text.replace(android_anchor, debug_block, 1)

min_sdk_old = "minSdk = flutter.minSdkVersion"
if min_sdk_old in gradle_text:
    gradle_text = gradle_text.replace(min_sdk_old, "minSdk = 24", 1)
elif "minSdk = 24" not in gradle_text:
    raise SystemExit("Could not safely set minSdk to 24 in generated app Gradle file")

if "isCoreLibraryDesugaringEnabled = true" not in gradle_text:
    gradle_anchor = (
        "        targetCompatibility = JavaVersion.VERSION_17\n"
        "    }"
    )
    gradle_replacement = (
        "        targetCompatibility = JavaVersion.VERSION_17\n"
        "        isCoreLibraryDesugaringEnabled = true\n"
        "    }"
    )
    if gradle_anchor not in gradle_text:
        raise SystemExit("Could not safely enable core library desugaring in generated Gradle file")
    gradle_text = gradle_text.replace(gradle_anchor, gradle_replacement, 1)

if 'testImplementation("junit:junit:4.13.2")' not in gradle_text:
    gradle_text += (
        "\ndependencies {\n"
        '    testImplementation("junit:junit:4.13.2")\n'
        "}\n"
    )

if "coreLibraryDesugaring(" not in gradle_text:
    gradle_text += (
        "\ndependencies {\n"
        '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n'
        "}\n"
    )

root_gradle_text = root_gradle_path.read_text(encoding="utf-8")
if chaquopy_plugin not in root_gradle_text:
    raise SystemExit("Root Gradle file is missing the Chaquopy plugin version")
required_gradle = (
    'applicationId = "com.rhm.rhm_mobile"',
    'applicationIdSuffix = ".debug"',
    "minSdk = 24",
    "isCoreLibraryDesugaringEnabled = true",
    "coreLibraryDesugaring(",
    'id("com.chaquo.python")',
    'version = "3.13"',
    'options("--find-links", "python-wheels")',
    'install("pydantic-core==2.50.2")',
    'install("fastapi==0.162.0")',
    'install("pydantic==2.14.2")',
    'testImplementation("junit:junit:4.13.2")',
)
missing_gradle = [item for item in required_gradle if item not in gradle_text]
if missing_gradle:
    raise SystemExit(f"Generated Gradle file is missing required settings: {missing_gradle}")

gradle_path.write_text(gradle_text, encoding="utf-8")

# Kotlin owns Android lifecycle while Chaquopy hosts embedded CPython and FastAPI.
# Use Google's Maven Central mirror for plugin, buildscript, and project
# dependency resolution. An init.d script also applies to Flutter's included
# Gradle build, not only the generated Android host project.
github_env = os.environ.get("GITHUB_ENV")
if github_env:
    gradle_user_home = Path(
        os.environ.get("GRADLE_USER_HOME", str(Path.home() / ".gradle"))
    )
    init_dir = gradle_user_home / "init.d"
    init_dir.mkdir(parents=True, exist_ok=True)
    init_script_path = init_dir / "rhm-maven-mirror.gradle"
    mirror_url = "https://maven-central.storage-download.googleapis.com/maven2/"
    init_script_path.write_text(
        """gradle.beforeSettings { settings ->
    settings.pluginManagement.repositories.maven {
        name = "googleMavenCentralMirror"
        url = uri("%s")
    }
    settings.pluginManagement.repositories.maven {
        name = "gradlePluginPortalFallback"
        url = uri("https://plugins.gradle.org/m2/")
    }
    settings.pluginManagement.repositories.maven {
        name = "googleMavenFallback"
        url = uri("https://dl.google.com/dl/android/maven2/")
    }
    settings.dependencyResolutionManagement.repositories.maven {
        name = "googleMavenCentralMirrorDependencies"
        url = uri("%s")
    }
    settings.dependencyResolutionManagement.repositories.maven {
        name = "googleMavenFallbackDependencies"
        url = uri("https://dl.google.com/dl/android/maven2/")
    }
}

gradle.beforeProject { project ->
    project.buildscript.repositories.maven {
        name = "googleMavenCentralMirrorBuildscript"
        url = uri("%s")
    }
    project.buildscript.repositories.maven {
        name = "gradlePluginPortalBuildscript"
        url = uri("https://plugins.gradle.org/m2/")
    }
    project.buildscript.repositories.maven {
        name = "googleMavenBuildscript"
        url = uri("https://dl.google.com/dl/android/maven2/")
    }

    // file_picker 11.x skips Kotlin compilation on AGP 9 when
    // android.builtInKotlin=false. Flutter's AGP 9 migration keeps that flag
    // disabled until every plugin supports built-in Kotlin, so compile this
    // plugin explicitly and keep its bytecode compatible with Java 17.
    if (project.name == "file_picker") {
        project.pluginManager.withPlugin("com.android.library") {
            project.pluginManager.apply("org.jetbrains.kotlin.android")
            project.tasks.configureEach { task ->
                if (task.name.startsWith("compile") && task.name.endsWith("Kotlin")) {
                    task.kotlinOptions.jvmTarget = "17"
                }
            }
        }
    }
}
""" % (mirror_url, mirror_url, mirror_url),
        encoding="utf-8",
    )

PY

echo "Android host project prepared at: ${ANDROID_PROJECT}"
