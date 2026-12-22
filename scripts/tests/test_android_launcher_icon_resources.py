"""Static contract checks for RHM's generated Android launcher icon resources."""
from __future__ import annotations

import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "mobile" / "android" / "res"
ANDROID = "http://schemas.android.com/apk/res/android"


def is_webp(path: Path) -> bool:
    data = path.read_bytes()
    return len(data) > 1024 and data[:4] == b"RIFF" and data[8:12] == b"WEBP"


class AndroidLauncherIconTests(unittest.TestCase):
    def test_legacy_fallback_is_a_vector_drawable(self) -> None:
        fallback = ET.parse(RES / "mipmap-anydpi" / "ic_launcher.xml").getroot()
        self.assertEqual(fallback.tag, "vector")
        self.assertGreaterEqual(len(fallback.findall("path")), 3)

    def test_adaptive_icons_use_expected_layers(self) -> None:
        v26 = ET.parse(RES / "mipmap-anydpi-v26" / "ic_launcher.xml").getroot()
        self.assertEqual(v26.tag, "adaptive-icon")
        self.assertEqual(v26.find("background").attrib[f"{{{ANDROID}}}drawable"], "@color/rhm_launcher_background")
        self.assertEqual(v26.find("foreground").attrib[f"{{{ANDROID}}}drawable"], "@drawable/rhm_launcher_foreground")
        self.assertIsNone(v26.find("monochrome"))

        v33 = ET.parse(RES / "mipmap-anydpi-v33" / "ic_launcher.xml").getroot()
        self.assertEqual(v33.tag, "adaptive-icon")
        self.assertEqual(v33.find("monochrome").attrib[f"{{{ANDROID}}}drawable"], "@drawable/rhm_launcher_monochrome")

    def test_background_palette_is_brand_navy(self) -> None:
        colors = ET.parse(RES / "values" / "rhm_launcher_colors.xml").getroot()
        color = colors.find("color[@name='rhm_launcher_background']")
        self.assertIsNotNone(color)
        self.assertEqual((color.text or "").strip().upper(), "#06121F")

    def test_adaptive_foreground_is_webp(self) -> None:
        self.assertTrue(is_webp(RES / "drawable-nodpi" / "rhm_launcher_foreground.webp"))

    def test_monochrome_layer_is_vector_based(self) -> None:
        mono = ET.parse(RES / "drawable" / "rhm_launcher_monochrome.xml").getroot()
        self.assertEqual(mono.tag, "vector")
        self.assertTrue(
            all(
                path.attrib.get(f"{{{ANDROID}}}fillColor") == "#FFFFFFFF"
                or path.attrib.get(f"{{{ANDROID}}}strokeColor") == "#FFFFFFFF"
                for path in mono.findall("path")
            )
        )

    def test_manifest_points_to_shared_launcher_resource(self) -> None:
        manifest = ET.parse(ROOT / "mobile" / "android" / "AndroidManifest.xml.template").getroot()
        app = manifest.find("application")
        self.assertIsNotNone(app)
        self.assertEqual(app.attrib[f"{{{ANDROID}}}icon"], "@mipmap/ic_launcher")
        self.assertEqual(app.attrib[f"{{{ANDROID}}}roundIcon"], "@mipmap/ic_launcher")

    def test_pydantic_core_build_pins_the_verified_host_maturin_backend(self) -> None:
        build_script = (ROOT / "scripts" / "build_android_pydantic_core_wheel.sh").read_text(encoding="utf-8")
        self.assertIn('CIBW_ARCHS_ANDROID="arm64_v8a"', build_script)
        self.assertIn('OLD_MATURIN_REQUIREMENT="maturin>=1.15.0,<2"', build_script)
        self.assertIn('PINNED_MATURIN_REQUIREMENT="maturin==1.16.0"', build_script)
        self.assertIn("content.replace(old_requirement, pinned_requirement, 1)", build_script)
        self.assertNotIn("CIBW_BEFORE_BUILD=", build_script)
        self.assertNotIn("MATURIN_PEP517_ARGS", build_script)

    def test_project_preparation_stages_registered_flutter_assets(self) -> None:
        script = (ROOT / "scripts" / "prepare_android_project.sh").read_text(encoding="utf-8")
        self.assertIn('FLUTTER_ASSET_SOURCE="${MOBILE_DIR}/assets"', script)
        self.assertIn('FLUTTER_ASSET_DEST="${ANDROID_PROJECT}/assets"', script)
        self.assertIn('cp -a "${FLUTTER_ASSET_SOURCE}/." "${FLUTTER_ASSET_DEST}/"', script)

    def test_project_preparation_copies_and_checks_launcher_resources(self) -> None:
        script = (ROOT / "scripts" / "prepare_android_project.sh").read_text(encoding="utf-8")
        self.assertIn('LAUNCHER_RESOURCE_SOURCE="' + "$" + "{MOBILE_DIR}/android/res", script)
        self.assertIn('cp -a "' + "$" + '{LAUNCHER_RESOURCE_SOURCE}/."', script)
        self.assertIn("mipmap-anydpi-v33/ic_launcher.xml", script)


if __name__ == "__main__":
    unittest.main()
