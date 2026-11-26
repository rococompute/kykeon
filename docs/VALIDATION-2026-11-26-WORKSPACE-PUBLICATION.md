# Workspace facade published entirely by Soma

Soma compiler support is published on default `gradual` at `d4d5ab785d`.

`render_workspace_root` is deleted. The new publication-only Source namespace
`workspace_public_facade`, with `workspace_publication.definition`, owns the
complete public record equations and all sixteen public value declarations.
Python authenticates and concatenates the whole compiler-owned type and value
artifacts; it neither parses generated OCaml nor prints the facade declarations.
Make's ordinary dependencies and both explicit regeneration paths include the
new producer. Canonical generated modules are included in the native module
inventory and host copy rules.

Soma now supports checked initialized publications. `Static Initialize` applies
a borrowed provider to typed values; `Published Value` borrows an earlier checked
publication. A namespace with these operations has one canonical generated
module. Both raw exports and Source/native getters reuse it. In Workspace,
`control_operations` is initialized once and the original `create_for`,
`call_for`, `fetch_for` and `checkpoint_for` receive that exact shared function.
These remain direct native applications with their original labels and full
public types, rather than functions recovered from a replacement effect export.

This is publication work, with no new policy, adapter or trusted assumption.
The old workspace root's Source hashes, required proof contracts/witnesses,
assumptions and every runtime product are identical to the baseline. Its obsolete
Python-generated `workspace.ml` product is removed from that receipt; the new
producer authenticates the replacement facade. Native types preserve the exact
protocol entry and immutable workspace record owners. No conversion or copy is
introduced by their public equations.

Validation:

- Soma release `@install` build and initialized-publication fixture pass in
  native and bytecode. Effectful providers confirm the exact initialization
  order and a single owner across raw exports, native/Source getters and another
  namespace. Tests retain exact owners/cells/functions/payloads, labelled partial
  calls, generic aliases and covariant factories, context, promises, exception
  identity, cancellation, call allocation and natural Weak release. Invalid
  references, generic/type/arity mismatches and dynamic/literal blueprints fail.
  Source/product hashes, fingerprint sensitivity and obsolete product cleanup
  are checked. Existing borrowed-binding and callable-export suites pass.
- Cold extraction of the public Kernel return client reproduces its complete
  earlier receipt byte for byte.
- The actual production before/after facade and new canonical module compile
  against Solo5 Lx interfaces. Complete public module types match in both
  directions, including record labels/constructors and labelled creation.
- Independent OCaml AST comparison expands the single compiler-owned include,
  ignores explicit type annotations, resolves only original pure provider aliases
  and equates the two proven-identical record owner paths. The complete facade
  AST then matches the former renderer's output, with original declaration and
  initialization order.
- Existing frozen `workspace_root_test` passes in native and bytecode, covering
  protocol aliases, live network fields, labelled saturation, faults and Weak
  scopes.
- New `workspace_publication_test` compares the former direct provider
  composition with the published facade and checks original host/token objects.
  Over 1,000 calls, exact before/after allocations match in each backend:

| Actual public operation | Native bytes | Bytecode bytes |
|---|---:|---:|
| create | 4,520,096 | 4,784,144 |
| call without stack | 12,160,096 | 14,128,144 |
| fetch without stack | 12,984,096 | 14,904,144 |
| checkpoint with absent root | 12,720,096 | 14,120,144 |

- Final full provenance audit: 369 receipts, 2,257 Source hashes, 5,549 product
  hashes and 3,041 local contracts; 1,140 production ML/Mli files and 2,672 unique
  authenticated products. Compiler-owned assembly count remains 56: this facade
  uses typed publications rather than a new policy assembly.

The audit still explicitly reports `soma_only_generation_complete: false`.
Twelve Python root renderers remain, including TTY, Guest, Regex, the boot
coordinator and the remaining Pinbox composition. Inline publication/syscall
representation assembly also remains. The proof backlog in
`VERIFICATION-PROGRESS.md` is unchanged by this facade conversion.

Logs are in ignored `build/workspace-publication-*` and sibling
`.coordination/initialized-publication-*`. No guest image was rebuilt, installed
or restarted, and no marketplace was changed.
