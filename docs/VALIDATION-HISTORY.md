# Migration validation history

These records describe the checks run at each migration milestone. [Verification progress](VERIFICATION-GAPS-PROGRESS.md) tracks current coverage.

<a id="validation-2026-11-20"></a>

## 2026-11-20 — Agent validation on the current Solo5 Mac stack

Validated on 2026-11-20, macOS/Apple silicon, with Kykeon's dedicated `kykeon`
opam switch. The unikernel runs directly on Solo5/HVF; no Linux kernel is used.

### Stack

- Kykeon runtime: `eaa8379bec529badcca3bdeb3e0f1af3419cf861`.
- Solo5 Mac umbrella: `bcd5f1183c16d2d27ff361b671454c67cf4ea299`.
- Solo5: `c71546f0c11a47e140eefa2bb2355b8cde6ab809`, package `0.13.0+hvf.4`.
- Mirage: `263caf03fb448553276a2f0e0d282f978bc9fc56`, package `4.11.2+hvf.2`.
- OCaml `5.5.2`, ocaml-solo5 `1.3.4+hvf.2`.

The image declares `USER_MEMORY` at `0x200000`, size `0xbfd00000`, and is
linked at `0xc0000000`. Its SHA-256 is
`1947a33276bba36f325faab82f0fe9e1903c59b5da3165e30685ac6498e296e8`.

### Agent results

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

### Shared runtime checks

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

### Reproduce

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

### Limits

These results cover the supported headless profiles and the synthetic workspace
protocol. OpenCode's interactive TUI remains unresolved; Prime's interactive
TUI, daemon/attach and ACP modes remain unvalidated. They do not certify Agora
or Pantheon orchestration, arbitrary host commands, every model provider, or
tools outside the staged guest runtime.

<a id="validation-2026-11-24"></a>

## 2026-11-24 — November 24 migration integration validation

The Mini published Kykeon `soma-rewrite` at `5b97e5a0`, plus the integration
checkpoint `5673419a`. The integration adds checked socket addresses, borrowed
script parsing, Kernel stderr diagnostics and mutually recursive public Shell
entries. Its generated archive was audited before integration on macOS.

Soma `gradual` at `972ec7f24b` supplies typed mutually recursive callback
boundaries. The initial candidate appended constructors to `Native.program`,
which changed existing representation fingerprints and proof hashes. The
published version uses a separate `Native.callback_group` boundary, preserving
existing native programs and their compiler-generated shared runtime. Shell
uses this boundary; executable callback groups cannot be inspected in extracted
code and introduce no logical evaluator.

Checks run on macOS with OCaml 5.5.2 (`kykeon` switch), release profile:

- Soma release build, native/bytecode typed callback group regression, negative
  type/inspection cases, and the existing native effects suite passed.
- Fresh extraction preserved byte-exact saved receipts for `shell_interpreter`,
  `shell_lines`, `shell_command_tools`, `kernel_runtime_slots`,
  `kernel_program_provider`, `kernel_file_providers` and `kernel_exec_elf`.
  The changed `shell_mutual_entry` was freshly checked and extracted.
- Actual Shell interpreter, command envelope, compatibility arguments and shell
  suites passed in both native and bytecode; the shell suite passed 268/268 in
  each mode. These compare independent frozen/original behavior, including
  ordered faults, aliases, lifetime, context and cancellation observations.
- Standalone production Lx implementations and interfaces typechecked against
  real Guest declarations. Only Mirage device interfaces were supplied for the
  host-only check; production code was not replaced with fake Guest operations.
- Independent receipt audit: 306 receipts, 1,503 source hashes, 4,150 products,
  2,993 local contracts. 798 handwritten nonblank production lines remain in
  Kernel and Shell, excluding generated inline catalogs; no adapter files remain.

No new guest image was booted as part of this integration. Remaining Mini draft
branches are checkpoints rather than validated production changes.

### Reviewed Kernel draft integrations

The clock/register/ABI, guest system/wait/futex, Program label providers,
network wiring and descriptor setup checkpoints were adapted onto the combined
release without reverting its newer providers. Their assumptions were audited
and their products freshly extracted with Soma `972ec7f24b`.

The original system fixture uses unit owners; an explicit unit annotation now
keeps its actual production bridge monomorphic after provider partial
application. No production types or frozen original bodies changed for that fix.

Production Lx typechecks and native/bytecode ABI, wait/futex, system, signal
calls, Program, network, descriptor and descriptor-native suites passed. The
pulled `5b97e5a0` release also completed the entire `@lx/test/all` and
`@lx/test/runtest` host gate successfully on this Mac.

Current audit: 308 receipts, 1,516 source hashes, 4,190 products, 2,995 local
contracts, 784 handwritten production lines in Kernel/Shell, zero adapters.
The memory-root and further Shell runner/provider drafts remain separate.

### Parsed Shell runner composition

Soma `98db42319e` adds an independent typed direct-function-group boundary.
Its bodies and continuation make ordinary saturated calls without allocating
per-call effect thunks. Existing program and callback-group representations
remain unchanged. Native/bytecode regression checks cover heterogeneous argument
order, partial application, borrowed payload identity, exact observer faults and
two million alternating tail calls (96/144 bytes total); malformed types and
executable-boundary inspection are rejected. Existing callback/effect tests pass.

`Shell_script_runners` now owns the nested list/command closure group. It receives
the existing checked `Shell_script.run_list` and `run_command` entries as typed
capabilities. Those bodies, their properties, and their receipts remain unchanged.
The actual Shell interpreter, command-envelope, compatibility and shell suites
passed in native and bytecode, including the original 64 KiB allocation limit,
Weak observations, saved scopes and cancellation; 268/268 shell cases per mode.
The allocation failure now reports measured bytes before retaining the same
assertion. Standalone production Lx also passed.

Fresh extraction preserved exact receipts for the interpreter, script, simple,
redirection and mutual entry modules, plus Kernel Program, network, descriptor
and guest service providers. Current audit: 309 receipts, 1,519 source hashes,
4,203 products, 2,995 local contracts; 775 handwritten production lines remain.

### Concrete Kernel memory root

The memory-root checkpoint is now integrated with its existing frame/release
operations in Soma. The original memory proof contracts and witnesses are exact;
the sole dependent shared-map receipt was refreshed with identical generated
products and existing contracts. Actual production interfaces typecheck.

A new host test executes the concrete generated `Kernel_memory_root` and its
compiler bindings against explicit Guest and allocator hooks. Its reference is
the unchanged published `694bfbd` root region. Native and bytecode each pass
1,618 allocation/frame/page/release/ensure/fork state, alias and ordered primitive
fault-prefix comparisons, plus consumed-owner Weak checks at primitive calls
and after return. Only test backends were extended; production Guest/C code is
unchanged. Earlier frozen memory and high-memory comparisons remain in use.

The original high-memory/space model fixtures now select public checked entries
from the compiler bindings. Concrete root composition is tested separately rather
than presenting those generic models as the concrete root. The small-helper and
flow extractors follow the checked clock/descriptor providers; their original
assertions and both backends are retained.

The entire `@lx/test/all @lx/test/runtest` release host gate passed on macOS for
this combined checkpoint, including the concrete root and original reference
suites. Independent audit: 310 receipts, 1,526 source hashes, 4,221 products,
2,995 local contracts; 759 handwritten production lines remain in Kernel/Shell,
with zero handwritten adapters. The complete migration is still in progress.

### Scope command assembly after the Mini integration

Soma `e936501e1b` adds a checked direct invoker for labelled/optional native
callables and the type-only `Native.entry_result` projection. Its native and
bytecode regression compares optional defaults, partial calls, borrowed input
and output identities, exact faults/promises, cancellation, Lwt context,
allocation, and consumed-owner Weak phases against independent direct calls.
A deliberately failing export confirms that projecting its result type does
not run its initializer. The enum, callback-pair, function-group and native
effects regressions pass; nine existing Kykeon receipts reproduce byte-for-byte.
The support was merged and pushed to Soma's `gradual` default before use here.

`shell_command_scope.soma` now assembles source, export, set, env, printenv and cd
at their unchanged checked public boundaries. It retains the native flat
four-tuple owner and borrowed command/argument callbacks. The cd resolver calls
the original optional native function through the new direct invoker. The
Scope primitive trace now accepts and forwards Vfs's existing optional depth;
its event observations and every frozen assertion remain unchanged.

Validation at this checkpoint:

- Fresh extraction and independent audit: 311 receipts, 1,530 source hashes,
  4,240 products and 2,995 existing local contracts, with only the existing
  permitted primitive integer assumption for the new assembly.
- Complete host `@lx/test/runtest` release gate passed, including native and
  bytecode frozen public Scope callback/output/preparation/GC phase tests,
  source/cd tests, interpreter comparisons and all 268 shell cases.
- All real production Lx implementations and interfaces type-check using the
  production Guest declarations and interface-only Mirage device boundaries.
- 746 handwritten nonblank production OCaml lines remain in Kernel and Shell;
  there are still zero handwritten production adapters. The migration is not
  complete, and no new guest image was booted for this checkpoint.

<a id="validation-2026-11-25-command-runtime"></a>

## 2026-11-25 — Shell command runtime initialization in Soma

Shell was the largest remaining handwritten production file (178 nonblank
lines). `shell_command_runtime_root.soma` now initializes its consumable-input
registry, prompt/external/scope/top runtimes, git advice and Grok prefix, public
lexer, name/context providers, clock/sleep/line dictionaries, fixed state
updates, head/tail tool routes and scope commands. This removes 49 handwritten
nonblank production OCaml lines without adding a handwritten production
adapter, policy runtime, axiom or local contract.

The independent generic `parse_tokens` boundary and per-call lookup/external
helpers remain byte-for-byte unchanged outside this initialization region.
Their public types are retained. The renderer copies those existing bindings
mechanically during bootstrap; it inserts only authenticated compiler output
inside the generated region.

The prerequisite Soma change `c6a2d5f29f` was tested and merged/pushed to
`gradual` before this port. Its checked bound-function schema preserves the
closed `Textutil.head_tail ~tail:false/true` callbacks. The Source also uses
existing closed thunk factories for per-call lexer empty references, a full
application formatter for the original printf literal, and native float
constants. The zero-float descriptor itself is borrowed as the original
closed unit function, avoiding a closure that captures a prepared float.
Each string/float occurrence stays in Shell's original compilation unit.
The empty-input mapper keeps its original preparation/arity boundary.

### Validation

- The complete original group is frozen byte-for-byte from `a9df577`.
  A focused suite compiles it beside the actual tracked generated expression
  using typed leaf observations around the real checked providers.
- All 12 observed initialization stages and an injected failure at each stage
  have identical prefixes and exact exception identities. Native inputs,
  returned dictionaries, control callbacks, updates and command routes retain
  their borrowed/direct identities.
- Zero, formatter, head/tail and lookup callback sharing matches within and
  across initialization in both native and bytecode. String/float occurrence
  identity matrices and floating-point bit patterns match. Formatter behavior
  includes extreme indices and byte strings.
- The public lexer preserves token/heredoc output, per-call slot-factory
  sharing, fresh references and shared initial literal contents. Cross-helper
  empty/clock/line/Grok literal relationships match. Consumable registries
  remain independently owned and keep inserted callback/cache identities.
- Prompt mapping preserves pending behavior, original empty payload identity
  and cancellation. Actual script exit/subshell and state updates agree.
  Real head and tail tool routes select the original first/last line behavior.
- One thousand instrumented calls have exact original/current allocations
  (native/bytecode bytes): ordinary lexing 60,200,096/193,664,144; heredoc lexing
  58,200,096/134,960,144; line formatting 472,096/528,144; empty mapping
  200,096/248,144.
- Clock/line fixtures now copy the actual compiled dictionary construction
  statements and their typed native getter definitions. They remove only
  generated erasure casts so the host compiler checks the smaller model's
  identical dictionary ABI. Primitive leaf substitutions retain the original
  observation hooks, including qualified append/multiply/add targets; no
  frozen replacement wiring or new decision authority is introduced.
- The envelope fixture copies the complete actual root with typed test-only
  name/context provider leaf observations. Its current Scope root, dispatcher
  prefix, argument identities, mutation/fault/context checks and large-input
  limits are retained. Existing comparisons pass in both modes.
- Existing lexer and runtime-scope suites pass, including borrowed slots,
  mutation/fault phases, caller lifetimes, pending/cancellation, complete-source
  literal pooling and unsafe aliases. Clock checks retain NaN/signed-zero,
  subnormal/overflow, 65,536 short-byte grammar cases and float-box identity.
  Line checks retain ordered faults, natural GC witnesses, genuine tail and
  ordinary call frames, all 1,000 yes-appends and complete-source pooling.
- All real production Lx implementations/interfaces typecheck against actual
  Guest declarations and interface-only Mirage boundaries. Full release
  `@lx/test/all @lx/test/runtest` passed with all existing assertions and
  resource limits retained.

The authenticated inventory is 325 receipts, 1,801 source hashes, 4,618 products
(2,205 unique) and the unchanged 2,995 local contracts. There are 286 handwritten
nonblank production OCaml lines remaining: Kernel 157 and Shell 129, with zero
handwritten production adapters. No guest was booted or application restarted.

Evidence: `build/command-runtime-root-extract.log`,
`build/command-runtime-root-production.log`,
`build/command-runtime-root-focused-build.log`,
`build/command-runtime-root-focused-run.log`,
`build/command-runtime-root-existing-build.log`,
`build/command-runtime-root-existing-run.log`,
`build/command-runtime-root-projections-build.log`,
`build/command-runtime-root-projections-run.log`,
`build/command-runtime-root-lines-build-final.log`,
`build/command-runtime-root-lines-run-final.log`,
`build/command-runtime-root-envelope-build.log`,
`build/command-runtime-root-envelope-run.log`,
`build/command-runtime-root-full-host.log` and the production audit. The first
line-model runs detected a missing qualified append observation; the final
symmetric leaf probe retains all original assertions and passes.

<a id="validation-2026-11-25-descriptor-readiness"></a>

## 2026-11-25 — Kernel descriptor and readiness initialization in Soma

