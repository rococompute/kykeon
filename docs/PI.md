# Pi guest profile

This profile stages **Pi 1.5.2** inside Kykeon. It changes no Pantheon, Agora,
Soma or Solo5 code. It uses the same Linux personality, emulated terminal,
credential broker and optional workspace backend as the other agent profiles.

**Validated on 2026-11-19, macOS/Apple silicon, Solo5/HVF:** the pinned release
boots and reports `1.5.2`; its interactive TUI renders and exits normally; a real
`grok-code-fast-1` turn through the xAI broker completes Pi's read/write/edit/bash
tools. A second live test checkpoints edited files, delegates a synthetic host
action through the workspace protocol, then restores those files into a second
guest. The tests expose only synthetic scratch data to the model.

Kykeon's Linux personality needed three compatibility fixes: a nonempty
`/proc/self/maps` for glibc stack discovery, positional I/O on null/zero devices,
and a signal-return trampoline when glibc omits `SA_RESTORER` (with signal masks
inherited at clone). An offline native ARM64 regression guest covers these paths.
No Soma or Solo5 change was needed. Version smoke checks for the four existing
agent CLIs also passed after these shared runtime changes.

## Prepare the payload

Run from the Kykeon checkout, in a normal macOS terminal with network access.
Python 3.12+ is required by the archive extraction helpers.

```sh
python3 scripts/pi-payload.py fetch
python3 scripts/fetch-pi-runtime.py
python3 scripts/pi-payload.py check
```

The first command downloads the upstream `pi-linux-arm64.tar.gz` for v1.5.2,
checks its pinned SHA-256, and installs the **whole distribution** under
`payloads/dl/pi/1.5.2/`. It does not run npm or install Pi on the host. To use
an archive downloaded elsewhere:

```sh
python3 scripts/pi-payload.py fetch --archive /path/to/pi-linux-arm64.tar.gz
```

Pi's upstream Linux binary is Bun-compiled with the ordinary Linux target;
its loader/libraries must be supplied as well. `fetch-pi-runtime.py` downloads
the ARM64 `libc6`, `libgcc-s1`, `libstdc++6`, `libatomic1`, `zlib1g` and the
bundled X11 helper's `libxcb1`, `libxau6`, `libxdmcp6`, `libbsd0`, `libmd0` packages
from Debian trixie, checks each package against the index's SHA-256, and
extracts only library trees under `payloads/dl/pi/runtime/`. It runs no package
scripts and installs nothing into the host system. The package index is fetched
over HTTPS; this helper does not implement Debian's signed Release verification.
Selected package versions, URLs and hashes are recorded in `KYKEON-RUNTIME.json`;
the runtime versions follow trixie, while Pi's release/hash are pinned.

Both installers refuse to overwrite an existing destination. Preserve the
payload, runtime and their manifests together to reproduce a particular run.
For an existing **Linux ARM64** sysroot instead, set `KYKEON_PI_SYSROOT` to its
root (containing `lib/` and/or `usr/lib/`). `KYKEON_PI_PAYLOAD` selects a different
directory containing the complete Pi 1.5.2 distribution. These paths are not
host `/lib` or macOS libraries.

The checker reads ELF headers without executing foreign code. It resolves the
interpreter and transitive `DT_NEEDED` dependencies of Pi and the bundled native
helpers, including `$ORIGIN` search paths. Missing/wrong-architecture libraries
fail before the launcher starts the shared broker or adds a capability token.
The checker proves packaging only; it cannot prove syscall compatibility or
discover every library opened later with `dlopen`.

## Run

```sh
scripts/agent.sh pi --console screen --stdin-null --timeout 120 -- --version
scripts/agent.sh pi --console screen --stdin-null --timeout 240 -- \
  --print 'Read README.md, write a short greeting to greeting.txt, then read it back.'
scripts/agent.sh pi --timeout 240                 # interactive terminal
```

The default model is `anthropic/claude-sonnet-4-6`. The broker must have the
appropriate host credential. Model availability is account-dependent; select
another model with `KYKEON_PI_MODEL` or Pi's own `--model` option.

```sh
KYKEON_PI_PROVIDER=openai KYKEON_PI_MODEL=gpt-5.4 \
  scripts/agent.sh pi --console screen --stdin-null --timeout 240 -- \
  --print 'Read README.md and explain this workspace.'
```

| `KYKEON_PI_PROVIDER` | Broker base URL | Default model |
|---|---|---|
| `anthropic` (default) | `/anthropic` | `claude-sonnet-4-6` |
| `openai` | `/openai/v1` | `gpt-5.4` |
| `xai` | `/xai/v1` | `grok-4` |
| `chatgpt` | `/chatgpt` | `gpt-6.1-sol` |

These profiles use Pi's built-in provider implementations and model catalog.
Only the run's `mat_…` capability is written into the guest's `models.json`;
the existing broker supplies the real credential. The OpenAI profile uses the
**OpenAI API key** route.

`chatgpt` runs Pi on the host's ChatGPT subscription, the login codex uses
(`codex login`), through Pi's own `openai-codex` provider. That provider reads
the ChatGPT account id out of its token, a JWT, so for this profile
`agent.sh` makes the run token JWT-shaped: a placeholder account id, with the
`mat_…` capability as the signature. The broker matches the whole string and
replaces both the token and the account id with the host's real ones. Verified
live (2026-11-22): a `--print` task that wrote and ran a script on
`gpt-6.1-sol`.

