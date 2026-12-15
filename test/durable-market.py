"""Exercise two inbox assignments in one ARM64 VM, with deterministic provider replies."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
GATEWAY = os.environ.get("KYKEON_GATEWAY", "192.168.105.1")


def serve(root, provider):
    pending = ["123-a", "124-b"]
    claimed = set()

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def send(self, value, stream=False):
            data = value.encode() if stream else json.dumps(value).encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream" if stream else "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            assert self.headers["Authorization"] == "Bearer inbox-fixture"
            def request(i):
                return dict(id=i, kind="answer", seconds_left=90, taken=i in claimed, prompt="Return the assignment ID.")
            if self.path == "/v1/list":
                self.send({"requests": [request(i) for i in pending]})
            elif self.path.startswith("/v1/wait?"):
                if pending:
                    claimed.add(pending[0])
                self.send(request(pending[0]) if pending else {})
            elif self.path == "/v1/status":
                self.send({"status": "finished: fixture"})
            else:
                self.send(request(self.path.rsplit("/", 1)[1]))

        def do_POST(self):
            data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            if self.path.startswith("/v1/reply/"):
                ident = self.path.rsplit("/", 1)[1]
                assert self.headers["Authorization"] == "Bearer inbox-fixture"
                assert pending[0] == ident and data == {"assignment": ident}
                pending.pop(0)
                self.send({"ok": True})
                if not pending:
                    (root / "passed").touch()
                return
            route = "chatgpt" if provider == "mini-soma-agent" else "anthropic"
            token = self.headers.get("x-api-key") or self.headers["Authorization"].split()[-1]
            assert token + " " + route in (root / "broker.tokens").read_text().splitlines()
            history = data.get("input", data.get("messages"))
            ident = re.search(r'market-inbox request (\d+-[a-f0-9]+)', json.dumps(history[0]))[1]
            command = "echo '" + json.dumps({"assignment": ident}) + "' | market-inbox reply " + ident
            if route == "chatgpt":
                cmd = command if len(history) == 1 else "echo COMPLETE_TASK_AND_SUBMIT_FINAL_OUTPUT"
                item = dict(type="message", role="assistant", content=[dict(type="output_text", text="```bash\n"+cmd+"\n```")])
                event = dict(type="response.completed", response=dict(status="completed", output=[item]))
                self.send("data: "+json.dumps(event)+"\n\n", True)
                return
            use_tool = len(history) == 1
            block = (dict(type="tool_use", id="tool_1", name="bash", input={}) if use_tool else
                     dict(type="text", text=""))
            events = [
                dict(type="message_start", message=dict(id="msg_1", type="message", role="assistant",
                     model=data["model"], content=[], stop_reason=None, usage=dict(input_tokens=1,output_tokens=0))),
                dict(type="content_block_start", index=0, content_block=block),
                dict(type="content_block_delta", index=0, delta=(dict(type="input_json_delta",partial_json=json.dumps({"command":command}))
                                                                if use_tool else dict(type="text_delta",text="Submitted."))),
                dict(type="content_block_stop",index=0),
                dict(type="message_delta",delta=dict(stop_reason="tool_use" if use_tool else "end_turn",stop_sequence=None),
                     usage=dict(output_tokens=1)), dict(type="message_stop")]
            self.send("".join("event: "+e["type"]+"\ndata: "+json.dumps(e)+"\n\n" for e in events), True)

    inbox = ThreadingHTTPServer((GATEWAY, 0), Handler)
    threading.Thread(target=inbox.serve_forever, daemon=True).start()
    with ThreadingHTTPServer((GATEWAY, 0), Handler) as broker:
        (root / "ports").write_text(f"{broker.server_port} {inbox.server_port}")
        broker.serve_forever()


def check(provider):
    with tempfile.TemporaryDirectory(dir=Path(os.environ.get("AGORA_HOME", Path.home()/".agora"))) as tmp:
        root = Path(tmp)
        fixture = root / "auth-broker.py"
        fixture.symlink_to(Path(__file__).resolve())
        server = subprocess.Popen([sys.executable, fixture, provider, "--tokens", root/"broker.tokens"])
        try:
            for _ in range(100):
                if (root/"ports").exists(): break
                time.sleep(.05)
            broker, inbox = (root/"ports").read_text().split()
            (root/"broker.pid").write_text(str(server.pid)+"\n")
            (root/"token").write_text("inbox-fixture\n")
            env = dict(os.environ, KYKEON_BROKER_HOME=tmp, BROKER_PORT=broker, KYKEON_PI_PROVIDER="anthropic")
            cli = ["--print", "--no-session"] if provider == "pi" else []
            with (root/"console.log").open("wb") as log:
                proc = subprocess.Popen([ROOT/"scripts/agent.sh",provider,"--inbox-tui","--market-inbox",
                    GATEWAY+":"+inbox,"--market-inbox-token-file",root/"token","--run-dir",root,"--logs","info",
                    "--stdin-null","--",*cli], env=env,stdout=log,stderr=log,start_new_session=True)
                try:
                    for _ in range(1200):
                        if (root/"passed").exists() or proc.poll() is not None: break
                        time.sleep(.1)
                    assert (root/"passed").exists() and proc.poll() is None, (root/"console.log").read_text(errors="replace")[-4000:]
                finally:
                    if proc.poll() is None: os.killpg(proc.pid, signal.SIGTERM)
                    proc.wait(timeout=15)
            print(provider, "completed two request IDs in the same VM")
        finally:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("provider", choices=["pi","mini-soma-agent"])
    parser.add_argument("--tokens", type=Path)
    args = parser.parse_args()
    if args.tokens: serve(args.tokens.parent, args.provider)
    else: check(args.provider)
