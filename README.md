# kykeon

Coding agents are initiated into a world whose inner workings no outsider sees.

Coding-agent CLIs (Claude Code, Codex, Grok Build, Muse, Pi, OpenCode, Prime Agent) running unmodified inside MirageOS
unikernels. The unikernel *is* the machine the agent sees. It loads the
agent's own Linux/aarch64 binary and runs it on a small Linux personality
being migrated from OCaml to Soma: system calls, a filesystem, a terminal,
processes and sockets. The allocator policy, shell lexer/parser, assignment/word
marker handling, quoting/ANSI escapes, substitution/tilde scans, operand encoding,
arithmetic, parameter expansion and glob matching are defined in Soma and extracted into the image;
the remaining personality is still OCaml.
There is no Linux kernel, no node process outside, and no MCP
bridge. Model credentials stay on the host and are lent per request by a
broker.

Status, on macOS/Apple silicon (solo5 hvt on Hypervisor.framework):

| | Codex 0.169 | Claude Code 2.1.328 | Grok Build 1.0.89 | Muse 1.4.24 | Pi 1.5.2 | OpenCode 1.19.6 | Prime Agent 0.10.5 |
|---|---|---|---|---|---|---|---|
| boots, `--version` | yes | yes | yes | yes | yes | yes | yes |
| interactive TUI in the emulated terminal | yes | yes | yes | yes | yes | unresolved (blank) | outside profile |
| model round trip through the broker | yes (ChatGPT login) | yes (`claude setup-token`) | yes (host `grok` login) | yes (Meta Model API key) | yes (xAI API key) | yes (xAI API key) | yes (xAI API key) |
| tool use (shell commands in the dummy fs) | yes | yes | yes | yes | yes | yes (`run`) | yes (Python REPL/shell) |

