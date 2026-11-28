# Enabling Kykeon agents to work with TypeScript projects

Status: implementation plan and handoff, 2026-11-28. No TypeScript runtime
integration is implemented by this document.

Branch: `typescript-projects-plan`, based on the newly published `main`.
Audience: the coding agent working on the Zucc Mac mini running Asahi Linux.
The human can communicate with that agent directly; do not depend on Tailscale,
SSH from the Mac, or physical access to the machine.

This work replaces the previous verification-gap objective as the next task.
Those notes remain background evidence, not a request to continue that sweep.

## 1. Intended result

A Kykeon agent should be able to take a TypeScript repository, inspect and edit
it, run its actual type checker and build commands, execute its tests, fix a
failure, and return durable source changes. Commands must execute inside the
Kykeon guest. A host command runner behind a shell tool does not satisfy this.

The first supported project class is a Node application/library with ordinary
TypeScript, CommonJS or ESM, a pinned npm lockfile, and dependencies without
native addons or mandatory installation hooks. Start with a typed calculator,
then a fixture with a real locked dependency. This is an initial compatibility
class, not a claim that every TypeScript project works.

The deliverable includes a support matrix. Explicitly distinguish:

1. Node execution and JavaScript standard-library support.
2. Type checking, JavaScript emission, and test execution.
3. Dependency installation/restoration and package scripts.
4. The current TypeScript native compiler, which adds another guest runtime.
5. Later ecosystem features: native addons, bundlers with native executables,
   installation hooks, watchers, development servers, and other package managers.

Do not report completion from `node --version`, successful parsing of a `.ts`
file, a host-only test, or an agent saying that it ran tests.

## 2. Published starting point

Completed work was fast-forwarded and pushed before creating this branch:

| Repository | Default branch | Published commit |
| --- | --- | --- |
| `rococompute/soma` | `gradual` | `e6f5e6c65f90435f3aef21ff41be1092b7cf5393` |
| `rococompute/kykeon` | `main` | `19c926ac688bd0ef26d53a0065a14d75739c0951` |

The Mac's `solo5-mac` checkout was clean at
`46db5672beba23a8396263ac344439b470a53c76` in
`rococompute/mirage-mac`; no Solo5 changes were merged for this handoff.

The reviewed verification work included a passing full build/audit, unchanged
generated runtime products for the final proof-only changes, and passing native
and bytecode ELF/lifecycle regression checks. These are historical checks of
that work, not Linux or TypeScript acceptance results. Recreate relevant checks
on Zucc and record fresh logs rather than relying on ignored Mac build output.
The installed Mac image was not rebuilt, replaced, or restarted for this plan;
it should not be assumed to contain every newly published source change.

Preserve existing uncommitted work and worktrees. Fetch the current defaults
before implementation; these commits are a reproducible baseline, not permission
to discard work that shipped afterward. Keep `origin` on the Rococompute repos
and retain originating/upstream-source remotes under the existing `stage11`
convention where applicable.

## 3. What exists, and what still needs to be established

