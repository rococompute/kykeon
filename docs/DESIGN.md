# Coding agents inside MirageOS unikernels: design review

## Goal and constraints

Run the standard coding-agent CLIs (Claude Code, Codex, and later Grok
Build and Muse, the ones Pantheon already drives) inside MirageOS
unikernels:

- **Faithfully.** The agent's own binary runs inside the unikernel. No
  node process outside talks to a unikernel over MCP, and there is no
  custom harness.
- **Terminal-driven.** The agents are TUIs, so the unikernel provides the
  terminal and can drive it.
- **Asynchronous.** Commands, network and timers complete later, and the
  agent keeps running in the meantime.
- **Scaffolded.** A dummy filesystem and a dummy shell stand in for the
  host system, and the places where real host actions would go are
  explicit.
- **No secrets inside.** Authentication must not put secrets in the
  unikernel.

## Options considered

1. **A Linux kernel in the VM** (a microVM with an init that runs the agent).
   This is the easiest and most compatible, but the agent no longer runs
   on MirageOS: the unikernel would be a wrapper around Linux. Rejected
   as off-goal.
2. **Port or rewrite the agents as OCaml or Soma programs.** That's a
   custom harness by another name. Rejected.
3. **A Linux personality inside the unikernel** (chosen). The unikernel
   loads the agent's static or musl-dynamic aarch64 ELF and runs it
   directly on the vCPU. It catches each `svc #0` and services it in
   OCaml against MirageOS devices: block for the root filesystem, the
   network stack, and the console. The same idea underlies gVisor's
   Sentry (a user-space Linux ABI), Noah (Linux binaries on the macOS
   hypervisor) and Unikraft's binary-compatibility layer. The agents are
   ordinary Linux programs that use maybe 120 system calls, so a
   personality that covers those runs them unmodified.

## Architecture

```
 host (macOS)                         unikernel (solo5 hvt, aarch64, EL1)
 ───────────                          ────────────────────────────────────────────
 solo5-vmnet ── virtio-net ─────────▶ mirage-tcpip ─┐
   --allow broker only                              │  lx (OCaml)
 auth-broker.py ◀─ http ─────────────── sockets ◀───┤   kernel.ml  syscalls, procs, signals,
   per-run tokens → real creds                      │              epoll, futex, address spaces
 rootfs.tar ── block ───────────────▶ vfs + tar ◀───┤   tty.ml     termios + VT100 screen model
                                                    │   shell.ml   dummy /bin/sh + builtins
 terminal / driver ◀── console ◀──── tty ◀──────────┘   elf.ml     ELF + PT_INTERP loader
                                        ▲
                         svc / faults   │ eret
                                   ┌────┴─────────────────────┐
                                   │ codex / claude (Bun) /   │  unmodified Linux binaries,
                                   │ codex-code-mode-host (V8)│  running at EL1t
                                   └──────────────────────────┘
```

### Executing the guest

`lx_stubs.c` installs its own exception vectors. The vectors for traps
taken from EL1 with SP0 catch the guest's `svc` and its faults. The
vectors for traps taken with SPx forward to solo5's original table. The
guest runs at EL1t on its own stack (SP_EL0):

- `lx_enter` saves the host's callee-saved state and returns into the
  guest with `eret`.
- A trap saves the guest's full context (x0-x30, sp, pc, pstate, tpidr,
  fpcr/fpsr, q0-q31, esr, far) and returns to OCaml, coroutine-style.
- Each guest thread is an Lwt thread looping enter → handle trap → enter.

The unikernel is linked at 3 GiB (`~text_start` in `config.ml`), so that
guest programs get the low 3 GiB, which `config.ml` declares as solo5 user
memory (`~user_memory`): solo5-hvt maps the rest of guest memory
non-executable, and grants execution there and in the unikernel's own code
only. Codex is ET_EXEC at 4 MiB. Claude (Bun) is ET_EXEC at 2 MiB and needs
musl's dynamic loader, which is loaded through PT_INTERP.

