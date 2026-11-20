#!/bin/sh
# agent.sh AGENT [options] [-- AGENT ARGS...]
#
# Boot a coding-agent CLI inside a MirageOS unikernel, with credentials lent
# by the host's auth broker.  AGENT is codex, claude, grok (Grok Build) or
# muse; `sh` boots just the dummy shell (agent.sh sh -- -c 'git status').
#
#   --keys SCRIPT     drive the terminal: 'sleep MS;;type TEXT;;key enter;;wait TEXT;;screen'
#   --timeout SEC     stop the unikernel after SEC seconds
#   --console MODE    raw (default: live TUI on this terminal), screen (print the final screen), quiet
#   --open            no egress allow-list (default: only the broker is reachable)
#   --trace           log every system call
#   --stubs FILE      canned answers for commands the unikernel lacks (see unikernel/lx/stubs.ml)
#   --env K=V         extra environment for the agent (repeatable; no spaces in V)
#   --dump PATH       print the files under PATH in the VM when the run ends
#                     (an agent's own logs; repeatable)
#
# What it does: generates a one-run capability token, writes the agent's
# config (pointing its API base URL at http://broker.internal:18790/...) into
# a fresh rootfs tar, makes sure broker/auth-broker.py is running, and boots
# the unikernel under solo5-vmnet with egress limited to the broker.  The
# real API keys/logins stay on the host; see docs/DESIGN.md.
#
# Environment: ELEUSIS_GATEWAY (vmnet gateway, default 192.168.105.1),
# BROKER_PORT (18790).  The broker reads the host's credentials (see
# broker/README.md): build/secrets/anthropic-oauth.token
# (scripts/broker-login.sh claude) or $ANTHROPIC_API_KEY for claude;
# ~/.codex/auth.json for codex; ~/.grok/auth.json (`grok login`) for grok;
# $META_API_KEY or build/secrets/meta-api.key for muse.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
agent=${1:?usage: agent.sh codex|claude [options] [-- args]}; shift
keys="" timeout=0 console=raw open=0 trace="" stubs="" extra_envs="" dumps=""
while [ $# -gt 0 ]; do
  case "$1" in
    --keys) keys=$2; shift ;;
    --timeout) timeout=$2; shift ;;
    --console) console=$2; shift ;;
    --open) open=1 ;;
    --trace) trace=--trace ;;
    --stubs) stubs=$2; shift ;;
    --env) extra_envs="$extra_envs $2"; shift ;;
    --dump) dumps="$dumps $2"; shift ;;
    --) shift; break ;;
    *) break ;;
  esac
  shift
done
gw=${ELEUSIS_GATEWAY:-192.168.105.1}
port=${BROKER_PORT:-18790}
build=$here/build
mkdir -p "$build"
umask 077

# 1. broker
tokens=$build/broker.tokens
touch "$tokens"
# a broker left from another checkout (or before a rename) reads another
# tokens file and would reject this run's token: replace it
if [ -f "$build/broker.pid" ] && kill -0 "$(cat "$build/broker.pid")" 2>/dev/null \
  && ! ps -o command= -p "$(cat "$build/broker.pid")" | grep -qF -- "--tokens $tokens"; then
  kill "$(cat "$build/broker.pid")"; sleep 0.3
fi
if ! { [ -f "$build/broker.pid" ] && kill -0 "$(cat "$build/broker.pid")" 2>/dev/null; }; then
  mkdir -p "$build/secrets"; chmod 700 "$build/secrets"
  nohup python3 "$here/broker/auth-broker.py" --listen "0.0.0.0:$port" --tokens "$tokens" \
    --secrets "$build/secrets" --subnet "${gw%.*}.0/24" >>"$build/broker.log" 2>&1 &
  echo $! >"$build/broker.pid"
  sleep 0.5
fi

# 2. a capability token for this run
token=mat_$(openssl rand -hex 24)
# muse keeps only the host of its base URL, so its token names its route
case "$agent" in muse) echo "$token meta" ;; *) echo "$token" ;; esac >>"$tokens"

# 3. rootfs with the agent and its config
stage=$(mktemp -d "$build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
base="http://broker.internal:$port"
envs=""
case "$agent" in
  codex)
    bin=$here/payloads/dl/codex-aarch64-unknown-linux-musl
    mkdir -p "$stage/home/agent/.codex"
    cat >"$stage/home/agent/.codex/config.toml" <<EOF
# written by eleusis scripts/agent.sh: the model provider is the host
# broker, which swaps this run's capability token for the host's ChatGPT login
model_provider = "mirage"
sandbox_mode = "danger-full-access"
approval_policy = "never"
check_for_update_on_startup = false

# no PTY sessions for commands: they run as plain /bin/sh -c in the unikernel
[features]
unified_exec = false

[model_providers.mirage]
name = "eleusis broker"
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
{ "hasCompletedOnboarding": true, "theme": "dark", "bypassPermissionsModeAccepted": true, "hasSeenAutoDefaultNudge": true,
  "projects": { "/home/agent/work": { "hasTrustDialogAccepted": true } } }