| Area | Evidence in the current tree | Consequence for this plan |
| --- | --- | --- |
| Command execution | [Shell routing](../soma/shell_execution.soma) and [command policy](../soma/shell_command.soma) execute compatible staged guest programs as well as builtins. Missing commands fail honestly. | The shell subset is not the architectural ceiling; stage a real toolchain and implement its missing guest semantics. |
| Existing language runtime | [Prime](PRIME.md) runs real CPython with child processes in its own profile. [Pi](PI.md) and [OpenCode](OPENCODE.md) stage Bun-based agent payloads. | Reuse payload patterns. An interpreter in one profile, or an embedded agent runtime, does not make `node`, npm, or Bun available to every workspace. |
| ELF payloads | [linux_payload.py](../scripts/linux_payload.py) resolves ELF interpreter/shared-library dependencies for Linux AArch64 payloads. Existing [Prime](../scripts/prime-payload.py) and [Pi](../scripts/pi-payload.py) packaging use this machinery. | Extend the established payload mechanism instead of inventing hardcoded glibc paths. |
| Runner | [agent.sh](../scripts/agent.sh) stages provider-specific payloads and workspaces. [run.sh](../scripts/run.sh) uses a Mac-oriented tender/network path. | A reusable project toolchain layer and a validated Linux launch path are work to do. There is no existing generic `--toolchain typescript` option. |
| VM/process behavior | [Design](DESIGN.md) describes cooperative guest threads, process address spaces, and remaining personality limitations. | Node/libuv/V8 and the native TypeScript compiler need probes; do not infer compatibility from syscall names or another agent ELF booting. |
| Workspace durability | [Workspace protocol](WORKSPACE-PROTOCOL.md) permits regular files/directories only: 4096 entries, 8 MiB per file, 48 MiB total. | Typical `node_modules`, caches, symlinks and toolchain binaries cannot simply be checkpointed as an ordinary repository tree. |
| Network | Workspace endpoints require scoped guest and tender allowances. | npm registry access is not automatically available. Start offline with pinned artifacts. |

The current [syscall dispatch](../soma/kernel_syscall.soma) includes memory,
threads, futexes, events and filesystem operations, but dispatch presence is not
proof of complete Linux behavior. For example, `clone3` and `rseq` currently
return `ENOSYS`; the path for syscall 226 must be evaluated for its actual
protection/cache behavior. Trace the selected runtime's requests and fallbacks.

The [guest address-space policy](../soma/guest_memory.soma) uses a high region
starting at 8 GiB with a 1 TiB upper bound. Existing V8 use in the code-mode host
is useful evidence, not proof that standalone Node's reservations, JIT, Wasm,
guard pages and allocator assumptions work. The deferred high-mapping cursor
wrap described in [verification progress](VERIFICATION-GAPS-PROGRESS.md) remains
a known concern. If a real toolchain probe encounters it, address that observed
case with checked arithmetic and regression coverage; do not resume the entire
old proof roadmap or pretend an invalid allocation succeeded.

## 4. Toolchain choices and boundaries

