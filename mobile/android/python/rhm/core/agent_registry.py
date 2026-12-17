"""Vendored from rhm-personal-ai-core at source pin fc9b9ff907aca634e378c3e2f8f7a69d4bc2024f."""

"""Database-independent agent registration and project authorization.

An AgentProfile is a definition, not an authorization grant. This module adds
owner-scoped registration and explicit project grants. It does not authenticate
callers, prove database project ownership, persist policy, or execute tools.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from threading import RLock
from typing import Protocol

from rhm.core.agent_contracts import AgentProfile


class DuplicateAgentRegistrationError(ValueError):
    """Raised when an owner already registered the agent identifier."""


class DuplicateAgentGrantError(ValueError):
    """Raised when an owner/project/agent grant already exists."""


class AgentAuthorizationDenied(PermissionError):
    """Raised when an agent cannot be authorized for the requested scope."""

    def __init__(self, reason_code: str) -> None:
        self.reason_code = reason_code
        super().__init__(reason_code)


@dataclass(frozen=True, slots=True)
class AgentAuthorizationGrant:
    """Trusted policy record granting an agent a bounded project capability set."""

    owner_id: str
    project_id: str
    agent_id: str
    capabilities: frozenset[str]
    allowed_tools: frozenset[str] = frozenset()

    def __post_init__(self) -> None:
        _required_text("owner_id", self.owner_id, 128)
        _required_text("project_id", self.project_id, 128)
        _required_text("agent_id", self.agent_id, 128)
        _permission_set("capabilities", self.capabilities)
        _permission_set("allowed_tools", self.allowed_tools)


@dataclass(frozen=True, slots=True)
class AgentAuthorizationDecision:
    """The exact capability/tool subset approved for one requested operation."""

    owner_id: str
    project_id: str
    agent_id: str
    capabilities: frozenset[str]
    allowed_tools: frozenset[str]

    def __post_init__(self) -> None:
        _required_text("owner_id", self.owner_id, 128)
        _required_text("project_id", self.project_id, 128)
        _required_text("agent_id", self.agent_id, 128)
        _permission_set("capabilities", self.capabilities)
        _permission_set("allowed_tools", self.allowed_tools)


class AgentRegistry(Protocol):
    """Owner-scoped interface for registered agent definitions."""

    def register(self, owner_id: str, profile: AgentProfile) -> AgentProfile: ...

    def get(self, agent_id: str, *, owner_id: str) -> AgentProfile | None: ...

    def list(self, *, owner_id: str) -> tuple[AgentProfile, ...]: ...

    def set_enabled(
        self, agent_id: str, *, owner_id: str, enabled: bool
    ) -> AgentProfile: ...


class AgentGrantStore(Protocol):
    """Trusted storage interface for explicit project grants."""

    def create(self, grant: AgentAuthorizationGrant) -> AgentAuthorizationGrant: ...

    def get(
        self, owner_id: str, project_id: str, agent_id: str
    ) -> AgentAuthorizationGrant | None: ...

    def revoke(self, owner_id: str, project_id: str, agent_id: str) -> bool: ...


class InMemoryAgentRegistry:
    """Thread-safe owner-scoped registry for tests and single-process development."""

    def __init__(self) -> None:
        self._profiles: dict[tuple[str, str], AgentProfile] = {}
        self._lock = RLock()

    def register(self, owner_id: str, profile: AgentProfile) -> AgentProfile:
        _required_text("owner_id", owner_id, 128)
        if not isinstance(profile, AgentProfile):
            raise TypeError("profile must be an AgentProfile")
        key = (owner_id, profile.agent_id)
        with self._lock:
            if key in self._profiles:
                raise DuplicateAgentRegistrationError(
                    "agent is already registered for this owner"
                )
            self._profiles[key] = profile
            return profile

    def get(self, agent_id: str, *, owner_id: str) -> AgentProfile | None:
        _required_text("agent_id", agent_id, 128)
        _required_text("owner_id", owner_id, 128)
        with self._lock:
            return self._profiles.get((owner_id, agent_id))

    def list(self, *, owner_id: str) -> tuple[AgentProfile, ...]:
        _required_text("owner_id", owner_id, 128)
        with self._lock:
            return tuple(
                self._profiles[key]
                for key in sorted(self._profiles)
                if key[0] == owner_id
            )

    def set_enabled(
        self, agent_id: str, *, owner_id: str, enabled: bool
    ) -> AgentProfile:
        _required_text("agent_id", agent_id, 128)
        _required_text("owner_id", owner_id, 128)
        if not isinstance(enabled, bool):
            raise TypeError("enabled must be a boolean")
        key = (owner_id, agent_id)
        with self._lock:
            profile = self._profiles.get(key)
            if profile is None:
                raise KeyError("agent is not registered for this owner")
            updated = replace(profile, enabled=enabled)
            self._profiles[key] = updated
            return updated


class InMemoryAgentGrantStore:
    """Thread-safe in-memory policy store; grant creation is a trusted operation."""

    def __init__(self) -> None:
        self._grants: dict[tuple[str, str, str], AgentAuthorizationGrant] = {}
        self._lock = RLock()

    def create(self, grant: AgentAuthorizationGrant) -> AgentAuthorizationGrant:
        if not isinstance(grant, AgentAuthorizationGrant):
            raise TypeError("grant must be an AgentAuthorizationGrant")
        key = (grant.owner_id, grant.project_id, grant.agent_id)
        with self._lock:
            if key in self._grants:
                raise DuplicateAgentGrantError(
                    "agent grant already exists for this owner and project"
                )
            self._grants[key] = grant
            return grant

    def get(
        self, owner_id: str, project_id: str, agent_id: str
    ) -> AgentAuthorizationGrant | None:
        _validate_scope(owner_id, project_id, agent_id)
        with self._lock:
            return self._grants.get((owner_id, project_id, agent_id))

    def revoke(self, owner_id: str, project_id: str, agent_id: str) -> bool:
        _validate_scope(owner_id, project_id, agent_id)
        with self._lock:
            return self._grants.pop((owner_id, project_id, agent_id), None) is not None


class AgentAuthorizationPolicy:
    """Fail-closed policy intersecting profile, grant, and operation requirements."""

    def __init__(self, registry: AgentRegistry, grants: AgentGrantStore) -> None:
        self._registry = registry
        self._grants = grants

    def authorize(
        self,
        *,
        owner_id: str,
        project_id: str,
        agent_id: str,
        requested_capabilities: frozenset[str] = frozenset(),
        requested_tools: frozenset[str] = frozenset(),
    ) -> AgentAuthorizationDecision:
        _validate_scope(owner_id, project_id, agent_id)
        _permission_set("requested_capabilities", requested_capabilities)
        _permission_set("requested_tools", requested_tools)

        profile = self._registry.get(agent_id, owner_id=owner_id)
        if profile is None:
            raise AgentAuthorizationDenied("agent_not_registered")
        if not profile.enabled:
            raise AgentAuthorizationDenied("agent_disabled")

        grant = self._grants.get(owner_id, project_id, agent_id)
        if grant is None:
            raise AgentAuthorizationDenied("project_grant_missing")

        effective_capabilities = profile.capabilities & grant.capabilities
        effective_tools = profile.allowed_tools & grant.allowed_tools
        if not requested_capabilities <= effective_capabilities:
            raise AgentAuthorizationDenied("capability_not_granted")
        if not requested_tools <= effective_tools:
            raise AgentAuthorizationDenied("tool_not_granted")

        return AgentAuthorizationDecision(
            owner_id=owner_id,
            project_id=project_id,
            agent_id=agent_id,
            capabilities=requested_capabilities,
            allowed_tools=requested_tools,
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
