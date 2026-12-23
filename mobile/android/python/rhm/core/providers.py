import json
import socket
import threading
from dataclasses import dataclass
from collections.abc import Iterator
from typing import Protocol
from urllib.parse import urlsplit

import httpx

from rhm.config import settings
from rhm.core.provider_registry import (
    get_dynamic_provider_config,
    pin_custom_base_url,
)


@dataclass(frozen=True)
class ChatMessage:
    role: str
    content: str


@dataclass(frozen=True)
class LLMResponse:
    provider: str
    model: str
    content: str
    routing_reason: str | None = None


def _interrupt_stream_response(response: httpx.Response) -> None:
    """Interrupt a blocked socket read, then close the HTTPX response.

    Response.close() alone does not reliably wake a synchronous iter_lines()
    blocked in socket.recv() on another thread. HTTPX exposes the active
    httpcore NetworkStream as a response extension; shutting down its socket
    wakes that reader so the cancellation signal can be observed promptly.
    """
    try:
        network_stream = response.extensions.get("network_stream")
        if network_stream is not None:
            stream_socket = network_stream.get_extra_info("socket")
            if stream_socket is not None:
                stream_socket.shutdown(socket.SHUT_RDWR)
                stream_socket.close()
    except Exception:
        # Cancellation is best-effort during transport teardown. Always make
        # the normal response close attempt below as a fallback.
        pass
    try:
        response.close()
    except Exception:
        pass


class StreamCancelled(RuntimeError):
    """Raised when the local client explicitly cancels a provider stream."""


class StreamCancellation:
    """Thread-safe cancellation signal that closes the active provider response."""

    def __init__(self) -> None:
        self._cancelled = threading.Event()
        self._lock = threading.Lock()
        self._response = None

    @property
    def is_cancelled(self) -> bool:
        return self._cancelled.is_set()

    def raise_if_cancelled(self) -> None:
        if self.is_cancelled:
            raise StreamCancelled("Streaming response was cancelled by the client")

    def attach_response(self, response) -> None:
        with self._lock:
            if self._cancelled.is_set():
                close_now = True
            else:
                self._response = response
                close_now = False
        if close_now:
            _interrupt_stream_response(response)
            self.raise_if_cancelled()

    def detach_response(self, response) -> None:
        with self._lock:
            if self._response is response:
                self._response = None

    def cancel(self) -> None:
        self._cancelled.set()
        with self._lock:
            response = self._response
        if response is not None:
            _interrupt_stream_response(response)


class ProviderError(RuntimeError):
    """Normalized provider failure with a safe category for routing and audit logs."""

    def __init__(self, provider: str, category: str, status_code: int | None = None):
        self.provider = provider
        self.category = category
        self.status_code = status_code
        detail = f"{provider} provider failed ({category})"
        if status_code is not None:
            detail += f" [{status_code}]"
        super().__init__(detail)


class LLMProvider(Protocol):
    provider: str

    def stream_chat(
        self,
        messages: list[ChatMessage],
        model: str,
        *,
        cancellation: StreamCancellation | None = None,
    ) -> Iterator[str]:
        ...

    def chat(self, messages: list[ChatMessage], model: str) -> LLMResponse:
        ...


