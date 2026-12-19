"""SQLite-backed Android Agent control plane.

This module persists agent profiles, project grants, planned runs and approval
records. It deliberately does not dispatch AgentLoop, MCP or external tools.
An approval decision is a durable human decision record, not an execution permit.
"""

from __future__ import annotations

import json
import time
import uuid
from datetime import UTC, datetime
from typing import Any

from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from rhm.core.agent_approval import (
    AgentApprovalRecord,
    AgentApprovalRequest,
    AgentApprovalStatus,
)
from rhm.core.agent_contracts import AgentProfile, AgentRun, AgentRunStatus
from rhm.core.agent_task_plan import AgentTaskPlan, AgentTaskSpec
from rhm.core.agent_registry import AgentAuthorizationGrant
from rhm.core.audit import record_event
from rhm.models.project import Project

ANDROID_LOCAL_OWNER_ID = "android-local-owner-v1"
_MAX_ARGUMENT_BYTES = 8 * 1024
_FORBIDDEN_SECRET_KEYS = {
    "api_key",
    "apikey",
    "access_token",
    "refresh_token",
    "authorization",
    "password",
    "secret",
    "client_secret",
    "private_key",
}


def _now() -> datetime:
    return datetime.now(UTC)


def _uuid_string(value: object) -> str | None:
    if value is None:
        return None
    raw = str(value)
    try:
        return str(uuid.UUID(hex=raw)) if len(raw) == 32 else str(uuid.UUID(raw))
    except (TypeError, ValueError, AttributeError):
        return raw


def _json_set(value: object, field: str) -> frozenset[str]:
    if not isinstance(value, list) or len(value) > 64:
        raise ValueError(f"{field} must be a bounded list")
    if any(not isinstance(item, str) or not item.strip() or len(item) > 128 for item in value):
        raise ValueError(f"{field} contains an invalid item")
    return frozenset(value)


def _safe_operation_arguments(value: object) -> str:
    if not isinstance(value, dict):
        raise ValueError("Approval arguments must be a JSON object")

    def inspect(item: object, depth: int = 0) -> None:
        if depth > 8:
            raise ValueError("Approval arguments exceed the maximum nesting depth")
        if isinstance(item, dict):
            for key, child in item.items():
                if not isinstance(key, str) or len(key) > 128:
                    raise ValueError("Approval argument key is invalid")
                if key.strip().lower() in _FORBIDDEN_SECRET_KEYS:
                    raise ValueError("Approval arguments cannot contain credentials or secrets")
                inspect(child, depth + 1)
        elif isinstance(item, list):
            if len(item) > 100:
                raise ValueError("Approval argument array is too large")
            for child in item:
                inspect(child, depth + 1)
        elif item is None or isinstance(item, (str, int, float, bool)):
            if isinstance(item, str) and len(item) > 4000:
                raise ValueError("Approval argument text is too long")
        else:
            raise ValueError("Approval arguments must contain JSON values")

    inspect(value)
    encoded = json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    if len(encoded.encode("utf-8")) > _MAX_ARGUMENT_BYTES:
        raise ValueError("Approval arguments exceed the configured size limit")
    return encoded


