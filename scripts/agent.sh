#!/bin/bash
# agent.sh AGENT [options] [-- AGENT ARGS...]
#
# Boot a coding-agent CLI inside a MirageOS unikernel, with credentials lent
# by the host's auth broker.  AGENT is codex, claude, grok (Grok Build) or
# muse, pi, opencode, gremlin or prime; `sh` boots just the dummy shell (agent.sh sh -- -c 'git status').
#
#   --inbox-tui       start a fresh interactive CLI for each Market inbox request
#   --turn-tui        run a native Claude/Codex terminal until its completion hook
#   --keys SCRIPT     drive the terminal: 'sleep MS;;type TEXT;;key enter;;wait TEXT;;screen'
#   --timeout SEC     stop the unikernel after SEC seconds
#   --console MODE    raw (default: live TUI on this terminal), screen (print the final screen), quiet
#   --logs LEVEL      the unikernel's own log lines on the console: info (default),
#                     warning (keeps a long-lived TUI's screen clean), error, debug
#   --open            no egress allow-list (default: only the broker, on the
#                     agent's own model route, and --workspace-backend)
#   --trace           log every system call
#   --stubs FILE      canned answers for commands the unikernel lacks (see unikernel/lx/stubs.ml)
#   --env K=V         extra environment for the agent (repeatable; no spaces in V)
#   --ipv6 | --no-ipv6  override KYKEON_IPV6 (0 by default, 1 for dual stack)
#   --dump PATH       print the files under PATH in the VM when the run ends
#                     (an agent's own logs; repeatable)
#   --thread-inbox HOST:PORT --thread-token-file FILE  enable the Agora thread client
#   --market-inbox HOST:PORT  the agent's Market inbox (scripts/inbox-http.py
#                     listening where VMs reach it): added to the allow-list,
#                     for the guest's market-inbox command
#   --market-inbox-token-file FILE  that agent's inbox token (it goes into the
#                     image, at ~/.config/market/inbox, and is never printed)
#   --workspace-dir DIR  copy DIR's files into the workspace (/home/agent/work)
#                     before boot; nothing comes back (agora runs CI this way:
#                     agent.sh sh --workspace-dir CHECKOUT -- -c 'sh test.sh')
#   --rootfs-dir DIR  overlay a prepared project toolchain before the workspace (default $KYKEON_ROOTFS_DIR)
#   --browser         provide the browser command (one lazy Chromium VM per run)
#   --browser-host-access agent|viewer|devtools  select local browser access
#   --browser-preview IPv4:PORT   pair a browser and permit QA of this HTTP guest
#   --loopback        permit guest-local IPv4 TCP; adds no host/network allowance
#
# What it does: generates a one-run capability token, writes the agent's
# config (pointing its API base URL at http://broker.internal:18790/...) into
# a fresh rootfs tar, makes sure broker/auth-broker.py is running, and boots
# the unikernel under solo5-vmnet with egress limited to the broker.  The
# real API keys/logins stay on the host; see docs/DESIGN.md.
#
# Environment: KYKEON_GATEWAY (vmnet gateway, default 192.168.105.1),
# BROKER_PORT (18790); KYKEON_BROKER_HOME=OTHER/build uses the broker another
# checkout runs (for worktrees).  The broker reads the host's credentials (see
# broker/README.md): build/secrets/anthropic-oauth.token
# (scripts/broker-login.sh claude) or $ANTHROPIC_API_KEY for claude;
# ~/.codex/auth.json for codex; ~/.grok/auth.json (`grok login`) for grok;
# $META_API_KEY or build/secrets/meta-api.key for muse.
# Claude: KYKEON_CLAUDE_PROVIDER=anthropic|deepseek (default anthropic).
# KYKEON_CLAUDE_PLAN=PLAN (max, pro, ultra, ...) names the Claude plan
# behind the broker's anthropic-oauth.token, which can't report it itself
# (setup-token tokens lack the profile scope). The guest then gets a Claude
# login whose access token is this run's broker token, so Claude Code treats
# it as that subscription ("Claude Ultra" rather than "API Usage Billing").
# Unset: the token goes in as ANTHROPIC_AUTH_TOKEN, an API-style login.
# Pi: KYKEON_PI_PROVIDER=anthropic|openai|xai|chatgpt (default anthropic),
# KYKEON_PI_MODEL overrides its default model. See docs/PI.md for payload/runtime.
# KYKEON_PI_HOME=GUEST_DIR (the workspace root or a directory in it) is where Pi keeps what it
# learns between runs: MEMORY.md, skills/, prompts/ and sessions/. Unset: none.
# OpenCode: KYKEON_OPENCODE_PROVIDER=xai|anthropic|openai (default xai),
# KYKEON_OPENCODE_MODEL overrides its default model. See docs/OPENCODE.md.
# Prime: KYKEON_PRIME_PROVIDER=xai|anthropic|openai (default xai),
# KYKEON_PRIME_MODEL overrides its default model. Headless profile: docs/PRIME.md.
# Grok: KYKEON_GROK_EFFORT=low|medium|high|xhigh (default low) is its reasoning
# effort; KYKEON_GROK_MODEL picks another model (grok-4.7-build-fast is the
# faster, twice-priced serving tier). Grok's own default, high, spent 10-15
# minutes on a chess patch turn that low finished in about 4-5.
[ -n "${BASH_VERSION:-}" ] || exec /bin/bash "$0" "$@"
set -eu
here=$(cd "$(dirname "$0")/.." && pwd -P)
agent=${1:?usage: agent.sh codex|claude|grok|muse|pi|opencode|prime|gremlin|sh [options] [-- args]}; shift
if [ "$agent" = mini-soma-agent ]; then agent=gremlin; fi
keys="" timeout=0 console=raw logs=info open=0 trace="" stubs="" extra_envs="" dumps=""
run_dir="" workspace_backend="" workspace_token="" workspace_root=/home/agent/work workspace_dir="" stdin_null=""
market_database="" market_token_file=""
market_inbox="" inbox_token_file="" thread_inbox="" thread_token_file=""
project_rootfs=${KYKEON_ROOTFS_DIR:-} loopback=0
browser=0
turn_tui=0
inbox_tui=0
gizmo_rpc=0
parse_options() {
  initial_count=$#
  while [ $# -gt 0 ]; do
    case "$1" in
      --keys) keys=$2; shift ;;
      --timeout) timeout=$2; shift ;;
      --console) console=$2; shift ;;
      --logs) logs=$2; shift ;;
      --open) open=1 ;;
      --ipv6) KYKEON_IPV6=1 ;;
      --no-ipv6) KYKEON_IPV6=0 ;;
      --trace) trace=--trace ;;
      --stubs) stubs=$2; shift ;;
      --env) extra_envs="$extra_envs $2"; shift ;;
      --dump) dumps="$dumps $2"; shift ;;
      --run-dir) run_dir=$2; shift ;;
      --workspace-backend) workspace_backend=$2; shift ;;
      --workspace-token) workspace_token=$2; shift ;;
      --workspace-root) workspace_root=$2; shift ;;
      --workspace-dir) workspace_dir=$2; shift ;;
      --rootfs-dir) project_rootfs=$2; shift ;;
      --browser) browser=1 ;;
      --browser-host-access) browser=1; export BROWSER_HOST_ACCESS="${2:?expected access mode}"; shift ;;
      --browser-log-dir) export KYKEON_BROWSER_LOG_DIR="${2:?expected host log directory}"; shift ;;
      --browser-preview) browser=1; export KYKEON_BROWSER_PREVIEW="${2:?expected IPv4:PORT}"; shift ;;
      --loopback) loopback=1 ;;
      --market-database) market_database=$2; shift ;;
      --market-token-file) market_token_file=$2; shift ;;
      --thread-inbox) thread_inbox=$2; shift ;;
      --thread-token-file) thread_token_file=$2; shift ;;
      --market-inbox|--pantheon-inbox) market_inbox=$2; shift ;;
      --market-inbox-token-file|--pantheon-token-file) inbox_token_file=$2; shift ;;
      --gizmo-rpc) gizmo_rpc=1 ;;
      --inbox-tui) inbox_tui=1 ;;
      --turn-tui) turn_tui=1 ;;
      --stdin-null) stdin_null=--stdin-null ;;
      --) shift; break ;;
      *) break ;;
    esac
    shift
  done
  option_count=$((initial_count - $#))
}
parse_options "$@"
restricted_mini=0
if [ "$agent" = gremlin ]; then
  check_mini_trust() {
    case "$1" in
      trusted) ;;
      untrusted) restricted_mini=1 ;;
      *) echo "MINI_SOMA_TRUST must be trusted or untrusted." >&2; exit 2 ;;
    esac
  }
  check_mini_trust "${MINI_SOMA_TRUST-trusted}"
  for setting in $extra_envs; do
    case "$setting" in MINI_SOMA_TRUST=*) check_mini_trust "${setting#*=}" ;; esac
  done
