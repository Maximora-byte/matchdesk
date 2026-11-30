import http.client
from contextlib import closing
import json
import threading
import unittest

from wake_relay import WakeHandler, WakeRelay, parse_config


class WakeTests(unittest.TestCase):
    def setUp(self):
        config = parse_config({
            "allowed_users": ["owner@example.com"],
            "source": "192.168.42.2/24",
            "targets": {"game-pc": "02:11:22:33:44:55"},
        })
        self.packets = []
        relay = WakeRelay(config, lambda *args: self.packets.append(args))
        self.server = WakeHandler.server(("127.0.0.1", 0), relay)
        self.thread = threading.Thread(target=self.server.serve_forever)
        self.thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.thread.join)
        self.addCleanup(self.server.shutdown)

    def call(self, path="/wake/game-pc", method="POST", user="owner@example.com",
             marker="1", body=None):
        with closing(http.client.HTTPConnection(*self.server.server_address, timeout=2)) as conn:
            headers = {"X-MatchDesk-Wake": marker}
            if user is not None:
                headers["Tailscale-User-Login"] = user
            conn.request(method, path, body=body, headers=headers)
            response = conn.getresponse()
            return response.status, json.loads(response.read())

    def test_only_authorized_named_post_sends_packet(self):
        for options, status in [
            ({"user": None}, 403),
            ({"user": "other@example.com"}, 403),
            ({"marker": ""}, 403),
            ({"path": "/wake/not-known"}, 404),
            ({"path": "/wake/game-pc?extra=1"}, 404),
            ({"method": "GET"}, 405),
            ({"body": b"arbitrary-data"}, 400),
        ]:
            with self.subTest(options=options):
                self.assertEqual(self.call(**options)[0], status)
        self.assertEqual(self.packets, [])
        self.assertEqual(self.call(), (202, {"state": "packet-sent"}))
        self.assertEqual(self.packets, [
            ("192.168.42.2", "192.168.42.255", b"\xff" * 6 + bytes.fromhex("021122334455") * 16),
        ])
        self.assertEqual(self.call()[0], 429)
        self.assertEqual(len(self.packets), 1)

    def test_public_lan_source_is_rejected(self):
        with self.assertRaises(ValueError):
            parse_config({
                "allowed_users": ["owner@example.com"],
                "source": "8.8.8.8/24",
                "targets": {"game-pc": "02:11:22:33:44:55"},
            })


if __name__ == "__main__":
    unittest.main()
