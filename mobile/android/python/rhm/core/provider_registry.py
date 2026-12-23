import hashlib
import ipaddress
import re
import socket
from dataclasses import asdict, dataclass, field
from threading import Lock
from time import monotonic
from urllib.parse import urlsplit, urlunsplit

import httpx

from rhm.config import settings


# Provider model-list discovery runs over mobile networks. Keep a bounded
# connection timeout while allowing slower response bodies than the old 2s cap.
_PROVIDER_CATALOG_TIMEOUT = httpx.Timeout(
    connect=5.0,
    read=10.0,
    write=5.0,
    pool=5.0,
)



@dataclass(frozen=True)
class ProviderStatus:
    provider: str
    kind: str
    status: str
    configured: bool
    models: list[str]
    error: str | None = None
    display_name: str | None = None
    model_metadata: list[dict] = field(default_factory=list, repr=False)

    def as_dict(self) -> dict:
        payload = asdict(self)
        payload.pop("model_metadata", None)
        payload["adapter"] = _provider_adapter_descriptor(self.provider, self.kind)
        payload["model_catalog"] = _model_catalog_entries(
            self.provider,
            self.models,
            self.model_metadata,
        )
        return payload


# Provider model endpoints commonly return identifiers only. RHM must not
# infer tool use, vision, context length, or structured output from an ID.
# These fields describe the Android adapter contract, not vendor-wide features.
_OPENAI_CHAT_ADAPTER_FEATURES = {
    "chat_completions": "implemented",
    "streaming_sse": "implemented",
    "tool_call_dispatch": "not_implemented",
    "structured_output": "not_implemented",
    "vision_inputs": "not_implemented",
    "embeddings": "not_implemented",
    "audio_input": "not_implemented",
    "audio_output": "not_implemented",
}


def _provider_adapter_descriptor(provider: str, kind: str) -> dict | None:
    if kind != "cloud":
        return None
    is_builtin = provider in _OPENAI_COMPATIBLE_PROVIDERS
    is_custom = bool(_DYNAMIC_PROVIDER_ID.fullmatch(provider))
    if not (is_builtin or is_custom):
        return None
    return {
        "adapter_id": "openai_compatible_chat_completions_v1",
        "protocol": "openai_compatible_chat_completions",
        "input_modalities": ["text"],
        "output_modalities": ["text"],
        "features": dict(_OPENAI_CHAT_ADAPTER_FEATURES),
        "capability_scope": "android_adapter_contract_not_vendor_model_claim",
    }


def _bounded_model_integer(value: object) -> int | None:
    if isinstance(value, bool) or not isinstance(value, int):
        return None
    return value if 0 < value <= 100_000_000 else None


def _bounded_string_list(value: object, *, limit: int = 12) -> list[str]:
    if not isinstance(value, list):
        return []
    result: list[str] = []
    for item in value[:limit]:
        if isinstance(item, str) and item and len(item) <= 32 and item not in result:
            result.append(item)
    return result