class OpenAICompatibleProvider:
    def __init__(
        self,
        provider: str,
        api_key: str,
        base_url: str,
        *,
        host_header: str | None = None,
        sni_hostname: str | None = None,
        timeout_seconds: int = 60,
    ):
        if isinstance(timeout_seconds, bool) or not isinstance(timeout_seconds, int):
            raise TypeError("Provider timeout must be an integer")
        if not 1 <= timeout_seconds <= 120:
            raise ValueError("Provider timeout must be between 1 and 120 seconds")
        self.provider = provider
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.timeout_seconds = timeout_seconds
        self._request_headers = {"Authorization": f"Bearer {api_key}"}
        self._request_extensions = {}
        if host_header is not None and sni_hostname is not None:
            self._request_headers["Host"] = host_header
            self._request_extensions["sni_hostname"] = sni_hostname
        elif host_header is not None or sni_hostname is not None:
            raise ValueError("Pinned provider transport requires both Host and SNI names")

    def stream_chat(
        self,
        messages: list[ChatMessage],
        model: str,
        *,
        cancellation: StreamCancellation | None = None,
    ) -> Iterator[str]:
        if cancellation is not None:
            cancellation.raise_if_cancelled()
        payload = {
            "model": model,
            "messages": [
                {"role": message.role, "content": message.content}
                for message in messages
            ],
            "stream": True,
        }
        response = None
        received_content = False
        try:
            with httpx.Client(
                timeout=self.timeout_seconds,
                follow_redirects=False,
                trust_env=False,
            ) as client:
                with client.stream(
                    "POST",
                    f"{self.base_url}/chat/completions",
                    headers=self._request_headers,
                    json=payload,
                    extensions=self._request_extensions,
                ) as response:
                    if cancellation is not None:
                        cancellation.attach_response(response)
                    try:
                        response.raise_for_status()
                        for line in response.iter_lines():
                            if cancellation is not None:
                                cancellation.raise_if_cancelled()
                            if not line or not line.startswith("data:"):
                                continue
                            data = line[5:].strip()
                            if data == "[DONE]":
                                break
                            chunk = json.loads(data)
                            choices = chunk.get("choices")
                            if not isinstance(choices, list) or not choices:
                                continue
                            delta = choices[0].get("delta", {})
                            if not isinstance(delta, dict):
                                raise ValueError("Provider stream delta must be an object")
                            content = delta.get("content", "")
                            if not isinstance(content, str):
                                raise ValueError("Provider stream content must be a string")
                            if content:
                                received_content = True
                                yield content
                    finally:
                        if cancellation is not None:
                            cancellation.detach_response(response)
            if cancellation is not None:
                cancellation.raise_if_cancelled()
            if not received_content:
                raise ValueError("Provider stream returned no content")
        except StreamCancelled:
            raise
        except httpx.TimeoutException:
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise ProviderError(self.provider, "timeout") from None
        except httpx.HTTPStatusError:
            status = response.status_code if response is not None else None
            if status == 402:
                category = "insufficient_balance"
            elif status == 429:
                category = "rate_limited"
            elif status is not None and 500 <= status <= 599:
                category = "provider_server_error"
            elif status in {401, 403}:
                category = "authentication_or_permission"
            else:
                category = "request_error"
            raise ProviderError(self.provider, category, status) from None
        except httpx.RequestError:
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise ProviderError(self.provider, "network_error") from None
        except (IndexError, KeyError, TypeError, ValueError):
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise ProviderError(self.provider, "invalid_response") from None
        except Exception:
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise
    def chat(self, messages: list[ChatMessage], model: str) -> LLMResponse:
        payload = {
            "model": model,
            "messages": [
                {"role": message.role, "content": message.content}
                for message in messages
            ],
        }
        try:
            with httpx.Client(timeout=self.timeout_seconds, follow_redirects=False, trust_env=False) as client:
                response = client.post(
                    f"{self.base_url}/chat/completions",
                    headers=self._request_headers,
                    json=payload,
                    extensions=self._request_extensions,
                )
            response.raise_for_status()
            data = response.json()
            content = data["choices"][0]["message"]["content"]
            if not isinstance(content, str) or not content.strip():
                raise ValueError("Provider response content must be a non-empty string")
        except httpx.TimeoutException:
            raise ProviderError(self.provider, "timeout") from None
        except httpx.HTTPStatusError:
            status = response.status_code
            if status == 402:
                category = "insufficient_balance"
            elif status == 429:
                category = "rate_limited"
            elif 500 <= status <= 599:
                category = "provider_server_error"
            elif status in {401, 403}:
                category = "authentication_or_permission"
            else:
                category = "request_error"
            raise ProviderError(self.provider, category, status) from None
        except httpx.RequestError:
            raise ProviderError(self.provider, "network_error") from None
        except (IndexError, KeyError, TypeError, ValueError):
            raise ProviderError(self.provider, "invalid_response") from None

        return LLMResponse(provider=self.provider, model=model, content=content)