fi
if [ "$restricted_mini" = 1 ]; then
  if [ -z "$thread_inbox" ] || [ ! -f "$project_rootfs/etc/kykeon/gremlin.json" ] ||
     [ "$open$browser$loopback$gizmo_rpc" != 0000 ] || [ -n "$stubs$keys$workspace_backend$market_inbox${market_database:-}" ]; then
    echo "restricted gremlin requires an isolated Agora review workspace" >&2
    exit 2
  fi
  for setting in $extra_envs; do
    case "$setting" in
      MINI_SOMA_TRUST=untrusted|MINI_SOMA_TURNS=*) ;;
      *) echo "restricted guest environment is fixed" >&2; exit 2 ;;
    esac
  done
  extra_envs=""
fi
if [ "$browser" = 1 ] && [ -z "${KYKEON_BROWSER_CONFIG:-}" ]; then
  exec python3 "$here/scripts/browser/session.py" "$here/scripts/agent.sh" "$agent" "$@"
fi
shift "$option_count"
. "$here/scripts/guest-network.sh"
if [ -n "$project_rootfs" ]; then
  [ -d "$project_rootfs" ] || { echo "agent.sh: --rootfs-dir or KYKEON_ROOTFS_DIR requires an existing directory: $project_rootfs" >&2; exit 2; }
  case $project_rootfs in *=*) echo 'agent.sh: --rootfs-dir cannot contain =' >&2; exit 2 ;; esac
fi
case $logs in debug|info|warning|error) ;; *) echo "agent.sh: --logs wants debug, info, warning or error, not $logs" >&2; exit 2 ;; esac
claude_plan=${KYKEON_CLAUDE_PLAN:-}
claude_provider=${KYKEON_CLAUDE_PROVIDER:-anthropic}
if [ "$agent" = claude ]; then
  case $claude_provider in
    anthropic|deepseek) ;;
    *) echo 'agent.sh: KYKEON_CLAUDE_PROVIDER must be anthropic or deepseek' >&2; exit 2 ;;
  esac
fi
case $claude_plan in
  "") ;;
  [a-z]*[!a-z0-9-]*|[!a-z]*) echo "agent.sh: KYKEON_CLAUDE_PLAN wants a plan name in lowercase letters, digits and hyphens (max, pro, ultra), not $claude_plan" >&2; exit 2 ;;
esac
# Check the prebuilt mini agent. The Linux profile stagers validate their
# payloads as they build the disk, before we start the broker.
unset KYKEON_THREAD_VARIANT KYKEON_NATIVE_PROFILE_MISSING
if [ -n "${AGORA_COMPUTE_HVT:-}" ] && [ -n "$workspace_dir" ] && [ -z "${KYKEON_IMAGE:-}" ] &&
   { [ -n "$thread_inbox" ] || { [ "$agent" = sh ] && [ -z "$market_inbox" ]; }; }; then
  KYKEON_THREAD_VARIANT=$here/scripts/thread/x86-image.py
  KYKEON_THREAD_PROFILE=$agent
  export KYKEON_THREAD_VARIANT KYKEON_THREAD_PROFILE
fi
case "$agent" in
  gremlin)
    mini_build=${MINI_SOMA_BUILD:-$here/../gremlin/_build}
    if [ ! -d "$mini_build" ] && [ -z "${MINI_SOMA_BUILD:-}" ]; then mini_build=$here/../mini-soma-agent/_build; fi
    gremlin_entry=gremlin
    for image in gremlin-compact.hvt gremlin.hvt mini-soma-agent-compact.hvt mini-soma-agent.hvt; do
      KYKEON_IMAGE=$mini_build/$image
      if [ -f "$KYKEON_IMAGE" ]; then
        case "$image" in mini-soma-agent*) gremlin_entry=mini-soma-agent ;; esac
        break
      fi
    done
    [ -f "$KYKEON_IMAGE" ] && [ -f "$mini_build/image/root/usr/bin/mini-soma-effect" ] || {
      echo "Build gremlin with ./build image first" >&2; exit 2;
    }
    # The restricted gremlin's check/status/log verbs need the Soma checker
    # and jj in the guest; the full agent keeps the minimal disk unless opted in.
    if [ "$restricted_mini" = 1 ]; then
      MINI_SOMA_CHECK=${MINI_SOMA_CHECK:-1}
      KYKEON_JJ=${KYKEON_JJ:-1}
    else
      KYKEON_JJ=${KYKEON_JJ:-0}
    fi
    if [ "${MINI_SOMA_CHECK:-0}" = 1 ] && [ ! -x "$mini_build/soma-check-root/usr/bin/soma" ]; then
      echo "Build the guest checker with gremlin/scripts/build-soma-tools first" >&2; exit 2
    fi
    ;;
