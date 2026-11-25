# Shell channel and parameter-state assembly in Soma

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

## Validation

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