The grok and Meta subscriptions don't work for Pi, and can't without Pi
posing as another client: both upstreams admit only their own client. Tried
2026-11-22 with Pi's `xai` provider on the broker's `/grok/v1` and its `meta`
provider on `/meta/v1` (same Responses API the grok and muse agents use):
grok's proxy answers 426 "Your Grok CLI version (none) is outdated", and Meta
answers 403 `client_attestation_denied` ("Muse Code subscriptions cover
requests from the Muse Code client only ... use a pay-as-you-go API key for
other clients"). With an `XAI_API_KEY` or `META_API_KEY` on the host, Pi's API
providers are the way.

The Claude subscription does not work for Pi yet. The broker's `anthropic`
route swaps in the host's `claude setup-token` login, but Pi only speaks as a
subscription client when its key starts with `sk-ant-oat`; with a `mat_…`
key it sends API-style requests, which Anthropic refuses for a subscription
token with a bare HTTP 429 (`rate_limit_error`, message "Error") even while
Claude Code agents get answers on the same login. With an Anthropic API key
on the broker the `anthropic` profile is an ordinary API profile. The xAI
profile is validated end to end; the OpenAI API-key profile has offline
configuration coverage only.

Automatic model-catalog/version downloads, telemetry and cache warming are
disabled. The launcher disables extensions (including MCP/codemode), skills,
prompt-template discovery and trust-gated project configuration for this initial
profile. Pi's standard `read`, `write`, `edit` and `bash` tools remain its own.
The shell setting points to `/bin/sh`, which Kykeon implements. Existing VFS and
command-stub behavior is unchanged; real builds/git need the optional workspace
backend. A disabled extension is not evidence that it works inside the guest.
The TUI may warn that `fd` is absent; automatic downloads remain disabled.
The optional find/grep tools, extensions, MCP, images and subscription-specific
transports are not certified by the standard four-tool check.

`--run-dir`, `--workspace-backend`, `--workspace-token`, `--workspace-root`,
`--stubs`, `--dump`, `--trace`, `--keys` and `--stdin-null` work as for the other
profiles. Nothing makes Pi selectable in Agora yet; that is a separate change
outside this scope.

## A home Pi keeps between runs

A guest's rootfs is rebuilt for every run, so Pi's agent directory
(`/home/agent/.pi/agent`, which also holds the run's broker token) starts
empty each time. Only the workspace is kept, through a workspace backend. Set
`KYKEON_PI_HOME` to the workspace root or a directory inside it, and Pi
keeps what it learns there:

```sh
KYKEON_PI_HOME=/home/agent/work/.pi-home scripts/agent.sh pi \
  --workspace-backend HOST:PORT --workspace-token TOKEN
```

| Path in the home | What it is | How Pi gets it |
|---|---|---|
| `MEMORY.md` | notes for the next run | the system prompt tells Pi to read it first and update it before finishing |
| `skills/NAME/SKILL.md` | Agent Skills | `--skill HOME/skills`, loaded at startup |
| `prompts/NAME.md` | prompt templates, used as `/NAME` | `--prompt-template HOME/prompts` |
| `sessions/` | saved sessions, for `/resume` | `--session-dir HOME/sessions` |

The launcher writes `APPEND_SYSTEM.md` into the rootfs agent directory, which
Pi appends to its system prompt: it names these paths and asks Pi to keep
them current and free of secrets. Discovery stays off (`--no-skills`,
`--no-prompt-templates`, `--no-approve`), so the home's paths are the only
skills and templates, and the token never enters the workspace. A skill Pi
writes during a run loads from the next run; within the run it reads the
file. `KYKEON_PI_HOME` outside the workspace root is refused, since nothing
there would be kept. Without a workspace backend the home lasts only one run.

Extensions stay disabled: they are TypeScript that Pi runs in its own
process, and they have not been checked in the guest yet.

`python3 test/pi-guest.py --live --home` checks it end to end: one run writes
a skill and a memory entry, and a fresh VM restored from the checkpoint lists
the skill and recalls the memory.

## Verification

```sh
python3 test/pi-support.py
python3 test/pi-runtime.py
sh test/pi-syscalls.sh
```

The two Python suites provide 17 offline checks using small ELF fixtures and a
substituted VM command. They exercise dependency resolution, sysroot symlinks,
archive checks, credential isolation, launcher arguments, rootfs contents and
network allowances. The shell test uses Zig to compile a small static ARM64
program and boots it in the real unikernel to check the syscall fixes. These
three suites make no model calls.

The opt-in live test boots Pi against an isolated, capability-protected synthetic
workspace service, checks its coding tools and delegated command path, then boots
a shell guest against the same checkpoint. It never executes host commands or
loads a private repository. It requires an existing broker credential and makes
real model calls:

```sh
python3 test/pi-guest.py --live --provider xai --model grok-code-fast-1
```

The successful run's report is retained at
`build/pi-validation/workspace-1795152626106144000/report.json`; version, TUI,
synthetic tool and existing-agent logs are beside it under `build/pi-validation/`.
These artifacts are ignored by Git. The fixture service validates Kykeon's
workspace protocol; it does not certify Agora/Irmin integration or register Pi
with Agora. Use `--trace` to diagnose additional syscall/native-helper gaps.

Upstream: [Pi v1.5.2](https://github.com/earendil-works/pi/releases/tag/v1.5.2),
[release build](https://github.com/earendil-works/pi/blob/v1.5.2/scripts/build-binaries.sh),
[model configuration](https://github.com/earendil-works/pi/blob/v1.5.2/packages/coding-agent/docs/models-configuration.md),
[CLI](https://github.com/earendil-works/pi/blob/v1.5.2/packages/coding-agent/docs/cli.md),
[environment](https://github.com/earendil-works/pi/blob/v1.5.2/packages/coding-agent/docs/environment-variables.md).
