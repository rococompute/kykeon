# Pinbox facade emitted entirely by Soma

`render_pinbox_root` is deleted. The existing checked static assembly now owns
its complete postlude through typed Source declarations: CP/WP and scalar aliases,
full generic failf, public JSON/inbox/archive types, original JSON tuple members,
all initialized records/functions, archive tuple members and the final run entry.
Python authenticates and copies the complete assembly. It no longer prints any
Pinbox facade OCaml.

`pinbox_publication.definition` describes ordinary native calls at their original
initialization sites. Nested `Checked.split_lines ()` calls remain independent
sites within command, seen, remember and wait initialization. No prepared helper
binding hoists or shares them. Tuple projections borrow the original functions;
field projections borrow the original reply decoder and command trim function.
The generic describe function retains its explicit two-argument eta boundary.
The fresh Failed slot still precedes Checked, and failf/ok_or_fail remain direct
fully generic aliases rather than expansive wrappers.

Soma adds checked nested initializer expressions and ordinary static postludes.
Calls check full domains, arities, residual function shapes, labels and results;
closed inputs include existing native values, shared data and earlier publications.
The backend emits direct native expressions with no interpreter, record copy or
callback wrapper. Postlude scope markers must be checked main dependencies;
their complete ordered descriptors participate in the assembly contract/layout.
Publication-only bindings belong after Checked and are omitted from its internal
binding implementation, avoiding self-reference and a canonical-module cycle.
Canonical products are omitted only after authenticating their whole-byte capture
in the assembly. The primitive unit argument is a shared Soma-generated immediate
unit, with no call allocation or policy added.

Supporting Soma commit: `4342887550` (default branch `gradual`).

Validation:

- Soma release `@install` and the new initializer/postlude fixture pass in native
  and bytecode. It checks complete interfaces, fresh exception ownership, generic
  bytes/functions, nested right-to-left initialization and single call sites,
  partial optional callables, original promises/context/faults/cancellation,
  exact allocation and natural Weak ownership. Only the selected returned
  function retains its original owner; unrelated tuple members release naturally.
  Invalid domains/results/arities/runtime expressions, owners/kinds and duplicate
  scopes fail. Source/product authentication, assumptions, semantic/ABI sensitivity
  and stale assembly/canonical-product cleanup pass.
- Existing fresh-exception, initialized-publication and lexical-environment
  fixtures pass. A cold Kernel-return extraction reproduces its complete prior
  receipt.
- Actual production Pinbox compiles against the existing Solo5 Lx interfaces.
  Its public facade signature matches the previous facade in both directions,
  including all generic values, public constructors, record fields, labels and
  modules. As in the prior validation, the implementation module Checked is
  excluded from this interface comparison because it contains generative internal
  types; it is compiled and exercised separately.
- The independent outer AST comparison retains every public declaration and
  initialization expression and the sealed Checked boundary. It removes explicit
  annotations, resolves only original pure aliases and field qualifications,
  alpha-renames describe's two parameters, and resolves the checked immediate
  unit alias. Checked internals are excluded from that AST comparison; every
  original runtime Source definition and native provider schema is unchanged.
  Required proof contracts/witnesses and trusted assumptions are also identical.
- Existing `pinbox_root_test` passes in both backends, retaining all frozen
  assertions: the production Pinbox.Failed slot and payload, raw function aliases,
  polymorphic formatting and result aliases, reply-decoder/splitter/empty-object
  sharing, live timer/network phases, response/rejection/cancellation behavior,
  operation order and exact frozen Weak lifetime observations.
- A new Dune host fixture retains the entire previous facade as an independent
  oracle. Before/after public signatures match, generic success and describe
  results retain original objects, original native aliases and mutable timer
  cells are shared with their proper owners, and decoder/splitter identity
  patterns match. Sixteen allocation comparisons over 1,000 calls are exact:

| Operation | Native bytes, each implementation | Bytecode bytes, each implementation |
|---|---:|---:|
| failure constructor | 24,096 | 24,144 |
| formatted failure | 9,504,096 | 9,536,144 |
| parse_json | 4,400,096 | 4,728,144 |
| quote | 9,880,096 | 36,048,144 |
| json object | 5,904,096 | 20,104,144 |
| json text | 96 | 144 |
| find_sub | 456,096 | 392,144 |
| reply decode | 1,320,096 | 1,216,144 |
| command classify | 1,456,096 | 1,384,144 |
| describe | 2,064,096 | 2,032,144 |
| untar | 336,096 | 320,144 |
| files_of | 368,096 | 376,144 |
| hunks | 24,880,096 | 40,264,144 |
| diff | 2,384,096 | 2,312,144 |
| need_id | 27,768,096 | 31,080,144 |
| resolve literal | 3,352,096 | 8,080,144 |

The provenance audit passes: 372 receipts, 2,293 Source hashes, 5,651 product
hashes, 3,041 local contracts; 1,161 production ML/Mli files and 2,742 unique
products, with 57 compiler-owned assemblies. The newly tracked unit ML is itself
an authenticated Soma compiler product. Receipt coverage does not prove exclusive
Soma generation: `soma_only_generation_complete` remains **false**. Seven root
renderers and additional inline Python publication/representation emitters remain;
Elf is now the largest renderer at 40 lines.

Logs are in ignored `build/pinbox-publication-*` and sibling
`.coordination/initializer-postludes-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.
