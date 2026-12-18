from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from typing import Any
from uuid import UUID

from sqlalchemy.orm import Session

from rhm.core.memory import search_memory_for_context
from rhm.core.projects import get_project, list_projects
from rhm.core.service import RHMService
from rhm.core.tasks import get_task, list_tasks
from rhm.core.tool_gateway import (
    ToolPolicy,
    ToolRequest,
    ToolResponse,
    ToolRisk,
    execute_tool,
    make_tool_request,
)

ToolHandler = Callable[[Session, dict[str, Any], str | None], dict[str, Any]]


@dataclass(frozen=True)
class ToolSpec:
    name: str
    description: str
    input_schema: dict[str, Any]
    risk: ToolRisk
    handler: ToolHandler

    @property
    def read_only(self) -> bool:
        return self.risk == ToolRisk.READ_ONLY


class ToolRegistry:
    """Explicit allow-list of tools available to the RHM agent."""

    def __init__(self) -> None:
        self._tools: dict[str, ToolSpec] = {}
        self._policy = ToolPolicy()

    def register(self, spec: ToolSpec) -> None:
        if spec.name in self._tools:
            raise ValueError(f"Tool already registered: {spec.name}")
        self._tools[spec.name] = spec

    def get(self, name: str) -> ToolSpec:
        try:
            return self._tools[name]
        except KeyError as exc:
            raise ValueError(f"Tool is not registered: {name}") from exc

    def list(self) -> list[ToolSpec]:
        return list(self._tools.values())

    def execute(
        self,
        db: Session,
        name: str,
        arguments: dict[str, Any],
        *,
        project_name: str | None = None,
    ) -> ToolResponse:
        request: ToolRequest = make_tool_request(db, name, arguments)
        spec = self._tools.get(request.name)
        handler = (
            (lambda session, args: spec.handler(session, args, project_name))
            if spec is not None
            else None
        )
        return execute_tool(
            db,
            request=request,
            risk=spec.risk if spec else None,
            handler=handler,
            input_schema=spec.input_schema if spec else None,
            policy=self._policy,
        )


def _require_string(arguments: dict[str, Any], key: str) -> str:
    value = arguments.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"Missing required string argument: {key}")
    return value.strip()


def _optional_limit(arguments: dict[str, Any], default: int = 10, maximum: int = 50) -> int:
    value = arguments.get("limit", default)
    if isinstance(value, bool) or not isinstance(value, int):
        raise TypeError("limit must be an integer")
    if value < 1 or value > maximum:
        raise ValueError(f"limit must be between 1 and {maximum}")
    return value


def _memory_search(
    db: Session,
    arguments: dict[str, Any],
    project_name: str | None,
) -> dict[str, Any]:
    query = _require_string(arguments, "query")
    limit = _optional_limit(arguments)
    memories = search_memory_for_context(
        db,
        query,
        project_name=project_name,
        limit=limit,
    )
    return {
        "memories": [
            {
                "id": str(memory.id),
                "kind": memory.kind,
                "content": memory.content,
                "importance": memory.importance,
                "confidence": memory.confidence,
                "project_id": str(memory.project_id) if memory.project_id else None,
                "source": memory.source,
                "expires_at": memory.expires_at.isoformat() if memory.expires_at else None,
            }
            for memory in memories
        ]
    }


def _project_get(
    db: Session,
    arguments: dict[str, Any],
    _project_name: str | None,
) -> dict[str, Any]:
    name = _require_string(arguments, "name")
    project = get_project(db, name)
    if project is None:
        return {"project": None}
    return {
        "project": {
            "id": str(project.id),
            "name": project.name,
            "description": project.description,
            "status": project.status,
            "created_at": project.created_at.isoformat(),
            "updated_at": project.updated_at.isoformat(),
        }
    }


def _project_list(
    db: Session,
    arguments: dict[str, Any],
    _project_name: str | None,
) -> dict[str, Any]:
    limit = _optional_limit(arguments, default=50, maximum=100)
    projects = list_projects(db, limit=limit)
    return {
        "projects": [
            {
                "id": str(project.id),
                "name": project.name,
                "description": project.description,
                "status": project.status,
            }
            for project in projects
        ]
    }


