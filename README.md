# mirage-agents

Coding-agent CLIs (Claude Code, Codex) running unmodified inside MirageOS
unikernels. The unikernel *is* the machine the agent sees. It loads the
agent's own Linux/aarch64 binary and runs it on a small Linux personality
written in OCaml: system calls, a filesystem, a terminal, processes and
sockets. There is no Linux kernel, no node process outside, and no MCP
bridge. Model credentials stay on the host and are lent per request by a
broker.

Status, on macOS/Apple silicon (solo5 hvt on Hypervisor.framework):

| | Codex 0.169 | Claude Code 2.1.328 |
|---|---|---|
| boots, `--version` | yes | yes |
| interactive TUI in the emulated terminal | yes | yes |
| model round trip through the broker | yes (ChatGPT login) | yes, once the host has a key (see [broker](broker/README.md)) |
| tool use (shell commands in the dummy fs) | yes, via its V8 code-mode host | path works; untested without a key |

Grok Build and Muse are not tried yet; see [docs/DESIGN.md](docs/DESIGN.md#other-agents).

## Run an agent

```sh
scripts/agent.sh codex                       # live Codex TUI in this terminal
scripts/agent.sh codex --console screen --timeout 120 -- \
  exec --skip-git-repo-check "Run ls and summarise README.md"
scripts/agent.sh claude --console screen --timeout 60 \
  --keys 'wait ❯;;key down;;key enter;;type say hi;;key enter;;sleep 15000;;screen'
```

`agent.sh` does the whole setup:
- generates a one-run capability token;
- writes the agent's config, with its API base URL pointing at `http://broker.internal:18790/...`;
- builds a rootfs tar with the binary, config and a scratch project;
- starts `broker/auth-broker.py` if needed;
- boots `unikernel/dist/agent.hvt` under `solo5-vmnet`, with egress allowed only to the broker.

`--keys` drives the emulated terminal: `type TEXT`, `key enter|down|esc|...`,
`wait TEXT` (until it is on screen), `sleep MS`, and `screen` (print it).
`--trace` logs every system call and everything written to stderr.

## What can block you

- **No credential for a provider.** The broker answers 503 and names the
  provider. Give the host one; see [broker/README.md](broker/README.md).
  Codex uses `~/.codex/auth.json` (a ChatGPT login) automatically.
- **Payloads missing.** The agent binaries are not in git. Put them under
  `payloads/dl/`:
  - `codex-aarch64-unknown-linux-musl` and
    `code-mode-host/codex-code-mode-host-aarch64-unknown-linux-musl`, from
    the openai/codex GitHub release (`gh release download rust-v0.169.0`).
  - `claude-linux-arm64-musl`, from Claude Code's release bucket.
  - `alpine/musl/lib/ld-musl-aarch64.so.1`, from Alpine's `musl` apk.
- **Build environment.** The unikernel builds with `make -C unikernel` in
  the `hvf` opam switch, which has solo5 for macOS HVF and mirage 4.
  `solo5-hvt` and `solo5-vmnet` come from the solo5-mac checkout. Treat
  that switch as read-only: no `make depends`, no `opam install` into it.

## Layout

- `unikernel/`: the MirageOS unikernel (`config.ml`, `unikernel.ml`) and
  `lx/`, the Linux personality:
  - `kernel.ml`: system calls, processes, signals, epoll, sockets and address spaces.
  - `tty.ml`: termios and a VT100 screen model that answers terminal queries.
  - `shell.ml`: the dummy `/bin/sh`.
  - `vfs.ml`, `tar.ml`: the filesystem, loaded from a tar.
  - `elf.ml`: the ELF loader.
  - `mem.ml`: guest memory.
  - `lx_stubs.c`: traps, contexts and page tables.
- `broker/auth-broker.py`: the credential-lending proxy.
- `scripts/`: `agent.sh` (run an agent), `mkrootfs.sh`, `run.sh`.
- `docs/DESIGN.md`: the design review: options, architecture, terminal,
  async actions, auth, security model, limitations and next steps.
