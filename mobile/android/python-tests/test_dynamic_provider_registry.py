import json
import httpx
import socket
import unittest
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from rhm.core.provider_registry import (
    ProviderStatus,
    configure_dynamic_providers,
    discover_openai_compatible,
    get_dynamic_provider_config,
    validate_custom_base_url,
)
import rhm.core.provider_registry as provider_registry_module
from rhm.core.providers import ChatMessage, OpenAICompatibleProvider, ProviderError, build_provider
from rhm.core.router import ModelRequest, ModelRouter
from rhm_android_server import _RUNTIME, configure_dynamic_providers_json


PROFILE = {
    "provider_id": "custom_acme",
    "display_name": "Acme AI",
    "base_url": "https://api.acme.example/v1",
    "protocol": "openai_compatible",
    "api_key": "test-custom-api-key-that-must-not-leak",
}


class _MockCatalogClient:
    def __init__(self, response):
        self.get = MagicMock(return_value=response)

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        return False


class DynamicProviderRegistryTests(unittest.TestCase):
    def setUp(self):
        # Custom test domains deliberately use reserved .example names. Resolve
        # them to a documentation-free public address instead of real DNS.
        resolver = patch(
            "rhm.core.provider_registry.socket.getaddrinfo",
            return_value=[
                (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("8.8.8.8", 443))
            ],
        )
        resolver.start()
        self.addCleanup(resolver.stop)
        with provider_registry_module._catalog_cache_lock:
            provider_registry_module._catalog_cache.clear()

    def tearDown(self):
        configure_dynamic_providers([])
 
    def test_openai_compatible_adapter_uses_bounded_run_timeout(self):
        configure_dynamic_providers([PROFILE])
        provider = build_provider("custom_acme", timeout_seconds=17)
        self.assertIsInstance(provider, OpenAICompatibleProvider)
        self.assertEqual(provider.timeout_seconds, 17)

        response = httpx.Response(
            200,
            json={"choices": [{"message": {"content": "bounded reply"}}]},
            request=httpx.Request("POST", "https://8.8.8.8/v1/chat/completions"),
        )
        client = MagicMock()
        client.__enter__.return_value = client
        client.__exit__.return_value = False
        client.post.return_value = response
        with patch("rhm.core.providers.httpx.Client", return_value=client) as factory:
            result = provider.chat(
                [ChatMessage(role="user", content="hello")],
                "acme-chat-latest",
            )

        factory.assert_called_once_with(
            timeout=17,
            follow_redirects=False,
            trust_env=False,
        )
        self.assertEqual(result.content, "bounded reply")

    def test_openai_compatible_chat_normalizes_timeout_without_network_error(self):
        provider = OpenAICompatibleProvider(
            "custom_acme",
            "test-timeout-secret",
            "https://8.8.8.8/v1",
            timeout_seconds=9,
        )
        request = httpx.Request("POST", "https://8.8.8.8/v1/chat/completions")
        client = MagicMock()
        client.__enter__.return_value = client
        client.__exit__.return_value = False
        client.post.side_effect = httpx.ReadTimeout("request timed out", request=request)

        with patch("rhm.core.providers.httpx.Client", return_value=client):
            with self.assertRaises(ProviderError) as caught:
                provider.chat([ChatMessage(role="user", content="hello")], "acme-chat-latest")

        self.assertEqual(caught.exception.category, "timeout")
        self.assertNotIn("test-timeout-secret", str(caught.exception))

    def test_provider_timeout_rejects_unbounded_values(self):
        for value in (0, 121):
            with self.subTest(timeout=value), self.assertRaises(ValueError):
                OpenAICompatibleProvider(
                    "custom_acme",
                    "test-secret",
                    "https://provider.example/v1",
                    timeout_seconds=value,
                )
        with self.assertRaises(TypeError):
            OpenAICompatibleProvider(
                "custom_acme",
                "test-secret",
                "https://provider.example/v1",
                timeout_seconds=True,
            )

    def test_custom_provider_is_discovered_and_secret_is_not_returned(self):
        configured = configure_dynamic_providers([PROFILE])
        self.assertEqual(
            configured,
            [{"provider": "custom_acme", "display_name": "Acme AI", "configured": True}],
        )
        self.assertNotIn(PROFILE["api_key"], json.dumps(configured))

        response = SimpleNamespace(
            json=lambda: {
                "data": [
                    {"id": "acme-chat-latest"},
                    {"id": "acme-embedding"},
                ]
            },
        )
        response.raise_for_status = lambda: None
        client = _MockCatalogClient(response)
        with patch(
            "rhm.core.provider_registry.httpx.Client",
            return_value=client,
        ) as client_factory:
            status = discover_openai_compatible("custom_acme")

        client_factory.assert_called_once_with(timeout=2.0, follow_redirects=False, trust_env=False)
        request_args, request_kwargs = client.get.call_args
        self.assertEqual(request_args[0], "https://8.8.8.8/v1/models")
        self.assertEqual(request_kwargs["headers"]["Host"], "api.acme.example")
        self.assertEqual(request_kwargs["extensions"]["sni_hostname"], "api.acme.example")

        self.assertEqual(status.provider, "custom_acme")
        self.assertEqual(status.display_name, "Acme AI")
        self.assertEqual(status.status, "available")
        self.assertEqual(status.models, ["acme-chat-latest"])
        self.assertNotIn(PROFILE["api_key"], json.dumps(status.as_dict()))

    def test_custom_provider_routes_through_core_model_router(self):
        configure_dynamic_providers([PROFILE])
        provider = build_provider("custom_acme")
        self.assertIsInstance(provider, OpenAICompatibleProvider)
        self.assertEqual(provider.api_key, PROFILE["api_key"])
        self.assertEqual(provider.base_url, "https://8.8.8.8/v1")
        self.assertEqual(provider._request_headers["Host"], "api.acme.example")
        self.assertEqual(provider._request_extensions["sni_hostname"], "api.acme.example")

        status = ProviderStatus(
            "custom_acme",
            "cloud",
            "available",
            True,
            ["acme-chat-latest"],
            display_name="Acme AI",
        )
        route = ModelRouter().route(
            ModelRequest(
                task_type="chat",
                prompt="hello",
                preferred_provider="custom_acme",
                preferred_model="acme-chat-latest",
            ),
            statuses=[status],
        )
        self.assertEqual(route.provider, "custom_acme")
        self.assertEqual(route.model, "acme-chat-latest")

    def test_automatic_routing_includes_registered_custom_providers(self):
        status = ProviderStatus(
            "custom_acme",
            "cloud",
            "available",
            True,
            ["acme-chat-latest"],
            display_name="Acme AI",
        )
        route = ModelRouter().route(
            ModelRequest(task_type="chat", prompt="hello"),
            statuses=[status],
        )
        self.assertEqual(route.provider, "custom_acme")
        self.assertEqual(route.model, "acme-chat-latest")

    def test_custom_provider_rejects_private_http_and_ambiguous_identifiers(self):
        for bad_url in (
            "http://api.acme.example/v1",
            "https://127.0.0.1/v1",
            "https://localhost/v1",
            "https://192.168.1.10/v1",
            "https://api.acme.example/v1?token=secret",
        ):
            bad = dict(PROFILE, base_url=bad_url)
            with self.subTest(url=bad_url), self.assertRaises(ValueError):
                configure_dynamic_providers([bad])

        bad_id = dict(PROFILE, provider_id="openai")
        with self.assertRaises(ValueError):
            configure_dynamic_providers([bad_id])

    def test_custom_provider_rejects_dns_answers_that_target_private_networks(self):
        private_answers = [
            (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("10.0.0.8", 443))
        ]
        with patch(
            "rhm.core.provider_registry.socket.getaddrinfo",
            return_value=private_answers,
        ), self.assertRaises(ValueError):
            validate_custom_base_url(PROFILE["base_url"])

        with patch(
            "rhm.core.provider_registry.socket.getaddrinfo",
            side_effect=socket.gaierror("name resolution failed"),
        ), self.assertRaises(ValueError):
            validate_custom_base_url(PROFILE["base_url"])

        # An offline DNS lookup is a provider-discovery failure, not a reason
        # to stop the embedded FastAPI runtime from starting.
        configure_dynamic_providers([PROFILE])
        with patch(
            "rhm.core.provider_registry.socket.getaddrinfo",
            side_effect=socket.gaierror("offline"),
        ):
            status = discover_openai_compatible("custom_acme")
        self.assertEqual(status.status, "error")
        self.assertEqual(status.error, "invalid_configuration")

    def test_dynamic_provider_catalog_is_cached_for_the_short_ttl(self):
        configure_dynamic_providers([PROFILE])
        response = SimpleNamespace(
            json=lambda: {"data": [{"id": "acme-chat-latest"}]},
        )
        response.raise_for_status = lambda: None
        client = _MockCatalogClient(response)
        with patch(
            "rhm.core.provider_registry.httpx.Client",
            return_value=client,
        ) as client_factory:
            first = provider_registry_module._cached_dynamic_provider_discovery(
                "custom_acme"
            )
            second = provider_registry_module._cached_dynamic_provider_discovery(
                "custom_acme"
            )

        self.assertEqual(first.models, ["acme-chat-latest"])
        self.assertEqual(second.models, ["acme-chat-latest"])
        self.assertEqual(client.get.call_count, 1)
        client_factory.assert_called_once_with(timeout=2.0, follow_redirects=False, trust_env=False)

    def test_dynamic_registry_replaces_profiles_and_clears_credentials(self):
        configure_dynamic_providers([PROFILE])
        self.assertIsNotNone(get_dynamic_provider_config("custom_acme"))
        result = configure_dynamic_providers([])
        self.assertEqual(result, [])
        self.assertIsNone(get_dynamic_provider_config("custom_acme"))

    def test_private_bridge_never_echoes_dynamic_api_keys(self):
        original = _RUNTIME.store

        class FakeStore:
            def configure_dynamic_providers(self, profiles):
                self.asserted = profiles
                return [{
                    "provider": profiles[0]["provider_id"],
                    "display_name": profiles[0]["display_name"],
                    "configured": True,
                }]

        fake = FakeStore()
        _RUNTIME.store = fake
        try:
            result = configure_dynamic_providers_json(
                json.dumps({"providers": [PROFILE]})
            )
            self.assertNotIn(PROFILE["api_key"], result)
            self.assertEqual(json.loads(result)["configured"], 1)
            self.assertEqual(fake.asserted[0]["provider_id"], "custom_acme")
        finally:
            _RUNTIME.store = original


if __name__ == "__main__":
    unittest.main()