Kernel was the largest remaining handwritten production file (157 nonblank
lines, versus Shell's 129). `kernel_descriptor_readiness_root.soma` now assembles
its registers, live descriptor access, close provider, descriptor API, shared
mapping storage and helpers, readiness operations, waiting effects, ABI helpers
and terminal writer. The port removes 34 handwritten nonblank production OCaml
lines. Existing pure module aliases and the exact generic public `wait_until`
wrapper remain outside the generated region; its result type is not narrowed.

The frozen original group is byte-for-byte the complete region beginning with
`let reg, set_reg` and ending with the `tty_write` binding in `ad6afe5`
(the following blank separator is excluded). The renderer
inserts only authenticated compiler products in Kernel's original compilation
unit. There is no new handwritten production adapter or policy implementation,
no new axiom, unsafe source cast, limit or local contract.

The prerequisite Soma change `f95f65d08c` adds a checked closed ignored-input
assertion function factory. It was tested, merged and pushed to `gradual` before
publishing this port. This preserves the descriptor fallback's original
`fun _ -> assert false`, including its location, native argument/result types,
closed function sharing and fresh synchronous failures. The old unit-only
assertion command keeps its rejection contract; 20 cold-cache original
assertion products/hash reports and nine existing callable products/hash
reports are byte-identical between the previous compiler and this revision.
Native/bytecode factory, failure, 64MiB ignored-input and Weak ownership tests
pass. Existing assertion, closed-factory, bound-function, defaulted-function
and record-alias regressions also pass. The canonical compiler was rebuilt and
the new feature suite passed again there.

### Validation

- The complete actual tracked generated root and the frozen original compile
  beside one another with typed test-only leaf observers and real providers.
  All six construction stages, injected fault prefixes and exception identities
  match. Inputs, descriptor helpers, live field accessor, returned dictionaries
  and independently owned shared tables retain their identities.
- Descriptor installation/allocation defaults and explicit labels, argument
  overrides, replacement of the process's live descriptor table, close-on-exec
  filtering and close behavior agree. Live shared ranges, lookup and mirrored
  guest writes agree before and after replacing stored ranges.
- Readiness covers regular/directory/terminal/character objects, pipes and
  socket pairs, events, timers, stream/datagram sockets and epoll. It rereads
  mutable fields. Polling, masks, generations and edge reports match.
  One thousand readiness calls allocate exactly the same bytes:
  native 1,248,096 and bytecode 1,024,144 for both original and generated roots.
- Waiting retains arbitrary borrowed byte/function results, dead/signal/deadline
  outcomes, synchronous condition failures, live signal masks, pending condition
  wakeups, cancellation and payload release. Closed deliverable and terminal
  writer function identity/sharing match across setup in both backends.
- All three assertion file/line/column payloads are unchanged: `kernel.ml`
  87:15, 87:40 and 89:66. Their sharing matrices within/across setups agree.
- Existing readiness/flow fixtures copy the actual compiled constructor
  expressions and typed native getters. Only generated erasure casts are
  removed, so OCaml checks their identical concrete native ABI. Older wait and
  small-helper fixtures have unrelated nominal model types: they first validate
  concrete production getters and complete construction applications, then
  retain their existing generic helper applications. The new full-root suite
  independently exercises the concrete production expression.
- Full release `@lx/test/all @lx/test/runtest` passes with existing assertions
  and resource limits retained, including 30,838 readiness checks and 10,109
  wait/futex comparisons per backend, plus flow, cancellation, natural Weak
  collection and million-waiter stress coverage.
- All 1,089 real production Lx implementations/interfaces typecheck using the
  actual Guest declarations and interface-only Mirage dependencies. No guest
  was booted or application restarted.

The authenticated inventory is 326 receipts, 1,853 source hashes, 4,648 products
(2,216 unique) and the unchanged 2,995 local contracts. Handwritten nonblank
production OCaml remaining: Kernel 123 and Shell 129, total 252; zero handwritten
production adapters. Shell is now the largest remaining file.

Evidence: `build/descriptor-readiness-root-extract.log`,
`build/descriptor-readiness-root-production.log`,
`build/descriptor-readiness-root-focused.log`,
`build/descriptor-readiness-root-full-host-final.log` and
`build/descriptor-readiness-root-audit.log`. Soma evidence includes
`/tmp/soma-ignored-assertion-test.log`,
`/tmp/soma-ignored-assertion-regressions.log`,
`/tmp/soma-ignored-assertion-canonical-build.log`,
`/tmp/soma-ignored-assertion-canonical-test.log`,
`/tmp/soma-unit-assertion-cold.w3zrxzmh/receipt.json` and
`/tmp/soma-bound-boolean-compat.3rhxcqr9/receipt.json`.

<a id="validation-2026-11-25-exec-clone"></a>

## 2026-11-25 — Kernel exec/clone root in Soma

`kernel_exec_clone_root.soma` replaces the complete exec/clone effects assembly
and the public `do_execve`/`do_clone` wiring in Kernel, the largest remaining
handwritten OCaml file. This removes 17 handwritten nonblank production lines.
The existing exec, ELF, clone, descriptor, provider and logging implementations
remain checked Soma. No handwritten production OCaml adapter or compiler/runtime
capability was introduced.

The source prepares the ELF providers and warning callback before exec effects,
then prepares clone effects and its public launcher. The public clone entry is
the original direct partially applied launch function. The source preserves
explicit parent/thread/COW labels and omission of optional arguments. In
particular, it expresses OCaml's implicit `Mem.alloc` optional-alignment
conversion as a Soma function, with `align = None` at each full call. The
clone descriptor callback constructs the copy action before evaluating the
target's live descriptor effects, matching original right-to-left application
order. Native declarations reuse checked signatures and are typechecked against
real production modules. The renderer inserts only actual compiler output in
Kernel's original compilation unit.

### Validation

- All real production Lx implementations/interfaces typecheck with the actual
  Guest declarations and interface-only Mirage boundaries.
- Native and bytecode fixtures extract the actual tracked generated expression
  and compare it with the frozen complete original group, delegating through
  typed leaf observers to existing checked providers.
- All five initialization stages preserve original order and exact injected
  exception identities. Tests preserve effect inputs, register constants,
  provider tuple members, warning callbacks, effect objects and direct public
  launcher identity. Partial exec calls remain lazy.
- Public entries preserve borrowed thread/path/argv/environment arguments,
  extreme clone words, exact ready/pending/rejected promises, synchronous
  exceptions, cancellation and invocation-time Lwt context. The scope callback
  borrows its original continuation, supplies no translation and retains exact
  promises/exceptions/context.
- Thread callbacks preserve optional identifiers and borrowed process/context;
  process callbacks supply the labelled parent; COW callbacks preserve labelled
  parent and direct result. Descriptor callbacks preserve action-before-effects
  evaluation, action/effect identities and failures. Actual descriptor copies
  retain the original object, copied close-on-exec flag, fresh descriptor record
  and reference-count increment. Allocator calls omit alignment and retain
  extreme lengths/results and exact failures.
- Forced collections compare original/generated consumed-owner Weak phases
  during thread/process/COW/descriptor callbacks and descriptor Weak phases
  during copy construction/effects/interpretation. Consumed values are released
  after return.
- Ten thousand calls match original allocations exactly for all eight paths:
  exec, clone, scope, thread, process, descriptor, COW and allocation, in both
  native and bytecode. Totals include identical typed leaf instrumentation.
- Full release `@lx/test/all @lx/test/runtest` passes with original assertions,
  resource limits, policy cases and existing lifetime checks retained.
- The provenance audit authenticates 317 registered receipts, 1,621 source hashes,
  4,414 products and the unchanged 2,995 local contracts before excluding any
  generated regions from the handwritten count.

511 handwritten nonblank production OCaml lines remain: Kernel 259 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/exec-clone-root-generate.log`,
`build/exec-clone-root-production.log`, `build/exec-clone-root-focused-native.log`,
`build/exec-clone-root-focused-bytecode.log`, `build/exec-clone-root-full-host.log`
and `build/exec-clone-root-audit.log`.

<a id="validation-2026-11-25-filesystem-roots"></a>

## 2026-11-25 — Shell path and filesystem initialization in Soma

Shell was the largest remaining handwritten production file (129 nonblank
lines, versus Kernel's 123). `shell_path_root.soma` now prepares its public
absolute-path and path-I/O providers. `shell_filesystem_root.soma` prepares its
patch operations, permission/mode helpers, copy helpers, canonical path core
and public canonical/relative helpers. This removes 24 handwritten nonblank
production OCaml lines without adding a handwritten production adapter or
policy implementation.

The two roots retain the original initialization phases. Path setup remains
before the scope initializer. Patch/VFS setup remains after it and after the
public predicate helpers. The renderers insert only authenticated compiler
products at those positions. Public labels, optional defaults, native result
constructors and the synchronous mode API retain their original types.

The complete original bindings are frozen byte-for-byte from `539a463`, as
the concatenation of the original path group and patch/VFS group, excluding
only their following separator lines. Focused tests copy the actual tracked
production regions, verify their positions around the scope initializer,
and compile them beside that original text with typed native observers.

### Supporting Soma changes

The tested prerequisites were merged and pushed to Soma's `gradual` branch
before publishing this Kykeon change:

- `8b5cec8d22` supplies closed native field functions and literals inserted
  at a specified full-application argument position. These retain the original
  permission field reader and the root-path helper's closed callback behavior.
- `7e24355286` supplies typed static function composition and prefix binding,
  including required/optional public and target labels and leading type
  parameters. The relative-path helper uses the original native strings record.
- `60062f36fd` supplies a composition scope. It prepares the public path-core
  function and its canonical callback together. One inner body retains one
  root-literal site, and the canonical callback retains that same exported
  inner function. This preserves both literal identity and the original
  closure ownership graph in bytecode while retaining native closed sharing.

The scope was necessary: independent preparation changed native closed
sharing; inline duplication of the inner function changed bytecode literal
identity; separately invoking a getter changed bytecode call allocations.
Those candidates were not published as Kykeon ports. The final scope matches
the original pair of function definitions. The comparison assertions and
resource limits remain in place.

All additions use typed native metadata, with appended cache tags and no new
axiom, unsafe Source cast, arbitrary OCaml expression or logical effect
evaluator. Original unit-assertion and callable products/hash reports remain
byte-identical in independent cold-cache comparisons (20 and nine products,
respectively). The new native/bytecode suites and existing static-function,
field/literal, deferred-field, assertion, defaulted-function, bound-function
and record-alias regressions pass. The canonical compiler was rebuilt and
its static scope/function tests pass again there.

### Validation

- The focused original/current suite verifies all four initialization stages
  and fault prefixes with exact exception identities. It checks native and
  bytecode callback sharing within/across setup, shared result-literal pools,
  and the original path/scope/filesystem ordering.
- Live directory changes, read/write/append labels, clone independence, mode
  changes, permissions, canonical/relative results and patch application agree
  through the actual prepared providers.
- The public path-core and canonical functions observe the same root-literal
  object. Natural Weak collection proves that retaining the canonical callback
  retains the same public path-core function as the original scope does.
- Patch factories retain their per-call callback creation phases. Parent
  callbacks share natively and are fresh in bytecode; write callbacks are
  fresh in both modes. The original borrowed unit getters are used at each
  full patch-factory call, preserving both identities and exact allocation.
- One thousand calls allocate exactly the same bytes before/after:

  | Operation | Native | Bytecode |
  | --- | ---: | ---: |
  | Patch effects | 584,096 | 592,144 |
  | Permissions | 304,096 | 736,144 |
  | Canonical path | 4,544,096 | 4,760,144 |
  | Relative path | 440,096 | 552,144 |

- Full release `@lx/test/all @lx/test/runtest` passes, retaining all existing
  behavior, alias, synchronous fault, promise/context/cancellation, natural
  Weak lifetime and large-input checks and limits. Existing path I/O and patch
  suites exercise the actual public Shell bindings; no replacement model was
  substituted for them.
- All 1,104 real production Lx implementations/interfaces typecheck with the
  actual Guest declarations and interface-only Mirage dependencies.

The authenticated inventory is 328 receipts, 1,915 source hashes, 4,703 products
(2,244 unique) and the unchanged 2,995 local contracts. Handwritten nonblank
production OCaml remaining: Shell 105 and Kernel 123, total 228; zero handwritten
production adapters. Kernel is now the largest remaining file. No guest was
booted or application restarted.

Evidence: `build/path-root-extract.log`,
`build/filesystem-root-scope-extract.log`,
`build/filesystem-root-scope-focused.log`,
`build/filesystem-root-scope-production.log`,
`build/filesystem-root-full-host.log` and `build/filesystem-root-audit.log`.
Soma evidence includes `/tmp/soma-static-functions-test-final.log`,
`/tmp/soma-static-scope-test.log`, `/tmp/soma-static-scope-regressions.log`,
`/tmp/soma-static-scope-canonical-build.log`,
`/tmp/soma-bound-boolean-compat.dnookj1r/receipt.json` and
`/tmp/soma-unit-assertion-cold.0usbwxcb/receipt.json`.

<a id="validation-2026-11-25-image-mapping"></a>

## 2026-11-25 — Kernel image and mapping assembly in Soma

Kernel was the largest remaining handwritten production file after the
Shell-state port. `kernel_image_mapping_root.soma` replaces its complete
fixed-image registry, high-memory provider, image effects/process API and
mapping effects setup. This removes 20 handwritten nonblank production OCaml
lines. The existing checked policies and native layouts remain authoritative;
no handwritten production OCaml adapter or new assumption was introduced.

The root retrieves typed existing provider functions and values, creates the
registry once, and prepares the image and mapping families in declaration
order. It explicitly prepares the private-image logger before the shared-image
logger, matching the original right-to-left argument evaluation. The original
assertions retain `kernel.ml` line 1826 column 42 and line 1848 column 33.
Closed factories keep native sharing and bytecode creation phases. A typed
`Fun.id` boundary borrows the existing allocator callback as an ordinary
function without wrapping it or changing its identity.

The renderer embeds only authenticated compiler output in the original unit.
Its input has checked source/product receipts; the production audit requires
an exact rendering before excluding the region from handwritten counts.
This port uses already published Soma capabilities and makes no compiler or
platform changes. The unrelated entry-scope prototype is not a dependency.

### Validation

- The full original group is frozen byte-for-byte. Fixtures compile the actual
  tracked generated expression and the complete original with typed leaf
  observers that delegate to the existing real providers.
- All eight initialization stages and injected failure prefixes match, with
  exact exception identities. Every initialization gets a fresh registry.
  Public memory and image API functions retain the provider-returned identities;
  loggers, allocator, guest functions, process callbacks and mutable tables are
  borrowed directly.
- Both assertion payloads and fresh exception identities match, as do callback
  sharing across initialization in native and bytecode.
- Actual image/mapping record operations use real process, high-memory, VFS,
  image and map layouts. Tests cover registry/segment aliases, live reference
  counts, maps and fixed images, shared registration, high reservations and
  removal, break updates, memory effects, release/leave/drop cleanup, exact
  faults and state mutation prefixes. Calls retain invocation-time Lwt context.
- Labelled public claims stay quiet until fully applied. Fresh/shared results
  and the original segment conversion/copy behavior match.
- Forced collections compare process-owner Weak phases during release success
  and failure. Retained image/mapping record fields retain their owner and
  release it when consumed.
- One thousand instrumented calls match exact original allocation totals:
  image factory 1,304,096 native / 1,280,144 bytecode bytes; mapping factory
  1,280,096 / 1,208,144 bytes; mapping snapshot 56,096 / 56,144 bytes.
- All real production Lx implementations/interfaces typecheck against actual
  Guest declarations and interface-only Mirage boundaries.
- Full release `@lx/test/all @lx/test/runtest` passes. The small-helper extractor
  now validates the actual generated mapping/logger bindings and complete
  application instead of requiring the removed handwritten initializer.
  Its independent nominal process/node/logger types and frozen logger
  instrumentation remain; all existing behavior assertions and limits are
  unchanged. The new concrete root suite covers the full production assembly.

The authenticated inventory is 320 receipts, 1,684 source hashes, 4,485 products
and the unchanged 2,995 local contracts. 445 handwritten nonblank production
OCaml lines remain: Kernel 216 and Shell 229, with zero handwritten production
adapters. Shell is now the largest remaining file. No guest image was booted.

Evidence: `build/image-mapping-root-extract.log`,
`build/image-mapping-root-production-final.log`,
`build/image-mapping-root-focused-final.log`, `build/image-mapping-root-run.log`,
`build/image-mapping-root-full-host.log` and `build/image-mapping-root-audit.log`.

<a id="validation-2026-11-25-io"></a>

## 2026-11-25 — Kernel object I/O assembly in Soma

`kernel_io_root.soma` replaces the complete live object-I/O assembly in Kernel:
object intrinsics, canonical source observations, labelled I/O effects, flow
queue, transport factory, memory/interpreter preparation, the assembled effects
record, and public read/write/send wrappers. This removes 23 handwritten
nonblank production OCaml lines. The source uses the existing checked object,
I/O, flow and transport policies. No handwritten production OCaml adapter was
introduced.

Soma prerequisite `db55123b3d` was merged and pushed to its default branch before
this integration. Its generic native assertion factory preserves the original
closed callbacks: native builds share them, bytecode creates fresh closures at
their original creation phase, and each invocation raises a fresh synchronous
exception. The ten sites retain their original line/column and the actual
compilation unit filename. The renderer embeds authenticated compiler output in
Kernel's original unit; it contains no policy implementation. Frozen fixtures
use original-unit line directives so assertion payloads compare exactly.

Preparation explicitly keeps the original argument evaluation order. All six
I/O assertion callbacks are created inside each fully applied factory call.
The labelled wait invoker is prepared once so per-call closure capture and
allocation match the original. Buffer/readiness callbacks reread the live
object, and waiting supplies the original thread and optional deadline.

### Validation

- All actual production Lx implementations/interfaces typecheck against real
  Guest declarations and interface-only Mirage device boundaries.
- Native and bytecode fixtures extract the actual tracked generated expression
  and compare it with the frozen complete original group. Typed leaf observers
  delegate to existing checked providers and policies.
- All six initialization stages preserve order and exact injected exceptions.
  Intrinsics, queue/transport factories, memory inputs, interpreter functions,
  effects objects and the public I/O factory retain their borrowed identities.
- Labelled source/factory partial calls remain quiet until saturated, including
  reordered labelled arguments. I/O factories retain the original object,
  send/retry handles and both read/write directions through duplex pipes.
- All ten assertion sites match exact original exception payloads, fresh
  exception identity and native/bytecode callback sharing across factory calls.
- Buffer/readiness callbacks reobserve live buffers/kinds. Wait callbacks retain
  deadline/thread/condition identities, exact pending promises, cancellation
  and invocation-time Lwt context. Public read/write/send wrappers preserve
  borrowed arguments, extreme words, ready/pending/rejected promise identity,
  synchronous exceptions, cancellation and invocation context.
- Forced collections compare source-owner Weak phases. A retained buffer thunk
  retains its object, releases it when dropped and does not retain the thread.
- One thousand instrumented calls allocate exactly the original totals in both
  modes: source 240,096/240,144 B; reader/writer/sender 40,096/40,144 B each;
  I/O factory 16,912,096/21,776,144 B. Totals include identical observation and
  existing checked-provider instrumentation, not just the new wiring.
- Existing flow queue witnesses now compile the actual complete generated Root
  expression and use its exported queue. The nominal-layout object-I/O cases
  retain the exact frozen polymorphic assembly around the current checked
  policies; their arbitrary thread/object types differ from the concrete Root.
  Their existing assertions and lifetime/resource limits remain unchanged.
  The new concrete Root suite and existing real-layout provider suite cover
  the production assembly and native layouts directly.
- Real checked null reads/writes and zero reads retain results and memory-effect
  order. Full release `@lx/test/all @lx/test/runtest` passes with all previous
  assertions, resource limits, policy cases and lifetime checks retained.
- Provenance audit: 318 receipts, 1,642 source hashes, 4,437 products and the
  unchanged 2,995 local contracts. Generated regions are excluded only after
  full source/product authentication and exact rendering.

488 handwritten nonblank production OCaml lines remain: Kernel 236 and Shell
252, with zero handwritten production adapters. Shell is now the largest
remaining handwritten file. No guest image was booted.

Evidence: `build/io-root-generate.log`, `build/io-root-final-production.log`,
`build/io-root-focused-native.log`, `build/io-root-focused-bytecode.log`,
`build/io-root-full-host.log` and `build/io-root-audit.log`.

<a id="validation-2026-11-25-kernel-early-root"></a>

## 2026-11-25 — Kernel early initialization in Soma

After the filesystem port, Kernel remained the largest handwritten production
file (114 nonblank lines versus Shell's 105). The next initialization group
prepares image/signal memory, tracing and the borrowed clock/object/process
providers and initial process-state handles. `kernel_early_root.soma` now owns
this assembly, removing 12 handwritten nonblank production lines. Kernel has
102 and Shell 105, 207 total, with zero handwritten production adapters.

The original image, signal and trace construction order is unchanged. Pure
module aliases and includes remain outside the authenticated region. Every
initial state field is borrowed from the existing singleton; the root does
not allocate another registry, condition, action hook or exit promise. A
checked native record alias preserves the actual `Kernel_initial_state.state`
layout. Consumer signatures and primitive domains come from the existing
Source provider types. No compiler change was required.

The frozen test input concatenates the complete original declarations
byte-for-byte from `b665562`, in original order. Focused tests compile the
actual tracked generated region alongside that original text in native and
bytecode modes. Typed observers delegate to the real image/signal/trace
providers. Guest memory and clock leaves are observed without booting a guest.
The checks cover:

- All construction stages and fault prefixes, exact exception identity, borrowed
  native leaves and direct returned records/references.
- Every original state handle, clock/sleep function, object factory and process
  projection retaining its exact identity; new tracing cells and memory records
  remain fresh across setup.
- Actual memory callbacks, optional object-factory labels, live clock and process
  state, the original pending sleep promise, Lwt context and cancellation.
- Natural Weak collection: retaining image memory keeps its original callback
  owner, releases the independent tracing cell, and releases the callback owner
  when the image record itself is dropped.
- Exact allocation before/after over 1,000 calls: object creation 48,096 native /
  48,144 bytecode bytes; process projection 296,096 native / 288,144 bytecode.

The older small-helper and object-layout test extractors now validate the
borrowed getter, its preparation and its position in the complete production
return tuple before projecting the direct alias into their isolated fixtures.
Their behavior assertions are unchanged. The independent complete-root test
exercises the actual generated assembly rather than that projection.

Full release `@lx/test/all @lx/test/runtest` passes. All 1,105 real production
Lx implementation/interface files typecheck with the actual Guest declarations
and interface-only Mirage dependencies. The authenticated audit reports 330
receipts, 1,985 source hashes, 4,758 products and the unchanged 2,995 local
contracts. No guest was booted or application restarted.

Evidence: `build/kernel-early-root-extract.log`,
`build/kernel-early-root-focused.log`, `build/kernel-early-root-production.log`
and `build/kernel-early-root-full-host.log`. Full-host commands exit zero even
when Dune's successful test actions are cached.

<a id="validation-2026-11-25-kernel-execution-bootstrap"></a>

## 2026-11-25 — Kernel execution and startup bindings in Soma

Kernel was the largest remaining handwritten production file at 102 nonblank
lines (Shell 93). Three Source roots now own its execution/bootstrap group:
search and runtime-slot setup, diagnostic dump setup, and the final startup
connection. This removes ten handwritten nonblank production OCaml lines,
leaving Kernel 92 and Shell 93, 185 total and zero handwritten production
adapters. No new handwritten production Kykeon OCaml or compiler capability was added.

The three generated regions stay on their original sides of program and
runtime preparation. Search setup borrows the builtin classifier, constructs
one defaulted lookup callback, borrows the native normalizer, and prepares the
original search dictionary and public finder before its slot setup. The
unsupported code uses the existing machine-word subtraction operation. Dump
setup returns the actual provider's partially applied callback. Startup
prepares the original initializer application, connects both original slot
references, invokes that initializer, and returns its exact labelled callback.
Only type-level entry markers are removed from borrowed provider signatures;
there is no logical native evaluator or manual unsafe cast.

The render authenticates all Source and product hashes and checks the phase
positions around the program/runtime regions. Replacing just those three
regions with the frozen original declarations restores the preceding Kernel
file exactly. Ordinary Git's repeated-line diff can show large artificial
hunks across compiler boilerplate; the histogram diff identifies the actual
1,341 inserted lines and ten removed lines.

The original declarations are frozen byte-for-byte from `e2afc30`, excluding
only following blank separators. Native and bytecode fixtures extract the
actual production regions and stage them beside the original declarations.
Typed observers delegate to the real exec provider, runtime slots, logging,
process-effect factory and initializer implementations. They verify:

- All seven construction stages and every fault prefix/exception identity.
  Both references remain unconnected during preparation and the startup
  boundary; both contain the runtime functions before initializer invocation.
- Original builtin classifier, search dictionary, lookup callback, slot
  references, logger/register functions, process-effects factory and returned
  dump/init callbacks remain borrowed directly.
- Closed lookup callback sharing in both backends; a partial search sees a
  later process cwd, returns the original VFS node, and uses the original
  lookup defaults and caller Lwt context. Builtin classification sees live
  node mutation.
- Fresh slots, the no-op spawn default and unsupported exec defaults for
  minimum integer, negative, zero, ordinary and maximum integer codes;
  connected exec preserves its exact pending promise and cancellation.
- Lazy diagnostic formatting reads the current process pid and register
  values in the original order, only when its deferred logger renders.
- Startup's required labels/quiet partials, exact process/descriptor/context/
  thread/spawn resource order, borrowed argv/env/cwd/path/terminal objects,
  and the original pending init-exit promise.
- Natural Weak collection: a finder keeps its original dictionary and lookup
  callback while releasing unrelated runtime slots; dropping it releases the
  dictionary and callback. The initializer keeps the spawn reference through
  its original effects factory, releases the connected exec reference, and
  releases the spawn owner when dropped.
- Exact steady-state allocation before/after over 1,000 calls:

  | Operation | Native | Bytecode |
  | --- | ---: | ---: |
  | Successful executable search | 8,496,096 | 9,096,144 |
  | Deferred diagnostic dump | 488,096 | 480,144 |

Full release `@lx/test/all @lx/test/runtest` passes, retaining all existing
assertions and resource limits. The real production Lx typecheck also passes
for 1,109 implementation/interface files, with actual Guest declarations and
interface-only Mirage dependencies. No
guest was booted or application restarted.

The authenticated audit reports 338 receipts, 2,072 source hashes, 4,908
products (2,308 unique compiler products) and the unchanged 2,995 local
contracts. Evidence:
`build/execution-bootstrap-extract.log`, `build/dump-bootstrap-extract.log`,
`build/startup-bootstrap-extract.log`, `build/execution-bootstrap-focused.log`,
`build/execution-bootstrap-production.log` and
`build/execution-bootstrap-full-host.log`.

<a id="validation-2026-11-25-kernel-filesystem-root"></a>

## 2026-11-25 — Kernel filesystem initialization in Soma

Kernel had 123 handwritten nonblank production OCaml lines, versus Shell's
105. Its largest remaining contiguous executable group assembled syscall I/O,
filesystem effects/configuration and process map operations. The checked
`kernel_filesystem_root.soma` now owns that assembly. This removes nine
handwritten nonblank production lines, leaving Kernel 114 and Shell 105,
219 total and zero handwritten production adapters.

The root borrows the existing providers and native leaves at their exact
consumer types. The local signature definitions erase only the type-level
`Native.entry` marker; they do not evaluate a logical entry or supply another
policy implementation. The renderer authenticates every Source and product
hash and inserts the complete checked compiler output in the original unit.
The public filesystem action wrapper remains independently polymorphic in its
result, outside the tuple initializer. No Soma compiler change was required.

The complete original group is frozen byte-for-byte from `05ef1ba`, excluding
only its following blank separator line. Native
and bytecode tests extract the actual tracked generated region and unchanged
public wrapper, compile them next to the original with typed native observers,
and delegate to the real production providers. They verify:

- Report, I/O, filesystem and map construction order, every fault prefix and
  exact exception identity; each original leaf and returned callback/record
  remains borrowed directly.
- Generic bytes and function action results, continuation faults, live process
  state, configured argument callbacks, descriptors and object identity.
- Live trace/shared-map mutations, exact pending/completed read/write promises,
  cancellation, Lwt context, on-demand stderr rendering and synchronous faults.
- Process-map insertion sharing and partial callbacks observing later updates;
  removal commits the exact split before the borrowed release callback fails.
- Native/bytecode callback sharing and natural Weak collection of the argument
  owner when its dictionary is dropped.
- Exact allocation for 1,000 steady-state calls before/after:

  | Operation | Native | Bytecode |
  | --- | ---: | ---: |
  | I/O dictionary | 488,096 | 472,144 |
  | Filesystem configuration | 320,096 | 320,144 |
  | Process-map length lookup | 32,096 | 40,144 |

Full release `@lx/test/all @lx/test/runtest` passes. All 1,104 real production
Lx implementations/interfaces pass the production typecheck with the actual
Guest declarations and interface-only Mirage dependencies. No guest was
booted or application restarted.

The authenticated audit reports 329 receipts, 1,958 source hashes, 4,739
products and the unchanged 2,995 local contracts. Evidence:
`build/kernel-filesystem-root-extract.log`,
`build/kernel-filesystem-root-focused.log`,
`build/kernel-filesystem-root-production.log` and
`build/kernel-filesystem-root-full-host.log`.

<a id="validation-2026-11-25-kernel-logger"></a>

## 2026-11-25 — Kernel source and first-class logger owned by Soma

The last executable handwritten production group was Kernel's `src` creation
and first-class `Log` module unpack. Two checked Source roots now own these
initializers, reducing the authenticated handwritten count from 78 to 76
nonblank lines. The remaining inventory consists only of retained explanatory
comments and two `open Lwt.Infix` directives. Those lines still count; the
rewrite is not yet marked complete.

The existing native type-path declaration rejects `(module Logs.LOG)`. Soma
prerequisite `4d487f552d` adds
`OCaml Native Packed Module Type logger := "Logs.LOG"`. A strictly validated
named signature path is used to construct the package type internally. The
existing native handle/type machinery supplies logical opacity and ABI/hash
ownership without a new axiom, logical native evaluator, cast, runtime
representation or arbitrary expression/type escape. Invalid/applied/constrained
signature expressions are rejected, and missing signatures fail host
compilation. Existing type declarations retain their previous output.

The prerequisite passed native and bytecode package identity, complete abstract
signature unpacking, polymorphic members, mutable state, exception identities,
exact faults/promises/context/cancellation, natural Weak ownership and
constructor allocation tests. Nine preceding compiler fixtures pass, and 27
old products plus the complete contract hash report remain byte-for-byte equal
in independent cold extraction. Canonical build/test passed; the prerequisite
was pushed to Soma's default branch before this Kykeon publication.

The source root performs the original `Logs.Src.create` call using the same
name/documentation strings and publishes `src`. Only then does the second
root borrow that public source, call the actual `Logs.src_log`, and expose the
complete typed package through `module Log = (val Checked.body)`. This retains
the original publication boundary instead of constructing both values before
publishing either. No handwritten production OCaml or adapter was added.
The renderer inserts only authenticated compiler output and typed field/module
projections at the original location. Restoring the frozen `998ac88` snippet
restores the entire preceding Kernel file byte-for-byte.

The permanent fixture extracts the actual complete generated region and the
exact frozen source. Typed observers delegate to the real Logs constructors.
An observer inserted immediately after the actual public `src` declaration
requires publication before the logger factory runs. It also verifies exact
construction/fault prefixes and caller context, the actual source and every
public package member (`msg`, `app`, `err`, `warn`, `info`, `debug`), name/doc
literal identity matrices, source/package freshness, and original natural
ownership: retaining only the source does not retain its logger package.
A real reporter receives the same five log records. Across 10,000 public
`Log.info` calls, allocation is exactly equal before/after: 160,096 bytes native
and 400,144 bytes bytecode. The test does not claim equality of the extra
compiler/runtime setup allocation of the two checked modules.

All 1,122 actual production implementation/interface files typecheck with real
Guest and interface-only Mirage dependencies. Full release
`@lx/test/all @lx/test/runtest` passes with preceding assertions, frozen
implementations and resource limits retained. The canonical published compiler
reproduces both complete phase receipts and every product hash byte-for-byte.
The audit validates 364 receipts, 2,194 source hashes, 5,323 products (2,502 unique
compiler products) and all 3,003 preceding local contracts. No guest was booted
or application restarted.

Evidence: `build/{kernel_log_source_root,kernel_logger_root}-extract.log`,
`build/logger-final-focused-results.log`, `build/logger-final-production.log`,
`build/logger-full-host.log`, `build/logger-candidate-receipts.json`, and
`build/{kernel_log_source_root,kernel_logger_root}-canonical-extract.log`.
Compiler evidence is in the workspace's
`.coordination/native-packed-module-{build,focused,regressions-a,regressions-b,
cold-compat,canonical-build,canonical-test}.log` files.

<a id="validation-2026-11-25-kernel-module-aliases"></a>

## 2026-11-25 — Kernel provider module aliases owned by Soma

The largest remaining handwritten declaration group after `abdad40` was
Kernel's 41 provider aliases: 22 in its header and 19 in eight later scopes.
They now come from one Source module with nine explicit namespace phases.
The authenticated inventory falls from 168 to 127 handwritten nonblank
production OCaml lines (Kernel 51 / Shell 76), with zero handwritten production
adapters. Remaining comments and other declarations still count.

A direct `Module Policy := provider` probe showed that ordinary module aliases
cannot be extracted through the current monolithic driver: extraction requests
library extraction instead. The prerequisite Soma change `5e90e184a3` adds
`OCaml Native Module Alias name := "Target.Path"` declarations, described in
Soma's `doc/native-module-aliases.md`. Each has a canonical logical unit body
and native metadata recording its namespace, target, source and declaration
order. It adds no axiom, opaque callable, getter adapter or logical evaluator
for provider modules. Native compilation checks the full module paths and
interfaces. Native ABI and semantic hashes include alias ownership/order/
targets; changing a target changes even the selected program's contract hash.

The compiler emits exact `module Alias = Target` equations into authenticated
`.exports` artifacts. The Kykeon renderer copies these equations, preserving all
nine original lexical phases. It does not reproduce structures or select,
wrap or narrow any provider member. The unused logical unit-marker program
and standalone binding namespaces are omitted from Kykeon's runtime products;
only the actual compiler-produced alias declarations are embedded. A new
checked property proves the markers' canonical unit bodies, retaining all
2,995 earlier contracts and adding one (2,996 total).

Every frozen alias declaration is byte-exact from `abdad40`. Restoring just
the nine generated alias regions reproduces the entire preceding Kernel
file byte-for-byte. Most alias text is naturally identical before/after; the
histogram diff adds 30 marker/banner/formatting lines and removes three lines
whose spacing differed. The 41 lines become Source-owned through real Source
declarations, compiler products, authenticated source/product hashes and
reproducible generation, not an unauthenticated counting exclusion.

The actual Kernel fixture extracts all nine production regions, rejects any
change from the original complete alias equations, and compiles alias-signature
witnesses for all 41 complete provider modules. Native and bytecode tests
compare complete first-class module pointer vectors and all repeated-alias
relations, preserving nominal types and the full public interfaces. Over
10,000 package-vector calls, before/after allocation is exactly 9,840,096 bytes
natively and 9,840,144 bytes in bytecode.

Three existing extractors now recognize the exact authenticated alias region
syntax at their previous boundaries. Their original generic wait wrapper,
exec alias equations and detailed creation factory/wiring checks remain exact.
No frozen implementation, behavioral assertion or resource limit was weakened.
Full release `@lx/test/all @lx/test/runtest` passes after these extractor
updates. Real production typechecking passes for the same 1,118 implementation/
interface files, including actual Guest declarations and interface-only
Mirage dependencies. No guest was booted or application restarted.

The audit reports 345 receipts, 2,119 source hashes, 5,052 products (2,376 unique
compiler products) and 2,996 local contracts. Evidence:
`build/kernel-module-aliases-extract.log`,
`build/kernel-module-aliases-focused.log`,
`build/kernel-module-aliases-production.log`,
`build/kernel-module-aliases-full-host.log` and
`build/kernel-module-aliases-verification.json`.

The Soma prerequisite was built/tested and pushed to its default branch before
this dependent Kykeon publication. The published canonical compiler reproduces
the complete receipt and every product byte-for-byte; see
`build/kernel-module-aliases-canonical-extract.log` and
`build/kernel-module-aliases-candidate-receipt.json`.

<a id="validation-2026-11-25-kernel-public-bindings"></a>

## 2026-11-25 — Kernel layouts and public helpers owned by Soma

Kernel was the largest remaining handwritten production file at 46 nonblank
lines. Five checked Source roots now own its three layout includes, borrowed
`( let* )` operator and generic `wait_until`, `filesystem_perform` and `ret`
helpers. These eight declarations reduce the authenticated handwritten count
from 86 to 78 nonblank lines: Shell 40 / Kernel 38. Comments and the remaining
logger/open declarations continue to count. No handwritten production OCaml,
adapter, new axiom, arbitrary expression escape or narrowed public generic was
introduced. The overall rewrite remains incomplete.

Existing Native Module Include emits the exact original includes of
`Kernel_public_object`, `Kernel_objects.Layout` and `Kernel_proc_layout.Layout`
at their three original phases. Checked Static Invoke preserves the wait
wrapper's optional deadline and generic payload and the filesystem wrapper's
generic result, forwarding the actual dictionaries at full application. Neither
captures a snapshot or wraps the provider's returned value/promise.

An allocation check found that the initial effect-export publication of `ret`
hid the compiler's closed-function approximation. Direct return allocation was
unchanged, but a caller constructing a bind callback allocated an extra 32 bytes
per native call: 2,240,096 instead of 1,920,096 bytes over 10,000 calls. The exact
allocation assertion was retained. Soma prerequisite `d10d0ae383` adds
`OCaml Native Reexport Value name := checked_getter`, emitting the original
typed expression directly from the already checked Static Invoke/borrowed
function descriptor. Canonical unit markers retain the getter dependency
without a native logical evaluator or new axiom. Scope artifacts, complete
polymorphic signatures, declaration order, producer module context, provenance
and ABI/semantic fingerprints are authenticated. Both bind and return use this
transparent publication path. Bind is still the actual `Lwt.bind` function
object; return retains the original `fun value -> Lwt.return value` expression.

The prerequisite passed native/bytecode tests including the composed-callback
allocation regression, generic byte/function values, borrowed functions,
promise/fault/context/cancellation identities and natural Weak ownership. Nine
preceding compiler suites pass. Independent cold extraction reproduces 27 old
products and the complete contract hash report byte-for-byte. Its canonical
build and new fixture passed, and the change was pushed to Soma's default
branch before this dependent publication. The final canonical compiler also
reproduces both Kykeon bind/return receipts and all their product hashes exactly.

The new Kernel fixture extracts the actual includes/bind/return regions and
compares them with the exact frozen `d40b738` declarations. Full module signature
witnesses check all included APIs. Nominal object/descriptor/pipe/process/thread/
VM types and mutable fields are preserved. It checks independent generic bind
domains/results, borrowed factory/function identity, function/byte return
payloads, synchronous versus rejected callback fault phases, caller context,
exact forwarded promises/cancellation, return-payload Weak ownership and
closure sharing.

The existing complete descriptor/readiness and filesystem fixtures now compile
the actual new checked public wrappers. Their original literal-wrapper checks
remain for old input; the new path requires the exact registered generated
region/export shape. All preceding frozen implementations, assertions,
resource limits and diagnostic coordinates remain. Additional checks cover
public-wrapper dictionary retention/release, closure sharing, quiet optional
wait partials and exact generic call allocation. Generic bytes/functions,
live state, pending/settled waits, interrupts/deadlines, continuation faults,
promises/context/cancellation and natural payload lifetimes remain covered by
the existing fixtures.

Original and generated allocations are exactly equal:

| Operation | Calls | Native bytes | Bytecode bytes |
| --- | ---: | ---: | ---: |
| Generic return | 10,000 | 320,096 | 320,144 |
| Bind plus return/callback | 10,000 | 1,920,096 | 2,880,144 |
| Partial bind | 10,000 | 400,096 | 400,144 |
| Generic public wait | 1,000 | 1,696,096 | 1,424,144 |
| Generic public filesystem action | 1,000 | 192,096 | 152,144 |

Replacing only the seven generated regions with their exact frozen snippets
restores the entire preceding Kernel byte-for-byte. The final audit validates
362 receipts, 2,186 source hashes, 5,300 products (2,491 unique compiler products)
and 3,003 local contracts: all 3,000 previous contracts plus include/bind/return
canonical marker proofs. All 1,121 actual production implementation/interface
files typecheck with real Guest and interface-only Mirage dependencies. Full
release `@lx/test/all @lx/test/runtest` passes, followed by the final gate after
the transparent bind export/partial-call check. No guest was booted or
application restarted.

Evidence: `build/kernel-public-{includes,bind,wait,filesystem,ret}-extract.log`,
`build/kernel-public-final-focused-results.log`,
`build/kernel-public-published-production.log`,
`build/kernel-public-{full-host,final-host}.log`,
`build/kernel-public-{bind,ret}-canonical-extract.log` and
`build/kernel-public-candidate-receipts.json`. Initial failing allocation
observations are retained in `build/kernel-public-allocation-diagnostic.log`.
Compiler evidence is in the workspace's `.coordination/native-value-reexport-*`
logs.

<a id="validation-2026-11-25-lifecycle"></a>

## 2026-11-25 — Kernel lifecycle and creation assembly in Soma

Kernel was the largest remaining handwritten production OCaml file. Its
complete lifecycle and process/thread creation setup now lives in
`kernel_lifecycle_root.soma`: the futex table, lifecycle effects, wake/exit
operations, shared creation defaults/factory, creation effects and labelled
process/thread functions. This removes 11 handwritten nonblank production
OCaml lines without adding a handwritten production adapter. The existing
public `Creation` module alias is retained outside the generated region.

The root uses already checked policies and recovers native signatures from
those Source interfaces at the type level. It never executes logical entries
to recover their values. The renderer inserts authenticated compiler output
mechanically in the original unit; it contains no lifecycle/creation policy.

Native physical equality uses the existing qualified symbolic-value binding
for `Stdlib.(==)`. Both equality callbacks still compare threads, including
the callback supplied to process exit. Their separate original sites retain
backend-specific identity/sharing. The two table constructors use the already
published defaulted-function binding (`1a3eac1f62`) to preserve `Hashtbl.create`'s
native optional randomization default. No supporting compiler or platform
change was needed for this port.

### Validation

- The complete original group is frozen byte-for-byte. A focused suite compiles
  it and the actual tracked generated expression with typed leaf observers
  delegating to real checked lifecycle and creation providers.
- All eight initialization stages and their injected failure prefixes match
  with exact exception identities. Futex registries are fresh on each setup.
  Mutable tables/counters, wait handles, guest callbacks, cleanup callbacks,
  effects, default stack, creation factory and public operation functions
  retain their borrowed identities.
- Equality and constructor callback identity matrices match within and across
  initialization in native and bytecode. Structurally equal distinct threads
  remain physically different.
- Real process/thread creation preserves parent state, descriptor/signal table
  creation order, publication, explicit/default thread identifiers, guest
  contexts and shared default stack. Failures preserve exact partial state and
  event prefixes. Public labelled functions are the provider-returned functions.
- Real waiter wakes, translated futex keys, vfork wake/clear, thread removal,
  process status, descriptor cleanup, reparenting and notification match. Exit
  faults preserve exact primitive prefixes, intermediate states and caller
  Lwt context.
- Forced collections compare parent lifetimes through partially applied
  creation, constructor primitives, successful return and injected failures.
  Consumed parent objects are released after invocation.
- One thousand instrumented calls match original allocation totals in both
  modes: empty futex wake 1,184,096 native / 1,016,144 bytecode bytes; empty
  vfork release 824,096 / 680,144 bytes; process creation 2,240,528 / 2,384,576
  bytes; thread creation 1,272,096 / 1,368,144 bytes.
- The existing boxed creation fixture retains the exact frozen creation
  assembly with the current checked policies after validating the generated
  production constructor/operations wiring. Its deliberately different
  context/descriptor types cannot instantiate the concrete root safely.
  Its existing assertions, fault/Weak probes and limits are unchanged; the new
  concrete suite independently exercises the full actual production assembly.
- All real production Lx implementations/interfaces typecheck against actual
  Guest declarations and interface-only Mirage boundaries. Full release
  `@lx/test/all @lx/test/runtest` passes with existing assertions and resource
  limits retained.

The authenticated inventory is 322 receipts, 1,706 source hashes, 4,520 products
and the unchanged 2,995 local contracts. 415 handwritten nonblank production
OCaml lines remain: Kernel 205 and Shell 210, with zero handwritten production
adapters. Shell is now the largest remaining file. No guest image was booted
or application restarted.

Evidence: `build/lifecycle-root-extract.log`,
`build/lifecycle-root-focused-final.log`, `build/lifecycle-root-run.log`,
`build/lifecycle-root-production-final.log`, `build/lifecycle-root-full-host.log`
and `build/lifecycle-root-audit.log`.

<a id="validation-2026-11-25-main-guest-build"></a>

## 2026-11-25 — Build integration after the Soma rewrite merge

The complete `soma-rewrite` history was fast-forwarded to `main` at `781a199`.
A real Solo5 guest build exposed platform signatures that the earlier
interface-only production check did not model: Mirage's RNG has an optional
`g` argument and TCP connection creation has optional `keepalive`.

Both RNG sites and the TCP boot boundary now declare the full native callable
and use Soma's existing defaulted-function operation. Soma prerequisite
`29a52dccfd`, tested and pushed on default `gradual`, uses a typed argument
coercion when all remaining arguments are positional. This preserves the
actual function object when it already has the positional signature and lets
OCaml erase optional arguments when required. Named required arguments retain
the previous complete-schema check and adaptation. No runtime cast, axiom,
handwritten production OCaml or new adapter is added.

The existing compiler named-default fixture passes unchanged on native and
bytecode. A new positional fixture checks borrowed function identity,
invocation-time defaults, changing default state, exact promises and faults,
context, cancellation, sharing, and exact getter/call allocation. The actual
Kykeon I/O-root, syscall-effects-root and boot-platform fixtures pass native
and bytecode, retaining every preceding identity, Weak lifetime, fault,
allocation assertion and frozen reference. Shared host fixtures now expose
the platform type names needed by generated callable schemas; the network
mock models the actual optional keepalive argument and asserts its omission.

Mirage's initial configuration skeleton also rewrote `dune-project` to language
2.9, before compiling a tree with Dune 3.13 generated module-list syntax.
The build now prepares the minimum before configuring Mirage and takes
ownership of that project file so Mirage respects it. Preparation supports
absent files, older Mirage-owned files and existing newer language versions.
Real configuration succeeds. This changes build metadata only.

The complete ownership audit still reports zero handwritten production OCaml
and zero adapters: 364 receipts, 2,194 Source hashes, 5,325 product hashes,
2,504 unique compiler products and 3,003 local contracts. With current build
configuration present, 1,134 first-party ML/Mli files are inventoried. The
Soma-generated `config.ml` is authenticated by exact compiler rendering from
`unikernel/soma.toml`; external Mirage build glue remains separately recorded.

Evidence: `build/post-merge-{source-ownership,ffi-focused-results,
ffi-host-final,rng-io-final-extract,rng-system-final-extract,
net-final-extract,guest-link-verified,shell-smoke-verified}.log` and workspace
`.coordination/defaulted-{coercion-build,coercion-test,positional-test}.log`.
The standard Make attempt redundantly re-extracted unchanged products after
the helper edit; final linking uses the already authenticated current receipts
and products. An early smoke using the old artifact was discarded. The final
smoke is guarded by the new link's successful exit and checks the calculator
baseline and an explicit completion marker in the newly linked guest.

<a id="validation-2026-11-25-parsed"></a>

## 2026-11-25 — Parsed interpreter assembly in Soma

The next largest handwritten function after the command dispatcher was
`Shell.run_parsed`: 43 nonblank lines wiring expansion, parameter evaluation,
substitution, redirection and mutually recursive execution. Its complete body
now lives in `soma/shell_parsed.soma`, with existing typed capabilities in
`shell_parsed_primitives.definition`. The generated code stays in the original
Shell unit to retain its literal pooling and local capability bindings. The
renderer inserts compiler output mechanically; it contains no shell policy.

Supporting Soma changes were tested and published to the `gradual` default
before committing this consumer:

- `71c5558cf3` adds a separate checked recursive-function boundary. Five
  heterogeneous direct functions share prepared labelled views. Native and
  bytecode regressions preserve optional/partial application, callback and
  borrowed-value identity, exact faults, caller Lwt context and consumed-owner
  Weak stages against ordinary OCaml recursion. Two million calls allocate
  only 96 native / 144 bytecode bytes in the measured observation boundary.
- `35d6ddff81` adds one-time native preparation whose consumer may itself
  produce existing checked entries. The result universe remains independent
  of the preparation program. Native/bytecode tests check one preparation,
  repeated borrowed identity and rejected logical inspection. There is no
  logical execution function. Six old receipts remain byte-for-byte identical;
  the recursive support had separately preserved twelve old receipts.

The prior interpreter used its frozen 65,536-byte allocation headroom exactly.
The new closure assembly exposed that limit. Existing Soma simple-command
state callbacks now use typed direct live-state readers and a typed native
record factory; static capabilities are prepared once. State reads still
occur at callback invocation. No new OCaml shim, compiler runtime shell policy,
new axiom, manual cast, policy bound or relaxed assertion was introduced.
The native diagnostic probe measures a 64,760-byte delta against the original,
within the unchanged 65,536-byte limit. The unchanged bytecode gate also passes.

### Validation

- Both actual public-interpreter executables pass all 6,905 original
  differential comparisons, including primitive fault phases, promise/fault
  identity, cancellation, invocation context, literal aliases and GC/Weak
  stages. The 1 MiB capture allocation gate passes in both backends.
- Real production Lx implementations and interfaces typecheck with the actual
  Guest declarations and interface-only Mirage boundaries.
- The complete release `@lx/test/all @lx/test/runtest` gate passes in
  native and bytecode (`build/parsed-full-host.log`), including all 268 shell
  cases and the unchanged resource, alias, lifetime and cancellation checks.
- The receipt/provenance auditor reports 313 receipts, 1,552 source hashes,
  4,290 products and the same 2,995 local contracts. Both complete generated
  Shell regions must reproduce their authenticated compiler products exactly.
- The private-callback fixture copies the actual generated substitution
  expressions and primitive declarations, with a borrowed expansion view at
  its isolated observer boundary. Frozen bodies/assertions/limits are unchanged;
  complete public interpreter calls independently exercise the full assembly.

565 handwritten nonblank production OCaml lines remain: Kernel 313 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/parsed-interpreter-tests-9.log`,
`build/parsed-final-production.log`, `build/parsed-final-allocation.log`,
`build/parsed-full-host.log`, and `build/parsed-audit.log`.

<a id="validation-2026-11-25-program"></a>

## 2026-11-25 — Kernel program-execution root in Soma

`kernel_program_root.soma` assembles the live program effects and the public
`spawn_program`, `run_program` and `run_builtin` entry points. This replaces
14 handwritten nonblank production OCaml lines in Kernel, the largest remaining
handwritten file. The program interpreter, resource providers and logging
implementations were already checked Soma. No handwritten OCaml adapter or
compiler/runtime capability was introduced.

The source explicitly preserves the original preparation order: label the six
providers; prepare builtin logging, the shell factory, and program logging;
build effects; prepare the standalone native runner and launcher. The labelled
spawn entry remains lazy through partial application and constructs its action
before interpretation. The builtin entry supplies the original zero guest
context through a typed native identity with the existing `Guest.ctx = int` ABI.
Native helper declarations reuse checked signatures and are typechecked against
the actual production implementations. The renderer only embeds authenticated
compiler output in Kernel's original compilation unit.

### Validation

- All production Lx implementations and interfaces typecheck against the real
  Guest declarations and interface-only Mirage device boundaries.
- Native and bytecode tests extract the actual tracked generated expression,
  compare it to a frozen copy of the complete original group, and delegate to
  the existing checked providers/interpreter at typed native observation leaves.
- Tests preserve all effect inputs, provider tuple members, logging/shell
  callbacks, constructed action and direct launcher identities. Every one of
  the seven initialization stages preserves evaluation order and exact injected
  exception identity. Partial labelled spawn calls defer all execution until
  their remaining arguments arrive, including reordered labelled arguments.
- Public spawn/run entries retain borrowed arguments, exact immediate, pending
  and rejected promises, synchronous exceptions, cancellation, and invocation
  Lwt context. The builtin retains borrowed arguments, zero context, synchronous
  exception identity and invocation context.
- Forced collections compare original/generated owner Weak phases during
  construction and interpretation and during builtin invocation; consumed owners
  are released after return. Real checked empty child and standalone programs
  retain their original results.
- Ten thousand calls introduce no extra allocation: spawn 960,096 bytes native
  and 1,200,144 bytecode; run 800,096/800,144; builtin 400,096/400,144. These totals
  include the same typed observation instrumentation in both implementations.
- Full release `@lx/test/all @lx/test/runtest` passes with the existing assertions,
  resource limits, original shell/syscall cases and lifetime checks retained.
- Provenance audit: 316 registered receipts, 1,597 source hashes, 4,371 products
  and the unchanged 2,995 local contracts. Generated regions are excluded only
  after full source/product authentication and exact rendering.

528 handwritten nonblank production OCaml lines remain: Kernel 276 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/program-root-generate.log`, `build/program-root-production.log`,
`build/program-root-focused-native.log`, `build/program-root-focused-bytecode.log`,
`build/program-root-full-host.log` and `build/program-root-audit.log`.

<a id="validation-2026-11-25-public-storage-types"></a>

## 2026-11-25 — Public storage type equations owned by Soma

The largest remaining type group after `459009b` was Shell's eight-line VFS
`data` / `kind` / `node` reexport, followed by Kernel's five-line `fimg` record
reexport. Two Source roots now own these 13 declarations, reducing authenticated
handwritten nonblank production OCaml from 127 to 114 lines (Shell 68 / Kernel
46), with zero handwritten production adapters. Other declarations and
comments still count.

The existing `Native Record Alias` command accepts checked logical records;
these are native recursive algebraic schemas, so that command cannot represent
them. The prerequisite Soma commit `23fa9b917c` adds
`OCaml Native Reexport Algebraic storage := owned.member As "Target.Module"`.
It reads the already checked complete schema and emits the existing target's
actual type equations, constructor arities/order, recursive links, inline
records, field types/names and mutability. Schema exceptions and provider/helper
values are omitted, preserving the original selected public surface.

A type-only empty-signature witness additionally requires the target types to
be nominally identical to the owned schema types. Structural similarity is
insufficient: a same-shaped unrelated target is rejected by native compilation.
The witness is emitted in both implementations and interfaces and adds no
public values or helpers. Canonical logical markers retain their checked owner
dependency without new axioms, converters or native logical evaluators. The
existing algebraic renderer's default output remains byte-for-byte unchanged.

The Kykeon renderer embeds the compiler's exact authenticated `.exports`
fragments, dropping the unused logical marker program and standalone binding
namespace. Shell retains every original VFS constructor and mutable field;
Kernel retains the existing image record identity and fields. The complete
frozen declarations are byte-exact from `459009b`; replacing only the two
regions restores both preceding files entirely byte-for-byte. The histogram
diff is 21 inserted / nine removed Shell lines (including one blank separator)
and nine inserted / five removed Kernel lines.

The permanent fixture extracts the actual Shell/Kernel exports and compares
them with those original declarations in native and bytecode builds. It checks
existing and owned nominal equations, every VFS constructor, replacement of
mutable inline payloads, mutable node/image scalar fields, borrowed buffers,
recursive tables/child nodes, image spans/segment lists, and natural Weak buffer
retention/release. Before/after allocation over 10,000 calls is exactly:

| Operation | Native | Bytecode |
| --- | ---: | ---: |
| Node construction | 480,096 | 480,144 |
| Fixture initialization | 560,096 | 2,320,144 |

The equality of initialization allocation verifies that the type witnesses
add no initialization allocation. Production typechecking passes for the same
1,118 actual implementation/interface files, including Guest and interface-only
Mirage dependencies. Shell and Kernel regeneration independently render their
own type exports, so a Shell-only generation does not require an image receipt.
No guest was booted or application restarted.

The audit reports 347 receipts, 2,127 source hashes, 5,082 products (2,392 unique
compiler products) and 2,998 local contracts: all 2,996 preceding contracts plus
two canonical storage-marker proofs. Evidence:
`build/shell-storage-types-extract.log`,
`build/kernel-image-type-extract.log`, `build/storage-types-focused.log`,
`build/storage-types-production.log` and `build/storage-types-full-host.log`.

Full release `@lx/test/all @lx/test/runtest` passes with every earlier assertion,
frozen implementation and resource limit retained. The Soma prerequisite was
built/tested and pushed to its default branch before this dependent Kykeon
publication. Both complete receipts and all products reproduce byte-for-byte
with that published canonical compiler. Each renderer part was also verified
with only its own receipt present, proving independent regeneration. Evidence:
`build/storage-types-candidate-receipts.json` and the
`build/*_type*_root-canonical-extract.log` logs.

<a id="validation-2026-11-25-routing"></a>

## 2026-11-25 — Kernel syscall routing assembled in Soma

The largest remaining handwritten Kernel wiring expression was the syscall
routing table. Its 31 capabilities and the public partially applied dispatcher
now come from `soma/kernel_routing_root.soma`. All policy stays in the existing
checked syscall/provider modules. The tracked Kernel region is mechanically
embedded compiler output; the tuple export adds no handwritten OCaml adapter.

### Supporting compiler capability

Soma default `gradual` received `b92037cec6` before the Kernel integration:

- `OCaml Native Record Alias` shares an existing checked immutable record,
  including ordinary type parameters, with an exact native type equation.
  The syscall routes have fourteen type parameters. Generated ABI checks reject
  missing, extra, reordered, mistyped or mutable fields. Dependent/proof,
  value-indexed, recursive and polymorphic-field shapes are rejected.
- Source constructors, projections and matches use the native record directly.
  Native/bytecode tests check borrowed record/field/callback/result identities,
  exact faults, original allocation and consumed-record/payload Weak phases.
  Callback tests preserve partial application, caller Lwt context, exact
  promise identity and cancellation. Singleton and nested-arrow records pass.
- Ordinary type aliases retain registered native representations. Foreign
  definitions may contain checked type-only helpers; runtime implementations
  remain rejected. The Root metadata recovers its argument/result types from
  the existing checked provider signature. It does not evaluate or unwrap a
  logical entry value, and introduces no new axiom or manual cast.
- Seven existing Kykeon receipts reproduce byte-for-byte. Existing native
  enum/variant/callable/group/preparation tests and legacy OCaml import tests
  pass. Pure record exercises remain assumption-free; the separate native
  program exercise uses only the existing primitive Int63 carrier.

### Validation

- Real production Lx implementations and interfaces typecheck, including the
  actual fourteen-parameter routing record and Guest declarations.
- A focused fixture copies the actual generated routing expression from the
  tracked Kernel unit. The frozen native wiring supplies the comparison.
  Typed leaf observers check every one of the 31 argument identities, the
  returned record and the direct partially applied dispatcher. Both backends
  preserve initialization faults, quiet partial application, return phases,
  exact promise/fault/cancellation and invocation-time Lwt scope.
- Ten thousand public dispatcher calls match the original allocation exactly:
  2,160,216 bytes native and 2,320,264 bytes bytecode in the instrumented fixture.
- Full release `@lx/test/all @lx/test/runtest` passes, retaining all existing
  assertions, resource limits, alias and lifetime observations and shell cases.
- The auditor checks 314 registered receipts, 1,569 source hashes, 4,315 products
  and the same 2,995 local contracts. It excludes the Kernel region only after
  verifying its complete source/product provenance and reproducing its text.

554 handwritten nonblank production OCaml lines remain: Kernel 302 and Shell
252, with zero handwritten production adapters. This checkpoint removes 11
handwritten lines. No guest image was booted.

Evidence: `build/routing-root-production.log`,
`build/routing-root-focused-tests.log`, `build/routing-root-full-host.log`,
`build/routing-root-audit.log`, and `/tmp/soma-record-alias-final-receipts.log`.

<a id="validation-2026-11-25-runtime"></a>

## 2026-11-25 — Kernel thread-loop root in Soma

`kernel_runtime_root.soma` now assembles the thread-loop configuration, its
nineteen runtime inputs and the public `run`/`spawn_thread` entries. This removes
12 handwritten production OCaml lines. The implementation uses the existing
checked runtime, provider and logging modules; there is no new OCaml adapter
or new compiler capability at this checkpoint.

The native declarations recover their types from existing checked signatures.
The page callback explicitly discards the existing `hvm_page` result in Soma.
Callback preparation follows the original OCaml argument evaluation order:
console, signal, block, result, error, then effects and the two runners. Explicit
runner bindings preserve the original run-before-spawn preparation order.
The compiler output is rendered mechanically in the original Kernel unit.

### Validation

- Real production Lx implementations and interfaces typecheck with the actual
  Guest declarations and interface-only Mirage device boundaries.
- Native and bytecode fixtures copy the actual tracked generated expression
  and compare it to the frozen original wiring. Typed leaf observations verify
  configuration words, runtime inputs, prepared logging callbacks and the
  borrowed configuration/effects objects and direct public runner functions.
- All nine preparation stages retain their original order and exact injected
  exception identities. Page calls preserve the owner/address, discard extreme
  native results, propagate exact failures, match consumed-owner Weak phases
  and release the consumed owner after return.
- Runner tests retain invocation-time Lwt context, exact immediate/pending/
  rejected promise and synchronous exception identities, and cancellation.
  The actual checked runtime and spawner also run against a stopped thread.
- Ten thousand public runner calls match the original allocation exactly:
  224 bytes native and 272 bytes bytecode in the focused observation boundary.
- Full release `@lx/test/all @lx/test/runtest` passes with existing assertions,
  resource limits, original syscall/shell cases and lifetime checks retained.
- The provenance auditor checks 315 registered receipts, 1,581 source hashes,
  4,333 products and the same 2,995 local contracts. Generated regions are
  excluded only after complete source/product authentication and exact render.

542 handwritten nonblank production OCaml lines remain: Kernel 290 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/runtime-root-final-production.log`,
`build/runtime-root-focused-tests.log`, `build/runtime-root-full-host.log`,
and `build/runtime-root-audit.log`.

<a id="validation-2026-11-25-shell-arithmetic-root"></a>

## 2026-11-25 — Public Shell arithmetic boundaries in Soma

Shell's arithmetic/token/parameter helper group was the largest remaining
coherent executable group. Five staged Source roots now prepare its token
wrapper, evaluator, public arithmetic, I/O arithmetic and parameter-expansion
wrapper in the original order. This removes 12 handwritten nonblank production
OCaml lines: Shell 105 to 93, Kernel unchanged at 102, total 207 to 195. There
are zero handwritten production adapters and no new handwritten Kykeon OCaml.

The render inserts only authenticated compiler products. Generic public values
are nonexpansive aliases of checked module fields, preserving independent setter
result types and the token helper's open variant rows. The I/O wrapper borrows
the same public arithmetic function object. Parser and formatter getters retain
the original lexical `int_of_string_opt` and `string_of_int` bindings, including
when a caller instruments them. No arbitrary policy expression or manual cast
was added to the generator.

### Supporting Soma capabilities

The tested prerequisites were merged and pushed to Soma's `gradual` default
branch before publishing this dependent Kykeon work:

- `931f8c5a54` adds open native variant rows. Closed rows would narrow the
  original `[> N of int | V of string | O of string]` API. The row family
  preserves width polymorphism; exhaustive `View` is rejected.
- `f1af9202c5` adds typed static prefix arguments at full application and closed
  constructor function getters. The token wrapper creates its three constructor
  callbacks at each original full-call point. Native sharing, bytecode freshness
  and the single observable budget-literal origin are retained. No per-call
  native program or tuple bridge is introduced. The I/O wrapper binds borrowed
  public functions rather than expanding a duplicate arithmetic blueprint.

Both capabilities use appended native metadata, typed generated boundaries,
complete signatures and ABI/source hashes. Neither introduces an axiom or
logical native evaluator. Native/bytecode suites cover independent wider rows,
constructor/literal identity, labels/defaults/generic payloads, direct faults,
exact promises/context/cancellation, exact allocations and natural Weak
lifetimes, including consumed-owner collection inside a target's tail
continuation. Seven existing native API suites pass. Independent cold-cache
comparisons retain 22 older products and their complete contract/witness hash
report byte-for-byte. Both canonical compiler rebuilds and new suites pass.

### Whole-group validation

The complete original declarations are frozen byte-for-byte from `db7cba4`,
excluding only their following blank separator. The focused tests extract the
actual tracked generated region and compile it beside that original, with
typed observers delegating to the real production providers. Native and
bytecode comparisons verify:

- Initialization order and every construction/leaf fault prefix and exception
  identity; the evaluator and all parser/token/expansion/I/O functions remain
  borrowed directly.
- Independent integer, byte-string and function-valued setters through both
  public arithmetic and parameter expansion; independently widened token rows.
- Quiet labelled partials, closure sharing across setup, constructor sharing and
  budget-literal pools, ordered actual arithmetic/expansion effects, state
  mutation and exact raw variable-getter faults.
- Original pending/completed expansion behavior, borrowed result payload,
  cancellation and caller Lwt context.
- The I/O helper retains the same public arithmetic function and evaluator;
  dropping it releases both. Full arithmetic calls release a borrowed getter
  owner at the original stage.
- Exact allocation before/after for 1,000 instrumented calls:

  | Operation | Native | Bytecode |
  | --- | ---: | ---: |
  | Token helper | 31,704,096 | 55,992,144 |
  | Arithmetic | 63,544,096 | 126,256,144 |
  | Parameter helper | 14,376,096 | 26,248,144 |

The existing full-interpreter suite exposed an initial hardcoded formatter
binding: `Stdlib.string_of_int` bypassed its lexical decimal observer. Restoring
the original lexical lookup fixes the trace without changing that suite's
assertions. The focused fixture now observes lexical numeric primitives as
well. Both backends pass the existing 5,545 interpreter state/effect/fault/
map/bind/context comparisons.

Full release `@lx/test/all @lx/test/runtest` passes with all existing assertions
and resource limits retained. All 1,108 real production Lx implementation/interface files typecheck with
actual Guest declarations and interface-only Mirage dependencies. The audit
reports 335 receipts, 2,030 source hashes, 4,845 products and the unchanged
2,995 local contracts (2,289 unique compiler products). No guest was booted or application restarted.

Evidence: `build/arithmetic-*-extract.log`,
`build/arithmetic-root-focused.log`, `build/arithmetic-root-production.log`,
`build/arithmetic-root-instrumented-build.log`, and
`build/arithmetic-root-full-host.log`.

<a id="validation-2026-11-25-shell-dispatch-helpers"></a>

## 2026-11-25 — Shell dispatch helpers owned by Soma

Shell was the largest remaining handwritten production file at 68 nonblank
lines. Its public parsing, command-lookup and external-launch bindings now live
in three checked Source roots. This removes seven handwritten lines, including
the parser's lifetime comment (now documented in its Source), reducing the
remaining authenticated count from 114 to 107: Shell 61 / Kernel 46. There are
no handwritten production adapters. Other declarations and comments still
count; this is not the completion of the overall rewrite.

The existing published Soma compiler (`23fa9b917c`) supplies the necessary typed
Static Invoke, nested Function and labelled Callable capabilities. No compiler
change, handwritten production OCaml, new axiom, expression escape or adapter
was required. The parser root preserves independently instantiated generic
heredoc slots and emits the original full-call expression,
`Fun.id (Shell_api.parsed (Syntax.parse tokens))`. Its public export is a
nonexpansive checked module field alias, avoiding a weak monomorphic slot.

The lookup root creates the builtin callback at full application, reads the
actual lexical `shell_builtins` inside that callback, and borrows the same
provider, IO, output and resolver. The external root retains the public
`io -> argv -> ~stdin -> out` interface and forwards the actual external
runtime dictionary in the original order, without wrapping the result promise.

`render-shell-dispatch-helpers.py` validates complete Source/product receipt
hashes and inserts only compiler-produced fragments at the original location.
Both `soma-shell` regeneration and `audit-production.py` require these products.
Replacing just this generated region with the frozen `35446be` snippet restores
the entire previous Shell file byte-for-byte.

The permanent native/bytecode fixture extracts the actual generated region and
compares it with that exact frozen snippet using typed observers over the real
parser, projection, lookup and external providers. It covers bytes/functions/
references as independent parser slots, absent provider results, a collection
inside projection, live replacement of the IO owner's function state, borrowed
catalog and resolver identities, builtin/public closure sharing, exact leaf
faults and prefixes, quiet labelled partials, pending-promise identity and
cancellation, positive dynamic-context observations, actual spawned command
input/output, natural Weak owner graphs and exact allocation. The original
parser is permissive about several incomplete token sequences; absent-result
projection is therefore exercised explicitly through the typed test observer,
without changing production behavior.

Allocation across 1,000 calls is identical before and after:

| Operation | Native | Bytecode |
| --- | ---: | ---: |
| Parse/project | 1,736,096 | 2,656,144 |
| Build lookup dictionary | 312,096 | 312,144 |
| External forwarding | 104,096 | 104,144 |

The production typecheck covers all 1,120 actual implementation/interface files
with the real Guest implementation and interface-only Mirage dependencies.
The authenticated audit reports 350 receipts, 2,142 source hashes, 5,134 products
(2,412 unique compiler products)
and all 2,998 preceding local contracts. Full release host validation uses
`@lx/test/all @lx/test/runtest`, retaining every prior assertion, frozen
implementation and resource limit. Evidence is in
`build/dispatch-{parse,lookup,external}-extract.log`,
`build/dispatch-helpers-focused.log`, `build/dispatch-helpers-production.log`,
`build/dispatch-helpers-full-host.log`, `build/dispatch-helpers-final-host.log` and
`build/dispatch-helpers-candidate-receipts.json`. No guest was booted or
application restarted.

<a id="validation-2026-11-25-shell-entry-root"></a>

## 2026-11-25 — Shell script entry and public run wiring in Soma

The largest remaining executable group after `35fc518` was Shell's script
entry: five nonblank `script_body` lines, the mutual command/script binding,
and the two-line public `run` function. Three Source roots now own these eight
lines. The authenticated inventory falls from 176 to 168 handwritten nonblank
production OCaml lines (Kernel 92 / Shell 76), with zero handwritten production
adapters. Comments and public type/module aliases still count as handwritten.

The prerequisite Soma commit `343c26c809` extends typed static invocation with
nested `Function callable [body]` expressions and direct assertion-function
getters. A callable's parameters extend the enclosing lexical argument scope;
every captured argument index, body result and callable signature is checked.
The complete instantiated callback signature and body participate in semantic
and ABI fingerprints, including unused input types. There is no arbitrary
OCaml expression string, new axiom, logical native evaluator, runtime callback
interpreter or handwritten policy bridge.

The script body returns the original fully applied `script_complete` call,
with the same lexer/parser/diagnostic and a directly emitted continuation.
Its inner script callback captures the same command, script, IO, input and
output values and applies the original labelled `run_parsed`. The failure
callback retains the original assertion file/line/column. The binding root
returns the actual `Shell_mutual_entry.bind_entries` pair, and public run
borrows that same command callback, top dictionary and exit scope. Its raw
command callback and the two separate `PWD` literals remain inside the
original full-call creation site.

The renderer authenticates all three ordered Source fragments and requires
this group to remain the last Shell declaration group. Restoring its frozen
original text reproduces all preceding Shell bytes exactly. The histogram
diff shows 945 inserted generated lines and eight removed handwritten lines.
The frozen fixture excludes only trailing blank separators. Test-only line
directives preserve the actual original assertion location
`("lx/shell.ml", 28204, 86)` for an exact before/after comparison.

The permanent Native and bytecode fixture extracts the actual production
fragments and delegates through typed observers to the real interpreter,
script-entry, mutual-entry, parsed-script and top-runner implementations. It
checks construction/failure order; borrowed providers and actual returned
mutual pair; all labelled/quiet partials; actual shell, pipeline, nested script,
malformed input and public-command outputs/IO/environment; exact leaf faults;
handler/assertion/diagnostic/PWD alias matrices; exact provider promises and
caller Lwt context/cancellation; and a natural Weak graph showing that public
run retains only its original top/exit/command providers and releases them
when dropped. Before/after allocation over 1,000 calls is exactly:

| Operation | Native | Bytecode |
| --- | ---: | ---: |
| Script body | 47,408,096 | 111,568,144 |
| Public run | 7,104,096 | 6,984,144 |

The host harness now copies the actual production `Shell_runtime.mli`, matching
the already verified production build instead of relying on an accidentally
more general inferred implementation type. No existing assertion, frozen
implementation, or resource limit was changed. Full release
`@lx/test/all @lx/test/runtest` passes, and real production typechecking passes
for all 1,118 implementation/interface files with actual Guest declarations
and interface-only Mirage dependencies. No guest was booted or app restarted.

The audit reports 344 receipts, 2,116 source hashes, 5,023 products (2,353 unique
compiler products) and the unchanged 2,995 local contracts. Evidence:
`build/entry-{body,binding,public}-extract.log`,
`build/entry-root-focused.log`, `build/entry-root-production.log` and
`build/entry-root-full-host.log`.

The prerequisite was built/tested and pushed to Soma's default branch before
this dependent Kykeon publication. The final signature-fingerprint refinement
changed no generated runtime implementation, interface or rendered fragment.
All three final receipts/products were reproduced byte-for-byte by the
published canonical compiler (the `build/shell_entry_*_root-canonical-extract.log`
logs and `build/entry-final-candidate-receipts.json`).

<a id="validation-2026-11-25-shell-header"></a>

## 2026-11-25 — Public Shell header owned by Soma

The complete remaining Shell header group was eleven handwritten declarations:
five provider module aliases, the `tok` / `cmd` / `andor` public type aliases,
the IO layout include, the `spawn` type alias and the borrowed `make_io` factory.
Four checked Source roots now own this group. The authenticated handwritten
production count drops from 97 to 86 nonblank lines: Shell 40 / Kernel 46.
Comments and other declarations continue to count; this is not completion of
the overall rewrite. No handwritten production OCaml or adapter was added.

Existing Native Module Alias and ordinary Source type definitions already
expressed the aliases, generic record-backed types and optional-labelled
factory. The missing capability was a native module include: substituting
fresh record/exception definitions would change the public interface and
exception identities. Soma prerequisite `57b60a1998` adds
`OCaml Native Module Include layout := "Shell_io.Layout"` with canonical unit
ownership, exact native include output, mixed alias/include declaration order,
Source/product provenance, ABI/semantic fingerprints and strengthened generated
interfaces. Interfaces use `include module type of struct include Target end`
to retain abstract nominal type equations. Invalid expressions/module paths
are rejected; missing modules fail native typechecking. No new axiom, logical
native evaluator or arbitrary expression escape is introduced.

That prerequisite passed native and bytecode include tests, eight preceding
regression suites, canonical build/test, and independent cold comparisons of
24 non-module and 27 alias/other old products plus complete contract hash
reports. It was pushed to Soma's default branch before this dependent Kykeon
publication. The canonical test was rerun successfully after the canonical
install build completed; an earlier overlapping invocation encountered a
transient missing compiled Stdlib artifact and was not counted as validation.
Evidence is in `.coordination/native-include-{build,focused,regressions-a,
regressions-b,cold-compat,alias-cold-compat,canonical-build,canonical-test}.log`.

The Kykeon generator authenticates the new declaration manifest and embeds the
compiler's exact five alias equations and exact `include Shell_io.Layout`.
Unused logical unit-marker programs/bindings are omitted. Ordinary Source
`Definition` types retain the original type expressions; their public native
exports are checked type projections, just as public values are nonexpansive
checked field aliases. `make_io` remains the same borrowed function object,
including its optional `spawn` argument and all required callback labels.
No eta wrapper or replacement factory is introduced. Generated identity
functions retain the declared types in extraction; the production header
never calls them.

The new native/bytecode fixture extracts the actual complete production header
and compares it with the exact frozen `fd9871f` declarations. Full alias-module
signature witnesses and first-class package identity matrices cover all five
provider namespaces. Bidirectional nominal type use covers token slots,
commands, chains, spawn callbacks and included IO/channel/output records.
The fixture checks all seven original exception constructor identities and
borrowed payloads, mutable layout fields, default/present optional spawn,
borrowed read/write/action callbacks, quiet labelled partials, natural Weak
callback-owner retention/release and exact factory allocation. Across 10,000
IO factory calls the original and generated headers both allocate 9,440,096
bytes in native code and 10,000,144 bytes in bytecode.

Restoring only the frozen header restores the entire previous Shell file
byte-for-byte. The preceding output-words root's complete receipt and every
product hash reproduce byte-for-byte with the new canonical compiler and
extended type projection renderer. All 1,120 actual production implementation/
interface files typecheck, including real Guest and interface-only Mirage
dependencies. The audit validates 357 receipts, 2,166 source hashes, 5,227
products (2,453 unique compiler products) and 3,000 local contracts, retaining
all 2,998 preceding contracts and adding two canonical namespace/layout proofs.
Full release host validation `@lx/test/all @lx/test/runtest` passes, retaining all
preceding assertions, frozen implementations and resource limits. Evidence:
`build/header-{namespace,types,layout,factory}-extract.log`,
`build/header-focused.log`, `build/header-production.log`,
`build/header-full-host.log`, `build/header-candidate-receipts.json` and
`build/header-prior-output-words-{receipt.json,extract.log}`. No guest was
booted or application restarted.

<a id="validation-2026-11-25-shell-output-bindings"></a>

## 2026-11-25 — Shell output bindings owned by Soma

Shell was the largest remaining handwritten production file at 61 nonblank
lines. Three Source roots now own the complete eight-binding output group:
`lines`, `unlines`, `opt_flags`, `has`, `echo_escapes`, `shell_quote`,
`backslash_quote` and `printf_format`. Moving those declarations and their two
adjacent explanatory comments to checked Source reduces the authenticated
handwritten count from 107 to 97: Shell 51 / Kernel 46. Other comments and
declarations still count, and the overall rewrite remains incomplete.

Seven bindings retain their actual existing provider functions by identity;
there are no eta wrappers or replacement partial applications. The generic
`has : 'a list -> 'a -> bool` keeps its original `List.mem value values` full-call
expression through the existing typed Static Invoke capability. Its type is
not narrowed to the character flags used by some Shell callers. Existing Soma
`23fa9b917c` is sufficient; no supporting compiler change, handwritten production
OCaml, new axiom, expression escape or adapter was introduced.

The checked module renderer now accepts several named field aliases, retaining
its previous single-`body` default output byte-for-byte. The prior public generic
parser root was cold-regenerated: its complete receipt and every product hash
are unchanged. Each new public value is a nonexpansive field alias. Three
separate authenticated regions preserve the original line/flag-and-quote/printf
publication phases around the existing path and scope assemblies. Restoring
only the exact three frozen `9cc9bf3` snippets restores the entire preceding
Shell file byte-for-byte. Production regeneration and the handwritten-source
audit both authenticate all Source/product hashes and reproduce the regions.

The native/bytecode fixture extracts the actual production regions and compares
them with those frozen snippets using typed leaf observers over the real Cmd,
Shell_output, Shell_output_native and Shell_words implementations. It verifies
all seven borrowed function identities, integer/string/reference/bytes/product/
function instantiations of generic membership, structural function-comparison
errors, quiet partials, 50 explicit and 200 deterministic binary output/quote/
format cases, exact leaf exceptions/prefixes, positive Lwt dynamic-context
observations, and all eight independent provider Weak owner graphs. Retaining
each public function preserves the original owner graph; dropping it releases
all its owners. The generic membership function's functor/closure sharing is
also unchanged in both backends.

Allocation across 1,000 calls is exactly identical before and after:

| Binding | Native | Bytecode |
| --- | ---: | ---: |
| lines | 216,096 | 248,144 |
| unlines | 232,096 | 264,144 |
| opt_flags | 816,096 | 896,144 |
| has | 88,096 | 88,144 |
| echo_escapes | 6,360,096 | 6,976,144 |
| shell_quote | 13,488,096 | 15,112,144 |
| backslash_quote | 40,456,096 | 63,360,144 |
| printf_format | 51,592,096 | 84,112,144 |

All 1,120 actual production implementation/interface files typecheck with the
real Guest implementation and interface-only Mirage dependencies. The audit
validates 353 receipts, 2,151 source hashes, 5,167 products (2,427 unique compiler
products) and all 2,998 preceding contracts. Full release host validation
`@lx/test/all @lx/test/runtest` passes, retaining all previous assertions, frozen
implementations and resource limits. Evidence is in
`build/output-{lines,words,format}-extract.log`,
`build/output-bindings-focused.log`, `build/output-bindings-production.log`,
`build/output-bindings-full-host.log`,
`build/output-bindings-prior-parse-{receipt.json,extract.log}` and
`build/output-bindings-candidate-receipts.json`. No guest was booted or
application restarted.

<a id="validation-2026-11-25-shell-predicate-root"></a>

## 2026-11-25 — Public Shell predicates in Soma

After the preceding Kernel execution/bootstrap port, Shell was the largest
remaining handwritten production file (93 lines versus Kernel 92). Its largest
coherent function group was the seven-line `test_eval_with`, one-line default
partial application `test_eval`, and one-line `expr_eval`. Three Source roots
now own these bindings, removing all nine handwritten nonblank production
lines and leaving Kernel 92 / Shell 84, 176 total, with zero handwritten
production adapters. Existing comments, type aliases and other code still
count; there is no cosmetic reclassification.

The prerequisite was built/tested and pushed to the Soma default branch before
this dependent Kykeon port was published. All three candidate receipts/products
were reproduced byte-for-byte by that published canonical compiler.

A first pure Source prototype matched results and call allocation but changed
native closed-function sharing. It was discarded. The prerequisite Soma
change `ffcc7badf5` adds a typed `Static Invoke` argument tree, described in
`doc/native-static-invocation.md` in Soma. The compiler checks public argument
indices, nested borrowed calls, domains, result, labels and generic parameters,
then emits the original direct native function shape without capturing a
runtime getter tuple. It introduces no arbitrary expression escape, new axiom,
native logical evaluator or handwritten production Kykeon adapter.

The `with` root derives `io_get io`, `set_var io`, and `arith_io io` only at full
application, in the original native argument evaluation order, and borrows
those exact callbacks. The `public` root borrows the same exported
`test_eval_with` function, checks its equivalent curried callable view through
typed `Fun.id`, and makes the original two-labelled-argument partial application
with the actual identity functions. The `expr` root returns the actual
expression provider partial application directly. No public API is narrowed
or eta-wrapped as a substitute for the original partial.

The renderer authenticates all Source/product hashes and the three ordered
regions. Restoring only their byte-exact frozen declarations from `93a4f06`
reproduces the entire preceding Shell file byte-for-byte. The histogram diff
contains 1,266 inserted generated lines and nine removed handwritten lines;
ordinary repeated-line diff alignment can report misleading larger hunks.

A permanent fixture extracts the actual production regions and compares them
with the frozen original group (excluding only trailing blank separators) in
native and bytecode builds. Typed observers
delegate to the real checked-command and expression providers and verify:

- Exactly one expression preparation at initialization, its failure prefix,
  the borrowed intrinsic and exact returned callback.
- Native/bytecode closed-function sharing and both original public partials.
- Quiet labelled partials, late IO state, borrowed IO/argument lists and the
  exact derived getter, setter and arithmetic callbacks.
- Actual predicate/expression outputs, environment mutation, default identity
  maps, custom maps, arithmetic/regex options and malformed inputs.
- Original right-to-left IO derivation order, effects-map/native-map order,
  every root leaf fault prefix, exact exceptions and caller Lwt context.
- Natural Weak lifetimes: partials retain their IO owner; dropping partials
  or completing calls releases it.
- Exact allocation over 1,000 calls, for both default and explicit maps:
  7,096,096 bytes natively and 8,640,144 bytes in bytecode.

The authenticated audit reports 341 receipts, 2,097 source hashes, 4,963
products (2,329 unique compiler products) and the unchanged 2,995 local
contracts. Production typechecking passes for all 1,112 actual implementation/
interface files, including Guest and interface-only Mirage dependencies.
Full release `@lx/test/all @lx/test/runtest` passes with every existing
assertion and resource limit retained.

Evidence: `build/predicate-{with,public,expr}-extract.log`,
`build/predicate-root-focused.log`, `build/predicate-root-production.log` and
`build/predicate-root-full-host.log`. No guest was booted or app restarted.

<a id="validation-2026-11-25-shell-scanner"></a>

## 2026-11-25 — Complete Shell scanner, encoding and glob assembly in Soma

Shell was the largest remaining handwritten production OCaml file (210
nonblank lines, versus Kernel's 205). Its complete scanner/word boundary and
pathname expansion group now lives in `shell_scanner_root.soma`, using the
existing checked scanner, encoding and public glob providers. The port removes
32 handwritten nonblank production lines and adds no handwritten production
adapter, policy runtime, axiom or local proof obligation.

The Source constructs the shared scanner effects, binds the public parentheses,
braces, dollar and tilde functions, preserves direct word-helper aliases, and
assembles encoding and pathname expansion. Labelled public arguments retain
full-application preparation. Typed native `Fun.id` values preserve the existing
ordinary dollar/encoding caller boundary: native optimization releases consumed
inputs, whereas bytecode retains its original non-tail caller frame. No logical
entry evaluator is introduced.

The encoder's closed invalid-argument thunk is prepared at its original per-call
phase after the encoding result, with backend-specific closure sharing and the
original diagnostic pool. The defaulted native lookup function preserves
`Vfs.lookup`'s optional follow default; its closed factory is invoked once per
full glob call, rather than hoisting that callback or allocating an effect
program per lookup. The dot literal stays in Shell's original compilation unit.
The renderer only inserts authenticated compiler output.

### Validation

- The complete pre-port assembly is frozen byte-for-byte from `2235adb`.
  A focused suite compiles it beside the actual tracked generated expression
  with typed leaf observers around the real providers.
- Original/current initialization and injected failures have identical event
  prefixes and exact exception identities. Public word helpers remain direct
  aliases. Scanner values and reordered labelled/partial calls agree.
- Encoding returns borrowed results, preserves evaluation/failure order, and
  produces identical per-call error callback and literal identity matrices.
  Genuine tail calls with forced collections confirm that error handling keeps
  the original bytecode source frame and releases consumed native input.
  Inputs are released after the exception in both modes.
- Glob partial application has no leaf effects. Full calls preserve borrowed
  arguments/results, path/sort function aliases, native follow defaults, dot
  pooling, callback sharing and injected glob/lookup failures. Real VFS glob
  expansion agrees across literal, wildcard and bracket patterns.
- One thousand calls have exact original/current allocations: encoding
  59,728,096 native / 154,456,144 bytecode bytes; glob 16,944,096 native /
  24,408,144 bytecode bytes in the instrumented focused fixture.
- Existing public scanner checks pass 1,049,992 comparisons per backend,
  including all two-byte inputs, extreme signed indices, primitive failure/read
  order, borrowed result mutation, diagnostic pools and native/bytecode callback
  Weak probes. Existing shell API checks and their resource limits are retained.
- All real production Lx implementations/interfaces typecheck against actual
  Guest declarations and interface-only Mirage boundaries. The full release
  `@lx/test/all @lx/test/runtest` gate passed with all existing assertions
  and resource limits retained.

The authenticated inventory is 323 receipts, 1,720 source hashes, 4,543 products
and the unchanged 2,995 local contracts. There are 383 handwritten nonblank
production OCaml lines remaining: Kernel 205 and Shell 178, with zero
handwritten production adapters. No guest image was booted or application
restarted. Soma's published `1a3eac1f62` capabilities suffice for this port.

Evidence: `build/scanner-root-extract.log`,
`build/scanner-root-focused-build.log`, `build/scanner-root-focused-run.log`,
`build/scanner-root-existing-build.log`, `build/scanner-root-existing-run.log`,
`build/scanner-root-production.log`, `build/scanner-root-full-host.log` and
`build/scanner-root-audit.log`.

<a id="validation-2026-11-25-shell-scope"></a>

## 2026-11-25 — Shell scope assembly in Soma

Shell was the largest remaining handwritten production file. The complete
scope setup now lives in `shell_scope_root.soma`: canonical data, native
intrinsics, environment effects, the path factory and its live callbacks, and
source effects. This replaces 19 handwritten nonblank production OCaml lines
without introducing a handwritten production OCaml adapter.

The renderer embeds only authenticated compiler output in Shell's original
compilation unit. Each canonical literal keeps its native site; duplicate
`OLDPWD` values retain backend-specific aliases, and newline/NUL bytes retain
exact values. Environment and source providers still prepare on each fully
applied public call. `Native.opaque` keeps the returned-function boundary of
those providers: ordinary extraction otherwise flattens the application and
adds native currying allocations. Source explicitly retains the original
read-path/path/provider evaluation order.

### Soma prerequisites

Soma `1a3eac1f62` was merged and pushed to default `gradual` before this port
used its two generic capabilities:

- Deferred native field getters capture only their owner and read its current
  field chain on invocation. They replace the original environment/directory
  thunks with the same capture size and live reads.
- Named defaulted functions use checked callable schemas to preserve required
  labels and native optional defaults. The lookup adapter remains closed, so
  native sharing and bytecode creation phases match the original callback.

Both features have independent native/bytecode tests covering exact original
allocations, live fields, borrowed values/functions/promises, synchronous
faults, context, cancellation and Weak lifetimes. Malformed declarations are
rejected, native field/result/schema mismatches fail for the intended typed
boundary errors, and same-type field/symbol changes invalidate semantic and
native ABI hashes. Existing closed-factory, assertion, callable-function,
record/variant-alias, literal and contract tests pass. Nine retained cold-cache
products/hash reports are byte-identical. The canonical compiler is built and
its new suites pass. No new logical evaluator, axiom or runtime bridge was
introduced; the separate experimental entry-scope prototype is unused.

### Kykeon validation

The original complete group is frozen byte-for-byte. A focused suite compiles
that group and the actual tracked generated expression with typed leaf
observers around the existing real providers. Checks include initialization
and per-call stage/failure prefixes, exact injected exceptions, all canonical
values and their alias matrix, borrowed native/root/command/script identities,
closed lookup sharing across initialization, current state and position
reads, and published state mutations.

One thousand instrumented factory calls allocate exactly the original totals:
environment 2,192,096 native / 2,176,144 bytecode bytes; path 152,096 / 152,144
bytes; source 1,888,096 / 1,928,144 bytes. These totals include identical test
observers and the existing checked providers.

The command-envelope extractor now copies the actual complete scope root,
observing its native field reads and lookup just as it observed the old path
initializer. No path policy is reconstructed. Existing public scope suites
compile the entire actual Shell unit and retain their behavioral assertions,
resource limits, canonical mutation/alias probes and owner-lifetime checks.
The final production Lx typecheck passes against real Guest declarations and
interface-only Mirage boundaries. Full release `@lx/test/all @lx/test/runtest`
passes with all existing assertions and resource limits retained.

The authenticated inventory is 321 receipts, 1,691 source hashes, 4,502 products
and the unchanged 2,995 local contracts. 426 handwritten nonblank production
OCaml lines remain: Kernel 216 and Shell 210, with zero handwritten production
adapters. No guest image was booted or application restarted.

Evidence: `build/shell-scope-root-extract.log`,
`build/shell-scope-root-focused.log`, `build/shell-scope-root-run.log`,
`build/shell-scope-root-production-final.log`,
`build/shell-scope-root-full-host.log` and `build/shell-scope-root-audit.log`.
Soma evidence is retained in `/tmp/soma-deferred-test-final.log`,
`/tmp/soma-defaulted-test-final.log`, `/tmp/soma-scope-regressions.log`,
`/tmp/soma-scope-contracts-final.log`, `/tmp/soma-scope-canonical-tests.log` and
the receipt located through `/tmp/soma-scope-boundaries-compat-location`.

<a id="validation-2026-11-25-shell-state"></a>

## 2026-11-25 — Shell channel and parameter-state assembly in Soma

Shell was the largest remaining handwritten production OCaml file: 252
nonblank lines, compared with Kernel's 236. `shell_state_root.soma` now
assembles the complete channel and parameter-state group: channel effects and
setter/endpoints, the closed channel, lexical aliases and assignment facade,
checked numeric indexes, state-result interpretation, live parameter reads,
and the four state mutation helpers. This replaces 23 handwritten production
lines without adding a handwritten production OCaml adapter.

The renderer only inserts authenticated compiler output into the original
Shell compilation unit. This retains native literal pooling and assertion
filenames. The two assertions retain their original line 67, columns 13 and
38; their callbacks are prepared in the original right-to-left order. The
negative-index thunk is created at each fully applied index invocation, using
Soma's already published closed thunk factory (`d24d06d12d`). Native and
bytecode retain their different closed-callback sharing behavior.

All business logic remains in the existing checked channel/state/API policies.
Native declarations describe their concrete host ABI and retrieve ordinary
functions or existing native values. The index boundary uses the nonnegative
native index representation expected by the existing state decoder. It does
not add a logical interpreter or a new assumption. The root has no new local
proof claims; the registered 2,995 local contracts are unchanged.

### Validation

- The complete original group is frozen byte-for-byte. A test extractor copies
  the actual tracked generated group, with typed native leaf observers around
  both implementations. Existing tests and their limits remain unchanged.
- Initialization stage/fault prefixes match, including exact injected exception
  identity. Alias exports retain their original function identities.
- Both original assertion payloads match exactly, with fresh exceptions on
  repeated invocation. Negative-index callback identity/creation phases match
  in native and bytecode, with signed integer boundaries included.
- Parameter reads observe current state and positional arguments, status,
  options, missing/nounset variables, and invalid numeric inputs. Assignments
  preserve borrowed strings, partial-call laziness, synchronous failure timing
  and the original state on failure. Local/unset/builtin transitions match.
- Channel endpoints observe live owner fields and replaced channel tables,
  retain installed channel identities, and return exact ready, pending and
  rejected promises. Write arguments are borrowed, closed output retains the
  unit promise singleton, and cancellation reaches the original promise.
- Forced collections compare owner Weak phases through endpoint callbacks.
  Partial endpoints and mutations retain their owners, then release them when
  consumed. Invocation-time Lwt context and exact synchronous faults match.
- Ten thousand instrumented calls allocate exactly the original totals:
  natural indexes 160,096 native / 400,144 bytecode bytes; parameter reads
  10,320,096 / 11,680,144 bytes; channel selection 11,280,096 / 9,840,144 bytes.
  Totals include the existing policies and identical test instrumentation.
- Full release `@lx/test/all @lx/test/runtest` passes with all existing
  assertions, limits, policy comparisons and lifetime witnesses retained.
- All actual production Lx implementations/interfaces typecheck against real
  Guest declarations and interface-only Mirage boundaries.

The authenticated inventory is 319 receipts, 1,656 source hashes, 4,457
products and 2,995 local contracts. 465 handwritten nonblank production OCaml
lines remain: Kernel 236 and Shell 229, with zero handwritten production
adapters. Kernel is now the largest remaining file. The separate experimental
Soma entry-scope prototype is not used by this port; its allocation regression
still needs work before it can support the generic arithmetic exports.

Evidence: `build/shell-state-root-extract.log`,
`build/shell-state-root-production.log`, `build/shell-state-root-run.log`,
`build/shell-state-root-full-host.log`, and `build/shell-state-root-audit.log`.
No guest image was booted or application restarted.

<a id="validation-2026-11-25-soma-only-assemblies"></a>

## 2026-11-25 — Source-owned local assemblies: first Soma-only generation slice

The requirement is that Kykeon's generated runtime OCaml originate in Soma.
Python can orchestrate checking, validate hashes and copy compiler artifacts;
it cannot supply or patch runtime OCaml. The previous byte-provenance audit
also accepted Python-generated facades, so its overall completion claim was
incorrect. This slice fixes the common local assembly renderer, not every
remaining Python emitter.

Soma default `gradual` commit `850c29a0eb` adds checked local assembly
patterns and compiler-owned `.assembly` artifacts. Each of 32 Kernel/Shell
owners now declares its public names and destructuring pattern in `.soma`.
The compiler emits the complete lexical module from its fresh program,
interface and binding products. The manifest binds Source and artifact
hashes, semantic owner contract and ABI/layout identity. Contracts are
captured at the canonical checked-Source hash phase, before library closure.
Python rejects mismatches and copies the artifact unchanged. The former
`render_shell_command` OCaml template and its Python export patterns are gone.

Seven native leaves use the new explicit `External Eta Function` declaration.
The existing `External Defaulted Function` correctly borrows an already
positional function; several original Root expressions intentionally used
closed eta functions instead. Re-extraction exposed a function-identity
failure and a 40,000-byte patch-provider allocation difference. Explicit
Source eta declarations restore the original expressions and exact assertions.
No frozen implementations, behavioral assertions, allocation limits or
natural-lifetime checks were changed. One current-source fixture decoder
recognizes the compiler's existing typed identity getter, requiring the exact
provider target and identical declared/result types; malformed targets,
types, bodies and trailing expressions are rejected.

Completed checks:

- Soma release `@install` build; native and bytecode assembly tests cover
  initialization, generic and flat product exports, complete native records,
  malformed declarations, erased fields, exact promises/faults/context/cancel,
  physical identity, sharing, exact public-call allocation, natural Weak
  release and producer-owned stale cleanup. Existing positional-default
  assertions remain, with explicit eta coverage added.
- Six supporting compiler regression suites: positional defaults, native
  record aliases, value reexports, function groups, function knots and
  native contracts. The final positional/assembly suites were rerun after
  adding explicit eta declarations.
- All 32 fresh compiler fragments equal the former renderer's output after
  substituting only the provenance comment. The four eta-affected modules
  were re-extracted and compared again after their Source declarations changed.
- Both complete tracked `kernel.ml` and `shell.ml` equal `a19a3a7` byte for
  byte after replacing only the 64 provenance comments. Runtime expressions
  and public declarations are unchanged.
- An unannotated module reproduces its complete previous receipt, products,
  contracts, properties and assumptions under the final compiler.
- The final provenance audit validates 364 receipts, 2,194 Source hashes,
  5,389 product hashes and 3,003 local contracts. It inventories 1,134
  production ML/Mli files and 2,568 unique authenticated products, including
  32 compiler-owned local assemblies. It explicitly reports Soma-only
  generation as incomplete.

The final full release host gate (`@lx/test/all @lx/test/runtest`, native and
bytecode, release profile) passed with exit zero. Its log is
`build/source-assembly-final-full-host.log`. The original patch-provider
allocation assertion passes at 584,096/584,096 bytes; the complete descriptor
and readiness suite passes at 1,248,096/1,248,096 bytes. Existing frozen
assertions and resource limits remain intact. The earlier run exposed the
identity/allocation differences above and was interrupted after the fixes
were ready; it is not a passing gate.

Remaining Python OCaml emission includes `render_shell_static_module`,
standalone public facades, outer-boot composition, appended type/value
exports, and shared syscall representation assembly. These need typed
Source/compiler capabilities, not another handwritten adapter or code-emitting
script. Existing external Mirage-generated build files remain separately
identified by the audit. No guest image build, guest boot or app restart is
part of this slice.

<a id="validation-2026-11-25-source-ownership-complete"></a>

## 2026-11-25 — Historical production byte-provenance audit

Correction: the completion claim originally recorded here was too broad.
The audit authenticated generated bytes, including OCaml wrappers emitted by
Python. It did not establish that all runtime OCaml originated in Soma. The
user's Soma-only generation requirement remains incomplete. The 32 local
assembly wrappers are now being replaced by complete compiler-owned artifacts;
other Python facades and appended exports remain. The historical validation
results below describe byte provenance and regression coverage only.

The preceding executable group was Kernel's public source/logger initialization
(`59cf184`, validated in [the kernel logger record](#validation-2026-11-25-kernel-logger)). Its remaining
76 counted lines were 74 explanatory comment lines and two unused
`open Lwt.Infix` directives. This final change preserves 27 complete comment
blocks verbatim in 25 existing checked Soma owners, recorded with original
locations, text and SHA-256 in `ROOT-DOCUMENTATION-OWNERSHIP.json`. All other
bytes in those Source files remain unchanged. Neither root uses any exported
Lwt.Infix operator or Let_syntax; both unused opens are removed.

All 99 affected registered modules were re-extracted with the published Soma
compiler `4d487f552d` on default `gradual`. All 5,323 recorded product hashes,
proof-property sets and assumption sets are unchanged from `59cf184`.
Moving comments changes authenticated Source hashes, without changing compiled
algorithms, generated interfaces or runtime glue. No new handwritten
production OCaml, adapter, policy, axiom, admitted proof, cast or resource
limit was introduced.

Two host extractors previously used removed section comments as boundaries.
Their current-source paths now use existing generated-region markers; their
strict wiring checks, frozen implementations, behavioral assertions and
resource limits remain intact.

### Historical audit scope

`python3 soma/audit-source-ownership.py --json build/complete-source-ownership.json`
first runs the existing authenticated production audit, then inventories the
actual production ML/Mli files, including ignored artifacts. It accepts only
current authenticated products with matching registered receipt hashes,
byte-authenticated Root assemblies, and exact copies of checked outer-boot
renders. It rejects unowned files and tracked OCaml outside production or the
two explicit test roots. External platform files emitted by `mirage configure`
under ignored `unikernel/mirage/` are recorded separately with their hashes,
alongside the existing build-directory exclusions; they are not claimed as
Soma products. This main checkout contains two such files (`main.ml` and an
empty `manifest.ml`), whereas the clean worktree has none. A discarded,
ignored single-root logger callable
was removed; the current two-phase logger products remain authenticated.

| Requirement | Evidence |
| --- | --- |
| All counted production bytes authenticated (not Soma-only generation) | 1,131 actual production ML/Mli files: 1,122 registered generated products, two authenticated Root assemblies, seven checked boot copies; no unowned files |
| Checked Source and generated-product provenance | 364 receipts; 2,194 source hashes covering 1,022 distinct Source inputs; 5,323 product hashes covering 2,502 unique products; 3,003 local contracts |
| Documentation retained in real Source owners | All 27 blocks are present verbatim in registered checked inputs and absent from their old Root locations; all other affected Source bytes unchanged |
| No new assumptions or runtime workaround | Existing receipt trust checks pass; product hashes, properties and assumption sets equal the preceding executable revision; Source declaration audit rejects Axiom/Admitted |
| Public types and production wiring | Standalone production build checks 1,122 actual Lx implementation/interface files, including real Guest, against interface-only Mirage platform dependencies |
| Behavioral fidelity | Full release host targets exercise current and frozen implementations, including native/bytecode API/label/default/generic behavior, phase order, identities, allocations, natural Weak ownership, promises/context/cancellation; preceding assertions and limits retained |
| Supporting capability publication | Required Soma compiler capabilities, most recently typed first-class module packages, are built, tested and pushed on default `gradual` before dependent Kykeon publication |
| Scope and execution | 623 tracked OCaml test/reference files are explicitly excluded; third-party dependencies and existing C remain; no guest boot or application restart |

The host command is:

```
opam exec --switch=kykeon -- dune build --root unikernel \
  --workspace "$PWD/build/host-workspace" --profile release -j4 \
  @lx/test/all @lx/test/runtest
```

Evidence is retained in `build/complete-source-ownership.{json,log}`,
`build/documentation-only-compat.{json,log}`,
`build/documentation-regenerate-final{,-continued}.log`,
`build/docs-*-extract.log`, `build/source-completion-production*.log` and
`build/source-completion-full-host*.log`. The standalone Lx check succeeded;
the optional outer-coordinator extension in the temporary helper could not
run because its old temporary platform fixture was absent. The Lx `@check`
was separately confirmed with exit zero. Outer boot files are authenticated
byte-for-byte; the full host suite includes its existing boot platform and
logging fixtures. No new whole-unikernel platform link is claimed here.

The full release host gate returned exit zero after the creation extractor's
legacy comment boundary was corrected. Earlier successful checks were reused
by Dune; no behavioral assertions or reference implementations were changed.
The complete audit also rejects the actual obsolete logger callable when
temporarily restored, then passes again after its removal (evidence:
`build/source-ownership-stale-product-rejection.log`).

<a id="validation-2026-11-25-syscall-effects"></a>

## 2026-11-25 — Kernel syscall effect assembly in Soma

Kernel was the largest remaining handwritten production file (205 nonblank
lines). The complete event, signal, network, process-call, signal-call, futex
and system-service assembly now lives in `kernel_syscall_effects_root.soma`.
This removes 48 handwritten nonblank production OCaml lines, using the existing
checked policies and published Soma capabilities. No handwritten production
adapter, policy runtime, axiom or local contract is added.

The Source recovers native signatures from the checked providers, borrows the
live resources, and returns their factories and operation functions directly.
The optional public event/process APIs retain their provider-returned labelled
functions. The generic `ret` function and public module aliases remain outside
the compiled region. The wait function keeps its original polymorphic result
API: its unit and process-result instantiations are separately typed inputs.

Socket runners retain their distinct read/write type instantiations. The
returned native callback handles are borrowed through typed identity bindings,
preserving function identity without a handwritten cast or wrapper. Logging
partials are prepared in the original right-to-left argument order. Native
opaque identity boundaries preserve their preparation/arity. The network
assertion's closed factory runs at the original full-construction point and
retains `kernel.ml:7457:47`. Unsupported syscall tables remain fresh per setup.
The renderer inserts authenticated compiler output in Kernel's original unit.

### Validation

- The whole original group is frozen byte-for-byte from `d51e7b8`.
  Focused native/bytecode suites compile it beside the actual tracked generated
  expression with typed leaf observers delegating to the real providers.
- All 17 original initialization stages, and an injected failure at each stage,
  have identical prefixes and exact exception identities. More than 100 native
  inputs retain their borrowed identities. Prepared signal/address functions,
  every returned effect factory, the unsupported table and syscall loggers
  are returned directly. Closed assertion callback sharing across setups and
  the original file/line/column match in both modes.
- Concrete system-service checks cover clocks/time/sleep, affinity, uname,
  limits, usage, times, sysinfo, RNG and yield. Every observed primitive fault
  preserves invocation/promise phase, exact exception, prior memory effects
  and Lwt context. Pending waits propagate cancellation and match the original
  process/thread/argument Weak lifetimes; all are released after cancellation.
- Real futex operations retain table/list/wakeup and interrupt identities,
  physical thread equality, settled promises and live mutations. Real network
  factories observe the original owner and use its object read/write functions.
- Event object creation/flags/default path, descriptor installation/cloexec and
  borrowed lookup agree. Process labelled factories return real process/thread
  IDs. Signal-pending syscalls, IPv4 socket-address round trips and diagnostic
  rendering have identical results, ordered effects and memory state.
- One thousand factory calls match allocation totals exactly (native/bytecode
  bytes): events 752,096/704,144; process calls 432,096/448,144; signal calls
  752,096/760,144; futexes 296,096/288,144; system services 936,096/304,144.
- The older boxed system/futex fixtures cannot instantiate a root whose actual
  native thread/wakeup types differ from their models. Their extractors now
  validate every concrete compiled getter target, preparation and complete
  service application, then retain the exact frozen applications around the
  current checked generic providers. The envelope fixture similarly validates
  both compiled logger preparations before retaining its frozen logger model.
  Assertions, probes and resource limits are unchanged. The full actual root
  is covered independently by the concrete suite above.
- Existing wait/futex and system regressions pass in native and bytecode,
  including extreme values, large-input limits, Weak lifetimes, interruptions,
  contexts and promise/cancellation identities. All real production Lx sources
  typecheck against actual Guest declarations and interface-only Mirage
  boundaries. Full release `@lx/test/all @lx/test/runtest` passes.

The authenticated inventory is 324 receipts, 1,761 source hashes, 4,590 products
(2,197 unique) and the unchanged 2,995 local contracts. There are 335 handwritten
nonblank production OCaml lines remaining: Shell 178 and Kernel 157, with zero
handwritten production adapters. Shell is now the largest remaining file.
No guest image was booted or application restarted.

Evidence: `build/syscall-effects-root-extract.log`,
`build/syscall-effects-root-production.log`,
`build/syscall-effects-root-focused-build.log`,
`build/syscall-effects-root-focused-run.log`,
`build/syscall-effects-root-boxed-build.log`,
`build/syscall-effects-root-boxed-run.log`,
`build/syscall-effects-root-full-host-final.log` and
`build/syscall-effects-root-audit.log`. The initial full-host log records the
obsolete envelope extractor anchor; the final full gate completed with exit 0.

<a id="validation-2026-11-25"></a>

## 2026-11-25 — Complete Shell command dispatch in Soma

`Shell.command_body` was the largest remaining handwritten function, roughly
140 nonblank lines. Its complete builtin selection and callback/effect assembly
now live in `soma/shell_command_dispatch.soma`. The tracked Shell region is
compiler output, embedded mechanically in its original unit so its literals
and local native capabilities retain their observable identities. No new
handwritten production OCaml or adapter was added to Kykeon.

Three reusable supporting capabilities were tested and published to Soma's
`gradual` default before integrating the Kykeon consumer:

- `cd268d6484`: checked static native float literals, without introducing a
  logical float assumption or runtime parsing. Separate literal declarations
  preserve the original bytecode distinction between the two `60.` sites;
  native compilation keeps its original constant pooling.
- `b1ffe93db9`: exact native type equations for existing checked payload
  variants. The public command envelope and builtin kind stay shared, with
  borrowed strings/lists and no conversion allocations. Incompatible native
  constructor sets, order, payload types and arities are rejected.
- `02de5028f5`: literal-bearing native functions can defer application until
  every argument is present. This keeps `Printf.sprintf` buffer allocation at
  each complete call rather than sharing a partially prepared formatter.
  Independent native/bytecode tests cover repeated partial use, borrowed
  arguments/results, exact faults/promises, cancellation, dynamic context and
  the original direct-call allocation. Float tests exercise distinctly named
  public checked exports as well as their native declaration paths.

Ten existing Kykeon receipts reproduce byte-for-byte with the supporting
compiler. The original 2,995 local contracts remain unchanged. No new axioms,
manual casts, policy fuel/bounds, C policy or Python command policy were added.

### Validation

- Complete release host `@lx/test/all @lx/test/runtest`: passed in native and
  bytecode, including both sets of 2,231 clock comparisons and 49,786 utility
  comparisons; all 268 shell cases pass.
- Actual public interpreter: 6,905 frozen-original differential comparisons
  pass in each backend, including GC/Weak, invocation/bind/report phases,
  exact failure/promise identity, dynamic Lwt context and cancellation.
- Original public Scope callback/output/preparation lifetime comparisons pass
  in both backends. Catalog literal/list-suffix alias matrices and actual
  complete-Shell owner/resource probes also pass.
- All real production Lx implementations and interfaces type-check with the
  production Guest declarations and interface-only Mirage device boundaries.
- Fresh audit: 312 registered receipts, 1,538 source hashes, 4,265 products and
  2,995 local contracts. `soma/audit-production.py` excludes generated regions
  only after checking every source/product digest and reproducing their exact
  tracked text through the authenticated renderers.

The test extractors now copy the actual compiler-produced command arms and
native bindings into their existing primitive observation models. No frozen
command policy, assertion or resource threshold was weakened. The envelope
primitive facade accepts and forwards Vfs's existing optional `follow`
argument; its original observations are unchanged. The complete production
Shell is still exercised independently of these isolated projections.

608 handwritten nonblank production OCaml lines remain in Kernel and Shell,
with zero handwritten production adapters. This checkpoint removes 138 lines
of handwritten production code. No guest image was booted for this checkpoint.

Evidence is in the validated worktree's `build/command-dispatch-full-host-3.log`,
`build/command-dispatch-production.log`, `build/command-dispatch-audit.log` and
`build/full-literal-compiler-compat.log`.

<a id="validation-2026-11-26-block-record-view"></a>

## 2026-11-26 — Source-owned block-device record view, 2026-11-26

The public Block `t` record equation is now emitted by Soma's existing checked
native record-reexport capability. `blk_public_types.soma` selects the typed
publication in `blk_public_types_primitives.definition`, which references the
original `blk_policy_native.device` schema. The complete compiler-owned type
artifact is authenticated and concatenated, unchanged, with the complete
original Block implementation and interface. Python no longer parses record
fields from generated OCaml or formats a type declaration.

All five public fields remain: sector, size, read_sectors, cache and mutable
order. The record remains the original canonical storage type. All original
helpers, brands, entry points, labelled factory and generic iter signatures
remain. No wrapper, conversion, copied record, new runtime owner, handwritten
production adapter, axiom, trusted native law or compiler change was added.
The new producer publishes no ML/Mli/binding compilation units; its canonical
schema and callable units already exist and retain their original bytes.

The producer and consumer both authenticate the original policy's entire
Source receipt, Mli, owned-record manifest and canonical schema bytes. The
consumer authenticates the publication's entire Source receipt, complete
artifact and typed manifest, and checks the public name and canonical owner.
The build rules generate the publication before Block, include every relevant
Source/expectation/definition dependency, and update both generation entrypoints.
The generic type-publisher check now reports a missing publication explicitly.

Validation completed:

- The new Source producer and original Block producer extract successfully,
  with the existing proof/assumptions audits. The original required proof
  contract/witness pair and assumptions are unchanged.
- Complete before/after production ML and Mli syntax trees are identical, with
  no omitted declarations or AST rewrites. Differences are comments, whitespace
  and redundant parentheses. All original non-facade Block products and every
  upstream block-policy product, including schema/callable units and bindings,
  remain byte-identical.
- Both complete actual Solo5 Block implementations compile against their full
  interfaces. Reciprocal module constraints accept the entire APIs in both
  directions, including record labels/mutability, factory labels, generic iter
  and every retained helper/brand declaration.
- The existing frozen native/bytecode block suites each pass 2,415 comparisons,
  preserving cache/read behavior, aliased buffers/state, primitive fault prefixes,
  pending/failed promises, cancellation, production entry points and natural
  resource lifetimes. Existing assertions and independent references are intact.
- Soma's existing owned-record publication fixture passes in both backends,
  including complete recursive/mutable APIs, canonical nominal identity, original
  exception slots/payloads, exact allocation and natural Weak release, malformed
  publication rejection, Source/product authentication and stale cleanup.
- `soma/test-block-record-publication.py` runs 12 real-extraction rejection gates:
  upstream Source/interface/manifest/schema corruption, publication Source/
  artifact/manifest corruption, wrong canonical owner, and missing/renamed type
  publication. Producer-side upstream Source/interface failures are also covered.
  Every failure preserves all prior products and receipts. A missing publication
  uses a valid checked native declaration in its place, ensuring the gate tests
  the missing view rather than a Source syntax error.
- The Make dry-run for `lx/blk.ml` selects policy, publication and Block in order.
  No guest image was built, installed, restarted or run.

Ignored local evidence is under `build/block-record-*` and the sibling
`.coordination/block-record-owned-publications.log`. The original complete
Block products and receipt are backed up in `build/block-record-before`.

Active production Python emission falls from 98 implementation-block lines ->
37 OCaml declaration lines to 80 -> 23. The largest remaining group is the
Mem/Stubs record equations and module aliases (10 OCaml lines). Dormant bootstrap
strings and comment/banner ownership still require review, so the overall
Soma-only objective remains incomplete.

<a id="validation-2026-11-26-boot-optional-doc"></a>

## 2026-11-26 — Boot option documentation forwarding from checked Soma

Boot argument registration now declares its optional Cmdliner `doc` forwarding
in `boot_outer_arguments_native.definition`. The Python-written `Platform.info`
function is removed. Native callback checking derives its argument types and
optional label; the generated binding invokes `Cmdliner.Arg.info` directly.
No Kykeon handwritten OCaml adapter, runtime operation or axiom is added.
Supporting compiler commit: Soma `d3af353045` on default branch `gradual`.

Validation:

- Soma builds with `@install`. The optional callback fixture passes in native
  and bytecode: exact option boxes, generic bytes/functions, multiple option
  labels, quiet partials, original promises/context/faults/cancellation,
  allocation against the previous callback recipe and natural Weak phases.
  Invalid declarations and an incorrect actual OCaml optional ABI are rejected;
  semantic/ABI fingerprints include the optional forwarding distinction.
- The existing callable fixture passes unchanged in both modes, preserving
  labels/defaults/partials, borrowed values, exact faults/promises/context,
  allocation and consumed-owner Weak phases.
- The actual boot registration/Mirage platform fixture passes native and
  bytecode against unchanged independent Cmdliner registration and provider
  oracles. Original defaults and registration/getter order are retained.
- Before/after complete boot publications compile against the actual production
  Lx/Cmdliner interfaces. Bidirectional module-type witnesses preserve their
  full public signatures. Their complete executable syntax trees agree after
  inlining only the removed private `Platform.info` forwarding function.
- The existing boot argument theorem contract/witness and assumption set are
  unchanged. Cold extraction of unannotated `kernel_public_ret_root` and
  previously annotated `boot_outer_services` reproduces their complete receipts.
- The complete source/provenance audit passes: 368 receipts, 2,244 Source hashes,
  5,512 products, 3,041 required contracts and 55 compiler-owned assemblies.

This is an incremental removal from the largest remaining Python renderer.
Boot's shared console literal, argument publication, coordinator prelude/local
functor application and the other legacy emitters remain. The audit continues
reporting `soma_only_generation_complete: false`; authenticated Python output
is not counted as Source-owned generation.

Logs are under ignored `build/boot-optional-*` and sibling
`.coordination/optional-callback-*`. Only generated source copies and host
fixtures were rebuilt; no guest image was rebuilt, installed or restarted,
and no marketplace was changed.

<a id="validation-2026-11-26-boot-publication"></a>

## 2026-11-26 — Source-owned boot publications — 2026-11-26

The complete outer boot execution, logging, network and setup publications now
come from Soma. Each `.soma` declares its public Source members and lexical
scope; the network/setup declarations also select their original Mirage
functor parameter and signature. Supporting compiler commit: `f9b4e1303c` on
Soma's default branch `gradual`.

The compiler retains each local checked module, uses its actual allocated
member names, captures the typed callable modules locally, and emits the
complete compilation unit. Source selects the ordered public fields, `Lx`
open and functor scope. The generator authenticates and copies the artifact;
it no longer constructs those four OCaml wrappers or their callable modules.
Standalone callable copies are omitted only after their authenticated complete
bytes are found unchanged inside the checked assembly. The regular Makefile
copy rules publish the same bytes to the four outer boot files.

Scope metadata is separate from existing assembly objects. It participates in
main's checked layout/ABI identity without changing existing metadata shapes.
No new production adapter, native operation or trusted assumption was added.
Existing runtime implementations and proof files are unchanged.

### Validation

- The final Soma compiler builds with `@install`.
- The new lexical-scope fixture passes in native and bytecode against an
  independent former publication recipe around fresh extraction. It checks
  abstract functor types, optional callable types, original value/function and
  owner/input identity, single ordered initialization, caller context, exact
  pending promises, cancellation, synchronous/initialization exception identity,
  exact call allocation and natural Weak retention/release.
- Invalid owners, names/paths, duplicate opens/parameters/scopes, reserved
  parameter names and escaping type publication fail Source checking. Direct
  and nested polymorphic exports are rejected for this expansive lexical form;
  their types are never silently specialized. The existing static assembly
  fixture retains its unrestricted generic checks and passes in both modes.
- Source/artifact/ABI/layout hashes and checked-owner contracts agree. Changing
  only a lexical open changes main's semantic identity.
- Existing local assembly and static exception fixtures pass in both modes
  with their original generic, allocation, lifetime, fault and cleanup checks.
- A real OCaml parser plus `Pprintast` confirms identical complete syntax trees
  for all four former and new publications. Comments/formatting differ; all
  executable definitions, module scopes, signatures, projection/initialization
  order, literals and callable helper definitions are unchanged.
- Every previously required proof contract/witness and assumption set for the
  four modules matches its baseline. Full receipts reproduce identically under
  the final compiler. An unannotated cold client (`kernel_public_ret_root`)
  reproduces its complete pre-change receipt.
- Actual `boot_outer_platform_test` passes native/bytecode Cmdliner registration,
  typed Mirage provider and UDP-label ordering checks. `boot_outer_logging_test`
  passes severity, exact message and lazy clock/memory provider checks. Each
  `boot_outer_flow_test` passes 360 result, live environment, alias, fault,
  cancellation and Lwt-context comparisons. Frozen references and assertions
  are unchanged.
- The complete provenance audit passes: 365 receipts, 2,208 Source hashes,
  5,450 products, 3,031 required contracts, 1,134 production ML/Mli files and
  2,623 unique authenticated products. Compiler-owned assemblies increase from
  50 to 54 (32 local, 18 static, four public). The inventory separately verifies
  the four outer copies match their compiler `.assembly` artifacts exactly.

Logs are in ignored `build/boot-publication-*` and sibling
`.coordination/lexical-publication-*`. Only generated source copies and host
fixtures were rebuilt. No guest image was rebuilt, installed or restarted;
no marketplace was changed.

### Remaining generation work

The audit still reports `soma_only_generation_complete: false`. Boot's argument
registration adapter/console literal, services tuple projection and coordinator
prelude/local functor application still need checked Source publication. The
boot renderer shrinks from 71 to 57 lines, with four of its seven cases removed;
its 22-line console-literal emitter remains. The largest remaining individual
renderers are Findx and Textutil (66 lines each), followed by Sed (63), Pinbox
(58) and boot (57). Thirteen root/boot renderers, two syscall-sharing helpers and
additional inline declaration/literal paths remain. These counts are not a
percentage of exclusive Soma ownership or a claim of end-to-end verification.

<a id="validation-2026-11-26-boot-services"></a>

## 2026-11-26 — Source-owned boot services publication

Boot services now selects its four nested tuple fields and the separate
`lay_down_system` function in checked Soma declarations. Soma emits the complete
lexical `Checked` module and publication. Python authenticates/copies that
artifact and no longer constructs this wrapper. Boot arguments and coordinator
remain Python-authored; exclusive Soma generation remains incomplete.

Validation:

- Soma builds with `@install`. Lexical, global-static and legacy-local assembly
  fixtures pass native and bytecode, including shape/collision rejection,
  original objects/functions, ordered initialization, exact call allocation,
  promise/context/fault/cancellation and natural Weak ownership checks.
- OCaml parsing/pretty-printing confirms the complete former/new executable
  syntax trees are identical after alpha-renaming only the three inner tuple
  locals. Public names, native binding bytes, initialization and projection
  order are unchanged. Comments and formatting differ.
- Both complete publications compile against the actual production Lx CMIs.
  Module-type witnesses check their entire inferred public signatures in both
  directions, preserving the existing types without specialization.
- All former required proof contracts/witnesses and assumption sets match.
  The generated source copy matches the complete compiler assembly bytes.
- Full source ownership/provenance audit passes: 368 receipts, 2,244 source
  hashes, 5,512 products, 3,031 contracts and 55 compiler-owned assemblies.
  It explicitly reports `soma_only_generation_complete: false`.

Ignored logs/artifacts are under `build/boot-services-*` and sibling
`.coordination/public-projections-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.

<a id="validation-2026-11-26-boot-static-data"></a>

## 2026-11-26 — Boot arguments published entirely by Soma

Soma compiler support is published on default `gradual` at `e32f44ccaf`.

The boot argument module now declares its complete static assembly and lexical
`Lx` scope in Source. The generic console-alternative recipe lives in
`soma/boot_console_recipe.soma`; a checked native static-data directive stages
its list and constructor inputs as one shared compiler-owned constant.

Python's `boot_console_literal` parser/emitter is deleted. It no longer
inspects extracted function syntax, recognizes enum constructor expressions,
builds a replacement literal or emits the arguments module wrapper. The build
driver authenticates the new static-data manifest and copies complete compiler
products. It accepts only the expected hashed data filenames. The production
module's public `create` API and registration behavior are preserved.

The old internal console helper and the unused tuple part of internal
`soma_main` are removed from extraction. The required `original_console_order`
statement and proof remain unchanged and are checked again. Their fingerprints
change because their implementation dependency is now an alias of the generic
Source recipe; this is not a claim that those fingerprints are unchanged.
The module's trusted assumptions remain the existing primitive integer type.

Validation:

- Soma release `@install` build and the new static-data fixture pass. Native
  and bytecode checks cover literal contents, all byte values, word boundaries,
  generic/contravariant types, abstract functor scopes, standalone reexports,
  sharing, exact original objects/promises/context/fault/cancellation phases,
  exact read/factory/call allocation and natural consumed-owner Weak release.
  Invalid types, effects, forged handles and runtime/native reads are rejected.
  Manifest byte authentication, semantic/ABI sensitivity and safe stale-file
  cleanup pass.
- Existing static-invocation and lexical-scope fixtures pass in both backends.
  Cold boot-services and public-ret clients reproduce their complete previous
  receipts byte for byte under the final compiler.
- The actual Cmdliner/Mirage boot-platform fixture passes in native and
  bytecode. Actual production Lx/Cmdliner compilation passes with bidirectional
  before/after module compatibility witnesses.
- An independent OCaml parser compares the complete before/after assembly.
  After accounting for the removed private helper/internal main tuple and
  replacing the old private constant reference with the generated global
  reference, all other executable/interface AST is identical. The old literal
  and new constant are independently parsed and equal.
- Full provenance audit: 368 receipts, 2,246 Source hashes, 5,516 product hashes
  and 3,041 local contracts; 1,135 production ML/Mli files, 2,653 unique
  authenticated products and 56 compiler-owned assemblies (32 local, 20 static,
  4 public). No handwritten production adapter was added. The new `.ml` file
  is compiler output.

This is another completed slice, not exclusive Soma generation. The audit still
reports `soma_only_generation_complete: false`. Thirteen Python root renderers
remain; by function length the largest is `render_pinbox_root` (48 lines), then
workspace/TTY/guest (46 each), regex and the remaining boot coordinator (45).
Additional inline Python publication/representation assembly also remains.

The verification-plan work previously merged at `300003b` is retained: 35
classified mandatory invariants across ten modules, including workspace entry
validation/unique paths, decoder field accounting and VFS component
normalization. Its open arithmetic and native-boundary proof obligations remain
documented in `VERIFICATION-PROGRESS.md`.

Logs are in ignored `build/boot-static-data-*` and sibling
`.coordination/static-data-*`. No guest image was rebuilt, installed or restarted,
and no marketplace was changed.

<a id="validation-2026-11-26-catalog-literal-declarations"></a>

## 2026-11-26 — Whole catalog declarations from Soma

`shell_catalog.soma` now requests a complete `OCaml Native Literal Declaration`
for each of `builtins` and `shell_builtins`. The real compiler printer emits the
entire original binding and signature as authenticated declaration artifacts.
Python copies each whole artifact into the existing Shell region. It no longer
constructs `let` headers or slices expressions for production output.

The compiler permits only closed native constant syntax with self-contained
native signatures. It preserves generic empty containers. It rejects functions,
global/runtime dependencies, unrelated owners, duplicates, erased/ambiguous
declarations and nominal signature dependencies needing other declarations.
Separate metadata leaves existing descriptor layouts intact. Source, owner
contract, original symbol, allocated name, both artifacts, full fresh ML/Mli and
native ABI identity are authenticated. Imported entrypoints do not inherit a
different main's publications; stale matching products are cleaned.

The generator also stops adding Python comment banners to the standalone
catalog implementation/interface, so their bytes match whole compiler products.
There is no new runtime module, imported constant pool, runtime list builder,
converter, adapter, logical axiom or native law.

Validation:

- Soma release `@install` build passed. The new fixture passed native and
  bytecode: complete original ML/Mli bytes unchanged; each whole declaration
  and the complete receiving-unit AST identical to the independent original
  declaration oracle; reciprocal full APIs; unrestricted generic empty lists;
  pairs/options/characters/escaped strings; original same-unit string sharing
  and static list identity. Factory allocation matched exactly at 64,096 native
  and 96,144 bytecode bytes per 1,000 applications; call allocation and natural
  Weak retention/release phases also matched.
- Typed owner/dependency/duplicate and runtime/global/nominal-signature
  rejection passed. The Source extraction-mapping probe confirmed Soma installs
  its canonical mappings before printing: an attempted `false -> true` override
  still publishes the actual closed `false` declaration. Source, artifacts,
  complete inputs, ABI and owner-contract authentication, owner fingerprint
  sensitivity, import isolation and stale-file cleanup passed.
- Existing canonical-include and publication-frame fixtures passed in native
  and bytecode during integration.
- Actual catalog extraction retained all 14 original mandatory theorem
  contract/witness fingerprints and the empty assumption inventory. Standalone
  catalog ML/Mli stayed byte-identical after removal of their Python banners.
  The complete tracked `Shell.ml` stayed byte-identical, including both
  declaration regions and every byte outside them.
- `soma/test-catalog-literal-declarations.py`: ten real-extraction rejection
  cases passed for missing/incomplete inventory and corrupted Source, binding,
  signature, raw implementation/interface, identity, owner contract and ABI.
  Prior products remained unchanged and no receipt was published on rejection.
- All original renderer assertions passed, with artifact coverage expanded.
  Seven test methods include ten additional rehashed-corruption scenarios for
  changed values, extra executable code, names, signatures, complete inputs,
  identity, owner contract, filename escape, inventory and malformed metadata.
- The unchanged full-Shell `shell_catalog_test` passed 14,438 checks in each of
  native and bytecode. These cover all 75/41 ordered names, complete literal and
  list-suffix alias matrices, backend-specific cross-Scope literal mutation,
  real full-Shell functor reloads and unsafe tail mutations, static suffix Weak
  retention, Bootlayout and borrowed names, compgen/type/which/command-v,
  exec-simple and consumer mutation effects. No oracle or assertion was reduced.
- Production ownership audit passed: 378 receipts, 2,387 Source hashes, 5,873
  products and 3,055 local contracts; zero unowned nonblank production OCaml
  lines in five tracked files and zero tracked adapters. Receipt coverage does
  not establish Soma-only generation.

The measured active remainder is four nonblank Python emitter-block lines
producing two OCaml declarations, the Glob policy aliases. Dormant bootstrap
emitters and comment/banner ownership still need cleanup. The full objective
remains incomplete. No guest image build, install, restart or market change
was performed.

<a id="validation-2026-11-26-cmd-publication"></a>

## 2026-11-26 — Cmd facade emitted entirely by Soma

`render_cmd_root` is deleted. A separate `cmd_public_facade` producer now emits
Cmd's complete facade from `cmd_publication.definition`: the original context
record view, getopt argument variant, seven original partial applications,
13 direct function aliases and the original getopt tuple member. Python copies
and concatenates complete checked type and value artifacts. It no longer parses
an owned record or the generated getopt interface to print OCaml declarations.

The initialized value artifact is copied directly after the type declarations,
and its standalone canonical module is omitted. Its whole bytes have already
been authenticated against the compiler's initializer manifest. This preserves
the original module scope, initialization order, fresh partial applications and
ownership without an extra global wrapper module. Private publication program
and binding modules are not production outputs. The getter projection directly
borrows the original getopt function; it introduces no wrapper or conversion.

`Cmd_root_runtime` remains a separate, unchanged policy module. Its complete
Source inventory, required proof contracts/witnesses, trusted assumptions and
all runtime products are identical to the previous receipt. Only ownership of
`cmd.ml` moves to the new publisher. The new publication uses the existing Soma
compiler (`4d42e81bd5` on `gradual`) and existing native type/value/projection
capabilities. No new compiler code, production handwritten OCaml adapter, law
or axiom was needed; its only trusted assumption is the existing integer type.

The Makefile now generates the facade after the runtime in both regeneration
entry points, and gives `lx/cmd.ml` its own complete Source/dependency rule.

Validation:

- Complete facade signatures compile against the actual Solo5 Lx interfaces and
  match in both directions. Context fields, constructor identity, generic
  option keys/payloads, generic usage status, required integer defaults,
  optional append, and getopt labels are all included.
- The entire facade AST retains every declaration and initialization in order.
  Only explicit annotations, Stdlib qualifications and the equivalent direct
  second-member tuple projection are normalized.
- Native and bytecode each pass the original Cmd root fixture, preserving its
  record/label/borrow/default/path-stage/Lwt/Weak assertions and its frozen
  16 MiB input allocation bound. Helpers each pass 79,929 comparisons, paths
  17,802, and getopt 57,097, retaining all original fault/context/identity,
  snapshot, allocation, large-input and Weak checks. No frozen oracle or
  assertion was changed.
- A new Dune fixture retains the entire previous facade, authenticated by its
  original receipt, as an independent oracle. Complete APIs match. Direct
  functions and the getter's original tuple member retain physical identity;
  generic payloads and usage statuses retain the original objects. Partially
  applied input functions retain and release their original context naturally.
  All 25 allocation comparisons are exact in both backends, covering public
  helpers, native I/O partials, labels, generic calls and facade
  initialization. Over 1,000 facade applications, both implementations allocate
  488,096 bytes in native and 456,144 bytes in bytecode.
- `soma/test-cmd-publication.py` runs actual extraction in isolated roots with
  valid typed declarations but incompatible public type, value or projection
  names. All three are rejected by the public inventory gate before any output
  or receipt is published; every previous output remains unchanged.
- The complete provenance audit passes. Receipt coverage still does not prove
  exclusive Soma generation: `soma_only_generation_complete` remains false.

Logs are in ignored `build/cmd-publication-*`. Four facade renderers plus inline
Python representation/publication emitters remain; Sed is the largest facade
renderer at 34 lines. No guest image was rebuilt, installed or restarted, and
no marketplace was changed.

The audit covers 373 receipts, 2309 Source hashes, 5689 product hashes and 3046 local contracts; 1161 production ML/Mli files and 2767 unique authenticated products.

<a id="validation-2026-11-26-coordinator-publication"></a>

## 2026-11-26 — Outer boot coordinator emitted entirely by Soma

Soma compiler support is on default `gradual` at `be103bb598`.

`render_boot_outer` is deleted. Soma now emits the entire checked boot coordinator
assembly, including the original ordered global publications, `Net_of` alias,
`Main(B)(S)` functor, body-level `N = Net_of(S)` and local
`Setup = Boot_outer_setup.Make(B)` around the sealed checked runtime.
Python authenticates and copies the complete assembly and its captured products.
It no longer supplies any OCaml coordinator header, functor or wrapper text.

The typed `boot_outer_publication.definition` describes the original global
initialization and provider applications. `boot_outer_unit.soma` supplies the
original immediate unit argument through checked shared data. The unit is the
same immediate native value and adds no call allocation. Published settings
supply their original broker/nameserver fields directly to `lay_down_system`.
There is no new record, selector wrapper, evaluator or production adapter.

Soma's lexical environment capability emits publications directly in their
original outer scope. This avoids a dependency cycle: the boot providers depend
on Lx, so a separate header module in Lx would be inappropriate. References from
native bindings use the same earlier values, without repeating initialization
or introducing a module object that retains the entire header. The local Setup
functor is still applied when the public start binding initializes inside Main.
Native compilation checks the actual Mirage signatures and abstract types.

Validation:

- Soma release `@install` and the new lexical-environment fixture pass in native
  and bytecode. It checks complete interfaces, original field snapshots, module
  initialization order and generative exception slots, original promises,
  caller context, faults/cancellation, exact allocation and natural local
  functor Weak release. Invalid selector/owner/result types, publication kinds,
  dependencies, module names/paths and repeated scopes fail. Source/product
  authentication, assumptions, scope-sensitive semantic/ABI identities and
  obsolete-product cleanup pass. The existing lexical-scope fixture passes
  unchanged, retaining its frozen allocation/lifetime assertions. The initialized
  publication fixture also passes unchanged, and a cold Kernel-return extraction
  reproduces its previous complete receipt.
- The complete coordinator compiles against the existing real Solo5 Lx and
  Mirage interfaces. Full before/after module signatures match in both directions,
  including registration/getter types, the Main/N functor scope and start inputs.
  This is a compile check; no guest image is linked or executed.
- An independent AST comparison checks the complete outer publications,
  initialization expressions, Main/N/local Setup/sealed Checked boundaries and
  final Checked.start projection. It erases annotations and resolves only the
  checked immediate-unit data alias. Checked internals are validated separately:
  the original `start_program` and `start` Source bodies, native provider
  definition, required proof contracts/witnesses and assumptions are unchanged.
- A new isolated host fixture retains the entire previous coordinator as an
  independent frozen oracle. The actual old/new coordinator units compile in
  native and bytecode against test-only platform doubles. Their complete public
  interfaces match. All 18 registrations and global initialization order match,
  as do N/Setup initialization, distinct generative slots, original function
  aliases, complete start wiring, promise identity, caller context and
  cancellation. Thirteen runtime fault points and four registration/initialization
  faults preserve the original exception object and exact preceding trace.
  Allocation over 1,000 full start calls is exactly 14,232,096 bytes for each
  implementation natively, and 12,496,144 bytes for each in bytecode. This fixture
  is wired into Dune's `runtest` and passes through that target as well.
- Existing boot tests pass in both backends: 360 outer-flow comparisons,
  real Cmdliner registration and typed network/UDP label tests, 14,158
  setup/storage/block/workspace comparisons, and the existing run tests covering
  physical tail promises, pending buffers and saved context, borrowed terminal
  lifetimes, detached driver/dump collection and original failure objects.

The new compiler metadata is separate from existing lexical-scope objects. Its
ordered publications (including every captured scope member) and module
applications participate in the assembly's
checked contract/layout identity. The appended field-projection operation keeps
previous metadata tags/layouts unchanged. The existing assembly manifest verifies
Source, program, interface, bindings, layout and final bytes. Standalone prefix
modules are omitted only after their full authenticated capture in the assembly,
just like existing captured callable modules. Make copies the whole compiler
artifact to `unikernel.ml`.

The provenance audit passes: 372 receipts, 2,286 Source hashes, 5,643 product
hashes, 3,041 local contracts; 1,160 production ML/Mli files and 2,735 unique
products. Compiler-owned assemblies now total 57: 32 local, 21 static and four
public. This proves byte provenance, not exclusive Soma generation.
`soma_only_generation_complete` remains **false**: eight root renderers and
additional inline Python publication/representation emitters remain. Pinbox,
at 42 lines, is the largest remaining renderer.

Logs are in ignored `build/coordinator-publication-*` and sibling
`.coordination/coordinator-scopes-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.

<a id="validation-2026-11-26-elf-publication"></a>

## 2026-11-26 — ELF facade emitted entirely by Soma

`render_elf_root` is deleted. Python now authenticates and copies the complete
`elf_root_runtime.assembly` emitted by Soma. It no longer parses the generated
segment interface to synthesize a public record, discovers a callable owner to
print a type alias, or prints the public layout, exception, readers, constants
and local Checked module.

Three typed publication namespaces own the original outer declarations. The
layout include precedes the fresh public `Bad` slot; claim, reader/scalar aliases
and the exact `Elf_segments.phdr` record view follow in their original order.
The five public entry points still come from the same sealed local Checked
module and the same nested tuple projection. Optional claim, required resolve,
and stack argument labels retain their original schemas and native functions.

Soma permits checked public exceptions in lexical frames. An explicit prefix
places each declared constructor exactly once. The compiler rebases the local
constructor/case bindings to the original public slot. The new frame tracks
actual native references in the optimized compiler IR, omitting unused callback
bindings only within its captured publication scopes; unrelated provider fields
keep their previous layout. Captured module scopes need no duplicate internal
alias block. This preserves the original initialization allocation without
parsing generated OCaml or changing executable Source logic. Existing assembly
modes retain their prior emission behavior.

The claim and header publication scopes use separate Source namespaces, avoiding
extra runtime modules containing only publication markers. The local callable
captures contain only aliases to the same five checked canonical callable types.
They add no executable declaration or fresh nominal type. The existing assembly
manifest authenticates Source, native program, interface, bindings, layout and
the entire output. No new Kykeon production handwritten adapter or OCaml was added.

Supporting Soma commit: `4d42e81bd5` on default branch `gradual`.

Validation logs are in ignored `build/elf-publication-*` and sibling
`.coordination/lexical-exceptions-*`:

- Soma release `@install` and the lexical-exception fixture check native and
  bytecode APIs, exact root exception slots, rebased constructors/cases, nullary
  and multiple payloads, borrowed payload identity and natural Weak release.
  Constructor allocation matches the pre-existing static frame exactly. Used
  prefix callbacks remain present and unused ones are omitted. Ordered and
  default placement, invalid prefix/constructor/payload checks, assumptions,
  semantic identities, byte provenance and stale-output cleanup pass.
- Existing lexical-scope, lexical-environment and ordinary static-exception
  fixtures pass. A cold Kernel-return receipt is byte-identical.
- The complete production ELF API compiles against the actual Solo5 interfaces
  and matches its previous facade in both directions, without omitting any
  public item. This includes the public image/header records, exception and all
  function labels. The implementation module remains local to the expression.
- An outer AST comparison retains all public declarations, order, initialization
  and the sealed Checked boundary. It removes explicit annotations, expands only
  the original scalar tuple aliases and normalizes five verified type-only
  callable captures. Checked internals are excluded from that AST comparison;
  every original runtime Source definition and provider schema is unchanged,
  as are the original proof contract/witness and trusted assumptions.
- The existing ELF root fixture retains the real `Elf.Bad` slot, scalar function
  objects, borrowed disk bytes, promise/cancellation phases, optional
  claim behavior, reservations, actual load and stack behavior. Header, segment,
  load and stack suites retain all frozen allocation, fault and Weak assertions.
- A new Dune fixture preserves the entire prior facade as an independent oracle.
  It compares full APIs, actual parse/load results, scalar aliases, natural
  optional-claim owner lifetimes and exact allocation in both backends. Allocation
  checks cover readers, head/parse, shared/default mapping, optional partial
  mapping/loading, stack construction, exceptions, failed parsing and facade
  initialization. No original behavior test or oracle is weakened.

This removes one more Python emitter, not all remaining emission. Six root
renderers and additional inline Python representation/publication code remain;
`soma_only_generation_complete` remains false. Textutil is the largest remaining
renderer at 39 lines. No guest image was rebuilt, installed or restarted, and no
marketplace was changed.

The provenance audit passes with 372 receipts, 2299 Source hashes, 5660 product hashes and 3046 local contracts; 58 compiler-owned assemblies.

<a id="validation-2026-11-26-findx-publication"></a>

## 2026-11-26 — Findx facade emitted entirely by Soma

`render_findx_root` (33 lines) is deleted. The runtime Source declares the
complete lexical assembly: unchanged public record/expression equations, fresh
Quit/Bad exceptions, the original formatter tuple projection, and the original
applications of the private generic unwrap function outside sealed Checked.
A separate typed publication supplies the five original comparison/xargs
aliases. Python authenticates and concatenates the whole compiler assembly
and whole tail artifact, without emitting Findx OCaml.

Soma's checked static applications infer generic type parameters from borrowed
native values, require a monomorphic supported result and reject invalid
arity, inputs, dependencies and names. Application descriptors and inferred
types enter the ABI identity. Applications remain directly at the original
result tuple positions. Foreign modules selected only for argument types do
not add unused callback closures to the private lexical binding record.
Existing clients retain their original behavior and identities.

All original runtime definitions, six native callback bindings, required proof
contracts/witnesses and assumptions remain unchanged. The public type artifact
is byte-identical. No production handwritten Kykeon OCaml, adapter, axiom or
native law was added.

Validation:

- Soma release @install and the new lexical-application fixture pass. Native
  and bytecode match full APIs, two independent generic instantiations,
  initialization, promise/result/context/exception/cancellation identities,
  exact call allocation and natural independent Weak lifetimes. Invalid
  dependencies, domains, arities, unresolved types and names fail. Artifact
  provenance, input-sensitive ABI identity and stale output cleanup pass.
- Existing lexical-exception, initialized-postlude and static-assembly fixtures
  pass in both backends. A cold Kernel-return extraction preserves its complete
  receipt byte-for-byte.
- The entire actual Solo5 Findx API matches the previous facade both ways,
  including every record, constructor, exception, public function and label.
- Outer ASTs match completely after removing explicit annotations. The sealed
  Checked boundary remains in the same position. Its implementation is also
  unchanged except comments/whitespace and the order of two pure exception
  aliases (neither creates a new slot); original Source/proof identities are
  checked separately.
- Native and bytecode each pass 213,345 command/provider/async/cancellation
  comparisons, 213,385 total including public helper/type/exception checks;
  193,411 formatting comparisons with frozen native Ptime, primitive fault
  identity and Buffer/entry/input Weak windows; and 89,905 xargs comparisons
  with saved stdin rejection/scope checks. Existing oracles and assertions
  are unchanged.
- A new fixture retains the entire prior facade, authenticated against its old
  receipt. Both complete APIs, all fifteen borrowed public helper objects,
  successful/error/throwing parsers and six exact allocation comparisons pass
  per backend. Full facade initialization over 1,000 applications allocates
  exactly 2,507,776 bytes for both native versions and 2,251,824 for both
  bytecode versions. The allocation check was not relaxed.
- Two actual-extraction provenance tests reject stale publication Source and
  corrupted tail bytes before writing any output or receipt. Previous checked
  outputs remain unchanged.
- The full source-ownership audit passes: 373 receipts, 2,319 Source hashes,
  5,714 products, 3,046 local contracts, 1,161 production ML/Mli files and
  61 compiler-owned assemblies. Soma-only generation is still incomplete.

Logs are in ignored build/findx-publication-* and sibling
.coordination/lexical-applications-*. No guest image or marketplace was rebuilt,
installed, restarted or changed. Vfs (32 lines), Search (30 lines), and inline
Python representation/publication emitters remain.

<a id="validation-2026-11-26-findx-textutil-types"></a>

## 2026-11-26 — Source-owned Findx and Textutil type declarations — 2026-11-26

Findx's mutable `entry`, generic recursive `expression` and concrete `expr`
alias, plus Textutil's `key`, `dfile` and `edit` declarations, now come from
checked Soma type publishers. Supporting Soma commit: `5a72c484c7` on `gradual`.
Python no longer parses their producer interfaces/record implementations,
extracts fields or constructors, renames recursive expression references, or
constructs those OCaml type declarations.

The new owned-record reexport rule derives its canonical owner, all fields and
every mutability flag from the existing checked native record descriptor. It
supports the mutable Find entry and the immutable Textutil key/file schemas.
Ordinary Source variant reexports supply the recursive expression and edit
constructors. Closed aliases use a local printer context for previously
published checked Source/native record types and their arities. No global
extraction remapping, getter, conversion, copy or runtime provider is added.

Separate type-only units preserve both runtime proof contexts. The generator
authenticates each complete Source/artifact manifest, verifies the selected
public declarations and copies the artifact unchanged. Raw publisher runtime
ML/Mli/binding modules are not published. The common artifact authenticator is
also used by Pinbox; Pinbox's full publisher receipt remains unchanged. Bulk
and direct Makefile rules generate each type publisher before its facade.

### Validation

- Soma builds with `@install`. The extended Source-type fixture passes native
  and bytecode recursive/generic cases, record labels, original object/function
  identity, closed aliases and exact no-conversion allocation checks.
- New fixture cases cover mutable owned records, callable fields and a closed
  recursive-variant alias over a function from that owned record. Invalid
  owners, arbitrary external types, malformed/duplicate public names and wrong
  native field mutability are rejected. Changing only the underlying mutable
  flag changes the checked semantic identity. Existing provenance and safe
  producer-cleanup checks are retained. The lexical scope fixture also passes
  in both modes, including its existing allocation/lifetime assertions.
- All previously required runtime proof contracts/witnesses and assumptions are
  unchanged. Findx's publisher uses only the existing primitive integer type;
  Textutil's publisher uses the existing integer and primitive float type
  assumptions already required by its key/file producers. No axiom declaration,
  arithmetic law or runtime trusted set was added or weakened.
- Each final facade includes its complete authenticated type artifact verbatim.
  Its complete executable suffix is byte-identical to the prior facade. A real
  OCaml parser also confirms identical complete executable syntax trees,
  including exception declarations, after excluding top-level type declarations.
- Both complete public module signatures are assignable to their pre-change
  versions in both directions. These witnesses compile against the actual host
  fixture modules and matching vendored dependency interfaces, preserving all
  generic APIs, field mutability, constructors, labels and nominal type owners.
- All other original runtime product hashes are unchanged. Pinbox's publisher
  and the unannotated cold client `kernel_public_ret_root` reproduce their
  complete pre-change receipts under the final compiler.
- Native and bytecode each pass the original Find command/public alias and
  exception-slot checks (213,385 total), Find expression/mutation/async/parser
  allocation checks (138,524 total), Textutil frontend scope/fault/context and
  large-input resource checks (31,334 comparisons), diff command checks
  (70,141), and sort command checks (4,863, including keyed-line allocation).
  No frozen reference, assertion or resource limit was changed.
- Full production provenance audit passes: 367 receipts, 2,234 Source hashes,
  5,485 products, 3,031 required contracts, 1,134 production ML/Mli files and
  2,637 unique authenticated products. Compiler-owned assembly count remains
  54; the two type-only publishers are a separate artifact category.

Logs are in ignored `build/findx-types-*` and sibling
`.coordination/owned-reexports-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.

### Remaining work

The audit still reports `soma_only_generation_complete: false`. Findx still has
Python-authored exception/module scope, tuple projection, partial applications
and direct public function aliases. Textutil still has module/value aliases and
its frontend tuple publication. Their renderers shrink from 66 lines each to
33 and 39 respectively. Pinbox's common authentication was factored out; its
48 remaining renderer lines still emit composition code.

Sed (63 lines) is now the largest renderer, followed by boot (57), Pinbox (48),
Guest/Workspace/TTY (46), Regex (45), ELF (40) and Textutil (39). Thirteen
root/boot renderers, two syscall-sharing helpers, the boot console literal
emitter and additional inline declaration/literal paths remain. These counts
are not a percentage of exclusive Soma ownership or end-to-end verification.

<a id="validation-2026-11-26-glob-policy-alias"></a>

## 2026-11-26 — Complete Glob policy alias from Soma

`glob_public_aliases.definition` declares the original complete
`Policy = Shell_glob` module alias. The publication-only `glob_public_types`
producer checks its canonical marker theorem and emits the whole compiler alias
artifact. The Glob driver authenticates and appends that complete artifact to
its complete original implementation and interface. Python no longer formats
either declaration. No producer ML/Mli/bindings runtime unit is published.

The consumer's Source inventory includes every producer Source/proof/definition
file, so changing one invalidates its receipt. The dependency reader checks the
producer proof/assumption and Source inventories, complete product hashes,
manifest Source hashes, whole artifact digest, declaration order/names and
original target. The generic publication reader now cross-checks manifest
Source/artifact hashes against the receipt and copied bytes as well.

Validation:

- Both actual producer and consumer extractions passed. The producer's single
  canonical-marker theorem needs no assumptions. The original consumer theorem
  contract/witness fingerprints and assumption inventory stayed unchanged.
- Complete old/new Glob implementation and interface ASTs matched without
  omitting or normalizing nodes. Every original binding, native schema and ABI
  product stayed byte-identical. Only whitespace before the existing alias
  changed in the original ML/Mli. No new runtime module or initialization was
  introduced.
- Complete old/new implementations/interfaces compiled against actual host
  canonical dependencies; reciprocal full `Glob` and `Policy` module APIs passed.
- Unchanged `glob_api_test` passed 1,800 signed guard/parser/alias/order/fault
  comparisons and 1,170 public optional/labelled match/strip comparisons in both
  native and bytecode. Unchanged `glob_test` passed 25,972 match and 25,972
  prefix/suffix strip cases plus all byte classes and bracket predicates.
- Soma's existing module-alias fixture passed in native and bytecode. It checks
  full abstract/nested types, functor applicativity/generativity, generic values,
  members/state/exception identity, initialization, promises/context/cancellation
  and exact allocation (144/144 native and 96/96 bytecode bytes).
- `soma/test-glob-policy-alias.py`: twelve actual extraction rejection cases
  passed, covering stale Source, missing proofs, unapproved assumptions, missing
  Source inventory, corrupted/rehashed artifact, labels/order, manifest Source,
  target and actual producer target/proof changes. Every rejection preserved all
  previous products and receipts.
- Production ownership audit passed: 379 receipts, 2,393 Source hashes, 5,886
  products and 3,056 local contracts. There remain zero unowned nonblank
  production OCaml lines in the five tracked files and zero tracked adapters.

The known active emitter-block count is now zero Python lines -> zero OCaml
declarations. This removes the final four-line/two-declaration active group;
it does not establish the full goal. Legacy bootstrap paths and Python comment
banners still need cleanup and a complete generation-origin audit. No guest
image build, install, restart or market action was performed.

<a id="validation-2026-11-26-guest-publication"></a>

## 2026-11-26 — Guest facade published entirely by Soma

Soma compiler support is on default `gradual` at `39a5b73b2e`.

`render_guest_root` is deleted. `guest_public_facade.soma` and the typed
`guest_publication.definition` own the complete facade: the context type,
layout/ABI includes, Policy module alias and all 42 public value declarations.
The build driver authenticates and concatenates complete compiler artifacts;
it no longer prints the facade or loops over a Python list to emit storage and
register aliases. The existing C implementations are unchanged.

Soma's direct `External Field Value` declaration borrows record members such as
`commands.address_provider` at their full actual types. Typed initialized
publications then apply the existing memory policy functions directly to those
same providers. The two-argument `with_space` eta function remains explicit;
it is not replaced by a partial application with different closure behavior.
The generic result of `with_space` and both independent type parameters of the
`done_*` continuations remain public and universally typed.

A field publication has one canonical module even if it has no other
initializer. This preserves one snapshot for raw exports and native bindings.
Direct getter calls still observe the field at call time. Invalid paths,
expressions and actual field types fail, with no new axiom, metadata tag,
native evaluator or production adapter.

Validation:

- Soma release `@install` build and new field-value fixture pass in native and
  bytecode. It checks scalar, string, owner, cell and polymorphic function fields,
  complete bidirectional interfaces, payload/function/provider identities,
  generic bytes/functions, promises, exact call allocation and Weak release.
  A record mutation between binding-module and raw-export initialization must
  not create a second snapshot; a later explicit getter must read the new field.
  Invalid field grammar and incorrect actual native types fail, and field-path
  changes affect semantic and ABI fingerprints. Initialized-publication tests
  continue to pass separately.
- A cold public Kernel-return client reproduces its earlier complete receipt.
- The facade and canonical publication compile against real Solo5 Lx interfaces.
  Complete before/after public module types match in both directions, including
  all raw C primitive exports, nominal layout/exception identity, generic scope
  functions and generic work continuations.
- An independent AST comparison expands the one compiler-owned include, removes
  explicit type annotations, alpha-renames the two eta parameters and resolves
  only original pure provider aliases and the transparent int-word alias. The
  complete facade then matches the former renderer's output in declaration and
  initialization order.
- All 27 real Guest external declarations, both byte/native symbol slots and
  `noalloc` attributes still match the unchanged frozen ABI reference. The
  frozen original storage adapters are unchanged. The validator follows the
  exact canonical publication include instead of requiring provider references
  to appear directly in the small facade file.
- Existing `guest_memory_test` native/bytecode each passes 67,066 comparisons,
  covering translation, pieces, scalar/buffer/C-string/vector behavior, bounded
  fault prefixes, aliasing, live rereads, reentry, Weak traces and Lwt scope.
  Existing guest-layout scope tests pass in both backends.
- A new isolated host fixture compiles the actual production facade and memory
  policy with a test-only ABI double, alongside the exact previous facade.
  It checks complete interfaces, ABI/provider/function aliases, original key
  and exception, generic continuations/scopes, nested faults, resumed context
  and natural Weak pager lifetimes. It does not execute or verify the C bodies.
  Exact before/after allocation over 1,000 calls matches in both backends:

| Facade operation | Native bytes | Bytecode bytes |
|---|---:|---:|
| with_space | 336,096 | 296,144 |
| current_space | 200,096 | 160,144 |
| peek | 1,088,096 | 912,144 |
| poke_sub | 2,152,096 | 1,784,144 |
| memset | 2,128,096 | 1,768,144 |
| memmove | 400,096 | 320,144 |
| get64 / set64 | 200,096 each | 184,144 each |
| poke | 2,424,096 | 1,992,144 |
| cstring | 2,064,096 | 1,688,144 |

The ordinary host support library keeps using its existing fake Guest module;
C-dependent facade publications are tested in the isolated fixture rather than
linked into that unrelated library. The fixture's actual Source/runtime files
and generated schemas are explicit Dune dependencies. Make's regeneration path
and public facade target now invoke the new producer.

The old Guest public runtime's sources, required proof contracts/witnesses,
assumptions and every runtime product are byte-identical to its baseline. Only
its obsolete Python facade product is removed from the receipt. Final audit:
370 receipts, 2,262 Source hashes, 5,574 product hashes, 3,041 local contracts;
1,145 production ML/Mli files, 2,689 unique authenticated products and 56
compiler-owned assemblies. It still reports
`soma_only_generation_complete: false`: eleven root renderers and additional
inline Python publication/representation emitters remain.

Logs are in ignored `build/guest-publication-*` and sibling
`.coordination/external-field-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.

<a id="validation-2026-11-26-kernel-bind-frame"></a>

## 2026-11-26 — Source-owned Kernel bind publication frame, 2026-11-26

The checked bind module and let* alias now come entirely from Soma's typed
`OCaml Native Publication Frame` command. The compiler captures the complete
ordered borrowed-value publication scope, retains its original explicit generic
annotations, encloses that scope alone in Checked_kernel_public_bind_root, and
publishes let* as a direct alias to bind. It does not wrap the ordinary extracted
program or introduce its brands/helpers/runtime objects into the scope. Python
only authenticates/copies the whole frame and validates its module/operator API.

The implementation fragment is byte-for-byte identical to the preceding Python
wrapper. The original unrestricted bind function, module API, generic labels,
function identity, marker proof and assumptions remain. No runtime adapter,
function wrapper, evaluator, conversion, record copy, new axiom or native law was
introduced. The Source frame metadata is a separate library object and affects
only its selected main's identity. Existing serialized layouts and marker
identities remain unchanged. Ordered whole-scope descriptor digests are checked
against the actual native module table before output. The existing assembly
manifest authenticates Source/raw program/interface/bindings/layout/owner contract
and complete frame implementation/interface bytes.

Validation completed:

- Soma release @install and new native/bytecode publication-frame fixture pass.
  An independent original wrapper is applied in the fixture to a complete
  authenticated scope artifact containing generic bind and identity values.
  The entire new implementation is byte-identical. Full module/operator APIs
  compile in both directions; all generic instantiations and original function
  identities remain. Promises, callback context, exact failures/cancellation,
  exact unit/call allocation and natural Weak ownership pass. Unit initialization
  allocation is 56,096 bytes native / 56,144 bytes bytecode per 1,000 test units.
- Typed rejection gates cover wrong owner/dependency/scope, invalid/reserved
  module names, injected operator text, wrong-scope members and duplicate
  operators/frames. Source/product evidence, original marker proof fingerprints,
  name-sensitive main identity with unchanged raw code, import scoping and stale
  frame cleanup pass. The complete borrowed scope is retained, including members
  not individually used by main.
- Existing public-application and tuple-projection fixtures pass in native and
  bytecode with all API/identity/label/allocation/lifetime assertions intact.
- Actual Kernel bind extraction passes its original proof/assumption audit.
  Its original required contract/witness pair and assumption set are unchanged.
  The final kernel_public_bind_root.rendered bytes are identical. The authenticated
  Kernel renderer therefore validates the existing final Kernel without changes.
- Existing frozen native/bytecode Kernel public-binding suites pass, preserving
  complete module includes and generic bind/return signatures, nominal/mutable
  layouts, factory/bind identities, exact promises/faults/context/cancellation,
  natural Weak ownership and exact allocations: 320,096/1,920,096/400,096 bytes
  native and 320,144/2,880,144/400,144 bytes bytecode.
- Eight actual-extraction rejection gates cover missing frame, changed module or
  operator exports and corrupt Source/output/program/layout/owner-contract evidence.
  Every failure preserves previous products and publishes no receipt. A test-only
  shim corrupts metadata after real compilation and emits no OCaml source.

Compiler documentation is in sibling Soma's doc/native-publication-frames.md.
Ignored evidence lives under build/kernel-bind-frame-* and
.coordination/publication-frame-*; full original producer products/receipt are
backed up under build/kernel-bind-frame-before.

Active emission falls from 43 Python implementation-block lines -> 9 OCaml
statement lines to 33 -> 6 across three groups. Network includes, Glob aliases
and catalog headers remain, plus dormant bootstrap strings and comment/banner
ownership outside the active count. The full goal remains incomplete.
No guest image was built, installed, restarted or run during this migration.

<a id="validation-2026-11-26-layout-module-aliases"></a>

## 2026-11-26 — Canonical layout module aliases, 2026-11-26

Soma now emits all eight native layout aliases, in both ML and Mli, through
checked `OCaml Native Public Modules` declarations. The producers are
kernel_image_provider, workspace_public_runtime, elf_layout, guest_layout,
kernel_proc_layout, shell_io, vfs_storage and kernel_objects. Source selects an
existing checked schema type; the compiler derives and aliases its complete
canonical module before the unchanged flat program. The whole original module
API, constructors, mutually recursive types, mutable fields, methods and
exceptions retain their original nominal identities. Kernel_objects selects
its directly used `okind` schema; this aliases the same complete canonical
module that owns `pipe`, rather than introducing a new runtime dependency.

Python no longer constructs the module declarations. It authenticates their
whole Source-owned assemblies and canonical schema products, then checks that
the expected public alias refers to the byte-authenticated canonical owner.
No production adapter, trusted native law, axiom or runtime wrapper was added.
The compiler capability is documented in the sibling Soma repository at
`doc/native-public-canonical-modules.md`.

Validation:

- Soma release `@install` build passes. The public-module native/bytecode fixture
  compares the complete independent old alias emitter against complete compiler
  implementation/interface artifacts. It covers mutually recursive records and
  constructors, mutation and nominal type equality, original exceptions and
  immutable-record getter objects, retained generics, original initialization
  faults, single initialization, exact whole-unit allocation (66,587,592 bytes
  native / 66,643,640 bytes bytecode per 1,000 test initializations) and natural
  Weak ownership. Wrong/unrelated schemas, non-schema dependencies, invalid/
  duplicate/reserved names, wrong owners and repeated lists are rejected.
  Source/program/interface/bindings provenance, publication-sensitive identity
  with unchanged raw programs/canonical units, imported entrypoint isolation
  and stale artifact cleanup pass.
- Existing public-record and public-application fixtures pass in both backends,
  retaining their complete APIs, original objects, faults/promises/context/
  cancellation, exact allocation and natural Weak checks.
- All eight production extractions pass. Every complete before/after ML **and
  Mli** syntax tree is identical, without omitted declarations or AST rewrites.
  Every prior canonical schema file and binding file is byte-identical. Only
  ML/Mli comments and the native ABI manifest change; compiler-owned complete
  assembly artifacts/manifests are newly captured. All seven original required
  proof contract/witness pairs and assumptions are unchanged.
- The complete actual Solo5 signatures type-check in both directions for all
  eight producers. This check compiles their full Mli files, then reciprocal
  module constraints. Kernel_image_provider's original raw ML cannot be compiled
  standalone because it exports weak variables from its staged generic factory;
  its pre-existing composition path is preserved, its complete AST is unchanged,
  and the actual image/mapping factory runtime suite below passes.
- Five dependent producers are freshly extracted to refresh Source provenance:
  kernel_early_root, kernel_image_mapping_root, vfs_public_facade, vfs_root_runtime
  and workspace_root_runtime. All their complete products, proof properties and
  assumptions are byte-identical to their preceding receipts.
- Native/bytecode ELF-layout, guest-layout, workspace-root, public-storage-types
  and kernel-image-mapping-root suites pass. These check exact provider faults,
  integer widths, borrowed lists/pager/address-space/storage identities,
  constructors/inline records/mutable fields, nominal equations, live state,
  Lwt scopes, labelled claims, natural Weak ownership and exact allocations.
- `soma/test-layout-module-aliases.py` exercises all eight producers against a
  missing publication, wrong alias, corrupt canonical schema bytes and corrupt
  assembly digest. Every rejection must occur before changing any prior output
  or publishing a receipt. The test-only shim corrupts real compiler artifacts
  or metadata and generates no OCaml logic.

Ignored evidence is in `build/layout-aliases-*` and the sibling
`.coordination/layout-aliases-*` logs. Active Python emission is reduced from
104 implementation-block lines -> 53 OCaml declarations to 98 -> 37. The
block-device record view (14 OCaml lines) is the largest next target. Dormant
bootstrap strings and comment/banner ownership still need final review; this
is not a claim that the Soma-only objective is complete.

No guest image was built, installed, restarted or run during this migration.

<a id="validation-2026-11-26-mem-stubs-record-views"></a>

## 2026-11-26 — Source-owned Mem/Stubs record views and aliases, 2026-11-26

Mem/Stubs record equations and Policy/Runtime module aliases are now emitted
entirely by Soma. New typed Source record publications refer to the original
allocator.range and stubs_policy.rule; the compiler's `OCaml Native Record View`
replaces each original external type alias with its complete checked nominal
record equation. It emits that declaration at the original alias position,
without changing logical opaque types, references, value code or branding.
Separate publication-only Sources emit the complete ordinary module-alias
artifacts. Python authenticates/copies whole artifacts and checks expected
endpoints; no record fields are parsed or OCaml declarations formatted.

All original record fields and nominal owners remain. Every existing helper,
entry point, generic signature and callback/owner identity is preserved. No
handwritten production adapter, conversion, wrapper, record copy, executable
boundary eliminator, axiom or native law was introduced. Compiler metadata uses
a separate library object; old serialized descriptor layouts are unchanged.

Importing the original allocator record also imports its existing proof context.
Its already approved Corelib Sint63Axioms.leb_spec therefore appears in the
combined hash report, alongside PrimInt63.int. The original Mem/Stubs allowlists
were not enlarged. Generation authenticates the upstream Source/interface,
requires the full original mandatory proof inventory and every contract/witness
fingerprint to match the upstream receipt, and rejects any assumption outside
the upstream's pre-existing allowlist before composing that receipt's assumptions.
The consumer stores this verified policy snapshot. The independent production
auditor requires it to match the current parent Source/proofs/assumptions/Mli,
checks the parent's original property inventory and allowlist, and separately
validates every parent Source/product hash. This attributes existing checked
dependencies without introducing a new trusted fact or skipping an audit.

Validation completed:

- Soma release @install build; new native/bytecode record-view fixture passes.
  An independent former alias rewrite is applied only in the test to the complete
  original program. Full interfaces match both ways. Nominal fields, retained
  generics, original owner/field/function/promise identity, caller context,
  faults/cancellation, exact call allocation and natural Weak lifetime pass.
  Exact full-unit initialization allocation matches at 66,683,408 bytes native
  and 66,643,456 bytes bytecode per 1,000 test initializations. Wrong ownership,
  dependencies, operand kinds, target, publication kind and duplicates fail;
  the actual native compiler rejects an incompatible record shape. Source/
  whole-product/ABI evidence, entrypoint isolation and stale cleanup pass.
- Existing imported-type-equation and public-record fixtures pass in both
  backends with all API, identity, exact allocation and lifetime assertions.
- Both publication producers and both runtime producers extract with proof
  audits. All three original Mem/Stubs required contract/witness pairs are
  unchanged. Original binding implementations, interface bytes where present,
  and interface presence are unchanged.
- Complete actual Solo5 implementations compile with complete Mli files;
  reciprocal module constraints accept every public record, module, helper,
  function, factory label, callback and generic signature in both directions.
- Complete ML/Mli AST comparison retains every declaration. It permits exactly
  one static record declaration to move and resolves its Policy.range/rule
  manifest through the verified unchanged Policy module alias. With those two
  explicit static differences normalized, the entire ASTs are identical.
  Every runtime declaration and its order remain identical; no code is omitted.
- Existing native/bytecode Mem tests pass 34,782 policy/fault comparisons plus
  375 actual entrypoint/provider comparisons each. Stubs tests pass 160,131
  comparisons each, plus provider alias/tuple ABI, Logs, backend-specific shared
  default output, promises/cancellation and natural Weak lifetime checks.
- Twenty real-extraction rejection gates preserve all previous products and
  receipts: missing views, wrong targets, corrupt product/ABI evidence, stale
  upstream Source, changed/missing original policy proofs, unapproved policy
  assumptions, and stale/corrupt alias publication artifacts for both modules.
- All eight existing public-endpoint rejection gates still pass. Removing a
  Public Record command now leaves the independent Record View command in place,
  so the gate continues to test exactly the missing endpoint assembly. The
  upstream-interface expectation reflects the stronger whole-policy auth check.
- Twenty-four independent auditor rejection checks, plus four unrelated-producer
  checks, reject missing/stale dependency snapshots, proof/interface/Source drift,
  missing parent proofs and unapproved parent assumptions.
- Make rules and generation entrypoints include both new producers and all
  Source/expectation/definition dependencies. New rendered artifacts are ignored.
  No guest image was built, installed, restarted or run.

Ignored evidence: build/mem-stubs-records-* and .coordination/extraction-record-
views-* logs. Full original products/receipts are in build/mem-stubs-records-before.
The compiler capability is documented in sibling Soma's
`doc/native-extraction-record-views.md`.

Active production emission falls from 80 Python implementation-block lines ->
23 OCaml declaration lines to 47 -> 13 across five groups. Tar aliases/signatures
(4 OCaml lines) are the largest next target. Dormant bootstrap strings and
comment/banner ownership still require review; the overall goal is incomplete.

<a id="validation-2026-11-26-network-canonical-include"></a>

## 2026-11-26 — Network canonical include ownership

`net_state.soma` now declares `OCaml Native Canonical Include main From
net_state_native.t`. Soma emits the complete canonical schema include and
suppresses the original extracted `t` alias. Python authenticates the whole
fresh implementation, interface, schema artifact, Source and ABI identity;
it no longer formats an include or edits an OCaml type declaration.

The compiler publication prefixes the complete program, preserving the former
constructor/label visibility and initialization order. All canonical `flow`
and `t` fields, labels and nominal relationships remain public. No new runtime
unit, conversion, wrapper, logical axiom, adapter or native law is introduced.

Validation:

- Soma release `@install` build passed. Its canonical-include fixture passed
  in native and bytecode: complete before/after implementation/interface ASTs
  identical without omissions or normalizations; reciprocal full interfaces;
  canonical record/variant constructors and live mutable identity; unrestricted
  generic values; original objects/functions/promises; caller context, faults,
  cancellation and natural Weak retention/release. Exact initialization
  allocation matched at 66,411,408 native and 66,451,456 bytecode bytes per
  1,000 factory applications. Call allocation also matched.
- Wrong owner, unreachable/non-schema operands, duplicate schema includes and
  colliding extracted aliases were rejected. Source/program/schema/ABI hashes,
  owner semantic hashing, imported-entrypoint isolation and obsolete metadata
  cleanup passed. The existing record-view fixture passed in both backends.
- Actual Kykeon extraction passed the original
  `allow_destination_defaults_to_true` contract/witness fingerprints and
  assumption inventory unchanged. The complete `net.ml` and `net.mli` ASTs
  matched their pre-migration outputs exactly. Every other old product except
  the expected owner ABI manifest was byte-identical. A new authenticated
  `net_native_canonical_includes.manifest` records the publication.
- Complete old/new actual implementations and interfaces compiled with the
  host build's canonical schema modules and vendored Lwt. Reciprocal full
  module-interface applications passed.
- `soma/test-network-canonical-include.py`: eight real-extraction rejection
  cases passed for missing declaration and corrupted owner, Source, schema,
  implementation, interface, identity and ABI evidence. Prior products remained
  unchanged and no receipt was published on rejection.
- Host `kernel_network_storage_test`, `boot_network_test` and
  `kernel_network_test` passed in native and bytecode. This includes 50,000
  live-storage mutation checks, 12,752 boot networking cases and 176,545 network
  comparisons per backend, plus frozen lifetime, fault/context/cancellation,
  partial-application, borrowed-payload, promise-phase and exact allocation
  checks. Existing test oracles and assertions were unchanged.
- Production ownership audit passed: 378 receipts, 2,387 Source hashes, 5,867
  products and 3,055 local contracts; zero unowned nonblank production OCaml
  lines in the five tracked files and zero tracked adapters. This establishes
  receipt coverage, not Soma-only generation.

The measured active Python emission remainder is now 16 nonblank emitter-block
lines producing four OCaml declaration lines: Glob policy aliases and shell
catalog binding headers. Dormant bootstrap emitters and comment/banner ownership
remain outside this active-path count. The full Soma-only goal is incomplete.
No guest image build, install, restart or marketplace change was performed.

<a id="validation-2026-11-26-pinbox-bindings"></a>

## 2026-11-26 — Pinbox aliases published by checked Soma

Soma support is on default `gradual` at `2d84f96d2f`. The whole-product
audit correction is Kykeon `7a0288f`.

Ten value declarations and the `CP`/`WP` module aliases previously emitted by
`render_pinbox_root` now come from `soma/pinbox_public_bindings.definition`.
The native Source declarations borrow the original provider's values: state
and configuration paths, the body limit, skipped directories, JSON membership,
ID validation, default directory, git mode, usage and seen-file path.

Soma's new `Reexport Binding` supports scalar and other borrowed native values
as direct typed aliases. The existing callable-only `Reexport Value` behavior
is retained. Generic `member` remains universally typed over its JSON payload;
no float specialization or function wrapper was substituted. The generator
selects complete authenticated namespace artifacts using their manifest labels
and declaration order. It does not print or parse these alias declarations.

A canonical unit dependency in the checked main retains ownership of the
publication markers. Extraction erases this unused dependency, so it adds no
runtime tuple or initialization. Existing runtime definitions and required proof
statements are unchanged. Their contracts, witnesses and assumptions reproduce
exactly; no trusted assumption or production adapter was introduced.

The audit also now handles tracked whole generated files. Every contributing
Source and product hash is validated before a tracked whole product is excluded
from the handwritten-region count. Conflicting product receipts are rejected.
This fixes the previous region-only auditor's misclassification of the tracked
static-data product added in the preceding slice. A deliberate mutation of that
file is rejected as a stale authenticated product, and the restored tree passes.
This authentication still does not prove exclusive Soma generation.

Validation:

- Soma release `@install` build; new borrowed-binding fixture in native and
  bytecode checks full generic/scalar/cell/data/function types, bidirectional
  interfaces, provider/owner/cell/string identity, live mutation, exact promise
  payloads and call allocation, and natural Weak release. Invalid runtime/field
  getters, non-native inputs and incorrect actual native scalar types fail.
  Changed targets alter both semantic and ABI fingerprints.
- The existing callable reexport fixture passes unchanged in both backends,
  including its scalar rejection and exact consumer callback allocation.
  A cold public-return client reproduces its whole previous receipt exactly.
- Actual production Pinbox before/after source compiles against the Solo5 Lx
  interfaces, with bidirectional witnesses for all public values, types and
  module aliases, including generic membership. Only the internal `Checked`
  implementation module is excluded from that signature comparison: its fresh
  inductive types are generative even for two copies of identical source.
- Independent OCaml AST comparison verifies that each moved alias has the same
  provider expression, allowing explicit type annotations and qualification of
  the existing CP/WP aliases. All other executable and interface AST is unchanged,
  excluding only the added direct native alias declarations. The canonical unit
  ownership dependency produces no additional extracted runtime code.
- The existing frozen Pinbox root fixture passes in native and bytecode:
  public exception slots, formatted partial calls, generic success aliases,
  raw JSON aliases, record callback sharing, original payloads, live network and
  timer sequencing, pending response/rejection/cancellation and Weak scopes.
- Full audit: 368 receipts, 2,247 Source hashes, 5,520 product hashes and 3,041
  local contracts; 1,135 production ML/Mli files and 2,657 unique authenticated
  products. Fifty-six compiler-owned assemblies remain. The audit explicitly
  reports `soma_only_generation_complete: false`.

Remaining Pinbox Python code still initializes and composes providers and
records, unpacks the JSON command tuple, and publishes some checked functions.
Those need checked ordered publication/application and projection support;
this slice does not claim the whole facade is converted. Workspace, TTY,
Guest, Regex, the boot coordinator and other Python root/publication emitters
also remain. Logs are in ignored `build/pinbox-binding-*` and sibling
`.coordination/borrowed-binding-*`. No guest image build, installation, restart
or marketplace operation was performed.

<a id="validation-2026-11-26-pinbox-exception"></a>

## 2026-11-26 — Source-owned Pinbox exception scope — 2026-11-26

Soma `50927aaae1` is built, tested and published on its default `gradual` branch.
Static assemblies now support checked public exception declarations. Pinbox's
existing Source root selects:

```soma
OCaml Native Static Assembly main As "Checked" With [Exception "Failed" := failed].
```

The constructor is the existing checked native dependency declared in
`pinbox_root_native.definition`. Soma validates its reachability, matching short
name, standard exception result and closed payload types. The compiler emits
`Failed` before `Checked` initializes and emits the local binding-module
`Soma_handles` inclusion/rebinding. Constructors and cases therefore use the
same fresh public slot, retaining the `Pinbox.Failed` identity.

The Python renderer now copies that complete authenticated `.assembly` prefix
unchanged. It no longer declares the exception, constructs the `Checked`
module/interface/bindings scope, or synthesizes the local exception rebinding.
The Source declaration supplies typed structure, not arbitrary OCaml text.
Existing static-assembly object shapes remain unchanged; separate scope
metadata contributes a `static-exceptions-v1` component to the checked layout
and main contract. No new handwritten Kykeon OCaml, runtime adapter or axiom
was introduced.

### Validation

- Soma `@install` succeeds under the final compiler.
- New `soma_native_static_exceptions.sh` passes in native and bytecode. It
  exercises fresh slots in separately compiled modules, root slot names,
  declaration-before-initialization order, nullary/multiple payloads,
  constructor/case agreement, generic integer/string raises, original object
  identity and natural Weak retention/release. The retention test reads the
  retained payload after GC; it does not pin an otherwise dead object or
  artificially clear a Weak slot.
- Invalid names, duplicates, mismatched constructors, non-constructor or
  unrelated references, generic payloads and nested polymorphic payloads are
  rejected. Manifest/program/interface/binding hashes, ABI/layout hashes,
  agreement with the independent `soma hash` report, semantic identity changes
  and stale producer cleanup pass.
- Existing local/static/public-application/public-type compiler fixtures pass
  in native and bytecode with their existing identity, allocation, ownership,
  promise phase, context, fault and cancellation assertions.
- Actual `pinbox_root_test` passes in native and bytecode. Its original frozen
  comparisons cover the exception slot, raw aliases, generic formatting, live
  timer/network request phases, pending response ownership, rejection,
  cancellation and natural Weak scopes. No frozen fixture or assertion changed.
- Comparison against the authenticated pre-change Pinbox product confirms that
  the whole runtime, interface and native bindings are byte-identical outside
  headers/scope formatting. The entire remaining public composition suffix is
  byte-identical. The final `pinbox.ml` starts with the complete Soma assembly
  bytes unchanged.
- Every required Pinbox proof contract/witness and trusted assumption remains
  unchanged. Its only trusted assumption is the existing primitive integer type.
- Re-extraction under the final compiler reproduces the complete migrated root
  receipt exactly. The unannotated cold `kernel_public_ret_root` receipt also
  remains exactly equal to its pre-change receipt.
- Full byte/source provenance auditing passes: 364 receipts, 2,194 Source
  hashes, 5,429 product hashes, 3,021 required local contracts, 1,134 production
  ML/Mli files and 2,608 unique authenticated products. There are now 50
  compiler-owned assemblies: 32 local, 14 static and 4 public.

Logs are in ignored `build/static-exceptions-*.log` and sibling
`.coordination/native-static-exceptions-*.log`. No guest image was rebuilt,
installed or restarted; no marketplace was changed.

### Remaining generation work

Exclusive Soma generation is still incomplete. The audit reports
`soma_only_generation_complete: false`. Pinbox's type equations and ordered
public provider/alias composition still come from Python; its outer file is
therefore still mixed-origin. This change moves the exception/module boundary,
not the entire Pinbox module.

The largest remaining individual renderer is still Pinbox (73 lines, down
from 83 at the start of this change), followed by boot outer assembly (71),
Findx (66) and Textutil (66). Thirteen root/boot renderers, two syscall-sharing
helpers and further inline declaration/literal assembly paths remain.

For Pinbox, fresh public exception ownership is now implemented. The next
missing capabilities are checked cross-module nominal type reexports,
including its ordinary parametric Source JSON variant, and ordered public
provider/alias applications. Those must preserve its generic functions,
initialization order, exact objects, exception identity and natural lifetimes.

<a id="validation-2026-11-26-pinbox-public-types"></a>

## 2026-11-26 — Source-owned Pinbox public type declarations — 2026-11-26

Pinbox's `json_value`, `json`, `inbox` and `entry` declarations now come from a
checked Soma publisher. Python no longer parses the three producer interfaces,
extracts constructor/record bodies, renames the JSON parameter/self references,
or synthesizes those public OCaml declarations.

`pinbox_public_types_primitives.definition` selects the ordinary checked Source
JSON variant and configuration/archive records, and declares the concrete
native JSON alias. `pinbox_public_types.soma` selects their publication markers.
The compiler derives constructor order/payloads, record labels and parameters
from those definitions, and emits the complete type-declaration artifact. It
adds no conversions, getters, runtime providers or global extraction remapping.
Native compilation checks the resulting equations against the actual owners.

The generator authenticates the manifest's Source/artifact hashes, verifies the
expected declarations and copies the artifact to `pinbox_public_types.rendered`.
Pinbox's remaining assembler authenticates and copies those bytes unchanged.
Raw publisher program/interface/bindings products are not published as runtime
modules. Both bulk generation paths and the direct `lx/pinbox.ml` Makefile rule
build the type publisher first.

The publisher is separate from the runtime proof context. An initial combined
binding-file attempt kept the runtime byte-identical but changed two proof
fingerprints after importing the schema definitions. The final implementation
restores that binding file unchanged and publishes the type-only declarations
from their own Soma unit. Every original runtime proof contract/witness is
therefore retained exactly; no proof gate was weakened or fingerprint replaced
to accept the initial attempt.

Supporting Soma compiler commit: `5aee055dad` (default branch `gradual`).

### Validation

- Soma builds with `@install` under the final compiler.
- `soma_native_source_type_reexports.sh` passes native and bytecode checks for
  recursive constructors, generic records, bidirectional nominal assignability,
  original object/function identity, closed float/function aliases and no
  conversion allocation. Invalid Source shapes, indices, proof types,
  polymorphic/empty record fields, names, paths and duplicates are rejected.
  A mismatching actual native record fails native interface compilation.
- The fixture separately checks Source/artifact hashes, semantic identity
  changes and stale producer cleanup. Cleanup retains its existing receipt/hash
  protection for edited and unrelated files.
- Existing exception, static, local, public-application and public-type compiler
  fixtures pass in native and bytecode with their original allocation,
  initialization, ownership, promise, context, fault and cancellation checks.
- The complete Pinbox checked assembly (including runtime, interface, bindings
  and public exception scope) is byte-identical to its authenticated baseline.
  Its executable prefix and entire remaining composition suffix are also
  byte-identical; only the type declarations differ. The final file contains
  the complete authenticated type artifact unchanged.
- All required Pinbox proof contracts/witnesses and assumptions match the
  baseline. The publisher uses only the existing primitive integer assumption.
- Actual `pinbox_root_test` passes native and bytecode frozen comparisons for
  exception identity, raw aliases, formatting, live timer/network phases,
  pending responses, rejection, cancellation and natural Weak scopes.
- Re-extraction under the final compiler reproduces the complete publisher,
  runtime-root and unannotated cold-client receipts exactly. The cold client
  also matches its pre-change receipt.
- Full provenance audit passes: 365 receipts, 2,208 Source hashes, 5,442 product
  hashes, 3,021 required local contracts, 1,134 production ML/Mli files and
  2,615 unique authenticated products. Compiler-owned assembly count remains
  50; the new type-only publisher is a separate artifact category.

Logs are in ignored `build/source-types-*.log` and sibling
`.coordination/source-type-reexports-*.log`. No frozen reference or assertion
changed. No guest image was rebuilt, installed or restarted; no marketplace
was modified.

### Remaining work

The audit still reports `soma_only_generation_complete: false`. Pinbox retains
Python-written module aliases and ordered provider/function composition. Its
renderer is 58 lines, down from 73 before this change. The larger remaining
renderers are boot outer assembly (71), Findx (66), Textutil (66) and Sed (63).
Thirteen root/boot renderers, two syscall-sharing helpers and further inline
declaration/literal assembly paths still need migration. These receipt/assembly
counts are not a percentage of exclusive Soma ownership.

<a id="validation-2026-11-26-pinbox-publication"></a>

## 2026-11-26 — Pinbox facade emitted entirely by Soma

`render_pinbox_root` is deleted. The existing checked static assembly now owns
its complete postlude through typed Source declarations: CP/WP and scalar aliases,
full generic failf, public JSON/inbox/archive types, original JSON tuple members,
all initialized records/functions, archive tuple members and the final run entry.
Python authenticates and copies the complete assembly. It no longer prints any
Pinbox facade OCaml.

`pinbox_publication.definition` describes ordinary native calls at their original
initialization sites. Nested `Checked.split_lines ()` calls remain independent
sites within command, seen, remember and wait initialization. No prepared helper
binding hoists or shares them. Tuple projections borrow the original functions;
field projections borrow the original reply decoder and command trim function.
The generic describe function retains its explicit two-argument eta boundary.
The fresh Failed slot still precedes Checked, and failf/ok_or_fail remain direct
fully generic aliases rather than expansive wrappers.

Soma adds checked nested initializer expressions and ordinary static postludes.
Calls check full domains, arities, residual function shapes, labels and results;
closed inputs include existing native values, shared data and earlier publications.
The backend emits direct native expressions with no interpreter, record copy or
callback wrapper. Postlude scope markers must be checked main dependencies;
their complete ordered descriptors participate in the assembly contract/layout.
Publication-only bindings belong after Checked and are omitted from its internal
binding implementation, avoiding self-reference and a canonical-module cycle.
Canonical products are omitted only after authenticating their whole-byte capture
in the assembly. The primitive unit argument is a shared Soma-generated immediate
unit, with no call allocation or policy added.

Supporting Soma commit: `4342887550` (default branch `gradual`).

Validation:

- Soma release `@install` and the new initializer/postlude fixture pass in native
  and bytecode. It checks complete interfaces, fresh exception ownership, generic
  bytes/functions, nested right-to-left initialization and single call sites,
  partial optional callables, original promises/context/faults/cancellation,
  exact allocation and natural Weak ownership. Only the selected returned
  function retains its original owner; unrelated tuple members release naturally.
  Invalid domains/results/arities/runtime expressions, owners/kinds and duplicate
  scopes fail. Source/product authentication, assumptions, semantic/ABI sensitivity
  and stale assembly/canonical-product cleanup pass.
- Existing fresh-exception, initialized-publication and lexical-environment
  fixtures pass. A cold Kernel-return extraction reproduces its complete prior
  receipt.
- Actual production Pinbox compiles against the existing Solo5 Lx interfaces.
  Its public facade signature matches the previous facade in both directions,
  including all generic values, public constructors, record fields, labels and
  modules. As in the prior validation, the implementation module Checked is
  excluded from this interface comparison because it contains generative internal
  types; it is compiled and exercised separately.
- The independent outer AST comparison retains every public declaration and
  initialization expression and the sealed Checked boundary. It removes explicit
  annotations, resolves only original pure aliases and field qualifications,
  alpha-renames describe's two parameters, and resolves the checked immediate
  unit alias. Checked internals are excluded from that AST comparison; every
  original runtime Source definition and native provider schema is unchanged.
  Required proof contracts/witnesses and trusted assumptions are also identical.
- Existing `pinbox_root_test` passes in both backends, retaining all frozen
  assertions: the production Pinbox.Failed slot and payload, raw function aliases,
  polymorphic formatting and result aliases, reply-decoder/splitter/empty-object
  sharing, live timer/network phases, response/rejection/cancellation behavior,
  operation order and exact frozen Weak lifetime observations.
- A new Dune host fixture retains the entire previous facade as an independent
  oracle. Before/after public signatures match, generic success and describe
  results retain original objects, original native aliases and mutable timer
  cells are shared with their proper owners, and decoder/splitter identity
  patterns match. Sixteen allocation comparisons over 1,000 calls are exact:

| Operation | Native bytes, each implementation | Bytecode bytes, each implementation |
|---|---:|---:|
| failure constructor | 24,096 | 24,144 |
| formatted failure | 9,504,096 | 9,536,144 |
| parse_json | 4,400,096 | 4,728,144 |
| quote | 9,880,096 | 36,048,144 |
| json object | 5,904,096 | 20,104,144 |
| json text | 96 | 144 |
| find_sub | 456,096 | 392,144 |
| reply decode | 1,320,096 | 1,216,144 |
| command classify | 1,456,096 | 1,384,144 |
| describe | 2,064,096 | 2,032,144 |
| untar | 336,096 | 320,144 |
| files_of | 368,096 | 376,144 |
| hunks | 24,880,096 | 40,264,144 |
| diff | 2,384,096 | 2,312,144 |
| need_id | 27,768,096 | 31,080,144 |
| resolve literal | 3,352,096 | 8,080,144 |

The provenance audit passes: 372 receipts, 2,293 Source hashes, 5,651 product
hashes, 3,041 local contracts; 1,161 production ML/Mli files and 2,742 unique
products, with 57 compiler-owned assemblies. The newly tracked unit ML is itself
an authenticated Soma compiler product. Receipt coverage does not prove exclusive
Soma generation: `soma_only_generation_complete` remains **false**. Seven root
renderers and additional inline Python publication/representation emitters remain;
Elf is now the largest renderer at 40 lines.

Logs are in ignored `build/pinbox-publication-*` and sibling
`.coordination/initializer-postludes-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.

<a id="validation-2026-11-26-public-applications"></a>

## 2026-11-26 — Source-owned public partial applications

The next Soma capability is `OCaml Native Public Assembly`. Source selects
transparent members in main's dependency closure, declares native partial
applications, and derives their residual signatures from checked types.
Executable boundaries such as `Native.entry` erase in the compiler's native
type description, consistently with existing bindings. No logical evaluator,
entry eliminator, cast or new runtime adapter is introduced.

Soma emits a complete implementation (`.assembly`) and interface
(`.assembly-interface`). All existing declarations and generic helpers remain
present. Actual extraction names are retained from the compiler's name table;
a final check rejects publication names that shadow generated/renamed members.
The two artifacts have separate authenticated manifest rows bound to the fresh
raw program/interface/bindings and the checked Source owner/layout identity.

`pinbox_bid_runtime.soma` now declares `diff := diff_using native`.
`textutil_core_native.soma` declares `parse_list := parse_with native` and
`uniq_key := key_with native`. Their Python implementation/signature append
blocks are removed. The generator validates the complete compiler products
and copies their bytes unchanged. These two production ML/Mli pairs now come
entirely from Soma rather than Python-completed compiler output.

The implementations match their complete prior runtime code, with only the
compiler provenance header and a blank separator between Textutil exports
changed. Derived interfaces use equivalent explicit aliases: `Uint63.t` for
`int`, `Soma_handles.exception_value` for `exn`, and the standard `result`
constructor. The existing public fixtures compile and run against these
actual interfaces and implementations.

Completed validation:

- Soma release `@install` build.
- New public-assembly fixture passes in native and bytecode. It compiles the
  actual generated public implementation/interface, retains generic helpers,
  tests renamed owners, single preparation, borrowed owners/inputs/promises,
  caller context, exact exceptions/cancellation, exact public-call allocation,
  natural Weak retain/release, invalid declarations, generated-name shadowing,
  semantic fingerprints and cleanup of both obsolete products.
- Existing local and static assembly fixtures pass under the new compiler in
  both modes. An unannotated module reproduces its entire prior receipt and
  all output bytes.
- Actual `pinbox_bid_test` passes 20,556 differential comparisons per mode,
  plus production result/fault, hunk borrowing, callback-scope and mapped-entry
  release checks. Actual `textutil_core_test` passes 317,758 differential
  comparisons per mode, native primitive identities and 200,000 cursor steps
  under the unchanged allocation limits.
- The dependent Pinbox root receipt is refreshed; all its generated product
  bytes, properties and assumptions remain identical.
- Audit: 364 receipts, 2,194 Source hashes, 5,421 product hashes, 3,003 local
  contracts, 1,134 production ML/Mli files and 2,600 unique authenticated
  products. Compiler-owned assembly groups are 32 local, 13 static and two
  public. The overall Soma-only-generation flag remains false.

Evidence: `build/public-assembly-{pinbox,textutil,host-tests,audit,cold}.log`,
`build/public-assembly-provenance.json`, and compiler fixture logs under
`../.coordination/native-public-*.log`. The host fixtures used a fresh build
root outside the production tree. No frozen implementation, behavioral
assertion, resource limit or guest image was changed.

Remaining work includes public record/recursive variant equations, fresh
lexical exception ownership, module/value layout for standalone facades,
shared syscall representations and outer-boot assembly. Those remaining
Python emitters are not certified as Soma-only products by this audit.

<a id="validation-2026-11-26-public-record-exports"></a>

## 2026-11-26 — Mem/Stubs public field ownership, 2026-11-26

Soma's checked `OCaml Native Public Record` command now publishes the 15 Mem
and 18 Stubs endpoint bindings and their signatures. Python authenticates the
whole compiler assembly and checks the complete expected endpoint inventory;
it no longer constructs their OCaml `let` or `val` declarations. The original
flat program, all existing helpers/record fields/types, original initialization
and field objects are retained. The Policy/Runtime aliases and nominal record
equations still come from Python and remain explicitly in the inventory.

Compiler changes are documented in `soma/doc/native-public-record-fields.md`
in the sibling Soma repository. The new metadata is separate from existing
serialized objects and changes only the selected public producer's identity.
It adds no axioms, trusted native laws or logical executable-value eliminator.

Validation completed:

- Soma release `@install` build; native/bytecode public-record fixture passed.
  An independent old emitter is applied only inside the test to the complete
  unmodified compiler program. Complete interfaces match in both directions,
  including optional labels and existing generic helpers. Original field,
  callback, owner and promise identities, caller context, synchronous faults,
  cancellation, one initialization and natural Weak ownership are checked.
  Complete unit initialization allocations match exactly: 1,050,283,776 bytes
  native and 1,050,139,824 bytes bytecode per 1,000 initializations (including
  the test's 1 MiB owner each time).
- Rejection checks cover wrong owner/dependency/projection, invalid/duplicate
  names, erased proof fields, hidden higher-rank fields, parameterized or
  singleton/erased representations and extracted-name collisions. Source and
  whole program/interface/bindings hashes are checked. Renaming a publication
  changes the main contract with byte-identical raw runtime programs; imported
  non-owner entrypoints do not publish it. Stale assembly cleanup passes.
- Existing public-assembly and imported-type-equation fixtures pass in native
  and bytecode, including their full APIs, allocation and lifetime checks.
- Actual production Mem and Stubs extraction passes the existing proof and
  assumptions audit. All three original required proof contract/witness pairs
  and assumptions are unchanged.
- Complete before/after production ML **and Mli** syntax trees are identical,
  with no omitted declarations or AST normalizations. Only comments, spacing
  and redundant parentheses differ.
- Full actual Solo5 Mem and Stubs APIs compile in both directions, including
  every public type/record field/function/argument label and generic helper.
- Existing frozen runtime suites pass in both backends: 34,782 Mem comparisons
  plus 375 actual entrypoint/provider comparisons, and 160,131 Stubs comparisons
  plus public provider aliases, flat tuple ABI, Logs behavior, backend-specific
  shared default output, promises/cancellation and natural Weak lifetimes.
- `soma/test-public-record-exports.py` runs eight real-extraction rejection gates:
  missing assembly, missing endpoint, corrupt upstream interface and corrupt
  assembly digest for each producer. Every rejection leaves all prior product
  bytes untouched and publishes no receipt. Its test-only shim changes metadata
  after real compilation and emits no OCaml.

Ignored local evidence is under `build/public-record*` and the sibling
`.coordination/public-record*` logs. The active production remainder is now
104 nonblank Python implementation-block lines -> 53 OCaml declaration lines,
down from 103 -> 130. Extra inventory validation accounts for the one additional
Python line. Both implementation and interface declarations count separately.
Dormant bootstrap strings and comment/banner ownership remain separate final
cleanup work; this is not a claim that the Soma-only objective is complete.

No guest image was built, installed, restarted or run as part of this migration.

<a id="validation-2026-11-26-public-types"></a>

## 2026-11-26 — Source-owned public type equations — 2026-11-26

Soma `03523f89a1` is built, tested and pushed to its default `gradual` branch.
It adds checked `OCaml Native Public Types` declarations, using the extraction
AST and the actual printer's names/context. Source cannot supply arbitrary ML
text. Ordinary record, recursive/mutual variant and alias representations are
preserved, with explicit arity and collision checks. The supporting compiler
change is documented in Soma's `doc/native-local-assemblies.md`.

Kykeon's `workspace_protocol.soma` and `pinbox_archive.soma` now declare:

```soma
OCaml Native Public Types main With [Type "entry" := entry].
```

Their complete implementation/interface artifacts come from Soma. The Python
block that parsed generated record shapes, guessed collision-suffixed names
and appended `type entry = ...` to both ML/Mli products has been deleted.
Python authenticates and copies the complete artifacts through the existing
public-assembly path. No new handwritten production OCaml or runtime adapter
was introduced, and no template was relocated into another Kykeon script.

### Validation

- Soma `@install` completes successfully.
- New `soma_native_public_types.sh` passes in native and bytecode: record labels,
  recursive/mutual constructors, generic aliases, allocated keyword names,
  physical identity and exact no-extra-call-allocation checks. It also checks
  composition with public partial applications, rejected type indices/opaque
  proof types/real name collisions, product/ABI/semantic hashes, and stale
  producer cleanup.
- Existing public-application, static-assembly and local-assembly compiler
  fixtures pass in native and bytecode, retaining their original allocation,
  owner/promise identity, callback phases, context, faults, cancellation and
  natural Weak lifetime assertions.
- Saved pre-migration artifacts confirm that both Kykeon modules' complete
  program and interface prefixes are byte-identical outside the provenance
  header and final public type equation. Their bindings and shared runtime
  artifacts are byte-identical. All required proof contracts/witnesses and
  trusted assumptions are unchanged.
- Dependent Pinbox and Workspace roots were regenerated. Their complete runtime
  product hashes, property contracts/witnesses and assumptions are unchanged.
- Cold extraction of the unannotated `kernel_public_ret_root` under the final
  compiler produces a receipt exactly equal to its pre-change receipt.
- Actual `pinbox_archive_test` passes 17,308 tar/PAX/long-name/path/result/
  conversion-order/fault comparisons in each of native and bytecode modes.
- Actual `pinbox_root_test` passes in both modes, preserving its exception slot,
  raw aliases, formatting, live timer/network phases, pending response identity,
  rejection/cancellation and legacy Weak scopes.
- Actual `workspace_protocol_test` passes 315,658 frame/path/entry/wire/limit/
  ordered-fault comparisons in each mode. Its existing 16/64 MiB allocation
  assertions are unchanged and pass.
- Full provenance audit passes: 364 receipts, 2,194 Source hashes, 5,427 product
  hashes, 3,021 required local contracts, 1,134 production ML/Mli files and
  2,606 unique authenticated products. Compiler-owned assemblies increase from
  47 to 49: 32 local, 13 static and 4 public.

Logs are in ignored `build/public-types-*.log`; compiler logs are under sibling
`.coordination/native-public-types-*.log`. Host fixtures use the existing
external Dune build directory to avoid the previously diagnosed default cache
problem. No frozen reference, assertion or production behavior was changed.
No guest image was rebuilt, installed or restarted, and no marketplace was
changed.

### Remaining work

The goal of exclusive Soma generation is **not complete**. The audit still
reports `soma_only_generation_complete: false`. Thirteen Python root/boot
renderers, two syscall-sharing helpers and additional inline type/module/literal
assembly paths remain. Receipt authentication alone is not exclusive Soma
ownership.

The largest individual root renderer remains `render_pinbox_root` (83 lines
in the current file). This compiler capability handles ordinary Source public
type equations, a prerequisite shared by that and other roots. Finishing
Pinbox still needs checked cross-module nominal type reexports, ordered public
provider/alias applications, and a fresh public lexical exception slot with
binding rebasing. Its generic formatting, exact exception identity, timer/
network phases, owners and lifetime behavior must be preserved. Existing native
algebraic reexports do not by themselves handle its ordinary parametric Source
JSON type. These capabilities belong in Soma; copying the remaining renderer
strings into a new adapter would not satisfy the goal.

<a id="validation-2026-11-26-regex-publication"></a>

## 2026-11-26 — Regex facade published entirely by Soma

Soma compiler support is on default `gradual` at `e6c65a9c3a`.

`render_regex_root` is deleted. `regex_public_facade.soma` and the typed
`regex_publication.definition` own the complete facade: public syntax constructors,
the nominal compiled-regex record, the existing Bad exception alias and all
15 public values. Python authenticates and concatenates complete compiler
artifacts. It no longer parses generated record/exception/variant declarations
or emits Regex OCaml.

Soma now supports a renamed record view of an owned algebraic member, including
mutable recursive and mutually dependent fields. Qualified field types come
directly from the schema type checker and are retained in separate library
metadata; generated OCaml is not scanned. A typed exception publication aliases
an exception declared by that owned group, retaining its original slot and
payload. It cannot invent or alias an arbitrary external constructor. The new
exception descriptor is appended; previous tags/layouts and existing group
identities remain unchanged.

Existing initialized publications express the default parser, class lookup,
tree conversion, compilation and fixed-pattern functions as their original
partial applications. Required compile labels and optional case flags remain.
Separate checked monomorphic borrows of the original polymorphic providers
prepare the defaults; their public generic aliases retain all type parameters.
There is no native evaluator, callback wrapper, replacement policy or new axiom.

Validation:

- Soma release `@install` and the new owned-publication fixture pass. Native and
  bytecode check complete bidirectional interfaces, renamed mutable recursive
  records with sibling-type references, original record/payload identity,
  nullary/positional/inline-record exception aliases and catches in either
  direction. Exact allocation matches the direct oracle for exceptions and
  records, and mutable payloads have their natural Weak lifetime. Invalid
  owners/shapes/exceptions/names/collisions fail. Source/product authentication,
  trusted assumptions, exception-signature-sensitive semantic/ABI identities
  and obsolete-product cleanup pass.
- The existing Source record/variant/group publication fixture passes unchanged.
- Complete before/after Regex public interfaces match in both directions against
  actual Solo5 Lx interfaces, including syntax constructors, nominal compiled
  records, the exception slot, generic APIs and required/optional labels.
- An independent full-facade AST comparison expands the single canonical include,
  erases type annotations and resolves only four original pure function aliases.
  Every declaration and initialization expression matches the prior facade.
- Existing `regex_root_test` passes in native and bytecode, including generic
  tree and record aliases, Bad classification, original engine records, flags,
  positions and the unchanged large-output allocation assertion.
- Existing `regex_test` passes 99,189 cases per backend, including scanner/parser
  results, ordered primitive faults, all 20 shared Re constants, externally
  owned cursors, failure phases, borrowed input lifetimes and callback context.
  Existing `regex_api_test` passes 4,634 comparisons per backend, plus seven
  group-handle Weak cases, three primitive-capability Weak cases and exact frozen
  parser/compile failure boundaries and exception identity. Their frozen
  references and allocation assertions are unchanged.
- New `regex_publication_test`, included in Dune's native/bytecode `runtest`,
  retains the previous complete facade as an independent direct-expression
  oracle. Complete public interfaces, original function aliases and the Bad
  slot/payload match. All nine allocation comparisons over 1,000 calls are exact:

| Operation | Native bytes, each implementation | Bytecode bytes, each implementation |
|---|---:|---:|
| posix_class | 664,096 | 536,144 |
| parse | 34,752,096 | 40,744,144 |
| api | 1,568,096 | 1,808,144 |
| to_re | 18,888,096 | 21,080,144 |
| compile | 14,320,096 | 14,816,144 |
| fixed | 7,072,096 | 6,648,144 |
| exec | 248,096 | 248,144 |
| matches | 96,096 | 96,144 |
| all | 1,256,096 | 1,296,144 |

The existing Regex Root's Source, proof contracts/witnesses, assumptions and
all runtime product hashes are identical to the prior receipt. Only its obsolete
Python-generated `regex.ml` product is removed. Publication adds no theorem or
native-law axiom; its existing trusted assumption is the primitive integer type.
Make's aggregate regeneration paths and the public facade target now invoke the
new producer after its dependencies.

The production provenance audit passes: 372 receipts, 2,283 Source hashes,
5,632 product hashes, 3,041 local contracts; 1,158 production ML/Mli files,
2,724 unique authenticated products and 56 compiler-owned assemblies.
`soma_only_generation_complete` remains **false**. Nine root/boot renderers and
additional inline Python publication/representation emitters remain. The boot
coordinator is the largest remaining renderer at 45 lines, followed by Pinbox
at 42 lines.

Logs are in ignored `build/regex-publication-*` and sibling
`.coordination/owned-publication-*`. These are host/compiler checks; no guest
image was rebuilt, installed or restarted, and no marketplace was changed.

<a id="validation-2026-11-26-renderer-bootstrap-removal"></a>

## 2026-11-26 — Remove obsolete Python OCaml bootstrap paths

Thirty renderers still carried one-time migration branches for inputs without
Soma region markers. Some constructed OCaml module aliases and helper bindings
directly in Python. These paths are now removed, together with unused legacy
code/anchor tables. The current repository already contains all marked regions.

Renderers now require the existing region delimiters, validate their cardinality
and order, and insert only whole authenticated Soma artifacts. Missing regions
fail rather than invoking historical migration code. Delimiter strings remain
read-only selectors: the renderer preserves the delimiters already in the
input, and does not manufacture new OCaml comments or declaration text.

`soma/test-rendered-region-boundaries.py` checks every one of the 31 renderers,
covering 53 current regions. Current full units remain byte-identical, as do
bytes outside each region. It rejects 319 missing, duplicate, reversed or invalid
final-entry cases. The script-entry renderer retains its original requirement
that the entry group remain last. The test also rejects reintroduced bootstrap
branches or inline OCaml literals in rendering functions.

All seven existing catalog renderer test methods still pass. Production
ownership auditing passes with 379 receipts, 2,393 Source hashes, 5,886 products
and 3,056 local contracts. No production OCaml file, Source proof, frozen runtime
oracle or assertion changed. No runtime build/restart/install was needed for
this removal of obsolete migration utilities.

This stage does not finish the complete goal: Python comment banners in the
main driver still need removal and a complete generation-origin audit remains.

<a id="validation-2026-11-26-search-publication"></a>

## 2026-11-26 — Search facade emitted entirely by Soma

`render_search_root` (30 lines) is deleted. The new checked Source producer owns
both module aliases, the original matcher record view, opts/state aliases,
original rule record view, five direct value/table aliases and the entire
15-member nested projection of Search_public_root.public_api. Python
concatenates whole authenticated module/type/canonical-value artifacts. There
is no Search OCaml template or schema/interface parsing in that publication.

All 31 original root runtime products, its complete Source inventory, required
contract/witness and assumptions are byte-identical after removing only the old
facade's product ownership. The public tuple is borrowed directly, with no new
record, reconstructed tuple, closure, callback bridge or retained wrapper.
The opts/state public aliases now point directly to their original canonical
owned types rather than through Search_command's identical aliases. The nominal
records, mutable fields and labelled function APIs are unchanged.

Existing Soma capabilities are sufficient; Soma remains at `64e2e710c5` on
`gradual`. `search_publication.definition` derives the matcher from the original
owned schema and the rule from the original Source record. A checked native
record alias types the borrowed parser result. The public tuple's complete
logical type is derived directly from the actual Source public_api definition,
including every callable schema and argument label. Python never infers or
prints that interface. No production handwritten Kykeon OCaml, adapter, axiom
or native law was introduced.

The new facade preserves rule-interface authentication and additionally checks
all Source hashes from the rule producer's receipt. Module owners, four public
types, five aliases, full projected member names and all declaration ordinals
are validated before publication. Four private producer program/interface/
binding products and the captured standalone canonical module are omitted.
The sole new generated record-alias module is a type equation, not a runtime
adapter. Both global Make generation entrypoints invoke the facade producer
after the runtime; its separate target lists every Source/.exp/definition input.

Validation:

- Native extraction, required proof/assumption audits and the complete actual
  Solo5 public API comparison pass in both directions.
- Entire facade ASTs match after explicit annotations and only the two canonical
  opts/state alias substitutions. Those substitutions are read from the actual
  Search_command interface, whose complete bytes match its checked receipt.
  No declaration, initializer, pattern, ordering or scope is omitted.
- A new fixture preserves the complete prior facade, authenticated against its
  original receipt. Complete APIs and all 20 original function/table/provider
  objects match; matcher/rule objects retain nominal and field identity. Eight
  exact allocation comparisons pass per backend, including matching, ignore
  parsing/verdicts and labelled partial applications. Over 1,000 applications,
  complete facade initialization allocates exactly 168,096 bytes for both native
  versions and 168,144 for both bytecode versions. No assertion was relaxed.
- Native and bytecode each pass 224,023 existing Search policy/command result,
  state, effect and fault comparisons and 19,718 grep/rg command/binary-flow
  comparisons. Frozen engine faults, primitive/capture identities, consumed
  matcher/input/state Weak windows, labelled callback scope, exact exceptions,
  promise phases, later cancellation/rejection/Lwt contexts, and all 12 pending
  owner histories pass unchanged. Original 200,000-line output allocation,
  200,000 retained-match-span and 200,000 operand checks remain intact. Source
  providers retain exact option/name-list and output-option identities. No
  frozen oracle or runtime assertion changed.
- Five actual-extraction gates reject stale rule Source, corrupted rule interface
  bytes, a changed type name, changed projected member and wrong module owner
  before writing any product or receipt. All previously checked output bytes
  remain unchanged.
- Full source ownership audit passes: 375 receipts, 2,359 Source hashes, 5,780
  products, 3,055 local contracts, 1,164 production ML/Mli files and 61 checked
  compiler assemblies. This is provenance coverage, not Soma-only completion.

Logs are in ignored build/search-publication-*. No guest image or marketplace
was rebuilt, installed, restarted or changed. All named root facade renderers
are now removed, but active inline Python emission and dormant migration
bootstrap paths remain. See [remaining emission](PYTHON-OCAML-REMAINING.md).

<a id="validation-2026-11-26-sed-publication"></a>

## 2026-11-26 — Sed facade emitted entirely by Soma

`render_sed_root` is deleted. The checked runtime Source now declares its full
lexical assembly: the original fresh Sed_error slot, complete public header,
original visual/spec aliases and the same 13-member projection from its sealed
local Checked module. The existing public-types producer emits the final
apply_case row wrapper and unchanged result declarations. Python authenticates
and concatenates these whole compiler artifacts; it prints no Sed OCaml.

The header's canonical value artifact is authenticated as a complete byte
capture in the assembly before its redundant standalone module is omitted.
The native bindings retain their original runtime provider fields; unused
publication-only fields are omitted by the existing lexical assembly behavior.
The original exception constructor is rebased to the enclosing Sed_error slot.
Type-only local callable captures remain aliases to the same canonical types.

Soma `5e7e02cfb5` on `gradual` adds a checked Variant Input publication. It derives
an upper-bounded row from the original closed variant's tags/payloads and emits
the same ordinary function and direct type coercion. The selected input, other
arguments and result are checked; parameter strings are plain validated names,
not code. There is no variant reconstruction, callback bridge or per-call
conversion allocation. This preserves Sed's public `[< U | L | N]` acceptance.
The metadata is included in that publication's semantic/ABI identity without
changing existing descriptor layouts or clients that do not use the capability.

All original runtime Source definitions, native provider schemas, required
proof contracts/witnesses and trusted assumptions are unchanged. Both public
type artifacts are byte-identical to the previous producer output. No new
production handwritten Kykeon OCaml, adapter, axiom or native law was added.

Validation:

- Soma release `@install` and the new variant-input fixture pass in native and
  bytecode: complete API equality and subtypes, original row/payload/promise
  objects, caller context, synchronous exception identity, cancellation, exact
  call allocation and natural partial-payload Weak ownership. Invalid domains,
  arities, parameters and callable shapes fail. Source/product/ABI provenance,
  no new assumptions, selected-position hash sensitivity and cleanup pass.
- Existing lexical-exception, open-variant and initialized-postlude fixtures
  pass; a cold Kernel-return receipt remains byte-identical.
- The entire production Sed public API compiles against the actual Solo5 Lx
  interfaces and matches its previous facade in both directions, including
  all records, variants, constructors, labels and upper-bounded rows.
- The outer AST comparison retains every declaration, order, initialization
  and the sealed Checked boundary. It removes annotations, normalizes only the
  original fst projection and verified closed case-kind type alias, and checks
  that each added local callable capture is only its existing canonical type
  alias. Checked internals are excluded from that AST comparison and are
  validated separately by unchanged runtime Source/provider/proof identities.
- Native and bytecode each pass 66,816 original Sed comparisons, 2,984 runtime
  state/trace/result/fault comparisons and 4,766 command comparisons. The native
  policy suite retains 50 flatten cases, 25,000 nested blocks, all frozen
  provider/consumed-program/substitution Weak windows, primitive exception
  identities, mutation prefixes and borrowed terminal strings. No oracle or
  assertion was changed.
- A new Dune fixture preserves the complete prior facade, authenticated against
  its original receipt. It checks complete APIs, header object identity, row
  subtypes, live parsing/execution and 13 exact allocation comparisons per
  backend. The substitution oracles use independent compiled regexes so both
  start with the same mutable cache state. Full facade initialization over
  1,000 applications allocates exactly 41,867,776 bytes for each native oracle
  and 41,491,824 bytes for each bytecode oracle.

Logs are in ignored `build/sed-publication-*` and sibling
`.coordination/variant-input-*`. The provenance audit passes, while
`soma_only_generation_complete` remains false. Three facade renderers plus
inline Python representation/publication emitters remain; Findx is next at
33 lines. No guest image was rebuilt, installed or restarted, and no marketplace
was changed.

<a id="validation-2026-11-26-sed-types"></a>

## 2026-11-26 — Source-owned Sed public types — 2026-11-26

Sed's three policy variants, two concrete address aliases and five owned
storage types now come from checked Soma declarations. Python no longer parses
`sed_policy.mli`, rewrites a native group's declarations into nominal equations,
or splits the generated group's `result` record out of OCaml text. Supporting
compiler commit: `6d77aa976c` on Soma's default branch `gradual`.

A group-selection declaration names checked native algebraic members in their
original order. The compiler captures local type-variable uses while checking
and printing each native field/constructor type. Separate library metadata
retains those dependencies, and selection requires every referenced local
member. Recursive components therefore stay together; independent records can
be published separately. Dependencies follow the actual type representation,
including transparent aliases that erase a logical type argument. No generated
OCaml parsing is used to infer them.

Existing metadata layouts/tags stay intact: the dependency table is a separate
library object and the type-only body variant is appended. Full constructors,
inline records, mutable fields and canonical nominal owners come from the
checked group descriptor. Earlier public Source types can be used in later
Source variant payloads and aliases. No conversion, getter, new runtime
operation, adapter or logical axiom was introduced.

One publisher selects two complete namespace artifacts. The first contains the
policy/address and `cmd`/`instr`/`op`/`input` declarations. The second contains
only `result`. The renderer authenticates and copies the two whole artifacts
into their original positions. Keeping the trailing record after the checked
runtime preserves that runtime's use of the standard polymorphic `result`
type. Bulk and direct Makefile rules generate both artifacts first without
requiring newer grouped-target Make syntax.

### Validation

- Soma builds with `@install`. The extended Source-type fixture passes native
  and bytecode recursive/generic variants, related Source payloads, mutable
  node/edge groups, independent result/erased-parameter records and aliases of
  selected members. It rejects incomplete recursive selections, unknown,
  duplicate/reordered members, invalid owners and public name collisions.
  Existing nominal typing, physical identity, exact no-conversion allocation,
  mutability mismatch, semantic hash, provenance and cleanup assertions remain.
- Existing full algebraic-reexport and static exception fixtures pass in both
  modes, including original recursive/inline/mutable representations, borrowed
  object/buffer identity, exact allocation, fresh exception slots and natural
  Weak retention/release checks.
- Sed's required proof contracts/witnesses and assumption set are unchanged.
  All original runtime product hashes except the final facade match its
  baseline. The complete executable body is byte-identical, and a real OCaml
  parser confirms the entire executable syntax tree, including exceptions, is
  unchanged after excluding top-level type declarations.
- The complete public module signatures are assignable to the before version
  in both directions against actual host modules and matching vendored CMIs.
  This retains constructors, records, mutability, generic APIs, optional/required
  labels and the public polymorphic-row wrapper.
- Every final facade contains both complete authenticated artifacts unchanged.
  The dual-artifact publisher reproduces its entire receipt exactly. Changing
  the trailing artifact is rejected before replacing any existing runtime
  product or receipt; the test restores the original artifact afterward.
- The previous Findx, Textutil and Pinbox type publishers and the unannotated
  cold client `kernel_public_ret_root` reproduce their complete old receipts.
- Native and bytecode each pass Sed's 66,816 replacement/execution/state cases,
  2,984 runtime state/trace/result/fault cases, 4,766 command/async/cancellation
  cases, and 82 focused native-policy identity/mutation/lifetime checks plus
  the 25,000-nested-block case. No frozen reference, assertion or resource limit
  was changed.
- Full provenance audit passes: 368 receipts, 2,244 Source hashes, 5,510 products,
  3,031 required contracts, 1,134 production ML/Mli files and 2,647 unique
  authenticated products. Compiler-owned assembly count remains 54; this
  type-only publisher is a separate artifact category.

Logs are under ignored `build/sed-types-*` and sibling
`.coordination/algebraic-selections-*`. No guest image was rebuilt, installed
or restarted, and no marketplace was changed.

### Remaining work

The audit still reports `soma_only_generation_complete: false`. Sed's renderer
shrinks from 63 to 34 lines, but its exception/module scope, provider aliases,
tuple publication and public row-widening wrapper still need checked Source
composition. Boot (57 lines) is now the largest renderer, followed by Pinbox
(48), TTY/Guest/Workspace (46), Regex (45), ELF (40), Textutil (39), Cmd (38)
and Sed (34). Thirteen root/boot renderers, two syscall-sharing helpers, the
boot console literal emitter and additional inline declaration/literal paths
remain. Counts do not establish a percentage of exclusive Soma ownership or
end-to-end verification.

<a id="validation-2026-11-26-static-assemblies"></a>

## 2026-11-26 — Checked Source static assemblies

Soma can now own static module publication with `OCaml Native Static Assembly`.
Source declares the checked main, module name, ordered public value/type aliases
and packed-module unpacking. Every member must be a transparent definition in
the same namespace and a dependency of main, including its type annotations.
Names, declaration kinds, type parameter counts and packed-module types are
checked before extraction. No arbitrary OCaml expression or logical evaluator
is added.

The backend retains these Source members and captures their actual allocated
names and type parameter counts from extraction's MiniML/name table. This
handles compiler renaming directly, including the tested Source name
`external` becoming `external0`. Publication uses nonexpansive value aliases;
generics, existing function objects, mutable cells and packed members are
preserved. The full fresh interface/program/bindings are emitted together with
Source/artifact hashes, checked main contract and ordered ABI/layout identity.

Kykeon's 13 former `render_shell_static_module` users now declare their layout
in `.soma`: source/logger, public wait/filesystem, Shell header types/factory,
output lines/words/format, dispatcher parsing, and arithmetic tokens/public/
parameters. The Python template and logger-unpacking code are removed. Python
validates and copies complete compiler artifacts. The Shell header renderer
compares those artifacts directly instead of guessing extracted type names.

All 13 fragments match both the former renderer on fresh compiler output and
their saved prior fragments, after changing only provenance comments and one
transparent type-alias reference. That reference now targets the actual Source
alias `Checked_shell_header_factory_root.spawn0`; both its implementation and
interface explicitly state `type spawn0 = spawn`. The old Python template
selected the imported `spawn` by name. The public type remains equal to it.
No runtime expression changes, frozen references, behavior assertions,
allocation thresholds or lifetime checks were substituted.

Validation completed:

- Soma release `@install` build.
- New static-assembly fixture in native and bytecode: unrestricted generic
  inputs, same-closure aliases, keyword renaming, parameterized type equations,
  initialization order/counts, packed abstract/generic/optional members,
  original live cells, promises/context/cancellation/faults, exact allocation,
  natural Weak retain/release, invalid declarations, semantic fingerprints and
  stale artifact cleanup.
- Existing local-assembly fixture passes in both modes.
- An unannotated public return module reproduces its entire receipt, including
  product bytes, contracts, properties and assumptions.
- Six existing production fixture groups pass in native and bytecode:
  `kernel_logger_test`, `kernel_public_bindings_test`, `shell_header_test`,
  `shell_output_bindings_test`, `shell_dispatch_helpers_test`, and
  `shell_arithmetic_root_test`. These use their unchanged frozen implementations
  and exact public-interface, label/default/generic, phase, identity, allocation,
  promise, cancellation and natural-lifetime checks.
- The final provenance audit validates 364 receipts, 2,194 Source hashes,
  5,415 product hashes and 3,003 local contracts: 1,134 production ML/Mli files,
  2,594 unique authenticated products, 32 local and 13 static compiler-owned
  assemblies. It explicitly reports the overall Soma-only migration incomplete.

Evidence is in `build/static-assembly-{migration,host-tests,final-audit}.log`,
`build/static-assembly-provenance.json`, and the compiler fixture logs under
`../.coordination/native-static-*.log`. A fresh isolated host build directory
was used after the previously pruned Dune cache proved stale; it was cleaned
with Dune after successful verification. No frozen test or build rule changed.
No guest image build or application restart accompanies this checkpoint.

Remaining Python emission includes standalone public facades, appended value
applications and interfaces, ordinary public record/variant equations, shared
syscall representation publication, and outer-boot composition. The next
capabilities must cover these checked Source layouts without introducing
runtime OCaml templates or adapters elsewhere.

<a id="validation-2026-11-26-syscall-type-equations"></a>

## 2026-11-26 — Syscall type equations emitted by Soma

`share_syscall_variant` (25 Python lines) and `share_syscall_routes` (28) are
deleted. Their two clients now declare checked in-place type equations after
main: the dispatcher reuses kernel_syscall.syscall_kind, and the provider
reuses the dispatcher's 14-parameter routes record. Soma emits the complete
original constructor/field declarations in their original positions, including
the native nominal equations. Python authenticates whole compiler products;
it no longer parses or rewrites either OCaml type.

Soma `22c7908729` on `gradual` adds `OCaml Native Type Equation main Reuse ...
As "Module.type"`. The source is an imported checked runtime inductive in the
client main's dependency closure. Qualified targets, parameters, payloads,
fields and actual printed implementation/interface are checked. The original
MiniML type printer supplies every constructor, label and field type; only the
native equality is added. The separate value and brand printers are unchanged.
No module frame, converter, reconstructed value, custom runtime evaluator,
handwritten production Kykeon OCaml, adapter, axiom or native law is added.

The owner main's semantic/ABI identity includes the equation target, logical
source and arity. Existing library descriptors are unchanged. A new manifest
authenticates the actual Source and complete fresh raw ML/Mli products, as well
as the printed name/arity and ABI identity. The Kykeon driver requires the
registered equation inventory: deleting a directive cannot silently publish an
unaliased type. It preserves authentication of each upstream producer's whole
Source inventory and native interface. All verification precedes destination
writes and receipt publication.

Validation:

- Soma release @install passes. The new compiler fixture compares complete
  units with an independent implementation of the old Python header-rewrite
  method used only in the test oracle. Native and bytecode both pass complete
  module APIs, all constructor payloads, generic record fields, original
  promise/result/context/exception/cancellation identities, natural record-owner
  Weak release, exact call allocation (96/96 B native, 144/144 B bytecode), and
  exact complete-unit/brand initialization allocation. Over 1,000 applications
  that initialization is 3,801,568 B native and 4,081,616 B bytecode for each
  corresponding oracle.
- The fixture rejects invalid owners, dependencies, targets, erased proof and
  hidden polymorphic fields; native compilation rejects an incompatible actual
  target record. Target-sensitive semantic/ABI identity, whole product/Source
  authentication, entrypoint scoping and stale metadata cleanup pass.
- Existing static-assembly, tuple-projection and record-publication fixtures
  pass unchanged. Cold Kernel-return and Vfs-root extractions preserve their
  complete receipts byte-for-byte under the new compiler.
- Entire actual Solo5 dispatcher and provider APIs compile against the previous
  versions in both directions, preserving all public constructors and record
  fields, argument labels and generic parameters.
- The dispatcher ML and Mli are byte-identical to the former Python-rewritten
  products. Provider ML and Mli differ only by one line break in the 14-parameter
  equation header. Complete implementation AST comparisons pass with no omitted
  declarations or normalization. No runtime value/handler/brand definition is
  changed. All five existing required contracts/witnesses and both assumption
  sets are unchanged. Three dependent producers (file provider, filesystem
  root and routing root) also retain every product, contract and assumption.
- Native and bytecode each pass the existing 90,785 syscall selection/alias/
  compatibility/argument cases and 70,212 provider/register/fault/promise cases,
  plus the actual provider assembly's live thread/process/table, raw path,
  optional read, socket-order, synchronous fault and raw promise assertions.
  No frozen reference or assertion is changed.
- Six actual-extraction gates reject a missing equation, wrong target, stale
  upstream Source, corrupt upstream interface, corrupt compiler product digest
  and corrupt ABI identity digest before writing any output or receipt. Each
  preserves the previous checked products. Metadata-corruption tests wrap the
  real compiler only within temporary test directories and emit no OCaml.
- Final source ownership audit passes with 375 receipts, 2,359 Source hashes,
  5,783 products, 3,055 local contracts and 1,164 production ML/Mli files.
  Provenance coverage still does not establish exclusive Soma generation.

The measured active remainder falls from 156 Python emitter-block lines
rewriting 454 OCaml declaration lines to 103 -> 130 across eight groups. These
counts exclude copied whole Soma products, comment banners and dormant bootstrap
paths; see [remaining inventory](PYTHON-OCAML-REMAINING.md). Mem/Stubs public
record/endpoint views are the largest remaining group (87 OCaml lines).

Logs are in ignored build/syscall-equations-* and sibling
.coordination/extraction-type-equations-*. No guest image or marketplace was
rebuilt, installed, restarted or changed.

<a id="validation-2026-11-26-tar-tuple-publication"></a>

## 2026-11-26 — Source-owned Tar tuple publication, 2026-11-26

Tar now publishes octal/cstr/pax through the checked Source command
`OCaml Native Public Projection main From fields As "(octal, cstr, pax)"`.
Soma emits a complete flat program/interface and the direct tuple destructuring
binding with derived signatures. Python authenticates the whole assembly and
checks the complete expected endpoint inventory; it constructs no declaration.
The original tuple is not recomputed/copied and its function members are not
wrapped. No main tuple, Checked frame, constructor, new initialization, adapter,
axiom or native law was added. All original helpers and generic APIs remain.

The compiler reuses its checked structural export-pattern validator, now with
an optional leaf check that existing callers leave unchanged. The new command
requires every tuple leaf (including skipped members) to have a monomorphic
runtime representation. Erased proof/type leaves and hidden higher-rank leaves
fail. Metadata is a separate library object; old serialized layouts/identities
are unchanged. Actual receiver names come from fresh extraction. The existing
complete assembly envelope binds Source, raw ML/Mli/bindings, layout and owner
contract. Public name collisions and imported entrypoint leakage are rejected.

Validation:

- Soma release @install and the new native/bytecode projection fixture pass.
  An independent original emitter is appended only inside the fixture to the
  complete baseline program. Reciprocal full APIs, flat/nested pairs/triples,
  original members/function/owner/promise identity, optional labels, generics,
  caller context, exact faults/cancellation, exact unit/call allocation and
  natural Weak ownership pass. Full-unit initialization allocations match at
  66,515,592 bytes native / 66,603,640 bytes bytecode per 1,000 test units.
  Wrong owners/dependencies/arity/patterns, duplicate/colliding names and erased/
  polymorphic skipped fields fail. Source/product evidence, name-sensitive
  identity with unchanged raw programs, import isolation and stale cleanup pass.
- Existing public-record and public-application fixtures pass in both backends,
  retaining original API/identity/label/context/fault/cancel/allocation/Weak gates.
- Actual Tar extraction passes with its original required proof contract/witness
  and assumptions unchanged. Every original product except facade ML/Mli and
  native ABI manifest is byte-identical. New complete assembly artifacts are
  captured; no new runtime compilation unit is introduced.
- The entire implementation AST is identical without omitted declarations or
  normalization. The complete interface AST differs only in octal's result
  spelling, Uint63.t versus int. The unchanged authenticated uint63.ml defines
  `type t = int`; comparison canonicalizes exactly that one occurrence within
  octal's signature and retains every declaration. Both actual Solo5 complete
  implementations compile with full interfaces, and reciprocal whole-module
  API constraints pass.
- Native/bytecode frozen suites each pass 141,881 Tar field/result/effect/fault
  comparisons, 8,688 load/state/order/fault/cancellation comparisons and five
  pending/cancelled device/header Weak lifetime comparisons. Public tests retain
  raw field aliases/string borrowing, live disk ranges, exact read phases and
  saved callback context. Existing assertions/oracles are unchanged.
- Seven real-extraction rejection gates cover missing projection, skipped/missing
  public member, corrupt Source/output/program/layout hashes and owner contract.
  Every failure preserves all previous products and publishes no receipt. The
  test-only shim changes metadata after actual compilation and emits no OCaml.

Compiler documentation is in sibling Soma's
`doc/native-public-tuple-projections.md`. Ignored evidence lives in
build/tar-publication-* and .coordination/public-tuple-*; original complete
products/receipt are backed up in build/tar-publication-before.

Active production emission falls from 47 Python implementation-block lines ->
13 OCaml declaration lines to 43 -> 9 across four groups. The kernel bind wrapper
(3 OCaml lines) is largest next. Dormant bootstrap strings and comment/banner
ownership remain separate cleanup work; the full objective is incomplete.
No guest image was built, installed, restarted or run during this migration.

<a id="validation-2026-11-26-textutil-publication"></a>

## 2026-11-26 — Textutil facade emitted entirely by Soma

`render_textutil_root` is deleted. `textutil_publication.definition` declares
all 13 original module aliases and all 17 direct public value aliases. The
existing public-types producer emits these complete checked scopes alongside
its unchanged key, dfile and edit declarations. The runtime Source selects
`public_frontend` with its original full nested export pattern through
`OCaml Native Assembly`. Python authenticates and concatenates whole compiler
artifacts in their original order; it prints no Textutil OCaml.

Publication stays separate from runtime composition. Importing the new schemas
therefore adds no unused binding fields, initialization or ownership to the
local Checked module. Myers remains a fully generic direct alias, fields and
key_text keep their original optional labels, and the original record/variant
owners remain nominally equal. The public calendar tables, RNG cell, input
function and formatter objects are borrowed from their existing owners.

This uses the existing Soma compiler on `gradual` at `4d42e81bd5`; no compiler
change or new production adapter was needed. The complete original runtime
Source is unchanged apart from the appended assembly declaration. All original
required proof contracts/witnesses and trusted assumptions are unchanged. The
public record declarations are byte-identical to their previous compiler output;
the publication producer retains its existing integer/float type assumptions.

Validation:

- The entire before/after facade OCaml AST matches, including the sealed Checked
  signature, native binding module and runtime program. The comparison removes
  explicit value annotations and resolves only the original module aliases.
  No implementation block or public declaration is excluded.
- Complete before/after facade signatures compile against the actual Solo5 Lx
  interfaces and match in both directions. Every exported module, record,
  variant, generic function and argument label is included.
- Existing native and bytecode frontend tests each pass 31,334 full-original /
  actual-production-copy route, alias, effect, scope and fault comparisons,
  retaining frozen context, output/rejection identity, timestamp and borrowed
  calendar/RNG/option/formatter checks.
- Existing native and bytecode core tests each pass 317,758 comparisons plus
  the original 200,000 cursor-step allocation checks. Sort-native tests retain
  raw float bits, labels, aliases and exact exception stages. Diff tests each
  pass 2,114,133 comparisons and retain native array/time identities and frozen
  Weak phases. No existing oracle or assertion was changed.
- A new Dune fixture retains the entire previous facade, authenticated against
  its previous receipt, as an independent oracle. Complete APIs match; all 17
  direct aliases are the original function objects; integer and bytes Myers
  inputs preserve polymorphism; calendar/RNG/input objects retain original
  sharing; partial commands retain and release their original context naturally.
  All 28 allocation comparisons are exact in native and bytecode, covering
  direct helpers, optional labels, initialized date/format/range helpers,
  actual cat/wc/head commands and full facade initialization.
- The host support library omits generated interfaces and consequently infers
  broader types through some extraction casts. The fixture gives both oracles
  the existing production types for Myers/blocks/ranges/normal formatting/digest
  using test-only direct aliases, without wrappers or policy. Production API
  equality is independently checked against the real Solo5 interfaces.
- `soma/test-textutil-publication.py` verifies that stale publication Source,
  corrupt value/module artifacts and a byte-authenticated wrong public inventory
  all fail before publication. It runs actual runtime extraction in isolated
  roots and verifies every existing output and the previous facade remain
  unchanged; no unchecked receipt is written.
- The source-ownership audit passes. Receipt coverage still does not establish
  exclusive Soma generation: `soma_only_generation_complete` remains false.

Logs are in ignored `build/textutil-publication-*`. Five facade renderers and
additional inline Python representation/publication emitters remain; Cmd is now
the largest facade renderer at 38 lines. No guest image was rebuilt, installed
or restarted, and no marketplace was changed.

The audit covers 372 receipts, 2300 Source hashes, 5666 product hashes and 3046 local contracts, with 59 compiler-owned assemblies. Facade initialization over 1,000 applications allocates exactly 53,275,960 bytes for each native oracle and 54,420,008 bytes for each bytecode oracle.

<a id="validation-2026-11-26-tty-publication"></a>

## 2026-11-26 — TTY facade published entirely by Soma

Soma compiler support is on default `gradual` at `d46cafcda2`.

`render_tty_root` is deleted. `tty_public_facade.soma` and the typed
`tty_publication.definition` own the complete facade: three module aliases,
mutable screen/terminal records, the public parser constructors and parser alias,
and all 26 public values. Python authenticates and concatenates complete compiler
artifacts; it no longer parses generated record/variant declarations or emits
terminal OCaml. The terminal policies and existing C implementations are unchanged.

Soma now supports checked native tuple publications and typed references to their
members. The policy and stream command tuples are destructured directly, once,
in a canonical module, in their original declaration order. Ignored members remain
ignored. Public create retains its optional labels. CSI/OSC initialization applies
the original Root providers directly to the original projected reply callback.
There is no new runtime evaluator, adapter, tuple reconstruction or callback wrapper.

Validation:

- Soma release `@install` and the new native/bytecode projection-publication
  fixture pass. It checks complete public interfaces, independently generic
  tuple members, scalar members of generic tuples, original functions/cells,
  promises/context/faults/cancellation, exact allocations and natural Weak
  release. Projection-only namespaces, mixed ordinary/projection ordering and a
  mutable field changed between native-binding and raw-export initialization
  retain one snapshot. Invalid shapes, members, types, owners, collisions and
  dynamic getters are rejected. Source/product hashes, trusted assumptions,
  semantic/ABI sensitivity and stale-product cleanup are checked.
- Existing initialized-publication and native-field fixtures pass unchanged.
  A cold Kernel-return extraction reproduces its previous complete receipt.
- Complete before/after TTY module types match in both directions against the
  real Solo5 Lx interfaces, including mutable records, nominal parser constructors,
  optional creation labels and every callback signature.
- An independent complete-facade AST comparison expands the single canonical
  include, erases type annotations and resolves only the original module aliases
  and the checked transparent parser alias. The entire facade matches, including
  tuple patterns, public declaration order and initialization expressions.
- Existing `tty_root_test` passes in native and bytecode: full API/labels/aliases,
  public resize/CSI/OSC phases, raw callbacks, faults and terminal leases.
- Existing `tty_screen_test` passes 242,409 comparisons in each backend;
  `tty_stream_test` passes 174,619; `tty_policy_test` passes 14,312. Their unchanged
  frozen tests retain exact typing/reply/write/CSI Weak lifetimes, Buffer/box and
  shifted-row identity, live flags, reentry, wakeup context, optional stages and
  original callback faults.
- New `tty_publication_test`, run in both backends by Dune's `runtest`, compares
  the previous direct producer expressions independently against the public
  facade. Creation/stream callback objects are physically identical. Allocation
  across 1,000 calls matches exactly:

| Operation | Native bytes, each implementation | Bytecode bytes, each implementation |
|---|---:|---:|
| create | 17,344,096 | 15,968,144 |
| default_termios | 13,024,096 | 11,760,144 |
| resize | 44,688,096 | 37,392,144 |
| CSI | 22,064,096 | 38,632,144 |
| OSC | 2,992,096 | 8,768,144 |
| write | 218,965,776 | 210,247,280 |
| empty read | 11,040,096 | 11,512,144 |

The existing Root Source, proof contracts/witnesses, trusted assumptions and all
runtime product hashes are identical to the prior receipt. Only its obsolete
Python-generated `tty.ml` product was removed. The publication adds no theorem or
native-law axiom; its only existing trusted assumption is the primitive integer
type. Make's aggregate regeneration paths and public facade target invoke the
new producer after its dependencies.

The final production provenance audit passes: 371 receipts, 2,272 Source hashes,
5,600 product hashes, 3,041 local contracts, 1,150 production ML/Mli files,
2,706 unique authenticated products and 56 compiler-owned assemblies.
`soma_only_generation_complete` remains **false**. Ten root/boot renderers and
other inline Python publication/representation emitters remain; the largest
remaining renderers are Regex and the boot coordinator at 45 lines each.

Logs are in ignored `build/tty-publication-*` and sibling
`.coordination/projection-publication-*`. These are host/compiler checks; no guest
image was rebuilt, installed or restarted, and no marketplace was changed.

<a id="validation-2026-11-26-vfs-publication"></a>

## 2026-11-26 — Vfs facade emitted entirely by Soma

`render_vfs_root` (32 lines) is deleted. `vfs_publication.definition` and
`vfs_public_facade.soma` own the complete public facade: original Storage
include, one complete live-state record destructuring, original errno tuple,
content/path provider applications, split partial application, complete
endpoint-record destructuring and final entries alias. Python authenticates and
concatenates the whole compiler module-declaration and canonical value artifacts.
It emits no Vfs facade OCaml.

The two initializer records are destructured directly. No extra public record
binding retains their unrelated fields. Original generic/function types,
required/optional labels, shared counters, live clock/disk cells, record/variant
constructors and exception slots remain the same. The separate runtime engine
and its three required contracts/witnesses remain unchanged. Its 20 products
are byte-identical after removing only the previous facade product ownership.

Soma `64e2e710c5` on `gradual` enables native publication of complete checked
record patterns. It reuses existing record aliases, pattern validation and
emission. Actual constructor parameters are substituted before member types
are inferred, so generic and concrete record members are checked independently.
Incomplete fields, wrong qualifiers, erased/dependent fields, invalid member
types, dynamic getters, name collisions and arbitrary expressions fail. Pattern,
field types and order use existing semantic/ABI identities; no metadata layout
changes. No new axiom, law, production handwritten Kykeon OCaml or adapter was
introduced.

The former Vfs storage provenance checks remain in the new facade producer:
all storage receipt Source hashes and complete interface bytes are authenticated,
and its Storage alias/schema ownership must match the exact checked algebraic
product. The public include, four values and three projections also have checked
name, field, namespace and declaration-order inventories. Four unused private
producer program/interface/binding artifacts and the captured standalone
canonical module are not published; only the complete original-scope body is
inlined. The two new generated record-alias modules are type equations to the
original Vfs_root_runtime owners, with no runtime conversion.

Validation:

- Soma release @install and the new native-record-publication fixture pass.
  The complete extracted host application builds. Native and bytecode compare
  complete public APIs, independent generic members and concrete instantiations,
  original functions/cells, single initialization, promise/result/context/fault/
  cancellation identities, exact call and initialization allocations, and
  natural separate-member Weak lifetimes. Invalid declarations, Source/product
  authentication, order-sensitive identities and stale publication cleanup pass.
- Existing tuple-projection, assembly (including records/generics/erased fields)
  and initialized-postlude fixtures pass unchanged. Cold Kernel-early,
  Kernel-routing and Shell-path extractions preserve their complete receipts
  byte-for-byte, including every product and checked contract/witness.
- Complete actual Solo5 Vfs facade interfaces match both ways, including every
  constructor, exception, record field and function argument label.
- Complete public ASTs match after removing explicit annotations only. No body,
  declaration, pattern, initializer, order or scope is omitted from comparison.
- A new Dune fixture preserves the entire 14-line prior facade, authenticated
  against its original receipt. Complete APIs, original live-state identities,
  entries aliases and 15 exact allocation comparisons pass per backend,
  including optional partial applications and stateful operations on independent
  files. Full facade initialization over 1,000 applications allocates exactly
  22,648,096 bytes for both native versions and 29,872,144 for both bytecode
  versions. No allocation assertion was relaxed.
- Existing Vfs-root live-state/path/labelled-tail and asynchronous disk fault,
  context, clock and Weak checks pass in both backends. Native and bytecode each
  pass 145,368 path cases with original 16/64 MiB split allocation bounds and
  directory/table/key/payload/replace lifetime checks; 15,888 content cases with
  original storage/fault/cancellation/promise-phase assertions; and 40,960
  constructor/allocation cases plus 1M actual public constructor GC-timing checks,
  counter handles, float-box aliases and payload release. Frozen oracles and
  assertions are unchanged.
- Four actual-extraction gates reject stale storage Source, corrupted storage
  interface bytes, a changed public value inventory and reordered live-record
  fields before writing any product or receipt. Previously checked outputs stay
  unchanged.
- Full source ownership audit: 374 receipts, 2,342 Source hashes, 5,740 products,
  3,055 local contracts, 1,163 production ML/Mli files and 61 compiler-owned
  assemblies pass. This remains incomplete Soma-only generation: Search's
  30-line facade renderer and inline Python representation/publication emitters
  still remain.

Logs are in ignored build/vfs-publication-* and sibling
.coordination/record-publications-*. No guest image or marketplace was rebuilt,
installed, restarted or changed.

<a id="validation-2026-11-26-workspace-publication"></a>

## 2026-11-26 — Workspace facade published entirely by Soma

Soma compiler support is published on default `gradual` at `d4d5ab785d`.

`render_workspace_root` is deleted. The new publication-only Source namespace
`workspace_public_facade`, with `workspace_publication.definition`, owns the
complete public record equations and all sixteen public value declarations.
Python authenticates and concatenates the whole compiler-owned type and value
artifacts; it neither parses generated OCaml nor prints the facade declarations.
Make's ordinary dependencies and both explicit regeneration paths include the
new producer. Canonical generated modules are included in the native module
inventory and host copy rules.

Soma now supports checked initialized publications. `Static Initialize` applies
a borrowed provider to typed values; `Published Value` borrows an earlier checked
publication. A namespace with these operations has one canonical generated
module. Both raw exports and Source/native getters reuse it. In Workspace,
`control_operations` is initialized once and the original `create_for`,
`call_for`, `fetch_for` and `checkpoint_for` receive that exact shared function.
These remain direct native applications with their original labels and full
public types, rather than functions recovered from a replacement effect export.

This is publication work, with no new policy, adapter or trusted assumption.
The old workspace root's Source hashes, required proof contracts/witnesses,
assumptions and every runtime product are identical to the baseline. Its obsolete
Python-generated `workspace.ml` product is removed from that receipt; the new
producer authenticates the replacement facade. Native types preserve the exact
protocol entry and immutable workspace record owners. No conversion or copy is
introduced by their public equations.

Validation:

- Soma release `@install` build and initialized-publication fixture pass in
  native and bytecode. Effectful providers confirm the exact initialization
  order and a single owner across raw exports, native/Source getters and another
  namespace. Tests retain exact owners/cells/functions/payloads, labelled partial
  calls, generic aliases and covariant factories, context, promises, exception
  identity, cancellation, call allocation and natural Weak release. Invalid
  references, generic/type/arity mismatches and dynamic/literal blueprints fail.
  Source/product hashes, fingerprint sensitivity and obsolete product cleanup
  are checked. Existing borrowed-binding and callable-export suites pass.
- Cold extraction of the public Kernel return client reproduces its complete
  earlier receipt byte for byte.
- The actual production before/after facade and new canonical module compile
  against Solo5 Lx interfaces. Complete public module types match in both
  directions, including record labels/constructors and labelled creation.
- Independent OCaml AST comparison expands the single compiler-owned include,
  ignores explicit type annotations, resolves only original pure provider aliases
  and equates the two proven-identical record owner paths. The complete facade
  AST then matches the former renderer's output, with original declaration and
  initialization order.
- Existing frozen `workspace_root_test` passes in native and bytecode, covering
  protocol aliases, live network fields, labelled saturation, faults and Weak
  scopes.
- New `workspace_publication_test` compares the former direct provider
  composition with the published facade and checks original host/token objects.
  Over 1,000 calls, exact before/after allocations match in each backend:

| Actual public operation | Native bytes | Bytecode bytes |
|---|---:|---:|
| create | 4,520,096 | 4,784,144 |
| call without stack | 12,160,096 | 14,128,144 |
| fetch without stack | 12,984,096 | 14,904,144 |
| checkpoint with absent root | 12,720,096 | 14,120,144 |

- Final full provenance audit: 369 receipts, 2,257 Source hashes, 5,549 product
  hashes and 3,041 local contracts; 1,140 production ML/Mli files and 2,672 unique
  authenticated products. Compiler-owned assembly count remains 56: this facade
  uses typed publications rather than a new policy assembly.

The audit still explicitly reports `soma_only_generation_complete: false`.
Twelve Python root renderers remain, including TTY, Guest, Regex, the boot
coordinator and the remaining Pinbox composition. Inline publication/syscall
representation assembly also remains. The proof backlog in
`VERIFICATION-PROGRESS.md` is unchanged by this facade conversion.

Logs are in ignored `build/workspace-publication-*` and sibling
`.coordination/initialized-publication-*`. No guest image was rebuilt, installed
or restarted, and no marketplace was changed.

<a id="validation-2026-11-27-compiler-only-products"></a>

## 2026-11-27 — Compiler-only production OCaml products

This records the earlier Python-driven transition. The native project graph
has since replaced that driver and its origin helper; see
[the current gap implementation status](VERIFICATION-GAPS-PROGRESS.md).

The final driver cleanup removes its Python comment banner and publishes whole
Soma compiler files directly. The build-only `artifact_origin.Product` tracks
whole compiler artifacts and authenticated whole dependency products through
concatenation. Only ASCII whitespace may be added by Python. The driver checks
every product before writing any product or receipt; Source inputs outside the
compiler directory never acquire publication capability.

Receipts record complete compiler artifact sizes/hashes and product origin
segments. The audit recursively checks whole dependency products, compiler
artifact boundaries, complete byte coverage and the absence of Python content.
It independently covers all embedded production regions with whole products
and whitespace, reading actual bytes rather than normalized text. Existing
region delimiters are retained metadata. `--require-soma-only` fails on missing
coverage or remaining Python banners. Make includes the helper in 325 generation
rule dependencies.

Completed checks:

- The banner-only sweep freshly extracted 290 modules: original Source,
  theorem contract/witness, assumption and classified-invariant inventories
  matched; all complete products matched except removal of 572 exact former
  banner comments. A later whole-inventory scan found two additional banners
  after Block's publication prefix. The all-module sweep below covers those.
- Seven artifact-origin unit methods passed. They cover whole artifact and
  dependency composition, ambiguous-prefix region matching, generic byte-copy
  operations losing provenance, arbitrary Python text/comments, Source inputs,
  changing compiler outputs, malformed origin inventories/sizes/hashes, partial
  artifacts, unexplained tails and cyclic dependencies.
- Four actual-extraction publication gates passed: plain-byte conversion, a
  whole-file slice, a no-op byte replacement and a Python comment are rejected
  before publication. Prior products remain untouched; no receipt is published.
- The existing real-extraction bind, network, catalog and Glob negative suites
  passed 8, 8, 10 and 12 cases respectively. No oracle or assertion was weakened.
- All seven catalog renderer methods and all 31 renderer boundary checks passed:
  53 current regions remain byte-identical, 319 malformed/final-entry cases fail,
  and removed bootstrap paths/inline OCaml construction do not return.
- A tracked-Python review covered 137 paths. All 47 OCaml-like literal uses
  outside tests are read-only validation, including the one explicit VFS
  module-ownership comparison in the driver. Actual publication is guarded by
  whole-artifact capabilities rather than relying on this textual review.

Terminal evidence:

- All 379 registered modules were freshly extracted under the copy-only guard.
  Every original Source/proof/assumption/classified-invariant inventory matched.
  All complete product bytes matched, except the exact two remaining Python
  banners nested after Block's publication prefix. The previous 290-module pass
  had already removed the other 572 banners.
- Recursive origin closure passed for all 5,886 receipt products: 5,896 whole
  compiler segments, 14 whole dependency-product references and 51,132,290 bytes.
- The strict production audit passed with `soma_only_generation_complete=true`:
  379 receipts, 2,393 Source hashes, 3,056 local contracts, 1,164 production
  ML/Mli files, 2,895 unique authenticated products, all 53 embedded regions,
  zero missing origin receipts and zero Python banners. Unowned nonblank
  production OCaml and tracked adapters remain zero.
- The final seven origin-unit methods, seven catalog renderer methods and
  31-renderer/53-region/319-negative boundary checks passed again. Python
  compilation and `git diff --check` passed.

The complete evidence is in ignored `build/whole-artifact-origin-run/` and
`build/source-origin-audit.json`; versioned enforcement, tests and the policy
make it reproducible. No Source proof, frozen runtime oracle or assertion was
weakened. No guest image build, installation, restart or marketplace action was
performed. Default-branch commit history records the tested merge and push.

<a id="validation-2026-11-27-markerless-units"></a>

## 2026-11-27 — Marker-free Kernel and Shell units

Removed all 106 BEGIN/END region-comment lines from `kernel.ml` and `shell.ml`.
Every other byte is unchanged. Both units contain only whole authenticated Soma
products and whitespace: 33 products for Kernel and 32 for Shell.

`soma-units.toml` records the complete ordered layouts, without embedded OCaml
text, slices or region markers. Compatibility render commands now publish the
complete unit instead of patching comment-delimited regions. Their read-only
Source/export-shape checks remain, and the production audit checks full-unit
equality against the recipe in addition to the existing source/proof/assumption
and recursive whole-artifact origin gates.

Validation: strict Source ownership audit, complete-unit negative tests for
missing/truncated/duplicate/reordered products and inserted source, catalog
corruption tests, compatibility renderer checks, and exact before/after comparison
showing that only marker lines were removed. No theorem requirements, frozen
runtime tests, generics, initialization or ownership behavior were altered.

This cleanup records ordering declaratively. Moving publication into Soma's
typed native build implementation is the next change; Python remains a
compatibility publisher and an independent read-only audit at this checkpoint.

<a id="validation-2026-11-27-native-project-build"></a>

## 2026-11-27 — Native project build graph: Guest

Python previously selected three manifest artifacts and evaluated
`guest.ml = source_types + module_declarations + value_reexports`.
These were whole Soma artifacts, but their selection/order/publication recipe
still lived in dynamically typed Python.

Soma now implements a typed TOML build graph, planner and runner outside Kykeon.
The supporting Soma commit is `36e6963130` on `project-build-graph`.
Its extraction, whole-unit composition and Dune compilation nodes have explicit
dependencies. It rejects cycles, output conflicts, wrong reference kinds,
unsupported artifact schemas, changed Source/artifact hashes, partial namespace
selections, duplicate initialization artifacts, path traversal and symlinks.
It invokes tools with argv and accepts no OCaml text or shell command strings.

`soma/guest.build.toml` owns Guest's extraction and three ordered artifact
selectors. The existing generator invokes the native graph and copies its
complete `guest.ml`. Source definitions, theorem requirements, trusted assumptions
and runtime APIs are unchanged; the build config is included in the Source hash
receipt. Native graph receipts also record config/output and ordered artifact
hashes. They are metadata, not new axioms or proofs of the build system.

Validation:

- Soma release `@install` build and native graph validation/tamper tests.
- Real Soma graph fixture: type aliases, module aliases and generic value exports
  compile/run in native and bytecode modes, retaining object identity. It also
  checks unchanged file mtimes, duplicate initialization rejection and failed
  proof rollback with temporary directory/lock cleanup.
- Existing native value-reexport fixture: closed sharing, generic functions,
  promise/context/cancel behavior, exception identity, natural Weak lifetimes and
  exact native/bytecode allocation comparisons pass.
- `python3 soma/test-native-project-build.py`: fresh native Guest is byte-identical
  to the prior shipped unit and its complete product-origin audit passes.
- Production Guest regeneration and strict Source ownership audit: 379 receipts,
  2,394 Source hashes, 1,164 production ML/Mli files, 2,895 unique authenticated
  products; no unowned production lines or tracked adapters.
- Frozen Guest memory and layout tests pass in native and bytecode modes,
  including 67,066 memory-policy comparisons per mode, Weak traces, fault
  ordering, object identities and Lwt scopes.

Python assembly still remains in other publishers, including Search, Workspace,
Cmd, Tty, Regex, Textutil, Vfs, Block, Mem and Stubs, and in root/boot renderers.
This change establishes the native build facility and migrates Guest first;
it does not claim those other assembly recipes have moved already. The initial
native graph runner is serial and delegates native incremental compilation and
linking to Dune, rather than replacing Ninja's scheduling capabilities.

<a id="validation-2026-11-27-native-unit-ordering"></a>

## 2026-11-27 — Native ordering of Kykeon OCaml artifacts

The marker cleanup was merged separately as `bd3f743`: 106 region-comment lines
removed, every other byte retained. This follow-up removes the remaining Python
authority over production assembly order.

Soma now provides `soma project assemble` for complete checked product inventories.
The supporting Soma implementation is `3e78d71880` on the default branch.
It validates typed schemas, all source/product hashes, the config fingerprint,
paths, owners, duplicate/aliased pieces, output conflicts and overwriting inputs.
The recipe permits whole artifacts and ASCII whitespace, never OCaml snippets.
Its ordered receipts bind input, config and output hashes and preserve the
original compiler/dependency edges for independent recursive provenance auditing.
The assembler is a linker-like publication step; existing proof checking remains
mandatory. Its receipts do not introduce logical assumptions or prove the compiler.

Migrated ordering:

- Kernel/Shell: 65 whole products in `soma-units.toml`; native publication instead
  of 31 Python region renderers. Legacy commands are routing shims; unused
  marker tables and Python fragment builders were removed. Literal-catalog
  validation remains read-only and independent.
- Workspace, Regex, Search, Cmd, Tty and Vfs: native extraction/assembly recipes,
  alongside Guest's existing recipe. Soma's `bindings` selector authenticates a
  complete value/projection artifact without reconstructing its declarations.
- Block, Glob, Mem, Stubs, Findx, Sed and Textutil: declarative `.compose.toml`
  recipes, replacing Python `+`/`+=` chains. Python copies whole inputs and
  validates Soma's ordered receipts; it never creates the output source bytes.

The Makefile publishes each root unit after all of that phase's producers have
finished. This avoids mixing fresh/stale shared-source receipts during a build.
Config-only edits are dependencies of the affected products and final build.

Frozen observation harnesses previously selected current code with marker
comments. Their file readers now authenticate Soma's `.soma-parts.toml` maps.
A test-only label map exposes the old boundaries in memory, with byte-identical
views of the pre-cleanup units; production files remain marker-free. Frozen
oracle data, observation bodies, assertions, caps and compiler fixtures were not
changed. Dune explicitly depends on the native maps and projection helper.

Validation:

- All 13 newly migrated publishers freshly checked/extracted: **325 product
  hashes and complete product inventories unchanged**, with identical proof
  contracts/witnesses and assumptions.
- Marker-free Kernel/Shell full-unit checks unchanged after native publication.
- Strict production audit: 379 receipts, 2,407 Source hashes, 1,164 production
  ML/Mli files, 2,895 unique authenticated products; zero unowned production
  lines and zero tracked adapters.
- Typed native assembly negative tests: source/product hash changes, wrong
  owners, path traversal/symlinks, unknown schema/partial slices, duplicate
  products, output conflicts, and failed-publication safety.
- A reversed Python input dictionary still produces the recipe's correct order
  and provenance edges. Lost capabilities, changed inputs, corrupt native
  receipts and rehashed unrecorded output bytes are rejected.
- Existing origin/catalog corruption checks, full-unit mutation checks, mixed
  binding ordinal checks, Guest native graph checks and Make dry-run checks.
- Frozen Kernel public-binding, Shell header and Shell entry tests pass in native
  and bytecode modes, including complete public signatures/types, optional labels,
  nominal layouts, exception/function identities, promises/context/cancellation,
  Weak lifetimes and exact allocation comparisons.

Python still formats build metadata, verifies policies and independently
reconstructs expected bytes for read-only audits. Those operations do not own
assembly order or publish OCaml. No new handwritten production OCaml, adapters,
axioms, runtime caps or changes to frozen runtime tests were introduced.