def _provider_declared_model_metadata(
    payload: object,
    model_ids: list[str],
) -> list[dict]:
    """Extract only bounded, documented metadata returned for each model ID.

    Model capabilities remain provider-declared metadata. They never enable
    adapter features or authorize tools by themselves.
    """
    if not isinstance(payload, dict) or not isinstance(payload.get("data"), list):
        return []
    wanted = set(model_ids)
    result: list[dict] = []
    for item in payload["data"]:
        if not isinstance(item, dict):
            continue
        model_id = item.get("id")
        if not isinstance(model_id, str) or model_id not in wanted:
            continue

        metadata: dict = {"id": model_id}
        name = item.get("name")
        if isinstance(name, str) and name.strip() and len(name.strip()) <= 128:
            metadata["display_name"] = name.strip()

        context_window = _bounded_model_integer(item.get("context_window"))
        max_output_tokens = _bounded_model_integer(item.get("max_output_tokens"))
        if context_window is not None:
            metadata["context_window"] = context_window
        if max_output_tokens is not None:
            metadata["max_output_tokens"] = max_output_tokens

        model_capabilities: dict = {}
        for field_name in ("input_modalities", "output_modalities"):
            modalities = _bounded_string_list(item.get(field_name))
            if modalities:
                model_capabilities[field_name] = modalities

        effort = item.get("effort")
        if isinstance(effort, dict):
            levels = _bounded_string_list(effort.get("supported_levels"))
            default_level = effort.get("default_level")
            clean_effort: dict = {}
            if levels:
                clean_effort["supported_levels"] = levels
            if isinstance(default_level, str) and default_level in levels:
                clean_effort["default_level"] = default_level
            if clean_effort:
                model_capabilities["effort"] = clean_effort

        # Preserve only simple, bounded provider-declared protocol metadata.
        api_capabilities = item.get("api_capabilities")
        if isinstance(api_capabilities, dict):
            clean_protocols: dict = {}
            for protocol, details in list(api_capabilities.items())[:8]:
                if (
                    not isinstance(protocol, str)
                    or not protocol
                    or len(protocol) > 48
                    or not isinstance(details, dict)
                ):
                    continue
                clean_details = {
                    key: value
                    for key, value in list(details.items())[:16]
                    if isinstance(key, str)
                    and len(key) <= 48
                    and (
                        isinstance(value, bool)
                        or (
                            isinstance(value, str)
                            and len(value) <= 64
                        )
                    )
                }
                if clean_details:
                    clean_protocols[protocol] = clean_details
            if clean_protocols:
                model_capabilities["api_capabilities"] = clean_protocols

        if model_capabilities:
            model_capabilities["capability_scope"] = (
                "provider_declared_model_metadata_not_adapter_authorization"
            )
            metadata["model_capabilities"] = model_capabilities

        result.append(metadata)
    return result


def _model_catalog_entries(
    provider: str,
    model_ids: list[str],
    model_metadata: list[dict] | None = None,
) -> list[dict]:
    metadata_by_id = {
        item.get("id"): item
        for item in (model_metadata or [])
        if isinstance(item, dict) and isinstance(item.get("id"), str)
    }
    entries: list[dict] = []
    for model_id in model_ids:
        metadata = metadata_by_id.get(model_id, {})
        capabilities = metadata.get("model_capabilities")
        entries.append({
            "provider_id": provider,
            "model_id": model_id,
            "display_name": metadata.get("display_name"),
            "metadata_source": "provider_models_catalog",
            "metadata_state": "provider_declared" if capabilities or any(
                key in metadata for key in ("context_window", "max_output_tokens", "display_name")
            ) else "identifier_only",
            "model_capabilities": capabilities,
            "context_window": metadata.get("context_window"),
            "max_output_tokens": metadata.get("max_output_tokens"),
        })
    return entries


def _ollama_loopback_url() -> str:
    base_url = settings.ollama_base_url
    parsed = urlsplit(base_url)
    if (
        parsed.scheme != "http"
        or parsed.hostname not in {"127.0.0.1", "localhost", "::1"}
        or parsed.username is not None
        or parsed.password is not None
        or parsed.query
        or parsed.fragment
    ):
        raise ValueError("Ollama URL must be a loopback HTTP URL")
    return base_url.rstrip("/")


