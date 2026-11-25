# Kernel layouts and public helpers owned by Soma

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
