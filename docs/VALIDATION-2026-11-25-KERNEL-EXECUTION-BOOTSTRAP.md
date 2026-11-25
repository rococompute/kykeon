# Kernel execution and startup bindings in Soma

Kernel was the largest remaining handwritten production file at 102 nonblank
lines (Shell 93). Three Source roots now own its execution/bootstrap group:
search and runtime-slot setup, diagnostic dump setup, and the final startup
connection. This removes ten handwritten nonblank production OCaml lines,
leaving Kernel 92 and Shell 93, 185 total and zero handwritten production
adapters. No new handwritten production Kykeon OCaml or compiler capability was added.

The three generated regions stay on their original sides of program and
runtime preparation. Search setup borrows the builtin classifier, constructs
one defaulted lookup callback, borrows the native normalizer, and prepares the
original search dictionary and public finder before its slot setup. The
unsupported code uses the existing machine-word subtraction operation. Dump
setup returns the actual provider's partially applied callback. Startup
prepares the original initializer application, connects both original slot
references, invokes that initializer, and returns its exact labelled callback.
Only type-level entry markers are removed from borrowed provider signatures;
there is no logical native evaluator or manual unsafe cast.

The render authenticates all Source and product hashes and checks the phase
positions around the program/runtime regions. Replacing just those three
regions with the frozen original declarations restores the preceding Kernel
file exactly. Ordinary Git's repeated-line diff can show large artificial
hunks across compiler boilerplate; the histogram diff identifies the actual
1,341 inserted lines and ten removed lines.

The original declarations are frozen byte-for-byte from `e2afc30`, excluding
only following blank separators. Native and bytecode fixtures extract the
actual production regions and stage them beside the original declarations.
Typed observers delegate to the real exec provider, runtime slots, logging,
process-effect factory and initializer implementations. They verify:

- All seven construction stages and every fault prefix/exception identity.
  Both references remain unconnected during preparation and the startup
  boundary; both contain the runtime functions before initializer invocation.
- Original builtin classifier, search dictionary, lookup callback, slot
  references, logger/register functions, process-effects factory and returned
  dump/init callbacks remain borrowed directly.
- Closed lookup callback sharing in both backends; a partial search sees a
  later process cwd, returns the original VFS node, and uses the original
  lookup defaults and caller Lwt context. Builtin classification sees live
  node mutation.
- Fresh slots, the no-op spawn default and unsupported exec defaults for
  minimum integer, negative, zero, ordinary and maximum integer codes;
  connected exec preserves its exact pending promise and cancellation.
- Lazy diagnostic formatting reads the current process pid and register
  values in the original order, only when its deferred logger renders.
- Startup's required labels/quiet partials, exact process/descriptor/context/
  thread/spawn resource order, borrowed argv/env/cwd/path/terminal objects,
  and the original pending init-exit promise.
- Natural Weak collection: a finder keeps its original dictionary and lookup
  callback while releasing unrelated runtime slots; dropping it releases the
  dictionary and callback. The initializer keeps the spawn reference through
  its original effects factory, releases the connected exec reference, and
  releases the spawn owner when dropped.
- Exact steady-state allocation before/after over 1,000 calls:

  | Operation | Native | Bytecode |
  | --- | ---: | ---: |
  | Successful executable search | 8,496,096 | 9,096,144 |
  | Deferred diagnostic dump | 488,096 | 480,144 |

Full release `@lx/test/all @lx/test/runtest` passes, retaining all existing
assertions and resource limits. The real production Lx typecheck also passes
for 1,109 implementation/interface files, with actual Guest declarations and
interface-only Mirage dependencies. No
guest was booted or application restarted.

The authenticated audit reports 338 receipts, 2,072 source hashes, 4,908
products (2,308 unique compiler products) and the unchanged 2,995 local
contracts. Evidence:
`build/execution-bootstrap-extract.log`, `build/dump-bootstrap-extract.log`,
`build/startup-bootstrap-extract.log`, `build/execution-bootstrap-focused.log`,
`build/execution-bootstrap-production.log` and
`build/execution-bootstrap-full-host.log`.
