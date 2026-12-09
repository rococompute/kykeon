# Soma migration

Current production declarations originate in whole Soma compiler artifacts;
the strict Source/whole-product audit passes with no tracked production adapters.
Assembly ordering is now declared in Soma build/unit configuration and executed
by Soma's typed native build tools. Source-owned `Verification` declarations
now list required properties, quantified invariants and permitted assumptions;
the native compiler enforces them before publishing, including for imported
Soma libraries. Extraction exports a native verification receipt per module.
Production extraction, whole-file transport and assembly now run through
[`kykeon.build.toml`](../kykeon.build.toml) and the outer-boot
[`kykeon-image.build.toml`](../kykeon-image.build.toml), with source-only verified
extraction. No Python runs in that Makefile path. All 31 renderer commands have
been deleted. The old driver, independent audits and compatibility inventories
still have test users and remain to be removed.

Guest now uses [`guest.build.toml`](guest.build.toml): Soma's native
`soma project build` checks/extracts its dependency and assembles the complete
`guest.ml` from ordered type, module and value artifacts. The complete production
graph now performs this publication directly. Workspace,
Regex, Search, Cmd, Tty and Vfs now use the same mechanism; Block, Glob, Mem,
Stubs, Findx, Sed and Textutil use native whole-product composition recipes.
Kernel and Shell compose whole native products without region-comment markers;
the production graph includes their ordering and preserves ASCII spacing.
The native recipes produce byte-identical public products. See
[native build validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-27-native-project-build).
The complete ordering migration is recorded in
[native unit ordering validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-27-native-unit-ordering).

Use `make -C unikernel soma-products` to check and publish both native graphs,
and `make -C unikernel audit-soma` to freshly check and compare products and
receipts without replacing publication. Build, VM and proof-gate evidence is
tracked in [the GAPS implementation status](../docs/VERIFICATION-GAPS-PROGRESS.md).
The following milestones describe historical intermediate migration states;
their remaining-work lists and legacy commands are not current build guidance.