esac
gw=${KYKEON_GATEWAY:-192.168.105.1}
port=${BROKER_PORT:-18790}
build=$here/build
[ -d "$build" ] || mkdir -p "$build"
umask 077

# A capability token for this run, bound to the one model route its agent
# needs: the broker refuses it on any other route (broker/README.md)
case "$agent" in
  codex|gremlin)
    route=chatgpt
    if [ "$restricted_mini" = 1 ]; then
      route=${KYKEON_GREMLIN_PROVIDER:-chatgpt}
      case "$route" in chatgpt|deepseek) ;; *) echo "unknown restricted gremlin broker route" >&2; exit 2 ;; esac
    fi ;;
  claude) route=$claude_provider ;;
  grok) route=grok ;;
  muse) route=meta ;;
  pi) route=${KYKEON_PI_PROVIDER:-anthropic} ;;
  opencode) route=${KYKEON_OPENCODE_PROVIDER:-xai} ;;
  prime) route=${KYKEON_PRIME_PROVIDER:-xai} ;;
  *) route=none ;;  # sh: no model, and the broker is not on its allow-list
esac
token=mat_$(openssl rand -hex 24)
if [ "$agent" = pi ] && [ "$route" = chatgpt ]; then
  # Pi's ChatGPT provider reads the account id out of its token, a JWT, and
  # refuses anything else: give it one whose signature is this run's token.
  # The broker matches the whole string and swaps in the real login and
  # account id, so the placeholder id never leaves the host.
  b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
  token="$(printf '{"alg":"none","typ":"JWT"}' | b64url).$(printf '{"https://api.openai.com/auth":{"chatgpt_account_id":"kykeon-broker"}}' | b64url).$token"
fi

# Build the rootfs with the agent and its config
if [ "$browser" = 1 ] && [ -z "$run_dir" ]; then
  run_dir=$(dirname "$KYKEON_BROWSER_CONFIG")/run
fi
run_dir=${run_dir:-$build}
[ -d "$run_dir" ] || mkdir -p "$run_dir"
stage=$(mktemp -d "$run_dir/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
base="http://broker.internal:$port"
envs=""
rootfs_packer=$here/scripts/mkrootfs.sh
profile_token_var=""
# Keep an explicit --env assignment authoritative and emit one value per option.
guest_env_defaults() {
  for setting do
    case " $extra_envs " in
      *" ${setting%%=*}="*) ;;
      *) envs="$envs $setting" ;;
    esac
  done
}
latest_payload() {
  if [ "$#" -eq 1 ]; then
    [ ! -f "$1" ] || printf '%s' "$1"
  else
    printf '%s\n' "$@" | sort -V | tail -1
  fi
}
case "$agent" in
  gremlin)
    bin=$mini_build/image/root/usr/bin/mini-soma-effect
    mkdir -p "$stage/home/agent/work"
    printf '%s\n' "$token" >"$stage/mini-soma.cap"
    files=("$mini_build/image/root=/" "$stage/mini-soma.cap=/etc/mini-soma.cap")
    if [ "${MINI_SOMA_CHECK:-0}" = 1 ]; then files+=("$mini_build/soma-check-root=/"); fi
    cmd=$gremlin_entry
    envs="MINI_SOMA_BROKER=http://$gw:$port"
    guest_env_defaults OCAMLRUNPARAM=d=1
    if [ "$restricted_mini" = 1 ]; then
      [ -x "$mini_build/image/root/usr/bin/mini-soma-restricted" ] || { echo "rebuild the restricted guest image" >&2; exit 2; }
      mkdir -p "$stage/review-layer/etc/kykeon"
      cp "$project_rootfs/etc/kykeon/gremlin.json" "$stage/review-layer/etc/kykeon/gremlin.json"
      cp "$stage/mini-soma.cap" "$stage/review-layer/etc/mini-soma.cap"
      unset files
      files=("$mini_build/image/root=/")
      if [ "${MINI_SOMA_CHECK:-0}" = 1 ]; then files+=("$mini_build/soma-check-root=/"); fi
      project_rootfs="$stage/review-layer"
      workspace_dir=""
      if [ "$route" = deepseek ]; then
        envs="KYKEON_DEEPSEEK_BROKER=http://$gw:$port OCAMLRUNPARAM=d=1"
      fi
      envs="$envs MINI_SOMA_PROVIDER=$route MINI_SOMA_TRUST=untrusted"
      cmd="/usr/bin/mini-soma-restricted --restricted-v1"
      set --
    fi
    ;;
  codex)
    bin=$here/payloads/dl/codex-aarch64-unknown-linux-musl
    mkdir -p "$stage/home/agent/.codex"
    cat >"$stage/home/agent/.codex/config.toml" <<EOF
# written by kykeon scripts/agent.sh: the model provider is the host
# broker, which swaps this run's capability token for the host's ChatGPT login
model_provider = "mirage"
sandbox_mode = "danger-full-access"
approval_policy = "never"
check_for_update_on_startup = false
# no web: the broker strips hosted search anyway; off here so it isn't offered
web_search = "disabled"

# no PTY sessions for commands: they run as plain /bin/sh -c in the unikernel
[features]
unified_exec = false

[model_providers.mirage]
name = "kykeon broker"
base_url = "$base/chatgpt/codex"
wire_api = "responses"
experimental_bearer_token = "$token"
requires_openai_auth = false

