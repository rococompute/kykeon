# Kernel filesystem initialization in Soma

Kernel had 123 handwritten nonblank production OCaml lines, versus Shell's
105. Its largest remaining contiguous executable group assembled syscall I/O,
filesystem effects/configuration and process map operations. The checked
`kernel_filesystem_root.soma` now owns that assembly. This removes nine
handwritten nonblank production lines, leaving Kernel 114 and Shell 105,
219 total and zero handwritten production adapters.

The root borrows the existing providers and native leaves at their exact
consumer types. The local signature definitions erase only the type-level
`Native.entry` marker; they do not evaluate a logical entry or supply another
policy implementation. The renderer authenticates every Source and product
hash and inserts the complete checked compiler output in the original unit.
The public filesystem action wrapper remains independently polymorphic in its
result, outside the tuple initializer. No Soma compiler change was required.

The complete original group is frozen byte-for-byte from `05ef1ba`, excluding
only its following blank separator line. Native
and bytecode tests extract the actual tracked generated region and unchanged
public wrapper, compile them next to the original with typed native observers,
and delegate to the real production providers. They verify:

- Report, I/O, filesystem and map construction order, every fault prefix and
  exact exception identity; each original leaf and returned callback/record
  remains borrowed directly.
- Generic bytes and function action results, continuation faults, live process
  state, configured argument callbacks, descriptors and object identity.
- Live trace/shared-map mutations, exact pending/completed read/write promises,
  cancellation, Lwt context, on-demand stderr rendering and synchronous faults.
- Process-map insertion sharing and partial callbacks observing later updates;
  removal commits the exact split before the borrowed release callback fails.
- Native/bytecode callback sharing and natural Weak collection of the argument
  owner when its dictionary is dropped.
- Exact allocation for 1,000 steady-state calls before/after:

  | Operation | Native | Bytecode |
  | --- | ---: | ---: |
  | I/O dictionary | 488,096 | 472,144 |
  | Filesystem configuration | 320,096 | 320,144 |
  | Process-map length lookup | 32,096 | 40,144 |

Full release `@lx/test/all @lx/test/runtest` passes. All 1,104 real production
Lx implementations/interfaces pass the production typecheck with the actual
Guest declarations and interface-only Mirage dependencies. No guest was
booted or application restarted.

The authenticated audit reports 329 receipts, 1,958 source hashes, 4,739
products and the unchanged 2,995 local contracts. Evidence:
`build/kernel-filesystem-root-extract.log`,
`build/kernel-filesystem-root-focused.log`,
`build/kernel-filesystem-root-production.log` and
`build/kernel-filesystem-root-full-host.log`.
