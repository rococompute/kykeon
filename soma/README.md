# Soma machine boundary

This is the native boundary for migrating Kykeon's guest personality to Soma.
`machine.definition` exposes contexts, registers, page tables, guest memory,
console bytes, and instruction-cache synchronization. `stage.sh OUTPUT_DIR`
combines the current `unikernel/lx/lx_stubs.c` with `machine_adapter.c` so the
existing vector/context assembly is reused, not forked. The OCaml Kernel,
Guest address-translation policy, ELF loader, VFS, and shell are not imported.

`main.soma` is an executable boundary test, not a replacement Linux personality.
It validates and loads one ELF64/AArch64 PT_LOAD fixture from a block device,
handles write/exit traps, and resumes two guest contexts after async waits.
One guest uses the identity map; one remaps the same virtual data page to
another physical page. It checks scalar and SIMD register preservation,
context snapshot/restore, guest fault return, identity/COW page mappings,
task-local process state, native memory/buffer bounds,
invalid register indices, and stale/double-freed handles. A corrupt ELF is
rejected before execution. `guest_fixture.py` generates the ELF locally.

Run on an HVF-capable Apple Silicon Mac, with the current mirage-mac toolchain:

```sh
SOMA=/absolute/path/to/soma/_build/install/default/bin/soma \
SOMA_MIRAGE_SWITCH=kykeon soma/check.sh
```

The image declares 4 GiB addressable memory, the `guest` USER_MEMORY region at
2 MiB, and text at 3 GiB. The tender allocates guest RAM sparsely. The Soma
compiler must support `[image].user_memory` and native Mirage `text_start`.
Use `SOMA_MIRAGE_DIR` to reuse a Mirage dependency cache. `KEEP=1` keeps test
outputs/logs. No coding agents, model requests, or host shell service run.

All machine calls belong inside `Sandbox.call`, including reads: registers
and memory change. Memory functions accept physical addresses within the
acquired guest region and return failure for invalid ranges. Page-table
operations are trusted kernel primitives, not a sandbox against a hostile
Soma program. Address translation, syscall errors, scheduling, Linux signal
policy, ELF policy and resource ownership remain Soma responsibilities.
`context_save`/`context_restore` use the native 832-byte AArch64 context layout
asserted in lx_stubs.c, including SIMD state; this is an architecture ABI,
not a portable serialized format. Handles are explicitly released and stale
IDs are rejected. Keep contexts/address spaces alive while tasks use them.

The remaining migration is a port of Kykeon's Linux personality to Soma,
with behavioral tests against the existing seven profiles. This test proves
the machine/extraction boundary, not full agent/profile parity or a security
boundary stronger than the existing EL1 guest runtime.