[projects."/home/agent/work"]
trust_level = "trusted"
EOF
    files=("$bin=/usr/bin/codex")
    # codex runs tool calls through this helper (shipped beside codex)
    cmh=$here/payloads/dl/code-mode-host/codex-code-mode-host-aarch64-unknown-linux-musl
    [ -f "$cmh" ] && files+=("$cmh=/usr/bin/codex-code-mode-host")
    cmd="codex --no-daemon"
    ;;
  claude)
    bin=$here/payloads/dl/claude-linux-arm64-musl
    musl=$here/payloads/dl/alpine/musl/lib/ld-musl-aarch64.so.1
    mkdir -p "$stage/home/agent/.claude"
    auth="\"ANTHROPIC_AUTH_TOKEN\": \"$token\"," account="" model=""
    provider_env=""
    if [ "$route" = deepseek ]; then
      provider_env='"ANTHROPIC_MODEL": "deepseek-flash[1m]",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "deepseek-flash[1m]",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "deepseek-flash[1m]",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "deepseek-flash",
    "CLAUDE_CODE_SUBAGENT_MODEL": "deepseek-flash",
    "CLAUDE_CODE_EFFORT_LEVEL": "max",
    "CLAUDE_CODE_AUTO_COMPACT_WINDOW": "786432",'
    elif [ -n "$claude_plan" ]; then
      # a subscription login holding the broker token; the broker swaps in
      # the real one, as it does for the API-style token
      # Claude Code picks its default model from plans it knows (Sonnet for
      # others); keep the API-style login's default, Opus
      model='  "model": "opus",'
      auth="" account=", \"oauthAccount\": { \"planDisplayName\": \"$(printf %s "$claude_plan" | cut -c1 | tr a-z A-Z)$(printf %s "$claude_plan" | cut -c2-)\" }"
      ( umask 077; cat >"$stage/home/agent/.claude/.credentials.json" <<EOF
{ "claudeAiOauth": { "accessToken": "$token", "refreshToken": "", "expiresAt": 4102444800000,
  "scopes": ["user:inference"], "subscriptionType": "$claude_plan" } }
EOF
      )
    fi
    cat >"$stage/home/agent/.claude/settings.json" <<EOF
{
  "env": {
    "ANTHROPIC_BASE_URL": "$base/$route",
    $provider_env
    $auth
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "DISABLE_AUTOUPDATER": "1",
    "DISABLE_TELEMETRY": "1",
    "DISABLE_ERROR_REPORTING": "1"
  },
$model
  "permissions": { "defaultMode": "bypassPermissions", "deny": ["WebSearch", "WebFetch"] }
}
EOF
    cat >"$stage/home/agent/.claude.json" <<EOF
{ "hasCompletedOnboarding": true, "theme": "dark", "bypassPermissionsModeAccepted": true, "hasSeenAutoDefaultNudge": true,
  "projects": { "/home/agent/work": { "hasTrustDialogAccepted": true } }$account }
EOF
    files=("$bin=/usr/bin/claude" "$musl=/lib/ld-musl-aarch64.so.1" "$musl=/lib/libc.musl-aarch64.so.1")
    cmd="claude"
    ;;
  grok)
    # Grok Build (x.ai/cli), static Rust.  Its chat proxy is the broker, which
    # puts the host's `grok login` session in place of this run's token.
    bin=$(latest_payload "$here"/payloads/dl/grok/grok-*-linux-aarch64)
    mkdir -p "$stage/home/agent/.grok"
    # an external auth provider (Grok's documented hook): the dummy shell
    # cats this run's token
    printf '%s\n' "$token" >"$stage/home/agent/.grok/mirage-token"
    cat >"$stage/home/agent/.grok/config.toml" <<EOF
# written by kykeon scripts/agent.sh
[cli]
auto_update = false

[auth]
auth_provider_command = "cat /home/agent/.grok/mirage-token"
auth_provider_label = "kykeon broker"
auth_token_ttl = 31536000

[features]
telemetry = false

[ui]
permission_mode = "always-approve"

[privacy]
privacy_banner_acked = "2026-01-01T00:00:00Z"
EOF
    envs="GROK_CLI_CHAT_PROXY_BASE_URL=$base/grok/v1"
    files=("$bin=/usr/bin/grok")
    # no web tools (the broker strips them from requests anyway)
    grok_effort=${KYKEON_GROK_EFFORT:-low} grok_model=${KYKEON_GROK_MODEL:-}
    case $grok_effort in low|medium|high|xhigh) ;; *) echo "agent.sh: KYKEON_GROK_EFFORT wants low, medium, high or xhigh, not $grok_effort" >&2; exit 2 ;; esac
    case $grok_model in ""|grok-[a-z0-9]*) grok_ok=1 ;; *) grok_ok=0 ;; esac
    case $grok_model in *[!a-z0-9.-]*) grok_ok=0 ;; esac
    case $grok_ok in 0) echo "agent.sh: KYKEON_GROK_MODEL wants a grok model id such as grok-4.7-build-fast, not $grok_model" >&2; exit 2 ;; esac
    cmd="grok --disallowed-tools web_search,web_fetch,x_search --reasoning-effort $grok_effort${grok_model:+ --model $grok_model}"
    ;;
  muse)
    # Muse (Meta), static Rust.  META_API_KEY is this run's token; the
    # settings' endpoint base URL is the broker, which sends this token's
    # requests to api.meta.ai.
    bin=$(latest_payload "$here"/payloads/dl/muse/muse-*-aarch64-linux)
    mkdir -p "$stage/home/agent/.config/muse"
    cat >"$stage/home/agent/.config/muse/settings.json" <<EOF
{ "schema_version": 1, "endpoint_transport": { "base_url": "$base/v1", "auth": "bearer" },
  "tools": { "web_fetch": { "enabled": false }, "web_search": { "mode": "off" } } }
