"""Vendored from rhm-personal-ai-core at source pin fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f."""

"""Database-independent contracts for agent profiles and execution lifecycle.

These domain objects deliberately do not persist state or execute tools. Persistence,
authorization, scheduling, and execution adapters can be added behind these contracts
without coupling the domain model to SQLAlchemy or a particular queue.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import StrEnum


@dataclass(frozen=True, slots=True)
class AgentProfile:
    """Validated definition of an agent; secrets must never be stored here."""

    agent_id: str
    name: str
    role: str
    instructions: str
    description: str = ""
    provider: str | None = None
    model: str | None = None
    capabilities: frozenset[str] = field(default_factory=frozenset)
    allowed_tools: frozenset[str] = field(default_factory=frozenset)
    enabled: bool = True
    max_steps: int = 12
    timeout_seconds: int = 300
    max_delegation_depth: int = 0

    def __post_init__(self) -> None:
        _required_text("agent_id", self.agent_id, 128)
        _required_text("name", self.name, 120)
        _required_text("role", self.role, 80)
        _required_text("instructions", self.instructions, 12_000)
        _optional_text("description", self.description, 2_000)
        _optional_text("provider", self.provider, 64)
        _optional_text("model", self.model, 128)
        _string_set("capabilities", self.capabilities)
        _string_set("allowed_tools", self.allowed_tools)

        if not isinstance(self.enabled, bool):
            raise TypeError("enabled must be a boolean")
        _bounded_integer("max_steps", self.max_steps, minimum=1, maximum=100)
        _bounded_integer(
            "timeout_seconds", self.timeout_seconds, minimum=1, maximum=86_400
        )
        _bounded_integer(
            "max_delegation_depth", self.max_delegation_depth, minimum=0, maximum=5
        )


class AgentRunStatus(StrEnum):
    PLANNED = "planned"
    QUEUED = "queued"
    ASSIGNED = "assigned"
    RUNNING = "running"
    AWAITING_APPROVAL = "awaiting_approval"
    COMPLETED = "completed"
    FAILED = "failed"
    CANCELLED = "cancelled"
    TIMED_OUT = "timed_out"
    BLOCKED = "blocked"


_TERMINAL_STATUSES = frozenset(
    {
        AgentRunStatus.COMPLETED,
        AgentRunStatus.FAILED,
        AgentRunStatus.CANCELLED,
        AgentRunStatus.TIMED_OUT,
    }
)

_ALLOWED_TRANSITIONS = {
    AgentRunStatus.PLANNED: frozenset(
        {AgentRunStatus.QUEUED, AgentRunStatus.CANCELLED, AgentRunStatus.BLOCKED}
    ),
    AgentRunStatus.QUEUED: frozenset(
        {AgentRunStatus.ASSIGNED, AgentRunStatus.CANCELLED, AgentRunStatus.BLOCKED}
    ),
    AgentRunStatus.ASSIGNED: frozenset(
        {AgentRunStatus.RUNNING, AgentRunStatus.CANCELLED, AgentRunStatus.BLOCKED}
    ),
    AgentRunStatus.RUNNING: frozenset(
        {
            AgentRunStatus.AWAITING_APPROVAL,
            AgentRunStatus.COMPLETED,
            AgentRunStatus.FAILED,
            AgentRunStatus.CANCELLED,
            AgentRunStatus.TIMED_OUT,
            AgentRunStatus.BLOCKED,
        }
    ),
    AgentRunStatus.AWAITING_APPROVAL: frozenset(
        {AgentRunStatus.RUNNING, AgentRunStatus.CANCELLED, AgentRunStatus.BLOCKED}
    ),
    AgentRunStatus.BLOCKED: frozenset(
        {AgentRunStatus.QUEUED, AgentRunStatus.CANCELLED}
    ),
}


@dataclass(slots=True)
class AgentRun:
    """Agent execution lifecycle aggregate; persistence is handled by store adapters."""

    run_id: str
    agent_id: str
    owner_id: str
    status: AgentRunStatus = AgentRunStatus.PLANNED
    result: str | None = None
    error_code: str | None = None
    error_message: str | None = None
    transition_count: int = 0

    def __post_init__(self) -> None:
        _required_text("run_id", self.run_id, 128)
        _required_text("agent_id", self.agent_id, 128)
        _required_text("owner_id", self.owner_id, 128)
        if not isinstance(self.status, AgentRunStatus):
            raise TypeError("status must be an AgentRunStatus")
        _bounded_integer("transition_count", self.transition_count, minimum=0, maximum=1_000_000)
        if self.status is AgentRunStatus.COMPLETED:
            _required_text("result", self.result, 100_000)
            if self.error_code is not None or self.error_message is not None:
                raise ValueError("completed runs cannot contain error details")
        elif self.status in {AgentRunStatus.FAILED, AgentRunStatus.TIMED_OUT}:
            _required_text("error_code", self.error_code, 80)
            _required_text("error_message", self.error_message, 2_000)
            if self.result is not None:
                raise ValueError("failed or timed-out runs cannot contain a result")
        elif any(value is not None for value in (self.result, self.error_code, self.error_message)):
            raise ValueError("non-terminal runs cannot contain outcome details")

    @property
    def is_terminal(self) -> bool:
        return self.status in _TERMINAL_STATUSES

    def transition(
        self,
        target: AgentRunStatus,
        *,
        result: str | None = None,
        error_code: str | None = None,
        error_message: str | None = None,
    ) -> None:
        """Apply one legal transition; terminal outcomes require explicit evidence."""
        if not isinstance(target, AgentRunStatus):
            raise TypeError("target must be an AgentRunStatus")
        if target not in _ALLOWED_TRANSITIONS.get(self.status, frozenset()):
            raise ValueError(f"Invalid agent run transition: {self.status} -> {target}")

        if target is AgentRunStatus.COMPLETED:
            _required_text("result", result, 100_000)
            if error_code is not None or error_message is not None:
                raise ValueError("completed runs cannot contain error details")
        elif target in {AgentRunStatus.FAILED, AgentRunStatus.TIMED_OUT}:
            _required_text("error_code", error_code, 80)
            _required_text("error_message", error_message, 2_000)
            if result is not None:
                raise ValueError("failed or timed-out runs cannot contain a result")
        elif any(value is not None for value in (result, error_code, error_message)):
            raise ValueError("outcome details are only valid for terminal outcomes")

        self.status = target
        self.transition_count += 1
        if target is AgentRunStatus.COMPLETED:
            self.result = result
        elif target in {AgentRunStatus.FAILED, AgentRunStatus.TIMED_OUT}:
            self.error_code = error_code
            self.error_message = error_message


def _required_text(name: str, value: object, maximum: int) -> None:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be a non-empty string")
    if len(value) > maximum:
        raise ValueError(f"{name} must be at most {maximum} characters")


def _optional_text(name: str, value: object, maximum: int) -> None:
    if value is not None and (not isinstance(value, str) or len(value) > maximum):
        raise ValueError(f"{name} must be a string of at most {maximum} characters")


def _string_set(name: str, value: object) -> None:
    if not isinstance(value, frozenset) or any(
        not isinstance(item, str) or not item.strip() or len(item) > 128
        for item in value
    ):
        raise ValueError(f"{name} must be a frozenset of non-empty strings")


def _bounded_integer(name: str, value: object, *, minimum: int, maximum: int) -> None:
    if isinstance(value, bool) or not isinstance(value, int):
        raise TypeError(f"{name} must be an integer")
    if not minimum <= value <= maximum:
        raise ValueError(f"{name} must be between {minimum} and {maximum}")
