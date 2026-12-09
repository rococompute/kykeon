#!/usr/bin/env python3
"""Scripted model server for the benchmark (no credentials, nothing upstream).

Named auth-broker.py because agent.sh looks for a running process of that name
before starting the real broker.  Every reply is fixed; the step is the number
of tool results already in the request, so the server keeps no conversation.
Writes one JSON line per request to --log, timed with CLOCK_MONOTONIC.
"""
import argparse, gzip, http.server, ipaddress, json, time, zlib, uuid

SHELL = ("bash", "shell", "shell_command", "exec_command", "run_terminal_command",
         "run_terminal_cmd", "terminal", "execute_command", "local_shell", "exec", "run_command")
import os
STEPS = []
VIS = os.environ.get('VIS', 'visible')


def now():
    return time.clock_gettime(time.CLOCK_MONOTONIC)


def tool_list(body):
    out = []
    flat = []
    for t in body.get("tools") or []:
        flat += t["tools"] if t.get("type") == "namespace" else [t]
    for t in flat:
        f = t.get("function") if isinstance(t.get("function"), dict) else t
        out.append((f.get("name") or t.get("type"),
                    f.get("input_schema") or f.get("parameters") or {}, t.get("type")))
    return out


def pick(tools):
    names = {n: s for n, s, _ in tools if n}
    for want in SHELL + ("python_repl", "python"):
        for n, s in names.items():
            if n.lower() == want:
                return n, s
    for n, s in names.items():
        if any(w in n.lower() for w in ("bash", "shell", "exec", "terminal")):
            return n, s
    return None, None


def arguments(name, schema, cmd):
    props = schema.get("properties") or {}
    if "python" in name.lower():
        code = "import subprocess; print(subprocess.run(['/bin/sh','-c',%r],capture_output=True,text=True).stdout)" % cmd
        return {("code" if "code" in props else next(iter(props), "code")): code}
    key = next((k for k in ("command", "cmd", "script", "input") if k in props), "command")
    val = ["/bin/sh", "-c", cmd] if (props.get(key) or {}).get("type") == "array" else cmd
    out = {key: val}
    for k in schema.get("required") or []:
        if k not in out:
            q = props.get(k) or {}
            t = q.get("type") or next((o.get("type") for o in q.get("anyOf", []) if o.get("type") != "null"), None)
            if isinstance(t, list):
                t = next((x for x in t if x != "null"), None)
            if k == "timeout":
                out[k] = 60 if t in ("number", "integer") else None
                continue
            enum = (props.get(k) or {}).get("enum")
            out[k] = enum[0] if enum else {"number": 30000, "integer": 30000, "boolean": False,
                                           "array": [], "object": {}}.get(t, "run")
    return out