def discover_ollama() -> ProviderStatus:
    try:
        base_url = _ollama_loopback_url()
    except (AttributeError, ValueError):
        return ProviderStatus(
            "ollama", "local", "error", True, [], "invalid_configuration"
        )

    try:
        response = httpx.get(
            f"{base_url}/api/tags",
            timeout=1.0,
            follow_redirects=False,
        )
        response.raise_for_status()
        payload = response.json()
        models_value = payload["models"]
        if not isinstance(models_value, list):
            raise TypeError("models must be a list")
        models: list[str] = []
        for item in models_value:
            if not isinstance(item, dict):
                raise TypeError("model entry must be an object")
            name = item.get("name")
            if not isinstance(name, str) or not name.strip():
                raise ValueError("model name must be a non-empty string")
            models.append(name)
    except httpx.TimeoutException:
        return ProviderStatus("ollama", "local", "timeout", True, [], "timeout")
    except httpx.ConnectError:
        return ProviderStatus(
            "ollama", "local", "unavailable", True, [], "connection_error"
        )
    except httpx.HTTPStatusError:
        return ProviderStatus("ollama", "local", "error", True, [], "http_error")
    except httpx.RequestError:
        return ProviderStatus("ollama", "local", "error", True, [], "connection_error")
    except (KeyError, TypeError, ValueError):
        return ProviderStatus("ollama", "local", "error", True, [], "invalid_response")

    status = "available" if models else "no_models"
    return ProviderStatus("ollama", "local", status, True, models)



_OPENAI_COMPATIBLE_PROVIDERS = {
    "gemini": (
        "gemini_api_key",
        "gemini_base_url",
        "https://generativelanguage.googleapis.com/v1beta/openai",
    ),
    "deepseek": (
        "deepseek_api_key",
        "deepseek_base_url",
        "https://api.deepseek.com",
    ),
    "openai": (
        "openai_api_key",
        "openai_base_url",
        "https://api.openai.com/v1",
    ),
}
_DYNAMIC_PROVIDERS: dict[str, dict[str, str]] = {}
_DYNAMIC_PROVIDERS_LOCK = Lock()
_DYNAMIC_PROVIDER_ID = re.compile(r"^custom_[a-z0-9][a-z0-9_-]{2,47}$")


@dataclass(frozen=True)
class PinnedCustomProviderEndpoint:
    base_url: str
    host_header: str
    sni_hostname: str


def _resolve_public_dns_addresses(hostname: str, port: int) -> tuple[str, ...]:
    """Resolve once and return only after every answer is confirmed globally routable."""
    try:
        answers = socket.getaddrinfo(hostname, port, type=socket.SOCK_STREAM)
    except OSError:
        raise ValueError("Custom provider hostname could not be resolved") from None

    addresses: set[str] = set()
    for answer in answers:
        try:
            address = ipaddress.ip_address(answer[4][0].split("%", 1)[0])
        except (IndexError, ValueError, TypeError):
            raise ValueError("Custom provider hostname returned an invalid address") from None
        addresses.add(str(address))
        if not address.is_global:
            raise ValueError("Custom provider hostname must resolve only to public IP addresses")

    if not addresses:
        raise ValueError("Custom provider hostname has no usable DNS addresses")
    return tuple(sorted(addresses, key=lambda item: (ipaddress.ip_address(item).version, ipaddress.ip_address(item).packed)))


def _assert_public_dns_resolution(hostname: str, port: int) -> None:
    _resolve_public_dns_addresses(hostname, port)


def pin_custom_base_url(value: str) -> PinnedCustomProviderEndpoint:
    """Pin the network destination to a validated IP while retaining HTTPS host identity.

    HTTPX connects to the explicit IP in ``base_url``. The original hostname is
    retained in Host and the TLS SNI extension, so certificate verification and
    virtual-host routing still use the configured provider hostname.
    """
    normalized = validate_custom_base_url(value, resolve_dns=False)
    parsed = urlsplit(normalized)
    hostname = (parsed.hostname or "").lower().rstrip(".")
    try:
        hostname = hostname.encode("idna").decode("ascii")
        port = 443 if parsed.port is None else parsed.port
    except (UnicodeError, ValueError):
        raise ValueError("Custom provider hostname or port is invalid") from None
    if not 1 <= port <= 65535:
        raise ValueError("Custom provider URL contains an invalid port")

    addresses = _resolve_public_dns_addresses(hostname, port)
    selected_ip = ipaddress.ip_address(addresses[0])
    ip_host = f"[{selected_ip.compressed}]" if selected_ip.version == 6 else selected_ip.compressed
    authority = ip_host if port == 443 else f"{ip_host}:{port}"
    pinned_base_url = urlunsplit(("https", authority, parsed.path, "", "")).rstrip("/")
    host_header = hostname if port == 443 else f"{hostname}:{port}"
    return PinnedCustomProviderEndpoint(
        base_url=pinned_base_url,
        host_header=host_header,
        sni_hostname=hostname,
    )