### Asynchronous actions

A blocking system call is an Lwt promise:
- read on a pipe, socket or tty;
- `epoll_pwait`, futex wait or `nanosleep`;
- `wait4`, `connect`.

The calling guest thread waits on its promise while every other guest
thread, the network stack and the terminal driver keep running. That is
the async model in the brief: the agent's event loop (tokio, Bun/JSC)
sees ordinary non-blocking fds and readiness. A deliverable signal
interrupts a blocked call with EINTR, which JSC's thread suspension
(SIGPWR) relies on. Scheduling is cooperative at syscall granularity: a
thread yields after a blocking call or every 256 syscalls.

Host-side actions plug in at one point. The dummy shell runs builtins
itself, and any command it doesn't know goes to `Kernel.action_hook`, an
async callback `argv -> stdin -> (status, stdout, stderr) Lwt.t`. That is
where a broker that performs real actions (git, package installs, tests
on a build VM) attaches. No such broker exists yet. Without one, unknown
commands exit 127, and `git` exits 128 ("not a git repository").

### The terminal

`tty.ml` is the agent's controlling terminal:
- termios, with canonical and raw line disciplines;
- window size;
- a VT100/xterm screen model: grid, alternate screen, scroll regions, and
  CSI/OSC/DCS parsing.

TUIs probe their terminal, so the model answers those probes as a real
terminal would: cursor position (DSR/CPR), DA1/DA2, foreground/background
colours (OSC 10/11/4), XTVERSION, DECRQM and window ops. The boot
argument `--keys` is a small driver over this screen: `type`, `key`,
`wait TEXT`, `sleep`, `screen`. It's how the tests above run the TUIs
headlessly. `--console=raw` instead passes the agent's output straight
to the host terminal.

### Filesystem and shell

The root filesystem is a pax tar on a solo5 block device. Files are read
lazily from disk, and writes go to memory, so the dummy filesystem
starts from the tar and diverges per run. `/dev`, `/proc/self`,
`/etc/{passwd,hosts,resolv.conf}` and `/bin`, `/usr/bin` are synthesized.

`/bin/sh` (and `bash`) is `shell.ml`, a small interpreter:
- quoting, expansions done at run time (`$VAR`, `${VAR:-x}`, `$?`, `$@`,
  `$(...)`, backticks, `$((...))`), word splitting and globs;
- `if`/`elif`/`else`, `for`, `while`/`until`, `case`, `{ }`, `( )`,
  functions, `&&`, `||`, `!`, pipes, redirections (also on compound
  commands), heredocs, `<<<`, `read`, `set --`, `shift`, `exit`, `[[ ]]`
  and `(( ))`. Agents source their own shell scripts: Claude Code's shell
  snapshot defines functions with `for` and `case` inside them;
- the builtins agents reach for first: `ls`, `cat`, `head`, `tail`,
  `grep`/`rg`, `sed -n`, `find`, `wc`, `printf`, `mkdir`, `cp`, `mv`,
  `rm` and so on;
- Codex's `apply_patch` format;
- shims for the agents' tool wrappers that use bash beyond this (Grok
  Build reads its command from fd 5).

Programs the unikernel lacks are **stubs** (`stubs.ml`, the default
`Kernel.action_hook`). A stub runs nothing and answers from a rule table:
the defaults below, then `/etc/kykeon/stubs` (`agent.sh --stubs FILE`).
Each call is logged to `/var/log/kykeon/stubs.log`. Without a matching rule
the stub says "command not found (... nothing ran)", so an agent learns the
truth instead of a fake success. `git` answers "not a git repository".

### Network

The unikernel brings up a mirage-tcpip stack (DHCP on vmnet). Guest
sockets map onto it:
- TCP flows, with non-blocking connect (EINPROGRESS → SO_ERROR) and a
  reader feeding readiness;
- UDP, for the guest's own DNS (musl reads `/etc/resolv.conf`).

