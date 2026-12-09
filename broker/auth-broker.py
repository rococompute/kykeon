#!/usr/bin/env python3
"""auth-broker: lend the host's model credentials to agents in unikernels.

What this does
  Agents inside kykeon unikernels never hold a real API key or login.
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
  /grok/...       -> https://cli-chat-proxy.grok.com/... using the host's
                     Grok Build login (~/.grok/auth.json, from `grok login`)
  /meta/...       -> https://api.meta.ai/...         (Muse: $META_API_KEY, or the
                     broker's own Meta login, scripts/broker-login.py meta)

Secrets may also sit in files under --secrets DIR (default build/secrets,
mode 700), read per request; the environment wins:
  anthropic-oauth.token  (`claude setup-token`; scripts/broker-login.sh claude)
  anthropic-api.key, openai-api.key, xai-api.key, meta-api.key
  meta-oauth.json        (scripts/broker-login.py meta; refreshed here)

Usage
  auth-broker.py --listen 0.0.0.0:18790 --tokens FILE [--subnet 192.168.105.0/24]
  FILE holds one capability token per line; the launcher appends a fresh one
  per run (scripts/agent.sh).  "TOKEN ROUTE" binds the token to that one
  route: a request naming another route is refused (403), and a path that
  starts with no known route goes to ROUTE unchanged (Muse keeps only the
  host of its base URL).  A token bound to "none" reaches no route.  A bare
  "TOKEN" line (older launchers) may use every route.  Requests from outside
  --subnet are refused.

No web access through the provider
  Providers can fetch from the internet on the model's behalf: hosted web
  search/fetch tools, remote MCP servers, live search.  That would reach the
  internet around the unikernel's allow-list, so the broker removes them
  from every JSON request body before it goes upstream: tools whose type is
  web_search*, web_fetch*, x_search*, mcp, url_context or google_search*,
  tools named like web_search/web_fetch, and the top-level keys mcp_servers,
  search_parameters and web_search_options.  A request that forces one of
  them (tool_choice) is refused (403).  Compressed bodies (gzip, deflate,
  zstd) are decompressed to be checked; any other encoding is refused (415).

Never logs secrets or tokens; logs method, route, status and byte counts.
"""
import argparse
import datetime
import http.client
import http.server
import ipaddress
import json
import os
import re
import shutil
import socketserver
import ssl
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request
import zlib

UPSTREAMS = {
    "anthropic": ("api.anthropic.com", ""),
    "deepseek": ("api.deepseek.com", "/anthropic"),
    "openai": ("api.openai.com", ""),
    "chatgpt": ("chatgpt.com", "/backend-api"),
    "xai": ("api.x.ai", ""),
    "grok": ("cli-chat-proxy.grok.com", ""),
    "meta": ("api.meta.ai", ""),
}
ROUTE_NAMES = ", ".join("/" + r for r in UPSTREAMS)
# Meta's public device-code client (as in https://api.meta.ai/muse-launcher.sh)
META_AUTH = "https://auth.meta.com"
META_CLIENT = "1031625952748946"

# hosted tools that reach the internet from the provider's side (by type), and
# client tools that look like web access (by name)
WEB_TYPE = re.compile(r"^(web_search|web_fetch|x_search|mcp$|url_context|google_search)", re.I)
WEB_NAME = re.compile(r"^(web_?search|web_?fetch|x_?search|fetch_?url|browse|browser)$", re.I)
WEB_KEYS = ("mcp_servers", "search_parameters", "web_search_options")


def web_tool(tool):
    """the label of a tool definition that gives web access, or None"""
    if not isinstance(tool, dict):
        return None
    kind = tool.get("type")
    if isinstance(kind, str) and WEB_TYPE.match(kind):
        return kind
    fn = tool.get("function") if isinstance(tool.get("function"), dict) else {}
    name = tool.get("name") or fn.get("name")
    if isinstance(name, str) and WEB_NAME.match(name):
        return name
    return None


def scrub(body):
    """(body, removed labels, refusal) with web access removed from a JSON
    request body; refusal is a message when the request can't go on"""
    try:
        req = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        return body, [], None
    if not isinstance(req, dict):
        return body, [], None
    removed = []
    tools = req.get("tools")
    if isinstance(tools, list):
        keep = []
        for t in tools:
            label = web_tool(t)
            (removed if label else keep).append(label or t)
        if removed:
            if keep:
                req["tools"] = keep
            else:
                del req["tools"]
    for k in WEB_KEYS:
        if k in req:
            removed.append(k)
            del req[k]
    if not removed:
        return body, [], None
    choice = req.get("tool_choice")
    if isinstance(choice, dict):
        forced = web_tool(choice) or web_tool(choice.get("function"))
        if forced or (choice.get("name") in removed):
            return None, removed, f"web access is disabled here; the request forces {forced or choice.get('name')}"
        if "tools" not in req:
            del req["tool_choice"]
    elif choice in ("required", "any") and "tools" not in req:
        del req["tool_choice"]
    return json.dumps(req, separators=(",", ":")).encode(), removed, None


