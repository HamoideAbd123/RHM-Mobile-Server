import json
import httpx
import socket
import threading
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
from rhm.core.providers import (
    ChatMessage,
    OpenAICompatibleProvider,
    ProviderError,
    StreamCancellation,
    StreamCancelled,
    build_provider,
)
from rhm.core.router import ModelRequest, ModelRouter
from rhm_android_server import (
    _RUNTIME,
    configure_dynamic_providers_json,
    configure_provider_routing_policy_json,
)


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
 
    def test_default_routing_uses_one_model_without_silent_provider_fallback(self):
        statuses = [
            ProviderStatus(
                "gemini", "cloud", "available", True,
                ["gemini-chat-primary", "gemini-chat-alternate"],
            ),
            ProviderStatus(
                "openai", "cloud", "available", True,
                ["gpt-primary", "gpt-alternate"],
            ),
            ProviderStatus(
                "deepseek", "cloud", "available", True,
                ["deepseek-primary", "deepseek-alternate"],
            ),
        ]
        with patch.object(
            provider_registry_module.settings,
            "rhm_provider_priority",
            "gemini,openai,deepseek",
        ), patch("rhm.core.router.settings.rhm_cloud_fallback_enabled", False):
            routes = ModelRouter().fallback_routes(
                ModelRequest(task_type="chat", prompt="hello"),
                statuses=statuses,
            )

        self.assertEqual(
            [(route.provider, route.model) for route in routes],
            [("gemini", "gemini-chat-primary")],
        )

    def test_catalog_discovery_uses_mobile_friendly_bounded_timeout(self):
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
            status = discover_openai_compatible("custom_acme")

        self.assertEqual(status.status, "available")
        timeout = client_factory.call_args.kwargs["timeout"]
        self.assertEqual(timeout.connect, 5.0)
        self.assertEqual(timeout.read, 10.0)
        self.assertEqual(timeout.write, 5.0)
        self.assertEqual(timeout.pool, 5.0)

    def test_provider_catalog_errors_are_not_cached_for_the_full_ttl(self):
        configure_dynamic_providers([PROFILE])
        client = _MockCatalogClient(MagicMock())
        client.get.side_effect = httpx.ConnectError("offline")
        with patch(
            "rhm.core.provider_registry.httpx.Client",
            return_value=client,
        ):
            first = provider_registry_module._cached_dynamic_provider_discovery(
                "custom_acme"
            )
            second = provider_registry_module._cached_dynamic_provider_discovery(
                "custom_acme"
            )

        self.assertEqual(first.status, "unavailable")
        self.assertEqual(second.status, "unavailable")
        self.assertEqual(client.get.call_count, 2)

    def test_explicit_provider_fallback_requires_both_opt_ins_and_handles_discovery_failure(self):
        statuses = [
            ProviderStatus("gemini", "cloud", "timeout", True, [], "timeout"),
            ProviderStatus("openai", "cloud", "available", True, ["gpt-primary"]),
            ProviderStatus("deepseek", "cloud", "available", True, ["deepseek-primary"]),
        ]
        request = ModelRequest(
            task_type="chat",
            prompt="hello",
            preferred_provider="gemini",
            allow_cloud_fallback=True,
        )
        with patch(
            "rhm.core.router.settings.rhm_provider_priority",
            "gemini,openai,deepseek",
        ), patch("rhm.core.router.settings.rhm_cloud_fallback_enabled", False):
            with self.assertRaisesRegex(ValueError, "gemini credentials"):
                ModelRouter().fallback_routes(request, statuses=statuses)

        with patch(
            "rhm.core.router.settings.rhm_provider_priority",
            "gemini,openai,deepseek",
        ), patch("rhm.core.router.settings.rhm_cloud_fallback_enabled", True):
            routes = ModelRouter().fallback_routes(request, statuses=statuses)

        self.assertEqual(
            [(route.provider, route.model) for route in routes],
            [("openai", "gpt-primary"), ("deepseek", "deepseek-primary")],
        )

    def test_provider_routing_policy_bridge_accepts_only_boolean_opt_in(self):
        original = _RUNTIME.store

        class FakeStore:
            def configure_provider_routing_policy(self, policy):
                self.policy = policy
                return {"cloud_fallback_enabled": policy["cloud_fallback_enabled"]}

        fake = FakeStore()
        _RUNTIME.store = fake
        try:
            enabled = configure_provider_routing_policy_json(
                json.dumps({"cloud_fallback_enabled": True})
            )
            disabled = configure_provider_routing_policy_json(
                json.dumps({"cloud_fallback_enabled": False})
            )
            self.assertEqual(
                json.loads(enabled),
                {"cloud_fallback_enabled": True},
            )
            self.assertEqual(
                json.loads(disabled),
                {"cloud_fallback_enabled": False},
            )
            self.assertEqual(fake.policy, {"cloud_fallback_enabled": False})
            with self.assertRaisesRegex(ValueError, "InvalidProviderRoutingPolicy"):
                configure_provider_routing_policy_json(
                    json.dumps({"cloud_fallback_enabled": "true"})
                )
        finally:
            _RUNTIME.store = original

    def test_android_provider_discovery_and_routing_are_cloud_only(self):
        cloud_statuses = {
            "gemini": ProviderStatus(
                "gemini", "cloud", "available", True, ["gemini-chat"]
            ),
            "deepseek": ProviderStatus(
                "deepseek", "cloud", "available", True, ["deepseek-chat"]
            ),
            "openai": ProviderStatus(
                "openai", "cloud", "available", True, ["gpt-chat"]
            ),
        }

        with patch.object(
            provider_registry_module,
            "discover_gemini",
            return_value=cloud_statuses["gemini"],
        ), patch.object(
            provider_registry_module,
            "_cached_openai_compatible_discovery",
            side_effect=lambda provider: cloud_statuses[provider],
        ), patch.object(
            provider_registry_module,
            "discover_ollama",
        ) as discover_local:
            discovered = provider_registry_module.discover_providers()

        self.assertEqual(
            [status.provider for status in discovered],
            ["gemini", "deepseek", "openai"],
        )
        self.assertTrue(all(status.kind == "cloud" for status in discovered))
        discover_local.assert_not_called()

        with patch(
            "rhm.core.router.discover_providers",
            return_value=discovered,
        ), patch(
            "rhm.core.router.settings.rhm_provider_priority",
            "gemini,openai,deepseek",
        ):
            with self.assertRaisesRegex(ValueError, "Ollama provider is not registered"):
                ModelRouter().route(
                    ModelRequest(
                        task_type="chat",
                        prompt="Do not use local inference",
                        preferred_provider="ollama",
                    )
                )

            default_route = ModelRouter().route(
                ModelRequest(
                    task_type="chat",
                    prompt="Use the default cloud route",
                )
            )

        self.assertEqual(default_route.provider, "gemini")
        self.assertNotEqual(default_route.provider, "ollama")

    def test_explicit_provider_fallback_requires_request_and_app_opt_in(self):
        statuses = [
            ProviderStatus("gemini", "cloud", "available", True, ["gemini-primary", "gemini-alt"]),
            ProviderStatus("openai", "cloud", "available", True, ["gpt-primary", "gpt-alt"]),
            ProviderStatus("deepseek", "cloud", "available", True, ["deepseek-primary", "deepseek-alt"]),
        ]
        request = ModelRequest(
            task_type="chat",
            prompt="hello",
            preferred_provider="gemini",
            allow_cloud_fallback=True,
        )

        with patch("rhm.core.router.settings.rhm_cloud_fallback_enabled", False):
            disabled = ModelRouter().fallback_routes(request, statuses=statuses)
        with patch("rhm.core.router.settings.rhm_cloud_fallback_enabled", True):
            request_opt_out = ModelRouter().fallback_routes(
                ModelRequest(
                    task_type="chat",
                    prompt="hello",
                    preferred_provider="gemini",
                    allow_cloud_fallback=False,
                ),
                statuses=statuses,
            )
        self.assertEqual(
            [(route.provider, route.model) for route in request_opt_out],
            [("gemini", "gemini-primary")],
        )
        self.assertEqual(
            [(route.provider, route.model) for route in disabled],
            [("gemini", "gemini-primary")],
        )

        with patch("rhm.core.router.settings.rhm_cloud_fallback_enabled", True):
            enabled = ModelRouter().fallback_routes(request, statuses=statuses)
        self.assertEqual(
            [(route.provider, route.model) for route in enabled],
            [
                ("gemini", "gemini-primary"),
                ("openai", "gpt-primary"),
                ("deepseek", "deepseek-primary"),
            ],
        )

    def test_explicit_model_is_first_and_fallback_uses_one_default_model_per_provider(self):
        statuses = [
            ProviderStatus("gemini", "cloud", "available", True, ["gemini-primary", "gemini-alt"]),
            ProviderStatus("openai", "cloud", "available", True, ["gpt-primary", "gpt-alt"]),
            ProviderStatus("deepseek", "cloud", "available", True, ["deepseek-primary", "deepseek-alt"]),
        ]
        with patch("rhm.core.router.settings.rhm_cloud_fallback_enabled", True):
            routes = ModelRouter().fallback_routes(
                ModelRequest(
                    task_type="chat",
                    prompt="hello",
                    preferred_provider="gemini",
                    preferred_model="gemini-alt",
                    allow_cloud_fallback=True,
                ),
                statuses=statuses,
            )
        self.assertEqual(
            [(route.provider, route.model) for route in routes],
            [
                ("gemini", "gemini-alt"),
                ("openai", "gpt-primary"),
                ("deepseek", "deepseek-primary"),
            ],
        )

    def test_explicit_provider_defaults_to_one_catalog_model(self):
        statuses = [
            ProviderStatus(
                "openai", "cloud", "available", True,
                ["gpt-primary", "gpt-alternate"],
            ),
            ProviderStatus(
                "deepseek", "cloud", "available", True,
                ["deepseek-primary"],
            ),
        ]
        routes = ModelRouter().fallback_routes(
            ModelRequest(
                task_type="chat",
                prompt="hello",
                preferred_provider="openai",
            ),
            statuses=statuses,
        )
        self.assertEqual(
            [(route.provider, route.model) for route in routes],
            [("openai", "gpt-primary")],
        )

    def test_android_provider_priority_matches_accepted_product_order(self):
        custom = ProviderStatus(
            "custom_acme",
            "cloud",
            "available",
            True,
            ["acme-chat-latest"],
        )
        self.assertEqual(
            ModelRouter._priority({"custom_acme": custom}),
            ["gemini", "openai", "deepseek", "custom_acme"],
        )

        statuses = [
            ProviderStatus("deepseek", "cloud", "available", True, ["deepseek-chat"]),
            ProviderStatus("openai", "cloud", "available", True, ["gpt-chat"]),
            ProviderStatus("gemini", "cloud", "available", True, ["gemini-chat-current"]),
        ]
        routes = ModelRouter().fallback_routes(
            ModelRequest(task_type="chat", prompt="hello"),
            statuses=statuses,
        )
        self.assertEqual(len(routes), 1)
        self.assertEqual(routes[0].provider, "gemini")
        self.assertEqual(routes[0].model, "gemini-chat-current")

    def test_provider_model_registry_does_not_infer_model_capabilities(self):
        status = ProviderStatus(
            "gemini",
            "cloud",
            "available",
            True,
            ["candidate-chat-model"],
        )

        payload = status.as_dict()

        self.assertEqual(
            payload["adapter"]["adapter_id"],
            "openai_compatible_chat_completions_v1",
        )
        self.assertEqual(
            payload["adapter"]["features"]["chat_completions"],
            "implemented",
        )
        self.assertEqual(
            payload["adapter"]["features"]["streaming_sse"],
            "implemented",
        )
        self.assertEqual(
            payload["adapter"]["features"]["tool_call_dispatch"],
            "not_implemented",
        )
        self.assertEqual(
            payload["adapter"]["capability_scope"],
            "android_adapter_contract_not_vendor_model_claim",
        )
        self.assertEqual(
            payload["model_catalog"],
            [{
                "provider_id": "gemini",
                "model_id": "candidate-chat-model",
                "display_name": None,
                "metadata_source": "provider_models_catalog",
                "metadata_state": "identifier_only",
                "model_capabilities": None,
                "context_window": None,
                "max_output_tokens": None,
            }],
        )

    def test_provider_declared_model_metadata_is_bounded_and_not_adapter_authorization(self):
        catalog = {
            "data": [
                {
                    "id": "deepseek-flash",
                    "name": "DeepSeek Flash",
                    "context_window": 1048576,
                    "max_output_tokens": 393216,
                    "input_modalities": ["text", "image"],
                    "output_modalities": ["text"],
                    "effort": {
                        "supported_levels": ["low", "high", "max"],
                        "default_level": "high",
                    },
                    "api_capabilities": {
                        "anthropic_messages": {
                            "system_prompt_update": "in-history",
                            "tool_update": "addition-only",
                        },
                    },
                    "secret": "must-be-ignored",
                },
                {"id": "model-with-identifiers-only"},
            ],
        }
        model_ids = provider_registry_module._chat_model_ids(catalog)
        metadata = provider_registry_module._provider_declared_model_metadata(
            catalog,
            model_ids,
        )
        status = ProviderStatus(
            "deepseek",
            "cloud",
            "available",
            True,
            model_ids,
            model_metadata=metadata,
        )
        payload = status.as_dict()
        by_id = {
            item["model_id"]: item
            for item in payload["model_catalog"]
        }

        declared = by_id["deepseek-flash"]
        self.assertEqual(declared["metadata_state"], "provider_declared")
        self.assertEqual(declared["display_name"], "DeepSeek Flash")
        self.assertEqual(declared["context_window"], 1048576)
        self.assertEqual(declared["max_output_tokens"], 393216)
        self.assertEqual(
            declared["model_capabilities"]["input_modalities"],
            ["text", "image"],
        )
        self.assertEqual(
            declared["model_capabilities"]["effort"]["default_level"],
            "high",
        )
        self.assertEqual(
            declared["model_capabilities"]["api_capabilities"]["anthropic_messages"]["tool_update"],
            "addition-only",
        )
        self.assertEqual(
            declared["model_capabilities"]["capability_scope"],
            "provider_declared_model_metadata_not_adapter_authorization",
        )
        self.assertEqual(
            payload["adapter"]["features"]["tool_call_dispatch"],
            "not_implemented",
        )
        self.assertEqual(by_id["model-with-identifiers-only"]["metadata_state"], "identifier_only")
        self.assertNotIn("secret", json.dumps(payload))
        self.assertNotIn("must-be-ignored", json.dumps(payload))

    def test_provider_model_registry_preserves_catalog_order_without_duplicates(self):
        status = ProviderStatus(
            "custom_acme",
            "cloud",
            "available",
            True,
            ["model-b", "model-a"],
        )
        payload = status.as_dict()
        self.assertEqual(
            [item["model_id"] for item in payload["model_catalog"]],
            ["model-b", "model-a"],
        )
        self.assertEqual(payload["adapter"]["protocol"], "openai_compatible_chat_completions")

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

    def test_stream_cancellation_closes_a_blocked_provider_response(self):
        started = threading.Event()
        closed = threading.Event()

        class BlockingResponse:
            status_code = 200

            def raise_for_status(self):
                return None

            def iter_lines(self):
                started.set()
                closed.wait(timeout=3)
                if False:
                    yield "data: never"

            def close(self):
                closed.set()

        response = BlockingResponse()

        class StreamContext:
            def __enter__(self):
                return response

            def __exit__(self, exc_type, exc, traceback):
                response.close()
                return False

        client = MagicMock()
        client.__enter__.return_value = client
        client.__exit__.return_value = False
        client.stream.return_value = StreamContext()
        cancellation = StreamCancellation()
        provider = OpenAICompatibleProvider(
            "custom_acme",
            "test-cancel-secret",
            "https://8.8.8.8/v1",
        )
        result = []

        def consume():
            try:
                result.extend(
                    provider.stream_chat(
                        [ChatMessage(role="user", content="hello")],
                        "acme-chat-latest",
                        cancellation=cancellation,
                    )
                )
            except StreamCancelled:
                result.append("cancelled")

        with patch("rhm.core.providers.httpx.Client", return_value=client):
            worker = threading.Thread(target=consume)
            worker.start()
            self.assertTrue(started.wait(timeout=1))
            cancellation.cancel()
            worker.join(timeout=2)

        self.assertFalse(worker.is_alive(), "provider read was not interrupted")
        self.assertTrue(closed.is_set())
        self.assertEqual(result, ["cancelled"])

    def test_stream_cancellation_interrupts_a_real_blocked_socket_read(self):
        client_socket, provider_socket = socket.socketpair()
        read_started = threading.Event()
        peer_closed = threading.Event()

        class BlockingSocketByteStream(httpx.SyncByteStream):
            def __iter__(self):
                first_chunk = client_socket.recv(4096)
                if first_chunk:
                    yield first_chunk
                # The initial SSE fragment has no newline. HTTPX iter_lines()
                # now asks for another chunk and blocks in this real socket read.
                read_started.set()
                while True:
                    chunk = client_socket.recv(4096)
                    if not chunk:
                        peer_closed.set()
                        break
                    yield chunk

            def close(self):
                try:
                    client_socket.close()
                except OSError:
                    pass
                peer_closed.set()

        class NetworkStream:
            def get_extra_info(self, name):
                return client_socket if name == "socket" else None

        response = httpx.Response(
            200,
            headers={"content-type": "text/event-stream"},
            stream=BlockingSocketByteStream(),
            extensions={"network_stream": NetworkStream()},
        )
        client = httpx.Client(
            transport=httpx.MockTransport(lambda request: response)
        )
        cancellation = StreamCancellation()
        provider = OpenAICompatibleProvider(
            "custom_acme",
            "test-cancel-secret",
            "https://provider.example/v1",
            timeout_seconds=10,
        )
        result = []

        def consume():
            try:
                result.extend(
                    provider.stream_chat(
                        [ChatMessage(role="user", content="hello")],
                        "acme-chat-latest",
                        cancellation=cancellation,
                    )
                )
            except StreamCancelled:
                result.append("cancelled")
            except Exception as error:
                result.append(type(error).__name__)

        # Send an incomplete SSE line so HTTPX must wait for the next socket
        # read. The test uses a real socketpair, not a timing-only fake stream.
        provider_socket.sendall(b"data: ")
        worker = threading.Thread(target=consume, daemon=True)
        try:
            with patch("rhm.core.providers.httpx.Client", return_value=client):
                worker.start()
                self.assertTrue(
                    read_started.wait(timeout=2),
                    f"HTTPX did not enter the blocked socket read; result={result!r}",
                )
                cancellation.cancel()
                worker.join(timeout=3)

            self.assertFalse(
                worker.is_alive(),
                "cancellation did not interrupt the blocked socket read",
            )
            self.assertEqual(result, ["cancelled"])
            self.assertTrue(peer_closed.wait(timeout=2))
        finally:
            cancellation.cancel()
            client.close()
            provider_socket.close()

    def test_stream_cancellation_before_provider_start_does_not_open_http_client(self):
        cancellation = StreamCancellation()
        cancellation.cancel()
        provider = OpenAICompatibleProvider(
            "custom_acme",
            "test-cancel-secret",
            "https://8.8.8.8/v1",
        )
        with patch("rhm.core.providers.httpx.Client") as client:
            with self.assertRaises(StreamCancelled):
                list(
                    provider.stream_chat(
                        [ChatMessage(role="user", content="hello")],
                        "acme-chat-latest",
                        cancellation=cancellation,
                    )
                )
        client.assert_not_called()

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

        client_factory.assert_called_once_with(
            timeout=provider_registry_module._PROVIDER_CATALOG_TIMEOUT,
            follow_redirects=False,
            trust_env=False,
        )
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
        client_factory.assert_called_once_with(
            timeout=provider_registry_module._PROVIDER_CATALOG_TIMEOUT,
            follow_redirects=False,
            trust_env=False,
        )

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
