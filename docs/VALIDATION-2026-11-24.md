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

## Reviewed Kernel draft integrations

The clock/register/ABI, guest system/wait/futex, Program label providers,
network wiring and descriptor setup checkpoints were adapted onto the combined
release without reverting its newer providers. Their assumptions were audited
and their products freshly extracted with Soma `972ec7f24b`.

The original system fixture uses unit owners; an explicit unit annotation now
keeps its actual production bridge monomorphic after provider partial
application. No production types or frozen original bodies changed for that fix.

Production Lx typechecks and native/bytecode ABI, wait/futex, system, signal
calls, Program, network, descriptor and descriptor-native suites passed. The
pulled `5b97e5a0` release also completed the entire `@lx/test/all` and
`@lx/test/runtest` host gate successfully on this Mac.

Current audit: 308 receipts, 1,516 source hashes, 4,190 products, 2,995 local
contracts, 784 handwritten production lines in Kernel/Shell, zero adapters.
The memory-root and further Shell runner/provider drafts remain separate.

## Parsed Shell runner composition

Soma `98db42319e` adds an independent typed direct-function-group boundary.
Its bodies and continuation make ordinary saturated calls without allocating
per-call effect thunks. Existing program and callback-group representations
remain unchanged. Native/bytecode regression checks cover heterogeneous argument
order, partial application, borrowed payload identity, exact observer faults and
two million alternating tail calls (96/144 bytes total); malformed types and
executable-boundary inspection are rejected. Existing callback/effect tests pass.

`Shell_script_runners` now owns the nested list/command closure group. It receives
the existing checked `Shell_script.run_list` and `run_command` entries as typed
capabilities. Those bodies, their properties, and their receipts remain unchanged.
The actual Shell interpreter, command-envelope, compatibility and shell suites
passed in native and bytecode, including the original 64 KiB allocation limit,
Weak observations, saved scopes and cancellation; 268/268 shell cases per mode.
The allocation failure now reports measured bytes before retaining the same
assertion. Standalone production Lx also passed.

Fresh extraction preserved exact receipts for the interpreter, script, simple,
redirection and mutual entry modules, plus Kernel Program, network, descriptor
and guest service providers. Current audit: 309 receipts, 1,519 source hashes,
4,203 products, 2,995 local contracts; 775 handwritten production lines remain.

## Concrete Kernel memory root

The memory-root checkpoint is now integrated with its existing frame/release
operations in Soma. The original memory proof contracts and witnesses are exact;
the sole dependent shared-map receipt was refreshed with identical generated
products and existing contracts. Actual production interfaces typecheck.

A new host test executes the concrete generated `Kernel_memory_root` and its
compiler bindings against explicit Guest and allocator hooks. Its reference is
the unchanged published `694bfbd` root region. Native and bytecode each pass
1,618 allocation/frame/page/release/ensure/fork state, alias and ordered primitive
fault-prefix comparisons, plus consumed-owner Weak checks at primitive calls
and after return. Only test backends were extended; production Guest/C code is
unchanged. Earlier frozen memory and high-memory comparisons remain in use.

The original high-memory/space model fixtures now select public checked entries
from the compiler bindings. Concrete root composition is tested separately rather
than presenting those generic models as the concrete root. The small-helper and
flow extractors follow the checked clock/descriptor providers; their original
assertions and both backends are retained.

The entire `@lx/test/all @lx/test/runtest` release host gate passed on macOS for
this combined checkpoint, including the concrete root and original reference
suites. Independent audit: 310 receipts, 1,526 source hashes, 4,221 products,
2,995 local contracts; 759 handwritten production lines remain in Kernel/Shell,
with zero handwritten adapters. The complete migration is still in progress.

## Scope command assembly after the Mini integration

Soma `e936501e1b` adds a checked direct invoker for labelled/optional native
callables and the type-only `Native.entry_result` projection. Its native and
bytecode regression compares optional defaults, partial calls, borrowed input
and output identities, exact faults/promises, cancellation, Lwt context,
allocation, and consumed-owner Weak phases against independent direct calls.
A deliberately failing export confirms that projecting its result type does
not run its initializer. The enum, callback-pair, function-group and native
effects regressions pass; nine existing Kykeon receipts reproduce byte-for-byte.
The support was merged and pushed to Soma's `gradual` default before use here.

`shell_command_scope.soma` now assembles source, export, set, env, printenv and cd
at their unchanged checked public boundaries. It retains the native flat
four-tuple owner and borrowed command/argument callbacks. The cd resolver calls
the original optional native function through the new direct invoker. The
Scope primitive trace now accepts and forwards Vfs's existing optional depth;
its event observations and every frozen assertion remain unchanged.

Validation at this checkpoint:

- Fresh extraction and independent audit: 311 receipts, 1,530 source hashes,
  4,240 products and 2,995 existing local contracts, with only the existing
  permitted primitive integer assumption for the new assembly.
- Complete host `@lx/test/runtest` release gate passed, including native and
  bytecode frozen public Scope callback/output/preparation/GC phase tests,
  source/cd tests, interpreter comparisons and all 268 shell cases.
- All real production Lx implementations and interfaces type-check using the
  production Guest declarations and interface-only Mirage device boundaries.
- 746 handwritten nonblank production OCaml lines remain in Kernel and Shell;
  there are still zero handwritten production adapters. The migration is not
  complete, and no new guest image was booted for this checkpoint.
