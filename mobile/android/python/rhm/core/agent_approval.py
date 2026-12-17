"""Vendored from rhm-personal-ai-core at source pin fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f."""

"""Database-independent human approval records for proposed agent operations.

Approval records are control-plane decisions only. They do not authorize execution by
themselves, reserve capacity, dispatch work, or replace runtime authorization checks.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from enum import StrEnum
from threading import RLock
from typing import Protocol


class AgentApprovalStatus(StrEnum):
    PENDING = "pending"
    APPROVED = "approved"
    REJECTED = "rejected"
    CANCELLED = "cancelled"


_TERMINAL_APPROVAL_STATUSES = frozenset(
    {
        AgentApprovalStatus.APPROVED,
        AgentApprovalStatus.REJECTED,
        AgentApprovalStatus.CANCELLED,
    }
)


class DuplicateAgentApprovalError(ValueError):
    """Raised when an owner reuses an approval identifier."""


class AgentApprovalNotFoundError(LookupError):
    """Raised when an approval is not visible in the requested owner scope."""


class AgentApprovalTransitionError(ValueError):
    """Raised when a terminal approval is changed or an invalid action is requested."""


@dataclass(frozen=True, slots=True)
class AgentApprovalRequest:
    """Immutable summary of the exact operation presented for human review."""

    approval_id: str
    owner_id: str
    project_id: str
    agent_id: str
    run_id: str
    summary: str
    requested_capabilities: frozenset[str] = frozenset()
    requested_tools: frozenset[str] = frozenset()

    def __post_init__(self) -> None:
        _required_text("approval_id", self.approval_id, 128)
        _required_text("owner_id", self.owner_id, 128)
        _required_text("project_id", self.project_id, 128)
        _required_text("agent_id", self.agent_id, 128)
        _required_text("run_id", self.run_id, 128)
        _required_text("summary", self.summary, 2_000)
        _permission_set("requested_capabilities", self.requested_capabilities)
        _permission_set("requested_tools", self.requested_tools)


@dataclass(frozen=True, slots=True)
class AgentApprovalRecord:
    """Immutable approval state; transitions replace the record atomically."""

    request: AgentApprovalRequest
    status: AgentApprovalStatus = AgentApprovalStatus.PENDING
    decision_note: str | None = None
    decided_by_owner_id: str | None = None
    revision: int = 1

    def __post_init__(self) -> None:
        if not isinstance(self.request, AgentApprovalRequest):
            raise TypeError("request must be an AgentApprovalRequest")
        if not isinstance(self.status, AgentApprovalStatus):
            raise TypeError("status must be an AgentApprovalStatus")
        _bounded_integer("revision", self.revision, 1, 1_000_000)
        if self.status is AgentApprovalStatus.PENDING:
            if self.decision_note is not None or self.decided_by_owner_id is not None:
                raise ValueError("pending approvals cannot contain decision details")
        else:
            _required_text("decided_by_owner_id", self.decided_by_owner_id, 128)
            if self.decided_by_owner_id != self.request.owner_id:
                raise ValueError("approval decisions must be made by the owning user")
            if self.decision_note is not None:
                _optional_text("decision_note", self.decision_note, 2_000)


class AgentApprovalStore(Protocol):
    """Owner-scoped storage contract for human approval records."""

    def create(self, request: AgentApprovalRequest) -> AgentApprovalRecord: ...

    def get(self, approval_id: str, *, owner_id: str) -> AgentApprovalRecord | None: ...

    def list(self, *, owner_id: str) -> tuple[AgentApprovalRecord, ...]: ...

    def transition(
        self,
        approval_id: str,
        *,
        owner_id: str,
        target: AgentApprovalStatus,
        decision_note: str | None = None,
    ) -> AgentApprovalRecord: ...


class InMemoryAgentApprovalStore:
    """Thread-safe, process-local approval store for tests and single-process use."""

    def __init__(self) -> None:
        self._records: dict[tuple[str, str], AgentApprovalRecord] = {}
        self._lock = RLock()

    def create(self, request: AgentApprovalRequest) -> AgentApprovalRecord:
        if not isinstance(request, AgentApprovalRequest):
            raise TypeError("request must be an AgentApprovalRequest")
        key = (request.owner_id, request.approval_id)
        record = AgentApprovalRecord(request=request)
        with self._lock:
            if key in self._records:
                raise DuplicateAgentApprovalError(
                    "approval identifier already exists for this owner"
                )
            self._records[key] = record
            return record

    def get(self, approval_id: str, *, owner_id: str) -> AgentApprovalRecord | None:
        _required_text("approval_id", approval_id, 128)
        _required_text("owner_id", owner_id, 128)
        with self._lock:
            return self._records.get((owner_id, approval_id))

    def list(self, *, owner_id: str) -> tuple[AgentApprovalRecord, ...]:
        _required_text("owner_id", owner_id, 128)
        with self._lock:
            return tuple(
                self._records[key]
                for key in sorted(self._records)
                if key[0] == owner_id
            )

    def transition(
        self,
        approval_id: str,
        *,
        owner_id: str,
        target: AgentApprovalStatus,
        decision_note: str | None = None,
    ) -> AgentApprovalRecord:
        _required_text("approval_id", approval_id, 128)
        _required_text("owner_id", owner_id, 128)
        if not isinstance(target, AgentApprovalStatus):
            raise TypeError("target must be an AgentApprovalStatus")
        if target not in _TERMINAL_APPROVAL_STATUSES:
            raise AgentApprovalTransitionError(
                "approval can transition only to a terminal decision"
            )
        _optional_text("decision_note", decision_note, 2_000)

        key = (owner_id, approval_id)
        with self._lock:
            current = self._records.get(key)
            if current is None:
                raise AgentApprovalNotFoundError(
                    "approval does not exist in this owner scope"
                )
            if current.status is not AgentApprovalStatus.PENDING:
                raise AgentApprovalTransitionError(
                    "approval has already reached a terminal state"
                )

            updated = replace(
                current,
                status=target,
                decision_note=decision_note,
                decided_by_owner_id=owner_id,
                revision=current.revision + 1,
            )
            self._records[key] = updated
            return updated


class AgentApprovalService:
    """Small application service that exposes owner-scoped approval decisions."""

    def __init__(self, store: AgentApprovalStore) -> None:
        self._store = store

    def request(self, request: AgentApprovalRequest) -> AgentApprovalRecord:
        return self._store.create(request)

    def get(self, approval_id: str, *, owner_id: str) -> AgentApprovalRecord | None:
        return self._store.get(approval_id, owner_id=owner_id)

    def list(self, *, owner_id: str) -> tuple[AgentApprovalRecord, ...]:
        return self._store.list(owner_id=owner_id)

    def approve(
        self, approval_id: str, *, owner_id: str, note: str | None = None
    ) -> AgentApprovalRecord:
        return self._store.transition(
            approval_id,
            owner_id=owner_id,
            target=AgentApprovalStatus.APPROVED,
            decision_note=note,
        )

    def reject(
        self, approval_id: str, *, owner_id: str, note: str | None = None
    ) -> AgentApprovalRecord:
        return self._store.transition(
            approval_id,
            owner_id=owner_id,
            target=AgentApprovalStatus.REJECTED,
            decision_note=note,
        )

    def cancel(self, approval_id: str, *, owner_id: str) -> AgentApprovalRecord:
        return self._store.transition(
            approval_id,
            owner_id=owner_id,
            target=AgentApprovalStatus.CANCELLED,
        )


def _required_text(name: str, value: object, maximum: int) -> None:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be a non-empty string")
    if len(value) > maximum:
        raise ValueError(f"{name} must be at most {maximum} characters")


def _optional_text(name: str, value: object, maximum: int) -> None:
    if value is not None and (
        not isinstance(value, str) or len(value) > maximum
    ):
        raise ValueError(f"{name} must be a string of at most {maximum} characters")


def _permission_set(name: str, value: object) -> None:
    if not isinstance(value, frozenset) or any(
        not isinstance(item, str) or not item.strip() or len(item) > 128
        for item in value
    ):
        raise ValueError(f"{name} must be a frozenset of non-empty strings")


def _bounded_integer(name: str, value: object, minimum: int, maximum: int) -> None:
    if isinstance(value, bool) or not isinstance(value, int):
        raise TypeError(f"{name} must be an integer")
    if not minimum <= value <= maximum:
        raise ValueError(f"{name} must be between {minimum} and {maximum}")
