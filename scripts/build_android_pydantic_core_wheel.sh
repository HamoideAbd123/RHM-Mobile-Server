#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
PYTHON="${PYTHON:-python3.13}"
WHEEL_DIR="${REPO_ROOT}/mobile/android/python-wheels"
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TEMP_DIR}"' EXIT

command -v "${PYTHON}" >/dev/null 2>&1 || {
  echo "Python 3.13 is required to build the Android pydantic-core wheel." >&2
  exit 1
}
command -v rustc >/dev/null 2>&1 || {
  echo "Rust compiler is required by pydantic-core's maturin build." >&2
  exit 1
}
command -v java >/dev/null 2>&1 || {
  echo "Java is required by cibuildwheel's Android build environment." >&2
  exit 1
}
command -v curl >/dev/null 2>&1 || {
  echo "curl is required by cibuildwheel's Android build environment." >&2
  exit 1
}

"${PYTHON}" --version
rustc --version

# Pin the source archive and verify its published SHA-256 before compiling it.
SDIST_DIR="${TEMP_DIR}/sdist"
mkdir -p "${SDIST_DIR}"
"${PYTHON}" -m pip download \
  --disable-pip-version-check \
  --no-deps \
  --no-binary=:all: \
  --dest "${SDIST_DIR}" \
  "pydantic-core==2.50.2"

SDIST="${SDIST_DIR}/pydantic_core-2.50.2.tar.gz"
test -f "${SDIST}"
echo "1b0e8dc3932cf4e9ed5727570325cacc716b9409ffc794a221c0ccc72e8eb775  ${SDIST}" | sha256sum --check -

# cibuildwheel 4.3.1 downloads this exact Chaquopy CPython runtime from Maven
# Central. Pre-seed its documented cache from Google's Maven Central mirror with
# bounded retries: concurrent CI requests can receive HTTP 429 from repo.maven.apache.org.
CIBW_CACHE_PATH="${CIBW_CACHE_PATH:-${HOME}/.cache/cibuildwheel}"
export CIBW_CACHE_PATH
ANDROID_PYTHON_ARCHIVE="python-3.13.15-aarch64-linux-android.tar.gz"
ANDROID_PYTHON_CACHE="${CIBW_CACHE_PATH}/${ANDROID_PYTHON_ARCHIVE}"
ANDROID_PYTHON_SHA256="a51d1e153f68f1c40f612a5431e9f79870d993da795173b3d27564e42b056271"
ANDROID_PYTHON_URL="https://maven-central.storage-download.googleapis.com/maven2/com/chaquo/python/python/3.13.15/${ANDROID_PYTHON_ARCHIVE}"
mkdir -p "${CIBW_CACHE_PATH}"
if [[ ! -f "${ANDROID_PYTHON_CACHE}" ]] || ! echo "${ANDROID_PYTHON_SHA256}  ${ANDROID_PYTHON_CACHE}" | sha256sum --check --status; then
  TEMP_ANDROID_PYTHON="${ANDROID_PYTHON_CACHE}.download"
  rm -f "${TEMP_ANDROID_PYTHON}" "${ANDROID_PYTHON_CACHE}"
  curl --fail --show-error --location \
    --retry 8 --retry-all-errors --retry-delay 10 --retry-max-time 900 \
    "${ANDROID_PYTHON_URL}" --output "${TEMP_ANDROID_PYTHON}"
  echo "${ANDROID_PYTHON_SHA256}  ${TEMP_ANDROID_PYTHON}" | sha256sum --check -
  mv "${TEMP_ANDROID_PYTHON}" "${ANDROID_PYTHON_CACHE}"
fi

# cibuildwheel uses the official Chaquopy Android Python build environment.
# The resulting wheel is for CPython 3.13 / Android API 24 / arm64-v8a.
"${PYTHON}" -m pip install --disable-pip-version-check "cibuildwheel==4.3.1"

mkdir -p "${WHEEL_DIR}"
rm -f "${WHEEL_DIR}"/pydantic_core-2.50.2-*.whl

tar -xzf "${SDIST}" -C "${TEMP_DIR}"
SOURCE_DIR="${TEMP_DIR}/pydantic_core-2.50.2"
test -f "${SOURCE_DIR}/pyproject.toml"

# Keep the known-good host Maturin builder. Do not install it through the target
# Android interpreter: that would create an Android executable which Linux CI
# cannot run. The exact pin was verified by the successful ARM64 wheel build.
OLD_MATURIN_REQUIREMENT="maturin>=1.15.0,<2"
PINNED_MATURIN_REQUIREMENT="maturin==1.16.0"
python3 - "${SOURCE_DIR}/pyproject.toml" "${OLD_MATURIN_REQUIREMENT}" "${PINNED_MATURIN_REQUIREMENT}" <<'PY'
from pathlib import Path
import sys

pyproject = Path(sys.argv[1])
old_requirement, pinned_requirement = sys.argv[2:]
content = pyproject.read_text(encoding="utf-8")
matches = content.count(old_requirement)
if matches != 1:
    raise SystemExit(
        f"Expected exactly one {old_requirement!r} build requirement; found {matches}"
    )
pyproject.write_text(
    content.replace(old_requirement, pinned_requirement, 1),
    encoding="utf-8",
)
print(f"Pinned Android build backend to {pinned_requirement}")
PY

(
  cd "${SOURCE_DIR}"
  CIBW_ARCHS_ANDROID="arm64_v8a" \
  CIBW_BUILD="cp313-android_arm64_v8a" \
  CIBW_BUILD_FRONTEND="build" \
  CIBW_BUILD_VERBOSITY_ANDROID="1" \
  CIBW_XBUILD_TOOLS="cargo rustc rustup" \
  ANDROID_API_LEVEL="24" \
    "${PYTHON}" -m cibuildwheel \
      --platform android \
      --output-dir "${WHEEL_DIR}" \
      .
)

shopt -s nullglob
WHEELS=("${WHEEL_DIR}"/pydantic_core-2.50.2-cp313-cp313-android_24_arm64_v8a.whl)
if [[ ${#WHEELS[@]} -ne 1 ]]; then
  echo "Expected exactly one CPython 3.13 Android ARM64 pydantic-core wheel in ${WHEEL_DIR}." >&2
  ls -la "${WHEEL_DIR}" >&2
  exit 1
fi

"${PYTHON}" -m zipfile -t "${WHEELS[0]}"
sha256sum "${WHEELS[0]}"
echo "Built Android wheel: ${WHEELS[0]}"
