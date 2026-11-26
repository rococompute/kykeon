# Textutil facade emitted entirely by Soma

`render_textutil_root` is deleted. `textutil_publication.definition` declares
all 13 original module aliases and all 17 direct public value aliases. The
existing public-types producer emits these complete checked scopes alongside
its unchanged key, dfile and edit declarations. The runtime Source selects
`public_frontend` with its original full nested export pattern through
`OCaml Native Assembly`. Python authenticates and concatenates whole compiler
artifacts in their original order; it prints no Textutil OCaml.

Publication stays separate from runtime composition. Importing the new schemas
therefore adds no unused binding fields, initialization or ownership to the
local Checked module. Myers remains a fully generic direct alias, fields and
key_text keep their original optional labels, and the original record/variant
owners remain nominally equal. The public calendar tables, RNG cell, input
function and formatter objects are borrowed from their existing owners.

This uses the existing Soma compiler on `gradual` at `4d42e81bd5`; no compiler
change or new production adapter was needed. The complete original runtime
Source is unchanged apart from the appended assembly declaration. All original
required proof contracts/witnesses and trusted assumptions are unchanged. The
public record declarations are byte-identical to their previous compiler output;
the publication producer retains its existing integer/float type assumptions.

Validation:

- The entire before/after facade OCaml AST matches, including the sealed Checked
  signature, native binding module and runtime program. The comparison removes
  explicit value annotations and resolves only the original module aliases.
  No implementation block or public declaration is excluded.
- Complete before/after facade signatures compile against the actual Solo5 Lx
  interfaces and match in both directions. Every exported module, record,
  variant, generic function and argument label is included.
- Existing native and bytecode frontend tests each pass 31,334 full-original /
  actual-production-copy route, alias, effect, scope and fault comparisons,
  retaining frozen context, output/rejection identity, timestamp and borrowed
  calendar/RNG/option/formatter checks.
- Existing native and bytecode core tests each pass 317,758 comparisons plus
  the original 200,000 cursor-step allocation checks. Sort-native tests retain
  raw float bits, labels, aliases and exact exception stages. Diff tests each
  pass 2,114,133 comparisons and retain native array/time identities and frozen
  Weak phases. No existing oracle or assertion was changed.
- A new Dune fixture retains the entire previous facade, authenticated against
  its previous receipt, as an independent oracle. Complete APIs match; all 17
  direct aliases are the original function objects; integer and bytes Myers
  inputs preserve polymorphism; calendar/RNG/input objects retain original
  sharing; partial commands retain and release their original context naturally.
  All 28 allocation comparisons are exact in native and bytecode, covering
  direct helpers, optional labels, initialized date/format/range helpers,
  actual cat/wc/head commands and full facade initialization.
- The host support library omits generated interfaces and consequently infers
  broader types through some extraction casts. The fixture gives both oracles
  the existing production types for Myers/blocks/ranges/normal formatting/digest
  using test-only direct aliases, without wrappers or policy. Production API
  equality is independently checked against the real Solo5 interfaces.
- `soma/test-textutil-publication.py` verifies that stale publication Source,
  corrupt value/module artifacts and a byte-authenticated wrong public inventory
  all fail before publication. It runs actual runtime extraction in isolated
  roots and verifies every existing output and the previous facade remain
  unchanged; no unchecked receipt is written.
- The source-ownership audit passes. Receipt coverage still does not establish
  exclusive Soma generation: `soma_only_generation_complete` remains false.

Logs are in ignored `build/textutil-publication-*`. Five facade renderers and
additional inline Python representation/publication emitters remain; Cmd is now
the largest facade renderer at 38 lines. No guest image was rebuilt, installed
or restarted, and no marketplace was changed.

The audit covers 372 receipts, 2300 Source hashes, 5666 product hashes and 3046 local contracts, with 59 compiler-owned assemblies. Facade initialization over 1,000 applications allocates exactly 53,275,960 bytes for each native oracle and 54,420,008 bytes for each bytecode oracle.
