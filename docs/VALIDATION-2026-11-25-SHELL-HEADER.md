# Public Shell header owned by Soma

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