An egress allow-list (`--allow IP[:PORT]`) is enforced at `connect` and
`sendto` inside the unikernel, and again by `solo5-vmnet --allow` on the
host.

Guest-local TCP (127.0.0.1) never leaves the unikernel. `--forward=PORT`
(repeatable) is the one way in: the stack listens on PORT of the guest's
DHCP address, and the kernel connects each accepted flow to the guest's own
listener on 127.0.0.1:PORT, as a local client would, then copies bytes both
ways. The boot log names each forwarded port, and the guest's address is in
its `Lease obtained! IP:` line. A port nothing listens on yet refuses the
connection; the client retries. Replies go back to the host, so with an
`--allow` list the host's `solo5-vmnet --allow` must admit them.

### Address spaces

Running several programs in one guest address space works until two
programs need the same addresses. The agents hit that immediately:

- `claude` re-executes itself as its embedded ripgrep. A second copy of an
  ET_EXEC image would land on top of the first.
- Codex runs every tool call in `codex-code-mode-host`, a V8 isolate. It
  is another ET_EXEC at 4 MiB, and V8 reserves a sandbox of hundreds of
  GiB of virtual address space.
- Codex spawns that host with a plain `fork`. A child running in its
  parent's memory runs musl's fork-child bookkeeping on the parent's
  globals and corrupts a multithreaded parent.

