#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
CORE_DIR="$REPO_ROOT/vendor/rhm-personal-ai-core"
PYTHON_DIR="$REPO_ROOT/mobile/android/python"
CORE_SHA="fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f"

if [[ ! -d "$CORE_DIR/.git" ]]; then
  echo "Missing pinned RHM Core checkout: $CORE_DIR" >&2
  echo "Run: git clone https://github.com/HamoideAbd123/rhm-personal-ai-core.git vendor/rhm-personal-ai-core" >&2
  echo "Then: git -C vendor/rhm-personal-ai-core checkout $CORE_SHA" >&2
  exit 1
fi

ACTUAL_SHA="$(git -C "$CORE_DIR" rev-parse HEAD)"
if [[ "$ACTUAL_SHA" != "$CORE_SHA" ]]; then
  echo "Wrong RHM Core revision. Expected $CORE_SHA; found $ACTUAL_SHA." >&2
  exit 1
fi

# Vendor only the dependency-safe Core slice used by this Android milestone.
# In particular, do not copy rhm/api/main.py, rhm/config.py or rhm/db/session.py.
mkdir -p "$PYTHON_DIR/rhm/core" "$PYTHON_DIR/rhm/db" "$PYTHON_DIR/rhm/models"
cp "$CORE_DIR/rhm/__init__.py" "$PYTHON_DIR/rhm/__init__.py"
cp "$CORE_DIR/rhm/core/__init__.py" "$PYTHON_DIR/rhm/core/__init__.py"
cp "$CORE_DIR/rhm/core/audit.py" "$PYTHON_DIR/rhm/core/audit.py"
cp "$CORE_DIR/rhm/core/projects.py" "$PYTHON_DIR/rhm/core/projects.py"
cp "$CORE_DIR/rhm/core/tasks.py" "$PYTHON_DIR/rhm/core/tasks.py"
cp "$CORE_DIR/rhm/db/__init__.py" "$PYTHON_DIR/rhm/db/__init__.py"
cp "$CORE_DIR/rhm/db/base.py" "$PYTHON_DIR/rhm/db/base.py"
cp -a "$CORE_DIR/rhm/models/." "$PYTHON_DIR/rhm/models/."

mkdir -p "$PYTHON_DIR/rhm_android_migrations/versions"
cp "$CORE_DIR/migrations/versions/0001_initial.py" \
  "$PYTHON_DIR/rhm_android_migrations/versions/0001_initial.py"

printf '%s\n' "$CORE_SHA" > "$PYTHON_DIR/RHM_CORE_SOURCE_SHA"
echo "Prepared pinned RHM Core slice $CORE_SHA at $PYTHON_DIR"