def validate_custom_base_url(value: str, *, resolve_dns: bool = True) -> str:
    if not isinstance(value, str) or len(value) > 512:
        raise ValueError("Custom provider URL is invalid")
    normalized = value.strip()
    parsed = urlsplit(normalized)
    try:
        port = 443 if parsed.port is None else parsed.port
    except ValueError:
        raise ValueError("Custom provider URL contains an invalid port") from None
    try:
        address = ipaddress.ip_address(parsed.hostname or "")
    except ValueError:
        address = None
    hostname = (parsed.hostname or "").lower().rstrip(".")
    if (
        parsed.scheme != "https"
        or not hostname
        or parsed.username is not None
        or parsed.password is not None
        or parsed.query
        or parsed.fragment
        or hostname.endswith((".localhost", ".local", ".internal", ".test"))
        or hostname in {"localhost", "metadata.google.internal"}
        or address is not None
    ):
        raise ValueError("Custom provider URL must be a public HTTPS hostname without credentials, query, or fragment")
    if resolve_dns:
        _assert_public_dns_resolution(hostname, port)
    return normalized.rstrip("/")


# Backward-private alias retained for callers and older tests.
_validate_custom_base_url = validate_custom_base_url


def configure_dynamic_providers(profiles: list[dict]) -> list[dict]:
    """Replace the in-memory Android custom provider registry without persisting secrets."""
    if not isinstance(profiles, list) or len(profiles) > 8:
        raise ValueError("At most eight custom providers may be configured")
    replacement: dict[str, dict[str, str]] = {}
    for profile in profiles:
        if not isinstance(profile, dict) or set(profile) != {
            "provider_id", "display_name", "base_url", "protocol", "api_key"
        }:
            raise ValueError("Custom provider profile fields are invalid")
        provider_id = profile["provider_id"]
        display_name = profile["display_name"]
        api_key = profile["api_key"]
        if (
            not isinstance(provider_id, str)
            or not _DYNAMIC_PROVIDER_ID.fullmatch(provider_id)
            or provider_id in {"custom_ollama"}
            or provider_id in replacement
        ):
            raise ValueError("Custom provider identifier is invalid or duplicated")
        if not isinstance(display_name, str) or not 2 <= len(display_name.strip()) <= 48:
            raise ValueError("Custom provider display name is invalid")
        if profile["protocol"] != "openai_compatible":
            raise ValueError("Only the OpenAI-compatible chat protocol is supported")
        if not isinstance(api_key, str) or not 8 <= len(api_key.strip()) <= 4096:
            raise ValueError("Custom provider API key length is invalid")
        replacement[provider_id] = {
            "display_name": display_name.strip(),
            "base_url": validate_custom_base_url(profile["base_url"], resolve_dns=False),
            "api_key": api_key.strip(),
        }
    with _DYNAMIC_PROVIDERS_LOCK:
        _DYNAMIC_PROVIDERS.clear()
        _DYNAMIC_PROVIDERS.update(replacement)
    return [
        {"provider": provider_id, "display_name": profile["display_name"], "configured": True}
        for provider_id, profile in replacement.items()
    ]


def get_dynamic_provider_config(provider: str) -> dict[str, str] | None:
    with _DYNAMIC_PROVIDERS_LOCK:
        profile = _DYNAMIC_PROVIDERS.get(provider)
        return dict(profile) if profile is not None else None


_NON_CHAT_MODEL_MARKERS = (
    "gpt-image",
    "embedding",
    "embed-",
    "imagen",
    "image-generation",
    "text-to-speech",
    "-tts",
    "transcription",
    "whisper",
    "moderation",
    "rerank",
    "veo",
    "speech",
    "audio",
    "video-generation",
)