def decode(body, encoding):
    """the uncompressed body, or None for an encoding the broker can't read"""
    encoding = (encoding or "identity").strip().lower()
    if encoding == "identity":
        return body
    try:
        if encoding in ("gzip", "x-gzip"):
            return zlib.decompress(body, 16 + zlib.MAX_WBITS)
        if encoding == "deflate":
            return zlib.decompress(body)
        if encoding == "zstd":
            from compression import zstd  # Python 3.14+
            return zstd.decompress(body)
    except Exception:
        return None
    return None


def plan(path, bound):
    """(route, rest, None) for where a request goes, or (None, code, message)
    when its token may not go there; bound is the token's route or None"""
    parts = path.split("/", 2)
    route = parts[1] if len(parts) > 1 else ""
    if bound is not None and bound not in UPSTREAMS:
        return None, 403, f"this run's token reaches no model route (bound to {bound})"
    if route in UPSTREAMS:
        if bound is not None and route != bound:
            return None, 403, f"this run's token is for /{bound} only, not /{route}"
        return route, "/" + (parts[2] if len(parts) > 2 else ""), None
    if bound is not None:
        return bound, path, None
    return None, 404, "unknown route; use " + ROUTE_NAMES


HOP = {"connection", "keep-alive", "proxy-authorization", "te", "trailers",
       "transfer-encoding", "upgrade", "host", "content-length",
       "accept-encoding"}