EOF
    files="$bin=/usr/bin/claude $musl=/lib/ld-musl-aarch64.so.1 $musl=/lib/libc.musl-aarch64.so.1"
    cmd="claude"
    ;;
  grok)
    # Grok Build (x.ai/cli), static Rust.  Its chat proxy is the broker, which
    # puts the host's `grok login` session in place of this run's token.
    bin=$(ls "$here"/payloads/dl/grok/grok-*-linux-aarch64 2>/dev/null | sort -V | tail -1)
    mkdir -p "$stage/home/agent/.grok"
    # an external auth provider (Grok's documented hook): the dummy shell
    # cats this run's token
    printf '%s\n' "$token" >"$stage/home/agent/.grok/mirage-token"
    cat >"$stage/home/agent/.grok/config.toml" <<EOF
# written by eleusis scripts/agent.sh
[cli]
auto_update = false

[auth]
auth_provider_command = "cat /home/agent/.grok/mirage-token"
auth_provider_label = "eleusis broker"
auth_token_ttl = 31536000

[features]
telemetry = false

[ui]
permission_mode = "always-approve"

[privacy]
privacy_banner_acked = "2026-01-01T00:00:00Z"
EOF
    envs="GROK_CLI_CHAT_PROXY_BASE_URL=$base/grok/v1"
    files="$bin=/usr/bin/grok"
    cmd="grok"
    ;;
  muse)
    # Muse (Meta), static Rust.  META_API_KEY is this run's token; the
    # settings' endpoint base URL is the broker, which sends this token's
    # requests to api.meta.ai.
    bin=$(ls "$here"/payloads/dl/muse/muse-*-aarch64-linux 2>/dev/null | sort -V | tail -1)
    mkdir -p "$stage/home/agent/.config/muse"
    cat >"$stage/home/agent/.config/muse/settings.json" <<EOF
{ "schema_version": 1, "endpoint_transport": { "base_url": "$base/v1", "auth": "bearer" } }
EOF
    envs="META_API_KEY=$token"
    files="$bin=/usr/bin/muse"
    # the workspace is this run's scratch copy: trust it (else the TUI stops
    # at its trust dialog and exec turns delegation off).  The VM is the
    # sandbox: Muse's own needs a local network proxy (a listening socket,
    # which the unikernel lacks), so its shell tool would fail.  Approvals
    # are off, as for the other agents (Codex approval_policy=never, Claude
    # bypassPermissions, Grok always-approve).  The flags go after a
    # subcommand; muse refuses root flags in front of one.
    mflags="--trust-workspace --disable-sandbox --approval-mode never"
    case "${1:-}" in
      ""|-*) cmd="muse $mflags" ;;
      *) sub=$1; shift; set -- "$sub" $mflags "$@"; cmd="muse" ;;
    esac
    ;;
  sh)
    # just the dummy shell: agent.sh sh -- -c 'git status; node -v'
    bin=/dev/null files="" cmd="sh"
    ;;
  *) echo "agent.sh: unknown agent $agent (codex, claude, grok, muse, sh)" >&2; exit 2 ;;
esac
[ -n "$bin" ] && [ -e "$bin" ] || { echo "agent.sh: no $agent binary under payloads/dl (see README.md, What can block you)" >&2; exit 2; }
if [ -n "$stubs" ]; then mkdir -p "$stage/etc/eleusis"; cp "$stubs" "$stage/etc/eleusis/stubs"; files="$files $stage/etc/eleusis=/etc/eleusis"; fi
mkdir -p "$stage/home/agent/work"
printf '# scratch project\n\nThis directory lives in the unikernel'"'"'s dummy filesystem.\n' >"$stage/home/agent/work/README.md"
rootfs=$build/$agent-run.tar
# shellcheck disable=SC2086
"$here/scripts/mkrootfs.sh" "$rootfs" $files "$stage/home/agent=/home/agent" >/dev/null

# 4. boot: escape spaces for the solo5 command line
for a in "$@"; do cmd="$cmd $(printf '%s' "$a" | sed "s/'/'\\\\''/g; s/^/'/; s/\$/'/")"; done
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/ /\\ /g; s/"/\\"/g'; }
allow_vmnet="" allow_uk=""
if [ "$open" = 0 ]; then allow_vmnet="--allow=$gw/32:$port"; allow_uk="--allow=$gw:$port"; fi
eval "$(opam env --switch hvf --set-switch)"
rows=$(tput lines 2>/dev/null || echo 40); cols=$(tput cols 2>/dev/null || echo 120)
# shellcheck disable=SC2086
exec solo5-vmnet $allow_vmnet -- solo5-hvt --mem=4096 --block:rootfs="$rootfs" -- \
  "$here/unikernel/dist/agent.hvt" --broker="$gw" $allow_uk \
  --cwd=/home/agent/work --rows="$rows" --cols="$cols" --console="$console" \
  --timeout="$timeout" $trace $(for e in $envs $extra_envs; do printf ' --env=%s' "$e"; done) $(for d in $dumps; do printf ' --dump=%s' "$d"; done) \
  "--cmd=$(esc "$cmd")" "--keys=$(esc "$keys")"