class AndroidAgentControlPlane:
    """Owner-scoped, SQLite-persisted profile/run/approval repository."""

    def __init__(self, core_store):
        self._core_store = core_store

    @staticmethod
    def _profile_dict(row: dict[str, Any]) -> dict[str, Any]:
        return {
            "agent_id": row["agent_id"],
            "name": row["name"],
            "role": row["role"],
            "instructions": row["instructions"],
            "description": row["description"] or "",
            "provider": row["provider"],
            "model": row["model"],
            "capabilities": json.loads(row["capabilities_json"]),
            "allowed_tools": json.loads(row["allowed_tools_json"]),
            "enabled": bool(row["enabled"]),
            "max_steps": int(row["max_steps"]),
            "timeout_seconds": int(row["timeout_seconds"]),
            "max_delegation_depth": int(row["max_delegation_depth"]),
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
        }

    @staticmethod
    def _run_dict(row: dict[str, Any]) -> dict[str, Any]:
        return {
            "run_id": row["run_id"],
            "owner_id": row["owner_id"],
            "project_id": _uuid_string(row["project_id"]),
            "agent_id": row["agent_id"],
            "title": row["title"],
            "prompt": row["prompt"],
            "status": row["status"],
            "result": row["result"],
            "error_code": row["error_code"],
            "error_message": row["error_message"],
            "transition_count": int(row["transition_count"]),
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
            "started_at": row["started_at"],
            "completed_at": row["completed_at"],
            "execution_enabled": True,
            "execution_mode": "read_only_project_context_v1",
            "can_execute": row["status"] == AgentRunStatus.PLANNED.value,
        }

    @staticmethod
    def _approval_dict(row: dict[str, Any]) -> dict[str, Any]:
        return {
            "approval_id": row["approval_id"],
            "owner_id": row["owner_id"],
            "project_id": _uuid_string(row["project_id"]),
            "agent_id": row["agent_id"],
            "run_id": row["run_id"],
            "summary": row["summary"],
            "operation_name": row["operation_name"],
            "operation_arguments": json.loads(row["operation_arguments_json"]),
            "requested_capabilities": json.loads(row["requested_capabilities_json"]),
            "requested_tools": json.loads(row["requested_tools_json"]),
            "status": row["status"],
            "decision_note": row["decision_note"],
            "decided_by_owner_id": row["decided_by_owner_id"],
            "revision": int(row["revision"]),
            "requested_at": row["requested_at"],
            "decided_at": row["decided_at"],
            "execution_enabled": False,
        }

    def list_profiles(self, *, owner_id: str = ANDROID_LOCAL_OWNER_ID) -> list[dict]:
        with self._core_store.session() as db:
            rows = db.execute(
                text(
                    "SELECT * FROM agent_profiles WHERE owner_id=:owner "
                    "ORDER BY created_at DESC, agent_id"
                ),
                {"owner": owner_id},
            ).mappings().all()
            return [self._profile_dict(dict(row)) for row in rows]

    def get_profile(
        self, agent_id: str, *, owner_id: str = ANDROID_LOCAL_OWNER_ID
    ) -> dict | None:
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM agent_profiles "
                    "WHERE owner_id=:owner AND agent_id=:agent"
                ),
                {"owner": owner_id, "agent": agent_id},
            ).mappings().first()
            return self._profile_dict(dict(row)) if row else None

    def create_profile(
        self,
        *,
        agent_id: str,
        name: str,
        role: str,
        instructions: str,
        description: str = "",
        provider: str | None = None,
        model: str | None = None,
        capabilities: list[str] | None = None,
        allowed_tools: list[str] | None = None,
        max_steps: int = 12,
        timeout_seconds: int = 300,
        max_delegation_depth: int = 0,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        profile = AgentProfile(
            agent_id=agent_id,
            name=name.strip(),
            role=role.strip(),
            instructions=instructions.strip(),
            description=description.strip(),
            provider=provider.strip() if provider else None,
            model=model.strip() if model else None,
            capabilities=_json_set(capabilities or [], "capabilities"),
            allowed_tools=_json_set(allowed_tools or [], "allowed_tools"),
            enabled=True,
            max_steps=max_steps,
            timeout_seconds=timeout_seconds,
            max_delegation_depth=max_delegation_depth,
        )
        now = _now()
        with self._core_store.session() as db:
            try:
                db.execute(
                    text(
                        """
                        INSERT INTO agent_profiles (
                            agent_id, owner_id, name, role, instructions, description,
                            provider, model, capabilities_json, allowed_tools_json,
                            enabled, max_steps, timeout_seconds, max_delegation_depth,
                            created_at, updated_at
                        ) VALUES (
                            :agent_id, :owner_id, :name, :role, :instructions, :description,
                            :provider, :model, :capabilities, :allowed_tools,
                            :enabled, :max_steps, :timeout_seconds, :max_depth,
                            :created_at, :updated_at
                        )
                        """
                    ),
                    {
                        "agent_id": profile.agent_id,
                        "owner_id": owner_id,
                        "name": profile.name,
                        "role": profile.role,
                        "instructions": profile.instructions,
                        "description": profile.description,
                        "provider": profile.provider,
                        "model": profile.model,
                        "capabilities": json.dumps(sorted(profile.capabilities)),
                        "allowed_tools": json.dumps(sorted(profile.allowed_tools)),
                        "enabled": profile.enabled,
                        "max_steps": profile.max_steps,
                        "timeout_seconds": profile.timeout_seconds,
                        "max_depth": profile.max_delegation_depth,
                        "created_at": now,
                        "updated_at": now,
                    },
                )
                record_event(
                    db,
                    event_type="agent",
                    actor="user",
                    action="agent.profile_created",
                    entity_type="agent_profile",
                    payload={"agent_id": profile.agent_id, "name": profile.name},
                )
                db.commit()
            except IntegrityError:
                db.rollback()
                raise ValueError("Agent profile identifier already exists") from None
            except Exception:
                db.rollback()
                raise
        return self.get_profile(profile.agent_id, owner_id=owner_id)

    def set_profile_enabled(
        self,
        agent_id: str,
        *,
        enabled: bool,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict | None:
        if not isinstance(enabled, bool):
            raise ValueError("enabled must be a boolean")
        now = _now()
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT agent_id FROM agent_profiles "
                    "WHERE owner_id=:owner AND agent_id=:agent"
                ),
                {"owner": owner_id, "agent": agent_id},
            ).first()
            if row is None:
                return None
            db.execute(
                text(
                    "UPDATE agent_profiles SET enabled=:enabled, updated_at=:now "
                    "WHERE owner_id=:owner AND agent_id=:agent"
                ),
                {"enabled": enabled, "now": now, "owner": owner_id, "agent": agent_id},
            )
            record_event(
                db,
                event_type="agent",
                actor="user",
                action="agent.profile_enabled" if enabled else "agent.profile_disabled",
                entity_type="agent_profile",
                payload={"agent_id": agent_id},
            )
            db.commit()
        return self.get_profile(agent_id, owner_id=owner_id)

    def grant_project(
        self,
        agent_id: str,
        project_id: uuid.UUID,
        *,
        capabilities: list[str] | None = None,
        allowed_tools: list[str] | None = None,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        requested_capabilities = _json_set(capabilities or [], "capabilities")
        requested_tools = _json_set(allowed_tools or [], "allowed_tools")
        with self._core_store.session() as db:
            profile_row = db.execute(
                text(
                    "SELECT capabilities_json, allowed_tools_json FROM agent_profiles "
                    "WHERE owner_id=:owner AND agent_id=:agent AND enabled=1"
                ),
                {"owner": owner_id, "agent": agent_id},
            ).mappings().first()
            if profile_row is None:
                raise ValueError("Agent profile is unavailable or disabled")
            profile_capabilities = set(json.loads(profile_row["capabilities_json"]))
            profile_tools = set(json.loads(profile_row["allowed_tools_json"]))
            if not requested_capabilities <= profile_capabilities:
                raise ValueError("Project grant cannot exceed the agent profile capabilities")
            if not requested_tools <= profile_tools:
                raise ValueError("Project grant cannot exceed the agent profile tool allowlist")
            project = db.get(Project, project_id)
            if project is None:
                raise ValueError("Project not found")

            now = _now()
            db.execute(
                text(
                    """
                    INSERT INTO agent_project_grants (
                        owner_id, project_id, agent_id,
                        capabilities_json, allowed_tools_json, created_at
                    ) VALUES (
                        :owner, :project, :agent, :capabilities, :tools, :created
                    )
                    ON CONFLICT(owner_id, project_id, agent_id) DO UPDATE SET
                        capabilities_json=excluded.capabilities_json,
                        allowed_tools_json=excluded.allowed_tools_json,
                        created_at=excluded.created_at
                    """
                ),
                {
                    "owner": owner_id,
                    "project": project_id.hex,
                    "agent": agent_id,
                    "capabilities": json.dumps(sorted(requested_capabilities)),
                    "tools": json.dumps(sorted(requested_tools)),
                    "created": now,
                },
            )
            record_event(
                db,
                event_type="agent",
                actor="user",
                action="agent.project_granted",
                entity_type="agent_profile",
                payload={
                    "agent_id": agent_id,
                    "project_id": str(project_id),
                    "capabilities": sorted(requested_capabilities),
                    "allowed_tools": sorted(requested_tools),
                },
            )
            db.commit()
        return self.get_project_grant(agent_id, project_id, owner_id=owner_id)

    def get_project_grant(
        self,
        agent_id: str,
        project_id: uuid.UUID,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict | None:
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM agent_project_grants "
                    "WHERE owner_id=:owner AND project_id=:project AND agent_id=:agent"
                ),
                {"owner": owner_id, "project": project_id.hex, "agent": agent_id},
            ).mappings().first()
            if row is None:
                return None
            return {
                "owner_id": owner_id,
                "project_id": _uuid_string(row["project_id"]),
                "agent_id": agent_id,
                "capabilities": json.loads(row["capabilities_json"]),
                "allowed_tools": json.loads(row["allowed_tools_json"]),
                "created_at": row["created_at"],
            }

    def revoke_project_grant(
        self,
        agent_id: str,
        project_id: uuid.UUID,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> bool:
        with self._core_store.session() as db:
            result = db.execute(
                text(
                    "DELETE FROM agent_project_grants "
                    "WHERE owner_id=:owner AND project_id=:project AND agent_id=:agent"
                ),
                {"owner": owner_id, "project": project_id.hex, "agent": agent_id},
            )
            if result.rowcount:
                record_event(
                    db,
                    event_type="agent",
                    actor="user",
                    action="agent.project_grant_revoked",
                    entity_type="agent_profile",
                    payload={"agent_id": agent_id, "project_id": str(project_id)},
                )
                db.commit()
            return bool(result.rowcount)

    def create_plan(
        self,
        *,
        plan_id: str,
        project_id: uuid.UUID,
        title: str,
        tasks: list[dict[str, Any]],
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        if not isinstance(title, str) or not title.strip() or len(title) > 200:
            raise ValueError("Agent plan title is invalid")
        if not isinstance(tasks, list) or not 1 <= len(tasks) <= 20:
            raise ValueError("Agent plan must contain between 1 and 20 tasks")

        specs = tuple(
            AgentTaskSpec(
                task_id=item.get("task_id"),
                agent_id=item.get("agent_id"),
                description=item.get("description"),
                depends_on=tuple(item.get("depends_on") or ()),
            )
            for item in tasks
            if isinstance(item, dict)
        )
        if len(specs) != len(tasks):
            raise ValueError("Agent plan task entry is invalid")
        plan = AgentTaskPlan(
            plan_id=plan_id,
            owner_id=owner_id,
            project_id=str(project_id),
            tasks=specs,
            version=1,
        )
        order = plan.topological_order()
        now = _now()

        with self._core_store.session() as db:
            if db.get(Project, project_id) is None:
                raise ValueError("Project not found")

            for task in plan.tasks:
                profile_row = db.execute(
                    text(
                        "SELECT enabled FROM agent_profiles "
                        "WHERE owner_id=:owner AND agent_id=:agent"
                    ),
                    {"owner": owner_id, "agent": task.agent_id},
                ).mappings().first()
                if profile_row is None or not bool(profile_row["enabled"]):
                    raise ValueError("Plan references an unavailable or disabled agent")
                grant_row = db.execute(
                    text(
                        "SELECT 1 FROM agent_project_grants "
                        "WHERE owner_id=:owner AND project_id=:project AND agent_id=:agent"
                    ),
                    {
                        "owner": owner_id,
                        "project": project_id.hex,
                        "agent": task.agent_id,
                    },
                ).first()
                if grant_row is None:
                    raise ValueError("Every planned agent requires an explicit project grant")

            db.execute(
                text(
                    """
                    INSERT INTO agent_plans (
                        plan_id, owner_id, project_id, title, version,
                        status, topological_order_json, created_at, updated_at
                    ) VALUES (
                        :plan_id, :owner, :project, :title, :version,
                        'planned', :order_json, :created, :updated
                    )
                    """
                ),
                {
                    "plan_id": plan.plan_id,
                    "owner": owner_id,
                    "project": project_id.hex,
                    "title": title.strip(),
                    "version": plan.version,
                    "order_json": json.dumps(order),
                    "created": now,
                    "updated": now,
                },
            )
            for position, task in enumerate(plan.tasks):
                db.execute(
                    text(
                        """
                        INSERT INTO agent_plan_tasks (
                            plan_id, task_id, agent_id, description,
                            depends_on_json, position, status
                        ) VALUES (
                            :plan_id, :task_id, :agent_id, :description,
                            :depends_on, :position, 'planned'
                        )
                        """
                    ),
                    {
                        "plan_id": plan.plan_id,
                        "task_id": task.task_id,
                        "agent_id": task.agent_id,
                        "description": task.description,
                        "depends_on": json.dumps(task.depends_on),
                        "position": position,
                    },
                )
            record_event(
                db,
                event_type="agent_plan",
                actor="user",
                action="agent_plan.created",
                entity_type="agent_plan",
                payload={
                    "plan_id": plan.plan_id,
                    "project_id": str(project_id),
                    "task_count": len(plan.tasks),
                    "topological_order": list(order),
                    "execution_enabled": False,
                },
            )
            db.commit()
        return self.get_plan(plan_id, owner_id=owner_id)

    def list_plans(
        self,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
        project_id: uuid.UUID | None = None,
        limit: int = 50,
        offset: int = 0,
    ) -> list[dict]:
        if not 1 <= limit <= 100 or not 0 <= offset <= 100000:
            raise ValueError("Agent plan pagination is invalid")
        query = "SELECT * FROM agent_plans WHERE owner_id=:owner"
        params: dict[str, Any] = {"owner": owner_id, "limit": limit, "offset": offset}
        if project_id is not None:
            query += " AND project_id=:project"
            params["project"] = project_id.hex
        query += " ORDER BY created_at DESC, plan_id LIMIT :limit OFFSET :offset"
        with self._core_store.session() as db:
            rows = db.execute(text(query), params).mappings().all()
            return [self._plan_dict(db, dict(row)) for row in rows]

    def get_plan(
        self, plan_id: str, *, owner_id: str = ANDROID_LOCAL_OWNER_ID
    ) -> dict | None:
        with self._core_store.session() as db:
            row = db.execute(
                text("SELECT * FROM agent_plans WHERE owner_id=:owner AND plan_id=:plan"),
                {"owner": owner_id, "plan": plan_id},
            ).mappings().first()
            return self._plan_dict(db, dict(row)) if row else None

    def _plan_dict(self, db: Session, row: dict[str, Any]) -> dict:
        task_rows = db.execute(
            text(
                "SELECT * FROM agent_plan_tasks WHERE plan_id=:plan "
                "ORDER BY position, task_id"
            ),
            {"plan": row["plan_id"]},
        ).mappings().all()
        return {
            "plan_id": row["plan_id"],
            "owner_id": row["owner_id"],
            "project_id": _uuid_string(row["project_id"]),
            "title": row["title"],
            "version": int(row["version"]),
            "status": row["status"],
            "topological_order": json.loads(row["topological_order_json"]),
            "tasks": [
                {
                    "task_id": task["task_id"],
                    "agent_id": task["agent_id"],
                    "description": task["description"],
                    "depends_on": json.loads(task["depends_on_json"]),
                    "position": int(task["position"]),
                    "status": task["status"],
                }
                for task in task_rows
            ],
            "execution_enabled": False,
            "created_at": row["created_at"],
            "updated_at": row["updated_at"],
        }

    def create_run(
        self,
        *,
        run_id: str,
        agent_id: str,
        project_id: uuid.UUID,
        title: str,
        prompt: str,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        from rhm.core.agent_registry import AgentAuthorizationPolicy, AgentAuthorizationGrant
        # Run planning is permitted only for an enabled profile with an explicit
        # project grant. The control plane intentionally does not dispatch work.
        if len(prompt.strip()) == 0 or len(prompt) > 20_000:
            raise ValueError("Agent run prompt is invalid")
        if len(title.strip()) == 0 or len(title) > 200:
            raise ValueError("Agent run title is invalid")

        with self._core_store.session() as db:
            profile_row = db.execute(
                text(
                    "SELECT * FROM agent_profiles WHERE owner_id=:owner "
                    "AND agent_id=:agent AND enabled=1"
                ),
                {"owner": owner_id, "agent": agent_id},
            ).mappings().first()
            if profile_row is None:
                raise ValueError("Agent profile is unavailable or disabled")
            project = db.get(Project, project_id)
            if project is None:
                raise ValueError("Project not found")
            grant_row = db.execute(
                text(
                    "SELECT * FROM agent_project_grants WHERE owner_id=:owner "
                    "AND project_id=:project AND agent_id=:agent"
                ),
                {"owner": owner_id, "project": project_id.hex, "agent": agent_id},
            ).mappings().first()
            if grant_row is None:
                raise ValueError("Agent has no explicit grant for this project")

            profile = AgentProfile(
                agent_id=agent_id,
                name=profile_row["name"],
                role=profile_row["role"],
                instructions=profile_row["instructions"],
                description=profile_row["description"] or "",
                provider=profile_row["provider"],
                model=profile_row["model"],
                capabilities=frozenset(json.loads(profile_row["capabilities_json"])),
                allowed_tools=frozenset(json.loads(profile_row["allowed_tools_json"])),
                enabled=bool(profile_row["enabled"]),
                max_steps=int(profile_row["max_steps"]),
                timeout_seconds=int(profile_row["timeout_seconds"]),
                max_delegation_depth=int(profile_row["max_delegation_depth"]),
            )
            grant = AgentAuthorizationGrant(
                owner_id=owner_id,
                project_id=str(project_id),
                agent_id=agent_id,
                capabilities=frozenset(json.loads(grant_row["capabilities_json"])),
                allowed_tools=frozenset(json.loads(grant_row["allowed_tools_json"])),
            )
            policy = AgentAuthorizationPolicy(
                _SingleProfileRegistry(profile),
                _SingleGrantStore(grant),
            )
            decision = policy.authorize(
                owner_id=owner_id,
                project_id=str(project_id),
                agent_id=agent_id,
            )
            if decision.owner_id != owner_id:
                raise ValueError("Agent authorization scope mismatch")

            run = AgentRun(
                run_id=run_id,
                agent_id=agent_id,
                owner_id=owner_id,
                status=AgentRunStatus.PLANNED,
            )
            now = _now()
            db.execute(
                text(
                    """
                    INSERT INTO agent_runs (
                        run_id, owner_id, project_id, agent_id, title, prompt,
                        status, result, error_code, error_message, transition_count,
                        created_at, updated_at
                    ) VALUES (
                        :run_id, :owner, :project, :agent, :title, :prompt,
                        :status, NULL, NULL, NULL, :transition_count, :created, :updated
                    )
                    """
                ),
                {
                    "run_id": run.run_id,
                    "owner": owner_id,
                    "project": project_id.hex,
                    "agent": agent_id,
                    "title": title.strip(),
                    "prompt": prompt.strip(),
                    "status": run.status.value,
                    "transition_count": run.transition_count,
                    "created": now,
                    "updated": now,
                },
            )
            record_event(
                db,
                event_type="agent_run",
                actor="user",
                action="agent_run.planned",
                entity_type="agent_run",
                payload={
                    "run_id": run_id,
                    "agent_id": agent_id,
                    "project_id": str(project_id),
                    "execution_enabled": True,
                    "execution_mode": "read_only_project_context_v1",
                },
            )
            db.commit()
        return self.get_run(run_id, owner_id=owner_id)

    def _authorized_read_only_context(
        self,
        db,
        run_row: dict[str, Any],
        *,
        owner_id: str,
        tool_name: str,
        arguments: dict[str, Any] | None = None,
    ) -> dict[str, Any]:
        from rhm.core.agent_registry import (
            AgentAuthorizationPolicy,
            AgentAuthorizationGrant,
        )

        if tool_name != "project.context":
            raise PermissionError("Only the read-only project.context tool is enabled")
        if arguments is not None and set(arguments) != {"name"}:
            raise PermissionError("The read-only tool argument envelope is invalid")

        project_id = uuid.UUID(str(run_row["project_id"]))
        project = db.get(Project, project_id)
        if project is None:
            raise PermissionError("The authorized project no longer exists")
        if arguments is not None and arguments.get("name") != project.name:
            raise PermissionError("The requested project does not match the run scope")

        profile_row = db.execute(
            text(
                "SELECT * FROM agent_profiles WHERE owner_id=:owner "
                "AND agent_id=:agent AND enabled=1"
            ),
            {"owner": owner_id, "agent": run_row["agent_id"]},
        ).mappings().first()
        grant_row = db.execute(
            text(
                "SELECT * FROM agent_project_grants WHERE owner_id=:owner "
                "AND project_id=:project AND agent_id=:agent"
            ),
            {
                "owner": owner_id,
                "project": project_id.hex,
                "agent": run_row["agent_id"],
            },
        ).mappings().first()
        if profile_row is None or grant_row is None:
            raise PermissionError("The agent profile or project grant is unavailable")

        profile = AgentProfile(
            agent_id=run_row["agent_id"],
            name=profile_row["name"],
            role=profile_row["role"],
            instructions=profile_row["instructions"],
            description=profile_row["description"] or "",
            provider=profile_row["provider"],
            model=profile_row["model"],
            capabilities=frozenset(json.loads(profile_row["capabilities_json"])),
            allowed_tools=frozenset(json.loads(profile_row["allowed_tools_json"])),
            enabled=bool(profile_row["enabled"]),
            max_steps=int(profile_row["max_steps"]),
            timeout_seconds=int(profile_row["timeout_seconds"]),
            max_delegation_depth=int(profile_row["max_delegation_depth"]),
        )
        if profile.provider == "ollama":
            raise PermissionError("The Android agent runtime only accepts cloud providers")

        grant = AgentAuthorizationGrant(
            owner_id=owner_id,
            project_id=str(project_id),
            agent_id=run_row["agent_id"],
            capabilities=frozenset(json.loads(grant_row["capabilities_json"])),
            allowed_tools=frozenset(json.loads(grant_row["allowed_tools_json"])),
        )
        policy = AgentAuthorizationPolicy(
            _SingleProfileRegistry(profile),
            _SingleGrantStore(grant),
        )
        decision = policy.authorize(
            owner_id=owner_id,
            project_id=str(project_id),
            agent_id=run_row["agent_id"],
            requested_capabilities=frozenset({"project.read"}),
            requested_tools=frozenset({"project.context"}),
        )
        if (
            decision.owner_id != owner_id
            or decision.project_id != str(project_id)
            or decision.allowed_tools != frozenset({"project.context"})
            or decision.capabilities != frozenset({"project.read"})
        ):
            raise PermissionError("The agent is not authorized for this read-only operation")

        return {
            "run_id": run_row["run_id"],
            "owner_id": owner_id,
            "project_id": str(project_id),
            "project_name": project.name,
            "agent_id": run_row["agent_id"],
            "agent_name": profile.name,
            "agent_instructions": profile.instructions,
            "provider": profile.provider,
            "model": profile.model,
            "title": run_row["title"],
            "prompt": run_row["prompt"],
            "timeout_seconds": min(profile.timeout_seconds, 120),
            "tool_name": tool_name,
        }

    def start_run_for_execution(
        self,
        run_id: str,
        *,
        confirmed: bool,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        if confirmed is not True:
            raise ValueError("Explicit execution confirmation is required")
        now = _now()
        with self._core_store.session() as db:
            row = db.execute(
                text("SELECT * FROM agent_runs WHERE owner_id=:owner AND run_id=:run"),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            if row is None:
                raise KeyError("Agent run not found")
            if row["status"] != AgentRunStatus.PLANNED.value:
                raise ValueError("Only a planned agent run can be executed")

            active = db.execute(
                text(
                    "SELECT run_id FROM agent_runs WHERE owner_id=:owner "
                    "AND status IN ('queued','assigned','running') AND run_id<>:run "
                    "LIMIT 1"
                ),
                {"owner": owner_id, "run": run_id},
            ).first()
            if active is not None:
                raise RuntimeError("The Android agent concurrency limit is one active run")

            context = self._authorized_read_only_context(
                db,
                dict(row),
                owner_id=owner_id,
                tool_name="project.context",
            )

            run = AgentRun(
                run_id=row["run_id"],
                agent_id=row["agent_id"],
                owner_id=owner_id,
                status=AgentRunStatus.PLANNED,
                transition_count=int(row["transition_count"]),
            )
            run.transition(AgentRunStatus.QUEUED)
            run.transition(AgentRunStatus.ASSIGNED)
            run.transition(AgentRunStatus.RUNNING)
            result = db.execute(
                text(
                    """
                    UPDATE agent_runs SET status=:status,
                        transition_count=:count, started_at=:now,
                        completed_at=NULL, updated_at=:now
                    WHERE owner_id=:owner AND run_id=:run AND status='planned'
                    """
                ),
                {
                    "status": run.status.value,
                    "count": run.transition_count,
                    "now": now,
                    "owner": owner_id,
                    "run": run_id,
                },
            )
            if result.rowcount != 1:
                raise RuntimeError("Agent run changed before execution could start")
            record_event(
                db,
                event_type="agent_run",
                actor="user",
                action="agent_run.execution_started",
                entity_type="agent_run",
                payload={
                    "run_id": run_id,
                    "agent_id": row["agent_id"],
                    "project_id": context["project_id"],
                    "tool": "project.context",
                    "policy_version": "android-read-only-v1",
                },
            )
            db.commit()
        return context

    def revalidate_running_tool(
        self,
        run_id: str,
        *,
        tool_name: str,
        arguments: dict[str, Any],
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        with self._core_store.session() as db:
            return self.revalidate_running_tool_in_session(
                db,
                run_id,
                tool_name=tool_name,
                arguments=arguments,
                owner_id=owner_id,
            )

    def revalidate_running_tool_in_session(
        self,
        db,
        run_id: str,
        *,
        tool_name: str,
        arguments: dict[str, Any],
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        """Lock the SQLite writer slot, then revalidate in the dispatch transaction.

        The no-op UPDATE obtains SQLite's reserved write lock before reading the
        grant/profile. In WAL mode, a plain SELECT would only hold a snapshot and
        would still permit another connection to revoke the grant before tool
        dispatch. Holding this transaction through the read makes revocation
        serialize before or after the authorized operation.
        """
        locked = db.execute(
            text(
                "UPDATE agent_runs SET updated_at=updated_at "
                "WHERE owner_id=:owner AND run_id=:run AND status=:running"
            ),
            {
                "owner": owner_id,
                "run": run_id,
                "running": AgentRunStatus.RUNNING.value,
            },
        )
        if locked.rowcount != 1:
            raise RuntimeError("Agent run is no longer active")
        row = db.execute(
            text("SELECT * FROM agent_runs WHERE owner_id=:owner AND run_id=:run"),
            {"owner": owner_id, "run": run_id},
        ).mappings().first()
        if row is None:
            raise KeyError("Agent run not found")
        if row["status"] != AgentRunStatus.RUNNING.value:
            raise RuntimeError("Agent run is no longer active")
        return self._authorized_read_only_context(
            db,
            dict(row),
            owner_id=owner_id,
            tool_name=tool_name,
            arguments=arguments,
        )

    def finish_run(
        self,
        run_id: str,
        *,
        result_text: str,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        if not isinstance(result_text, str) or not result_text.strip() or len(result_text) > 100_000:
            raise ValueError("Agent result is invalid")
        with self._core_store.session() as db:
            row = db.execute(
                text("SELECT * FROM agent_runs WHERE owner_id=:owner AND run_id=:run"),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            if row is None:
                raise KeyError("Agent run not found")
            if row["status"] == AgentRunStatus.CANCELLED.value:
                return self._run_dict(dict(row))
            run = AgentRun(
                run_id=row["run_id"],
                agent_id=row["agent_id"],
                owner_id=owner_id,
                status=AgentRunStatus(row["status"]),
                transition_count=int(row["transition_count"]),
            )
            run.transition(AgentRunStatus.COMPLETED, result=result_text.strip())
            now = _now()
            updated = db.execute(
                text(
                    """
                    UPDATE agent_runs SET status=:status, result=:result,
                        error_code=NULL, error_message=NULL,
                        transition_count=:count, completed_at=:now, updated_at=:now
                    WHERE owner_id=:owner AND run_id=:run AND status='running'
                    """
                ),
                {
                    "status": run.status.value,
                    "result": run.result,
                    "count": run.transition_count,
                    "now": now,
                    "owner": owner_id,
                    "run": run_id,
                },
            )
            if updated.rowcount != 1:
                db.rollback()
                current = self.get_run(run_id, owner_id=owner_id)
                if current is not None and current["status"] == AgentRunStatus.CANCELLED.value:
                    return current
                raise ValueError("Agent run changed before completion could be committed")
            record_event(
                db,
                event_type="agent_run",
                actor="rhm",
                action="agent_run.completed",
                entity_type="agent_run",
                payload={
                    "run_id": run_id,
                    "result_characters": len(result_text),
                    "execution_mode": "read_only_project_context_v1",
                },
            )
            db.commit()
        return self.get_run(run_id, owner_id=owner_id)

    def fail_run(
        self,
        run_id: str,
        *,
        error_code: str = "agent_execution_failed",
        error_message: str = "The read-only agent execution could not be completed.",
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict | None:
        if error_code not in {
            "agent_execution_failed",
            "agent_provider_unavailable",
            "agent_execution_interrupted",
            "agent_result_invalid",
        }:
            error_code = "agent_execution_failed"
        with self._core_store.session() as db:
            row = db.execute(
                text("SELECT * FROM agent_runs WHERE owner_id=:owner AND run_id=:run"),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            if row is None:
                return None
            if row["status"] == AgentRunStatus.CANCELLED.value:
                return self._run_dict(dict(row))
            if row["status"] != AgentRunStatus.RUNNING.value:
                return self._run_dict(dict(row))
            run = AgentRun(
                run_id=row["run_id"],
                agent_id=row["agent_id"],
                owner_id=owner_id,
                status=AgentRunStatus(row["status"]),
                transition_count=int(row["transition_count"]),
            )
            run.transition(
                AgentRunStatus.FAILED,
                error_code=error_code,
                error_message=error_message,
            )
            now = _now()
            updated = db.execute(
                text(
                    """
                    UPDATE agent_runs SET status=:status, error_code=:code,
                        error_message=:message, transition_count=:count,
                        completed_at=:now, updated_at=:now
                    WHERE owner_id=:owner AND run_id=:run AND status='running'
                    """
                ),
                {
                    "status": run.status.value,
                    "code": run.error_code,
                    "message": run.error_message,
                    "count": run.transition_count,
                    "now": now,
                    "owner": owner_id,
                    "run": run_id,
                },
            )
            if updated.rowcount != 1:
                db.rollback()
                return self.get_run(run_id, owner_id=owner_id)
            record_event(
                db,
                event_type="agent_run",
                actor="rhm",
                action="agent_run.failed",
                entity_type="agent_run",
                payload={"run_id": run_id, "error_code": error_code},
            )
            db.commit()
        return self.get_run(run_id, owner_id=owner_id)

    def recover_interrupted_runs(
        self,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> int:
        recovered = 0
        with self._core_store.session() as db:
            rows = db.execute(
                text(
                    "SELECT * FROM agent_runs WHERE owner_id=:owner "
                    "AND status IN ('queued','assigned','running')"
                ),
                {"owner": owner_id},
            ).mappings().all()
            for row in rows:
                run = AgentRun(
                    run_id=row["run_id"],
                    agent_id=row["agent_id"],
                    owner_id=owner_id,
                    status=AgentRunStatus(row["status"]),
                    transition_count=int(row["transition_count"]),
                )
                if run.status is AgentRunStatus.QUEUED:
                    run.transition(AgentRunStatus.ASSIGNED)
                if run.status is AgentRunStatus.ASSIGNED:
                    run.transition(AgentRunStatus.RUNNING)
                run.transition(
                    AgentRunStatus.FAILED,
                    error_code="agent_execution_interrupted",
                    error_message="Agent execution stopped when RHM was interrupted.",
                )
                now = _now()
                db.execute(
                    text(
                        """
                        UPDATE agent_runs SET status='failed',
                            error_code='agent_execution_interrupted',
                            error_message='Agent execution stopped when RHM was interrupted.',
                            transition_count=:count, completed_at=:now, updated_at=:now
                        WHERE owner_id=:owner AND run_id=:run
                          AND status IN ('queued','assigned','running')
                        """
                    ),
                    {
                        "count": run.transition_count,
                        "now": now,
                        "owner": owner_id,
                        "run": row["run_id"],
                    },
                )
                record_event(
                    db,
                    event_type="agent_run",
                    actor="system",
                    action="agent_run.recovered_after_interruption",
                    entity_type="agent_run",
                    payload={"run_id": row["run_id"], "error_code": run.error_code},
                )
                recovered += 1
            if recovered:
                db.commit()
        return recovered

    def approve_action_envelope(
        self,
        run_id: str,
        *,
        envelope_digest: str,
        arguments_sha256: str,
        tool_name: str,
        policy_version: str,
        issued_at: float,
        expires_at: float,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        if tool_name != "project.context":
            raise PermissionError("Only project.context can receive an Android action approval")
        for digest in (envelope_digest, arguments_sha256):
            if not isinstance(digest, str) or len(digest) != 64:
                raise ValueError("Action approval digests must be SHA-256 values")
        if policy_version != "android-agent-read-only-v1":
            raise PermissionError("Unsupported action policy version")
        now = time.time()
        if issued_at > now + 5 or expires_at <= now or expires_at - issued_at > 30:
            raise PermissionError("Action approval is expired or outside its validity window")

        project_name = self._project_name_for_run(run_id, owner_id)
        context = self.revalidate_running_tool(
            run_id,
            tool_name=tool_name,
            arguments={"name": project_name},
            owner_id=owner_id,
        )
        authorization_id = uuid.uuid4().hex
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT status, agent_id, project_id FROM agent_runs "
                    "WHERE owner_id=:owner AND run_id=:run"
                ),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            if row is None or row["status"] != AgentRunStatus.RUNNING.value:
                raise PermissionError("A running agent task is required for action approval")
            if (
                row["agent_id"] != context["agent_id"]
                or str(uuid.UUID(str(row["project_id"]))) != context["project_id"]
            ):
                raise PermissionError("Action approval scope changed before persistence")
            db.execute(
                text(
                    """
                    INSERT INTO agent_action_authorizations (
                        authorization_id, owner_id, run_id, agent_id, project_id,
                        tool_name, arguments_sha256, envelope_sha256, policy_version,
                        approved_by, approved_at, expires_at, consumed_at
                    ) VALUES (
                        :authorization_id, :owner, :run, :agent, :project,
                        :tool, :arguments_sha256, :envelope_sha256, :policy,
                        :approved_by, :approved_at, :expires_at, NULL
                    )
                    """
                ),
                {
                    "authorization_id": authorization_id,
                    "owner": owner_id,
                    "run": run_id,
                    "agent": context["agent_id"],
                    "project": uuid.UUID(context["project_id"]).hex,
                    "tool": tool_name,
                    "arguments_sha256": arguments_sha256,
                    "envelope_sha256": envelope_digest,
                    "policy": policy_version,
                    "approved_by": owner_id,
                    "approved_at": now,
                    "expires_at": expires_at,
                },
            )
            record_event(
                db,
                event_type="agent_run",
                actor="user",
                action="agent_action.approved",
                entity_type="agent_run",
                payload={
                    "run_id": run_id,
                    "authorization_id": authorization_id,
                    "tool": tool_name,
                    "envelope_sha256": envelope_digest,
                    "policy_version": policy_version,
                    "expires_at": expires_at,
                },
            )
            db.commit()
        return {
            "authorization_id": authorization_id,
            "run_id": run_id,
            "envelope_sha256": envelope_digest,
            "expires_at": expires_at,
        }

    def _project_name_for_run(
        self,
        run_id: str,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> str:
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT project_id FROM agent_runs "
                    "WHERE owner_id=:owner AND run_id=:run"
                ),
                {"owner": owner_id, "run": run_id},
            ).first()
            if row is None:
                raise KeyError("Agent run project not found")
            project = db.get(Project, uuid.UUID(str(row[0])))
            if project is None:
                raise KeyError("Agent run project no longer exists")
            return project.name

    def consume_action_envelope(
        self,
        run_id: str,
        *,
        envelope_digest: str,
        arguments_sha256: str,
        tool_name: str,
        policy_version: str,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        if tool_name != "project.context":
            raise PermissionError("Only project.context can be dispatched on Android")
        if policy_version != "android-agent-read-only-v1":
            raise PermissionError("Unsupported action policy version")
        project_name = self._project_name_for_run(run_id, owner_id)
        context = self.revalidate_running_tool(
            run_id,
            tool_name=tool_name,
            arguments={"name": project_name},
            owner_id=owner_id,
        )
        now = time.time()
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM agent_action_authorizations "
                    "WHERE owner_id=:owner AND run_id=:run"
                ),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            if row is None:
                raise PermissionError("No current user approval exists for this action")
            expected = {
                "agent_id": context["agent_id"],
                "project_id": uuid.UUID(context["project_id"]).hex,
                "tool_name": tool_name,
                "arguments_sha256": arguments_sha256,
                "envelope_sha256": envelope_digest,
                "policy_version": policy_version,
                "approved_by": owner_id,
            }
            if any(row[key] != value for key, value in expected.items()):
                raise PermissionError("Stored user approval does not match this action")
            if row["consumed_at"] is not None or row["expires_at"] <= now:
                raise PermissionError("Action approval has expired or was already consumed")
            result = db.execute(
                text(
                    """
                    UPDATE agent_action_authorizations
                    SET consumed_at=:now
                    WHERE authorization_id=:id AND owner_id=:owner
                      AND run_id=:run AND consumed_at IS NULL AND expires_at>:now
                    """
                ),
                {
                    "now": now,
                    "id": row["authorization_id"],
                    "owner": owner_id,
                    "run": run_id,
                },
            )
            if result.rowcount != 1:
                raise PermissionError("Action approval was already consumed or expired")
            record_event(
                db,
                event_type="agent_run",
                actor="rhm",
                action="agent_action.authorization_consumed",
                entity_type="agent_run",
                payload={
                    "run_id": run_id,
                    "authorization_id": row["authorization_id"],
                    "tool": tool_name,
                    "envelope_sha256": envelope_digest,
                },
            )
            db.commit()
        return context

    def list_runs(
        self,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
        project_id: uuid.UUID | None = None,
        agent_id: str | None = None,
        limit: int = 50,
        offset: int = 0,
    ) -> list[dict]:
        if not 1 <= limit <= 100 or not 0 <= offset <= 100000:
            raise ValueError("Agent run pagination is invalid")
        statement = "SELECT * FROM agent_runs WHERE owner_id=:owner"
        params: dict[str, Any] = {"owner": owner_id, "limit": limit, "offset": offset}
        if project_id is not None:
            statement += " AND project_id=:project"
            params["project"] = project_id.hex
        if agent_id is not None:
            statement += " AND agent_id=:agent"
            params["agent"] = agent_id
        statement += " ORDER BY created_at DESC, run_id LIMIT :limit OFFSET :offset"
        with self._core_store.session() as db:
            rows = db.execute(text(statement), params).mappings().all()
            return [self._run_dict(dict(row)) for row in rows]

    def get_run(
        self, run_id: str, *, owner_id: str = ANDROID_LOCAL_OWNER_ID
    ) -> dict | None:
        with self._core_store.session() as db:
            row = db.execute(
                text("SELECT * FROM agent_runs WHERE owner_id=:owner AND run_id=:run"),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            return self._run_dict(dict(row)) if row else None

    def cancel_run(
        self,
        run_id: str,
        *,
        confirmed: bool,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict | None:
        if not confirmed:
            raise ValueError("Explicit cancellation confirmation is required")
        with self._core_store.session() as db:
            row = db.execute(
                text("SELECT * FROM agent_runs WHERE owner_id=:owner AND run_id=:run"),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            if row is None:
                return None
            run = AgentRun(
                run_id=row["run_id"],
                agent_id=row["agent_id"],
                owner_id=row["owner_id"],
                status=AgentRunStatus(row["status"]),
                result=row["result"],
                error_code=row["error_code"],
                error_message=row["error_message"],
                transition_count=int(row["transition_count"]),
            )
            if run.status not in {AgentRunStatus.PLANNED, AgentRunStatus.RUNNING}:
                raise ValueError("Only a planned or running agent run can be cancelled")
            previous_status = run.status
            run.transition(AgentRunStatus.CANCELLED)
            now = _now()
            updated = db.execute(
                text(
                    """
                    UPDATE agent_runs SET status=:status, transition_count=:count,
                    completed_at=:completed, updated_at=:updated
                    WHERE owner_id=:owner AND run_id=:run AND status=:previous
                    """
                ),
                {
                    "status": run.status.value,
                    "count": run.transition_count,
                    "completed": now if previous_status is AgentRunStatus.RUNNING else None,
                    "updated": now,
                    "owner": owner_id,
                    "run": run_id,
                    "previous": previous_status.value,
                },
            )
            if updated.rowcount != 1:
                db.rollback()
                raise ValueError("Agent run changed before cancellation could be committed")
            record_event(
                db,
                event_type="agent_run",
                actor="user",
                action=(
                    "agent_run.cancel_requested"
                    if previous_status is AgentRunStatus.RUNNING
                    else "agent_run.cancelled"
                ),
                entity_type="agent_run",
                payload={
                    "run_id": run_id,
                    "execution_mode": "read_only_project_context_v1",
                },
            )
            db.commit()
        return self.get_run(run_id, owner_id=owner_id)

    def create_approval(
        self,
        *,
        approval_id: str,
        run_id: str,
        summary: str,
        operation_name: str,
        operation_arguments: object,
        requested_capabilities: list[str] | None = None,
        requested_tools: list[str] | None = None,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict:
        from rhm.core.agent_registry import AgentAuthorizationGrant
        if not operation_name.strip() or len(operation_name) > 128:
            raise ValueError("Approval operation name is invalid")
        arguments_json = _safe_operation_arguments(operation_arguments)
        capabilities = _json_set(requested_capabilities or [], "requested_capabilities")
        tools = _json_set(requested_tools or [operation_name], "requested_tools")
        if operation_name not in tools:
            raise ValueError("Approval operation must be included in requested_tools")

        with self._core_store.session() as db:
            run_row = db.execute(
                text(
                    "SELECT * FROM agent_runs WHERE owner_id=:owner AND run_id=:run"
                ),
                {"owner": owner_id, "run": run_id},
            ).mappings().first()
            if run_row is None:
                raise ValueError("Agent run not found")
            if run_row["status"] not in {AgentRunStatus.PLANNED.value}:
                raise ValueError("Approval can only be requested for an unstarted plan")
            profile_row = db.execute(
                text(
                    "SELECT * FROM agent_profiles WHERE owner_id=:owner "
                    "AND agent_id=:agent AND enabled=1"
                ),
                {"owner": owner_id, "agent": run_row["agent_id"]},
            ).mappings().first()
            grant_row = db.execute(
                text(
                    "SELECT * FROM agent_project_grants WHERE owner_id=:owner "
                    "AND project_id=:project AND agent_id=:agent"
                ),
                {
                    "owner": owner_id,
                    "project": run_row["project_id"],
                    "agent": run_row["agent_id"],
                },
            ).mappings().first()
            if profile_row is None or grant_row is None:
                raise ValueError("Agent project authorization is unavailable")
            grant = AgentAuthorizationGrant(
                owner_id=owner_id,
                project_id=_uuid_string(run_row["project_id"]) or "",
                agent_id=run_row["agent_id"],
                capabilities=frozenset(json.loads(grant_row["capabilities_json"])),
                allowed_tools=frozenset(json.loads(grant_row["allowed_tools_json"])),
            )
            profile_capabilities = frozenset(json.loads(profile_row["capabilities_json"]))
            profile_tools = frozenset(json.loads(profile_row["allowed_tools_json"]))
            effective_capabilities = profile_capabilities & grant.capabilities
            effective_tools = profile_tools & grant.allowed_tools
            if not capabilities <= effective_capabilities:
                raise ValueError("Requested capability is not granted to this project")
            if not tools <= effective_tools:
                raise ValueError("Requested tool is not granted to this project")
            request = AgentApprovalRequest(
                approval_id=approval_id,
                owner_id=owner_id,
                project_id=_uuid_string(run_row["project_id"]) or "",
                agent_id=run_row["agent_id"],
                run_id=run_id,
                summary=summary.strip(),
                requested_capabilities=capabilities,
                requested_tools=tools,
            )
            now = _now()
            db.execute(
                text(
                    """
                    INSERT INTO agent_approvals (
                        approval_id, owner_id, project_id, agent_id, run_id,
                        summary, operation_name, operation_arguments_json,
                        requested_capabilities_json, requested_tools_json,
                        status, decision_note, decided_by_owner_id, revision,
                        requested_at, decided_at
                    ) VALUES (
                        :approval_id, :owner, :project, :agent, :run,
                        :summary, :operation, :arguments,
                        :capabilities, :tools,
                        :status, NULL, NULL, 1, :requested, NULL
                    )
                    """
                ),
                {
                    "approval_id": request.approval_id,
                    "owner": owner_id,
                    "project": run_row["project_id"],
                    "agent": run_row["agent_id"],
                    "run": run_id,
                    "summary": request.summary,
                    "operation": operation_name,
                    "arguments": arguments_json,
                    "capabilities": json.dumps(sorted(capabilities)),
                    "tools": json.dumps(sorted(tools)),
                    "status": AgentApprovalStatus.PENDING.value,
                    "requested": now,
                },
            )
            record_event(
                db,
                event_type="agent_approval",
                actor="agent",
                action="agent_approval.requested",
                entity_type="agent_approval",
                payload={
                    "approval_id": approval_id,
                    "run_id": run_id,
                    "agent_id": run_row["agent_id"],
                    "operation_name": operation_name,
                    "execution_enabled": False,
                },
            )
            db.commit()
        return self.get_approval(approval_id, owner_id=owner_id)

    def list_approvals(
        self,
        *,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
        status: str | None = None,
        limit: int = 50,
        offset: int = 0,
    ) -> list[dict]:
        if not 1 <= limit <= 100 or not 0 <= offset <= 100000:
            raise ValueError("Approval pagination is invalid")
        statement = "SELECT * FROM agent_approvals WHERE owner_id=:owner"
        params: dict[str, Any] = {"owner": owner_id, "limit": limit, "offset": offset}
        if status is not None:
            if status not in {item.value for item in AgentApprovalStatus}:
                raise ValueError("Approval status is invalid")
            statement += " AND status=:status"
            params["status"] = status
        statement += " ORDER BY requested_at DESC, approval_id LIMIT :limit OFFSET :offset"
        with self._core_store.session() as db:
            rows = db.execute(text(statement), params).mappings().all()
            return [self._approval_dict(dict(row)) for row in rows]

    def get_approval(
        self, approval_id: str, *, owner_id: str = ANDROID_LOCAL_OWNER_ID
    ) -> dict | None:
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM agent_approvals "
                    "WHERE owner_id=:owner AND approval_id=:approval"
                ),
                {"owner": owner_id, "approval": approval_id},
            ).mappings().first()
            return self._approval_dict(dict(row)) if row else None

    def decide_approval(
        self,
        approval_id: str,
        *,
        decision: str,
        note: str | None = None,
        confirmed: bool,
        owner_id: str = ANDROID_LOCAL_OWNER_ID,
    ) -> dict | None:
        if not confirmed:
            raise ValueError("Explicit approval decision confirmation is required")
        if decision not in {
            AgentApprovalStatus.APPROVED.value,
            AgentApprovalStatus.REJECTED.value,
            AgentApprovalStatus.CANCELLED.value,
        }:
            raise ValueError("Approval decision is invalid")
        if note is not None and len(note) > 2000:
            raise ValueError("Approval note is too long")
        with self._core_store.session() as db:
            row = db.execute(
                text(
                    "SELECT * FROM agent_approvals "
                    "WHERE owner_id=:owner AND approval_id=:approval"
                ),
                {"owner": owner_id, "approval": approval_id},
            ).mappings().first()
            if row is None:
                return None
            current = AgentApprovalRecord(
                request=AgentApprovalRequest(
                    approval_id=row["approval_id"],
                    owner_id=row["owner_id"],
                    project_id=str(row["project_id"]),
                    agent_id=row["agent_id"],
                    run_id=row["run_id"],
                    summary=row["summary"],
                    requested_capabilities=frozenset(json.loads(row["requested_capabilities_json"])),
                    requested_tools=frozenset(json.loads(row["requested_tools_json"])),
                ),
                status=AgentApprovalStatus(row["status"]),
                decision_note=row["decision_note"],
                decided_by_owner_id=row["decided_by_owner_id"],
                revision=int(row["revision"]),
            )
            if current.status is not AgentApprovalStatus.PENDING:
                raise ValueError("Approval has already reached a final decision")
            updated = AgentApprovalRecord(
                request=current.request,
                status=AgentApprovalStatus(decision),
                decision_note=note,
                decided_by_owner_id=owner_id,
                revision=current.revision + 1,
            )
            now = _now()
            result = db.execute(
                text(
                    """
                    UPDATE agent_approvals SET status=:status, decision_note=:note,
                    decided_by_owner_id=:owner, revision=:revision, decided_at=:decided
                    WHERE owner_id=:owner AND approval_id=:approval AND status='pending'
                    """
                ),
                {
                    "status": updated.status.value,
                    "note": note,
                    "owner": owner_id,
                    "revision": updated.revision,
                    "decided": now,
                    "approval": approval_id,
                },
            )
            if result.rowcount != 1:
                db.rollback()
                raise ValueError("Approval has already reached a final decision")
            record_event(
                db,
                event_type="agent_approval",
                actor="user",
                action=f"agent_approval.{decision}",
                entity_type="agent_approval",
                payload={
                    "approval_id": approval_id,
                    "run_id": row["run_id"],
                    "revision": updated.revision,
                    "execution_enabled": False,
                },
            )
            db.commit()
        return self.get_approval(approval_id, owner_id=owner_id)


class _SingleProfileRegistry:
    def __init__(self, profile: AgentProfile):
        self.profile = profile
    def get(self, agent_id: str, *, owner_id: str):
        if agent_id == self.profile.agent_id:
            return self.profile
        return None


class _SingleGrantStore:
    def __init__(self, grant: AgentAuthorizationGrant):
        self.grant = grant
    def get(self, owner_id: str, project_id: str, agent_id: str):
        if (owner_id, project_id, agent_id) == (
            self.grant.owner_id,
            self.grant.project_id,
            self.grant.agent_id,
        ):
            return self.grant
        return None
