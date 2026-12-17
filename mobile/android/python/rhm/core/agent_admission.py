"""Vendored from rhm-personal-ai-core at source pin fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f."""

"""Database-independent execution admission and atomic concurrency reservations.

Admission proves that an operation is authorized and fits configured budgets before
reserving capacity. It deliberately does not enqueue, dispatch, or execute agent work.
"""

from __future__ import annotations

from dataclasses import dataclass
from threading import RLock
from typing import Protocol

from rhm.core.agent_registry import (
    AgentAuthorizationDecision,
    AgentAuthorizationDenied,
    AgentAuthorizationPolicy,
    AgentGrantStore,
    AgentRegistry,
)


class AgentConcurrencyLimitExceeded(PermissionError):
    """Raised when an owner/project/provider concurrency limit is exhausted."""

    def __init__(self, scope_code: str, limit: int) -> None:
        self.scope_code = scope_code
        self.limit = limit
        super().__init__(f"agent concurrency limit exceeded: {scope_code}")


class DuplicateAgentReservationError(ValueError):
    """Raised when an owner attempts to reserve an already-used run identifier."""


@dataclass(frozen=True, slots=True)
class AgentConcurrencyLimits:
    """Hard concurrency limits applied atomically by the reservation store."""

    max_active_runs_per_project: int = 2
    max_active_runs_per_owner: int = 2
    max_active_runs_per_owner_provider: int = 2

    def __post_init__(self) -> None:
        _bounded_limit(
            "max_active_runs_per_project", self.max_active_runs_per_project
        )
        _bounded_limit("max_active_runs_per_owner", self.max_active_runs_per_owner)
        _bounded_limit(
            "max_active_runs_per_owner_provider",
            self.max_active_runs_per_owner_provider,
        )


@dataclass(frozen=True, slots=True)
class AgentExecutionRequest:
    """A bounded request that must pass authorization before capacity is reserved."""

    run_id: str
    owner_id: str
    project_id: str
    agent_id: str
    max_steps: int
    timeout_seconds: int
    requested_capabilities: frozenset[str] = frozenset()
    requested_tools: frozenset[str] = frozenset()

    def __post_init__(self) -> None:
        _validate_scope(self.owner_id, self.project_id, self.agent_id)
        _required_text("run_id", self.run_id, 128)
        _bounded_value("max_steps", self.max_steps, 1, 100)
        _bounded_value("timeout_seconds", self.timeout_seconds, 1, 86_400)
        _permission_set("requested_capabilities", self.requested_capabilities)
        _permission_set("requested_tools", self.requested_tools)


@dataclass(frozen=True, slots=True)
class AgentExecutionReservation:
    """One active capacity reservation; this record is not a dispatch instruction."""

    run_id: str
    owner_id: str
    project_id: str
    agent_id: str
    provider: str

    def __post_init__(self) -> None:
        _validate_scope(self.owner_id, self.project_id, self.agent_id)
        _required_text("run_id", self.run_id, 128)
        _required_text("provider", self.provider, 64)


@dataclass(frozen=True, slots=True)
class AgentExecutionPermit:
    """Successful admission result with the exact approved operation scope."""

    decision: AgentAuthorizationDecision
    reservation: AgentExecutionReservation
    max_steps: int
    timeout_seconds: int


class AgentExecutionReservationStore(Protocol):
    """Storage boundary for active reservations."""

    def reserve(
        self,
        reservation: AgentExecutionReservation,
        limits: AgentConcurrencyLimits,
    ) -> AgentExecutionReservation: ...

    def release(self, run_id: str, *, owner_id: str) -> bool: ...

    def list(
        self, *, owner_id: str, project_id: str | None = None
    ) -> tuple[AgentExecutionReservation, ...]: ...