def results(body):
    """Tool outputs already in the conversation, as text, in order."""
    found = []
    for m in body.get("messages") or []:
        if m.get("role") == "tool":
            found.append(json.dumps(m.get("content")))
        elif isinstance(m.get("content"), list):
            for c in m["content"]:
                if isinstance(c, dict) and c.get("type") == "tool_result":
                    found.append(json.dumps(c.get("content")))
    for i in body.get("input") or [] if isinstance(body.get("input"), list) else []:
        if isinstance(i, dict) and str(i.get("type", "")).endswith("_call_output"):
            found.append(json.dumps(i.get("output")))
    return found


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def do_HEAD(self):
        self.reply(200, b"", "text/plain")

    def reply(self, code, data, ctype="application/json"):
        self.send_response(code)
        self.send_header("content-type", ctype)
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def note(self, **kw):
        kw.update(path=self.path, method=self.command, peer=self.client_address[0])
        with open(self.server.log, "a") as f:
            f.write(json.dumps(kw) + "\n")

    def do_GET(self):
        t = now()
        self.note(t=t, kind="get")
        if "models" in self.path:
            if "muse-code" in self.path:
                base = {"object": "model", "created": 1, "owned_by": "meta"}
                meta = {"display_label": "Muse Spark", "display_name": "Muse Spark", "visibility": "visible", "release_date": "2026-01-01",
                        "display_order": 1, "is_current": True, "is_default": True, "roles": ["main", "default"],
                        "reasoning_effort_variants": [], "context_limit": 128000, "output_limit": 8192,
                        "supports_video": False, "description": "x"}
                k = os.environ.get("SHAPE", "c")
                ids = ["muse-spark-1.3", "muse-spark-1.2"]
                if k == "a":
                    rows = [dict(base, id=n, **dict(meta, roles=[])) for n in ids]
                elif k == "b":
                    rows = [dict(base, id=n, metadata=dict(meta, roles=[])) for n in ids]
                elif k == "c":
                    rows = [dict(base, id=n, metadata={"muse_code": dict(meta, roles=[]), "muse-code": dict(meta, roles=[])}) for n in ids]
                else:
                    rows = [dict(base, id=n) for n in ids]
                return self.reply(200, json.dumps({"object": "list", "data": rows, "models": rows}).encode())
            m = {"object": "list", "data": [{"id": n, "object": "model"} for n in ("bench",)], "models": []}
            return self.reply(200, json.dumps(m).encode())
        self.reply(404, b"{}")

    def do_PUT(self):
        self.do_POST()

    def do_POST(self):
        t = now()
        if ipaddress.ip_address(self.client_address[0]) not in self.server.nets:
            return self.reply(403, b"{}")
        n = int(self.headers.get("content-length") or 0)
        if n:
            raw = self.rfile.read(n)
        elif "chunked" in (self.headers.get("transfer-encoding") or ""):
            raw = b""
            while True:
                k = int(self.rfile.readline().split(b";")[0], 16)
                raw += self.rfile.read(k)
                self.rfile.readline()
                if not k:
                    break
        else:
            raw = b""
        enc = self.headers.get("content-encoding", "")
        try:
            if enc == "gzip":
                raw = gzip.decompress(raw)
            elif enc == "deflate":
                raw = zlib.decompress(raw)
            elif enc == "zstd":
                import subprocess
                raw = subprocess.run(["zstd", "-dc"], input=raw, capture_output=True).stdout
            body = json.loads(raw or b"{}")
        except Exception:
            body = {}
        p = self.path.split("?")[0]
        kind = ("anthropic" if p.endswith("/messages") else "responses" if p.endswith("/responses")
                else "chat" if p.endswith("/chat/completions") else "other")
        tools = tool_list(body) if isinstance(body, dict) else []
        res = results(body) if isinstance(body, dict) else []
        info = dict(t=t, kind=kind, bytes=len(raw), tools=len(tools), step=len(res))
        if self.server.dump:
            open(f"{self.server.dump}/{int(t*1e6)}.json", "wb").write(raw)
        if kind == "other":
            self.note(**info)
            return self.reply(200, b"{}")
        name, schema = pick(tools)
        # side requests (titles, summaries) carry no shell tool: a short text
        if name and len(res) < len(STEPS):
            call = (name, arguments(name, schema, STEPS[len(res)]))
        else:
            call = None
        if not name and not res and any(n == "submit_reminder_decision" for n, _, _ in tools):
            call = ("submit_reminder_decision", {"decision": "none", "reason": None})
        info.update(tool=name, done=bool(name and len(res) >= len(STEPS)),
                    last=(res[-1][-400:] if res else None))
        stream = body.get("stream", False)
        if kind == "responses":
            for i in body.get("input") or []:
                if isinstance(i, dict) and i.get("type") == "additional_tools":
                    name = "exec(js)"
                    if len(res) < len(STEPS):
                        call = ("exec", "const r = await tools.exec_command({cmd: %s}); text(r.output ?? r);" % json.dumps(STEPS[len(res)]), "custom")
                    info.update(tool=name, done=len(res) >= len(STEPS))
        out = getattr(self, "out_" + kind)(call, stream, body)
        self.send_response(200)
        self.send_header("content-type", "text/event-stream" if stream else "application/json")
        self.send_header("content-length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)
        self.wfile.flush()
        info["t_end"] = now()
        self.note(**info)

    @staticmethod
    def sse(events, named=True):
        return "".join((f"event: {e['type']}\n" if named else "") + f"data: {json.dumps(e)}\n\n"
                       for e in events).encode()

    def out_anthropic(self, call, stream, body):
        mid = "msg_" + uuid.uuid4().hex[:20]
        usage = {"input_tokens": 100, "output_tokens": 20, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0}
        if call:
            block = {"type": "tool_use", "id": "toolu_" + uuid.uuid4().hex[:20], "name": call[0], "input": call[1]}
            stop = "tool_use"
        else:
            block, stop = {"type": "text", "text": "BENCH-DONE"}, "end_turn"
        msg = {"id": mid, "type": "message", "role": "assistant", "model": body.get("model", "m"),
               "content": [block], "stop_reason": stop, "stop_sequence": None, "usage": usage}
        if not stream:
            return json.dumps(msg).encode()
        start = dict(msg, content=[], stop_reason=None)
        if call:
            cb = dict(block, input={})
            delta = {"type": "input_json_delta", "partial_json": json.dumps(call[1])}
        else:
            cb, delta = {"type": "text", "text": ""}, {"type": "text_delta", "text": "BENCH-DONE"}
        return self.sse([{"type": "message_start", "message": start},
                         {"type": "content_block_start", "index": 0, "content_block": cb},
                         {"type": "content_block_delta", "index": 0, "delta": delta},
                         {"type": "content_block_stop", "index": 0},
                         {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": usage},
                         {"type": "message_stop"}])

    def out_chat(self, call, stream, body):
        cid = "chatcmpl-" + uuid.uuid4().hex[:20]
        base = {"id": cid, "created": int(time.time()), "model": body.get("model", "m")}
        usage = {"prompt_tokens": 100, "completion_tokens": 20, "total_tokens": 120}
        if call:
            tc = [{"index": 0, "id": "call_" + uuid.uuid4().hex[:20], "type": "function",
                   "function": {"name": call[0], "arguments": json.dumps(call[1])}}]
            msg, fin = {"role": "assistant", "content": None, "tool_calls": tc}, "tool_calls"
        else:
            msg, fin = {"role": "assistant", "content": "BENCH-DONE"}, "stop"
        if not stream:
            return json.dumps(dict(base, object="chat.completion", usage=usage,
                                   choices=[{"index": 0, "message": msg, "finish_reason": fin}])).encode()
        c = dict(base, object="chat.completion.chunk")
        ev = [dict(c, choices=[{"index": 0, "delta": msg, "finish_reason": None}]),
              dict(c, choices=[{"index": 0, "delta": {}, "finish_reason": fin}], usage=usage)]
        return self.sse(ev, named=False) + b"data: [DONE]\n\n"

    def out_responses(self, call, stream, body):
        rid = "resp_" + uuid.uuid4().hex[:24]
        custom = call and len(call) == 3
        if custom:
            item = {"type": "custom_tool_call", "id": "ctc_" + uuid.uuid4().hex[:20], "call_id": "call_" + uuid.uuid4().hex[:20],
                    "name": call[0], "namespace": "functions", "input": call[1], "status": "completed"}
        elif call:
            iid = "fc_" + uuid.uuid4().hex[:20]
            item = {"type": "function_call", "id": iid, "call_id": "call_" + uuid.uuid4().hex[:20],
                    "name": call[0], "arguments": json.dumps(call[1]), "status": "completed"}
            if any(t.get("type") == "namespace" for t in body.get("tools") or []):
                item["namespace"] = body["tools"][0]["name"]
        else:
            item = {"type": "message", "id": "msg_" + uuid.uuid4().hex[:20], "role": "assistant", "status": "completed",
                    "content": [{"type": "output_text", "text": "BENCH-DONE", "annotations": []}]}
        resp = {"id": rid, "object": "response", "created_at": int(time.time()), "status": "completed",
                "model": body.get("model", "m"), "output": [item], "parallel_tool_calls": True, "tool_choice": "auto",
                "tools": [], "error": None, "incomplete_details": None, "instructions": None, "metadata": {},
                "usage": {"input_tokens": 100, "input_tokens_details": {"cached_tokens": 0}, "output_tokens": 20,
                          "output_tokens_details": {"reasoning_tokens": 0}, "total_tokens": 120}}
        if not stream:
            return json.dumps(resp).encode()
        ev = [{"type": "response.created", "response": dict(resp, status="in_progress", output=[], usage=None)},
              {"type": "response.output_item.added", "output_index": 0,
               "item": dict(item, status="in_progress", **({"input": ""} if custom else {"arguments": ""} if call else {"content": []}))}]
        if custom:
            ev += [{"type": "response.custom_tool_call_input.delta", "item_id": item["id"], "output_index": 0, "delta": call[1]},
                   {"type": "response.custom_tool_call_input.done", "item_id": item["id"], "output_index": 0, "input": call[1]}]
        elif call:
            ev += [{"type": "response.function_call_arguments.delta", "item_id": item["id"], "output_index": 0, "delta": item["arguments"]},
                   {"type": "response.function_call_arguments.done", "item_id": item["id"], "output_index": 0, "arguments": item["arguments"]}]
        else:
            part = {"type": "output_text", "text": "", "annotations": []}
            ev += [{"type": "response.content_part.added", "item_id": item["id"], "output_index": 0, "content_index": 0, "part": part},
                   {"type": "response.output_text.delta", "item_id": item["id"], "output_index": 0, "content_index": 0, "delta": "BENCH-DONE"},
                   {"type": "response.output_text.done", "item_id": item["id"], "output_index": 0, "content_index": 0, "text": "BENCH-DONE"},
                   {"type": "response.content_part.done", "item_id": item["id"], "output_index": 0, "content_index": 0, "part": dict(part, text="BENCH-DONE")}]
        ev += [{"type": "response.output_item.done", "output_index": 0, "item": item},
               {"type": "response.completed", "response": resp}]
        for i, e in enumerate(ev):
            e["sequence_number"] = i
        return self.sse(ev)


class S(http.server.ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 64


ap = argparse.ArgumentParser()
ap.add_argument("--listen", default="0.0.0.0:18795")
ap.add_argument("--tokens", required=True)  # only so agent.sh recognises this process
ap.add_argument("--steps", required=True, help="JSON list of shell commands")
ap.add_argument("--log", required=True)
ap.add_argument("--dump")
ap.add_argument("--local-tls", nargs=2, metavar=("CERT", "KEY"),
                help="serve the production-broker benchmark on loopback with its synthetic credential")
a = ap.parse_args()
STEPS[:] = json.load(open(a.steps))


class Nets:
    nets = [ipaddress.ip_network(n) for n in ("192.168.105.0/24", "192.168.64.0/24", "127.0.0.0/8")]

    def __contains__(self, ip):
        return any(ip in n for n in self.nets)


class LocalTLSHandler(H):
    disable_nagle_algorithm = True

    def do_POST(self):
        if self.headers.get("x-api-key") != "synthetic-benchmark-key":
            return self.reply(401, b"{}")
        return super().do_POST()


host, port = a.listen.rsplit(":", 1)
if a.local_tls and not ipaddress.ip_address(host).is_loopback:
    ap.error("--local-tls requires a loopback --listen address")
s = S((host, int(port)), LocalTLSHandler if a.local_tls else H)
if a.local_tls:
    import ssl
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(*a.local_tls)
    s.socket = context.wrap_socket(s.socket, server_side=True)
s.log, s.dump, s.nets = a.log, a.dump, Nets()
s.serve_forever()
