import unittest
from unittest.mock import MagicMock, patch

import httpx

from rhm.core.providers import ChatMessage, OpenAICompatibleProvider


class _FakeStreamResponse:
    def __init__(self, lines):
        self.lines = list(lines)

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        return False

    def raise_for_status(self):
        return None

    def iter_lines(self):
        yield from self.lines


class _FakeHttpClient:
    def __init__(self, *, response=None, stream_response=None):
        self.response = response
        self.stream_response = stream_response
        self.post = MagicMock(return_value=response)
        self.stream = MagicMock(return_value=stream_response)

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        return False


class OpenAICompatibleProviderTimeoutTests(unittest.TestCase):
    def setUp(self):
        self.messages = [ChatMessage(role="user", content="hello")]
        self.provider = OpenAICompatibleProvider(
            "gemini",
            "test-provider-secret-value",
            "https://provider.example/v1",
            timeout_seconds=37,
        )

    def test_non_streaming_request_uses_configured_timeout(self):
        response = httpx.Response(
            200,
            json={"choices": [{"message": {"content": "hello"}}]},
            request=httpx.Request(
                "POST", "https://provider.example/v1/chat/completions"
            ),
        )
        client = _FakeHttpClient(response=response)
        with patch(
            "rhm.core.providers.httpx.Client",
            return_value=client,
        ) as client_factory:
            result = self.provider.chat(self.messages, "chat-model")

        client_factory.assert_called_once_with(
            timeout=37,
            follow_redirects=False,
            trust_env=False,
        )
        self.assertEqual(result.content, "hello")

    def test_streaming_request_uses_configured_timeout(self):
        response = _FakeStreamResponse(
            [
                'data: {"choices":[{"delta":{"content":"hello"}}]}',
                "data: [DONE]",
            ]
        )
        client = _FakeHttpClient(stream_response=response)
        with patch(
            "rhm.core.providers.httpx.Client",
            return_value=client,
        ) as client_factory:
            chunks = list(self.provider.stream_chat(self.messages, "chat-model"))

        client_factory.assert_called_once_with(
            timeout=37,
            follow_redirects=False,
            trust_env=False,
        )
        self.assertEqual(chunks, ["hello"])

    def test_timeout_must_be_an_integer_within_the_supported_range(self):
        for value in (True, 0, 121, 1.5):
            with self.subTest(timeout_seconds=value):
                with self.assertRaises((TypeError, ValueError)):
                    OpenAICompatibleProvider(
                        "gemini",
                        "test-provider-secret-value",
                        "https://provider.example/v1",
                        timeout_seconds=value,
                    )


if __name__ == "__main__":
    unittest.main()