EOF
    envs="META_API_KEY=$token"
    files=("$bin=/usr/bin/muse")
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
  pi)
    # Keep the full upstream distribution together: native helpers, themes and
    # other assets are resolved relative to Pi's executable, not /usr/bin.
    profile_token_var=KYKEON_PI_RUN_TOKEN
    envs="PI_PACKAGE_DIR=/opt/pi PI_CODING_AGENT_DIR=/home/agent/.pi/agent PI_OFFLINE=1 PI_SKIP_VERSION_CHECK=1 PI_TELEMETRY=0"
    # Disable optional extension/package discovery for the initial guest
    # profile. The four standard coding tools remain Pi's own implementation.
    case ${1:-} in
      -p|--print)
        guest_env_defaults BUN_JSC_useConcurrentGC=false BUN_JSC_useConcurrentJIT=false \
          BUN_JSC_thresholdForOptimizeAfterWarmUp=8000 ;;
    esac
    cmd="/opt/pi/pi --no-extensions --no-skills --no-prompt-templates --no-approve"
    # Pi's home: its own skills, prompt templates and sessions, kept in the
    # workspace so they persist with it. Discovery stays off; these load as
    # explicit paths. The agent directory, with this run's token, stays in the
    # rootfs; its APPEND_SYSTEM.md (pi-payload.py) tells Pi about the home.
    if [ -n "${KYKEON_PI_HOME:-}" ]; then
      case $KYKEON_PI_HOME in
        *' '*|*=*|*..*) echo "agent.sh: KYKEON_PI_HOME cannot contain spaces, '=' or '..'" >&2; exit 2 ;;
        "$workspace_root"|"$workspace_root"/?*) ;;
        *) echo "agent.sh: KYKEON_PI_HOME must be inside the workspace root ($workspace_root), the only part of the guest that is kept" >&2; exit 2 ;;
      esac
      KYKEON_PI_HOME=${KYKEON_PI_HOME%/}; export KYKEON_PI_HOME
      cmd="$cmd --skill $KYKEON_PI_HOME/skills --prompt-template $KYKEON_PI_HOME/prompts --session-dir $KYKEON_PI_HOME/sessions"
    fi
    ;;
  opencode)
    profile_token_var=KYKEON_OPENCODE_RUN_TOKEN
    envs="OPENCODE_CONFIG=/home/agent/.config/opencode/opencode.json OPENCODE_PURE=1 OPENCODE_DISABLE_AUTOUPDATE=1 OPENCODE_DISABLE_MODELS_FETCH=1 OPENCODE_DISABLE_FFF=1 OPENCODE_DISABLE_PROJECT_CONFIG=1 OPENCODE_EXPERIMENTAL_DISABLE_FILEWATCHER=1"
    # Keep foreground compilation and GC, and delay optimizing briefly for headless startup.
    if [ "${1:-}" = run ]; then
      guest_env_defaults BUN_JSC_useConcurrentGC=false BUN_JSC_useConcurrentJIT=false \
        BUN_JSC_thresholdForOptimizeAfterWarmUp=8000
    fi
    cmd="/opt/opencode/opencode --pure"
    ;;
  prime)
    profile_token_var=KYKEON_PRIME_RUN_TOKEN
    envs="PI_PACKAGE_DIR=/opt/prime PRIME_AGENT_CODING_AGENT_DIR=/home/agent/.prime/agent PRIME_AGENT_KERNEL_PYTHON=/opt/prime/python/bin/python3.11 PRIME_AGENT_BASH_SHELL=/bin/sh PI_OFFLINE=1 PRIME_AGENT_TELEMETRY=0 DO_NOT_TRACK=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1"
    # Goal threads use Prime's native terminal. Batch jobs keep their JSON stream.
    cmd="/opt/prime/prime-agent"
    if [ -z "$thread_inbox" ] || [ "${AGORA_THREAD_GOAL:-}" != 1 ]; then
      cmd="$cmd --mode json"
    fi
    cmd="$cmd --no-session --no-skills --no-prompt-templates --no-context-files"
    ;;
  sh)
    # just the dummy shell: agent.sh sh -- -c 'git status; node -v'
    bin=/dev/null; files=(); cmd="sh"
    ;;
  *) echo "agent.sh: unknown agent $agent (codex, claude, grok, muse, pi, opencode, prime, gremlin, sh)" >&2; exit 2 ;;
esac
# A thread overlay containing only home and etc is disjoint from the
# immutable vendor executable and library layers.
disjoint_overlay=0
if [ -z "$project_rootfs" ] || { [ -n "$thread_inbox" ] &&
   [ -z "$(find "$project_rootfs" -mindepth 1 -maxdepth 1 ! -name home ! -name etc -print -quit)" ]; }; then
  disjoint_overlay=1
fi
case "$agent" in
  codex|claude|grok|muse)
    # Each profile places its large executable first in the layer list.
    if [ "$disjoint_overlay" = 1 ] && [ "$workspace_root" = /home/agent/work ]; then
      rootfs_packer=$here/scripts/pack-agent-root.py
      files=("--archive-tree" "${files[@]}")
    fi
    ;;
  pi|opencode|prime)
    rootfs_packer=$here/scripts/pack-agent-root.py
    if [ "$disjoint_overlay" = 1 ] && [ "$workspace_root" = /home/agent/work ]; then
      files=("--archive-profile" "$agent" "$base")
    else
      files=("--merged-profile" "$agent" "$base")
    fi
    ;;
esac
if [ -z "$profile_token_var" ] && { [ -z "$bin" ] || [ ! -e "$bin" ]; }; then
  if [ -n "${KYKEON_THREAD_VARIANT:-}" ]; then
    # Stage configuration and workspace even on a coordinator that only has
    # this provider's x86 disk. Never boot that layer as an ARM agent.
    files=()
    rootfs_packer=$here/scripts/mkrootfs.sh
    export KYKEON_NATIVE_PROFILE_MISSING=1
  else
    echo "agent.sh: no $agent binary under payloads/dl (see README.md, What can block you)" >&2
    exit 2
  fi
fi
if [ -n "$stubs" ]; then mkdir -p "$stage/etc/kykeon"; cp "$stubs" "$stage/etc/kykeon/stubs"; files+=("$stage/etc/kykeon=/etc/kykeon"); fi
chat_view=""
if [ -n "$thread_inbox" ] && [ "${AGORA_THREAD_GOAL:-}" = 1 ]; then
  case "$agent:${1:-}" in
    opencode:run) chat_view=OpenCode ;;
    prime:*) chat_view=Prime ;;
  esac
fi
guest_helper() {
  if [ -n "${KYKEON_RUNTIME_BIN:-}" ]; then
    cp "$here/libexec/aarch64/${2##*/}" "$2"
  else
    zig cc -target aarch64-linux-musl -Os -static -s "-Wl,--image-base=$3" "$1" -o "$2"
  fi
}
if [ -n "$chat_view" ]; then
  guest_helper "$here/scripts/thread/chat-view.c" "$stage/chat-view" 0x400000
  files+=("$stage/chat-view=/usr/bin/chat-view")
fi
if [ "$inbox_tui" = 1 ]; then
  [ -n "$market_inbox" ] && [ "$turn_tui" = 0 ] || { echo "--inbox-tui requires a Market inbox and its own terminal" >&2; exit 2; }
  guest_helper "$here/scripts/inbox-tui.c" "$stage/inbox-tui" 0x400000
  files+=("$stage/inbox-tui=/usr/bin/inbox-tui")
  if [ "$agent" = gremlin ]; then cmd="/usr/bin/mini-soma-effect --market-request"; fi
  cmd="/usr/bin/inbox-tui $cmd"
fi
# Disposable native terminals end at the provider's turn-complete hook.
if [ "$turn_tui" = 1 ]; then
  [ "$logs" != info ] || logs=warning
  logs="$logs,application:info"
  case "$agent" in
    codex)
      set -- -c 'notify=["/usr/bin/turn-tui","done"]' "$@"
      ;;
    claude)
      dumps="$dumps /tmp/kykeon-stop-failure.json"
      set -- --settings '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/usr/bin/turn-tui done"}]}],"StopFailure":[{"hooks":[{"type":"command","command":"cat > /tmp/kykeon-stop-failure.json && /usr/bin/turn-tui failed"}]}]}}' "$@"
      ;;
    *) echo "--turn-tui requires codex or claude" >&2; exit 2 ;;
  esac
  guest_helper "$here/scripts/turn-tui.c" "$stage/turn-tui" 0x400000
  files+=("$stage/turn-tui=/usr/bin/turn-tui")
  cmd="/usr/bin/turn-tui $cmd"
