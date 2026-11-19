#!/usr/bin/env python3
"""auth-broker: lend the host's model credentials to agents in unikernels.

What this does
  Agents inside mirage-agents unikernels never hold a real API key or login.
  Each run gets a random capability token (in its rootfs config files).  The
  agent CLI is pointed at this broker as its API base URL; the broker checks
  the token, removes it, adds the host's real credential, and streams the
  request to the provider.  The unikernel's egress allow-list
  (solo5-vmnet --allow and the unikernel's own --allow) contains only the
  broker, so the token is useless anywhere else and the real secret never
  enters the VM.

Routes (prefix selects the upstream)
  /anthropic/...  -> https://api.anthropic.com/...
                     x-api-key from $ANTHROPIC_API_KEY, or
                     Authorization: Bearer from $ANTHROPIC_AUTH_TOKEN /
                     $CLAUDE_CODE_OAUTH_TOKEN (`claude setup-token`)
  /openai/...     -> https://api.openai.com/...      ($OPENAI_API_KEY)
  /chatgpt/...    -> https://chatgpt.com/backend-api/... using the host's
                     codex login (~/.codex/auth.json: access token + account)
  /xai/...        -> https://api.x.ai/...            ($XAI_API_KEY)

Usage
  auth-broker.py --listen 0.0.0.0:18790 --tokens FILE [--subnet 192.168.105.0/24]
  FILE holds one capability token per line; the launcher appends a fresh one
  per run (scripts/agent.sh).  Requests from outside --subnet are refused.

Never logs secrets or tokens; logs method, route, status and byte counts.
"""
import argparse
import http.client
import http.server
import ipaddress
import json
import os
import socketserver
import ssl
import sys
import threading
import time

UPSTREAMS = {
    "anthropic": ("api.anthropic.com", ""),
    "openai": ("api.openai.com", ""),
    "chatgpt": ("chatgpt.com", "/backend-api"),
    "xai": ("api.x.ai", ""),
}
HOP = {"connection", "keep-alive", "proxy-authorization", "te", "trailers",
       "transfer-encoding", "upgrade", "host", "content-length",
       "accept-encoding"}


class Creds:
    """Resolve the host's credential for an upstream at request time."""

    @staticmethod
    def codex_auth():
        path = os.path.expanduser(os.environ.get("CODEX_HOME", "~/.codex")) + "/auth.json"
        try:
            with open(path) as f:
                a = json.load(f)
        except OSError:
            return None
        t = a.get("tokens") or {}
        if not t.get("access_token"):
            return None
        return t["access_token"], t.get("account_id")

    @classmethod
    def headers(cls, route):
        if route == "anthropic":
            if os.environ.get("ANTHROPIC_API_KEY"):
                return {"x-api-key": os.environ["ANTHROPIC_API_KEY"]}
            tok = os.environ.get("ANTHROPIC_AUTH_TOKEN") or os.environ.get("CLAUDE_CODE_OAUTH_TOKEN")
            if tok:
                return {"authorization": "Bearer " + tok,
                        "anthropic-beta": "oauth-2025-04-20"}
        elif route == "openai" and os.environ.get("OPENAI_API_KEY"):
            return {"authorization": "Bearer " + os.environ["OPENAI_API_KEY"]}
        elif route == "chatgpt":
            a = cls.codex_auth()
            if a:
                h = {"authorization": "Bearer " + a[0]}
                if a[1]:
                    h["chatgpt-account-id"] = a[1]
                return h
        elif route == "xai" and os.environ.get("XAI_API_KEY"):
            return {"authorization": "Bearer " + os.environ["XAI_API_KEY"]}
        return None


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "mirage-agents-broker/0.1"

    def log_message(self, fmt, *args):  # quiet default logging
        pass

    def deny(self, code, msg):
        body = json.dumps({"error": {"type": "broker", "message": msg}}).encode()
        self.send_response(code)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        sys.stderr.write(f"broker: {self.command} {self.path.split('?')[0]} -> {code} ({msg})\n")

    def token_ok(self):
        presented = set()
        auth = self.headers.get("authorization", "")
        if auth.lower().startswith("bearer "):
            presented.add(auth[7:].strip())
        for h in ("x-api-key", "api-key"):
            if self.headers.get(h):
                presented.add(self.headers[h].strip())
        return bool(presented & self.server.load_tokens())

    def handle_any(self):
        peer = ipaddress.ip_address(self.client_address[0])
        if self.server.subnet and peer not in self.server.subnet:
            return self.deny(403, "client outside the agents' subnet")
        parts = self.path.split("/", 2)
        route = parts[1] if len(parts) > 1 else ""
        if route not in UPSTREAMS:
            return self.deny(404, "unknown route; use /anthropic, /openai, /chatgpt or /xai")
        if not self.token_ok():
            return self.deny(401, "missing or unknown capability token")
        creds = Creds.headers(route)
        if creds is None:
            return self.deny(503, f"the host has no credential for {route}; see broker/README.md")
        host, base = UPSTREAMS[route]
        rest = "/" + (parts[2] if len(parts) > 2 else "")
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else None
        headers = {k: v for k, v in self.headers.items()
                   if k.lower() not in HOP and k.lower() not in ("authorization", "x-api-key", "api-key")}
        for k, v in creds.items():
            # merge beta flags with the agent's own instead of replacing them
            old = next((headers.pop(h) for h in list(headers) if h.lower() == k), None)
            headers[k] = f"{old},{v}" if k == "anthropic-beta" and old else v
        t0 = time.time()
        conn = http.client.HTTPSConnection(host, context=ssl.create_default_context(), timeout=600)
        try:
            conn.request(self.command, base + rest, body=body, headers=headers)
            up = conn.getresponse()
        except OSError as e:
            return self.deny(502, f"upstream unreachable: {e.__class__.__name__}")
        self.send_response(up.status, up.reason)
        for k, v in up.getheaders():
            if k.lower() not in HOP:
                self.send_header(k, v)
        self.send_header("transfer-encoding", "chunked")
        self.end_headers()
        sent = 0
        try:
            while True:
                chunk = up.read1(65536) if hasattr(up, "read1") else up.read(65536)
                if not chunk:
                    break
                self.wfile.write(b"%x\r\n%s\r\n" % (len(chunk), chunk))
                self.wfile.flush()
                sent += len(chunk)
            self.wfile.write(b"0\r\n\r\n")
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            conn.close()
        sys.stderr.write(f"broker: {self.command} /{route}{rest.split('?')[0]} -> {up.status} "
                         f"{sent}B {time.time() - t0:.1f}s\n")

    do_GET = do_POST = do_PUT = do_DELETE = do_PATCH = handle_any


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, addr, tokens_file, subnet):
        super().__init__(addr, Handler)
        self.tokens_file = tokens_file
        self.subnet = subnet
        self._lock = threading.Lock()

    def load_tokens(self):
        with self._lock:
            try:
                with open(self.tokens_file) as f:
                    return {l.strip() for l in f if l.strip()}
            except OSError:
                return set()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--listen", default="0.0.0.0:18790")
    ap.add_argument("--tokens", required=True)
    ap.add_argument("--subnet", default="192.168.0.0/16",
                    help="only accept clients from here (the vmnet network)")
    a = ap.parse_args()
    host, port = a.listen.rsplit(":", 1)
    srv = Server((host, int(port)), a.tokens, ipaddress.ip_network(a.subnet) if a.subnet else None)
    sys.stderr.write(f"broker: listening on {a.listen} for {a.subnet}\n")
    srv.serve_forever()


if __name__ == "__main__":
    main()
