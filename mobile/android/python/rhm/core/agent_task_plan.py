"""Vendored from rhm-personal-ai-core at source pin fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f."""

"""Database-independent contracts for bounded multi-agent task plans.

These contracts validate a proposed task graph. They do not resolve agent identities,
authorize execution, schedule work, invoke tools, or persist plans.
"""

from __future__ import annotations

from dataclasses import dataclass


MAX_PLAN_TASKS = 20
MAX_TASK_DEPENDENCIES = MAX_PLAN_TASKS - 1
MAX_TASK_ID_LENGTH = 128
MAX_AGENT_ID_LENGTH = 128
MAX_TASK_DESCRIPTION_LENGTH = 4_000


@dataclass(frozen=True, slots=True)
class AgentTaskSpec:
    """One proposed task assigned to an agent identity."""

    task_id: str
    agent_id: str
    description: str
    depends_on: tuple[str, ...] = ()

    def __post_init__(self) -> None:
        _required_text("task_id", self.task_id, MAX_TASK_ID_LENGTH)
        _required_text("agent_id", self.agent_id, MAX_AGENT_ID_LENGTH)
        _required_text("description", self.description, MAX_TASK_DESCRIPTION_LENGTH)
        if not isinstance(self.depends_on, tuple):
            raise TypeError("depends_on must be a tuple of task IDs")
        if len(self.depends_on) > MAX_TASK_DEPENDENCIES:
            raise ValueError(
                f"depends_on cannot exceed {MAX_TASK_DEPENDENCIES} task IDs"
            )
        if any(
            not isinstance(item, str) or not item.strip() or len(item) > MAX_TASK_ID_LENGTH
            for item in self.depends_on
        ):
            raise ValueError("depends_on must contain non-empty task IDs")
        if len(set(self.depends_on)) != len(self.depends_on):
            raise ValueError("depends_on cannot contain duplicate task IDs")
        if self.task_id in self.depends_on:
            raise ValueError("a task cannot depend on itself")


@dataclass(frozen=True, slots=True)
class AgentTaskPlan:
    """Immutable, owner/project-scoped DAG of proposed agent tasks."""

    plan_id: str
    owner_id: str
    project_id: str
    tasks: tuple[AgentTaskSpec, ...]
    version: int = 1

    def __post_init__(self) -> None:
        _required_text("plan_id", self.plan_id, MAX_TASK_ID_LENGTH)
        _required_text("owner_id", self.owner_id, MAX_AGENT_ID_LENGTH)
        _required_text("project_id", self.project_id, MAX_TASK_ID_LENGTH)
        if isinstance(self.version, bool) or not isinstance(self.version, int):
            raise TypeError("version must be an integer")
        if self.version != 1:
            raise ValueError("unsupported agent task plan version")
        if not isinstance(self.tasks, tuple):
            raise TypeError("tasks must be a tuple")
        if not self.tasks:
            raise ValueError("an agent task plan must contain at least one task")
        if len(self.tasks) > MAX_PLAN_TASKS:
            raise ValueError(f"an agent task plan cannot exceed {MAX_PLAN_TASKS} tasks")
        if any(not isinstance(task, AgentTaskSpec) for task in self.tasks):
            raise TypeError("tasks must contain AgentTaskSpec values")

        task_ids = [task.task_id for task in self.tasks]
        if len(set(task_ids)) != len(task_ids):
            raise ValueError("task IDs must be unique within a plan")

        known_ids = set(task_ids)
        for task in self.tasks:
            missing = set(task.depends_on) - known_ids
            if missing:
                raise ValueError(
                    f"task {task.task_id!r} depends on unknown tasks: {sorted(missing)}"
                )

        self._validate_acyclic_graph()

    def topological_order(self) -> tuple[str, ...]:
        """Return a deterministic dependency-first ordering of task IDs."""
        remaining = {task.task_id: set(task.depends_on) for task in self.tasks}
        ordered: list[str] = []
        while remaining:
            ready = sorted(
                task_id for task_id, dependencies in remaining.items() if not dependencies
            )
            if not ready:
                # Construction already rejects cycles; retain a defensive guard.
                raise ValueError("agent task plan contains a dependency cycle")
            for task_id in ready:
                ordered.append(task_id)
                del remaining[task_id]
            for dependencies in remaining.values():
                dependencies.difference_update(ready)
        return tuple(ordered)

    def _validate_acyclic_graph(self) -> None:
        self.topological_order()


def _required_text(name: str, value: object, maximum: int) -> None:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be a non-empty string")
    if len(value) > maximum:
        raise ValueError(f"{name} must be at most {maximum} characters")
