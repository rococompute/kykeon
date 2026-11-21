# Prime Agent guest profile

Prime Agent **0.10.5** runs unmodified inside Kykeon's MirageOS guest in
headless print/JSON mode, with a real **ARM64 CPython 3.11.18** REPL process.
No Prime, Agora, Pantheon, Soma or Solo5 source changes were required.

Validated on 2026-11-19, macOS/Apple silicon, Solo5/HVF:

- Prime and Python version checks.
- All upstream-required Python package imports, including NumPy/SciPy/pandas.
- Real REPL protocol-v3 handshake, variables retained across cells, asyncio
  subprocesses, file reads/writes/edits and Prime's own `await bash(...)` tool.
- A live xAI `grok-4` turn using Python file edits and shell execution.
- A missing command that fails in the guest (no host execution), final checkpoint, and file restoration into
  a second guest.

## Install

From the Kykeon checkout:

```sh
python3 scripts/prime-payload.py fetch
python3 scripts/prime-payload.py fetch-runtime
python3 scripts/prime-payload.py check
```

The payload installer requires host Python 3.12+, `uv`, and an available host
Python interpreter compatible with uv's cross-platform installation. Automatic
host Python downloads are disabled. It installs no host packages: all Linux
wheels go into the private payload, and uv's cache goes under Kykeon's `build/`.
No package installation or bootstrap downloads are needed inside the guest.

