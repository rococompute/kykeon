# Public storage type equations owned by Soma

The largest remaining type group after `459009b` was Shell's eight-line VFS
`data` / `kind` / `node` reexport, followed by Kernel's five-line `fimg` record
reexport. Two Source roots now own these 13 declarations, reducing authenticated
handwritten nonblank production OCaml from 127 to 114 lines (Shell 68 / Kernel
46), with zero handwritten production adapters. Other declarations and
comments still count.

The existing `Native Record Alias` command accepts checked logical records;
these are native recursive algebraic schemas, so that command cannot represent
them. The prerequisite Soma commit `23fa9b917c` adds
`OCaml Native Reexport Algebraic storage := owned.member As "Target.Module"`.
It reads the already checked complete schema and emits the existing target's
actual type equations, constructor arities/order, recursive links, inline
records, field types/names and mutability. Schema exceptions and provider/helper
values are omitted, preserving the original selected public surface.

A type-only empty-signature witness additionally requires the target types to
be nominally identical to the owned schema types. Structural similarity is
insufficient: a same-shaped unrelated target is rejected by native compilation.
The witness is emitted in both implementations and interfaces and adds no
public values or helpers. Canonical logical markers retain their checked owner
dependency without new axioms, converters or native logical evaluators. The
existing algebraic renderer's default output remains byte-for-byte unchanged.

The Kykeon renderer embeds the compiler's exact authenticated `.exports`
fragments, dropping the unused logical marker program and standalone binding
namespace. Shell retains every original VFS constructor and mutable field;
Kernel retains the existing image record identity and fields. The complete
frozen declarations are byte-exact from `459009b`; replacing only the two
regions restores both preceding files entirely byte-for-byte. The histogram
diff is 21 inserted / nine removed Shell lines (including one blank separator)
and nine inserted / five removed Kernel lines.

The permanent fixture extracts the actual Shell/Kernel exports and compares
them with those original declarations in native and bytecode builds. It checks
existing and owned nominal equations, every VFS constructor, replacement of
mutable inline payloads, mutable node/image scalar fields, borrowed buffers,
recursive tables/child nodes, image spans/segment lists, and natural Weak buffer
retention/release. Before/after allocation over 10,000 calls is exactly:

| Operation | Native | Bytecode |
| --- | ---: | ---: |
| Node construction | 480,096 | 480,144 |
| Fixture initialization | 560,096 | 2,320,144 |

The equality of initialization allocation verifies that the type witnesses
add no initialization allocation. Production typechecking passes for the same
1,118 actual implementation/interface files, including Guest and interface-only
Mirage dependencies. Shell and Kernel regeneration independently render their
own type exports, so a Shell-only generation does not require an image receipt.
No guest was booted or application restarted.

The audit reports 347 receipts, 2,127 source hashes, 5,082 products (2,392 unique
compiler products) and 2,998 local contracts: all 2,996 preceding contracts plus
two canonical storage-marker proofs. Evidence:
`build/shell-storage-types-extract.log`,
`build/kernel-image-type-extract.log`, `build/storage-types-focused.log`,
`build/storage-types-production.log` and `build/storage-types-full-host.log`.

Full release `@lx/test/all @lx/test/runtest` passes with every earlier assertion,
frozen implementation and resource limit retained. The Soma prerequisite was
built/tested and pushed to its default branch before this dependent Kykeon
publication. Both complete receipts and all products reproduce byte-for-byte
with that published canonical compiler. Each renderer part was also verified
with only its own receipt present, proving independent regeneration. Evidence:
`build/storage-types-candidate-receipts.json` and the
`build/*_type*_root-canonical-extract.log` logs.