class InMemoryAgentExecutionReservationStore:
    """Thread-safe process-local reservation store with atomic multi-scope checks."""

    def __init__(self) -> None:
        self._reservations: dict[tuple[str, str], AgentExecutionReservation] = {}
        self._lock = RLock()

    def reserve(
        self,
        reservation: AgentExecutionReservation,
        limits: AgentConcurrencyLimits,
    ) -> AgentExecutionReservation:
        if not isinstance(reservation, AgentExecutionReservation):
            raise TypeError("reservation must be an AgentExecutionReservation")
        if not isinstance(limits, AgentConcurrencyLimits):
            raise TypeError("limits must be AgentConcurrencyLimits")

        key = (reservation.owner_id, reservation.run_id)
        with self._lock:
            if key in self._reservations:
                raise DuplicateAgentReservationError(
                    "run identifier is already reserved for this owner"
                )

            active = tuple(
                item
                for item in self._reservations.values()
                if item.owner_id == reservation.owner_id
            )
            project_count = sum(
                item.project_id == reservation.project_id for item in active
            )
            if project_count >= limits.max_active_runs_per_project:
                raise AgentConcurrencyLimitExceeded(
                    "project", limits.max_active_runs_per_project
                )

            if len(active) >= limits.max_active_runs_per_owner:
                raise AgentConcurrencyLimitExceeded(
                    "owner", limits.max_active_runs_per_owner
                )

            provider_count = sum(
                item.provider == reservation.provider for item in active
            )
            if (
                provider_count
                >= limits.max_active_runs_per_owner_provider
            ):
                raise AgentConcurrencyLimitExceeded(
                    "owner_provider", limits.max_active_runs_per_owner_provider
                )

            self._reservations[key] = reservation
            return reservation

    def release(self, run_id: str, *, owner_id: str) -> bool:
        _required_text("run_id", run_id, 128)
        _required_text("owner_id", owner_id, 128)
        with self._lock:
            return self._reservations.pop((owner_id, run_id), None) is not None

    def list(
        self, *, owner_id: str, project_id: str | None = None
    ) -> tuple[AgentExecutionReservation, ...]:
        _required_text("owner_id", owner_id, 128)
        if project_id is not None:
            _required_text("project_id", project_id, 128)
        with self._lock:
            return tuple(
                self._reservations[key]
                for key in sorted(self._reservations)
                if key[0] == owner_id
                and (
                    project_id is None
                    or self._reservations[key].project_id == project_id
                )
            )


class AgentExecutionAdmissionService:
    """Authorize, enforce profile budgets, then reserve capacity without dispatch."""

    def __init__(
        self,
        registry: AgentRegistry,
        grants: AgentGrantStore,
        reservations: AgentExecutionReservationStore,
        *,
        limits: AgentConcurrencyLimits | None = None,
    ) -> None:
        self._registry = registry
        self._authorization = AgentAuthorizationPolicy(registry, grants)
        self._reservations = reservations
        self._limits = limits or AgentConcurrencyLimits()

    def admit(self, request: AgentExecutionRequest) -> AgentExecutionPermit:
        if not isinstance(request, AgentExecutionRequest):
            raise TypeError("request must be an AgentExecutionRequest")

        profile = self._registry.get(request.agent_id, owner_id=request.owner_id)
        if profile is None:
            raise AgentAuthorizationDenied("agent_not_registered")
        if not profile.enabled:
            raise AgentAuthorizationDenied("agent_disabled")
        if request.max_steps > profile.max_steps:
            raise ValueError("requested max_steps exceeds the agent profile budget")
        if request.timeout_seconds > profile.timeout_seconds:
            raise ValueError("requested timeout exceeds the agent profile budget")

        decision = self._authorization.authorize(
            owner_id=request.owner_id,
            project_id=request.project_id,
            agent_id=request.agent_id,
            requested_capabilities=request.requested_capabilities,
            requested_tools=request.requested_tools,
        )
        provider = profile.provider or "unspecified"
        reservation = AgentExecutionReservation(
            run_id=request.run_id,
            owner_id=request.owner_id,
            project_id=request.project_id,
            agent_id=request.agent_id,
            provider=provider,
        )
        reserved = self._reservations.reserve(reservation, self._limits)
        return AgentExecutionPermit(
            decision=decision,
            reservation=reserved,
            max_steps=request.max_steps,
            timeout_seconds=request.timeout_seconds,
        )

    def release(self, permit: AgentExecutionPermit, *, owner_id: str) -> bool:
        if not isinstance(permit, AgentExecutionPermit):
            raise TypeError("permit must be an AgentExecutionPermit")
        _required_text("owner_id", owner_id, 128)
        if owner_id != permit.reservation.owner_id:
            return False
        return self._reservations.release(
            permit.reservation.run_id,
            owner_id=owner_id,
        )


def _validate_scope(owner_id: str, project_id: str, agent_id: str) -> None:
    _required_text("owner_id", owner_id, 128)
    _required_text("project_id", project_id, 128)
    _required_text("agent_id", agent_id, 128)


def _required_text(name: str, value: object, maximum: int) -> None:
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{name} must be a non-empty string")
    if len(value) > maximum:
        raise ValueError(f"{name} must be at most {maximum} characters")


def _permission_set(name: str, value: object) -> None:
    if not isinstance(value, frozenset) or any(
        not isinstance(item, str) or not item.strip() or len(item) > 128
        for item in value
    ):
        raise ValueError(f"{name} must be a frozenset of non-empty strings")


def _bounded_value(name: str, value: object, minimum: int, maximum: int) -> None:
    if isinstance(value, bool) or not isinstance(value, int):
        raise TypeError(f"{name} must be an integer")
    if not minimum <= value <= maximum:
        raise ValueError(f"{name} must be between {minimum} and {maximum}")


def _bounded_limit(name: str, value: object) -> None:
    _bounded_value(name, value, 1, 100)
