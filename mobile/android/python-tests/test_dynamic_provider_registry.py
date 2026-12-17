import json
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from rhm.core.provider_registry import (
    ProviderStatus,
    configure_dynamic_providers,
    discover_openai_compatible,
    get_dynamic_provider_config,
)
from rhm.core.providers import OpenAICompatibleProvider, build_provider
from rhm.core.router import ModelRequest, ModelRouter
from rhm_android_server import _RUNTIME, configure_dynamic_providers_json


PROFILE = {
    "provider_id": "custom_acme",
    "display_name": "Acme AI",
    "base_url": "https://api.acme.example/v1",
    "protocol": "openai_compatible",
    "api_key": "test-custom-api-key-that-must-not-leak",
}


class DynamicProviderRegistryTests(unittest.TestCase):
    def tearDown(self):
        configure_dynamic_providers([])
 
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
        with patch("rhm.core.provider_registry.httpx.get", return_value=response):
            status = discover_openai_compatible("custom_acme")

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
        self.assertEqual(provider.base_url, PROFILE["base_url"])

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
