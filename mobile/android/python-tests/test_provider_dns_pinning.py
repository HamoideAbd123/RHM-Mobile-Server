import socket
import unittest
from unittest.mock import patch

from rhm.core.provider_registry import (
    configure_dynamic_providers,
    discover_openai_compatible,
    pin_custom_base_url,
)
from rhm.core.providers import ChatMessage, build_provider


def _dns_answer(address: str, family: int = socket.AF_INET):
    return (family, socket.SOCK_STREAM, 6, "", (address, 443))


class _Response:
    status_code = 200

    def raise_for_status(self):
        return None

    def json(self):
        return {"choices": [{"message": {"content": "answer"}}]}

    def iter_lines(self):
        return [
            'data: {"choices":[{"delta":{"content":"hello"}}]}',
            "data: [DONE]",
        ]


class _StreamContext:
    def __init__(self, response):
        self.response = response

    def __enter__(self):
        return self.response

    def __exit__(self, exc_type, exc, traceback):
        return False


class _FakeClient:
    requests = []

    def __init__(self, **options):
        self.options = options

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        return False

    def get(self, url, **options):
        self.requests.append(("GET", url, options, self.options))
        response = _Response()
        response.json = lambda: {"data": [{"id": "provider-model"}]}
        return response

    def post(self, url, **options):
        self.requests.append(("POST", url, options, self.options))
        return _Response()

    def stream(self, method, url, **options):
        self.requests.append((method, url, options, self.options))
        return _StreamContext(_Response())


class CustomProviderDnsPinningTests(unittest.TestCase):
    def tearDown(self):
        configure_dynamic_providers([])
        _FakeClient.requests.clear()

    @patch("rhm.core.provider_registry.socket.getaddrinfo")
    def test_pinned_endpoint_uses_checked_ipv4_and_preserves_https_host(self, resolve):
        resolve.return_value = [_dns_answer("8.8.8.8")]
        endpoint = pin_custom_base_url("https://api.example.com/v1/")

        self.assertEqual(endpoint.base_url, "https://8.8.8.8/v1")
        self.assertEqual(endpoint.host_header, "api.example.com")
        self.assertEqual(endpoint.sni_hostname, "api.example.com")
        resolve.assert_called_once_with("api.example.com", 443, type=socket.SOCK_STREAM)

    @patch("rhm.core.provider_registry.socket.getaddrinfo")
    def test_pinned_endpoint_brackets_ipv6_address(self, resolve):
        resolve.return_value = [_dns_answer("2606:4700:4700::1111", socket.AF_INET6)]
        endpoint = pin_custom_base_url("https://api.example.com:8443/v1")

        self.assertEqual(endpoint.base_url, "https://[2606:4700:4700::1111]:8443/v1")
        self.assertEqual(endpoint.host_header, "api.example.com:8443")
        self.assertEqual(endpoint.sni_hostname, "api.example.com")

    @patch("rhm.core.provider_registry.socket.getaddrinfo")
    def test_rejects_mixed_public_and_private_dns_answers(self, resolve):
        resolve.return_value = [
            _dns_answer("8.8.8.8"),
            _dns_answer("127.0.0.1"),
        ]
        with self.assertRaisesRegex(ValueError, "public IP addresses"):
            pin_custom_base_url("https://api.example.com/v1")

    @patch("rhm.core.provider_registry.httpx.Client", _FakeClient)
    @patch("rhm.core.provider_registry.socket.getaddrinfo")
    def test_provider_discovery_connects_to_pinned_ip_with_host_and_sni(self, resolve):
        resolve.return_value = [_dns_answer("1.1.1.1")]
        configure_dynamic_providers([
            {
                "provider_id": "custom_test",
                "display_name": "Test API",
                "base_url": "https://api.example.com/v1",
                "protocol": "openai_compatible",
                "api_key": "dummy-test-api-key",
            }
        ])

        status = discover_openai_compatible("custom_test")

        self.assertEqual(status.status, "available")
        self.assertEqual(len(_FakeClient.requests), 1)
        method, url, options, client_options = _FakeClient.requests[0]
        self.assertEqual(method, "GET")
        self.assertEqual(url, "https://1.1.1.1/v1/models")
        self.assertEqual(options["headers"]["Host"], "api.example.com")
        self.assertEqual(options["extensions"]["sni_hostname"], "api.example.com")
        self.assertFalse(client_options["follow_redirects"])
        self.assertFalse(client_options["trust_env"])
        resolve.assert_called_once()

    @patch("rhm.core.providers.httpx.Client", _FakeClient)
    @patch("rhm.core.provider_registry.socket.getaddrinfo")
    def test_chat_and_stream_use_pinned_ip_with_host_and_sni(self, resolve):
        resolve.return_value = [_dns_answer("8.8.4.4")]
        configure_dynamic_providers([
            {
                "provider_id": "custom_test",
                "display_name": "Test API",
                "base_url": "https://api.example.com/v1",
                "protocol": "openai_compatible",
                "api_key": "dummy-test-api-key",
            }
        ])
        provider = build_provider("custom_test")
        messages = [ChatMessage(role="user", content="hello")]

        answer = provider.chat(messages, "test-model")
        chunks = list(provider.stream_chat(messages, "test-model"))

        self.assertEqual(answer.content, "answer")
        self.assertEqual(chunks, ["hello"])
        self.assertEqual(len(_FakeClient.requests), 2)
        for method, url, options, client_options in _FakeClient.requests:
            self.assertEqual(method, "POST")
            self.assertEqual(url, "https://8.8.4.4/v1/chat/completions")
            self.assertEqual(options["headers"]["Host"], "api.example.com")
            self.assertEqual(options["extensions"]["sni_hostname"], "api.example.com")
            self.assertFalse(client_options["follow_redirects"])
        self.assertFalse(client_options["trust_env"])
        resolve.assert_called_once_with("api.example.com", 443, type=socket.SOCK_STREAM)


if __name__ == "__main__":
    unittest.main()