from __future__ import annotations

import asyncio
import asyncio
import json
from collections.abc import Awaitable, Callable
from enum import StrEnum
from typing import Any

from pydantic import BaseModel, ConfigDict, Field, ValidationError
from sqlalchemy import text
from sqlalchemy.orm import Session

from rhm.core.audit import record_event

MAX_REQUEST_BYTES = 8 * 1024
MAX_RESULT_BYTES = 32 * 1024
STATEMENT_TIMEOUT_MS = 5_000

READ_ONLY_ALLOWLIST = frozenset(
    {"memory.search", "project.get", "project.list", "project.context", "task.get", "task.list"}
)


class ToolRisk(StrEnum):
    READ_ONLY = "read_only"
    WRITE = "write"
    EXTERNAL = "external"
    PRIVILEGED = "privileged"


class PolicyAction(StrEnum):
    ALLOW = "allow"
    DENY = "deny"
    APPROVAL_REQUIRED = "approval_required"


class ToolRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    name: str = Field(min_length=1, max_length=128)
    arguments: dict[str, Any]


class ToolResponse(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    tool_name: str
    risk: ToolRisk
    data: dict[str, Any]


class PolicyDecision(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    action: PolicyAction
    tool_name: str
    risk: ToolRisk | None
    reason: str


class ToolPolicy:
    def decide(self, name: str, risk: ToolRisk | None) -> PolicyDecision:
        if risk is None:
            return PolicyDecision(
                action=PolicyAction.DENY,
                tool_name=name,
                risk=None,
                reason="unknown_tool",
            )
        if risk == ToolRisk.PRIVILEGED:
            action = PolicyAction.DENY
            reason = "privileged_tools_disabled"
        elif risk != ToolRisk.READ_ONLY:
            action = PolicyAction.APPROVAL_REQUIRED
            reason = "side_effect_requires_approval"
        elif name not in READ_ONLY_ALLOWLIST:
            action = PolicyAction.DENY
            reason = "tool_not_allowlisted"
        else:
            action = PolicyAction.ALLOW
            reason = "allowlisted_read_only_tool"
        return PolicyDecision(
            action=action,
            tool_name=name,
            risk=risk,
            reason=reason,
        )


def _audit_decision(db: Session, decision: PolicyDecision) -> None:
    record_event(
        db,
        event_type="tool_policy",
        actor="rhm",
        action=f"tool_policy.{decision.action.value}",
        payload={
            "tool": decision.tool_name,
            "risk": decision.risk.value if decision.risk else None,
            "reason": decision.reason,
        },
    )


def _record_rejection(
    db: Session,
    name: str,
    reason: str,
    risk: ToolRisk | None = None,
) -> None:
    record_event(
        db,
        event_type="tool_policy",
        actor="rhm",
        action="tool_policy.deny",
        payload={
            "tool": name,
            "risk": risk.value if risk else None,
            "reason": reason,
        },
    )


def make_tool_request(db: Session, name: Any, arguments: Any) -> ToolRequest:
    try:
        return ToolRequest.model_validate({"name": name, "arguments": arguments})
    except ValidationError:
        record_event(
            db,
            event_type="tool_policy",
            actor="rhm",
            action="tool_policy.deny",
            payload={"tool": None, "risk": None, "reason": "invalid_request_envelope"},
        )
        raise ValueError("Tool request envelope is invalid") from None


def _request_size(request: ToolRequest) -> int:
    try:
        encoded = json.dumps(
            request.model_dump(mode="python"),
            ensure_ascii=False,
            separators=(",", ":"),
            allow_nan=False,
        ).encode("utf-8")
    except (TypeError, ValueError):
        raise ValueError("Tool request must contain JSON-compatible arguments") from None
    return len(encoded)


def _set_statement_timeout(db: Session) -> None:
    dialect = db.get_bind().dialect.name
    if dialect == "postgresql":
        db.execute(text(f"SET LOCAL statement_timeout = '{STATEMENT_TIMEOUT_MS}ms'"))
    elif dialect == "sqlite":
        db.execute(text(f"PRAGMA busy_timeout = {STATEMENT_TIMEOUT_MS}"))
    else:
        raise RuntimeError(f"Tool statement timeout is unsupported for {dialect}")


def execute_tool(
    db: Session,
    *,
    request: ToolRequest,
    risk: ToolRisk | None,
    handler: Callable[[Session, dict[str, Any]], dict[str, Any]] | None,
    input_schema: dict[str, Any] | None,
    policy: ToolPolicy,
) -> ToolResponse:
    try:
        request_size = _request_size(request)
    except ValueError:
        _record_rejection(db, request.name, "request_not_json")
        raise
    if request_size > MAX_REQUEST_BYTES:
        _record_rejection(db, request.name, "request_too_large")
        raise ValueError("Tool request exceeds the configured size limit")

    decision = policy.decide(request.name, risk)
    _audit_decision(db, decision)
    if decision.action != PolicyAction.ALLOW:
        raise ValueError(f"Tool policy rejected request: {decision.reason}")

    if input_schema is None or handler is None:
        raise RuntimeError("Allowlisted tool is missing its registration")
    try:
        _validate_arguments(request.arguments, input_schema)
    except ValueError:
        _record_rejection(db, request.name, "invalid_arguments", risk)
        raise ValueError("Tool arguments failed schema validation") from None
    _set_statement_timeout(db)
    try:
        result = handler(db, request.arguments)
    except Exception as exc:
        record_event(
            db,
            event_type="tool_execution",
            actor="rhm",
            action="tool_execution.failed",
            payload={
                "tool": request.name,
                "error_type": type(exc).__name__,
            },
        )
        raise
    try:
        response = ToolResponse(
            tool_name=request.name,
            risk=risk,
            data=result,
        )
        result_size = len(response.model_dump_json().encode("utf-8"))
    except (TypeError, ValueError):
        record_event(
            db,
            event_type="tool_execution",
            actor="rhm",
            action="tool_execution.failed",
            payload={"tool": request.name, "reason": "invalid_result"},
        )
        raise ValueError("Tool returned an invalid result") from None
    if result_size > MAX_RESULT_BYTES:
        _record_rejection(db, request.name, "result_too_large", risk)
        raise ValueError("Tool result exceeds the configured size limit")
    record_event(
        db,
        event_type="tool_execution",
        actor="rhm",
        action="tool_execution.completed",
        payload={
            "tool": request.name,
            "result_bytes": result_size,
        },
    )
    return response


def _validate_arguments(
    arguments: dict[str, Any],
    input_schema: dict[str, Any],
) -> None:
    _validate_json_value(arguments, input_schema, "$")


def _validate_json_value(
    value: Any,
    schema: dict[str, Any],
    path: str,
    depth: int = 0,
) -> None:
    if depth > 8:
        raise ValueError(f"JSON schema nesting exceeds the limit at {path}")
    if not isinstance(schema, dict) or "$ref" in schema:
        raise ValueError(f"Unsupported JSON schema at {path}")

    if "anyOf" in schema:
        branches = schema["anyOf"]
        if not isinstance(branches, list) or not branches:
            raise ValueError(f"Invalid anyOf schema at {path}")
        for branch in branches:
            try:
                _validate_json_value(value, branch, path, depth + 1)
                return
            except (TypeError, ValueError):
                continue
        raise ValueError(f"Value does not match any allowed schema at {path}")

    expected = schema.get("type")
    if expected == "object":
        if not isinstance(value, dict):
            raise ValueError(f"Expected object at {path}")
        properties = schema.get("properties", {})
        required = schema.get("required", [])
        if not isinstance(properties, dict) or not isinstance(required, list):
            raise ValueError(f"Invalid object schema at {path}")
        if any(key not in value for key in required):
            raise ValueError(f"Missing required field at {path}")
        if len(value) < schema.get("minProperties", 0):
            raise ValueError(f"Too few object properties at {path}")
        if len(value) > schema.get("maxProperties", 10_000):
            raise ValueError(f"Too many object properties at {path}")
        additional = schema.get("additionalProperties", False)
        for key, item in value.items():
            if key in properties:
                _validate_json_value(item, properties[key], f"{path}.{key}", depth + 1)
            elif isinstance(additional, dict):
                _validate_json_value(item, additional, f"{path}.{key}", depth + 1)
            elif additional is not True:
                raise ValueError(f"Unknown object field at {path}.{key}")
    elif expected == "array":
        if not isinstance(value, list):
            raise ValueError(f"Expected array at {path}")
        if len(value) < schema.get("minItems", 0):
            raise ValueError(f"Array is too short at {path}")
        if len(value) > schema.get("maxItems", 10_000):
            raise ValueError(f"Array is too long at {path}")
        if schema.get("uniqueItems") is True and len({json.dumps(item, sort_keys=True) for item in value}) != len(value):
            raise ValueError(f"Array items must be unique at {path}")
        item_schema = schema.get("items")
        if not isinstance(item_schema, dict):
            raise ValueError(f"Array item schema is missing at {path}")
        for index, item in enumerate(value):
            _validate_json_value(item, item_schema, f"{path}[{index}]", depth + 1)
    elif expected == "string":
        if not isinstance(value, str):
            raise ValueError(f"Expected string at {path}")
        if len(value) < schema.get("minLength", 0) or len(value) > schema.get("maxLength", 1_000_000):
            raise ValueError(f"String length is outside bounds at {path}")
        if "pattern" in schema:
            raise ValueError(f"Regex pattern schemas are not supported at {path}")
    elif expected == "integer":
        if isinstance(value, bool) or not isinstance(value, int):
            raise ValueError(f"Expected integer at {path}")
    elif expected == "number":
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise ValueError(f"Expected number at {path}")
    elif expected == "boolean":
        if not isinstance(value, bool):
            raise ValueError(f"Expected boolean at {path}")
    elif expected == "null":
        if value is not None:
            raise ValueError(f"Expected null at {path}")
    else:
        raise ValueError(f"Unsupported or missing JSON schema type at {path}")

    if expected in {"integer", "number"}:
        if "minimum" in schema and value < schema["minimum"]:
            raise ValueError(f"Value is below minimum at {path}")
        if "maximum" in schema and value > schema["maximum"]:
            raise ValueError(f"Value exceeds maximum at {path}")
        if "exclusiveMinimum" in schema and value <= schema["exclusiveMinimum"]:
            raise ValueError(f"Value is below exclusive minimum at {path}")
        if "exclusiveMaximum" in schema and value >= schema["exclusiveMaximum"]:
            raise ValueError(f"Value exceeds exclusive maximum at {path}")

    if "enum" in schema and value not in schema["enum"]:
        raise ValueError(f"Value is not an allowed enum member at {path}")
    if "const" in schema and value != schema["const"]:
        raise ValueError(f"Value does not match the required constant at {path}")



async def execute_external_tool(
    db: Session,
    *,
    name: str,
    arguments: dict[str, Any],
    server_id: str,
    remote_tool_name: str,
    input_schema: dict[str, Any],
    handler: Callable[[dict[str, Any]], Awaitable[dict[str, Any]]],
    policy: ToolPolicy,
    approval_granted: bool,
    timeout_seconds: float,
) -> ToolResponse:
    """Execute an explicitly approved external read through RHM's central gateway."""
    request = make_tool_request(db, name, arguments)
    try:
        request_size = _request_size(request)
    except ValueError:
        _record_rejection(db, request.name, "request_not_json", ToolRisk.EXTERNAL)
        raise
    if request_size > MAX_REQUEST_BYTES:
        _record_rejection(db, request.name, "request_too_large", ToolRisk.EXTERNAL)
        raise ValueError("Tool request exceeds the configured size limit")

    decision = policy.decide(request.name, ToolRisk.EXTERNAL)
    _audit_decision(db, decision)
    if decision.action != PolicyAction.APPROVAL_REQUIRED or not approval_granted:
        _record_rejection(db, request.name, "external_tool_approval_missing", ToolRisk.EXTERNAL)
        raise ValueError("External MCP tool requires explicit approval")

    if not server_id or not remote_tool_name or not 0 < timeout_seconds <= 30:
        _record_rejection(db, request.name, "invalid_external_tool_envelope", ToolRisk.EXTERNAL)
        raise ValueError("External MCP tool request is invalid")
    try:
        _validate_arguments(request.arguments, input_schema)
    except (TypeError, ValueError):
        _record_rejection(db, request.name, "invalid_arguments", ToolRisk.EXTERNAL)
        raise ValueError("External MCP tool arguments failed schema validation") from None

    record_event(
        db,
        event_type="tool_policy",
        actor="rhm",
        action="tool_policy.approval_granted",
        payload={
            "tool": request.name,
            "risk": ToolRisk.EXTERNAL.value,
            "server_id": server_id,
            "approval_source": "approved_server_and_exact_tool_allowlist",
        },
    )
    _set_statement_timeout(db)
    try:
        result = await asyncio.wait_for(handler(request.arguments), timeout=timeout_seconds)
        if not isinstance(result, dict):
            raise ValueError("External MCP tool returned a non-object result")
        response = ToolResponse(
            tool_name=request.name,
            risk=ToolRisk.EXTERNAL,
            data=result,
        )
        result_size = len(response.model_dump_json().encode("utf-8"))
        if result_size > MAX_RESULT_BYTES:
            raise ValueError("External MCP tool result exceeds the configured size limit")
    except Exception as exc:
        record_event(
            db,
            event_type="tool_execution",
            actor="rhm",
            action="tool_execution.failed",
            payload={
                "tool": request.name,
                "risk": ToolRisk.EXTERNAL.value,
                "error_type": type(exc).__name__,
            },
        )
        record_event(
            db,
            event_type="mcp_client",
            actor="rhm",
            action="mcp.client.tool.failed",
            payload={
                "direction": "outbound",
                "server_id": server_id,
                "tool": remote_tool_name,
                "error_type": type(exc).__name__,
            },
        )
        raise ValueError("External MCP tool execution failed") from None

    record_event(
        db,
        event_type="tool_execution",
        actor="rhm",
        action="tool_execution.completed",
        payload={
            "tool": request.name,
            "risk": ToolRisk.EXTERNAL.value,
            "result_bytes": result_size,
        },
    )
    record_event(
        db,
        event_type="mcp_client",
        actor="rhm",
        action="mcp.client.tool.completed",
        payload={
            "direction": "outbound",
            "server_id": server_id,
            "tool": remote_tool_name,
            "result_bytes": result_size,
        },
    )
    return response
