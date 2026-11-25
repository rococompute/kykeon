# Shell command runtime initialization in Soma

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

## Validation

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
