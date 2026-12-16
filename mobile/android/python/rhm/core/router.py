from dataclasses import dataclass

from rhm.config import settings
from rhm.core.provider_registry import (
    GEMINI_MODEL,
    ProviderStatus,
    discover_providers,
)


@dataclass(frozen=True)
class ModelRequest:
    task_type: str
    prompt: str
    preferred_provider: str | None = None
    preferred_model: str | None = None
    allow_cloud_fallback: bool = False


@dataclass(frozen=True)
class ModelRoute:
    provider: str
    model: str
    reason: str


class ModelRouter:
    """Resolve chat models from local discovery and explicit cloud policy."""

    def available_providers(self) -> list[str]:
        return [
            status.provider
            for status in self.provider_status()
            if status.status in {"available", "configured_unverified"}
        ]

    def provider_status(self) -> list[ProviderStatus]:
        return discover_providers()

    def route(
        self,
        request: ModelRequest,
        *,
        statuses: list[ProviderStatus] | None = None,
    ) -> ModelRoute:
        return self.fallback_routes(request, statuses=statuses)[0]

    def fallback_routes(
        self,
        request: ModelRequest,
        *,
        statuses: list[ProviderStatus] | None = None,
    ) -> list[ModelRoute]:
        statuses = {
            status.provider: status
            for status in (statuses if statuses is not None else self.provider_status())
        }
        configured_provider = getattr(settings, "rhm_preferred_provider", None)
        provider = request.preferred_provider or configured_provider
        configured_model = getattr(settings, "rhm_preferred_model", None)
        model = request.preferred_model or configured_model
        cloud_fallback = (
            request.allow_cloud_fallback
            and getattr(settings, "rhm_cloud_fallback_enabled", False)
        )

        if provider:
            if provider in {"gemini", "deepseek", "openai"} and model is None:
                routes = self._resolve_cloud_candidates(
                    provider, None, statuses, f"explicit {provider} selection"
                )
                if not routes:
                    raise ValueError(
                        f"{provider} credentials or a discoverable chat model are not configured."
                    )
            else:
                routes = [self._resolve_explicit(provider, model, statuses)]
            if provider == "ollama" and cloud_fallback:
                routes.extend(self._enabled_cloud_fallbacks(statuses))
            return routes

        if model:
            for provider_name in self._priority():
                status = statuses.get(provider_name)
                if status and model in status.models:
                    route = self._resolve_explicit(provider_name, model, statuses)
                    routes = [route]
                    if provider_name == "ollama" and cloud_fallback:
                        routes.extend(self._enabled_cloud_fallbacks(statuses))
                    return routes
            raise ValueError(f"Preferred model '{model}' is not currently available")

        # Android is cloud-only. Select the first configured cloud provider by
        # priority; additional providers are eligible only when the request and
        # app policy both explicitly enable fallback.
        routes: list[ModelRoute] = []
        for provider_name in self._priority():
            if provider_name not in {"gemini", "deepseek", "openai"}:
                continue
            candidates = self._resolve_cloud_candidates(
                provider_name,
                None,
                statuses,
                "Android cloud provider priority",
            )
            if candidates:
                routes.extend(candidates)
                if not cloud_fallback:
                    break

        if routes:
            return routes

        raise ValueError(
            "No configured cloud AI provider is available. Configure Gemini, "
            "DeepSeek, or OpenAI and retry."
        )

    @staticmethod
    def _priority() -> list[str]:
        configured = getattr(settings, "rhm_provider_priority", "ollama,gemini,deepseek,openai")
        priority = [
            value.strip().lower()
            for value in configured.split(",")
            if value.strip()
        ]
        supported = {"ollama", "gemini", "deepseek", "openai"}
        return [provider for provider in priority if provider in supported] or [
            "ollama",
            "gemini",
            "deepseek",
            "openai",
        ]

    @staticmethod
    def _local_model(status: ProviderStatus, preferred: str | None) -> str:
        if status.status != "available" or not status.models:
            raise ValueError(
                "Ollama has no installed models. Install a model or select another provider."
            )
        if preferred:
            if preferred not in status.models:
                raise ValueError(f"Selected Ollama model '{preferred}' is not installed")
            return preferred
        default = getattr(settings, "ollama_default_model", None)
        if default:
            if default not in status.models:
                raise ValueError(f"Configured Ollama model '{default}' is not installed")
            return default
        return status.models[0]

    def _resolve_explicit(
        self,
        provider: str,
        model: str | None,
        statuses: dict[str, ProviderStatus],
    ) -> ModelRoute:
        if provider == "ollama":
            status = statuses.get("ollama")
            if status is None:
                raise ValueError("Ollama provider is not registered")
            selected = self._local_model(status, model)
            return ModelRoute(
                "ollama", selected, "explicitly selected local Ollama provider and model"
            )
        if provider in {"gemini", "deepseek", "openai"}:
            routes = self._resolve_cloud_candidates(
                provider, model, statuses, f"explicit {provider} selection"
            )
            if not routes:
                raise ValueError(
                    f"{provider} credentials or a discoverable chat model are not configured."
                )
            return routes[0]
        raise ValueError(f"Selected provider '{provider}' is not supported")

    def _enabled_cloud_fallbacks(
        self,
        statuses: dict[str, ProviderStatus],
    ) -> list[ModelRoute]:
        routes: list[ModelRoute] = []
        for provider in self._priority():
            if provider not in {"gemini", "deepseek", "openai"}:
                continue
            routes.extend(
                self._resolve_cloud_candidates(
                    provider, None, statuses, "explicit cloud fallback"
                )
            )
        return routes

    @staticmethod
    def _resolve_cloud_candidates(
        provider: str,
        preferred_model: str | None,
        statuses: dict[str, ProviderStatus],
        reason: str,
    ) -> list[ModelRoute]:
        if provider == "gemini":
            route = ModelRouter._resolve_gemini(statuses, preferred_model, reason)
            return [route] if route is not None else []

        status = statuses.get(provider)
        if status is None or not status.configured or status.status != "available":
            return []
        if not status.models:
            return []
        if preferred_model is not None:
            if preferred_model not in status.models:
                raise ValueError(f"Selected {provider} model '{preferred_model}' is not available")
            model_ids = [preferred_model]
        else:
            model_ids = status.models
        return [
            ModelRoute(provider=provider, model=model, reason=reason)
            for model in model_ids
        ]

    @staticmethod
    def _resolve_gemini(
        statuses: dict[str, ProviderStatus],
        preferred_model: str | None,
        reason: str,
    ) -> ModelRoute | None:
        status = statuses.get("gemini")
        if status is None or not status.configured:
            return None
        model = preferred_model or GEMINI_MODEL
        if model not in status.models:
            raise ValueError(f"Selected Gemini model '{model}' is not available")
        return ModelRoute(
            provider="gemini",
            model=model,
            reason=reason,
        )