fi
# jj in every image (scripts/jj-payload.py fetch; KYKEON_JJ=0 leaves it out).
# The dummy shell runs it as a guest program and answers `git` with "Use
# `jj` not `git`"; --jj-init makes the workspace a jj repo at boot.
if [ "${KYKEON_JJ:-1}" != 0 ]; then
  files+=("--agent-jj")
  rootfs_packer=$here/scripts/pack-agent-root.py
fi
mkdir -p "$stage/home/agent/work"
# Restricted launches allow named services through /etc/hosts and disable
# upstream DNS. Avoid waiting on a nameserver the egress policy cannot reach.
if [ "$open" = 0 ]; then
  mkdir -p "$stage/offline-etc"
  printf 'hosts: files\n' > "$stage/offline-etc/nsswitch.conf"
  printf 'options timeout:0 attempts:1\n' > "$stage/offline-etc/resolv.conf"
  files=("$stage/offline-etc=/etc" ${files[@]+"${files[@]}"})
fi
if [ -n "$project_rootfs" ]; then files+=("$project_rootfs=/"); fi
if [ "$browser" = 1 ]; then
  files+=("$KYKEON_BROWSER_CONFIG=/etc/kykeon/browser" "$KYKEON_BROWSER_CLIENT=/usr/bin/browser")
  browser_script=${KYKEON_BROWSER_SCRIPT:-$here/../browser-script/target/aarch64-unknown-linux-musl/release/bs}
  if [ -z "${KYKEON_BROWSER_SCRIPT:-}" ] && [ ! -x "$browser_script" ] && [ -f "$here/../browser-script/Makefile" ]; then
    make -C "$here/../browser-script" guest >&2
  fi
  if [ -x "$browser_script" ]; then
    files+=("$browser_script=/usr/bin/bs")
    if [ "$agent" = gremlin ]; then extra_envs="$extra_envs GREMLIN_BROWSER=1"; fi
  elif [ -n "${KYKEON_BROWSER_SCRIPT:-}" ]; then
    echo "agent.sh: missing BrowserScript executable: $browser_script" >&2
    exit 1
  fi
  if [ -n "${KYKEON_BROWSER_PREVIEW:-}" ]; then
    extra_envs="$extra_envs BROWSER_PREVIEW_URL=http://$KYKEON_BROWSER_PREVIEW/"
  fi
fi
if [ "$gizmo_rpc" = 1 ] && { { [ "$agent" != pi ] && [ "$agent" != gremlin ]; } || [ -z "$thread_inbox" ]; }; then
  echo "--gizmo-rpc requires Pi or Gremlin and a thread inbox" >&2; exit 2
fi
if [ -n "$thread_inbox" ]; then
  printf '%s' "$thread_inbox" | grep -Eqx '([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{1,5}' ||
    { echo "invalid thread endpoint" >&2; exit 2; }
  [ -s "$thread_token_file" ] || { echo "missing thread token" >&2; exit 2; }
  if [ "$gizmo_rpc" != 1 ]; then
    python3 "$here/scripts/thread/configure-hook.py" "$stage" "$agent"
    case $agent in
      codex) files+=("$stage/thread-etc/codex=/etc/codex") ;;
      # Interactive Grok gates even guest-home hooks on trust in the checkout.
      grok) set -- --trust "$@" ;;
    esac
  fi
  { printf '%s ' "$thread_inbox"; cat "$thread_token_file"; } >"$stage/thread.conf"
  python3 "$here/scripts/thread/build.py" "$stage/thread"
  mkdir "$stage/thread-bin"
  mv "$stage/thread" "$stage/thread-bin/"
  ln -s thread "$stage/thread-bin/plan"
  if [ "$restricted_mini" = 0 ]; then ln -s thread "$stage/thread-bin/land"; fi
  # Kept workspaces (save) and the orchestrator (agora) are host decisions;
  # the inbox refuses them for an ordinary thread.
  ln -s thread "$stage/thread-bin/save"
  ln -s thread "$stage/thread-bin/agora"
  files+=("$stage/thread.conf=/etc/kykeon/thread" "$stage/thread-bin=/usr/bin")
  if [ "$agent" = sh ] && [ "$#" = 0 ]; then
    guest_helper "$here/scripts/thread/shell.c" "$stage/thread-shell" 0x2000000
    files+=("$stage/thread-shell=/usr/bin/thread-shell")
    cmd=/usr/bin/thread-shell
  fi
  if [ "$gizmo_rpc" = 1 ]; then
    guest_helper "$here/scripts/thread/gizmo-rpc.c" "$stage/thread-bin/gizmo-rpc" 0x3000000
    if [ "$agent" = gremlin ]; then cmd=/usr/bin/mini-soma-effect; fi
    cmd="/usr/bin/gizmo-rpc $cmd"
    keys=""
  elif [ "$agent" != gremlin ]; then
    guest_helper "$here/scripts/thread/input.c" "$stage/thread-bin/thread-input" 0x3000000
    keys=thread-input
  fi
fi
if [ -n "$market_database" ]; then
  [ -s "$market_token_file" ] || { echo "missing market participant capability" >&2; exit 2; }
  printf '%s' "$market_database" | grep -Eqx '([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{1,5}' ||
    { echo "invalid market database endpoint" >&2; exit 2; }
  { printf '%s ' "$market_database"; cat "$market_token_file"; } >"$stage/market-db.conf"
  python3 "$here/scripts/thread/build.py" "$stage/market-agora"
  files+=("$stage/market-db.conf=/etc/kykeon/market-db" "$stage/market-agora=/usr/bin/agora")
