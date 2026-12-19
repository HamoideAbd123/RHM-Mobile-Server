import socket
import unittest
from unittest.mock import MagicMock

from rhm.core.providers import StreamCancelled, StreamCancellation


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
