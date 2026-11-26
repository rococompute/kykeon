# Source-owned Findx and Textutil type declarations — 2026-11-26

Findx's mutable `entry`, generic recursive `expression` and concrete `expr`
alias, plus Textutil's `key`, `dfile` and `edit` declarations, now come from
checked Soma type publishers. Supporting Soma commit: `5a72c484c7` on `gradual`.
Python no longer parses their producer interfaces/record implementations,
extracts fields or constructors, renames recursive expression references, or
constructs those OCaml type declarations.

The new owned-record reexport rule derives its canonical owner, all fields and
every mutability flag from the existing checked native record descriptor. It
supports the mutable Find entry and the immutable Textutil key/file schemas.
Ordinary Source variant reexports supply the recursive expression and edit
constructors. Closed aliases use a local printer context for previously
published checked Source/native record types and their arities. No global
extraction remapping, getter, conversion, copy or runtime provider is added.

Separate type-only units preserve both runtime proof contexts. The generator
authenticates each complete Source/artifact manifest, verifies the selected
public declarations and copies the artifact unchanged. Raw publisher runtime
ML/Mli/binding modules are not published. The common artifact authenticator is
also used by Pinbox; Pinbox's full publisher receipt remains unchanged. Bulk
and direct Makefile rules generate each type publisher before its facade.

## Validation

- Soma builds with `@install`. The extended Source-type fixture passes native
  and bytecode recursive/generic cases, record labels, original object/function
  identity, closed aliases and exact no-conversion allocation checks.
- New fixture cases cover mutable owned records, callable fields and a closed
  recursive-variant alias over a function from that owned record. Invalid
  owners, arbitrary external types, malformed/duplicate public names and wrong
  native field mutability are rejected. Changing only the underlying mutable
  flag changes the checked semantic identity. Existing provenance and safe
  producer-cleanup checks are retained. The lexical scope fixture also passes
  in both modes, including its existing allocation/lifetime assertions.
- All previously required runtime proof contracts/witnesses and assumptions are
  unchanged. Findx's publisher uses only the existing primitive integer type;
  Textutil's publisher uses the existing integer and primitive float type
  assumptions already required by its key/file producers. No axiom declaration,
  arithmetic law or runtime trusted set was added or weakened.
- Each final facade includes its complete authenticated type artifact verbatim.
  Its complete executable suffix is byte-identical to the prior facade. A real
  OCaml parser also confirms identical complete executable syntax trees,
  including exception declarations, after excluding top-level type declarations.
- Both complete public module signatures are assignable to their pre-change
  versions in both directions. These witnesses compile against the actual host
  fixture modules and matching vendored dependency interfaces, preserving all
  generic APIs, field mutability, constructors, labels and nominal type owners.
- All other original runtime product hashes are unchanged. Pinbox's publisher
  and the unannotated cold client `kernel_public_ret_root` reproduce their
  complete pre-change receipts under the final compiler.
- Native and bytecode each pass the original Find command/public alias and
  exception-slot checks (213,385 total), Find expression/mutation/async/parser
  allocation checks (138,524 total), Textutil frontend scope/fault/context and
  large-input resource checks (31,334 comparisons), diff command checks
  (70,141), and sort command checks (4,863, including keyed-line allocation).
  No frozen reference, assertion or resource limit was changed.
- Full production provenance audit passes: 367 receipts, 2,234 Source hashes,
  5,485 products, 3,031 required contracts, 1,134 production ML/Mli files and
  2,637 unique authenticated products. Compiler-owned assembly count remains
  54; the two type-only publishers are a separate artifact category.

Logs are in ignored `build/findx-types-*` and sibling
`.coordination/owned-reexports-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.

## Remaining work

The audit still reports `soma_only_generation_complete: false`. Findx still has
Python-authored exception/module scope, tuple projection, partial applications
and direct public function aliases. Textutil still has module/value aliases and
its frontend tuple publication. Their renderers shrink from 66 lines each to
33 and 39 respectively. Pinbox's common authentication was factored out; its
48 remaining renderer lines still emit composition code.

Sed (63 lines) is now the largest renderer, followed by boot (57), Pinbox (48),
Guest/Workspace/TTY (46), Regex (45), ELF (40) and Textutil (39). Thirteen
root/boot renderers, two syscall-sharing helpers, the boot console literal
emitter and additional inline declaration/literal paths remain. These counts
are not a percentage of exclusive Soma ownership or end-to-end verification.
