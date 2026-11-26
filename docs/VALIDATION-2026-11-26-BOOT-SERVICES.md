# Source-owned boot services publication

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