The guest runs at EL1, so the personality builds page tables (4 KiB
granule, 40-bit VA, like solo5's identity map) and switches TTBR0 around
guest entry for processes that need their own view:

- **Second instance of the same file.** Read-only segments are shared.
  The writable range is remapped to private frames. Image spans are
  refcounted, so the first instance's exit can't free pages the second
  one uses.
- **Overlapping image of a different file.** The whole image span is
  mapped privately, and the free holes of the span are held for the
  process.
- **High memory.** Big or PROT_NONE reservations get addresses above
  8 GiB. Frames are mapped on first touch: a translation fault, or a
  kernel-side access. MAP_FIXED, munmap and MADV_DONTNEED drop frames.
- **Fork.** A fork child sees guest memory read-only and gets a page copy
  on its first write (copy-on-write for the child only). A parent with a
  private window (a fixed-address image remapped because another program
  holds its addresses) also lends the child a copy of that window, taken at
  fork and writable in the child's table; the window is translated, never
  paged.

The personality itself always runs on solo5's table. It translates the
current process's pointers explicitly (`Guest.tr`), and the current
process is carried in Lwt's implicit storage, so a system call that
blocks and resumes later still reads and writes the right process.
Futexes are keyed by physical address.

### Host memory

A guest's cost on the host is the tender's footprint: the guest pages it
has touched. Two tender features (solo5 `user-memory-map`) keep that down:

- **Shared program pages.** A large read of the rootfs view into user
  memory (an ELF segment, a file mmap) asks the tender to back its
  16 KiB-aligned middle with copy-on-write pages of the rootfs file
  (`HVT_HYPERCALL_USER_MEMORY_MAP`). The bytes are the same as a copy;
  a write gets a private page. Unwritten pages stay in the host's file
  cache, shared by every guest whose rootfs comes from the same prefix,
  and out of each tender's footprint. `mkrootfs.sh` starts files of
  256 KiB or more on 16 KiB boundaries (`scripts/align-tar.py`) so their
  pages line up. Idle TUIs went from 330 to 54 MB (Codex), 937 to 183 MB
  (Claude) and 218 to 101 MB (Pi).
- **Freed memory goes back.** Releasing 1 MiB or more of guest memory
  asks the tender for fresh anonymous pages in its place
  (`lx_release_pages`; MADV_ZERO alone keeps pages resident). It never
  writes the range itself: the allocator zeroes it again on reuse, and a
  memset fallback would make never-touched pages resident (a build against
  the opam switch's older ABI header did, tripling mini-soma-agent). A process that dirtied 320 MiB and exited used to leave the
  guest at 279 MB; it now returns to 22 MB. The early zero makes the
  fork deviation above a little sharper: a fork child that hasn't
  exec'd reads zeros, not stale data, from memory its parent freed.

Tenders without these features keep the old copies, and guests still
work.

## Authentication

The goal: agents authenticate as the host user, and no credential ever
exists inside a unikernel.

- **Agents point at a broker.** Claude uses `ANTHROPIC_BASE_URL` and
  `ANTHROPIC_AUTH_TOKEN` in `~/.claude/settings.json`. Codex uses a
  `model_providers.mirage` with `base_url` and a bearer token in
  `~/.codex/config.toml`. Both are generated per run.
- **The broker (`broker/auth-broker.py`) runs on the host.** It swaps the
  run's capability token for the host's credential, then streams the
  request upstream. For Codex that is the ChatGPT login from
  `~/.codex/auth.json`, read per request, so Codex's own refresh on the
  host keeps it valid. For Claude it is `ANTHROPIC_API_KEY` or a
  `claude setup-token` OAuth token, which `scripts/broker-login.py claude`
  captures into `build/secrets/`. Grok Build takes its token from an
  auth-provider command (`cat` of a file holding the run's token) and
  sends requests to `/grok`, where the broker uses the host's `grok`
  login. Muse sends `META_API_KEY` (the run's token) to `/meta`.
- **Egress is limited to the broker.** A stolen token is useless outside
  the vmnet network and dies when it's removed from the token file.
- **Not done yet:**
  - token expiry and scoping (per model, per budget);
  - refreshing OAuth tokens in the broker itself;
  - provider-side audit by tagging requests with a run id;
  - minting a Meta Model API key from a Meta sign-in (waiting on the
    account owner's decision; until then Muse needs a key on the host).

## Security model, honestly

- **The hypervisor is the isolation boundary.** The unikernel, agent and
  personality together are one VM, and that VM can reach only what
  solo5's devices and vmnet's allow-list give it.
- **Inside, the agent is not isolated from the personality.** The agent
  runs at EL1 and could, in principle, write unikernel memory or system
  registers, TTBR0 included. That's fine for running a trusted agent
  binary. It isn't a sandbox against a malicious one. The fix is to run
  the guest at EL0: the page tables now exist, and the unikernel would
  be mapped privileged-only, with traps arriving from the lower-EL
  vectors. That's the natural next hardening step.
- **No secrets in the VM**, as described above. The rootfs holds only a
  revocable capability token.

## Limitations

- **No preemption.** solo5's hvt tender keeps the vtimer masked, so a
  guest that spins without system calls stalls the VM. The fix is a small
  tender change: inject the timer interrupt and handle IRQs in the
  vectors to preempt at EL1t. That's for a solo5 branch, not this repo.
- **Single vCPU.** Guest threads interleave at system calls.
- **Fork deviations.** A fork child gets its own copy of each page when it
  first writes it (low memory) or first touches it (high memory). So it
  sees its parent's later writes to pages it hasn't copied. That's
  harmless for fork-then-exec, which is all the agents do. Its own writes
  never reach the parent. That matters: Rust sets `environ` in the child
  before exec, and when that write leaked, Muse's other threads read a
  freed array. A parent with a private remap of a fixed image forks the
  same way, with its window copied at fork. Only a fork child that forks
  again before exec, or a fork with no memory left for the window copy,
  still runs vfork-style, saving and restoring the stack and window
  around the wait. vfork and posix_spawn are exact.
- **Unimplemented syscalls** return ENOSYS, and the agents cope:
  `inotify_init1` (26), `membarrier` (283), `copy_file_range` (285),
  `pidfd_open` (434), `clone3`, listening sockets, IPv6 except
  v4-mapped addresses. `AF_UNIX` sockets return EAFNOSUPPORT, so Muse
  warns that local session messaging is unavailable, and continues.
- **Signals between processes** are minimal: SIGCHLD reaches a parent with
  a handler (Bun reaps children from it), and fatal signals to another
  process terminate it. Other cross-process handlers don't run.
- **TLB cost.** Processes with their own page table flush the TLB on every
  switch. That affects only the helper processes, never the main agent,
  which stays on the identity map.

## Other agents

- **Grok Build** (static Rust) runs end to end, tools included. It needed
  `auth_provider_command` for login (its `auth.json` is tied to the
  host), `GROK_CLI_CHAT_PROXY_BASE_URL` for the broker, and a shim for its
  bash wrapper.
- **Muse** (static Rust) runs end to end, tools included, in the TUI and
  in `exec`. It needed:
  - `rt_sigprocmask` to answer EFAULT/EINVAL for an invalid `how`
    (libunwind probes readable addresses that way);
  - a zoneinfo file;
  - `--trust-workspace`;
  - `--disable-sandbox`, since its own sandbox runs a local network proxy
    that needs a listening socket, and the VM is the sandbox anyway;
  - copy-on-write fork children for processes with high memory (below);
  - a Meta Model API key on the host.

  Muse also looks up `api.meta.ai` directly, for something outside its
  endpoint settings. The lookup fails (egress reaches only the broker),
  and Muse carries on.
- Any other Linux/aarch64 binary that's static or links musl goes into the
  rootfs the same way. A glibc-linked one needs glibc's loader and libs.
- **Expect the same class of issues** Claude and Codex surfaced:
  - self re-exec (handled);
  - V8 or JSC memory reservations (handled);
  - fork from threads (handled);
  - terminal probes (handled);
  - a missing syscall or ioctl. `--trace` shows the first ENOSYS.

## Where Soma could help

Soma builds MirageOS unikernels from programs with checked expectations,
which fits the parts of this system that are policy rather than plumbing:

- **The egress and credential policy.** Write the allow-list and the
  broker's routing rules as a Soma program, with theorems in `.exp` such
  as "every connect target is the broker" or "a token never leaves the
  broker". Then build it into the unikernel or a sidecar unikernel that
  replaces the Python broker.
- **The action broker.** Unknown dummy-shell commands become typed
  requests (`git clone URL`, `cargo test`). A Soma program checks them
  against a policy and performs them in a build VM, with gradual types
  because commands start as `Any`.
- **The Linux personality.** Soma now has native words, mutable buffers and
  cells, async tasks/signals, task-local context, and direct native bindings.
  The OCaml policies can move into Soma while C/assembly remains unchanged.
  The production allocator is the first slice: Soma computes transitions
  and zeroing plans, and the existing native adapter applies them. Checked
  policy properties and behavioral parity are separate requirements; the
  full coding-agent image is not yet formally verified. The migration scope,
  proof assumptions and build gate are recorded in [soma/README.md](../soma/README.md).

## Pantheon integration (proposed)

Pantheon already drives these CLIs through their terminals. A Pantheon
backend would:
- build the rootfs per task: binary, config, project tar;
- start the broker and `solo5-vmnet`;
- attach Pantheon's terminal driver to the unikernel console
  (`--console=raw`), or use `--keys` for scripted turns.

The dummy filesystem would be replaced by the task's project, either a
tar in, or a writable block device read back afterwards.

## Next steps

1. **Run the guest at EL0.** This makes the personality a real sandbox
   boundary.
2. **Preemption.** Needs a solo5 tender change for vtimer IRQ injection.
3. **An action broker for host commands.** Today `Kernel.action_hook` is
   the stub table. Replace rules with a policy-checked host service,
   starting with git and builds.
4. **A persistent workspace.** Write file changes back to a block device
   or tar on exit, so a task's result leaves the unikernel.
5. **Listening sockets and `AF_UNIX`.** Muse's own sandbox and session
   messaging need them, and so will dev servers.
6. **Smaller gaps:** inotify (Claude watches its settings), pidfd_open,
   and `membarrier` as a no-op on one vCPU.
