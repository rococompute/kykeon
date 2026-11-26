# TTY facade published entirely by Soma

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