class OllamaProvider:
    provider = "ollama"

    def __init__(
        self,
        base_url: str,
        *,
        timeout_seconds: int = 480,
        connect_timeout_seconds: int = 10,
        num_ctx: int = 2048,
        num_predict: int = 384,
        keep_alive: str = "5m",
    ):
        parsed = urlsplit(base_url)
        if (
            parsed.scheme != "http"
            or parsed.hostname not in {"127.0.0.1", "localhost", "::1"}
            or parsed.username is not None
            or parsed.password is not None
            or parsed.query
            or parsed.fragment
        ):
            raise ValueError("Ollama must use an explicitly configured loopback HTTP URL")
        if timeout_seconds < 1 or connect_timeout_seconds < 1:
            raise ValueError("Ollama timeouts must be positive")
        if num_ctx < 256 or num_predict < 1:
            raise ValueError("Ollama token limits are invalid")
        self.base_url = base_url.rstrip("/")
        self.timeout_seconds = timeout_seconds
        self.connect_timeout_seconds = connect_timeout_seconds
        self.num_ctx = num_ctx
        self.num_predict = num_predict
        self.keep_alive = keep_alive

    def stream_chat(
        self,
        messages: list[ChatMessage],
        model: str,
        *,
        cancellation: StreamCancellation | None = None,
    ) -> Iterator[str]:
        if cancellation is not None:
            cancellation.raise_if_cancelled()
        timeout = httpx.Timeout(
            connect=self.connect_timeout_seconds,
            read=self.timeout_seconds,
            write=30,
            pool=10,
        )
        response = None
        received_content = False
        try:
            with httpx.stream(
                "POST",
                f"{self.base_url}/api/chat",
                json={
                    "model": model,
                    "messages": [
                        {"role": message.role, "content": message.content}
                        for message in messages
                    ],
                    "stream": True,
                    "keep_alive": self.keep_alive,
                    "options": {
                        "num_ctx": self.num_ctx,
                        "num_predict": self.num_predict,
                    },
                },
                timeout=timeout,
                follow_redirects=False,
            ) as response:
                if cancellation is not None:
                    cancellation.attach_response(response)
                try:
                    response.raise_for_status()
                    for line in response.iter_lines():
                        if cancellation is not None:
                            cancellation.raise_if_cancelled()
                        if not line:
                            continue
                        chunk = json.loads(line)
                        if not isinstance(chunk, dict):
                            raise ValueError("Ollama stream chunk must be an object")
                        if isinstance(chunk.get("error"), str):
                            raise ValueError("Ollama returned a stream error")
                        message = chunk.get("message", {})
                        if not isinstance(message, dict):
                            raise ValueError("Ollama stream message must be an object")
                        token = message.get("content", "")
                        if not isinstance(token, str):
                            raise ValueError("Ollama stream content must be a string")
                        if token:
                            received_content = True
                            yield token
                        if chunk.get("done") is True:
                            break
                finally:
                    if cancellation is not None:
                        cancellation.detach_response(response)
            if cancellation is not None:
                cancellation.raise_if_cancelled()
            if not received_content:
                raise ValueError("Ollama response content must be non-empty")
        except StreamCancelled:
            raise
        except httpx.TimeoutException:
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise ProviderError(self.provider, "timeout") from None
        except httpx.HTTPStatusError:
            status = response.status_code if response is not None else None
            if status == 429:
                category = "rate_limited"
            elif status is not None and 500 <= status <= 599:
                category = "provider_server_error"
            else:
                category = "request_error"
            raise ProviderError(self.provider, category, status) from None
        except httpx.RequestError:
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise ProviderError(self.provider, "network_error") from None
        except (IndexError, KeyError, TypeError, ValueError):
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise ProviderError(self.provider, "invalid_response") from None
        except Exception:
            if cancellation is not None and cancellation.is_cancelled:
                raise StreamCancelled("Streaming response was cancelled by the client") from None
            raise
    def chat(self, messages: list[ChatMessage], model: str) -> LLMResponse:
        timeout = httpx.Timeout(
            connect=self.connect_timeout_seconds,
            read=self.timeout_seconds,
            write=30,
            pool=10,
        )
        content_parts: list[str] = []
        response = None
        try:
            # Consume Ollama NDJSON as it arrives; read timeout is per idle interval.
            with httpx.stream(
                "POST",
                f"{self.base_url}/api/chat",
                json={
                    "model": model,
                    "messages": [
                        {"role": message.role, "content": message.content}
                        for message in messages
                    ],
                    "stream": True,
                    "keep_alive": self.keep_alive,
                    "options": {
                        "num_ctx": self.num_ctx,
                        "num_predict": self.num_predict,
                    },
                },
                timeout=timeout,
                follow_redirects=False,
            ) as response:
                response.raise_for_status()
                for line in response.iter_lines():
                    if not line:
                        continue
                    chunk = json.loads(line)
                    if not isinstance(chunk, dict):
                        raise ValueError("Ollama stream chunk must be an object")
                    if isinstance(chunk.get("error"), str):
                        raise ValueError("Ollama returned a stream error")
                    message = chunk.get("message", {})
                    if not isinstance(message, dict):
                        raise ValueError("Ollama stream message must be an object")
                    token = message.get("content", "")
                    if not isinstance(token, str):
                        raise ValueError("Ollama stream content must be a string")
                    content_parts.append(token)
                    if chunk.get("done") is True:
                        break
            content = "".join(content_parts)
            if not content.strip():
                raise ValueError("Ollama response content must be a non-empty string")
        except httpx.TimeoutException:
            raise ProviderError(self.provider, "timeout") from None
        except httpx.HTTPStatusError:
            status = response.status_code if response is not None else None
            if status == 429:
                category = "rate_limited"
            elif status is not None and 500 <= status <= 599:
                category = "provider_server_error"
            else:
                category = "request_error"
            raise ProviderError(self.provider, category, status) from None
        except httpx.RequestError:
            raise ProviderError(self.provider, "network_error") from None
        except (IndexError, KeyError, TypeError, ValueError):
            raise ProviderError(self.provider, "invalid_response") from None

        return LLMResponse(provider=self.provider, model=model, content=content)

