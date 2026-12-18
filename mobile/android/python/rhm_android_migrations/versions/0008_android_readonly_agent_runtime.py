"""Normalize the legacy Android read-only project tool identifier."""

import json

from alembic import op
import sqlalchemy as sa

revision = "0008_android_readonly_agent_runtime"
down_revision = "0007_android_local_files"
branch_labels = None
depends_on = None


def _replace_legacy_tool_name(table: str, where_columns: tuple[str, ...]) -> None:
    bind = op.get_bind()
    columns = ", ".join(where_columns)
    rows = bind.execute(
        sa.text(
            f"SELECT {columns}, allowed_tools_json FROM {table}"
        )
    ).mappings().all()
    for row in rows:
        try:
            tools = json.loads(row["allowed_tools_json"])
        except (TypeError, ValueError):
            continue
        if not isinstance(tools, list) or "read_project" not in tools:
            continue
        updated = list(dict.fromkeys(
            "project.context" if tool == "read_project" else tool
            for tool in tools
        ))
        predicates = " AND ".join(f"{column} = :{column}" for column in where_columns)
        bind.execute(
            sa.text(
                f"UPDATE {table} SET allowed_tools_json=:tools WHERE {predicates}"
            ),
            {
                **{column: row[column] for column in where_columns},
                "tools": json.dumps(updated, ensure_ascii=False, separators=(",", ":")),
            },
        )


def upgrade():
    _replace_legacy_tool_name(
        "agent_profiles",
        ("owner_id", "agent_id"),
    )
    _replace_legacy_tool_name(
        "agent_project_grants",
        ("owner_id", "project_id", "agent_id"),
    )


def downgrade():
    # The new Tool Gateway uses project.context. Downgrading must not re-enable
    # the old, unregistered read_project alias.
    pass