class Creds:
    """Resolve the host's credential for an upstream at request time."""

    secrets_dir = None

    @classmethod
    def secret(cls, env, fname):
        """$env, else the first line of secrets_dir/fname"""
        if os.environ.get(env):
            return os.environ[env].strip()
        if cls.secrets_dir:
            try:
                with open(os.path.join(cls.secrets_dir, fname)) as f:
                    return f.readline().strip() or None
            except OSError:
                pass
        return None

    grok_lock = threading.Lock()

    @staticmethod
    def grok_entry():
        path = os.path.expanduser(os.environ.get("GROK_HOME", "~/.grok")) + "/auth.json"
        try:
            with open(path) as f:
                a = json.load(f)
        except (OSError, ValueError):
            return None
        return next((v for v in a.values() if isinstance(v, dict) and v.get("key")), None)

    @staticmethod
    def expired(stamp, slack=120):
        try:
            t = datetime.datetime.fromisoformat(stamp.replace("Z", "+00:00"))
        except (AttributeError, ValueError):
            return False
        return t.timestamp() < time.time() + slack

    @classmethod
    def grok_auth(cls):
        """the session key of the host's Grok Build login (`grok login`).
        The host's grok refreshes it; when it has lapsed, run `grok models`
        on the host, which refreshes the login in place."""
        e = cls.grok_entry()
        if e and cls.expired(e.get("expires_at")):
            with cls.grok_lock:
                e = cls.grok_entry()
                if e and cls.expired(e.get("expires_at")):
                    grok = shutil.which("grok") or os.path.expanduser("~/.grok/bin/grok")
                    try:
                        subprocess.run([grok, "models"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                       stderr=subprocess.DEVNULL, timeout=60)
                    except (OSError, subprocess.SubprocessError):
                        pass
                    e = cls.grok_entry()
                    sys.stderr.write("broker: refreshed the host's grok login\n")
        return e["key"] if e else None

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
            key = cls.secret("ANTHROPIC_API_KEY", "anthropic-api.key")
            if key:
                return {"x-api-key": key}
            tok = (cls.secret("ANTHROPIC_AUTH_TOKEN", "anthropic-oauth.token")
                   or cls.secret("CLAUDE_CODE_OAUTH_TOKEN", "anthropic-oauth.token"))
            if tok:
                return {"authorization": "Bearer " + tok,
                        "anthropic-beta": "oauth-2025-04-20"}
        elif route == "deepseek":
            key = cls.secret("DEEPSEEK_API_KEY", "deepseek-api.key")
            if key:
                return {"authorization": "Bearer " + key}
        elif route == "openai" and cls.secret("OPENAI_API_KEY", "openai-api.key"):
            return {"authorization": "Bearer " + cls.secret("OPENAI_API_KEY", "openai-api.key")}
        elif route == "chatgpt":
            a = cls.codex_auth()
            if a:
                h = {"authorization": "Bearer " + a[0]}
                if a[1]:
                    h["chatgpt-account-id"] = a[1]
                return h
        elif route == "xai" and cls.secret("XAI_API_KEY", "xai-api.key"):
            return {"authorization": "Bearer " + cls.secret("XAI_API_KEY", "xai-api.key")}
        elif route == "grok":
            key = cls.grok_auth()
            if key:
                return {"authorization": "Bearer " + key}
        elif route == "meta":
            key = cls.secret("META_API_KEY", "meta-api.key") or cls.meta_oauth()
            if key:
                return {"authorization": "Bearer " + key}
        return None

    meta_lock = threading.Lock()

    @classmethod
    def meta_oauth(cls):
        """the access token of the broker's own Meta login, refreshed with
        its refresh token when it is about to lapse"""
        if not cls.secrets_dir:
            return None
        path = os.path.join(cls.secrets_dir, "meta-oauth.json")
        with cls.meta_lock:
            try:
                with open(path) as f:
                    rec = json.load(f)
            except (OSError, ValueError):
                return None
            if rec.get("expires_at", 0) > time.time() + 120 or not rec.get("refresh_token"):
                return rec.get("access_token")
            body = urllib.parse.urlencode({"grant_type": "refresh_token", "refresh_token": rec["refresh_token"],
                                           "client_id": META_CLIENT}).encode()
            req = urllib.request.Request(META_AUTH + "/oidc/device/token/", data=body,
                                         headers={"Accept": "application/json", "User-Agent": "kykeon-broker/0.1"})
            try:
                with urllib.request.urlopen(req, timeout=30) as r:
                    t = json.load(r)
            except (OSError, ValueError):
                sys.stderr.write("broker: refreshing the Meta login failed; run scripts/broker-login.py meta\n")
                return rec.get("access_token")
            rec.update(access_token=t["access_token"], refresh_token=t.get("refresh_token") or rec["refresh_token"],
                       expires_at=int(time.time()) + int(t.get("expires_in") or 3600))
            fd = os.open(path + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w") as f:
                json.dump(rec, f)
            os.replace(path + ".tmp", path)
            sys.stderr.write("broker: refreshed the Meta login\n")
            return rec["access_token"]


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "kykeon-broker/0.1"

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

    def token(self):
        """(True, default route or None) for a known capability token"""
        presented = []
        auth = self.headers.get("authorization", "")
        if auth.lower().startswith("bearer "):
            presented.append(auth[7:].strip())
        for h in ("x-api-key", "api-key"):
            if self.headers.get(h):
                presented.append(self.headers[h].strip())
        return self.server.lookup_token(presented)

    def handle_any(self):
        peer = ipaddress.ip_address(self.client_address[0])
        if self.server.subnet and peer not in self.server.subnet:
            return self.deny(403, "client outside the agents' subnet")
        ok, bound = self.token()
        if not ok:
            return self.deny(401, "missing or unknown capability token")
        route, rest, why = plan(self.path, bound)
        if route is None:
            return self.deny(rest, why)
        creds = Creds.headers(route)
        if creds is None:
            return self.deny(503, f"the host has no credential for {route}; see broker/README.md")
        host, base = UPSTREAMS[route]
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else None
        drop = ("authorization", "x-api-key", "api-key")
        if body:
            plain = decode(body, self.headers.get("content-encoding"))
            if plain is None:
                return self.deny(415, "the broker can't read this content-encoding; send gzip, deflate, zstd or none")
            body, removed, why = scrub(plain)
            if why:
                return self.deny(403, why)
            if removed:
                sys.stderr.write(f"broker: removed web access ({', '.join(removed)}) from /{route}{rest.split('?')[0]}\n")
            drop += ("content-encoding",)
        headers = {k: v for k, v in self.headers.items()
                   if k.lower() not in HOP and k.lower() not in drop}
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

    def lookup_token(self, presented):
        if not presented:
            return False, None
        try:
            with open(self.tokens_file) as f:
                records = f.read()
        except OSError:
            return False, None

        for token in presented:
            if not token or any(c.isspace() for c in token):
                continue
            # New entries are appended. The last entry for a capability wins.
            end = len(records)
            while (pos := records.rfind(token, 0, end)) >= 0:
                start = records.rfind("\n", 0, pos) + 1
                stop = records.find("\n", pos, end)
                fields = records[start:stop if stop >= 0 else end].split(None, 2)
                if fields and fields[0] == token:
                    return True, fields[1] if len(fields) > 1 else None
                end = start
        return False, None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--listen", default="0.0.0.0:18790")
    ap.add_argument("--tokens", required=True)
    ap.add_argument("--subnet", default="192.168.0.0/16",
                    help="only accept clients from here (the vmnet network)")
    ap.add_argument("--secrets", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "secrets"),
                    help="directory of credential files (see above)")
    a = ap.parse_args()
    Creds.secrets_dir = a.secrets
    host, port = a.listen.rsplit(":", 1)
    srv = Server((host, int(port)), a.tokens, ipaddress.ip_network(a.subnet) if a.subnet else None)
    sys.stderr.write(f"broker: listening on {a.listen} for {a.subnet}\n")
    srv.serve_forever()


if __name__ == "__main__":
    main()
