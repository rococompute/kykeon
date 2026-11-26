# Guest facade published entirely by Soma

Soma compiler support is on default `gradual` at `39a5b73b2e`.

`render_guest_root` is deleted. `guest_public_facade.soma` and the typed
`guest_publication.definition` own the complete facade: the context type,
layout/ABI includes, Policy module alias and all 42 public value declarations.
The build driver authenticates and concatenates complete compiler artifacts;
it no longer prints the facade or loops over a Python list to emit storage and
register aliases. The existing C implementations are unchanged.

Soma's direct `External Field Value` declaration borrows record members such as
`commands.address_provider` at their full actual types. Typed initialized
publications then apply the existing memory policy functions directly to those
same providers. The two-argument `with_space` eta function remains explicit;
it is not replaced by a partial application with different closure behavior.
The generic result of `with_space` and both independent type parameters of the
`done_*` continuations remain public and universally typed.

A field publication has one canonical module even if it has no other
initializer. This preserves one snapshot for raw exports and native bindings.
Direct getter calls still observe the field at call time. Invalid paths,
expressions and actual field types fail, with no new axiom, metadata tag,
native evaluator or production adapter.

Validation:

- Soma release `@install` build and new field-value fixture pass in native and
  bytecode. It checks scalar, string, owner, cell and polymorphic function fields,
  complete bidirectional interfaces, payload/function/provider identities,
  generic bytes/functions, promises, exact call allocation and Weak release.
  A record mutation between binding-module and raw-export initialization must
  not create a second snapshot; a later explicit getter must read the new field.
  Invalid field grammar and incorrect actual native types fail, and field-path
  changes affect semantic and ABI fingerprints. Initialized-publication tests
  continue to pass separately.
- A cold public Kernel-return client reproduces its earlier complete receipt.
- The facade and canonical publication compile against real Solo5 Lx interfaces.
  Complete before/after public module types match in both directions, including
  all raw C primitive exports, nominal layout/exception identity, generic scope
  functions and generic work continuations.
- An independent AST comparison expands the one compiler-owned include, removes
  explicit type annotations, alpha-renames the two eta parameters and resolves
  only original pure provider aliases and the transparent int-word alias. The
  complete facade then matches the former renderer's output in declaration and
  initialization order.
- All 27 real Guest external declarations, both byte/native symbol slots and
  `noalloc` attributes still match the unchanged frozen ABI reference. The
  frozen original storage adapters are unchanged. The validator follows the
  exact canonical publication include instead of requiring provider references
  to appear directly in the small facade file.
- Existing `guest_memory_test` native/bytecode each passes 67,066 comparisons,
  covering translation, pieces, scalar/buffer/C-string/vector behavior, bounded
  fault prefixes, aliasing, live rereads, reentry, Weak traces and Lwt scope.
  Existing guest-layout scope tests pass in both backends.
- A new isolated host fixture compiles the actual production facade and memory
  policy with a test-only ABI double, alongside the exact previous facade.
  It checks complete interfaces, ABI/provider/function aliases, original key
  and exception, generic continuations/scopes, nested faults, resumed context
  and natural Weak pager lifetimes. It does not execute or verify the C bodies.
  Exact before/after allocation over 1,000 calls matches in both backends:

| Facade operation | Native bytes | Bytecode bytes |
|---|---:|---:|
| with_space | 336,096 | 296,144 |
| current_space | 200,096 | 160,144 |
| peek | 1,088,096 | 912,144 |
| poke_sub | 2,152,096 | 1,784,144 |
| memset | 2,128,096 | 1,768,144 |
| memmove | 400,096 | 320,144 |
| get64 / set64 | 200,096 each | 184,144 each |
| poke | 2,424,096 | 1,992,144 |
| cstring | 2,064,096 | 1,688,144 |

The ordinary host support library keeps using its existing fake Guest module;
C-dependent facade publications are tested in the isolated fixture rather than
linked into that unrelated library. The fixture's actual Source/runtime files
and generated schemas are explicit Dune dependencies. Make's regeneration path
and public facade target now invoke the new producer.

The old Guest public runtime's sources, required proof contracts/witnesses,
assumptions and every runtime product are byte-identical to its baseline. Only
its obsolete Python facade product is removed from the receipt. Final audit:
370 receipts, 2,262 Source hashes, 5,574 product hashes, 3,041 local contracts;
1,145 production ML/Mli files, 2,689 unique authenticated products and 56
compiler-owned assemblies. It still reports
`soma_only_generation_complete: false`: eleven root renderers and additional
inline Python publication/representation emitters remain.

Logs are in ignored `build/guest-publication-*` and sibling
`.coordination/external-field-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.
