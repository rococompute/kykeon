# Source-owned Sed public types — 2026-11-26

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

## Validation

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

## Remaining work

The audit still reports `soma_only_generation_complete: false`. Sed's renderer
shrinks from 63 to 34 lines, but its exception/module scope, provider aliases,
tuple publication and public row-widening wrapper still need checked Source
composition. Boot (57 lines) is now the largest renderer, followed by Pinbox
(48), TTY/Guest/Workspace (46), Regex (45), ELF (40), Textutil (39), Cmd (38)
and Sed (34). Thirteen root/boot renderers, two syscall-sharing helpers, the
boot console literal emitter and additional inline declaration/literal paths
remain. Counts do not establish a percentage of exclusive Soma ownership or
end-to-end verification.