Tool use means the agent's own shell tool running in the dummy `/bin/sh`:
`ls`, `echo > file`, `cat`, `grep -rn`, `sed -i`, `find -exec`, `set -euo
pipefail` scripts, and [jj](#version-control-jj-not-git) for version control.
Other commands the unikernel lacks are [stubs](#stubs-for-missing-commands).

The [Pi guest profile](docs/PI.md) includes a pinned payload installer and ARM64
runtime staging. Its standard read/write/edit/bash tools, interactive TUI and
checkpoint/restore across guests passed live checks. Pi support requires no
changes to Pantheon, Agora, Soma or Solo5.

The [OpenCode guest profile](docs/OPENCODE.md) supports headless `run` turns,
read/write/edit/bash and workspace checkpoint/restore. Its TUI remains unresolved.
Running it directly needs no changes outside Kykeon; the document lists the
remaining Agora provider-selection and invocation changes without making them.

The [Prime Agent profile](docs/PRIME.md) runs headless turns with a real ARM64
Python REPL. Python edits, shell execution and workspace checkpoint/restore
passed a live check. Its offline payload installer and runtime compatibility
changes are confined to Kykeon; daemon/TUI operation is outside this profile.

## Run an agent

```sh
scripts/agent.sh codex                       # live Codex TUI in this terminal
scripts/agent.sh codex --console screen --timeout 120 -- \
  exec --skip-git-repo-check "Run ls and summarise README.md"
scripts/agent.sh claude --console screen --timeout 120 \
  --keys 'wait ❯;;sleep 2000;;type run ls;;sleep 1500;;key enter;;sleep 60000;;screen'
scripts/agent.sh grok --console screen --timeout 120 -- -p 'Run ls and report'
scripts/agent.sh muse --console screen --timeout 120 -- exec 'Run ls and report'
scripts/agent.sh muse -- --provider echo     # offline; no model needed
KYKEON_PI_PROVIDER=xai KYKEON_PI_MODEL=grok-4 scripts/agent.sh pi \
  --console screen --stdin-null --timeout 180 -- --print 'Write a greeting to hello.txt and read it back.'
scripts/agent.sh opencode --console screen --stdin-null --timeout 180 -- \
  run --format json 'Write a greeting to hello.txt and read it back.'
scripts/agent.sh prime --console screen --stdin-null --timeout 180 -- \
  --print 'Use Python to write a greeting to hello.txt and read it back.'
scripts/agent.sh sh --console screen -- -c 'for f in *; do echo $f; done; git status'
```

`agent.sh` does the whole setup:
- generates a one-run capability token;
- writes the agent's config, with its API base URL pointing at `http://broker.internal:18790/...`
  and its approvals off (the VM is the sandbox): Codex `approval_policy = "never"` with
  `danger-full-access`, Claude `bypassPermissions`, Grok `always-approve`, Muse
  `--approval-mode never --disable-sandbox`;
- builds a rootfs tar with the binary, config and a scratch project;
- starts `broker/auth-broker.py` if needed;
- boots `unikernel/dist/agent.hvt` under `solo5-vmnet`, with egress allowed only to the broker.

`--keys` drives the emulated terminal: `type TEXT`, `key enter|down|esc|...`,
`wait TEXT` (until it is on screen), `sleep MS`, and `screen` (print it).
Type the text and press Enter in separate steps with a sleep between them:
TUIs ignore an Enter that arrives in the same burst as the text.
`--trace` logs every system call and everything written to stderr.
`--stubs FILE` adds stub rules for this run; `--env K=V` passes environment.
`--dump PATH` prints the files under PATH inside the VM when the run ends,
which is how to read an agent's own logs (Muse keeps its session journal
under `/home/agent/.local/share/muse/sessions`).

An optional [workspace backend](docs/WORKSPACE-PROTOCOL.md) lets a caller
store the workspace: its files arrive at boot and go back at exit. It never
runs commands. Everything an agent runs executes in the unikernel, and a
program the image lacks gets "command not found … nothing ran". Kykeon
selects no storage library. `--workspace-dir DIR` instead copies DIR into the
workspace before boot, with nothing coming back (agora's CI runs a bid's
tests this way). `--run-dir DIR` isolates concurrent rootfs staging;
`--stdin-null` selects null initial stdin for noninteractive turns.

## A Pantheon market from inside the VM

`--pantheon-inbox IPv4:PORT --pantheon-token-file FILE` gives the agent its
[Pantheon](https://github.com/rococompute/pantheon) node's inbox: the
inbox's HTTP API (Pantheon's `scripts/inbox-http.py`, listening where VMs
reach it). That one address is added to the egress allow-list, and the token
goes into the image at `~/.config/pantheon/inbox`. The guest's
`pantheon-inbox` command (`unikernel/lx/pinbox.ml`, part of the dummy shell)
talks to the inbox over the unikernel's own network stack. It follows
Pantheon's own `scripts/pantheon-inbox`: `wait`, `reply`, `done`, `skip`,
`list`, `status`, `limited`. `checkout ID` writes a patch request's repository
(`GET /v1/checkout/ID.tar`) to `~/work/ID`, and `done` hands in that
directory's changes as a git diff, so a bid needs no git. Nothing runs on the
host for it. Without these flags, the command says the VM has no inbox.

## Version control: jj, not git

Every image ships [jj](https://github.com/jj-vcs/jj) (Jujutsu) at
`/usr/bin/jj`, the static Linux build pinned by `scripts/jj-payload.py`.
The dummy shell runs it as a real guest process (any ELF in the image
runs the same way): pipes, `$(...)` and exit statuses behave as in bash.

- At boot the workspace becomes a jj repository colocated with git, its
  files committed as "kykeon: the workspace when this run began". `jj st`
  and `jj diff --git` show what the agent changed; `jj commit -m MSG`
  records a step.
- `git ...` answers "Use `jj` not `git`" (status 1), naming the jj command
  for the subcommand used (`git status` → `jj st`, `git diff` → `jj diff
  --git`, `git add` → nothing to stage) and the common equivalents. There is
  no git executable, so `jj git fetch` and `jj git push` do not work; local
  history does.
- jj's config (`~/.config/jj/config.toml`) turns the pager off and names
  no interactive editor: `jj describe` without `-m` says to pass `-m`.
- With an Agora workspace backend, `.jj` and `.git` stay in the guest:
  snapshots sent to the host leave them out and the host's tree keeps them.
- `KYKEON_JJ=0` builds an image without jj (git is then a stub again).
  Without the payload, agent.sh says so and continues without jj.

## Stubs for missing commands

The dummy shell implements the commands agents use most, plus `sh` itself:
`if`/`for`/`while`/`case`, functions, `$(...)`, `$((...))`, globs, `read`,
redirections and heredocs. Anything else (git, node, python3, make, ...)
is a stub. It runs nothing and returns a canned answer, and every call is
appended to `/var/log/kykeon/stubs.log` inside the VM.

- The defaults are honest: without jj in the image, `git` says "not a git repository" (128), and
  other commands say `command not found (kykeon: this unikernel has
  no X; nothing ran)` (127).
- Override them per run with `--stubs FILE`, one rule per line:
  `ARGV PREFIX... => RC | STDOUT | STDERR`. For example,
  `git status => 0 | On branch main\nnothing to commit\n`. The format is
  documented in `unikernel/lx/stubs.ml`.

## What can block you

- **No credential for a provider.** The broker answers 503 and names the
  provider. `scripts/broker-login.py status` shows which ones it has.
  Codex and Grok reuse the host's own logins (`~/.codex/auth.json`,
  `~/.grok/auth.json`). Claude and Meta need `scripts/broker-login.py
  claude|meta`, which a person approves in a browser. See
  [broker/README.md](broker/README.md).
- **Muse needs a Meta Model API key.** A Meta sign-in alone is refused
  (401). Put a key in `build/secrets/meta-api.key` or `$META_API_KEY`;
  [broker/README.md](broker/README.md) says how to mint one. Without a
  key, use `--provider echo`.
- **Payloads missing.** The agent binaries are not in git. Put them under
  `payloads/dl/`:
  - Pi: `python3 scripts/pi-payload.py fetch`, then
    `python3 scripts/fetch-pi-runtime.py`; see [Pi setup](docs/PI.md).
  - OpenCode: `python3 scripts/opencode-payload.py fetch`, then
    `python3 scripts/fetch-pi-runtime.py`; see [OpenCode setup](docs/OPENCODE.md).
  - Prime: `python3 scripts/prime-payload.py fetch`, then
    `python3 scripts/prime-payload.py fetch-runtime`; see [Prime setup](docs/PRIME.md).
  - `codex-aarch64-unknown-linux-musl` and
    `code-mode-host/codex-code-mode-host-aarch64-unknown-linux-musl`, from
    the openai/codex GitHub release (`gh release download rust-v0.169.0`).
  - `claude-linux-arm64-musl`, from Claude Code's release bucket.
  - `grok/grok-1.0.89-linux-aarch64`, from `https://x.ai/cli/`.
  - `muse/muse-1.4.24-aarch64-linux`, from the manifest that
    `https://api.meta.ai/muse-launcher.sh` reads.
  - `alpine/musl/lib/ld-musl-aarch64.so.1`, from Alpine's `musl` apk.
  - jj (every agent): `python3 scripts/jj-payload.py fetch`.
- **Build environment.** `scripts/setup-toolchain.sh` creates the `kykeon`
  opam switch (OCaml 5.5.2 with solo5, ocaml-solo5 and mirage from the
  [rococompute/mirage-mac](https://github.com/rococompute/mirage-mac)
  overlay), and nothing else; run it again to upgrade. It needs
  `brew install llvm lld aarch64-elf-gcc`. Then `make -C unikernel` builds,
  and the scripts take `solo5-hvt` and `solo5-vmnet` from that switch.
  `KYKEON_SWITCH` names another switch with the same packages. The solo5
  must have user memory (0.13.0+hvf.4 or later): its tender maps guest
  memory non-executable except for the region `unikernel/config.ml`
  declares, and an older one refuses the image. Agents also need its
  `solo5-vmnet --no-dns` (0.13.0+hvf.5 or later).
- **Soma allocator.** `make -C unikernel` also needs the current Soma compiler.
  It uses the sibling `../soma/_build/install/default/bin/soma`, or `SOMA`
  when set. The allocator policy is defined in `soma/allocator.soma`, with
  checked properties in `allocator.exp`. Each build checks the proofs and
  audits their assumptions before extracting the OCaml compiler products
  the image links. `mem.ml` retains the existing native memory adapter;
  C libraries are unchanged. Run `make -C unikernel test-soma` for the
  differential and proof-gate checks. See [the migration record](soma/README.md).

## Verify agents

Build with `make -C unikernel`, then run the guest matrix:

```sh
python3 test/agents-guest.py               # all seven versions inside real unikernels
test/pi-syscalls.sh                       # native ARM64 syscall/peer-credential checks
test/prime-python.sh                      # real Python imports, REPL and shell
python3 test/agents-guest.py --live        # real model calls; synthetic files only
```

Pass agent names to select a subset, for example
`python3 test/agents-guest.py codex muse --live`. Live checks use each original
agent's configured provider; Pi, OpenCode and Prime default to xAI `grok-4`
(their existing provider/model environment overrides still apply). The fixture
runs no commands: each agent must edit a file, run a missing command
(`kykeon-proof`, which must fail in the guest without reaching the backend),
checkpoint, and restore the files into a second guest. Logs and JSON reports stay under the gitignored
`build/agent-validation/` directory. Successful smoke rootfs archives are removed
after each profile; use `--keep-images` to retain them for debugging. Reports,
console logs, and failed-profile images remain. A timeout or failed assertion
fails the run.

The offline packaging suites are `python3 test/pi-support.py`,
`python3 test/pi-runtime.py`, `python3 test/opencode-support.py` and
`python3 test/prime-support.py`. OpenCode's interactive TUI and Prime's
daemon/TUI remain outside the validated profiles.

All seven headless profiles passed the version and live workspace matrices on
the current Solo5 Mac stack on 2026-11-20. See the
[validation record](docs/VALIDATION-2026-11-20.md) for stack revisions, checks and limits.

## Layout

- `unikernel/`: the MirageOS unikernel (`config.ml`, `unikernel.ml`) and
  `lx/`, the Linux personality:
  - `kernel.ml`: system calls, processes, signals, epoll, sockets and address spaces.
  - `tty.ml`: termios and a VT100 screen model that answers terminal queries.
  - `shell.ml`: the dummy `/bin/sh`, a small POSIX-ish interpreter; with
    `textutil.ml`, `search.ml` (grep, rg), `sed.ml`, `findx.ml` (find,
    xargs) and `regex.ml`. `make -C unikernel test` runs its cases in `lx/test/`.
  - `workspace.ml`: the optional Agora workspace transport (files only).
  - `stubs.ml`: canned answers for the commands the shell lacks.
  - `vfs.ml`, `tar.ml`: the filesystem, loaded from a tar.
  - `elf.ml`: the ELF loader.
  - `mem.ml`: native adapter for the Soma allocator policy (`soma/allocator.soma`).
  - `lx_stubs.c`: traps, contexts and page tables.
- `broker/auth-broker.py`: the credential-lending proxy.
- `scripts/`: `agent.sh` (run an agent), `broker-login.py` (give the
  broker its own Claude or Meta login), `mkrootfs.sh`, `run.sh`.
- `docs/DESIGN.md`: the design review: options, architecture, terminal,
  async actions, auth, security model, limitations and next steps.

The [boot static-data validation record](docs/VALIDATION-2026-11-26-BOOT-STATIC-DATA.md)
describes the Source-owned boot argument publication and remaining Python emitters.

The [Pinbox binding validation record](docs/VALIDATION-2026-11-26-PINBOX-BINDINGS.md)
covers its Source-owned aliases and the remaining facade composition work.

The [Workspace publication record](docs/VALIDATION-2026-11-26-WORKSPACE-PUBLICATION.md)
covers its complete Source-owned facade and exact public allocation checks.

The [Guest publication validation record](docs/VALIDATION-2026-11-26-GUEST-PUBLICATION.md)
covers its Source-owned facade, complete ABI compatibility and public allocation.

The [TTY publication validation record](docs/VALIDATION-2026-11-26-TTY-PUBLICATION.md)
covers its Source-owned command projections, full API and exact allocation checks.

The [Regex publication validation record](docs/VALIDATION-2026-11-26-REGEX-PUBLICATION.md)
covers its Source-owned types, exception identity and full API/allocation checks.

The [coordinator publication record](docs/VALIDATION-2026-11-26-COORDINATOR-PUBLICATION.md)
covers its complete Source-owned boot wrapper, Mirage types and scope fidelity.

The [Pinbox publication record](docs/VALIDATION-2026-11-26-PINBOX-PUBLICATION.md)
covers its complete Source-owned facade, nested initialization and allocation fidelity.

ELF facade source ownership and compatibility checks:
[ELF publication validation](docs/VALIDATION-2026-11-26-ELF-PUBLICATION.md).

Textutil facade source ownership and compatibility checks:
[Textutil publication validation](docs/VALIDATION-2026-11-26-TEXTUTIL-PUBLICATION.md).

Cmd facade source ownership and compatibility checks:
[Cmd publication validation](docs/VALIDATION-2026-11-26-CMD-PUBLICATION.md).

Sed facade source ownership and compatibility checks:
[Sed publication validation](docs/VALIDATION-2026-11-26-SED-PUBLICATION.md).
