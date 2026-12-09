from common import PORT
import uuid
BASE = f"http://192.168.64.1:{PORT}"
CMD = {
 "codex": ["codex", "--no-daemon"],
 "claude": ["claude"],
 "grok": ["grok", "--disallowed-tools", "web_search,web_fetch,x_search", "--reasoning-effort", "low"],
 "muse": ["muse"],
 "pi": ["/opt/pi/pi", "--no-extensions", "--no-skills", "--no-prompt-templates", "--no-approve"],
 "opencode": ["/opt/opencode/opencode", "--pure"],
 "prime": ["/opt/prime/prime-agent", "--mode", "json", "--no-session", "--no-skills", "--no-prompt-templates", "--no-context-files"]}
ENV = {
 "grok": [f"GROK_CLI_CHAT_PROXY_BASE_URL={BASE}/grok/v1"],
 "muse": ["META_API_KEY=mat_fake"],
 "pi": "PI_PACKAGE_DIR=/opt/pi PI_CODING_AGENT_DIR=/home/agent/.pi/agent PI_OFFLINE=1 PI_SKIP_VERSION_CHECK=1 PI_TELEMETRY=0".split(),
 "opencode": "OPENCODE_CONFIG=/home/agent/.config/opencode/opencode.json OPENCODE_PURE=1 OPENCODE_DISABLE_AUTOUPDATE=1 OPENCODE_DISABLE_MODELS_FETCH=1 OPENCODE_DISABLE_FFF=1 OPENCODE_DISABLE_PROJECT_CONFIG=1 OPENCODE_EXPERIMENTAL_DISABLE_FILEWATCHER=1".split(),
 "prime": "PI_PACKAGE_DIR=/opt/prime PRIME_AGENT_CODING_AGENT_DIR=/home/agent/.prime/agent PRIME_AGENT_KERNEL_PYTHON=/opt/prime/python/bin/python3.11 PRIME_AGENT_BASH_SHELL=/bin/sh PI_OFFLINE=1 PRIME_AGENT_TELEMETRY=0 DO_NOT_TRACK=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1".split()}
MUSE = ["--trust-workspace", "--disable-sandbox", "--approval-mode", "never"]


def agent_argv(a, flags):
    c = CMD[a]
    if a == "muse" and flags[0] == "exec":
        return c + ["exec"] + MUSE + flags[1:]
    return c + flags


def agent_env(a, overrides=()):
    values = dict(entry.split("=", 1) for entry in [*ENV.get(a, []), *overrides])
    return [f"{name}={value}" for name, value in values.items()]


def envs(a, overrides=()):
    return [x for e in agent_env(a, overrides) for x in ("-e", e)]


def image_tag(agent):
    return f"local/kykeon-bench-{agent}:2"


def run_argv(a, flags, cpus, name=None, image=None, overrides=()):
    name = name or "kbench-" + uuid.uuid4().hex[:10]
    return ["container", "run", "--rm", "--name", name, "--no-dns", "-c", str(cpus), "-m", "4G", "-u", "1000",
            "-w", "/home/agent/work", *envs(a, overrides), image or image_tag(a), "sh", "-ec",
            'jj git init --colocate && jj commit -m "kykeon: the workspace when this run began" && exec "$@"',
            "sh", *agent_argv(a, flags)]
