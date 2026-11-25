# November 24 migration integration validation

The Mini published Kykeon `soma-rewrite` at `5b97e5a0`, plus the integration
checkpoint `5673419a`. The integration adds checked socket addresses, borrowed
script parsing, Kernel stderr diagnostics and mutually recursive public Shell
entries. Its generated archive was audited before integration on macOS.

Soma `gradual` at `972ec7f24b` supplies typed mutually recursive callback
boundaries. The initial candidate appended constructors to `Native.program`,
which changed existing representation fingerprints and proof hashes. The
published version uses a separate `Native.callback_group` boundary, preserving
existing native programs and their compiler-generated shared runtime. Shell
uses this boundary; executable callback groups cannot be inspected in extracted
code and introduce no logical evaluator.

Checks run on macOS with OCaml 5.5.2 (`kykeon` switch), release profile:

- Soma release build, native/bytecode typed callback group regression, negative
  type/inspection cases, and the existing native effects suite passed.
- Fresh extraction preserved byte-exact saved receipts for `shell_interpreter`,
  `shell_lines`, `shell_command_tools`, `kernel_runtime_slots`,
  `kernel_program_provider`, `kernel_file_providers` and `kernel_exec_elf`.
  The changed `shell_mutual_entry` was freshly checked and extracted.
- Actual Shell interpreter, command envelope, compatibility arguments and shell
  suites passed in both native and bytecode; the shell suite passed 268/268 in
  each mode. These compare independent frozen/original behavior, including
  ordered faults, aliases, lifetime, context and cancellation observations.
- Standalone production Lx implementations and interfaces typechecked against
  real Guest declarations. Only Mirage device interfaces were supplied for the
  host-only check; production code was not replaced with fake Guest operations.
- Independent receipt audit: 306 receipts, 1,503 source hashes, 4,150 products,
  2,993 local contracts. 798 handwritten nonblank production lines remain in
  Kernel and Shell, excluding generated inline catalogs; no adapter files remain.

No new guest image was booted as part of this integration. Remaining Mini draft
branches are checkpoints rather than validated production changes.
