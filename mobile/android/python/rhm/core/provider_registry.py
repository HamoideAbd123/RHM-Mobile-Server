import hashlib
from dataclasses import asdict, dataclass
from threading import Lock
from time import monotonic
from urllib.parse import urlsplit

import httpx

from rhm.config import settings

GEMINI_MODEL = "gemini-3.6-flash"


@dataclass(frozen=True)
class ProviderStatus:
    provider: str
    kind: str
    status: str
    configured: bool
    models: list[str]
    error: str | None = None

    def as_dict(self) -> dict:
        return asdict(self)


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
    if configuration is None:
        return ProviderStatus(provider, "cloud", "error", False, [], "unsupported_provider")

    key_name, url_name, default_url = configuration
    api_key = getattr(settings, key_name, None)
    if not isinstance(api_key, str) or not api_key.strip():
        return ProviderStatus(provider, "cloud", "not_configured", False, [])

    try:
        base_url = _compatible_base_url(
            getattr(settings, url_name, None) or default_url
        )
    except (AttributeError, TypeError, ValueError):
        return ProviderStatus(
            provider, "cloud", "error", True, [], "invalid_configuration"
        )

    try:
        response = httpx.get(
            f"{base_url}/models",
            headers={"Authorization": f"Bearer {api_key.strip()}"},
            timeout=2.0,
            follow_redirects=False,
        )
        response.raise_for_status()
        models = _chat_model_ids(response.json())
    except httpx.TimeoutException:
        return ProviderStatus(provider, "cloud", "timeout", True, [], "timeout")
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
        return ProviderStatus(provider, "cloud", "error", True, [], category)
    except httpx.ConnectError:
        return ProviderStatus(provider, "cloud", "unavailable", True, [], "connection_error")
    except httpx.RequestError:
        return ProviderStatus(provider, "cloud", "error", True, [], "connection_error")
    except (TypeError, ValueError):
        return ProviderStatus(provider, "cloud", "error", True, [], "invalid_model_catalog")

    return ProviderStatus(
        provider,
        "cloud",
        "available" if models else "no_models",
        True,
        models,
    )


def discover_deepseek() -> ProviderStatus:
    return discover_openai_compatible("deepseek")


def discover_openai() -> ProviderStatus:
    return discover_openai_compatible("openai")


def discover_gemini() -> ProviderStatus:
    configured = bool(settings.gemini_api_key)
    return ProviderStatus(
        "gemini",
        "cloud",
        "configured_unverified" if configured else "not_configured",
        configured,
        [GEMINI_MODEL] if configured else [],
    )


# Provider catalogs are remote I/O. Cache them briefly so routine local-first
# chat routing does not wait for cloud API timeouts on every request.
_CATALOG_CACHE_TTL_SECONDS = 30.0
_catalog_cache: dict[tuple[str, str, str], tuple[float, ProviderStatus]] = {}
_catalog_cache_lock = Lock()


def _cached_openai_compatible_discovery(provider: str) -> ProviderStatus:
    configuration = _OPENAI_COMPATIBLE_PROVIDERS.get(provider)
    if configuration is None:
        return discover_openai_compatible(provider)

    key_name, url_name, default_url = configuration
    api_key = getattr(settings, key_name, None)
    if not isinstance(api_key, str) or not api_key.strip():
        return ProviderStatus(provider, "cloud", "not_configured", False, [])

    base_url = getattr(settings, url_name, None) or default_url
    credential_fingerprint = hashlib.sha256(
        api_key.strip().encode("utf-8")
    ).hexdigest()
    cache_key = (provider, str(base_url), credential_fingerprint)
    now = monotonic()

    with _catalog_cache_lock:
        cached = _catalog_cache.get(cache_key)
        if cached is not None and cached[0] > now:
            status = cached[1]
            return ProviderStatus(
                status.provider,
                status.kind,
                status.status,
                status.configured,
                list(status.models),
                status.error,
            )

    status = discover_openai_compatible(provider)
    expires_at = monotonic() + _CATALOG_CACHE_TTL_SECONDS
    with _catalog_cache_lock:
        expired = [
            key for key, (expiry, _) in _catalog_cache.items()
            if expiry <= now
        ]
        for key in expired:
            _catalog_cache.pop(key, None)
        _catalog_cache[cache_key] = (expires_at, status)

    return ProviderStatus(
        status.provider,
        status.kind,
        status.status,
        status.configured,
        list(status.models),
        status.error,
    )


def discover_providers() -> list[ProviderStatus]:
    """Android runtime exposes cloud providers only; local Ollama is excluded."""
    return [
        discover_gemini(),
        _cached_openai_compatible_discovery("deepseek"),
        _cached_openai_compatible_discovery("openai"),
    ]
