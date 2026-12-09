#!/usr/bin/env python3
"""The broker's route binding and web-access scrubbing (no network: these are
the functions the request handler calls before anything goes upstream)."""
import gzip
import importlib.util
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import zlib

spec = importlib.util.spec_from_file_location(
    "auth_broker", Path(__file__).resolve().parents[1] / "broker/auth-broker.py")
broker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(broker)


def body(**fields):
    return json.dumps(fields).encode()


class TestTokenLookup(unittest.TestCase):
    def test_precedence_and_immediate_rotation(self):
        with TemporaryDirectory() as d:
            path = Path(d) / "tokens"
            server = object.__new__(broker.Server)
            server.tokens_file = path
            path.write_bytes(b"key old\r\n\tkey new extra\rkey-long other\nalias key\nlegacy")
            self.assertEqual(server.lookup_token(["missing", "key", "legacy"]), (True, "new"))
            self.assertEqual(server.lookup_token(["legacy", "key"]), (True, None))
            for token in ("", "ke", "other", "new", "alias key", "ey-long"):
                self.assertEqual(server.lookup_token([token]), (False, None))
            path.write_text("key replacement\n")
            self.assertEqual(server.lookup_token(["key"]), (True, "replacement"))
            self.assertEqual(server.lookup_token(["legacy"]), (False, None))
            path.unlink()
            self.assertEqual(server.lookup_token(["key"]), (False, None))


class TestRoutes(unittest.TestCase):
    def test_a_bound_token_reaches_only_its_route(self):
        self.assertEqual(broker.plan("/anthropic/v1/messages", "anthropic"),
                         ("anthropic", "/v1/messages", None))
        route, code, why = broker.plan("/openai/v1/responses", "anthropic")
        self.assertEqual((route, code), (None, 403))
        self.assertIn("/anthropic only", why)

    def test_a_path_without_a_route_goes_to_the_bound_one(self):
        self.assertEqual(broker.plan("/v1/chat", "meta"), ("meta", "/v1/chat", None))

    def test_a_token_bound_to_none_reaches_nothing(self):
        self.assertEqual(broker.plan("/anthropic/v1/messages", "none")[:2], (None, 403))
        self.assertEqual(broker.plan("/v1/messages", "none")[:2], (None, 403))

    def test_an_unbound_token_keeps_every_route(self):
        self.assertEqual(broker.plan("/xai/v1/responses", None)[0], "xai")
        self.assertEqual(broker.plan("/v1/messages", None)[:2], (None, 404))


class TestScrub(unittest.TestCase):
    def scrub(self, **fields):
        out, removed, why = broker.scrub(body(**fields))
        return (json.loads(out) if out else None), removed, why

    def test_anthropic_hosted_web_tools_are_removed(self):
        req, removed, why = self.scrub(model="m", tools=[
            {"name": "Bash", "input_schema": {}},
            {"type": "web_search_20250305", "name": "web_search"},
            {"type": "web_fetch_20250910", "name": "web_fetch"}],
            mcp_servers=[{"url": "https://example.com"}])
        self.assertIsNone(why)
        self.assertEqual(req["tools"], [{"name": "Bash", "input_schema": {}}])
        self.assertNotIn("mcp_servers", req)
        self.assertEqual(removed, ["web_search_20250305", "web_fetch_20250910", "mcp_servers"])

    def test_responses_api_search_and_remote_mcp_are_removed(self):
        req, removed, _ = self.scrub(tools=[
            {"type": "function", "name": "shell"}, {"type": "web_search"},
            {"type": "web_search_preview"}, {"type": "mcp", "server_url": "https://x"},
            {"type": "x_search"}])
        self.assertEqual(req["tools"], [{"type": "function", "name": "shell"}])
        self.assertEqual(len(removed), 4)

    def test_client_tools_named_for_the_web_are_removed(self):
        req, removed, _ = self.scrub(tools=[
            {"type": "function", "function": {"name": "web_fetch"}},
            {"type": "function", "function": {"name": "read_file"}},
            {"name": "WebSearch", "input_schema": {}}])
        self.assertEqual([t.get("function", t).get("name") for t in req["tools"]], ["read_file"])
        self.assertEqual(removed, ["web_fetch", "WebSearch"])

    def test_live_search_parameters_are_removed(self):
        req, removed, _ = self.scrub(messages=[], search_parameters={"mode": "on"},
                                     web_search_options={})
        self.assertEqual(req, {"messages": []})
        self.assertEqual(removed, ["search_parameters", "web_search_options"])

    def test_forcing_a_web_tool_is_refused(self):
        req, _, why = self.scrub(tools=[{"type": "web_search"}], tool_choice={"type": "web_search"})
        self.assertIsNone(req)
        self.assertIn("web access is disabled", why)
        _, _, why = self.scrub(tools=[{"type": "web_search_20250305", "name": "web_search"}],
                               tool_choice={"type": "tool", "name": "web_search"})
        self.assertIn("web_search", why)

    def test_a_choice_left_without_tools_is_dropped(self):
        req, _, why = self.scrub(tools=[{"type": "web_search"}], tool_choice="required")
        self.assertIsNone(why)
        self.assertEqual(req, {})

    def test_a_request_without_web_access_passes_unchanged(self):
        raw = b'{"model": "m",  "tools": [{"name": "Bash"}]}'
        self.assertEqual(broker.scrub(raw), (raw, [], None))
        self.assertEqual(broker.scrub(b"not json"), (b"not json", [], None))

    def test_compressed_bodies_are_read(self):
        raw = body(tools=[{"type": "web_search"}])
        self.assertEqual(broker.decode(gzip.compress(raw), "gzip"), raw)
        self.assertEqual(broker.decode(zlib.compress(raw), "deflate"), raw)
        self.assertEqual(broker.decode(raw, None), raw)
        self.assertIsNone(broker.decode(raw, "br"))
        try:
            from compression import zstd
        except ImportError:
            return
        self.assertEqual(broker.decode(zstd.compress(raw), "zstd"), raw)


if __name__ == "__main__":
    unittest.main()
