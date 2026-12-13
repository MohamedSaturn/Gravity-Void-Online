#!/usr/bin/env python3
"""Small public directory for Gravity Void Online listen servers."""

from __future__ import annotations

import json
import os
import re
import secrets
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

SERVER_TTL = 18
SERVERS: dict[str, dict] = {}
LOOKUP_ATTEMPTS: dict[str, list[float]] = {}
LOCK = threading.Lock()


def prune(now: float) -> None:
    for code in list(SERVERS):
        if now - SERVERS[code]["seen"] > SERVER_TTL:
            del SERVERS[code]


class Handler(BaseHTTPRequestHandler):
    server_version = "GravityVoidDirectory/1.0"

    def log_message(self, _format: str, *_args: object) -> None:
        return

    def send_json(self, status: int, payload: dict | list) -> None:
        data = json.dumps(payload, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def read_json(self) -> dict:
        length = min(int(self.headers.get("Content-Length", "0")), 8192)
        value = json.loads(self.rfile.read(length) or b"{}")
        return value if isinstance(value, dict) else {}

    def public_ip(self) -> str:
        # Set X-Forwarded-For only at a trusted HTTPS reverse proxy.
        forwarded = self.headers.get("X-Forwarded-For", "").split(",", 1)[0].strip()
        return forwarded or self.client_address[0]

    def do_GET(self) -> None:
        path = urlparse(self.path).path
        if path == "/health":
            self.send_json(200, {"ok": True})
            return
        if path != "/api/servers":
            self.send_json(404, {"error": "not found"})
            return
        now = time.time()
        with LOCK:
            prune(now)
            public = [
                {key: entry[key] for key in ("name", "ip", "port", "players", "max", "in_match")}
                for entry in SERVERS.values()
            ]
        self.send_json(200, {"servers": public})

    def do_POST(self) -> None:
        path = urlparse(self.path).path
        try:
            body = self.read_json()
        except (ValueError, json.JSONDecodeError):
            self.send_json(400, {"error": "invalid JSON"})
            return

        if path == "/api/servers/heartbeat":
            code = str(body.get("code", ""))
            token = str(body.get("token", ""))
            name = str(body.get("name", "Server"))[:48]
            port = int(body.get("port", 0))
            if not re.fullmatch(r"\d{5}", code) or not 1 <= port <= 65535:
                self.send_json(400, {"error": "invalid server code or port"})
                return
            now = time.time()
            with LOCK:
                prune(now)
                existing = SERVERS.get(code)
                if existing is not None and (not token or not secrets.compare_digest(token, existing["token"])):
                    self.send_json(409, {"error": "code already in use"})
                    return
                if existing is None:
                    token = secrets.token_urlsafe(32)
                entry = {
                    "code": code,
                    "token": token,
                    "name": name,
                    "ip": self.public_ip(),
                    "port": port,
                    "players": max(1, min(int(body.get("players", 1)), 8)),
                    "max": max(2, min(int(body.get("max", 8)), 8)),
                    "in_match": bool(body.get("in_match", False)),
                    "seen": now,
                }
                SERVERS[code] = entry
            self.send_json(200, {"ok": True, "token": token})
            return

        if path == "/api/servers/lookup":
            code = str(body.get("code", ""))
            now = time.time()
            with LOCK:
                attempts = [stamp for stamp in LOOKUP_ATTEMPTS.get(self.public_ip(), []) if now - stamp < 60]
                if len(attempts) >= 12:
                    LOOKUP_ATTEMPTS[self.public_ip()] = attempts
                    self.send_json(429, {"error": "too many code lookups; try again later"})
                    return
                attempts.append(now)
                LOOKUP_ATTEMPTS[self.public_ip()] = attempts
                prune(now)
                entry = SERVERS.get(code)
                result = None if entry is None else {
                    key: entry[key] for key in ("name", "ip", "port", "players", "max", "in_match")
                }
            if result is None:
                self.send_json(404, {"error": "server not found"})
            else:
                self.send_json(200, {"server": result})
            return

        self.send_json(404, {"error": "not found"})

    def do_DELETE(self) -> None:
        prefix = "/api/servers/"
        path = urlparse(self.path).path
        if not path.startswith(prefix):
            self.send_json(404, {"error": "not found"})
            return
        code = unquote(path[len(prefix):])
        token = self.headers.get("Authorization", "").removeprefix("Bearer ")
        with LOCK:
            entry = SERVERS.get(code)
            if entry is not None and secrets.compare_digest(token, entry["token"]):
                del SERVERS[code]
        self.send_json(200, {"ok": True})


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
