# Agent validation on the current Solo5 Mac stack

Validated on 2026-11-20, macOS/Apple silicon, with Kykeon's dedicated `kykeon`
opam switch. The unikernel runs directly on Solo5/HVF; no Linux kernel is used.

## Stack

- Kykeon runtime: `eaa8379bec529badcca3bdeb3e0f1af3419cf861`.
- Solo5 Mac umbrella: `bcd5f1183c16d2d27ff361b671454c67cf4ea299`.
- Solo5: `c71546f0c11a47e140eefa2bb2355b8cde6ab809`, package `0.13.0+hvf.4`.
- Mirage: `263caf03fb448553276a2f0e0d282f978bc9fc56`, package `4.11.2+hvf.2`.
- OCaml `5.5.2`, ocaml-solo5 `1.3.4+hvf.2`.

The image declares `USER_MEMORY` at `0x200000`, size `0xbfd00000`, and is
linked at `0xc0000000`. Its SHA-256 is
`1947a33276bba36f325faab82f0fe9e1903c59b5da3165e30685ac6498e296e8`.

## Agent results

Every row passed a real guest version check and a live headless model turn.
Each live turn modified a synthetic file from `alpha` to `beta`, invoked the
fixed `kykeon-proof` action, checkpointed the resulting files, and restored
them into a second guest. The host fixture executes no arbitrary shell commands.

| Agent | Version | Model credential/provider | Version | Tools/action/checkpoint/restore |
| --- | --- | --- | --- | --- |
| Codex | 0.169.0 | Host ChatGPT login | Pass | Pass |
| Claude Code | 2.1.328 | Broker Anthropic credential | Pass | Pass |
| Grok Build | 1.0.89 | Host Grok login | Pass | Pass |
| Muse | 1.4.24 | Meta Model API key | Pass | Pass |
| Pi | 1.5.2 | xAI `grok-4` | Pass | Pass |
| OpenCode | 1.19.6 | xAI `grok-4` | Pass | Pass |
| Prime Agent | 0.10.5 | xAI `grok-4` | Pass | Pass |

The synthetic prompt names the shell operations available inside Kykeon.
In particular, `sed` substitution is unavailable; agents can use native edit
tools, `apply_patch`, or shell `printf` to modify files. Prime runs its real
Python REPL inside the guest.

## Shared runtime checks

- All 30 offline packaging/runtime checks passed.
- The native Linux/ARM64 guest passed stack-map discovery, null/zero positional
  I/O, pipe `ESPIPE`, socket metadata, close-on-exec, and signal-return checks.
- Native socket checks cover 12-byte `SO_PEERCRED`, the creator's credentials
  after fork, short option buffers, and rejection of unsupported options.
- The real Python regression passed dependency imports, asyncio subprocesses,
  descriptor redirections, REPL protocol-v3 state across cells, and shell execution.

The live matrix exposed a Muse regression: a socket-pair option handler added
for CPython returned four bytes for every option, including the 12-byte
`SO_PEERCRED`. Muse asserted on the incorrect length. The handler now returns
the appropriate structure, retains credentials across fork, bounds copies to
the caller's buffer, and rejects unsupported options. The whole live matrix
passed after that fix.

## Reproduce

Install payloads as described in the README and profile documents, then:

```sh
make -C unikernel
python3 test/pi-support.py
python3 test/pi-runtime.py
python3 test/opencode-support.py
python3 test/prime-support.py
test/pi-syscalls.sh
test/prime-python.sh
python3 test/agents-guest.py
python3 test/agents-guest.py --live
```

Successful local matrix reports:

- `build/agent-validation/smoke-1795206523087996000/report.json`.
- `build/agent-validation/live-1795206315910788000/report.json`.

Logs, payloads, capability tokens and generated images remain gitignored.
The live run began before the runtime changes were committed, so its revision
field names the preceding commit; it tested the same runtime/image recorded
above. The final version matrix ran against committed `eaa8379` with a clean
working tree and records the image hash.

## Limits

These results cover the supported headless profiles and the synthetic workspace
protocol. OpenCode's interactive TUI remains unresolved; Prime's interactive
TUI, daemon/attach and ACP modes remain unvalidated. They do not certify Agora
or Pantheon orchestration, arbitrary host commands, every model provider, or
tools outside the staged guest runtime.
