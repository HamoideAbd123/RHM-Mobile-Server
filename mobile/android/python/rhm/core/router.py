from dataclasses import dataclass

from rhm.config import settings
from rhm.core.provider_registry import ProviderStatus, discover_providers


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
            if provider == "ollama":
                routes = [self._resolve_explicit(provider, model, statuses)]
                if cloud_fallback:
                    routes.extend(self._enabled_cloud_fallbacks(statuses))
                return routes
            routes = self._resolve_cloud_candidates(
                provider, model, statuses, f"explicit {provider} selection"
            )
            if not routes:
                # An explicitly selected provider may be temporarily unavailable
                # during discovery. Only move to another billable provider when
                # both the request and app policy have opted in above.
                if cloud_fallback:
                    alternatives = [
                        route
                        for route in self._enabled_cloud_fallbacks(statuses)
                        if route.provider != provider
                    ]
                    if alternatives:
                        return alternatives
                raise ValueError(
                    f"{provider} credentials or a discoverable chat model are not configured."
                )
            if cloud_fallback:
                routes.extend(
                    route
                    for route in self._enabled_cloud_fallbacks(statuses)
                    if route.provider != provider
                )
            return routes

        if model:
            for provider_name in self._priority(statuses):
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
        for provider_name in self._priority(statuses):
            if provider_name == "ollama":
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
            "No configured cloud AI provider is available. Add a provider credential and retry."
        )

    @staticmethod
    def _priority(statuses: dict[str, ProviderStatus] | None = None) -> list[str]:
        configured = getattr(settings, "rhm_provider_priority", "gemini,openai,deepseek")
        preferred = [
            value.strip().lower()
            for value in configured.split(",")
            if value.strip()
        ]
        registered = set(statuses or {})
        known = {"ollama", "gemini", "deepseek", "openai"} | registered
        ordered = [provider for provider in preferred if provider in known]
        ordered.extend(
            status.provider
            for status in (statuses or {}).values()
            if status.provider != "ollama" and status.provider not in ordered
        )
        return ordered or ["ollama", "gemini", "deepseek", "openai"]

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
        routes = self._resolve_cloud_candidates(
            provider, model, statuses, f"explicit {provider} selection"
        )
        if not routes:
            raise ValueError(
                f"{provider} credentials or a discoverable chat model are not configured."
            )
        return routes[0]

    def _enabled_cloud_fallbacks(
        self,
        statuses: dict[str, ProviderStatus],
    ) -> list[ModelRoute]:
        routes: list[ModelRoute] = []
        for provider in self._priority(statuses):
            if provider == "ollama":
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
        status = statuses.get(provider)
        if (
            status is None
            or not status.configured
            or status.status not in {"available", "configured_unverified"}
        ):
            return []
        if not status.models:
            return []
        if preferred_model is not None:
            if preferred_model not in status.models:
                raise ValueError(f"Selected {provider} model '{preferred_model}' is not available")
            model_ids = [preferred_model]
        else:
            # Default to one discovered model only. Trying every catalog entry
            # after a failure can silently change cost/capabilities.
            model_ids = [status.models[0]]
        return [
            ModelRoute(provider=provider, model=model, reason=reason)
            for model in model_ids
        ]

