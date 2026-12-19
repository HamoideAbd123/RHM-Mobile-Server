import socket
import threading
import unittest
from unittest.mock import MagicMock, patch

from rhm.core.providers import (
    ChatMessage,
    OpenAICompatibleProvider,
    StreamCancelled,
    StreamCancellation,
)


def _response_with_socket():
    stream_socket = MagicMock()
    network_stream = MagicMock()
    network_stream.get_extra_info.return_value = stream_socket
    response = MagicMock()
    response.extensions = {"network_stream": network_stream}
    return response, stream_socket


class ProviderStreamCancellationTests(unittest.TestCase):
    def test_new_signal_does_not_cancel_provider_stream(self):
        cancellation = StreamCancellation()

        self.assertFalse(cancellation.is_cancelled)
        cancellation.raise_if_cancelled()

    def test_cancel_interrupts_and_closes_attached_provider_response(self):
        cancellation = StreamCancellation()
        response, stream_socket = _response_with_socket()
        cancellation.attach_response(response)

        cancellation.cancel()

        self.assertTrue(cancellation.is_cancelled)
        stream_socket.shutdown.assert_called_once_with(socket.SHUT_RDWR)
        response.close.assert_called_once_with()
        with self.assertRaises(StreamCancelled):
            cancellation.raise_if_cancelled()

    def test_detached_response_is_not_closed_by_later_cancellation(self):
        cancellation = StreamCancellation()
        response, stream_socket = _response_with_socket()
        cancellation.attach_response(response)
        cancellation.detach_response(response)

        cancellation.cancel()

        self.assertTrue(cancellation.is_cancelled)
        stream_socket.shutdown.assert_not_called()
        response.close.assert_not_called()


    def test_cancel_interrupts_a_blocked_provider_socket_read(self):
        read_started = threading.Event()
        allow_read_to_finish = threading.Event()

        class InterruptibleSocket:
            def __init__(self):
                self.shutdown_calls = []

            def shutdown(self, how):
                self.shutdown_calls.append(how)
                allow_read_to_finish.set()

        class NetworkStream:
            def __init__(self, stream_socket):
                self.stream_socket = stream_socket

            def get_extra_info(self, name):
                return self.stream_socket if name == "socket" else None

        class BlockingResponse:
            def __init__(self, stream_socket):
                self.extensions = {
                    "network_stream": NetworkStream(stream_socket),
                }
                self.closed = False
                self.context_exited = False

            def raise_for_status(self):
                return None

            def iter_lines(self):
                read_started.set()
                if not allow_read_to_finish.wait(timeout=3):
                    raise AssertionError("Provider read was not interrupted")
                yield 'data: {"choices":[{"delta":{"content":"late"}}]}'

            def close(self):
                self.closed = True
                allow_read_to_finish.set()

            def __enter__(self):
                return self

            def __exit__(self, exc_type, exc, traceback):
                self.context_exited = True
                self.close()
                return False

        class StreamContext:
            def __init__(self, response):
                self.response = response

            def __enter__(self):
                return self.response

            def __exit__(self, exc_type, exc, traceback):
                return self.response.__exit__(exc_type, exc, traceback)

        class FakeClient:
            def __init__(self, response, **kwargs):
                self.response = response

            def __enter__(self):
                return self

            def __exit__(self, exc_type, exc, traceback):
                return False

            def stream(self, *args, **kwargs):
                return StreamContext(self.response)

        stream_socket = InterruptibleSocket()
        response = BlockingResponse(stream_socket)
        cancellation = StreamCancellation()
        provider = OpenAICompatibleProvider(
            "gemini",
            "test-provider-secret-value",
            "https://provider.example/v1",
        )
        outcome = {}

        def consume():
            try:
                outcome["chunks"] = list(
                    provider.stream_chat(
                        [ChatMessage(role="user", content="hello")],
                        "chat-model",
                        cancellation=cancellation,
                    )
                )
            except BaseException as error:
                outcome["error"] = error

        worker = threading.Thread(target=consume, daemon=True)
        with patch(
            "rhm.core.providers.httpx.Client",
            side_effect=lambda **kwargs: FakeClient(response, **kwargs),
        ):
            worker.start()
            self.assertTrue(read_started.wait(timeout=2))
            cancellation.cancel()
            worker.join(timeout=2)

        self.assertFalse(worker.is_alive(), "provider socket reader did not stop after cancellation")
        self.assertIsInstance(outcome.get("error"), StreamCancelled)
        self.assertEqual(stream_socket.shutdown_calls, [socket.SHUT_RDWR])
        self.assertTrue(response.closed)
        self.assertTrue(response.context_exited)

    def test_response_attached_after_cancel_is_closed_immediately(self):
        cancellation = StreamCancellation()
        response, stream_socket = _response_with_socket()
        cancellation.cancel()

        with self.assertRaises(StreamCancelled):
            cancellation.attach_response(response)

        stream_socket.shutdown.assert_called_once_with(socket.SHUT_RDWR)
        response.close.assert_called_once_with()


if __name__ == "__main__":
    unittest.main()
