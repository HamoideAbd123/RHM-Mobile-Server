import unittest
from unittest.mock import MagicMock, patch

import httpx

from rhm.core.providers import ChatMessage, OpenAICompatibleProvider, ProviderError


class _FakeHttpClient:
    def __init__(self, *, post_response=None, post_error=None, stream_response=None):
        self.post_response = post_response
        self.post_error = post_error
        self.stream_response = stream_response
        self.post = MagicMock(side_effect=self._post)
        self.stream = MagicMock(return_value=stream_response)

    def _post(self, *args, **kwargs):
        if self.post_error is not None:
            raise self.post_error
        return self.post_response

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        return False


class _FakeStreamResponse:
    def __init__(self, lines):
        self.lines = list(lines)
        self.exited = False

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        self.exited = True
        return False

    def raise_for_status(self):
        return None

    def iter_lines(self):
        yield from self.lines


class OpenAICompatibleProviderContractTests(unittest.TestCase):
    def setUp(self):
        self.api_key = "test-provider-secret-value"
        self.provider = OpenAICompatibleProvider(
            "gemini",
            self.api_key,
            "https://provider.example/v1",
        )
        self.messages = [ChatMessage(role="user", content="hello")]

    def test_chat_uses_selected_model_and_normalized_json_contract(self):
        response = httpx.Response(
            200,
            json={"choices": [{"message": {"content": "hello from RHM"}}]},
            request=httpx.Request("POST", "https://provider.example/v1/chat/completions"),
        )
        client = _FakeHttpClient(post_response=response)
        with patch("rhm.core.providers.httpx.Client", return_value=client) as factory:
            result = self.provider.chat(self.messages, "chat-model-current")

        factory.assert_called_once_with(
            timeout=60,
            follow_redirects=False,
            trust_env=False,
        )
        self.assertEqual(result.provider, "gemini")
        self.assertEqual(result.model, "chat-model-current")
        self.assertEqual(result.content, "hello from RHM")
        kwargs = client.post.call_args.kwargs
        self.assertEqual(kwargs["headers"]["Authorization"], f"Bearer {self.api_key}")
        self.assertEqual(kwargs["json"]["model"], "chat-model-current")
        self.assertEqual(kwargs["json"]["messages"], [{"role": "user", "content": "hello"}])

    def test_rate_limit_is_normalized_without_leaking_credentials(self):
        response = httpx.Response(
            429,
            request=httpx.Request("POST", "https://provider.example/v1/chat/completions"),
        )
        client = _FakeHttpClient(post_response=response)
        with patch("rhm.core.providers.httpx.Client", return_value=client):
            with self.assertRaises(ProviderError) as caught:
                self.provider.chat(self.messages, "chat-model-current")

        self.assertEqual(caught.exception.category, "rate_limited")
        self.assertEqual(caught.exception.status_code, 429)
        self.assertNotIn(self.api_key, str(caught.exception))

    def test_authentication_failure_is_normalized_without_leaking_credentials(self):
        response = httpx.Response(
            401,
            request=httpx.Request("POST", "https://provider.example/v1/chat/completions"),
        )
        client = _FakeHttpClient(post_response=response)
        with patch("rhm.core.providers.httpx.Client", return_value=client):
            with self.assertRaises(ProviderError) as caught:
                self.provider.chat(self.messages, "chat-model-current")

        self.assertEqual(caught.exception.category, "authentication_or_permission")
        self.assertEqual(caught.exception.status_code, 401)
        self.assertNotIn(self.api_key, str(caught.exception))

    def test_timeout_is_normalized_without_leaking_credentials(self):
        request = httpx.Request("POST", "https://provider.example/v1/chat/completions")
        client = _FakeHttpClient(post_error=httpx.ReadTimeout("timed out", request=request))
        with patch("rhm.core.providers.httpx.Client", return_value=client):
            with self.assertRaises(ProviderError) as caught:
                self.provider.chat(self.messages, "chat-model-current")

        self.assertEqual(caught.exception.category, "timeout")
        self.assertNotIn(self.api_key, str(caught.exception))

    def test_sse_stream_uses_selected_model_and_emits_only_text_deltas(self):
        stream = _FakeStreamResponse([
            'data: {"choices":[{"delta":{"content":"hello "}}]}',
            'data: {"choices":[{"delta":{"content":"world"}}]}',
            "data: [DONE]",
        ])
        client = _FakeHttpClient(stream_response=stream)
        with patch("rhm.core.providers.httpx.Client", return_value=client) as factory:
            chunks = list(self.provider.stream_chat(self.messages, "chat-model-current"))

        factory.assert_called_once_with(
            timeout=60,
            follow_redirects=False,
            trust_env=False,
        )
        self.assertEqual(chunks, ["hello ", "world"])
        args, kwargs = client.stream.call_args
        self.assertEqual(args[:2], ("POST", "https://provider.example/v1/chat/completions"))
        self.assertEqual(kwargs["json"]["model"], "chat-model-current")
        self.assertIs(kwargs["json"]["stream"], True)
        self.assertEqual(kwargs["headers"]["Authorization"], f"Bearer {self.api_key}")
        self.assertTrue(stream.exited)

    def test_closing_sse_consumer_closes_provider_response(self):
        stream = _FakeStreamResponse([
            'data: {"choices":[{"delta":{"content":"first"}}]}',
            'data: {"choices":[{"delta":{"content":"second"}}]}',
        ])
        client = _FakeHttpClient(stream_response=stream)
        with patch("rhm.core.providers.httpx.Client", return_value=client):
            chunks = self.provider.stream_chat(self.messages, "chat-model-current")
            self.assertEqual(next(chunks), "first")
            chunks.close()

        self.assertTrue(stream.exited)


if __name__ == "__main__":
    unittest.main()