def _project_context(
    db: Session,
    arguments: dict[str, Any],
    _project_name: str | None,
) -> dict[str, Any]:
    name = _require_string(arguments, "name")
    return RHMService(db).project_context(name)


def _task_get(
    db: Session,
    arguments: dict[str, Any],
    _project_name: str | None,
) -> dict[str, Any]:
    raw_id = _require_string(arguments, "id")
    try:
        task_id = UUID(raw_id)
    except ValueError:
        raise ValueError("id must be a valid task UUID") from None
    task = get_task(db, task_id)
    if task is None:
        return {"task": None}
    return {
        "task": {
            "id": str(task.id),
            "title": task.title,
            "description": task.description,
            "status": task.status,
            "priority": task.priority,
            "project_id": str(task.project_id) if task.project_id else None,
        }
    }


def _task_list(
    db: Session,
    arguments: dict[str, Any],
    _project_name: str | None,
) -> dict[str, Any]:
    project_name = arguments.get("project")
    if project_name is not None and (
        not isinstance(project_name, str) or not project_name.strip()
    ):
        raise ValueError("project must be a non-empty string when provided")

    limit = _optional_limit(arguments)
    tasks = list_tasks(db, project_name.strip() if project_name else None, limit=limit)
    return {
        "tasks": [
            {
                "id": str(task.id),
                "title": task.title,
                "description": task.description,
                "status": task.status,
                "priority": task.priority,
                "project_id": str(task.project_id) if task.project_id else None,
            }
            for task in tasks
        ]
    }


def build_default_registry() -> ToolRegistry:
    registry = ToolRegistry()

    registry.register(
        ToolSpec(
            name="memory.search",
            description="Search RHM persistent memories by text.",
            input_schema={
                "type": "object",
                "properties": {
                    "query": {"type": "string", "description": "Text to search for."},
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 50,
                        "default": 10,
                    },
                },
                "required": ["query"],
            },
            risk=ToolRisk.READ_ONLY,
            handler=_memory_search,
        )
    )
    registry.register(
        ToolSpec(
            name="project.get",
            description="Get one project by its exact name.",
            input_schema={
                "type": "object",
                "properties": {
                    "name": {"type": "string", "description": "Exact project name."},
                },
                "required": ["name"],
            },
            risk=ToolRisk.READ_ONLY,
            handler=_project_get,
        )
    )
    registry.register(
        ToolSpec(
            name="project.list",
            description="List all RHM projects.",
            input_schema={
                "type": "object",
                "properties": {
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 100,
                        "default": 50,
                    },
                },
            },
            risk=ToolRisk.READ_ONLY,
            handler=_project_list,
        )
    )
    registry.register(
        ToolSpec(
            name="project.context",
            description="Get bounded project context, including open tasks and relevant memories.",
            input_schema={
                "type": "object",
                "properties": {
                    "name": {"type": "string", "description": "Exact project name."},
                },
                "required": ["name"],
            },
            risk=ToolRisk.READ_ONLY,
            handler=_project_context,
        )
    )
    registry.register(
        ToolSpec(
            name="task.get",
            description="Get one task by its UUID.",
            input_schema={
                "type": "object",
                "properties": {
                    "id": {"type": "string", "description": "Task UUID."},
                },
                "required": ["id"],
            },
            risk=ToolRisk.READ_ONLY,
            handler=_task_get,
        )
    )
    registry.register(
        ToolSpec(
            name="task.list",
            description="List recent RHM tasks, optionally filtered by project.",
            input_schema={
                "type": "object",
                "properties": {
                    "project": {
                        "type": "string",
                        "description": "Optional exact project name.",
                    },
                    "limit": {
                        "type": "integer",
                        "minimum": 1,
                        "maximum": 50,
                        "default": 10,
                    },
                },
            },
            risk=ToolRisk.READ_ONLY,
            handler=_task_list,
        )
    )

    return registry
