# Checked Source static assemblies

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