fi
if [ -n "$market_inbox" ]; then
  # the guest's market-inbox command reads this (unikernel/lx/pinbox.ml)
  printf '%s' "$market_inbox" | grep -Eqx '([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]{1,5}' ||
    { echo "agent.sh: --market-inbox wants IPv4:PORT, not $market_inbox" >&2; exit 2; }
  [ -r "$inbox_token_file" ] && [ -s "$inbox_token_file" ] ||
    { echo "agent.sh: --market-inbox needs --market-inbox-token-file FILE, a readable file with the agent's inbox token" >&2; exit 2; }
  mkdir -p "$stage/home/agent/.config/market"
  { printf 'url http://%s\ntoken ' "$market_inbox"; head -n1 "$inbox_token_file" | tr -d ' \t\r\n'; printf '\n'; } \
    >"$stage/home/agent/.config/market/inbox"
  chmod 600 "$stage/home/agent/.config/market/inbox"
  # Old kernels implement only the original shell builtin. New kernels
  # resolve market-inbox as a builtin before searching the guest PATH.
  printf '#!/bin/sh\npantheon-inbox "$@"\n' > "$stage/market-inbox"
  chmod 755 "$stage/market-inbox"
  files+=("$stage/market-inbox=/usr/bin/market-inbox")
  # Older guest kernels read the original path.
  mkdir -p "$stage/home/agent/.config/pantheon"
  cp -p "$stage/home/agent/.config/market/inbox" "$stage/home/agent/.config/pantheon/inbox"
fi
if [ -n "$workspace_dir" ]; then
  [ -d "$workspace_dir" ] || { echo "agent.sh: --workspace-dir $workspace_dir is not a directory" >&2; exit 2; }
  case $workspace_dir in *=*) echo "agent.sh: --workspace-dir cannot contain '='" >&2; exit 2 ;; esac
  # copied after /home/agent, so its files land in the workspace as they are
  workspace_files=("$workspace_dir=$workspace_root")
else
  printf '# scratch project\n\nThis directory lives in the unikernel'"'"'s dummy filesystem.\n' >"$stage/home/agent/work/README.md"
  workspace_files=()
fi
rootfs=$run_dir/$agent-run.tar
# Package the disk and register its token with the host environment in which
# the launcher started. The parent can select the VM toolchain concurrently.
(
  unset KYKEON_RECORD_PREFIX
  case "${KYKEON_SHARED_PREFIX:-auto}:$agent" in
    auto:codex|auto:claude|auto:muse|auto:opencode|auto:grok|auto:pi|auto:prime|1:*) export KYKEON_RECORD_PREFIX=1 ;;
  esac
  if [ -n "$profile_token_var" ]; then export "$profile_token_var=$token"; fi
  # shellcheck disable=SC2086
  "$rootfs_packer" "$stage/rootfs.tar" ${files[@]+"${files[@]}"} "$stage/home/agent=/home/agent" ${workspace_files[@]+"${workspace_files[@]}"} >/dev/null
  if [ -n "$profile_token_var" ]; then unset "$profile_token_var"; fi
  # Existing VMs can keep reading the previous inode while a new image is built.
  mv -f "$stage/rootfs.tar" "$rootfs"
  # KYKEON_BROKER_HOME shares the broker of another checkout (its build/
  # directory): a git worktree then adds its run tokens to the broker already
  # serving that port instead of replacing it
  [ "$route" != none ] || exit 0
  broker_home=${KYKEON_BROKER_HOME:-$build}
  mkdir -p "$broker_home"
  tokens=$broker_home/broker.tokens
  : >>"$tokens"
  # Existing brokers need only an identity check. The locked helper rechecks
  # the PID before starting or replacing a broker on a miss.
  broker_running() {
    [ -r "$broker_home/broker.pid" ] && IFS= read -r broker_pid <"$broker_home/broker.pid" || return 1
    case $broker_pid in ''|*[!0-9]*) return 1 ;; esac
    broker_cmd=$(ps -o command= -p "$broker_pid" 2>/dev/null) || return 1
    case "$broker_cmd " in *auth-broker.py*"--tokens $tokens "*) return 0 ;; *) return 1 ;; esac
  }
  broker_running || python3 "$here/broker/ensure-running.py" "$broker_home" "$here/broker/auth-broker.py" "$port" "${gw%.*}.0/24"

  echo "$token $route" >>"$tokens"
) &
prepare_pid=$!
trap 'wait "$prepare_pid" 2>/dev/null || :; rm -rf "$stage"' EXIT

# Pass the original argv separately: the x86 guest reads NUL-delimited vectors
# while the Mirage guest reads its escaped Solo5 command line.
if [ -n "${KYKEON_THREAD_VARIANT:-}" ]; then
  KYKEON_THREAD_ARGV=$(python3 -c 'import json,shlex,sys; print(json.dumps(shlex.split(sys.argv[1])+sys.argv[2:]))' "$cmd" "$@")
  export KYKEON_THREAD_ARGV
fi
# The ARM Prime daemon needs a listening Unix socket. Use its daemonless
# turn for this image; the x86 image receives the original native CLI argv.
if [ -n "$chat_view" ]; then
  if [ "$agent" = prime ]; then cmd="$cmd --print"; fi
  cmd="/usr/bin/chat-view $chat_view $cmd"
fi
# Boot: escape spaces for the solo5 command line
for a in "$@"; do
  case $a in
    ''|*"'"*|*'
'*) cmd="$cmd $(printf '%s' "$a" | sed "s/'/'\\\\''/g; s/^/'/; s/\$/'/")" ;;
    *) cmd="$cmd '$a'" ;;
  esac
