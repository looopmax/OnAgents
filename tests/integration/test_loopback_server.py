"""The account and model fixtures must start with no DNS service."""
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit

from account_fixture import AccountFixture
from inference_fixture import InferenceFixture


class LoopbackTests(unittest.TestCase):
    def test_services_bind_to_numeric_loopback_without_reverse_dns(self):
        with patch("socket.getfqdn", side_effect=AssertionError("unexpected DNS lookup")):
            with AccountFixture() as account, InferenceFixture() as model:
                urls = [urlsplit(server.url) for server in (account, model)]
                self.assertTrue(all(url.hostname == "127.0.0.1" for url in urls))
                self.assertTrue(all(url.port for url in urls))
                self.assertNotEqual(urls[0].port, urls[1].port)
