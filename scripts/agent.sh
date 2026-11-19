#!/bin/sh
# agent.sh AGENT [options] [-- AGENT ARGS...]
#
# Boot a coding-agent CLI inside a MirageOS unikernel, with credentials lent
# by the host's auth broker.  AGENT is codex or claude.
#
#   --keys SCRIPT     drive the terminal: 'sleep MS;;type TEXT;;key enter;;wait TEXT;;screen'
#   --timeout SEC     stop the unikernel after SEC seconds
#   --console MODE    raw (default: live TUI on this terminal), screen (print the final screen), quiet
#   --open            no egress allow-list (default: only the broker is reachable)
#   --trace           log every system call
#
# What it does: generates a one-run capability token, writes the agent's
# config (pointing its API base URL at http://broker.internal:18790/...) into
# a fresh rootfs tar, makes sure broker/auth-broker.py is running, and boots
# the unikernel under solo5-vmnet with egress limited to the broker.  The
# real API keys/logins stay on the host; see docs/DESIGN.md.
#
# Environment: MIRAGE_AGENTS_GATEWAY (vmnet gateway, default 192.168.105.1),
# BROKER_PORT (18790).  The broker reads the host's credentials: $ANTHROPIC_API_KEY
# or $CLAUDE_CODE_OAUTH_TOKEN for claude, ~/.codex/auth.json (ChatGPT login)
# or $OPENAI_API_KEY for codex.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
agent=${1:?usage: agent.sh codex|claude [options] [-- args]}; shift
keys="" timeout=0 console=raw open=0 trace=""
while [ $# -gt 0 ]; do
  case "$1" in
    --keys) keys=$2; shift ;;
    --timeout) timeout=$2; shift ;;
    --console) console=$2; shift ;;
    --open) open=1 ;;
    --trace) trace=--trace ;;
    --) shift; break ;;
    *) break ;;
  esac
  shift
done
gw=${MIRAGE_AGENTS_GATEWAY:-192.168.105.1}
port=${BROKER_PORT:-18790}
build=$here/build
mkdir -p "$build"
umask 077

# 1. broker
tokens=$build/broker.tokens
touch "$tokens"
if ! { [ -f "$build/broker.pid" ] && kill -0 "$(cat "$build/broker.pid")" 2>/dev/null; }; then
  nohup python3 "$here/broker/auth-broker.py" --listen "0.0.0.0:$port" --tokens "$tokens" \
    --subnet "${gw%.*}.0/24" >>"$build/broker.log" 2>&1 &
  echo $! >"$build/broker.pid"
  sleep 0.5
fi

# 2. a capability token for this run
token=mat_$(openssl rand -hex 24)
echo "$token" >>"$tokens"

# 3. rootfs with the agent and its config
stage=$(mktemp -d "$build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
base="http://broker.internal:$port"
case "$agent" in
  codex)
    bin=$here/payloads/dl/codex-aarch64-unknown-linux-musl
    mkdir -p "$stage/home/agent/.codex"
    cat >"$stage/home/agent/.codex/config.toml" <<EOF
# written by mirage-agents scripts/agent.sh: the model provider is the host
# broker, which swaps this run's capability token for the host's ChatGPT login
model_provider = "mirage"
sandbox_mode = "danger-full-access"
approval_policy = "never"
check_for_update_on_startup = false

# no PTY sessions for commands: they run as plain /bin/sh -c in the unikernel
[features]
unified_exec = false

[model_providers.mirage]
name = "mirage-agents broker"
base_url = "$base/chatgpt/codex"
wire_api = "responses"
experimental_bearer_token = "$token"
requires_openai_auth = false

[projects."/home/agent/work"]
trust_level = "trusted"
EOF
    files="$bin=/usr/bin/codex"
    # codex runs tool calls through this helper (shipped beside codex)
    cmh=$here/payloads/dl/code-mode-host/codex-code-mode-host-aarch64-unknown-linux-musl
    [ -f "$cmh" ] && files="$files $cmh=/usr/bin/codex-code-mode-host"
    cmd="codex --no-daemon"
    ;;
  claude)
    bin=$here/payloads/dl/claude-linux-arm64-musl
    musl=$here/payloads/dl/alpine/musl/lib/ld-musl-aarch64.so.1
    mkdir -p "$stage/home/agent/.claude"
    cat >"$stage/home/agent/.claude/settings.json" <<EOF
{
  "env": {
    "ANTHROPIC_BASE_URL": "$base/anthropic",
    "ANTHROPIC_AUTH_TOKEN": "$token",
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "DISABLE_AUTOUPDATER": "1",
    "DISABLE_TELEMETRY": "1",
    "DISABLE_ERROR_REPORTING": "1"
  },
  "permissions": { "defaultMode": "bypassPermissions" }
}
EOF
    cat >"$stage/home/agent/.claude.json" <<EOF
{ "hasCompletedOnboarding": true, "theme": "dark", "bypassPermissionsModeAccepted": true,
  "projects": { "/home/agent/work": { "hasTrustDialogAccepted": true } } }
EOF
    files="$bin=/usr/bin/claude $musl=/lib/ld-musl-aarch64.so.1 $musl=/lib/libc.musl-aarch64.so.1"
    cmd="claude"
    ;;
  *) echo "agent.sh: unknown agent $agent (codex, claude)" >&2; exit 2 ;;
esac
mkdir -p "$stage/home/agent/work"
printf '# scratch project\n\nThis directory lives in the unikernel'"'"'s dummy filesystem.\n' >"$stage/home/agent/work/README.md"
rootfs=$build/$agent-run.tar
# shellcheck disable=SC2086
"$here/scripts/mkrootfs.sh" "$rootfs" $files "$stage/home/agent=/home/agent" >/dev/null

# 4. boot: escape spaces for the solo5 command line
for a in "$@"; do cmd="$cmd $(printf '%s' "$a" | sed "s/'/'\\\\''/g; s/^/'/; s/\$/'/")"; done
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/ /\\ /g'; }
allow_vmnet="" allow_uk=""
if [ "$open" = 0 ]; then allow_vmnet="--allow=$gw/32:$port"; allow_uk="--allow=$gw:$port"; fi
eval "$(opam env --switch hvf --set-switch)"
rows=$(tput lines 2>/dev/null || echo 40); cols=$(tput cols 2>/dev/null || echo 120)
# shellcheck disable=SC2086
exec solo5-vmnet $allow_vmnet -- solo5-hvt --mem=4096 --block:rootfs="$rootfs" -- \
  "$here/unikernel/dist/agent.hvt" --broker="$gw" $allow_uk \
  --cwd=/home/agent/work --rows="$rows" --cols="$cols" --console="$console" \
  --timeout="$timeout" $trace "--cmd=$(esc "$cmd")" "--keys=$(esc "$keys")"