done
esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/ /\\ /g; s/"/\\"/g'; }
allow_vmnet="" allow_uk=""
if [ "$open" = 0 ] && [ "$route" != none ]; then allow_vmnet="--allow=$gw/32:$port"; allow_uk="--allow=$gw:$port"; fi
# an agent with no model and no workspace backend reaches nothing at all
if [ "$open" = 0 ] && [ -z "$allow_vmnet" ] && [ -z "$workspace_backend" ] && [ -z "$thread_inbox" ]; then allow_vmnet="--allow=127.0.0.1/32:9"; allow_uk="--allow=127.0.0.1:9"; fi
if [ -n "$workspace_backend" ]; then
  case $workspace_backend in *:*) ;; *) echo 'workspace-backend requires IPv4:port' >&2; exit 2 ;; esac
  [ -n "$workspace_token" ] || { echo 'workspace-backend needs workspace-token' >&2; exit 2; }
  ws_host=${workspace_backend%:*} ws_port=${workspace_backend##*:}
  allow_vmnet="$allow_vmnet --allow=$ws_host/32:$ws_port"
  allow_uk="$allow_uk --allow=$workspace_backend"
fi
if [ -n "$market_database" ] && [ "$market_database" != "$workspace_backend" ] && [ "$open" = 0 ]; then
  allow_vmnet="$allow_vmnet --allow=${market_database%:*}/32:${market_database##*:}"
  allow_uk="$allow_uk --allow=$market_database"
fi
if [ -n "$thread_inbox" ] && [ "$open" = 0 ]; then
  allow_vmnet="$allow_vmnet --allow=${thread_inbox%:*}/32:${thread_inbox##*:}"
  allow_uk="$allow_uk --allow=$thread_inbox"
fi
if [ -n "$market_inbox" ] && [ "$open" = 0 ]; then
  allow_vmnet="$allow_vmnet --allow=${market_inbox%:*}/32:${market_inbox##*:}"
  allow_uk="$allow_uk --allow=$market_inbox"
fi
if [ "$browser" = 1 ] && [ "$open" = 0 ]; then
  allow_vmnet="$allow_vmnet --allow=$KYKEON_BROWSER_SUBNET:$KYKEON_BROWSER_PORT"
  allow_uk="$allow_uk --allow=$KYKEON_BROWSER_SUBNET:$KYKEON_BROWSER_PORT"
fi
if [ "$loopback" = 1 ]; then allow_uk="$allow_uk --allow=127.0.0.1/32"; fi
. "$here/scripts/toolchain.sh"
rows=40 cols=120
if [ -n "${TERM:-}" ]; then
  rows=$(tput lines 2>/dev/null || echo 40); cols=$(tput cols 2>/dev/null || echo 120)
fi
# shellcheck disable=SC2086
# --no-dns: no lookups through the gateway's resolver, which would forward
# them to the internet (the guest finds the broker in its /etc/hosts). Other
# VMs are unreachable already: the allow-list holds only gateway ports.
# (--isolate is not used: vmnet then moves the guest to another subnet,
# away from the gateway the broker listens on.)
dns=""; [ -n "$allow_vmnet" ] && dns=--no-dns
if ! grep -q -- "--no-dns" "$(command -v solo5-vmnet)" 2>/dev/null; then
  echo "agent.sh: solo5-vmnet has no --no-dns (needs solo5 0.13.0+hvf.5 or later); update the switch: $here/scripts/setup-toolchain.sh" >&2
  exit 2
fi
# The guest gets no keyboard input from this terminal (only --keys), so its
# own echo is off while the VM runs: with echo on, the answers a terminal
# (tmux, say) gives to a TUI's queries are echoed over the agent's screen
# as "^[[?1;2;4c" and the like, and never reach the guest anyway.
# Mirage issues one Solo5 read per sector. The rootfs writer pads the archive
# to 32 KiB so a 256 KiB cache fill needs eight reads instead of 512.
tender=${KYKEON_HVT:-solo5-hvt}
if [ -z "${KYKEON_HVT:-}" ] && [ -x "$build/local-solo5/tenders/hvt/solo5-hvt" ]; then
  tender=$build/local-solo5/tenders/hvt/solo5-hvt
fi
if [ -d "/Library/Application Support/Solo5Compute" ]; then
  tender="/Library/Application Support/Solo5Compute/solo5-hvt"
fi
if [ -n "${AGORA_PLACEMENT_FILE:-}" ] && [ -z "${AGORA_COMPUTE_HVT:-}" ] && [ -x "${AGORA_SOURCE:-}/scripts/compute-hvt" ]; then
  # Record the actual local tender lifetime even in a registry without runners.
  export AGORA_DIRECT_TENDER="$tender"
  tender="$AGORA_SOURCE/scripts/compute-hvt"
else
  tender=${AGORA_COMPUTE_HVT:-$tender}
fi
agent_default_mib=4096
if [ "$agent" = gremlin ] && [[ "${KYKEON_IMAGE##*/}" == *-compact.hvt ]]; then
  agent_default_mib=512
fi
guest_mib=${KYKEON_AGENT_MEMORY_MIB:-$agent_default_mib}
if [ "$agent" = sh ]; then guest_mib=${KYKEON_BUILD_MEMORY_MIB:-$guest_mib}; fi
set -- solo5-vmnet $dns $allow_vmnet -- "$tender" "--mem=$guest_mib" --block:rootfs="$rootfs" --block-sector-size:rootfs=32768 -- \
  "${KYKEON_IMAGE:-$here/unikernel/dist/agent.hvt}" --ipv4-only="$ipv4_only" --broker="$gw" $allow_uk \
  --cwd=/home/agent/work --rows="$rows" --cols="$cols" --console="$console" \
  --workspace-backend="$workspace_backend" --workspace-token="$workspace_token" --workspace-root="$workspace_root" \
  --timeout="$timeout" $trace $stdin_null
journal=""
if [ "$agent" = gremlin ] && [ -n "$market_token_file" ]; then
  journal="$(dirname "$market_token_file")/transcript.jsonl"
  set -- "$@" "--env=GREMLIN_MARKET_TRANSCRIPT=1"
fi
for e in $envs $extra_envs; do set -- "$@" "--env=$e"; done
for d in $dumps; do set -- "$@" "--dump=$d"; done
if [ -n "$keys" ]; then keys=$(esc "$keys"); fi
set -- "$@" "--logs=*:$logs" "--cmd=$(esc "$cmd")" "--keys=$keys"
wait "$prepare_pid"
unset SOLO5_HVT_BLOCK_PREFIX SOLO5_HVT_BLOCK_PREFIX_ID
if [ -f "$stage/prefix.identity" ] && IFS= read -r SOLO5_HVT_BLOCK_PREFIX_ID <"$stage/prefix.identity"; then
  SOLO5_HVT_BLOCK_PREFIX=$build/$agent-archive/prefix.tar
  export SOLO5_HVT_BLOCK_PREFIX SOLO5_HVT_BLOCK_PREFIX_ID
fi
if [ -f "$stage/jj-bin/kykeon-no-editor" ]; then
  set -- "$@" "--jj-init=$workspace_root"
fi
rm -rf "$stage"
trap - EXIT
if [ -n "$journal" ]; then
  exec > >(python3 "$here/scripts/gremlin-transcript.py" "$journal" "$market_token_file" "$inbox_token_file") 2>&1
fi
export SOLO5_HVT_READONLY_BLOCK="${SOLO5_HVT_READONLY_BLOCK-rootfs}"
if [ "$console" = raw ] && [ -t 0 ] && saved=$(stty -g 2>/dev/null); then
  stty -echo
  # The VM runs as a child so the terminal can be restored after it. A shell
  # defers its traps while a foreground child runs, so it runs in the
  # background, and a hangup (tmux ending the session), interrupt or
  # terminate goes on to solo5-vmnet, which stops the guest and releases its
  # interface. Without this, a VM outlived its closed terminal.
  "$@" &
  vm=$!
  trap 'kill -TERM "$vm" 2>/dev/null' HUP INT TERM
  while :; do
    status=0; wait "$vm" || status=$?   # set -e: the VM's status is not this script's error
    kill -0 "$vm" 2>/dev/null || break
  done
  stty "$saved" 2>/dev/null
  exit "$status"
fi
exec "$@"
