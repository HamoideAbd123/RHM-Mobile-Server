#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
PYTHON_DIR="$REPO_ROOT/mobile/android/python"
EXPECTED_SHA="fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f"
ACTUAL_SHA="$(tr -d '\r\n' < "$PYTHON_DIR/RHM_CORE_SOURCE_SHA")"

if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
  echo "Unexpected RHM Core source revision: $ACTUAL_SHA" >&2
  exit 1
fi

required_files=(
  "rhm/core/audit.py"
  "rhm/core/projects.py"
  "rhm/core/tasks.py"
  "rhm/core/service.py"
  "rhm/core/memory.py"
  "rhm/core/chat.py"
  "rhm/core/context.py"
  "rhm/core/providers.py"
  "rhm/core/provider_registry.py"
  "rhm/core/router.py"
  "rhm/core/tool_gateway.py"
  "rhm/core/tool_registry.py"
  "rhm/config.py"
  "rhm/models/conversation.py"
  "rhm/db/base.py"
  "rhm/models/audit.py"
  "rhm/models/memory.py"
  "rhm/models/project.py"
  "rhm/models/task.py"
  "rhm_android_migrations/env.py"
  "rhm_android_migrations/versions/0001_initial.py"
  "rhm_android_migrations/versions/0002_memory_quality.py"
  "rhm_android_migrations/versions/0002_conversations_preferences.py"
  "rhm_android_migrations/versions/0003_android_conversation_merge.py"
  "rhm_android_migrations/versions/0004_conversation_idempotency.py"
  "rhm_android_migrations/versions/0005_conversation_project_scope.py"
  "rhm_android_migrations/versions/0006_android_agent_foundation.py"
  "rhm_android_migrations/versions/0007_android_local_files.py"
  "rhm_android_migrations/versions/0008_android_readonly_agent_runtime.py"
  "rhm_android_migrations/versions/0009_android_agent_action_authorizations.py"
  "rhm_android_server.py"
  "rhm_android_core.py"
)

for relative_path in "${required_files[@]}"; do
  if [[ ! -s "$PYTHON_DIR/$relative_path" ]]; then
    echo "Missing pinned Android Core source: $relative_path" >&2
    exit 1
  fi
done

echo "Verified Android Core slice from $EXPECTED_SHA"
