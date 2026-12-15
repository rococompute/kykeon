# OpenCode guest profile

OpenCode **1.19.6**, using the unmodified upstream Linux ARM64 glibc executable,
works in Kykeon's MirageOS guest in **headless `run` mode**. A live xAI `grok-4`
turn passed read/write/edit/bash, a workspace action, checkpointing, and restore
into a second guest. No changes outside Kykeon were made or required for this
path. It uses the same Linux personality fixes and ARM64 runtime as Pi.

The full TUI and `--mini` are **not validated**: startup smoke tests produced a
blank interface (mini eventually printed a keymap warning); Ctrl-C exited with
status 0. Use `run` for now. Terminal/native UI startup needs further diagnosis
inside Kykeon before claiming interactive support. There is no evidence yet
that fixing it requires a Soma or Solo5 change.

## Install and run

```sh
python3 scripts/opencode-payload.py fetch
# Skip this if the Pi runtime has already been installed:
python3 scripts/fetch-pi-runtime.py
python3 scripts/opencode-payload.py check
scripts/agent.sh opencode --console screen --stdin-null --timeout 180 -- \
  run --format json 'Write hello.txt containing hello, read it back, and stop.'
```

The installer pins the [v1.19.6 release](https://github.com/anomalyco/opencode/releases/tag/v1.19.6)
and verifies archive SHA256
`5b68c1f4c5e75b4134e664cc8f36d634d64208d4fcfe5bcf3b48bab699c2dbac`.
It accepts `--archive PATH` for a previously downloaded archive. The glibc
profile needs six libraries, resolved recursively from the Debian ARM64
sysroot; nothing is installed on the host. The installer named
`fetch-pi-runtime.py` is shared and does not require downloading Pi itself.
`check` only inspects ELF/library metadata; it does not certify a guest boot.

Overrides:

| Variable | Default |
|---|---|
| `KYKEON_OPENCODE_PAYLOAD` | `payloads/dl/opencode/1.19.6` |
| `KYKEON_OPENCODE_SYSROOT` | `payloads/dl/pi/runtime` |
| `KYKEON_OPENCODE_PROVIDER` | `xai` |
| `KYKEON_OPENCODE_MODEL` | Provider default below |

| Provider | Broker route | Default model | Live validation |
|---|---|---|---|
| `xai` | `/xai/v1` | `grok-4` | Passed |
| `anthropic` | `/anthropic` | `claude-sonnet-4-6` | Configuration only |
| `openai` | `/openai/v1` | `gpt-5.4` | Configuration only |

The broker must have the provider's API credential. The OpenAI profile uses an
API key, not the host's ChatGPT login. `grok-code-fast-1` returned an upstream
404 with this OpenCode test; choose a model the account can access.

## Runtime boundaries

`agent.sh opencode` stages `/opt/opencode/opencode`, its libraries, and a private
global config under `/home/agent/.config/opencode`. The guest receives only a
fresh `mat_...` broker capability. Real API credentials stay on the host. Its
only default network destination is the broker; an explicit workspace backend
adds that endpoint. The launcher retains the existing run-directory,
workspace/checkpoint, stdin, timeout, dump and console options.

The profile uses `--pure`, disables project config, model catalog downloads,
updates, external plugins, file watching, FFF native search, LSP, formatters,
Git snapshots, sharing, remote search/fetch and delegated subagents. Custom
model entries permit offline startup without fetching the model catalog.
Agora goal threads use a read-only chat pane. It shows the user prompt, the
formatted output from `opencode run`, tool activity, and the assistant reply.
The view keeps the final turn visible after OpenCode exits. This path was
verified in Windows/WSL2 x86_64 and Asahi Linux ARM64 guests.

OpenCode's own standard coding tools remain active; shell commands use
Kykeon's `/bin/sh`, stubs and optional workspace backend (files only; it runs no commands). Installing
OpenCode does not supply compilers, Git, Node, Python or arbitrary host tools.

For headless `run`, the launcher uses foreground JavaScript compilation and garbage
collection and sets `BUN_JSC_thresholdForOptimizeAfterWarmUp=8000`. A launcher
`--env` assignment overrides each setting. [Measured impact](../bench/coding-agents/RESOURCE-USAGE.md#opencode-headless-optimizing-compiler-threshold)

The pinned release's [`run` command](https://github.com/anomalyco/opencode/blob/v1.19.6/packages/opencode/src/cli/cmd/run.ts)
uses an in-process server fetch adapter. It does not require a listening TCP
socket for an ordinary turn. `serve`, web/attach workflows and explicit TUI
network ports are outside this profile: Kykeon's Linux personality currently
returns `EOPNOTSUPP` for `listen`/`accept`. Those modes would require implementing
guest listening sockets, then validating their server and networking paths.
MCP servers, PTY shells, external plugins and multi-agent delegation also need
separate runtime, payload, and capability validation; they are not enabled here.

Workspace checkpoints persist project files, not OpenCode's SQLite session DB
under `~/.local/share/opencode`. A fresh guest can read restored project files;
continuing the same OpenCode session across guests would additionally require
persisting/restoring its data directory.

## Remaining integration work outside Kykeon (not changed)

Direct `scripts/agent.sh opencode ... run ...` needs no Soma, Solo5, Market or
Agora changes. The current Agora orchestration adapter, however, does not yet
select OpenCode automatically:

- `../agora/lib/market.ml`, `participant_pairs`, must accept `opencode` in its
  provider allowlist. It currently also omits `pi`.
- `../agora/core/policy.soma`, `guest_args`, needs an `opencode` case producing
  `run --format json PROMPT` (the existing request-file prompt can be reused),
  plus the corresponding policy test. This is Agora policy written in Soma;
  no Soma compiler/runtime implementation change has been identified.
- Rebuild and exercise the Agora worker with an OpenCode participant, including
  request/reply delivery and checkpoint/action integration. The standalone
  synthetic fixture below validates Kykeon's protocol, not Agora end to end.

The generic `../agora/lib/kykeon.ml` adapter already forwards provider, arguments,
run directory and workspace capabilities. No new workspace wire protocol has
been required. These are observations from the current files; other agents
may be changing those projects.

## Checks

```sh
python3 test/opencode-support.py       # six offline packaging/launcher checks
python3 test/pi-support.py             # shared ELF resolver regression checks
python3 test/pi-runtime.py
python3 test/opencode-guest.py --live --provider xai --model grok-4
```

The live test sends only a fixed synthetic prompt and scratch file contents.
Its workspace fixture supports one fixed synthetic action and never executes
arbitrary host commands. It checks edited bytes and the action marker, then
boots a second shell guest and checks restoration. Reports are retained under
`build/opencode-validation/workspace-*/report.json`.