def _compatible_base_url(value: str) -> str:
    parsed = urlsplit(value)
    try:
        # Accessing .port validates malformed and out-of-range port values.
        parsed.port
    except ValueError:
        raise ValueError("OpenAI-compatible provider URL contains an invalid port") from None
    is_loopback_http = (
        parsed.scheme == "http"
        and parsed.hostname in {"127.0.0.1", "localhost", "::1"}
    )
    if (
        not parsed.hostname
        or not (parsed.scheme == "https" or is_loopback_http)
        or parsed.username is not None
        or parsed.password is not None
        or parsed.query
        or parsed.fragment
    ):
        raise ValueError("OpenAI-compatible provider URL must use HTTPS or loopback HTTP")
    return value.rstrip("/")


def _chat_model_ids(payload: object) -> list[str]:
    if not isinstance(payload, dict) or not isinstance(payload.get("data"), list):
        raise ValueError("Model catalog must contain a data array")
    models: list[str] = []
    seen: set[str] = set()
    for item in payload["data"]:
        if not isinstance(item, dict):
            continue
        model_id = item.get("id")
        if not isinstance(model_id, str):
            continue
        model_id = model_id.strip()
        lowered = model_id.lower()
        if (
            not model_id
            or model_id in seen
            or any(marker in lowered for marker in _NON_CHAT_MODEL_MARKERS)
        ):
            continue
        seen.add(model_id)
        models.append(model_id)
    return models


def discover_openai_compatible(provider: str) -> ProviderStatus:
    configuration = _OPENAI_COMPATIBLE_PROVIDERS.get(provider)
    dynamic = get_dynamic_provider_config(provider)
    if configuration is None and dynamic is None:
        return ProviderStatus(provider, "cloud", "error", False, [], "unsupported_provider")

    display_name = None
    if dynamic is not None:
        api_key = dynamic["api_key"]
        raw_base_url = dynamic["base_url"]
        display_name = dynamic["display_name"]
    else:
        key_name, url_name, default_url = configuration
        api_key = getattr(settings, key_name, None)
        raw_base_url = getattr(settings, url_name, None) or default_url
    if not isinstance(api_key, str) or not api_key.strip():
        return ProviderStatus(provider, "cloud", "not_configured", False, [], display_name=display_name)

    try:
        endpoint = pin_custom_base_url(raw_base_url) if dynamic is not None else None
        base_url = endpoint.base_url if endpoint is not None else _compatible_base_url(raw_base_url)
        request_headers = {"Authorization": f"Bearer {api_key.strip()}"}
        request_extensions = {}
        if endpoint is not None:
            request_headers["Host"] = endpoint.host_header
            request_extensions["sni_hostname"] = endpoint.sni_hostname
    except (AttributeError, TypeError, ValueError):
        return ProviderStatus(
            provider, "cloud", "error", True, [], "invalid_configuration"
        )

    try:
        with httpx.Client(timeout=_PROVIDER_CATALOG_TIMEOUT, follow_redirects=False, trust_env=False) as client:
            response = client.get(
                f"{base_url}/models",
                headers=request_headers,
                extensions=request_extensions,
            )
        response.raise_for_status()
        catalog_payload = response.json()
        models = _chat_model_ids(catalog_payload)
        model_metadata = _provider_declared_model_metadata(catalog_payload, models)
    except httpx.TimeoutException:
        return ProviderStatus(provider, "cloud", "timeout", True, [], "timeout", display_name)
    except httpx.HTTPStatusError as exc:
        status = exc.response.status_code
        category = (
            "authentication_or_permission"
            if status in {401, 403}
            else "rate_limited"
            if status == 429
            else "provider_server_error"
            if status >= 500
            else "http_error"
        )
        return ProviderStatus(provider, "cloud", "error", True, [], category, display_name)
    except httpx.ConnectError:
        return ProviderStatus(provider, "cloud", "unavailable", True, [], "connection_error", display_name)
    except httpx.RequestError:
        return ProviderStatus(provider, "cloud", "error", True, [], "connection_error", display_name)
    except (TypeError, ValueError):
        return ProviderStatus(provider, "cloud", "error", True, [], "invalid_model_catalog", display_name)

    return ProviderStatus(
        provider,
        "cloud",
        "available" if models else "no_models",
        True,
        models,
        display_name=display_name,
        model_metadata=model_metadata,
    )