def build_provider(
    provider: str,
    *,
    timeout_seconds: int | None = None,
) -> LLMProvider:
    """Build a provider adapter with an optional per-run request timeout."""
    cloud_timeout = 60 if timeout_seconds is None else timeout_seconds
    if provider == "ollama":
        return OllamaProvider(
            settings.ollama_base_url,
            timeout_seconds=settings.ollama_timeout_seconds,
            connect_timeout_seconds=settings.ollama_connect_timeout_seconds,
            num_ctx=settings.ollama_num_ctx,
            num_predict=settings.ollama_num_predict,
            keep_alive=settings.ollama_keep_alive,
        )

    if provider == "gemini":
        if not settings.gemini_api_key:
            raise ValueError("Gemini API key is not configured")
        return OpenAICompatibleProvider(
            "gemini",
            settings.gemini_api_key,
            settings.gemini_base_url
            or "https://generativelanguage.googleapis.com/v1beta/openai",
            timeout_seconds=cloud_timeout,
        )

    if provider == "deepseek":
        if not settings.deepseek_api_key:
            raise ValueError("DeepSeek API key is not configured")
        return OpenAICompatibleProvider(
            "deepseek",
            settings.deepseek_api_key,
            settings.deepseek_base_url or "https://api.deepseek.com",
            timeout_seconds=cloud_timeout,
        )

    if provider == "openai":
        if not settings.openai_api_key:
            raise ValueError("OpenAI API key is not configured")
        return OpenAICompatibleProvider(
            "openai",
            settings.openai_api_key,
            settings.openai_base_url or "https://api.openai.com/v1",
            timeout_seconds=cloud_timeout,
        )

    dynamic = get_dynamic_provider_config(provider)
    if dynamic is not None:
        # Resolve and validate once; all requests use the selected IP while
        # retaining the configured host for HTTP virtual hosting and TLS SNI.
        endpoint = pin_custom_base_url(dynamic["base_url"])
        return OpenAICompatibleProvider(
            provider,
            dynamic["api_key"],
            endpoint.base_url,
            host_header=endpoint.host_header,
            sni_hostname=endpoint.sni_hostname,
            timeout_seconds=cloud_timeout,
        )

    raise ValueError(f"Provider is not supported yet: {provider}")