The installer pins the [Prime 0.10.5 ARM64 release](https://github.com/PrimeIntellect-ai/prime-agent/releases/tag/v0.10.5)
with SHA256 `8ddee5f1ed1a4443829944117509212f1294abbf0cbed22765f8a6efefaa2516`.
It stages the complete distribution, including the bundled `rlm` Python source,
models, skills, notices and assets. CPython comes from
[python-build-standalone 20261110](https://github.com/astral-sh/python-build-standalone/releases/tag/20261110),
with SHA256 `7e71f26a003949b57757e287f4f4b6689da07e7a229f5bbee7919c19ed77155d`.
Unused `python/share` data is omitted: terminfo contains case-distinct aliases
that loop on a case-insensitive macOS filesystem.

The 49 Python dependency versions are pinned in `scripts/prime-requirements.txt`.
The host installs only binary Linux ARM64 wheels from PyPI. Archive hashes and
the requirements-file hash are recorded in `KYKEON-PAYLOAD.json`; wheel versions
are pinned, but individual wheel hashes are not checked into this repository.
`fetch-runtime` reuses the Debian ARM64 library installer with `libcrypt1` added.
Package bytes are checked against the HTTPS Debian package index. The installer
does not implement Debian's signed Release verification. Preserve its runtime
manifest alongside the payload to reproduce the selected Debian versions.

For archives already downloaded:

```sh
python3 scripts/prime-payload.py fetch \
  --archive /path/to/prime-agent-0.10.5-linux-arm64.tar.gz \
  --python-archive /path/to/cpython-3.11.18-arm64.tar.gz
```

Installers refuse to overwrite existing destinations. `check` inspects ARM64
ELF dependencies and installed Python distribution metadata; it does not
execute the binaries or certify syscall/import compatibility.

## Run

```sh
scripts/agent.sh prime --console screen --stdin-null --timeout 180 -- \
  --print 'Use Python to write hello.txt containing hello and read it back.'
```

`agent.sh prime` selects daemonless JSON mode, no session file, no project
context discovery, no skill/prompt-template discovery, offline startup and no
telemetry. The Python interpreter is supplied through
`PRIME_AGENT_KERNEL_PYTHON`; shell selection is `/bin/sh`. Scientific-library
thread counts are limited to one. Prime's own Python REPL and standard tools
remain active. Its JSON stream can include full session messages; store console
logs accordingly.

| Variable | Default |
|---|---|
| `KYKEON_PRIME_PAYLOAD` | `payloads/dl/prime/0.10.5` |
| `KYKEON_PRIME_SYSROOT` | `payloads/dl/prime/sysroot` |
| `KYKEON_PRIME_PROVIDER` | `xai` |
| `KYKEON_PRIME_MODEL` | Provider default below |

| Provider | Broker route | Default model | Validation |
|---|---|---|---|
| `xai` | `/xai/v1` | `grok-4` | Live tools and persistence passed |
| `anthropic` | `/anthropic` | `claude-sonnet-4-6` | Configuration only |
| `openai` | `/openai/v1` | `gpt-5.4` | Configuration only |

The guest receives only its one-run `mat_...` capability, in a private config
under `/home/agent/.prime/agent`. Provider credentials remain in the host broker.
The OpenAI profile uses an API key, not a ChatGPT subscription. Default egress
is limited to the broker, with the explicit workspace endpoint added when used.
The profile supports the existing run-directory, timeout, stdin, console,
workspace and dump options. A typical rootfs is approximately 490 MiB; its file
contents are loaded lazily, not eagerly copied into guest memory.

## Runtime changes and boundaries

Prime uses daemonless [print/JSON execution](https://github.com/PrimeIntellect-ai/prime-agent/blob/v0.10.5/crates/pa-cli/src/print_runtime.rs)
and a child `python -P -s -m rlm.repl` process over pipes. The required changes
were all inside Kykeon:

- Shared ELF staging resolves `$ORIGIN` in `DT_NEEDED` paths as well as RUNPATH.
- Unnamed Unix socket pairs return socket-name/type/domain metadata, allowing
  CPython's asyncio wakeup sockets to initialize.
- `FIOCLEX`/`FIONCLEX` update descriptor close-on-exec flags, including terminals.
- The dummy shell preserves `exec` descriptor aliases, scopes temporary aliases
  and closes, reads the status gate through its delimiter, and treats
  `/dev/null` as EOF. Prime's real shell wrapper uses those facilities to fence
  output and report completion on a separate socket channel.

The shell remains Kykeon's limited interpreter and optional action backend.
Python is real guest code; installing it does not provide arbitrary host
programs. Regular Python file operations stay in the guest filesystem.
Workspace checkpoints preserve project files; they do not preserve live Python
objects, Prime session/harness state outside the workspace, or the running VM.

The interactive TUI, daemon/attach, ACP, persistent shells, MCP, autonomous
scheduling and subagent behavior have not been validated. No daemon/socket
rewrite was needed for headless turns. Full daemon operation would require
implementing filesystem Unix sockets, listening/accept and named-socket peer credentials
inside Kykeon, then validating the worker/client lifecycle. The current guest
supports socket pairs, not the complete Unix-domain socket API. Keeping a
Prime daemon alive also requires keeping its VM alive.

Unnamed socket pairs expose Linux `SO_PEERCRED` (PID, UID, GID captured at
creation), including after fork. Their socket options respect the caller's
buffer length and reject unsupported options. The shared native regression
covers this contract; Muse also relies on its 12-byte credential result.

Selecting Prime from Agora would separately require provider/invocation and
agent-event mappings there; those are optional orchestration integration,
not prerequisites for running this profile. No external files were changed.

## Checks

```sh
python3 test/prime-support.py          # seven offline checks
python3 test/pi-support.py
python3 test/pi-runtime.py
python3 test/opencode-support.py
test/pi-syscalls.sh                   # real static ARM64 regression guest
test/prime-python.sh                  # real Python/REPL, no model calls
python3 test/prime-guest.py --live      # opt-in real model and workspace test
```

The live fixture exposes only synthetic files and runs no commands: the
missing `kykeon-proof` must fail in the guest without reaching the backend.
Success requires edited bytes, checkpointing and restoration in a second guest.
Reports remain under `build/prime-validation/workspace-*/report.json`.

The shared runtime changes also passed the existing Pi and OpenCode live
synthetic tools/checkpoint/second-guest-restore regressions. All 30 offline
packaging/runtime checks passed, along with the native syscall guest and the
no-model Python/REPL regression.