def discover_deepseek() -> ProviderStatus:
    return discover_openai_compatible("deepseek")


def discover_openai() -> ProviderStatus:
    return discover_openai_compatible("openai")


def discover_gemini() -> ProviderStatus:
    return _cached_openai_compatible_discovery("gemini")


# Provider catalogs are remote I/O. Cache them briefly so routine local-first
# chat routing does not wait for cloud API timeouts on every request.
_CATALOG_CACHE_TTL_SECONDS = 30.0
_catalog_cache: dict[tuple[str, str, str], tuple[float, ProviderStatus]] = {}
_catalog_cache_lock = Lock()


def _copy_status(status: ProviderStatus) -> ProviderStatus:
    return ProviderStatus(
        status.provider,
        status.kind,
        status.status,
        status.configured,
        list(status.models),
        status.error,
        status.display_name,
        [dict(item) for item in status.model_metadata],
    )


def _cached_catalog_status(
    provider: str,
    base_url: str,
    api_key: str,
) -> ProviderStatus:
    credential_fingerprint = hashlib.sha256(
        api_key.strip().encode("utf-8")
    ).hexdigest()
    cache_key = (provider, str(base_url), credential_fingerprint)
    now = monotonic()

    with _catalog_cache_lock:
        cached = _catalog_cache.get(cache_key)
        if cached is not None and cached[0] > now:
            return _copy_status(cached[1])

    status = discover_openai_compatible(provider)
    # Cache only a valid catalog. Timeouts, authentication failures and network
    # errors must be retryable immediately after the user repairs connectivity
    # or rotates a credential; caching them for the full TTL made recovery slow.
    if status.status in {"available", "no_models"}:
        expires_at = monotonic() + _CATALOG_CACHE_TTL_SECONDS
        with _catalog_cache_lock:
            expired = [
                key for key, (expiry, _) in _catalog_cache.items()
                if expiry <= now
            ]
            for key in expired:
                _catalog_cache.pop(key, None)
            _catalog_cache[cache_key] = (expires_at, status)

    return _copy_status(status)


def _cached_openai_compatible_discovery(provider: str) -> ProviderStatus:
    configuration = _OPENAI_COMPATIBLE_PROVIDERS.get(provider)
    if configuration is None:
        return discover_openai_compatible(provider)

    key_name, url_name, default_url = configuration
    api_key = getattr(settings, key_name, None)
    if not isinstance(api_key, str) or not api_key.strip():
        return ProviderStatus(provider, "cloud", "not_configured", False, [])

    base_url = getattr(settings, url_name, None) or default_url
    return _cached_catalog_status(provider, str(base_url), api_key)


def _cached_dynamic_provider_discovery(provider: str) -> ProviderStatus:
    profile = get_dynamic_provider_config(provider)
    if profile is None:
        return ProviderStatus(provider, "cloud", "error", False, [], "unsupported_provider")
    return _cached_catalog_status(provider, profile["base_url"], profile["api_key"])


def discover_providers() -> list[ProviderStatus]:
    """Android runtime exposes cloud providers only; local Ollama is excluded."""
    with _DYNAMIC_PROVIDERS_LOCK:
        dynamic_ids = list(_DYNAMIC_PROVIDERS)
    return [
        discover_gemini(),
        _cached_openai_compatible_discovery("deepseek"),
        _cached_openai_compatible_discovery("openai"),
        *[_cached_dynamic_provider_discovery(provider_id) for provider_id in dynamic_ids],
    ]