The first replacement covers 32 local Kernel/Shell assemblies. Their `.soma`
files now declare `OCaml Native Assembly body As "..."`; Soma checks the
public pattern and emits the complete lexical assembly. Python validates the
Source, checked contract, ABI/layout and fresh artifact hashes, then copies
the `.assembly` bytes unchanged. It no longer constructs those wrappers.
Seven native leaf declarations explicitly request Soma's `External Eta
Function` capability to preserve the original closed-function identities and
exact public-call allocation; ordinary defaulted borrowing remains separate.
An additional 13 modules now use `OCaml Native Static Assembly` for checked
public values, type aliases and packed-module publication. The compiler
retains generic aliases and supplies actual extraction names; Python's shared
static-module wrapper and its logger-unpacking special case are removed.
`pinbox_bid_runtime` and `textutil_core_native` now use `OCaml Native Public
Assembly` to publish `diff`, `parse_list` and `uniq_key`. Soma derives their
signatures and emits the complete implementation/interface pair; Python no
longer appends these functions or their declarations.
Standalone public facades and several appended type or value exports still
use Python OCaml generation and remain migration work.
`audit-source-ownership.py` reports this distinction explicitly. Supporting
compiler behavior is documented in Soma's `doc/native-local-assemblies.md`.

Kykeon's source is being moved from handwritten OCaml to Soma, producing
unikernels with explicit, checked properties. This phase changes OCaml
policy first; the existing C/assembly libraries and machine bindings stay
unchanged. Generated OCaml remains a compiler product, alongside the OCaml
runtime and Mirage dependencies.

`workspace_protocol` and `pinbox_archive` also publish their public `entry`
record equations through checked `OCaml Native Public Types` declarations.
Soma emits their complete ML/Mli artifacts using its extraction AST; Python
no longer reconstructs or appends those declarations. See
[public type validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-public-types).
The remaining Python root/boot renderers still need migration.

Pinbox's public `Failed` slot and the surrounding checked-module/binding scope
are now declared by a Source static assembly. Python copies the authenticated
prefix without constructing or rebinding exceptions. The remaining Pinbox
public composition is still Python-emitted. See
[exception scope validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-pinbox-exception).

Pinbox's public JSON variant/alias and inbox/archive records now come from the
checked `pinbox_public_types` publisher. The generator authenticates/copies its
type artifact; it no longer parses interfaces or reconstructs those declarations.
The runtime's original proof context and complete checked assembly are unchanged.
See [public declaration validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-pinbox-public-types).

## Allocator policy: used by the production image

`allocator.soma` owns alignment, free-range splitting/coalescing, contiguous
run fitting, fixed reservations, and the native zeroing plan. Arithmetic is
the same signed 63-bit machine arithmetic as the original `mem.ml`, including
wrapping. Clean and dirty ranges stay distinct while allocations can span
adjacent ranges of either class. The existing Mem API is supplied by the
Soma-generated public memory unit. Its mutable references and planned writes
use the existing Guest bindings; there is no handwritten Kykeon OCaml adapter.

`allocator.exp` retains the original seven policy properties: zero plans contain only dirty
pieces; reservations inherit that property; every planned zero has a dirty
source in the original free list; requests failing the existing bounds check are rejected;
coalescing preserves memory class; cut results are sorted; and nonpositive
releases leave the state unchanged. These claims do not yet establish every
allocator invariant or full equivalence between the source and machine code.

The source-owned `Verification` declaration names the required properties and
trusted primitive laws. Soma checks these before extraction; admitted proofs,
gradual evidence and unlisted assumptions fail the build. `soma project build
--config kykeon.build.toml --target extract_allocator` runs the native gate and
records input hashes, checked contracts/witnesses and assumptions in
`unikernel/lx/.extract/extract_allocator/verification.toml`. Production Make
uses the native project graph to publish whole compiler products. Unchanged
bytes keep their mtimes so native compilation can remain cached.

Reservations now reject negative sizes, reversed endpoints, wrapped addition,
and overflowing page rounding before cutting the free list. Eight additional
required theorems include accepted-reservation bounds in signed integer order
and regressions for addition/rounding overflow. `mmap` also rejects wrapped
length rounding with EINVAL before issuing any effects.

Two verification passes classify 25 general properties across allocator,
mapping, boot egress, UDP transport, workspace paths, TCP connection control,
syscall selection/dispatch and pending signals. Their receipts include
`invariants` and `invariant_count`, audited separately from other required
properties. This classification is incremental; it does not certify all
modules or all runtime/native behavior. `test-required-invariants.py` verifies
that deleting a required invariant in each module prevents publication. See
[verification progress](../docs/VERIFICATION-PROGRESS.md) for the exact scope,
remaining obligations and validation results.

```sh
make -C unikernel test-soma
make -C unikernel
```

Set `SOMA=/absolute/path/to/soma` to select the compiler, or keep a built
Soma checkout beside Kykeon. `KYKEON_SWITCH` selects the native toolchain.
Use `make` for the image build so proof checking/extraction happens before
Dune. The generated `allocator_policy.ml/.mli` and `uint63.ml` are ignored,
and must not be hand-edited.

The differential oracle in `tests/ocaml_mem_reference.ml` preserves the
allocator from Kykeon `b10edaf` and is never linked into the image. Tests compare
results, free-list contents, contiguous runs, byte totals and native-write
order over 200 ownership-preserving histories, with explicit sparse-memory,
mixed-class and signed-word boundary cases. Separate negative cases confirm
that invalid/admitted/gradual evidence cannot replace existing products.

The next OCaml migrations are the block/VFS/ELF policies, then process and
syscall state, networking and workspace protocols, and the terminal/shell.
Each slice needs stated properties and behavioral parity checks before the
production image changes. Native C/assembly remains a trusted boundary in
this phase; the complete coding-agent image is not yet formally verified.

## Kernel policies: used by the production image

`kernel_policy.soma` begins the largest remaining OCaml portion, `kernel.ml`.
It owns readiness/epoll and wait decisions, timer/signal selection, shared-map
write plans and memory/reservation range removal, with signed native-word
semantics. The native adapter performs object access, guest memory writes and
Lwt wakeups. Eleven local properties and the assumption audit are checked by
`make`/the host test target; only the primitive Int63 type is permitted.
`build/soma-kernel_policy.json` binds sources, proofs and products.

84,146 differential policy cases and `sh test/soma-kernel.sh` cover readiness,
epoll edges, signed boundaries, wait effect order, mapping plans and actual
guest pipes/eventfd/socketpairs/timed waits/mappings. The existing syscall,
shell and seven-agent boot checks also pass. These are local contracts and
behavioral evidence, not a proof of the entire kernel. See the [verification progress](../docs/VERIFICATION-GAPS-PROGRESS.md) for current coverage.

`kernel_syscall.soma` owns complete syscall-number selection: 153 recognized
numbers, alias modes, fixed compatibility returns and guarded memory/signal
cases. A balanced tree returns 97 typed actions to native handlers. Eight
checked properties establish exact declared tree contents, lookup for every
entry, selected unknown cases and guard cases; only the primitive Int63 type
is permitted. These do not verify the remaining handler bodies. 90,785
comparisons check actions, values and argument-read order against the pinned
original table. Image/test gates record `build/soma-kernel_syscall.json`.

`kernel_abi.soma` owns ordered stat/statx/timespec/uname operations. The shared
`kernel_abi_adapter.ml` interprets them for real or instrumented guest memory.
Nine local properties cover initial clearing, timestamp request counts and
read ordering. 52,285 differential traces include machine-word boundaries,
float conversion timing and injected faults; the guest regression checks real
stat/statx bytes and uname. Guest-memory primitives and float conversion are
runtime boundaries. The audited manifest is `build/soma-kernel_abi.json`.

`kernel_signal.soma` owns delivery, return and pending-signal policies as ordered
context/memory/process requests, including alternate stacks, masks, default
handling and 512-byte SIMD copies. The shared native adapter is tested against
the original implementation on 21,128 traces and final states, including faults
at intermediate requests. Eight local properties and an Int63-only assumption
audit are recorded in `build/soma-kernel_signal.json`. These properties do not
prove global signal correctness or guest-memory safety; the remaining signal
syscall/process machinery is still part of the kernel migration.



`kernel_socket.soma` owns socket address conversion and option selection,
packing, pointer handling and error clearing as ordered requests. Six local
properties and 53,004 original-reference comparisons cover nulls, byte
conversions, malformed IPs, signed boundaries and partial faults using the
production primitive adapter. Guest address/option checks use no network
traffic. Native integer parsing, decimal formatting and guest-memory primitives
remain trusted runtime boundaries; transport policy is still being migrated.
The audited manifest is `build/soma-kernel_socket.json`.

`kernel_io.soma` owns object read/write decisions and ordered effects for
files, devices, terminals, pipes/socketpairs, eventfds, timers and socket
receives. Its native primitive interpreter is shared by 199,634 comparisons
against the original, including partial faults, wait/retry state and suspended
file-position updates. Ten local properties and the assumption audit are
recorded in `build/soma-kernel_io.json`. Guest regressions drain a semaphore
eventfd and wait on a one-shot timer. Mutable object storage, VFS primitives,
network scheduling and scheduler execution remain migration work.

`kernel_transport.soma` owns socket-send/UDP-binding decisions, random request
order, queued-write completion updates and UDP receive updates. Seven local
properties and 88,736 original-reference comparisons cover all random-byte
pairs, delayed queues, receive callbacks and fault prefixes. Native network
scheduling and socket storage remain runtime boundaries. Its audited manifest
is `build/soma-kernel_transport.json`. Guest checks make no outbound packets.

`kernel_vector.soma` owns readv/writev traversal and getdents packing/position
updates. The shared interpreter executes explicit loop transitions without a
new iteration budget. Seven local properties and 49,997 original-reference
comparisons cover signed boundaries, partial progress, atomic gathered writes
and directory fault prefixes. Guest checks cover small directory buffers and
readv progress before EAGAIN. The manifest is `build/soma-kernel_vector.json`.
Directory snapshots and underlying VFS primitives remain migration work.

`kernel_mapping.soma` owns mapping syscall decisions and ordered requests:
brk, shared/private/low/high mmap, remap, unmap and discard/advice. Ten local
properties and 388,488 reference comparisons cover fault prefixes and final
process/shared state as well as arithmetic and allocation decisions. Guest
checks cover resized mappings, shared file views/mirroring and demand-paged
high remap/discard. `build/soma-kernel_mapping.json` records the audited gate.
Storage, VFS/allocator primitives and high-frame lifecycle remain boundaries;
these properties do not establish full VM correctness or memory safety.

`kernel_memory.soma` owns demand-paged frame/page/release policies with explicit
unbounded loop transitions. Nine local properties and 68,255 original-reference
comparisons cover recycling, inherited/COW copies, mapping failures, both release
paths and partial faults. A guest fork test checks inherited high-page isolation.
Its shared primitive interpreter retains page-table operations and storage as
runtime boundaries. The manifest is `build/soma-kernel_memory.json`; these local
properties do not establish complete COW correctness or memory safety.

`kernel_image.soma` owns fixed-image placement/sharing, edge-page copying,
ownership/refcounts and process-memory teardown. Seven local properties and
488,960 original-reference comparisons cover allocation errors and partial
faults as well as final state. Guest tests re-exec a retained image and execute
another inode at an overlapping link address. Its audited manifest is
`build/soma-kernel_image.json`. Native image storage and machine primitives
remain boundaries; this is not a complete loader/ownership-safety proof.

`shell_command.soma` owns command-name selection through a balanced tree with
119 names and 87 typed actions. Ten local properties check tree declarations,
every declared lookup and guarded cases. 262,647 original-match comparisons
check selections and PATH-query traces/failures, and all 268 shell cases pass.
The manifest is `build/soma-shell_command.json`. Builtin bodies, filesystem
name normalization and execution remain migration work.

`shell_state.soma` owns the logical shell-state representation and variable,
local-scope, option/shift/control-argument, trap and scope-restoration policies.
It replaces per-field native storage with one shared Soma state value; no new
OCaml adapter module is needed. Fifteen local properties, 552,149 reference
comparisons and all 268 shell cases pass. Native tests combine locals, scoped
flags, pipefail and trap/exit status. The audit manifest is
`build/soma-shell_state.json`. Runtime parsing/formatting/nat bridges and async
I/O remain boundaries; full shell verification is still outstanding.

`kernel_process.soma` owns the process-state representation, defaults and
parent inheritance, identifier increments, PID/group selection, sessions and
umask transitions. Sixteen local properties and 540,649 reference comparisons
cover complete state and handle allocation order, including signed bounds.
The native object stores a shared Soma state value while runtime resources stay
opaque. Guest process/COW/exec regressions and seven agent boots pass. The
manifest is `build/soma-kernel_process.json`. Asynchronous lifecycle and resource
contents remain migration work, outside these local proof claims.

`kernel_space.soma` owns the shared high-memory state, fresh/fork initialization,
state setters and root-allocation selection. Fifteen local properties and
127,128 reference comparisons cover defaults, inheritance, faults, partial
process updates and current production initialization glue. Parent page-table
handles retain identity and remain live after borrowing. Joint extraction with
`kernel_memory.soma` gives production a single shared record type; the separate
audit is recorded in `build/soma-kernel_space.json`. Page-table contents and
machine operations remain runtime boundaries; full COW/lifecycle safety is
not established by these contracts.

`shell_fields.soma` owns runtime word-marker processing and emission, tilde
selection, substitution-output trimming, quoted-at and field splitting, and
ordered pathname traversal. Eighteen local properties include strict input
consumption for every marked-word step; no iteration budget is added.
180,934 original-reference comparisons check output/flags and ordered effects,
including suspended environment changes, partial faults, malformed markers,
hidden paths and repeated directory lookups. Native guest checks cover quoted
empty positional arguments, colon/empty IFS fields, newline trimming and nested/
hidden/directory-only globs. Production and tests share the primitive executor;
nested shell execution, arithmetic invocation and VFS handles remain runtime
boundaries. `build/soma-shell_fields.json` records the audit. These local
properties do not prove complete shell semantics or filesystem correctness.

`kernel_descriptor.soma` owns slot allocation/installation, reference lifetime,
pipe/socketpair counters and final socket close ordering, dup/dup3/fcntl, seek,
close ranges, exec filtering and clone copying. Its primitive executor is shared
by production and host tests. Eighteen local properties and 415,460 original
comparisons cover argument/effect ordering, signed bounds, table/object state,
aliasing, deferred closes and partial faults. Guest regressions verify shared
positions/status, per-descriptor flags, replacement-pipe EOF, range controls
and directory snapshot reset. Search remains unbounded. Native storage,
iteration, queued network execution and guest writes remain runtime boundaries;
full resource-ownership verification is outstanding. The audit is recorded in
`build/soma-kernel_descriptor.json`.

The descriptor module also owns all ioctl decisions and layouts, including
termios/termios2, window-size and process-group data, cloexec/nonblocking flags,
available-byte counts and errors. Another 159,947 original-handler comparisons
cover every low-16-bit request, signed aliases, successive changing resize reads,
terminal state and fault prefixes. Actual guest checks roundtrip terminal and
descriptor controls and verify pipe/file byte counts. Five of the eighteen
local properties cover ioctl guards and ordering; byte copying, terminal
resizing and machine-memory access remain explicit native primitives.

`kernel_lifecycle.soma` owns thread/process exit, futex wake iteration, vfork
release, reparenting and parent SIGCHLD notification. Sixteen local properties
and 246,817 original-reference comparisons cover guards and effect ordering,
translation scope/restoration, signed handler bytes, physical identity,
callback/mask changes and partial faults. Futex/thread iteration adds no limit;
host coverage includes a 250,000-thread cleanup list.
Guest checks exercise child cleanup/status/SIGCHLD and Python event/join/thread
exit, while COW/exec and all seven agent boots still pass. The primitive executor
is shared with host tests. Runtime iteration, translation scopes, resource
primitives and scheduler wakeups remain boundaries; complete lifecycle safety
is not proven. The audit is `build/soma-kernel_lifecycle.json`.

`shell_output.soma` owns printf directives, argument consumption, width/precision,
padding, repetition, diagnostics, echo/printf escapes and option bundles.
Fifteen local properties and 432,047 original-reference comparisons cover output,
conversion-call order, diagnostics and exceptions, including signed/float edges,
dynamic widths, malformed formats, stop escapes and large inputs. Runtime guest
checks cover padding, repetition, floats, escapes and error status/text; all 268
shell cases and seven agent boots pass. The shared native executor only iterates
states and supplies numeric conversion/rendering and string allocation intrinsics;
no new iteration or allocation quota is imposed. Current quirks are retained.
The audit is `build/soma-shell_output.json`; full printf/runtime correctness is
not established by these local contracts.

`kernel_clone.soma` owns clone/fork/vfork sequencing, inherited state and TID/
register setup, COW and fallback stack choices, waiter/spawn/restore ordering
and parent results. Twelve local properties and 115,882 original-reference
comparisons cover flags, aliasing, signed stack edges, mutation hooks, ordered
faults and immediate/delayed/rejected waits. The shared executor preserves
post-wait failed-promise behavior and caller translation scope. Guest fork,
COW, thread/join and subprocess scenarios and all seven agent boots pass.
Resource creation, context/memory access, descriptor iteration and scheduling
remain explicit runtime primitives. `build/soma-kernel_clone.json` records the
audit; complete clone/COW/scheduler correctness is not established.

`kernel_exec.soma` owns executable lookup and replacement: PATH/hashbang
parsing, recursive interpreter dispatch, builtin versus ELF replacement,
thread teardown, mappings/stack/trampoline installation, process metadata,
register initialization and vfork release. It retains loader-only error
handling and the complete asynchronous load/install translation scope.
The synchronous search and asynchronous executor are also written in Soma;
the handwritten execution adapter has been removed. Forty-five checked local
properties, 353,991 differential/contract checks per backend and 183 native
boundary checks per backend cover ordered effects, process/thread state,
live mutations, primitive fault prefixes, recursive dispatch, immediate and
delayed promises, exact exceptions, cancellation and dynamic scope. The
independent original implementation and exact frozen adapter remain test-only.
Weak-reference matrices check consumed action/argument lifetimes in native
and bytecode builds, including 100,001-item thread and mapping work.
`exec_callables.definition` declares the existing labelled `Vfs.normalize`
function type; generated, typed application preserves its direct assignment
and native argument/result identities. The translation-scope provider is
called through its native callback type so its promise and tailcall lifetime
are preserved. Schema manifests are named per consumer so extraction of
another module cannot overwrite their provenance. Native storage,
filesystem/ELF/machine primitives and Lwt remain explicit boundaries; complete
exec or loader correctness is not proved. The audit is
`build/soma-kernel_exec.json`.

`kernel_filesystem.soma` owns object/node stat selection, directory-fd bases,
proc path expansion and synthetic files/maps, open flags/devices and create
policy and filesystem syscall orchestration (stat/statx/access/readlink, cwd,
directory edits, rename/link/symlink, truncate, statfs and memfd).
Resolve/parent error handlers stay scoped to the native operation;
proc map rendering retains live thread/register reads and native signed range
sorting/merging. Twenty-seven local properties and 193,764 original-reference
comparisons cover flags, exact error prefixes, live mutations, first pathname
tails, 200,000 arguments/environment entries/thread scans and 100,000 maps.
Guest checks cover proc-fd first components/trailing slashes and synthetic
cmdline aliases, directory-relative edits, links/rename/truncate, cwd and memfd.
Syscall checks include ordered register reads, live descriptor state, delayed
truncate completion and exact synchronous/rejected failure scope.
Native storage/VFS/formatting remains explicit; complete filesystem correctness
is not proved.
The production `kernel_filesystem_adapter.ml` is removed: its effect record,
unbounded synchronous executor, native result conversion and syscall promise
boundary now live in Soma. Kernel factories only change record namespaces and
callee names. Labelled path normalization reuses the shared `exec_callables`
ABI. A byte-for-byte frozen adapter independently checks native and bytecode
argument/result identities, faults and callback context, incoming action and
completion lifetimes, delayed/rejected/canceled truncation, and 100,001 steps.
The non-truncating path retains the shared native ready-unit promise and its
map boundary, so installation errors still become promise failures.
The audit is `build/soma-kernel_filesystem.json`.

`kernel_network.soma` owns socketpair/socket creation, connect/bind/name
handlers, connect completion/nonblocking decisions, detached read pumping,
sendto/recvfrom/message I/O and DNS diagnostics.
The 97-line handwritten production `kernel_network_adapter.ml` is removed;
Soma now also executes the control loop, synchronous completion, detached pump
and syscall result dispatch. Forty-three local properties and 176,545 reference
cases/contracts in each of native and bytecode cover descriptor/address order,
egress checks, mutable state, callback scope,
resolved/delayed failures and 100,000 unbounded pump continuation steps.
Data cases check iovec size-before-base order, source snapshots/live peer and
object reads, native List.init failures, large vectors and DNS labels. DNS
separators precede strict slicing; a failed second slice leaves the emitted
dot and prevents append/log/send. Disabled logging avoids reading the builder.
Connection updates retain the original map boundary, and the pump retains
bind/async execution. Each corpus case additionally replays against the exact
frozen pre-port adapter (SHA-256
`6ce313eddc9ce7018c110e45c1a960f98379f01248c41ddf42d29699bef0bbce`).
Direct checks preserve borrowed wait/unit promises and invalid-argument
messages, native read payloads, parent/payload Weak phases and callback context.
`network_protocol.definition` declares the native closed polymorphic variant;
its generated matcher borrows fields and the reply decisions remain in Soma.
The factory's existing callbacks only change their module/record qualification.
The generator audits schema/source/product manifests and emits a distinct
binding module, so extracted libraries share no conflicting binding file.
Native flow/stack handles, storage and scheduler/network
primitives remain explicit. Guest checks cover socketpair sendmsg/recvmsg
(retaining first-iovec-only receive behavior) and IPv4/IPv6 UDP
addresses without sending packets. The audit is `build/soma-kernel_network.json`;
complete networking correctness is not established.

`kernel_events.soma` owns event/timer creation and updates, epoll registration
and packing, and epoll/ppoll/pselect wait orchestration. Its synchronous and
promise executors also live in checked Soma; the complete 76-line production
`kernel_events_adapter.ml` is deleted. Fixed-result loops and separately typed
unit/boolean callbacks support arbitrarily nested native iteration and filtering.
The native poll result uses a flat triple, and the shared typed wait schema
distinguishes all four closed polymorphic-variant replies. Thirty-five local
properties and 221,575 original-reference comparisons per backend cover live descriptors/masks, partial
writes, output-capacity-independent probing, timer handles and native wrapping.
Epoll retains its initially captured timer bound; ppoll refreshes it on each
retry over captured objects. Tests distinguish invocation throws from rejected
promises, pending-wait cancellation and saved Lwt scope, and run 5,000 retries
without new fuel. Native tables, refs, memory, readiness and wait primitives
remain explicit. The audit is `build/soma-kernel_events.json`; complete scheduler
or event correctness is not established. Native and bytecode tests retain the
independent complete handler oracle, extract the current production primitive
record, and replay every action and program arm against the exact frozen adapter
(SHA-256 `b44039b5f592166b556e59a148ad72ae379d7bfc86479339e8ef2a4baca303f0`).
The latter corpus runs 99,899 checks per backend, including
callback/continuation exception identity and order,
partial filter mutations, aliases and callbacks retained beyond the root call, Weak liveness at provider/continuation/promise
stages, all wait replies and ready/pending/rejected/cancelled promises.

`kernel_program.soma` owns shell child selection/setup, launch/drain/finalize
and builtin descriptor I/O, detached execution and status policy. Its
synchronous and promise executors now also live in Soma; the 110-line
production `kernel_program_adapter.ml` is deleted. Forty local properties and
110,721 strict comparisons/contracts in both native and bytecode check ordered
primitive effects, live descriptors/offsets, thrown/failed/pending/cancelled
phases and saved Lwt scopes. Driver failures escape program observation;
intentional pending witnesses are labeled separately, with completed waits and
partial writes exceeding 5,000 wake/iteration steps. The original ELF-probe
catch, exec-before-drain-finalizer behavior and cleanup order are retained.
The corpus additionally replays against the exact frozen pre-port adapter
(SHA-256 `e84c66323458a4e2ad506b343eaa7987470b59818518824f793d17844b96b7a2`).
Soma native promises preserve synchronous map continuations, right-to-left
join initialization, the original assertion location and shared diagnostic
tuple, and the flat three-field return ABI. Native two- and six-argument
callback handles preserve full/partial/stored application and native closure
arities. No handwritten forwarding wrapper or replacement executor is added.
Native process/thread/buffer storage, existing exec/read/write and scheduler
primitives remain explicit. A real guest shell pipes bytes into an ELF Python
child, drains stdout/stderr and verifies exit 7 before completing its parent.
The audit is `build/soma-kernel_program.json`; complete process/kernel or native
resource correctness is not proved.

## Terminal screen: used by the production image

`tty_screen.soma` owns scrolling, cursor/clamp/linefeed/glyph/erase/resize,
CSI parameter parsing/dispatch, OSC replies and alternate-screen decisions.
The native screen record is shared with existing callers; row/grid aliases
and partial read/write/allocation effects remain intact. Twelve local
properties and 242,409 original-reference checks cover state, aliases,
array/integer fault order, invalid dimensions, signed extrema, large parameters
and production output/query/chunked-UTF8 streams. Native arrays, storage,
rendering and callbacks remain primitives. The audit is `build/soma-tty_screen.json`; these local
contracts do not prove complete terminal correctness.

`tty_stream.soma` owns byte-parser/UTF8 transitions, output newline conversion
and feed, canonical/raw input, echo/editing, read-buffer consumption and reply
ordering. Ten local properties and 174,619 reference comparisons preserve
opaque Buffer aliases, live termios reads, signed counters, partial faults,
reentrant output/readiness callbacks and stale UTF8/parser quirks. Production
API checks include 1 MiB raw input and 100,000-byte output; prior screen cases
also pass through this bridge. Native Bytes/Buffer/record storage remains
explicit.
The audit is `build/soma-tty_stream.json`; complete terminal correctness is
not established.

`tty_policy.soma` owns default termios byte plans, ordered allocations and
initial field values, optional dimension defaults, feature flags/readability
and screen rendering/trimming/search. Eleven local properties and 14,312
reference comparisons check all default bytes, partial allocation/byte-write
faults, invalid/signed dimensions, live grid/row mutations, large strings and
public APIs. All 431,340 cases across the three TTY modules pass. Native
records/API aliases, arrays/Bytes/Buffer operations and primitive interpreters
remain explicit boundaries. The audit is `build/soma-tty_policy.json`; complete
runtime correctness is not established.

## Boot configuration and driver: used by the production image

`boot_policy.soma` owns command quoting, default/environment merging, key-name
and escape handling, raw `;;` splitting, egress rule construction/membership
decisions and terminal-driver step/wait control. Fourteen local properties
and 286,594 reference comparisons cover byte pairs, malformed quoting, split
edges, environment suffix identity, numeric-before-prefix failures, IP rules,
callback/fault/cancellation phases and the original 601 screen checks/600 sleeps.
The raw splitter keeps its existing public bridge. Platform IP/string/Buffer,
terminal and Lwt operations remain primitives; system/network adapter
policy is subsequent work. A real guest Python read receives scripted keyboard
input through the new driver. The audit is `build/soma-boot_policy.json`;
complete boot or egress correctness is not proved.

`boot_setup.soma` owns startup ordering, block geometry and read-result policy,
disk/mount/system/stub sequencing and workspace backend selection. Ten local
properties and 14,150 reference comparisons cover wrapping sizes, repeated
CLI getters, stored-reader caller scopes, ordered faults and cancellation.
`boot_run.soma` owns terminal/run setup, detached driver scheduling, timeout
selection, wait-status decoding, checkpoint result policy and dump traversal.
Sixteen local properties and 70,826 comparisons cover every low 16-bit wait
status, live getters, promise phases/cancellation, lazy logging, sorted dumps
and large directories. Actual platform handles, scalar conversions, logging,
Lwt operators and filesystem operations remain native. The standard production
`Lwt.pick` is unchanged; differential tests control its opaque ready-tie choice.
These contracts and tests do not establish full startup or platform correctness.
Audits are `build/soma-boot_setup.json` and `build/soma-boot_run.json`.

`boot_network.soma` owns stack request order, TCP result/flow mapping, UDP
reply suppression and receive argument conversion, listener setup and local-IP
selection. Seventeen local properties and 6,376 frozen-reference comparisons
cover ordered primitive/callback faults, cancellation, promise identity/phases,
signed ports, payloads and 20,000 configured prefixes. Retained flows,
listeners and pending connection maps capture only their required primitives;
frozen-reference Weak/GC regressions check that unrelated stack handles are
released. Stack/flow handles, IP/Cstruct/error conversion and native Lwt.map
remain explicit primitives.
These tests use fake stack operations; the audit is `build/soma-boot_network.json`,
not a proof of platform/network correctness.

## Shell parser: used by the production image

`shell_parser.soma` defines the shell token/command syntax and parses command
lists, pipelines, `&&`/`||`, conditionals, loops, functions, groups, subshells,
case arms and attached redirections. Heredoc slots are opaque parameters and
retain the lexer's shared references. Lexer orchestration, effectful expansion
and execution stay in OCaml for the next slices; they use the extracted syntax.

The parser carries an explicit token position instead of comparing mutable
list pointers. Recursion is bounded by fuel derived from the token count;
exhaustion returns failure and the shell exits the parse with status 2 before
executing commands. Other permissive parsing behavior follows the original.

Seven local stream/fuel properties in `shell_parser.exp` are checked with no
additional logical assumptions. They cover take/skip/redirection suffixes,
token-position advancement, empty streams and zero-fuel rejection. These are
not a proof of POSIX conformance, complete parsing correctness or sufficiency
of the selected fuel bound for all valid scripts.

`soma project build --config kykeon.build.toml --target extract_shell_parser`
uses the native source-owned gate and records
`unikernel/lx/.extract/extract_shell_parser/verification.toml`. `make -C unikernel` and
`make -C unikernel test` generate/check it before Dune. The host tests link the
production lexer and compare 3,037 trees/remaining streams with the preserved
OCaml parser; they also exercise heredoc identity, deep nesting and arbitrary
token streams. The original 268 shell regressions remain part of `runtest`.

## Shell word policies: used by the production image

`shell_words.soma` owns ASCII variable-name validation, `NAME=value` and
`NAME+=value` recognition, display/pattern marker conversion, shell quoting,
printf `%q` backslash/control-character quoting, ANSI-C escape decoding and
assignment-value context recognition. `shell.ml` retains only
aliases and an assignment-record adapter for these operations. Inputs remain
byte strings, including NUL, non-ASCII bytes and dangling expansion markers.

Fourteen checked properties cover byte-code equivalence, valid assignment names, name-character inclusion,
empty inputs, per-character display stability and equivalence of the tail-safe
map to ordinary map, assignment context, single-byte ANSI decoding and zero
digit budgets. The audit accepts no extra logical assumptions. These
local claims are not a proof that all quoting/expansion behavior is correct.

Conversions use native byte-string/list operations and tail-safe folds/maps.
The host regression compares all nine public operations with the original
OCaml on 80,846 strings, including all one/two-byte inputs, randomized
assignments and one-megabyte words. Parser comparisons and all 268 shell cases
run against these same extracted policies. `make` checks and publishes this
module through the native graph; its extraction receipt is
`unikernel/lx/.extract/extract_shell_words/verification.toml`.

## Operand encoding: used by the production image

`shell_encode.soma` owns the complete `encode` word policy for parameter
expansion operands: single/double quotes, escaped bytes, dollar/backtick
substitutions, glob markers and initial tilde prefixes. It reuses the checked
word/scanner policies. The native shell unwraps the result; fuel exhaustion is
an error before any expansion effects. Tail recursion and reversed output
chunks keep large inputs stack safe.

Five local properties cover empty input, zero-fuel rejection, completed-output
preservation at end of input and literal/marker emission. No additional
logical assumptions are accepted. These do not yet prove complete encoding
semantics or fuel sufficiency. Differential tests compare the original encoder
and all nine word operations on 80,846 strings, including every one/two-byte
input, random bytes/assignments, quoted expansions, malformed quotes and large
words. The generator audits dependencies and records
`build/soma-shell_encode.json`; the normal image/test targets include it.

## Nested substitution scanners: used by the production image

`shell_scan.soma` supplies closing-parenthesis and closing-brace scans for
command/arithmetic and parameter substitutions, plus tilde/login-prefix scans
with assignment-aware colon handling, plus dollar-expansion marker/literal
selection and ANSI-quote closure. Eight checked properties bound quote-end,
parenthesis-end and successful byte/brace/tilde/dollar results, and establish forward
progress for prefix scanning. No
additional logical assumptions are accepted. These are bounds guarantees,
not a complete proof of shell matching semantics.

The native adapters reject negative indices and handle indices beyond the
source before calling the extracted code. This protects the natural-number
ABI against negative/overflowing native inputs. The differential suite compares
20,024 substitution scans and 20,084 tilde scans with the original implementation on its lexer calling domain,
including arbitrary bytes, malformed quoting, nested delimiters and long
inputs. Dollar scanning is also compared for literal/marker emissions, quoted
and unquoted modes, indices and malformed-input behavior across 151,680
cases, including every one/two-byte suffix. Dependency source/proof hashes are included in
`build/soma-shell_scan.json`.

`sh test/soma-shell.sh` boots the compiled image offline and exercises actual
shell execution through the migrated parser, words and scanners: assignments,
substitutions, nested defaults, printf quoting/eval, functions, loops, case
arms and literal heredocs. It makes no model calls and needs no credentials.

## Lexer policies: used by the production image

`shell_lexer.soma` owns the complete lexer: byte-word quoting and expansion
markers, reserved-word boundaries, `[[...]]` mode, operators/redirections,
arrays, arithmetic-command markers and heredoc delimiter/body collection.
Pending heredocs use stable natural-number slot IDs. After successful lexing,
the native adapter allocates shared refs, populates completed bodies and
converts tokens to the parser's syntax; pending bodies at EOF stay empty.

Thirteen local properties cover ordinary byte preservation, empty input/delimiters, zero-fuel rejection,
trim/body bounds, word flushing, slot-count preservation and one-slot heredoc
allocation. They accept no additional logical assumptions. They do not yet
prove complete token semantics, fuel adequacy or the global slot invariant.

The complete original lexer is retained as a test-only oracle. Differential
coverage compares 77,823 token streams and 61,548 heredoc bodies, including the
shell corpus, every one/two-byte input, random syntax/arbitrary bytes, multiple
heredocs, missing terminators and large words. Checks also validate all emitted
slot IDs, their uniqueness and native shared-ref identity. `make` and the host
test target audit/extract the module with its word/scanner/encoder dependencies
and record `build/soma-shell_lexer.json`.

## Arithmetic: used by the production image

`shell_arith.soma` owns complete arithmetic tokenization, precedence parsing
and evaluation: explicit-base literals, variable indirection, assignment and
increment effects, comma/conditional/logical short-circuiting, signed machine
operators and diagnostics. The adapter supplies the existing standard-library
`int_of_string_opt`/`string_of_int` primitives and interprets explicit read/write
requests. A write remains before any later parse/evaluation error. Inactive
branches suppress variable reads and writes while retaining syntax checks.

The model uses signed 63-bit words and normalizes shift counts to match the
existing OCaml/aarch64 behavior. Exponentiation uses 63 bounded bit steps,
retaining wrapped multiplication results and the original nonpositive-exponent
result. It avoids the original linear recursion for large positive exponents.

Fifteen local properties cover empty/completed streams, zero budgets, digit
conversion, inactive effect helpers, zero division/exponent behavior and effect
binding order. The audit permits only the primitive Int63 type assumption.
These do not prove complete arithmetic semantics, exponentiation equivalence
or parser fuel sufficiency. A pinned OCaml oracle checks 91,979 token streams and
12,588 expression results/errors/ordered variable-read/write traces, including every
short byte string, bases 2 through 64, signed-word boundaries, unusual shifts,
post-assignment errors and structured/random expressions. Normal image/test
targets generate/audit the module; its manifest is `build/soma-shell_arith.json`.

## Parameter expansion: used by the production image

`shell_expand.soma` owns complete parameter expansion: names and array
fallbacks, length/indirection, defaults and assigning defaults, nounset/fatal
errors, string/positional slices, pattern removal/replacement, case conversion
and quoting. Variable access, nested word/pattern expansion and arithmetic are
explicit actions interpreted by a small native adapter. This preserves ordered
effects, including partial arithmetic writes before a masked arithmetic error.
The adapter supplies native length formatting and typed identity bridges
between nonnegative natural indices and Int63, checking negative output indices.

Eleven local properties cover parameter-name and match bounds, empty patterns
and case changes, disabled nounset, failed slice arithmetic, nonnull defaults
and the default-assignment write plan. The only permitted logical assumption
is the primitive Int63 type. These do not prove complete expansion semantics,
all recursion bounds or the native ABI bridges.

The original parameter implementation is retained as a lifted test oracle.
79,580 comparisons check results, exceptions, final environments and ordered
lookup/write/word/pattern/arithmetic/error effects, including all short byte
strings, every operator, asynchronous callbacks, unusual offsets, malformed
parameters and large values. The actual image also checks nested defaults,
pattern/case/slice operators, positional slices and error-masked arithmetic.
Image/test targets audit/extract this module and its dependencies into
`build/soma-shell_expand.json`.

## Glob matching: used by the production image

`shell_glob.soma` replaces the complete `glob.ml` policy: named byte classes,
bracket/range expressions and negation, ASCII case folding, escapes, `*`/`?`,
pathname `**`, wildcard detection, and longest/shortest prefix/suffix stripping.
`glob.ml` retains the existing optional/labeled API as an adapter. Shell case
arms/path expansion, find, grep/rg include filters and tr classes share it.

Five checked local properties establish lowercase idempotence, bracket-result
bounds, empty-pattern behavior and zero-fuel rejection. No additional logical
assumptions are accepted. Recursion has token/string-derived fuel; full
matching equivalence and adequacy of that bound remain proof work.

The differential oracle preserves the original complete module. Tests compare
25,972 match results across both pathname/case modes, 25,972 prefix/suffix
operations, wildcard detection, all named byte classes and bracket predicates.
The native offline scenario additionally exercises filename expansion, suffix
and prefix removal, class-based case arms, find filters and tr classes.

## Shell execution: used by the production image

`shell_execution.soma` owns sequential lists, `&&`/`||`, pipeline capture/input/
status/pipefail selection, conditional scopes and errexit checks. It also owns
all AST dispatch for simple commands, negation, groups, subshells,
conditional arms, While/For loops, case selection and function registration,
plus command-error classification/reporting decisions.
Unbounded states retain large scripts and pipelines. Native effects preserve
single-command promise identity, pause/catch placement, final-stage mapped
failure behavior, live conditional counts and redirected output context.

Sixty-three local properties and 77,781 original-reference comparisons per backend
cover results, complete state, ordered effects, before/after delayed promise phases,
fault prefixes and caller scope. Guest checks exercise multistage pipelines,
conditional errexit, negation and nested break/continue. Loop tests preserve
the original 100,001-iteration guard, exact last status/depth propagation,
consumable input closure/ref identity and cleanup even on cancellation.
Case checks retain eager expansion of all patterns within an arm, later-arm
laziness, first-match selection and exact faults. Function-table updates
preserve body/suffix identity and first-binding removal, including large tables.
Expansion internals remain in their separately migrated modules; redirection
and simple-command orchestration are described below.
Lwt, channels, buffers and mutable storage
remain runtime boundaries; full shell equivalence is not established. The
audit is `build/soma-shell_execution.json`.

The complete executor and its effect records now also live in Source;
`lx/shell_execution_adapter.ml` is removed. Native owned callbacks and symbolic
loops execute the checked actions without an OCaml forwarding layer. Conditional
counter preparation stays synchronous, cleanup reads the live count, command
pause remains outside its catch, and final-stage invocation stays outside the
continuation catch. Pattern and and-or application retain their original Lwt
application scopes. The machine-word list count has no new script bound.
The exact old adapter survives only in tests, including the full-shell frozen
references. Native and bytecode probes compare provider/command/context
lifetimes during callbacks, pending promises and cancellation, and retain
physical promise/error identities and synchronous-versus-rejected failure phases.
This uses Soma default `f7fd1e4127`, with no new proof assumptions.

`shell_redirection.soma` owns token scanning, left-to-right output/input/alias
selection, ordered file-buffer plans, input setup/validation, file precreation,
and body/flush/finally orchestration. Fifty-three local properties and the
frozen-reference suites cover descriptor prefixes, malformed redirects, shared
buffers, heredoc slot identity, expansion faults, lazy persistent input paths,
append-before-delimiter ordering, and resolved/delayed promise phases.
Native token/Buffer handles, channel storage, VFS calls, single string operations
and Lwt scopes remain primitive boundaries. The audit is
`build/soma-shell_redirection.json`; complete shell equivalence is not proved.

The complete redirection executor and its effect records now also live in Source;
`lx/shell_redirection_adapter.ml` is removed. Native owned callbacks retain the
outer input function and produce heredoc/file/descriptor readers. Persistent
input uses one actual native lazy promise and one offset reference: path joining
stays delayed, each mapper captures the original count before forcing, pending,
failed and cancelled promises stay cached, and synchronous path/load exceptions
keep their native identity and call phase. Signed native length/substring
operations retain the repeated offset reads and store-after-substring order.
Invocation-only filesystem catches, map/bind/apply scopes and finalizer ordering
remain explicit in Source. This requires Soma default `c37bb46aee`.

Native and bytecode suites retain 23,461 scan, 21,732 orchestration and 7,056 slice
comparisons, plus lazy promise/error identities, mutable payload and recursive
force cases. Independent frozen-adapter Weak probes cover unused providers,
paths and terminal file/contents/report/precreate/flush/writer calls through
pending, completion and cancellation; 16/64 MiB read allocation guards remain.
The original adapter and persistent helper are test-only references. No new
proof assumptions, interpreter bounds or handwritten production wrappers were
added.

`shell_patch.soma` owns apply_patch parsing, exact/trimmed context search,
hunk replacement and add/update/move/delete decisions. Seventeen local
properties and 26,090 comparisons cover results, ordered effects, async phases,
malformed byte strings, production file operations and diagnostics. Original
stdlib trim/split operations avoid whole-input byte lists; a tail-safe count
handles large hunks. Buffer/array/string/VFS primitives and Lwt scopes remain
native. The audit is `build/soma-shell_patch.json`.

`shell_simple.soma` owns simple-command word filtering, assignment splitting,
expansion order, live environment saves/restoration, tracing, exec dispatch,
function/local/positional scopes, and double-bracket test orchestration.
The complete production executor and cleanup loop are checked Source;
the former 73-line OCaml adapter is frozen byte-for-byte only in tests, beside
the independent full-body reference. Forty local properties fix scope,
map/bind/finalizer and exception-filter boundaries. Native and bytecode tests
compare complete states and ordered effects, delayed faults, cancellation,
cleanup frames, persistence decisions after tracing and read-delimiter snapshots,
plus direct promise identities, 84 complete Weak traces for fresh expansion
actions/continuations and consumed inspection prefixes, and 120,000-step execution
and cleanup. The traces cover ready/pending/rejected/throwing/cancelled providers,
wakes, bound continuations and final command calls on both backends. Raw labelled redirect, sequential native maps and word expansion/test
primitives retain their native representations through typed declarations.
The audit is `build/soma-shell_simple.json`.

`shell_launch.soma` owns sh/bash option scanning, source selection, subshell
state initialization, exit traps and the Grok fd5 wrapper route. Twenty-five
local properties and 54,384 comparisons cover pending/cancelled operations,
strict substring faults, positional suffix and retained environment tuple
identity, including an explicit bytecode probe. Native String.iteri supplies
bounded traversal while Source selects each option effect; Buffer, storage and
Lwt scopes remain native. A 64 MiB Grok input allocates about 201 MB for the
three original required copies. These checks do not establish general heap or
whole-shell equivalence. The audit is `build/soma-shell_launch.json`.

## Shell predicates: used by the production image

`shell_predicates.soma` owns `expr`, `test`, `[` and `[[` grammars and
comparison/arithmetic/regex policy. Explicit continuation stacks retain
unbounded parsing and eager evaluation on both sides of boolean operators.
Actions preserve filesystem lookup order, right-before-left arithmetic reads,
rematch clearing and capture writes. Timestamp predicates retain native float
`<`/`>` behavior, including unordered NaN comparisons.

Twenty local properties and 52,600 original-reference comparisons cover
results/errors, complete shell state, ordered primitive effects/fault prefixes,
malformed expressions, numeric boundaries, 1 MiB strings and long negation/
arithmetic chains. VFS handles, regex intrinsics, environment effects, native
numeric conversions and the unbounded action driver remain explicit native
boundaries. The audit is `build/soma-shell_predicates.json`; these contracts do
not prove complete grammar equivalence or runtime correctness.

## Shared command option parsing

`cmd_getopt.soma` owns GNU long/short/cluster/numeric option parsing, operand
stopping, unique-prefix ambiguity, argument consumption and exact error text.
Fifteen axiom-free local properties and 56,948 reference comparisons cover all
byte values, aliased versus structurally equal spec entries, returned cons/tail
sharing and large inputs. Spec tuples remain opaque identity handles; physical
equality, original standard-library indexing/forall and scalar byte conversion
are explicit native primitives. A reproduced 64 MiB check matches original
allocation/live memory; the numeric Source predicate takes about 2.6 times the
CPU time. The audit is `build/soma-cmd_getopt.json`; complete native-parser
or resource equivalence is not proved.

## Search policies: used by the production image

`search_match.soma`, `search_output.soma`, `search_select.soma`,
`search_options.soma` and `search_walk.soma` own grep/rg
matcher construction and iteration, smart-case/word/whole-line decisions,
capture replacement, counting/context/heading/vimgrep output and binary-file
selection, ignore parsing, ordered glob/type/path predicates, declared option
and type tables, option precedence/normalization, initial dispatch, recursive
traversal/operand plans, git-parent stopping and diagnostics. Local properties
include strict scan progress and effect-order/default cases.
224,023 original-reference comparisons check bytes/results, mutable state,
regex/glob call order, fault prefixes and output promise phases. Regex engines,
platform basename, integer conversion, buffers and storage remain native primitives.
Native VFS/storage primitives and original async iteration/map/bind execution
remain explicit boundaries; complete search correctness is not proved.
Audits are `build/soma-search_match.json`,
`build/soma-search_output.json`, `build/soma-search_select.json` and
`build/soma-search_options.json` and `build/soma-search_walk.json`.

`search_command.soma` owns complete grep/rg setup, pattern-file folding,
recursive operand/rule execution, binary-probe orchestration and the native
action executor. Thirty-nine local properties and 19,718 additional comparisons
check state/option identity,
scoped resolve catches, callback-only application, mapped versus bound faults,
staged output cancellation and saved Lwt context. Input scanning keeps the
original 65,536-byte binary window; shared Source chunks and opaque indexed
byte access avoid per-byte action allocation. A reproduced 100-scan check
allocates 5,696 bytes versus 4,096 originally, taking about 0.039 versus 0.0044
CPU seconds. Pattern splitting retains constant-memory native string primitives.
Full match/operand counts use proven tail-safe collectors, with million-span
and 200,000-operand checks. The generated executor uses owned recursive
callbacks, scopes resolve recovery
to primitive lookup, and releases unrelated providers before terminal promise
callbacks. The existing adapter now supplies native records and primitive
regex/VFS/storage bindings; its 72 nonblank lines remain pending generated
record, variant, exception and labeled-call ABI declarations. No adapter code
has moved into `search.ml`. Audits are `build/soma-search_command.json` and
`build/soma-search_output.json`; full search/performance equivalence is not proved.

## Find formatting: used by the production image

`find_format.soma` owns numeric/size comparison arguments, symbolic/octal
permissions, kind/permission strings and find printf scanning/directive policy.
Twelve local properties and 193,299 original-reference comparisons cover
permission bit combinations, signed overflow and empty-spec exceptions,
directive/escape bytes, time fallbacks, same-node mutations, ordered native
calls/fault prefixes and million-byte formats. Native VFS observations,
string/Buffer operations and numeric/time rendering remain explicit primitives.
Guest checks exercise printf with size predicates. Full find correctness
is not proved.
The audit is `build/soma-find_format.json`.

`find_expression.soma` owns leading/path selection, right-associated expression
grammar, default-action wrapping and short-circuit evaluation. Its unbounded
parser stack preserves primary callback order, remaining tokens and original
errors. Fourteen local properties have no assumptions; 138,503 comparisons
cover grammar, mutation/fault prefixes, map-versus-bind evaluation, promise
states and caller scope. Native primary callbacks and Lwt combinators remain
explicit boundaries. The audit is `build/soma-find_expression.json`; complete
expression/runtime equivalence remains unproved.

`find_predicate.soma` owns all primary predicate and mutable global-option
compilation/evaluation decisions. Twelve local properties and 89,573 reference
comparisons cover token consumption, missing/invalid arguments, permissions,
regex/glob/VFS faults, live follow/depth/regex options, reference-node identity,
captured reference times and exact scalar float age expressions. Native
string/number/regex/VFS observations remain primitives. The audit is
`build/soma-find_predicate.json`; these local properties do not prove complete
find correctness.

`find_traversal.soma` owns starting-point resolution, visit/child traversal,
pre/post-order evaluation, live follow/depth/prune decisions, physical seen
checks, per-path flush/report handling and the scoped Quit catch. Ten local
properties and 9,206 reference comparisons cover aliased/cyclic nodes,
starting symlinks, missing paths, mutable options, signed depth edges,
faults, delayed callbacks and cancellation. Native VFS/entry storage and exact
Lwt combinators remain explicit. The audit is `build/soma-find_traversal.json`; these contracts do not
prove complete filesystem/traversal correctness.

`find_xargs.soma` owns quoting, grouping, EOF/replacement/options and invocation
policy; `find_action.soma` owns action compilation/evaluation, exec collection,
batching and completion. Each has fourteen local properties; 89,905 xargs and
11,680 action comparisons check ordered faults, mutable batch snapshots,
execdir targets, cancellation and map/bind scopes. Forty additional resource
checks cover 64 MiB strings, retained identities, callback failure order and
million-entry filters/argv/batch lists. Tail-safe filters/appends and String.eqb
dispatch avoid introduced stack growth and discarded string-tail copies.
Original nonpositive -L/-l and empty replacement recursions can reach
Stack_overflow; finite Source-step tests establish nonprogress, not equivalence
of terminal resource exceptions. No production quota is added. Native storage,
formatting, checked-policy bridges and Lwt remain explicit boundaries. Audits
are `build/soma-find_xargs.json` and `build/soma-find_action.json`; full command
or resource equivalence is not proved.

`find_command.soma` owns top-level setup, primary predicate/action dispatch,
empty/default expression decisions, the setup-only Bad catch, traversal and
completion sequencing. Eight local properties and 209,246 comparisons check
retained state/stream/primary handles, captured clock, exception/promise phases,
cancellation and post-return callbacks. Native storage, clock and exact Lwt
bind/map/catch operations remain explicit; the other find policies are checked
stage calls. The audit is `build/soma-find_command.json`; full command or VFS
correctness is not established.

## Regex parser: used by the production image

`regex_parser.soma` owns named classes, class/simple/hex escapes, brackets,
ranges, collation/equivalence forms, intervals and the complete BRE/ERE/Rust
expression/group/flag/quantifier grammar, capture counting and AST case/compile
preferences. Twenty-five local contracts include scanner progress under an
explicit native forward-find contract and flag-summary equivalence.
98,883 original-reference comparisons check constructor/return graphs/order,
grammar outcomes, engine results and to_re/compile/fixed native error scopes.
Cases include arbitrary bytes, 1 MiB flags/digits, 300 groups and 20,000
alternatives. Native Re AST construction/execution and strict scalar conversions
remain boundaries. The audit is `build/soma-regex_parser.json`;
complete grammar or engine correctness is not proved.

Flags use three booleans and a cursor, avoiding retained flag text/byte lists.
Integrated host probes on 16 MiB flags measured 73,334,784 bytes peak RSS and
0.08 seconds for the original parser versus 26,001,408 bytes and 6.42 seconds
for the Source parser. This is a memory improvement with a substantial scan
time cost, not a claim of performance parity. Logs are
`build/soma-eighth-wave-regex16-{old,new}.log`.

## Inbox JSON and configuration: used by the production image

`pinbox_json.soma` owns permissive legacy JSON parsing, UTF8/surrogate handling,
quoting, object members and text conversion. `pinbox_config.soma` owns config/
environment precedence, URL/port/IPv4 and hosts-file selection, IDs and mode
predicates. Twenty-five local properties and 294,834 JSON plus 115,835 config
comparisons cover exact errors, byte positions, conversion faults, partial
UTF8 writes, duplicate keys, file-read order and immediate/delayed promise
failure scope. String/Buffer and numeric primitives, file I/O and Lwt remain
explicit native boundaries; complete parser or protocol verification is not
established. Service I/O and command policies are described below.

`pinbox_protocol.soma` owns HTTP request/response framing, status parsing,
content-length/body collection, egress/connect/write/read choices and JSON
status/error policy and timer/exchange race construction. Fifteen local
properties and 75,615 fake-network reference comparisons check ordered effects and promise phases, cleanup failures,
negative/wrapping lengths, chunk boundaries, large headers, exact 64 MiB
answers and rejection above the original cap. Native strings/Buffers avoid
whole-response byte lists. Network handles, I/O, numeric rendering, Lwt and
the unchanged native `Lwt.pick` remain explicit boundaries. Another 8,217
race comparisons cover invocation failures, pending/failed promises, exact
construction order, formatting and cancellation; ready ties are checked against
the ordered resolved input set. The audit is `build/soma-pinbox_protocol.json`;
complete protocol correctness is not proved. Another 5,287 JSON-reply checks
cover Failed-only codec fallback, exact error/next-field-before-status-formatting
order and mapped async completion.

`pinbox_archive.soma` owns tar/PAX/GNU-long-name parsing, mode/type selection
and checkout path/VCS filtering. Eight local properties and 8,654 reference
checks cover all type bytes, malformed/truncated fields and PAX records,
unsafe/VCS paths, long-name/global-header reset quirks, strict conversion
faults, 10,000 entries and 1 MiB names. Native strict string access and integer
conversion remain primitives. The audit is `build/soma-pinbox_archive.json`.

`pinbox_bid.soma` owns path union/validation, first-duplicate selection,
mode/content decisions and git-diff framing. Seven local properties and 20,556
reference comparisons cover new/deleted/unchanged/mode-only files, binary/path
errors, hunk requests/faults and large inputs. Standard sorting/search and the
previously checked Myers/unified engine bridge remain native operations.
The audit is `build/soma-pinbox_bid.json`; complete archive/bid equivalence is
not proved.

`pinbox_hunks.soma` owns line/final-newline descriptors, missing-newline key
markers, ordered invocation of the checked Myers/block/unified stages with
context 3, and removal of the two headers. Five local properties and 115,834
result/effect/fault comparisons cover every byte pair, malformed header outputs
and 100,000-line regions. Native arrays, strict string access and bridges to
the existing checked diff stages remain explicit operations. The audit is
`build/soma-pinbox_hunks.json`; complete diff equivalence is not proved.

`pinbox_walk.soma` owns bid-tree traversal, root-only VCS pruning, sorted
children, path construction, missing/file/other selection and pre-read mode
snapshots. Eight local properties and 818 unwrapped comparisons cover root
versus child failure scopes, delayed failures, caller continuations, directory
and mode mutations, 5,000 siblings and 1,000 nested directories. Native VFS
handles, fold callback protection and mapped file completion remain explicit.
No traversal cap is added. The audit is `build/soma-pinbox_walk.json`; complete
filesystem/traversal correctness is not proved.

`pinbox_command.soma` owns non-wait command dispatch and frontend/help/file
selection, ID/argument checks, reply/checkout/diff/done/skip/limited decisions,
remember/checkout-result and description plans. Eighteen local properties and
the 1,990 combined command/wait comparisons check complete VFS state, HTTP/
input/output effects, failures, delayed operations and unwrapped public/read
boundaries. Large remembered-ID lists use a tail fold; checkout retains archive
parsing before directory trimming. Native checked policy bridges, individual
service/storage operations and exact map/bind/catch execution remain explicit.
Command selection uses a native string-equality guard, avoiding extracted
unused-tail copies; normal tests include 8 MiB operands and list/suffix identity.
The audit is `build/soma-pinbox_command.json`.

`pinbox_wait.soma` owns deadline/remaining time and the original 55-second
clamp, taken-request recovery order, seen/remember/description/output handling,
finished-status checks and unbounded retries. Eight local properties and
7,997 additional unwrapped phase/fault comparisons preserve callback-only
application protection: recovery path/request/map construction is protected,
while later remember/output invocations remain outside that boundary. Scalar
float conversions/arithmetic, HTTP and live clock/storage/Lwt remain primitives.
The audit is `build/soma-pinbox_wait.json`; complete command/service correctness
is not established.

The JSON parser retains its source string and uses opaque native buffers;
no input limit is added. Isolated host benchmarks on the integrated binary
parse the existing 64 MiB maximum response in 2.03 seconds at about 310 MB
peak RSS; quoting a 64 MiB string takes 1.24 seconds at about 344 MB. These
are measured runtime cases, not formal heap bounds. Audits are
`build/soma-pinbox_json.json` and `build/soma-pinbox_config.json`.

## Text utility policies: used by the production image

`textutil_core.soma` owns byte transformations and selection for cat,
head/tail, wc, uniq, cut, tr, rev/tac, paste, comm and cmp.
`textutil_sort.soma` owns sort key parsing/field slicing, numeric/human/version/
dictionary/case ordering, tie handling, disorder detection and deduplication.
Native numeric conversion/rendering, float operations, strict array/substring
access, stable sorting and command I/O remain explicit primitives.

Eighteen core and ten sort properties include strict input progress and
adequacy of input-derived fuel for tr expansion, uniq grouping, comm merging,
sort fields and version scans. Byte translation uses a fixed eight-level
lookup tree; checked properties cover updates, identity and its 511-node
membership bound. Original ordered sets, truncation, complement and last-wins
translation are retained. These local contracts do not establish full utility
semantics or correctness of native primitives and extraction.

317,758 original-reference comparisons cover command outputs/status/errors,
VFS effects, asynchronous I/O and fault prefixes, byte/numeric boundaries,
large inputs and repeated-set/unmapped-input tr stress. Image and test builds
recheck both manifests, `build/soma-textutil_core.json` and
`build/soma-textutil_sort.json`.

`textutil_diff.soma` owns Myers diagonal search/snapshot backtracking, change
blocks, unified hunk grouping, normal/unified output/ranges, missing-newline
markers and whitespace/case/CR normalization. Unbounded states preserve the
original array access/copy order and edit tie choices. Eighteen local properties
cover state/effect order, guarded comparisons, ranges and nonempty hunks;
2,114,133 original-reference checks compare edits, formats, native array/time
traces and faults, including 100,000-line regions and signed range boundaries.
Native array bounds, time rendering and buffers remain runtime primitives.
The audit is `build/soma-textutil_diff.json`; complete Myers/format equivalence
is not proved.

`textutil_diff_command.soma` owns diff argument rewriting/dispatch, sequential
loading, status/error/output decisions, blank-block filtering and sorted
directory traversal. An unbounded work stack retains depth-first order; typed
map stages and delimited per-entry application preserve synchronous versus
failed/sleeping promise behavior. Twelve local properties and 70,141 reference
comparisons cover ordered VFS/render/fault effects, repeated lookups, post-read
timestamps, empty-directory barriers, 20,000 siblings, deep trees and cyclic
prefixes. Native VFS, arrays, checked diff-engine calls and Lwt remain explicit
primitives. The audit is `build/soma-textutil_diff_command.json`; full command
equivalence is not established.

`textutil_sort_command.soma` owns shared input sequencing/state and sort option,
key validation, check/random/stable/unique, diagnostic and output decisions.
Thirteen local properties and 4,809 reference comparisons preserve stdin order,
callback protection, error reset versus max status, validation timing and exact
native sorting expressions. Tail-safe collectors/counts handle 200,000 repeated
flags and keys. Standard stable/hash sorting, checked comparison/disorder/dedup
and path I/O remain explicit primitives. The audit is
`build/soma-textutil_sort_command.json`; these contracts do not prove complete
sort/runtime correctness.

`textutil_stream_command.soma` owns cat/head/tail option/state/header and wc
read-all/summary/diagnostic/render policy. Twenty-one local properties and
7,451 original-reference comparisons cover state stores before transformation
or output, cross-file behavior, integer wrapping, protected input callbacks,
fault/cancellation phases and large lists. Obsolete tail count validation uses
an opaque byte cursor with Source digit decisions, preserving the original
substring and guard order. A reproduced 64 MiB integrated scan uses about
210 MB peak RSS versus 208 MB originally; these are runtime measurements, not
formal heap bounds. Native checked transforms, formatting/storage and Lwt
remain primitives. The audit is `build/soma-textutil_stream_command.json`;
complete command equivalence is not established.

`textutil_transform_command.soma` owns uniq/cut/tr/paste/comm/cmp operand,
option, validation, read/write/output and status policy. Twenty-five local
properties and 6,677 original-reference comparisons preserve read-before-parse
quirks, tr's second-set-first expansion, both comm/cmp reads before error
selection, ignored uniq write results and protected paste callbacks. Staged
second-read/output/error/write cancellation checks observe underlying tasks.
The cmp newline cursor reads bytes without character-list materialization,
including 16/64 MiB cases. Checked transforms, native byte/render/conversion
operations and Lwt remain explicit primitives. The audit is
`build/soma-textutil_transform_command.json`; full command equivalence is not proved.

`textutil_date.soma` owns date directives, padding, relative units, absolute
parse fallback and ordered clock/reference option selection. Twelve local
properties and 89,724 comparisons cover every directive byte, invalid calendars,
exact fallback order, NaN payloads, faults and large format/argument lists.
Native Ptime/Scanf/rendering and exact relative scalar expressions remain
runtime primitives. The audit is `build/soma-textutil_date.json`.

`textutil_seq.soma` owns sequence options, decimal precision, generation and
equal-width policy. Six local properties and 28,117 comparisons preserve native
float bits/rendering failures, stop conditions and the existing counter test
`k > 10_000_000`; no new cap is introduced. Native conversion/rendering and
exact scalar evaluation remain primitives. The audit is
`build/soma-textutil_seq.json`. Complete date/sequence equivalence is not proved.

`textutil_mktemp.soma` owns RNG initialization, template/directory selection,
random byte requests, collision retries and file/directory creation policy.
Seven local properties and 4,952 reference comparisons cover RNG/clock/VFS
traces and state, initialization before validation, 101 collision lookups,
quiet errors and large templates. Native RNG/storage/clock operations remain
primitives. The audit is `build/soma-textutil_mktemp.json`.

`textutil_checksum.soma` owns digest selection, listing parsing, ordered reads,
verification, warnings and final statuses. Eight local properties and 80,044
reference comparisons cover all algorithms, asynchronous file mutation,
fault prefixes, signed counters and large inputs. Historical quirks remain:
`--status` prints failed opens and `--ignore-missing` still increments the
failure count. Native crypto and I/O remain primitives. The audit is
`build/soma-textutil_checksum.json`. Neither module proves complete command
equivalence or correctness of native primitives.

## Sed policy: used by the production image

`sed_policy.soma` owns replacement case/group expansion, global and nth
substitution iteration, address matching and mutable range transitions,
command actions, cycle completion, byte visualization, input splitting,
delimiter/replacement/text script scanners, complete script/address/flag parsing
and block flattening. Forty-two checked local properties include strict cursor
advancement for continuing scanner/lexical steps, deferred flag completion,
empty/default paths and effect ordering. Native regex/group access, buffers
and references remain explicit runtime primitives. These contracts do
not establish full sed correctness or regex/runtime correctness.

The reachable substitution loop and public flatten executor also live in Source.
Substitution invokes the existing checked step until its terminal pair; flattening
owns the target references, stores, ordered operation array and exact native
`Array.map` callback boundary. A fused native terminal scope releases consumed
input list cells before later traversal callbacks. This requires Soma default
`5eea239ad0`. The existing public Sed helpers delegate directly
to these generated entries. An exact full old adapter is retained only for the
frozen sed runtime oracle; its legacy selection/action/scanner/parser runners
are no longer in the production adapter. The production `sed_adapter.ml` is
reduced from 111 to 20 nonblank lines of existing regex/group/string/parser
primitive defaults. Completing those defaults requires canonical native ABI
bindings; no replacement primitive factory or handwritten wrapper was added.

Focused native/bytecode tests retain canonical node/closing/reference aliases,
callback fault prefixes and mutations, provider and consumed-program Weak
lifetimes, and 25,000 nested blocks without a new execution bound. The existing
complete sed differential suite remains independent.

66,816 comparisons against the original OCaml check parse trees, flattened
branch targets, results, ordered regex/
group effects, range state across repeated executions and injected faults.
Large-input cases include 200,000 substitutions and 1 MiB replacement literals,
case conversion and each append/insert/change text form.
Production guest scenarios exercise ranges, zero-length matches, case
replacement, hold space, branches and file writes. The audit manifest is
`build/soma-sed_policy.json`; normal image and test builds recheck extraction.
The native storage, AST/API conversion and primitive promise operations
remain explicit boundaries.

`sed_runtime.soma` owns flatten/label composition, PC/cycle scheduling, live
input/range state, pending newline and append/write flushing, plus composition
of checked substitution steps. Thirty-two local properties and 2,972 additional
state/result/effect/fault comparisons check shared instructions, repeated
executions, callback mutation and exact stores. Stress cases cover 200,000
labels/cycles and a 1 MiB global substitution. Opaque refs/arrays/Buffers/tables,
individual regex/string primitives and AST conversion remain native; there is
no new PC/cycle limit. The audit is `build/soma-sed_runtime.json`; complete
sed/runtime correctness is not proved.

The same module owns parser/scanner/materialization stepping and asynchronous
script-file, preload, separate/joined, backup/write and result orchestration.
Another 4,766 comparisons distinguish invocation throws from failed/pending
promises and retain callback-only application and Sed_error-only catches.
Joined inputs keep the original eager right-associated copies on every read;
38 alias/identity cases prevent deferred-copy regressions. Backup suffix scans
use hoisted character comparisons, not per-byte numeric conversion. At 64 MiB,
reproduced native/Source peak RSS is 206.5/208.5 MB and CPU time is 0.045/0.294
seconds; Source still allocates about 6.04 GB transiently versus 134 MB originally.
These measurements and allocation guards do not establish formal heap bounds.
Large cases also cover 200,000 queued appends, 50,000 ordered writes, 150,001
branch iterations and original replacement-list identity.

Both runtime interpreters are now Soma library programs, including allocation,
mutable storage, unbounded action iteration, fused primitive read/write/emit
map/bind callbacks, callback-only apply and the invocation-only core catch.
They use Soma default `943e94e980` native storage and `f7fd1e4127` entry
composition support. Native signed indices, missing-table exceptions and
borrowed ref/array/table payloads retain their original ABI. The existing sed
and runtime suites now run in both native and bytecode modes. The remaining
`sed_runtime_adapter.ml` contains existing primitive bindings and conversion
between separately generated module schemas; it contains no runtime interpreter.
No native driver or forwarding wrapper was added elsewhere.

## Filesystem, shared helpers and image startup

`vfs_path.soma` and `vfs_content.soma` own path normalization/resolution,
namespace updates, metadata, file materialization, reads, capacity growth,
writes and truncation. Their 22/25 local properties and 145,360/15,888
comparisons cover live node kinds and file records, symlink and mkdir quirks,
strict byte faults and exact direct/map/nested-map promise scopes. Namespace
snapshots detect cycles by physical node identity and include descendant
mutation witnesses. Native split/string/Bytes/table/block/Guest operations,
node allocation and clocks remain explicit primitives. Flat 64 MiB path tests
show constant adapter overhead; these checks are not a complete filesystem or
storage proof. Audits: `build/soma-vfs_path.json` and
`build/soma-vfs_content.json`.

`cmd_path.soma` owns shared read/write path decisions and narrow resolve/parent
error scopes (16 properties, 17,787 comparisons). Closed terminal mappings and
Weak/GC probes check retention across pending reads, truncates and writes;
primitive IO may retain its own byte buffers. `cmd_helpers.soma` owns string,
option, directory-snapshot and usage helpers (17 properties, 79,929 comparisons).
The public polymorphic option APIs retain the original distinction between
native comparison and equality, including NaN/function-key behavior. Original
stdlib filter_map, map, split, substring and sorting primitives preserve bounds,
identity and allocation. The reused 65,536-byte binary scanner remains about
9 times slower in the scalar host microbenchmark, with constant allocation
overhead. Audits: `build/soma-cmd_path.json` and
`build/soma-cmd_helpers.json`.

`stubs_policy.soma` owns rule grammar/escapes, longest-prefix selection, git
option removal, defaults, rule-file loading, logging, command replies and
installation order. Twenty-eight local properties and 160,131 comparisons
cover ordered faults, lazy debug rendering and async scopes. A regression
checks shared default git-version output identity. A 200,000-word stress test
and independent cancellation probes pass. Large unescape keeps roughly native
peak RSS, but Source action stepping allocates about 146 transient bytes per
input byte; no formal heap bound or throughput equivalence is established.
Audit: `build/soma-stubs_policy.json`.

`boot_layout.soma`, `boot_jj.soma` and `boot_screen.soma` own initial filesystem
layout/defaults, optional JJ initialization and terminal-screen framing.
Their 17/13/6 local properties and 4,831/10,333/70,635 comparisons cover live VFS
callbacks, suppressed log rendering, pending/cancelled commands and exact bytes.
The screen module is axiom-free; the others admit only the native-word type.
Screen stepping has measurable transient allocation overhead on large text;
these are local policy contracts, not a verified boot system. Audits use the
corresponding `build/soma-boot_*.json` names.

`workspace_protocol.soma` owns wire/path/entry validation (26 properties,
315,658 comparisons), preserving the original frame/field/entry/file/total
limits and error precedence. `workspace_apply.soma` owns detached tree building
and live reconciliation (18 properties, 9,787 comparisons), including native
live Hashtbl iteration, raw kind and node identities, conflicts and top-level
metadata exclusions. The public exclusion list is shared with Source, including
its original observable string aliases. Snapshot is described below; transport remains subsequent work. Audits: `build/soma-workspace_protocol.json` and
`build/soma-workspace_apply.json`.

`kernel_runtime.soma` owns thread execution/trap scheduling, syscall completion,
page-fault admission and signal routing (29 properties, 107,559 comparisons and
contracts). The original 256-trap cooperative yield boundary is retained;
restarts remain unbounded. Native diagnostics, translation, context/memory,
syscall and signal primitives retain live thread-owner reads. Independent
Weak/GC checks and a 100,000-trap stress run pass. A fake-loop benchmark shows
about 40% more transient allocation and 20% more CPU; it excludes real Guest/C
costs. Audit: `build/soma-kernel_runtime.json`.

The four `elf_segments`, `elf_stack`, `elf_header` and `elf_load` policies own
segment placement/copy plans, initial argv/env/auxv construction, strict header
parsing and interpreter loading. Their 9/8/6/6 local properties and 22,057
comparisons retain signed arithmetic, native map2 lookahead and exact bind/map
fault scopes. Staged continuations drop obsolete headers, ranges, claim and
resolver callbacks at their original await boundaries; sensitive native Weak
probes guard those lifetimes. Memory allocation, raw reads, RNG, native decoder
and cache primitives remain trusted. Audits use the corresponding
`build/soma-elf_*.json` names; no whole-loader or memory correctness theorem is
claimed.

`shell_transfer.soma` owns cp/mv operand/target/overwrite policy and recursive
node copying. Twenty-five local properties and 71,148 comparisons cover live
kind and table mutation, metadata timing, errors, cancellation, retained disk
and kind identity, dangling long-target options, and native/bytecode clone
identity. A 64 MiB clone keeps the
original single byte copy. Native storage, live Hashtbl traversal and callback
application scopes remain explicit. Audit: `build/soma-shell_transfer.json`.

`tar_fields.soma` and `tar_load.soma` own the root filesystem TAR loader's strict
octal/C-string/PAX policy, header/pending overrides, padding, traversal and
installation decisions (6/6 properties, 141,881/8,688 comparisons). They retain
legacy malformed-record behavior and unbounded progress; this loader is distinct
from the inbox archive policy. Original block/string/VFS operations, narrow
Vfs.Err-only installation protection, bind/final-map scopes and pending device
lifetimes remain explicit. Hoisted byte constants avoid per-NUL conversion
allocation; a 1 MiB field allocation guard matches the original native-sized
buffer. Audits: `build/soma-tar_fields.json` and
`build/soma-tar_load.json`.

## Memory, blocking calls and remaining composition

`guest_memory.soma` owns captured-space translation/piece traversal, unbounded
strlen/vector progression, buffer/copy guards, C-string sequencing, word16
ordering and signed32 conversion. Twenty local contracts and 67,066 comparisons
cover word/effect/byte/alias/reentrant-space behavior, including a fresh space
read after allocation. Million-piece, strlen-chunk and vector tests are
bounded-stack checks. Explicit Stop observations check finite prefixes of
historical nonprogress, not eventual resource/exception equivalence. Host raw
memory fakes zero allocations and limit copied bytes; real Bytes, Cstruct,
Lwt storage and C primitives stay native. Common scalar calls use Source
translation through thin raw shims. Audit: `build/soma-guest_memory.json`.

`kernel_wait.soma` owns unbounded wait retries and futex registration, deadlines,
promise/race construction and mapped cleanup (13 contracts, 10,109 checks).
The public wait result remains polymorphic; tests include 100,000 retries,
one million physical waiter comparisons, argument-reader retention and actual
production bridge extraction. Timer/interrupt ordering, cancellation quirks and
physical cleanup identities match the frozen implementation. Native Lwt, table,
clock and Guest operations remain boundaries. Audit: `build/soma-kernel_wait.json`.

`kernel_signal_calls.soma` owns signal target/queue/action/mask/stack/suspend
syscall composition (24 contracts, 40,997 comparisons). Tests cover repeated
live fields, argument order, callbacks, strict driver failures and 200,000-entry
thread/pending lists. Signal-frame creation/delivery and wait internals remain
checked-policy/runtime bridges. Native append/filter keep original stack
behavior; cancellation does not add mask restoration. Audit:
`build/soma-kernel_signal_calls.json`.

`kernel_system.soma` owns clock/sleep, affinity and system-information/RNG
syscall choices (13 contracts, 21,892 comparisons). Exact native floating
expressions retain NaN payloads, signed zero and conversion/read order.
Production bridge fixtures, pending/cancelled Weak checks and a 64 MiB RNG
alias/no-copy case check the native boundary. Terminal wait/pause mappings
retain only their closed result policy. Audit: `build/soma-kernel_system.json`.

`blk_policy.soma` owns cache hit/miss, successful-read publication/eviction,
chunk iteration, string reads and the original 4 MiB direct-read bypass
(24 contracts, 2,403 comparisons). The public device record remains native;
cache hits do not refresh recency and concurrent duplicate-key eviction quirks
are preserved. Explicit zero-sector exceptions retain the native division
fault despite totalized Source division. A separate host-only fixture compiles
the actual production bridge and covers live mutation, million-entry public
order, buffer/device retention and cancellation. Impossible large fake
allocations are modeled, so these tests do not establish real OOM equivalence.
Actual Cstruct/Bytes/device/Guest calls remain native. Audit:
`build/soma-blk_policy.json`.

`workspace_snapshot.soma` owns traversal/count/data guards and serialization
(20 contracts, 4,188 comparisons), preserving the original 4,097-node,
8 MiB declared-file and 48 MiB total-data bounds. Root/file/children maps and
map_s protection retain live finds, late mode reads, counter updates and
serialization order. Canonical public guest exclusions are passed as raw data.
Independent Weak probes cover consumed root arguments and completed siblings;
real backing graphs remain storage boundaries. Audit:
`build/soma-workspace_snapshot.json`.

`shell_read.soma` owns record/options/cache/escape/IFS/assignment decisions
(28 contracts, 24,625 comparisons). Native bounded scans and String.iter avoid
per-byte tuple/list allocation; large unescape keeps the original buffer and
contents copies. A raw-original Weak regression checks provider release while
input is pending, including intentional retention by the consumable registry.
Pruned map/bind records retain only required callbacks; native and bytecode
provider checks are part of normal tests. Audit: `build/soma-shell_read.json`.

`pinbox_persistence.soma` owns seen/remember/checkout map and bind composition
(6 contracts, 2,824 comparisons plus three pending/completed/cancelled lifetime
checks). Canonical state/seen-file strings and the existing checked remember
policy are passed explicitly across extraction imports, which otherwise copy
constants into each product. Public alias mutation probes cover both paths.
The configuration path and skipped-name list likewise share their canonical
Source values across public APIs; walk and archive consume the same exclusions.
Native file/archive/string operations and precise Lwt scopes remain boundaries.
Audit: `build/soma-pinbox_persistence.json`.

`mem_runtime.soma` owns user-window initialization and allocation/reservation
sequencing (12 contracts, 34,782 differential checks). The existing checked
allocator remains the arithmetic/range primitive. Zeroing completes before
publication; allocation retains the historical ignored reservation result.
Million-item zero plans preserve tail execution and published list identities.

`kernel_ready.soma` owns live poll/mask/generation/epoll composition
(11 contracts, 30,819 checks). Selected Event/Timer payloads stay captured even
when the outer object changes; later generation/mask reads remain live.
Finite cycle prefixes check callback ordering, not eventual Stack_overflow
parity. One million modeled Event polls allocate 96 MB originally versus
344 MB with Source actions (about .014 versus .022 seconds); these are
transient allocation figures, not RSS or real guest benchmarks.

`kernel_high_init.soma` owns ensure/fork root validation and state publication
(10 contracts, 380,184 checks plus 127,128 production space-bridge checks).
Native constructors retain table/PID expression order and parent state sharing;
page callbacks observe current process state. A million shared reservations
require no traversal: modeled fork allocation is 1,912 versus 2,560 bytes.

`kernel_process_calls.soma` owns exec/exit/wait/identity/group/session/umask
syscalls, startup composition and their native executors. The 79-line
handwritten process-call adapter is removed. Thirty-two local contracts and
20,896 original-reference checks per backend cover live process reads, ordered
faults, cancellation, production dispatch and direct startup spawn. Another
22,607 frozen-adapter checks per native/bytecode backend exercise every action,
nested boolean selection folds, all four native wait tags, primitive and
continuation throws, saved Lwt scopes, borrowed values/promises, weak-reference
lifetimes and 100,001 execution steps. Selection, reaping and initialization
use typed unbounded loops; callback application consumes the original closure
before following the next action. Wait captures selection and cleanup before
calling its provider, while startup reads initialization after the exec
provider returns. Valid same-type record mutations check both boundaries.
Startup fixtures independently resolve their captured exit promises; the
200,001-child status scan stays tail safe. The earlier modeled million-child
selection allocated 24 MB originally versus 384 MB Source in bytecode, so
this does not claim resource equivalence. The shared parameterized native
wait schema and its provenance are compiler products, with no handwritten
production conversion wrapper. The audit is `build/soma-kernel_process_calls.json`.

`kernel_sysio.soma` owns scalar/vector/positional I/O, directory snapshots,
pipe setup, shared-mirror sequencing and all three native execution loops.
The 87-line handwritten adapter has been removed. Thirty-four checked local
contracts and 13,200 differential checks per native/bytecode backend cover
live object reads, lazy stderr previews, promise identity, cancellation,
shared endpoints, 150,001 vector/mirror items and 100,000 directory entries.
The complete original syscall implementation and exact frozen adapter remain
test-only; generated dispatch is also replayed against the frozen executor.
Thirty-three explicit Weak-reference matrices compare primitive, log and
mirror argument/action lifetimes in both backends. Assertion checks preserve
the original production location, shared diagnostic tuple/filename aliases
and fresh exceptions. Retained stderr callbacks capture only process/data and
the three rendering primitives. Native buffer/table operations preserve
aliasing and evaluation order; final provider calls preserve the exact native
promise with `Native.tail_invoke`, while bound vector calls preserve the
original provider frame. `Native.word_length` supplies the existing pure
vector policy's machine-word byte length without a handwritten wrapper.
Storage, VFS, Lwt and guest-memory primitives remain native boundaries;
complete syscall correctness is not proved. The provenance audit is
`build/soma-kernel_sysio.json`.

`workspace_exchange.soma` and `workspace_control.soma` own framing, exact reads,
response classification, connection/finalizer composition, handle validation,
timeouts, fetch and serialized checkpoint (22/15 contracts; 70,554/4,587 checks).
Raw field reads, timer-before-exchange, native pick/cancellation and cleanup
scopes match the original, including an already-created timer left pending
when exchange throws synchronously. Weak checks cover handles/capabilities,
queued locks, snapshots and transport; native Net/Lwt/storage remain boundaries.

`pinbox_frontend.soma` owns help/configuration/backend selection and failure
reporting (7 contracts, 7,576 checks). Selection observes arguments after
configuration. Error callbacks stay outside the protected catch; reporting uses
the canonical checked formatter so mutable newline aliases survive extraction.

`shell_paths.soma` owns canonical/relative paths and realpath/readlink policy
(24 contracts, 44,972 checks). The missing-suffix join is linear and preserves
empty/root/single-component identities; native and bytecode alias checks are
normal tests. VFS resolution, native split/drop and promise scopes remain
explicit boundaries; normalization state is released before resolution.

`textutil_options.soma` owns 13 ordered option tables (138 entries, 238 names),
numeric keys and labels/statuses (37 contracts, 5,793 checks). Tables are
instantiated once with the original abstract Cmd arity values; public diff_spec
and mutable key/name aliases are preserved. Native getopt and command execution
remain their existing checked-policy bridges.

`regex_api.soma` owns parse/case/prepare/compile/record composition and the
zero-index group-offset mapping schedule (9 contracts, 4,634 comparisons plus
seven group and three native-capability lifetime cases). Native Re trees,
compilation, matching and records remain boundaries. The exception handler
protects only parse invocation. A two-head Source plan preserves native
List.map order and second-head lifetime; the native output spine is tail mod
cons. A million offset outputs allocate 24 MB originally versus 44 MB Source
including short-lived plans; this does not establish resource equivalence.

`glob_api.soma` owns the signed negative-index and upper-bound checks before
the existing checked bracket parser (7 contracts, 1,800 native/bytecode checks).
A rejected negative index does not read the string length; long rejected
patterns retain native-sized fixed overhead.
The wrapper executor is now also Soma and `lx/glob_api_adapter.ml` is removed.
The generated module accepts the typed native failure, length and parser
primitives directly; no handwritten interpreter or exception scope remains
between the public wrapper and its checked control flow.

`shell_stat.soma` owns stat option/file selection, live metadata reads, default
format assembly and unbounded native-word percent/escape scanning (13 contracts,
12,672 comparisons in each of native and bytecode, plus large option/file and
pending/cancellation checks). Fixed scalar number/time/permission rendering and
Buffer/VFS primitives stay native. The three plain-byte reads, two-byte escape
advance, native Printf argument-read order and late newline suppression remain
observable. One MiB of literal format allocates about 444 transient bytes per
input byte in native code and 588 in bytecode versus about 4 originally;
16/64 MiB peak RSS matched the native implementation in the recorded probes.
This port preserves output behavior, not allocation cost.

`shell_compgen.soma` owns option/category selection, live name composition,
filter/sort/render sequencing and terminal status (12 contracts, 18,948 checks
in each of native and bytecode). Standard-library traversal/sort and existing
renderers remain generic boundaries. Reversed category reads, function-name
reads before nested command-list appends, raw prefix identity and terminal
provider release match. Million-flag/name and 64 MiB rejected-token tests check
stack use and fixed overhead without adding a quota.

Raw output-record regressions compare public Shell commands against frozen
pre-port bodies, without rebuilding a facade effects record for the oracle.
Path/copy/patch folds preserve the caller's physical output record and unused
peer callback while output is pending, and release them after settlement or
cancellation. Forwarding closures in the native factories preserve that
capture; copied callback fields alone did not. Both native and bytecode tests
cover the corrected behavior.

`shell_links.soma` owns ln arity, destination selection, overwrite decisions,
symlink creation and hardlink mutation order (11 contracts, 14,804 comparisons
in each of native and bytecode). Parent/resolve catches protect only their
original calls; add failures escape. Single-operand recursion retains the
original argument list and raw command promise. Symlink targets and hardlink
nodes stay shared; existing opt_flags byte-list allocation remains inherited.

`shell_file.soma` owns file operand filtering, classification and per-file
flow (10 contracts, 8,011 native/bytecode checks). Native byte scans/list/string
primitives preserve the original 512-byte binary prefix and shebang pipeline.
Immediate classifications and terminal output preserve raw promise identity;
pending reads retain only required providers. Large ordinary input adds fixed
overhead without converting the whole input into a byte list.

`shell_mutation.soma` owns mkdir/rm/rmdir/touch option and namespace choices
(24 contracts, 135,900 comparisons plus public alias/lifetime regressions).
Individual live storage/clock primitives and original exception/fold/map scopes
remain native. Diagnostics are built only when a missing path is observed;
successful rm with a 16/64 MiB argument adds fixed overhead instead of making
an unused path-sized message. Fold plans omit consumed paths and unused command
names. The cached missing-operand message retains its original repeated-call
identity, including unsafe mutation through the public output callback.

`shell_ls.soma` owns flags, row assembly, stable sort selection, eager resolve
and three classification passes, headers, recursive listing and final status
(25 contracts, 19,838 native/bytecode comparisons). Native snapshot/sort/scalar
operations preserve ordering, NaNs, byte aliases and copied symlink-arrow
snapshots. Raw public tests cover output/io/peer capabilities and nonrecursive
child snapshots. Cycle observations are finite failure prefixes, not eventual
resource-equivalence claims. Driver sentinels escape the test observer in
synchronous, rejected, queued and over-budget-loop channels; they are not
classified as program exceptions.

`shell_chmod.soma` owns the public mode parser and recursive command control
(13 contracts, 21,880 native/bytecode comparisons). It retains partial clause
writes, live uppercase-X checks, signed masks, per-path dummy validation,
ignored option parsing, native table iteration and raw output-record lifetimes.
Large clauses/trees, unsafe aliases and cyclic failure prefixes are covered.
Source action stepping has higher transient allocation and CPU cost; measured
16/64 MiB who strings used roughly 7.53/30.13 GB transient allocation versus
16.78/67.11 MB originally, with similar peak RSS. This is not a cost-equivalence
or termination proof.

`shell_runtime.soma` owns external-command/prompt-input sequencing, scoped
restoration, exit/trap handling and the top-level runner. The 101-nonblank-line
production `shell_runtime_adapter.ml` is deleted: the prompt, external,
snapshot/restore, stdin-slurp and error executors now run from Soma (30
contracts, 3,965 comparisons in each of native and bytecode, plus public
lifetime checks). It preserves initial versus later
piped reads, spawn argument order, action fallback, stdout then stderr, the
raw settled input promise and shared boxed 200 ms timer. A Shell-local mapper
preserves the empty timeout payload's native versus bytecode sharing with
`closed_channel`; 27 additional provider/promise/context/cancellation cases
and sensitive Weak probes cover this boundary. Native hooks/Lwt remain
boundaries; large argument and input-chunk cases do not add a new bound.
The exact old adapter (SHA-256 `2e780f7b403302337c1a3666709958c518aa523fd1cb8ccad51a1ed20bc60a1c`) is retained only in tests; frozen complete-shell
references keep using it, while production trace fixtures use the new Soma
executor. Existing handwritten Shell factories only change module/record
qualifications. The shared compiler runtime supplies the real `Lwt.state`,
`Lwt.pick`, shared unit/None promises and signed `Int64.of_int` boundary.
For the existing million-argument/8 MiB-word fixture, the new native executor
allocates 2,704 bytes versus 376 originally; bytecode uses 2,608 versus 512.
This is fixed executor overhead rather than an argv-size-dependent copy.
A 100,001-chunk stdin run completes without a loop limit; transient allocation
is about 124 MB versus 76 MB originally. These are semantic/lifetime checks,
not a cost-equivalence claim.

`shell_utilities.soma` owns echo/printf/basename/dirname command decisions
(30 contracts, 49,780 native/bytecode comparisons), including per-item pruning,
borrowed arguments, mutable aliases and pending-output lifetimes. Native list
collectors and string primitives remain boundaries. Slash-heavy 64 MiB paths
take about four times the original CPU time with fixed extra allocation.
`shell_git.soma` owns git-to-jj guidance selection and messages (10 contracts,
104,071 helper comparisons plus 371 actual command cases), without an adapter
or trusted proof assumptions.

`shell_heredoc.soma` owns unquoted heredoc framing, escape and cursor decisions
(12 contracts, 15,472 native/bytecode comparisons). Native scanning and buffers
remain boundaries. Raw provider/buffer lifetimes and actual script execution
are covered. A 64 MiB input uses about 1.75 GB transient allocation versus
134 MB originally, with similar peak RSS; finite nonprogress prefixes are
not eventual termination or cost-equivalence proofs.

`shell_permissions.soma` owns the nine permission-bit rendering decisions
(6 contracts, 14,103 native/bytecode comparisons). `shell_channel.soma` owns
eager default construction, association selection and read/write invocation
(11 contracts, 1,522 comparisons). The original writer-before-reader order,
live channel table, borrowed records and raw promise identities are preserved.

`shell_lookup.soma` owns type/which filtering, lookup and reporting policy
(19 contracts, 24,289 native/bytecode observations). Canonical terse replies
retain repeated-call identity and unsafe mutation; dynamic replies remain
fresh. `shell_path_io.soma` owns public path read/write and tee staging
(26 contracts, 55,318 comparisons), including narrowly scoped VFS catches,
post-input tee filtering and pending capabilities. Shell-local literal sites
retain backend-specific null/character/directory result sharing and aliases
with other public helpers. Native `List.filter` keeps the original tee list
spine allocation; strict driver sentinels cannot be accepted as program errors.

`shell_clock.soma` owns compatibility, sleep, timeout-option and time-command
policy (28 contracts, 2,231 cases plus all 65,536 two-byte timeout candidates
in each backend). Native floats, rendering and promise operations preserve
NaNs, signed zero, boxed scalars, exact catch scopes and delayed callback
lifetimes. Timeout retains its existing behavior of delegating the command
without enforcing the duration.

`kernel_envelope.soma` owns path-argument staging, getsockopt setup and
unknown-syscall warning policy (18 contracts, 13,074 actual-bridge observations).
Typed socket/filesystem views remain canonical. The argument phase drops
consumed process/fd lookup captures, and separate static no-op roles preserve
the original native/bytecode callback identity relations.

`shell_checks.soma` owns the test, double-test, arithmetic, let and expr
wrappers (20 contracts, 17,340 native/bytecode observations). Checked
evaluators remain canonical primitives. Numeric catches cover only their
original scrutinee; expr reads its borrowed result after output completion.

`shell_scanner_api.soma` owns public signed-index guards and dollar-emission
selection (10 contracts, over a million comparisons per backend). Paren's
out-of-range result still performs its second length read. Canonical scanner
results, options and payloads stay borrowed, and dollar_next is read after
the callback. Complete-shell tests retain backend-specific error literal
sharing. Genuine tailcaller probes distinguish the original bytecode entry
frame from native pruning; a separate borrowed output projection preserves
the original emission union's lifetime through raw callback mutation.

`shell_lexical.soma` owns materialization of checked lexer results (9
contracts, 20,179 comparisons per backend). Native arrays, refs, list
collectors and Syntax constructors remain typed primitives. A Shell-local
empty-ref constructor preserves empty-slot string aliases with channel,
timeout and path-read helpers while keeping the cells distinct. A million
tokens add about 16 MB transient view allocation without copying the list
spine or adding a traversal bound.

`kernel_creation.soma` owns identifier selection, table/parent snapshot
order, process registration, thread defaults and thread-list publication
(15 contracts, 6,916 comparisons per backend). Canonical Process constructors
and mutable records remain opaque. Large registry/thread-tail cases add fixed
overhead; the original tail is reused. Entry-frame tests preserve bytecode's
parent/optional-tid retention and native's earlier release. The native
altstack tuple is cached once from Source defaults, retaining shared identity.

`kernel_flow.soma` owns deferred close and serialized-write sequencing
(11 contracts, 496 close and 5,118 queue comparisons per backend). It selects
the exact close callback before reading the queue, prepares write callbacks
and result mappers at their original points, and publishes the resulting
queue promise after bind. Native Lwt operations, sockets and flow records
remain boundaries. Actual extracted closures are compared against frozen
original expressions, including reentry, cancellation and pending captures.

`kernel_object_io.soma` owns object direction/readiness selection, ordered
live observations and entry into canonical I/O/transport programs (17
contracts, 21,659 checks per backend). Source refreshes the view on retries,
retains the network snapshot, and reads flags in their original order. Typed
constructor conversion preserves canonical action types; VFS, terminal,
network and memory effects remain native primitives. Independent genuine
tailcaller probes cover entry, pending retries and cancellation.

`shell_scope.soma` owns environment, PATH search, sourcing and directory-state
policy. Terminal render plans drop consumed providers, tuple components are
borrowed before formatting callbacks, and source cleanup restores the exact
late positional snapshot. Native state/storage, scalar helpers and promise
boundaries remain explicit. `shell_lines.soma` owns nl input selection and
numbered output plus yes's existing 1,000-line output policy (14 contracts,
2,871 base comparisons per backend). Native formatting and collectors retain
distinct append allocations and the original literal occurrence sites.

The PATH effect record and executor now also live in `shell_scope.soma`
(33 total scope contracts). They use `Soma.Native` library entries, preserving
synchronous return/throw behavior and returning the original candidate string.
The handwritten PATH interpreter has been removed from the production adapter.
This requires Soma's native-library support (`f5ade128d9`, on its default
branch). The normal generator and Make rules emit `soma_effect.ml` and
`soma_handles.ml` as compiler products and include their hashes in the proof
receipt. These files are generated shared runtime support, not project-owned
handwritten adapters. The previous executor remains only as a frozen test
reference. Native and bytecode scope/phase/render/compatibility checks cover
live cwd and environment reads, exceptions, aliases and resource lifetimes.

Environment/export/set/printenv execution and their public preparation entries
now also live in `shell_scope.soma` (39 total scope contracts). Source chooses
native map/fold/finalize boundaries, narrows assignment and display plans before
executing them, and restores the exact saved environment after recursive
commands. The scoped runner excludes the recursive command and environment
installer; the environment-only print fold also excludes unrelated setters.
Production callers retain their original tail/ordinary call boundaries.
The corresponding handwritten executors and effect records are removed.
Soma `398fe52728` fixes shared native execution so consumed provider closures
are released before callbacks they tailcall. Native and bytecode regression
clients cover this directly in Soma, while Kykeon's frozen full-shell reference
checks synchronous/asynchronous exceptions, cancellation, callback phases,
borrowed arguments and provider lifetimes without weakening the oracle.

Source/read/report, callback construction and directory execution now also run
from Soma, bringing the scope audit to 51 contracts. The remaining 93-nonblank-
line production `shell_scope_adapter.ml` is removed. Source and directory
records live in `Shell_scope.Source` and `Shell_scope.Directory`; existing
Shell factories and command-frame branches only change module/type names.
The public preparation, read callback, runner and terminal-output handoffs
stay separate. Source error formatting keeps the borrowed continuation and
runner alive until formatting completes, then releases them before the writer.
Directory resolution's guarded exception boundary excludes subsequent kind,
state and output callbacks.

The exact old adapter remains only in tests (SHA-256
`11ae00b9cc1d09da7ab23c188cfb062f1871cb231dbc54fd21b97e112aaf36d2`).
`source_cd_native_test` runs 5,090 direct/split helper comparisons in each
backend, checking primitive faults, pending/rejected promises, cancellation,
return classification, positional restoration and the resolve-only guard.
Existing complete-Shell tests retain 2,330 base comparisons, 52 callback-phase,
26 output/pending/cancel, two argv and six large-diagnostic GC comparisons per
backend, plus source read/format/write/pending/cancel ownership matrices.

`vfs_creation.soma` owns inode increment, store-before-construction order and
node defaults (6 contracts, 40,960 base comparisons per backend). Storage
returns the original counter handle: the native constructor dereferences it
inside the record field, preserving the different native/bytecode allocation
timing. A nonvacuous million-call GC regression covers that distinction.
Default timestamp boxes retain their original aliases with the root and clock,
including unsafe mutation; node construction does not consult the clock.

`shell_command_envelope.soma` owns empty-argv selection, the two command-name
normalization passes and context construction (13 contracts, 13,322 checks per
backend). The otherwise-unused repeated slash test remains an explicit stage.
Canonical contexts, argument tails and bound error callbacks stay borrowed;
private PATH lookup and command dispatch remain the existing checked programs.
This module needs no trusted proof assumptions.

`boot_arguments.soma` owns the ordered eighteen registration stages and their
schemas/defaults (31 contracts, 8,112 parsing observations per backend).
Cmdliner terms and returned getters remain native. The original static console
enum table is an opaque borrowed value, preserving mutations across repeated
declaration initialization. Its agreement with the Source schema is a concrete
native binding obligation checked by literal inspection and parser regressions,
not a theorem about arbitrary native enum tables.

`shell_api.soma` owns signed-index validation, state-result routing, encoding
failure and parser-result projection (10 contracts, 14,603 checks per backend).
Canonical nominal results are inspected by native projection leaves; found
options, encoded strings and parsed scripts stay borrowed. Exception literals
remain in Shell's compilation unit, and the original bytecode match frames
remain live through result/exception construction. Independent full-shell GC
and alias probes cover both backends.

`textutil_frontend.soma` owns routing and terminal orchestration for seventeen
Textutil entrypoints (51 contracts, 31,334 comparisons per backend). Canonical
parser tables and checked runners remain native. Diff retains its module-load
options snapshot while reading numeric configuration live. Rewrite/parser and
sequence/date output phases preserve the original backend-specific argument
lifetimes, including pending output and cancellation. Cache tests check exact
configuration/spec/numeric identities on the first and every subsequent call;
Source routing adds small fixed action/continuation allocation per invocation.

`shell_interpreter.soma` owns capture/status sequencing, arithmetic expansion
and its narrow numeric catch, live IFS/position snapshots, word/pattern/test
operands, pipeline input/output selection, consumable-input caching and script
entry (43 contracts, 6,905 base comparisons per backend). Canonical syntax,
marked words, field plans and promises remain opaque. Cleanup requests a live
native filter without carrying its input spine in an action, so discarded
entries can be collected even when an alarm clears the public registry during
filtering. Entry phases similarly project consumed source/tokens before their
native primitives. Full public regressions distinguish native source release
at lexer completion from bytecode's original caller retention.

The complete interpreter executor and its effect records are now also Source;
`lx/shell_interpreter_adapter.ml` is removed. `Soma.Native` supplies native
map/bind/sequential-map/failure boundaries, ordinary entry calls, collected
callback handles and a consuming list filter. Source selects every operation,
including capture status writes, arithmetic diagnostics, pipeline input bodies,
cache completion stores and cleanup publication. The cache callback keeps its
own physical function identity while pending, allows overlapping input reads,
and collects after completion or cancellation; it does not memoize a promise.
No entry evaluator or new proof assumption was added. This needs Soma default
commits `51922b4a77` and `0515e162a3`. The frozen full-shell/private-callback
oracle and its native/bytecode lifetime, fault and large-registry probes remain
independent of the generated executor.

`kernel_small.soma` owns sleep clamping, shared-range projection/defaults,
shared-map registration, munmap/flock staging and the high-log guard (19
contracts, 1,542 comparisons per backend). Native tuple constructors retain
late field loads; registration rereads the live node identifier for storage.
Typed munmap/flock phases release consumed providers at their original native
points while preserving bytecode's evaluating frames. Generic native folds,
storage, deferred logging and canonical mapping programs remain primitives.

`shell_catalog.soma` defines the exact ordered 75/41 builtin catalogs (14
contracts, no assumptions, 14,438 checks per backend). The renderer authenticates
the extraction products and copies their static initializer expressions into
two marked regions of Shell's original compilation unit. Those regions are
compiler output, preserving static list cells and native/bytecode literal
pools; they are not a separate handwritten policy. The unused standalone
catalog artifact is excluded from the runtime library. The normal Make gates
perform catalog extraction, rendering and corruption guards once.

`shell_compat_arguments.soma` owns the egrep/fgrep prefixes, ugrep filtering,
uncapped leading bfs option removal and checksum-name derivation (13 contracts,
16,013 comparisons per backend). Preparation retains the original command
frame until the canonical delegate is tail-called. Native generic filtering
prunes consumed inputs during traversal, and bfs returns the original suffix.
`shell_channel.soma` also owns live channel replacement (21 total contracts),
retaining the exact stdlib removal semantics, borrowed tail/pair identities and
store result. Setter tests include 6,252 public comparisons and allocation-time
GC observations in both ordinary and genuine tail callers.

The complete channel executor and its effect record now live in
`shell_channel.soma`; production calls the generated module directly and
`lx/shell_channel_adapter.ml` has been removed. Its recursion is checked
structurally, with no fuel bound or disabled guard check. Four executor
contracts establish channel selection and the unwrapped provider results.
The former OCaml executor is retained only as a frozen test reference, so
older differential fixtures continue to exercise their original boundary.

`textutil_diff_command.soma` now also owns option construction, key-array and
Myers/block sequencing, blank-range scanning and render selection (34 total
contracts; 178,027 native and 178,039 bytecode checks). Native field projection
keeps the original comparison call shape so immutable-field load timing remains
faithful around observable array primitives. Option key literals retain their
separate native occurrence roles. The native execution, callback factories and
complete VFS/Lwt command boundary now also live in Soma; the production
`textutil_diff_command_adapter.ml` is removed. A frozen byte-for-byte copy of
the old adapter and a test-only naming facade remain independent test fixtures.
The file layout comes from a shared immutable Soma record schema used by the
formatter ABI. Direct callbacks and promises retain their borrowed identities;
`Vfs.now` is read at each clock call, and resolution filters only `Vfs.Err`.
Native and bytecode tests cover command/output/error phases, callback context,
provider/map/bind/apply exceptions, delayed completion and cancellation,
incoming action/mapping lifetimes and 100,001 synchronous steps. The 200,000-line
and million-block allocation checks retain their existing limits. Supporting
native callback, record projection and borrowed-scope capabilities live in the
Soma compiler/runtime, rather than new Kykeon forwarding implementations.
`textutil_sort_command.soma` owns generic
hash-pair construction, sorting and payload projection (16 total contracts,
426 checks per backend),
including the original polymorphic payload tie-break and functional-value
comparison errors.

`textutil_date.soma` also owns calendar epoch/January-first fallbacks, weekday
codes, the wrapping day-of-year increment and absolute scanner selection (27
total contracts, 13,227 checks per backend). Native Ptime handles/tuple layouts,
Scanf callbacks and their original outer catch remain explicit boundaries.
This does not claim ownership of every remaining native date table/formula.

These are local policy contracts and behavioral regression suites, not an
end-to-end verification of the native adapters, runtime or complete unikernel.

`boot_outer_execution.soma`, `boot_outer_logging.soma`, `boot_outer_net.soma`
and `boot_outer_setup.soma` now own their complete public compilation-unit
assemblies. Checked static exports plus lexical scope declarations select the
public fields, `Lx` open, actual Mirage functor parameters and local typed
callable modules. Python authenticates and copies the complete compiler output;
it no longer emits those four wrappers. Their complete OCaml syntax trees,
required proof contracts and assumptions match the former recipes. The argument
registration/literal table, services tuple projection and coordinator prelude
still use Python assembly and remain migration work.

`findx_public_types.soma` and `textutil_public_types.soma` publish the complete
Findx entry/expression/expr and Textutil key/file/edit type declarations from
their original checked schemas. Owned-record equations preserve mutable flags
and canonical owners; closed aliases can use earlier public type names. The
facade renderers authenticate and copy complete artifacts instead of parsing
OCaml layouts. Runtime composition, generic interfaces and existing proof
contracts remain unchanged. Their remaining public module/value composition
still needs migration; see [validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-findx-textutil-types).

`sed_public_types.soma` publishes the policy variants/address aliases and the
owned storage group through dependency-closed Source selections. The runtime
keeps its standard polymorphic result type; the separate monomorphic `result`
artifact is copied after that runtime, matching the original declaration order.
No schema/interface parsing remains in Sed's renderer. Exception/module scope,
provider aliases, tuple publication and row widening still need migration;
[validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-sed-types) records exact scope and checks.

## Native machine boundary fixture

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


Boot services now publishes its nested tuple fields and separate setup function
through checked static projections and a lexical Source scope. Python copies
the complete compiler artifact. Boot argument/coordinator publication and other
remaining emitters still need migration; see
[validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-boot-services).


Boot option documentation forwarding now uses a checked native optional
callback; Python no longer emits `Platform.info`. This preserves the existing
callback API and optional value identity. Boot console-literal/publication and
coordinator generation remain; see
[validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-boot-optional-doc).

Findx's complete public facade now comes from checked Soma assemblies and typed
native publications. The generic parser helper stays private and its two
applications stay outside the sealed module, preserving the original API,
exception slots, initialization allocation and runtime behavior. Python only
authenticates and concatenates whole artifacts; `render_findx_root` is removed.
See [validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-findx-publication). Inline Python emitters remain; Soma-only generation is still incomplete.


Vfs's complete public facade is now a checked native publication: complete
live-state and endpoint-record destructuring preserve the original initialization,
labels, owner lifetimes and allocations without extra retained record bindings.
Python authenticates and concatenates whole compiler artifacts, preserving the
storage Source/interface/schema checks. `render_vfs_root` is removed; see
[validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-vfs-publication). Inline Python emitters still need migration.


Search's complete facade now comes from native module/type/value publications
and a direct projection of its original public tuple. All 20 original value
objects and complete APIs are preserved; `render_search_root` is removed.
[Validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-search-publication) and the
[remaining Python emission inventory](../docs/PYTHON-OCAML-REMAINING.md) record
what remains. Named facade renderers are gone; inline emitters and dormant
bootstrap paths still prevent Soma-only generation.

Syscall variant and route-record nominal equations now come from in-place
Source type-equation directives, preserving complete constructor/field APIs and
brand initialization. The old Python share_syscall_variant/share_syscall_routes
rewriters are removed. Python authenticates the full compiler ML/Mli and upstream
Source/interface receipts; [validation](../docs/VALIDATION-HISTORY.md#validation-2026-11-26-syscall-type-equations)
records exact compatibility and the remaining 103 -> 130 active emission count.