Use a standalone Linux ARM64 Node distribution as the first runtime candidate.
At the planning date, Node 26 and 24 are LTS lines; select an exact supported
patch and artifact after inspecting the release's requirements and dependencies.
Prefer 26 initially, with 24 as a separately recorded comparison if needed.
Do not use an EOL runtime simply because it is easier to boot. Sources:
[Node release schedule](https://nodejs.org/en/about/previous-releases),
[current build requirements](https://github.com/nodejs/node/blob/main/BUILDING.md),
[24.x build requirements](https://github.com/nodejs/node/blob/v24.x/BUILDING.md).

There are two compiler lanes:

- **Bootstrap JavaScript compiler:** identify and pin a published TypeScript 6.x
  distribution whose actual compiler entrypoint is JavaScript. Inspect the
  artifact rather than assuming a filename or inventing a patch version.
  This isolates Node support from a second native runtime. A legacy 5.9 fixture
  may help diagnose differences, but is not the final compatibility target.
- **Current compiler:** the npm registry currently reports TypeScript **7.0.2**
  with platform packages including `@typescript/typescript-linux-arm64`.
  Its native compiler is a separate executable/runtime compatibility task,
  not merely another JavaScript file under Node. Resolve the launcher, optional
  package and actual ELF together, and test them inside Kykeon. This lane is
  required before claiming current TypeScript support. Source:
  [published TypeScript package metadata](https://registry.npmjs.org/typescript/latest).

Pin Node, npm, both compiler distributions, platform payloads, fixture lockfiles
and integrity hashes in a toolchain manifest. Registry `latest` is research input,
not an implementation dependency. Record artifact URLs, hashes, runtime ABI,
libc requirements, license information and extraction layout. No artifact in this
plan has yet been downloaded and validated as a Kykeon TypeScript payload.

Node's built-in TypeScript stripping does not type-check or apply `tsconfig`,
and does not support TSX. Its current implementation also needs Wasm support.
It cannot replace `tsc` acceptance. See
[Node TypeScript support](https://nodejs.org/dist/latest/docs/api/typescript.html).
Likewise, [`--jitless`](https://nodejs.org/docs/latest/api/cli.html#--jitless) is a
diagnostic configuration, not a silent replacement for ordinary Node support.

Keep existing agents and providers. A project toolchain is an additional layer
available to their shell tools, not a new provider named “typescript.” Do not
assume that Bun embedded in an agent supplies a standalone project runtime.

## 5. Implementation stages and gates

### M0 — Establish the Linux baseline and pin the experiment

1. Inspect Zucc's existing checkout and handoff notes. `/home/zucc/rococompute`
   is a historical path, not a verified current location. Record `uname -sm`,
   distribution, host page size, compiler versions, available opam switches,
   `/dev/kvm` availability/permissions and current repo SHAs/status.
2. Fetch Rococompute defaults; preserve local work before moving branches.
   Read this branch, then create an implementation branch from current `main`.
   Keep the planning branch reviewable rather than mixing experiments into it.
3. Inspect the existing Linux build/runner before changing it. The current
   [setup script](../scripts/setup-toolchain.sh) requires Darwin ARM64 and
   Homebrew: **do not run it unmodified on Asahi**. The Soma compiler switch and
   Kykeon runtime switch are distinct. Do not copy Mac `_opam`, `_build`, proof
   artifacts or native plugins and call them a Linux build.
4. Validate an existing small Kykeon guest on the Linux tender, then one existing
   agent/profile. The Solo5 tree contains AArch64 KVM code; that does not establish
   that Kykeon's USER_MEMORY extensions work on this host. Check guest 4 KiB page
   assumptions against host page size, ELF memory notes, mappings/traps, cache
   maintenance and vCPU configuration. Preserve remote access; no speculative
   reboots or network reconfiguration.
5. Separate Mac `solo5-vmnet` assumptions from a Linux transport. Reuse a working
   Zucc route if one exists; do not copy the Mac gateway address. Inspect
   [mkrootfs.sh](../scripts/mkrootfs.sh) for macOS/bsdtar flags before using GNU tar.
6. Select/pin artifacts and create the manifest described above. Compare each
   selected ELF's real closure against the guest, not an advertised kernel version.

Gate: a recorded baseline guest boot on Zucc, a reproducible isolated build/run
recipe, and a pinned manifest. If the VM lane is blocked, report the exact blocker;
continue host-side manifest and differential-fixture work without counting it as
guest success. Keep the existing working Mac/Linux stack intact.

### M1 — Add an immutable, composable toolchain payload

Stage the selected runtime under a versioned path outside the checkpoint root,
for example `/opt/kykeon/typescript/<toolchain-id>`. That path and any new runner
option are **proposals**, not existing interfaces. Include the real Node ELF,
loader/library closure, npm CLI tree, compiler payloads and necessary data
(certificates, ICU data or other files as required by the chosen distribution).

Reuse ELF validation in `linux_payload.py`. Preserve permissions, relative
symlinks and launch scripts; prove `/usr/bin/env node` and executable lookup work.
Set deterministic PATH/HOME/cache locations, prevent collisions with provider
files, and keep credentials out of distributable payloads. The manifest must
identify the exact closure, not just a top-level archive checksum.

Gate: any supported provider can be staged with the same toolchain identity;
a model-free shell launch finds the intended executable and reports its version
from inside the guest. Missing/corrupt payloads fail clearly before the task.

### M2 — Make real Node behavior work before involving an agent

Run a small probe suite under ordinary Node, recording syscall arguments,
results, process exits and output. Compare against the same pinned Node on real
Linux ARM64. Cover:

- `process`, argv, environment, cwd, CommonJS and ESM imports, JSON and text I/O;
- directories, stat/readlink/symlinks, executable lookup and temporary files;
- timers, event-loop wakeups, randomness and asynchronous filesystem operations;
- pipes, inherited/captured stdio, child spawn, child failure and exit propagation;
- threads/futexes, signal handling and cancellation with bounded cleanup;
- V8 virtual reservations, executable mappings/protection and Wasm initialization;
- honest errors for absent files, invalid input, unavailable operations and resource exhaustion.

Exercise both a short-lived process and repeated invocations. Use a host-side
wall-clock watchdog as well as guest timeouts: cooperative guest scheduling does
not guarantee that a spinning process yields to a guest timeout. Keep traces
bounded and redact credentials.

Fix the smallest demonstrated semantic gap in the owning Soma module; use C only
where actual low-level runtime/tender plumbing requires it. Check fallback behavior
before implementing an unnecessary syscall. Do not return generic success for
unsupported operations, suppress crashes, impose unexplained allocator caps, or
claim success by permanently disabling normal JIT/Wasm behavior.

Gate: probes pass inside Kykeon with meaningful negative cases and no regressions
to existing agent/ELF/lifecycle/workspace checks. Document any restricted runtime
profile separately from standard Node support.

### M3 — Run real TypeScript compilers and emitted programs

Begin with the pinned JavaScript compiler lane, then bring up the native current
compiler lane as an independent ELF compatibility milestone. A native compiler
may introduce additional threading, memory, signal and filesystem requirements;
measure these rather than assuming Node coverage suffices.

For each lane, test `tsc --noEmit -p ...`, ordinary emission and execution of the
emitted JavaScript, declaration output, ESM/CommonJS resolution and a small
multi-file project. Add project references/build mode after the minimal project
works. Fixtures must define the supported `tsconfig` options explicitly.

Require a deliberate type error to produce diagnostics and a failing status.
Test `noEmitOnError` by checking the output tree, not just the exit code. Then fix
the error and prove the same command succeeds. Sources:
[noEmit](https://www.typescriptlang.org/tsconfig/noEmit.html),
[compiler configuration](https://www.typescriptlang.org/tsconfig/), and
[TypeScript 6.0 notes](https://www.typescriptlang.org/docs/handbook/release-notes/typescript-6-0.html).

Gate: actual type errors are rejected; successful output runs inside the guest;
the support matrix names the compiler lane and version actually tested.

### M4 — Restore dependencies without breaking workspace checkpoints

Design this before treating `npm install` as a normal persisted operation.
The current workspace protocol cannot serialize symlinks or an arbitrary
dependency tree. Merely increasing its byte limit does not solve this.

Recommended starting design:

1. Keep source, manifests, lockfile and relevant npm configuration durable.
2. Prepare verified dependency artifacts keyed by lockfile, toolchain identity,
   platform/libc/ABI and installation-script policy. Store bulky caches outside
   the checkpoint root. Recheck identity after the agent changes the lockfile.
3. **Fetch/apply the workspace first, then attach or restore dependencies, then
   launch the agent.** Payload staging before workspace application alone is
   insufficient if application replaces the staged tree.
4. Provide normal `node_modules` and `.bin` resolution inside the guest. Evaluate
   an ephemeral link/tree or explicit mount-like VFS mechanism; `NODE_PATH` alone
   does not solve normal ESM package resolution. Mark the chosen mechanism and
   checkpoint treatment in code and tests.
5. Exclude only designated, reproducible toolchain/dependency artifacts through
   an explicit policy. [Snapshot traversal](../soma/workspace_snapshot.soma)
   already takes root-name exclusions, but do not assume the current caller
   excludes `node_modules`. Inspect the [runtime wiring](../soma/workspace_root_runtime.soma).
   Do not silently drop user files or accept arbitrary symlinks in snapshots.
6. Boot a second, fresh VM from the saved source snapshot and dependency identity.
   Rehydrate dependencies and rerun checks. Warm state in one VM is not durability.

Start with a prepared offline cache and a real locked installation such as
`npm ci --offline --ignore-scripts --no-audit --fund=false`, after verifying the
selected npm version's behavior. An incomplete cache or mismatched lockfile must
fail without falling back to unapproved network or host execution. Installation
hooks are initially unsupported and must be reported as such; later run approved
hooks inside the guest. `--ignore-scripts` does not prohibit an explicit `npm run`
command. Source: [npm ci](https://docs.npmjs.com/cli/v11/commands/npm-ci/).

Online registry access is a later scoped network capability including DNS,
TLS/certificates, redirects, timeouts and integrity checks. Do not enable blanket
egress to get a passing demo. A protocol extension for durable symlinks is another
reviewed design option, not a capability that already exists.

Gate: locked dependencies resolve normally in guest ESM and CommonJS, checkpoints
contain intended durable changes, and a fresh VM reproduces the build/tests.

### M5 — Support project scripts and honest test results

Exercise real `npm run typecheck`, `npm run build` and `npm test` commands using
local `.bin` lookup. Verify arguments/quoting, cwd, environment, `/usr/bin/env`,
pipes, stdio, child lifetimes, exit statuses and cleanup. Match the documented
shell subset; packages requiring additional shell behavior remain unsupported
until that behavior is implemented. Do not fake bash or translate arbitrary
scripts into successful builtins.

Use Node's actual test runner for the first fixture, including its child-process
behavior. Deliberately fail an assertion, observe the command failure through the
agent tool result, fix it, and rerun. A test runner's startup message is not proof
that it discovered and executed tests. Verify the expected test count/results.

Gate: the same committed package scripts run in host-reference and guest lanes
with matching meaningful results and side effects, including failing cases.

### M6 — Demonstrate agent work, then marketplace integration

Add a new TypeScript calculator fixture rather than overwriting the existing
shell/simple-calculator example. First run it without a model, then with one
existing provider. Give the agent a failing typed implementation or test, require
an actual source fix, and retain command/status evidence plus the resulting diff.

Exercise the workspace backend across two distinct VMs. Confirm returned edits,
lockfile and intended outputs reach the durable backend. `agent.sh --workspace-dir`
is input staging, not a return channel; it cannot establish edit persistence.

After that gate passes, expose the toolchain identity consistently to Agora
participants and to evaluation. An agent receiving Node while the evaluator lacks
it is not a working marketplace. Test each advertised provider profile, then run
a new explicitly requested live pantheon with bounded resource/cost settings.
Do not delete, replace or restart an existing market merely to develop this plan.

Gate: an agent fixes the project, genuine guest checks pass, a fresh guest repeats
them, and evaluator/participant payload identities agree.

### M7 — Expand ecosystem support with explicit evidence

Add fixtures for TSX transformation, esbuild/Rollup/Vite and their platform
executables, approved installation hooks, native addons, and alternative package
managers only as needed. Watch mode and development servers require separate
inotify/polling, listening-socket, port exposure and shutdown work. A CLI build
does not prove those features. Record supported package/version combinations and
remaining limitations rather than describing all TypeScript projects as supported.

## 6. Ownership and proposed files

All new names below are proposals. Inspect existing manifests/tests before
settling interfaces; do not document a proposed command as already available.

| Change | Primary home |
| --- | --- |
| Pinned payload/manifest and rootfs layer | Kykeon `scripts/`; reuse `linux_payload.py` and existing payload patterns. A `typescript-payload.py` packaging script is reasonable. |
| Toolchain selection and startup ordering | Kykeon `scripts/agent.sh`, staging and workspace initialization; keep provider selection independent. |
| Shell lookup/process semantics | Kykeon `soma/shell_lookup.soma`, `shell_command.soma`, `shell_execution.soma` and the relevant process/filesystem modules. |
| Observed runtime syscall gaps | Kykeon `soma/kernel_syscall*.soma`, `kernel_mapping.soma`, `kernel_memory.soma`, `kernel_events.soma`, `kernel_wait.soma`, `kernel_lifecycle.soma`, `kernel_signal.soma`, `kernel_process_calls.soma`, `kernel_filesystem.soma`, as demonstrated by traces. |
| Dependency checkpoint policy | Kykeon workspace snapshot/apply/runtime wiring plus backend compatibility tests; protocol changes only if chosen explicitly. |
| Missing generic language/build capabilities | Soma itself, then consume the published dependency from Kykeon. Do not add handwritten Kykeon OCaml adapters. |
| Demonstrated KVM/transport blocker | Smallest relevant Solo5/tender or Linux launcher change. Preserve the Mac lane; publish child-repo changes before overlay/gitlink updates. |
| Fixtures and model-free runner | Proposed `test/typescript/` fixtures and `scripts/test-typescript.sh`; integrate with existing test conventions. |
| Marketplace toolchain parity | Agora/Pantheon integration only after the guest suite works; do not rewrite unrelated UI or broker code. |

Production OCaml must remain generated by Soma. C for necessary low-level
plumbing is acceptable. Existing Python artifact-packaging/test scripts are not
Python-to-OCaml generation; do not turn this task into another broad rewrite.
Add proofs for new policy/arithmetic where appropriate, while distinguishing
those guarantees from unverified third-party Node/compiler/package behavior.

## 7. Acceptance record and regression discipline

Keep a checked-in support matrix and an artifact directory per run containing
repo revisions, manifest hash, image/tender identity, host/guest architecture,
versions, commands, stdout/stderr, exit codes and relevant bounded traces.
Distinguish host-reference, model-free guest and live-agent evidence.

| Required check | Positive evidence | Required failure/control |
| --- | --- | --- |
| Runtime payload | Real guest Node and compiler versions, correct executable paths | Missing or altered payload rejected |
| Modules/files/processes | ESM/CJS imports, async I/O, child output and exit handling | Missing import/file and failing child propagate errors |
| Type checker | Valid project passes in the named compiler lane | Known type error fails; `noEmitOnError` leaves no new output |
| Build and tests | Emitted program and discovered tests execute inside guest | Known assertion fails before the fix |
| Dependencies | Locked offline install and real import succeed | Cache miss/integrity/lock mismatch fail honestly |
| Persistence | Fresh VM restores edits and rebuilds with the same dependency identity | Dependency artifacts do not leak into or corrupt snapshots |
| Agent/evaluator | Actual edit, tool exit statuses, durable diff and evaluator agreement | Claimed success without passing commands is rejected |
| Compatibility | Existing non-TypeScript agent/workspace checks still pass | Feature disabled leaves the prior execution path intact |

Use isolated output/run directories. On the Mac, `KYKEON_IMAGE` supports testing
a disposable image rather than replacing `unikernel/dist/agent.hvt`; verify the
equivalent Linux runner wiring before relying on it. Preserve existing installed
artifacts. Do not restart the user's app or existing markets as part of plumbing
work. Revert a demonstrated breaking change or keep the incomplete feature off
the default path; do not preserve a regression for a demo.

Commit coherent stages: baseline/pins, payload, individual demonstrated semantic
fixes with regressions, compiler fixtures, dependency restoration, project scripts,
then agent/evaluator integration. Publish prerequisite Soma/Solo5 work before
updating consumers. Avoid one large runtime/runner/protocol patch that cannot be
reviewed or rolled back independently.

## 8. First actions for the Zucc agent

1. Fetch `typescript-projects-plan` from `rococompute/kykeon` and read this file.
2. Inspect local changes, repository defaults and the working Linux run path.
3. Record M0 facts and create an implementation branch from current `main`.
4. Produce the pinned manifest and smallest model-free Node launch experiment.
5. Report the first concrete guest failure with trace evidence, fix it in its
   owning layer, and proceed through the gates. Keep the support matrix current.

Suggested handoff instruction:

> Read `docs/TYPESCRIPT-PROJECTS-PLAN.md` on Kykeon's
> `typescript-projects-plan` branch. Begin M0 on this Asahi Linux machine and
> implement the staged plan from current defaults, preserving local work and the
> working stack. The objective is real TypeScript project commands inside Kykeon,
> with durable edits and honest checks, not host execution or a continuation of
> the old verification-gap goal. No Tailscale connection to another machine is
> required. Commit small, tested stages and state precisely which guest gates
> have passed and which compiler/runtime combinations remain unsupported.
