#!/usr/bin/env python3
"""Receive named Wake-on-LAN requests from a local Tailscale Serve proxy."""

import argparse
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, HTTPServer
import ipaddress
import json
from pathlib import Path
import re
import socket
import time


TARGET = re.compile(r"[a-z0-9][a-z0-9-]{0,47}")
MAC = re.compile(r"(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}")
PRIVATE_LANS = tuple(map(ipaddress.IPv4Network, (
    "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16",
)))


@dataclass(frozen=True)
class WakeConfig:
    users: frozenset[str]
    source: str
    broadcast: str
    packets: dict[str, bytes]


def parse_config(data):
    if not isinstance(data, dict) or set(data) != {"allowed_users", "source", "targets"}:
        raise ValueError("Expected allowed_users, source and targets.")
    users = data["allowed_users"]
    if not isinstance(users, list) or not users or not all(
        isinstance(user, str) and "@" in user and user == user.strip()
        for user in users
    ):
        raise ValueError("Set allowed_users to your Tailnet login email addresses.")
    source = ipaddress.IPv4Interface(data["source"])
    scope = source.network
    if (not any(scope.subnet_of(lan) for lan in PRIVATE_LANS)
            or scope.prefixlen > 30
            or source.ip in (scope.network_address, scope.broadcast_address)):
        raise ValueError("Set source to the relay LAN interface address and prefix.")
    targets = data["targets"]
    if not isinstance(targets, dict) or not 1 <= len(targets) <= 64:
        raise ValueError("Define between 1 and 64 wake targets.")
    packets = {}
    for name, value in targets.items():
        if not TARGET.fullmatch(name) or not isinstance(value, str) or not MAC.fullmatch(value):
            raise ValueError("Invalid target name or MAC address.")
        address = bytes.fromhex(value.replace(":", ""))
        if not any(address) or address[0] & 1:
            raise ValueError("A target must have a unicast MAC address.")
        packets[name] = b"\xff" * 6 + address * 16
    return WakeConfig(frozenset(users), str(source.ip), str(scope.broadcast_address), packets)


def send_packet(source, broadcast, packet):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        udp.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        udp.bind((source, 0))
        udp.sendto(packet, (broadcast, 9))


class WakeRelay:
    def __init__(self, config, send=send_packet):
        self.config = config
        self.send = send
        self.last_request = {}

    def wake(self, name):
        packet = self.config.packets.get(name)
        if packet is None:
            return 404, "unknown-target"
        now = time.monotonic()
        if name in self.last_request and now - self.last_request[name] < 10:
            return 429, "wait-before-retrying"
        self.last_request[name] = now
        try:
            self.send(self.config.source, self.config.broadcast, packet)
        except OSError:
            return 503, "cannot-send-on-lan"
        return 202, "packet-sent"


class WakeHandler(BaseHTTPRequestHandler):
    @classmethod
    def server(cls, address, relay):
        httpd = HTTPServer(address, cls)
        httpd.relay = relay
        return httpd

    def setup(self):
        self.request.settimeout(4)
        super().setup()

    def reply(self, code, state):
        response = json.dumps({"state": state}).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(response)))
        self.end_headers()
        self.wfile.write(response)

    def do_GET(self):
        self.reply(405, "post-required")

    def do_POST(self):
        # The loopback-only listener trusts identity headers added by Tailscale Serve.
        users = self.headers.get_all("Tailscale-User-Login", [])
        if (len(users) != 1 or users[0] not in self.server.relay.config.users
                or self.headers.get_all("X-MatchDesk-Wake") != ["1"]):
            self.reply(403, "forbidden")
            return
        if self.headers.get_all("Content-Length", []) not in ([], ["0"]) or "Transfer-Encoding" in self.headers:
            self.reply(400, "empty-body-required")
            return
        name = self.path.removeprefix("/wake/")
        if name == self.path or not TARGET.fullmatch(name):
            self.reply(404, "unknown-target")
            return
        self.reply(*self.server.relay.wake(name))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    args = parser.parse_args()
    try:
        config = parse_config(json.loads(args.config.read_text(encoding="utf-8")))
    except (OSError, TypeError, ValueError) as error:
        parser.error(str(error))
    with WakeHandler.server(("127.0.0.1", 47800), WakeRelay(config)) as server:
        server.serve_forever()


if __name__ == "__main__":
    main()
