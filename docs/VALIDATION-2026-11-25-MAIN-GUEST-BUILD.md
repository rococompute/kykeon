# Build integration after the Soma rewrite merge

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
