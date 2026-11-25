# Public Shell arithmetic boundaries in Soma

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

## Supporting Soma capabilities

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

## Whole-group validation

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
