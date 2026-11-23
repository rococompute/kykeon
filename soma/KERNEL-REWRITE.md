# Kernel rewrite on soma-rewrite

The active objective is to migrate all handwritten production OCaml into
Soma, selecting the largest remaining portion by its share of remaining native
source. At the seventh parallel checkpoint (`96ef05d`), `kernel.ml` is 1,483 lines
(17.83% of the 8,317 remaining native lines); `shell.ml` is 1,501 (18.05%).
Continue kernel lifecycle/wait/scheduling/syscall work and re-rank after each
validated slice.
The remaining kernel scope below stays in the project objective. C/assembly libraries stay
unchanged. Generated OCaml is a checked compiler product.

## In the image

`kernel_policy.soma` owns signed 32-bit conversion, per-object readiness,
readiness/epoll masks, timer selection, signal deliverability, ordered wait
requests, shared-mapping lookup/write plans and mapped/reserved range removal.
The native kernel snapshots object fields and interprets guest-memory/Lwt
operations. Eleven local properties cover empty plans, readiness cases,
disarmed epoll and wait request ordering; only the primitive Int63 type
assumption is accepted. They do not prove complete kernel semantics.

Differential tests compare original policy snapshots/output plans, including
signed-word boundaries and wrapping: 11,584 readiness, 28,788 epoll, 20,289
memory, 3,468 wait-order and 20,017 scalar cases. The actual guest regression
`sh test/soma-kernel.sh` checks pipes, epoll edges/eventfd rearming, timed waits,
socketpair hangup and repeated mmap/munmap using the existing Python payload.
It makes no model calls and changes no C/assembly source.

`kernel_syscall.soma` owns all syscall-number selection, alias modes,
compatibility returns and guarded high-memory/signal-mask cases. Its balanced
tree has 153 number entries and returns 97 typed actions. Eight local properties
check exact declared tree membership, lookup for every declared entry, unknown
probes and guarded cases. Native handlers consume the selected action; their
remaining policies are still being migrated. 90,785 differential cases compare
selection, return values and ordered argument reads with the original table.

`kernel_abi.soma` owns ordered stat/statx/timespec/uname layouts. Its native
memory adapter is shared with instrumented host regressions, preserving read
order, conversion timing and partial effects before faults. Nine local
properties cover initialization, timestamp requests and timespec request order.
52,285 traces match the original; guest tests check actual stat/statx bytes and
uname as well as the existing descriptor/mapping scenarios. Timestamp float
conversion and guest-memory primitives remain runtime boundaries.

`kernel_signal.soma` owns signal-action decoding order, delivery/frame layout,
alternate-stack and mask decisions, reset-hand behavior, general/SIMD context
save/restore, pending selection and default dispositions. A primitive adapter
is shared by production and instrumented tests. Eight local properties cover
ignored handlers, empty pending work, restore entry, pending exclusion, default
cases and write binding. They do not establish full signal or memory safety.
21,128 original-reference traces/final-state comparisons cover flag combinations,
alternate stacks, SIMD copies, malformed action bytes and partial faults.
The native signal-return fixture and all seven agent boots pass. Signal syscall
handler bodies and process-exit internals remain separate migration work.

`kernel_socket.soma` owns sockaddr reading/writing (IPv4 and IPv4-mapped IPv6,
including the loopback translation), option selection/packing, pointer checks
and SO_ERROR clearing order. The shared primitive adapter retains exact-length
memory reads and native integer parsing/decimal formatting as runtime boundaries.
Six local properties cover null-address effect suppression, option errors and
all 256 byte conversions; they do not prove full socket semantics. 53,004
original-reference cases compare results, memory, ordered primitive requests,
parse failures and injected faults. The guest test covers IPv4/IPv6 address
roundtrips without sending packets, plus socket options. Internet transport
and descriptor lifecycle remain separate kernel work.

`kernel_io.soma` owns object read/write policy for files, devices, terminals,
pipes/socketpairs, eventfds, timers and socket receives. Ordered actions cover
position updates after asynchronous reads, shared-write mirroring, buffer
consumption, counter/generation changes, timer firing, memory writes and wait
retries. Retry requests preserve the existing unbounded scheduler behavior;
there is no new finite I/O budget. The production primitive interpreter is
also used by differential tests. Ten local properties cover early returns,
closed/empty pipes, clock ordering and wait readiness. 199,634 comparisons
check primitive traces/results and final mutable states, including injected
faults and position changes across genuinely suspended file operations.
Guest regressions cover eventfd semaphore draining and a blocking one-shot
timer read. Object storage, VFS operations, network scheduling and scheduler
execution remain native boundaries pending their own migration.

`kernel_transport.soma` owns UDP destination/egress decisions, ephemeral-port
selection and binding, stream-send errors, immediate-success write queueing,
failed-write completion updates and UDP receive enqueue/generation/notification
order. Random low bits are requested before high bits, retaining native OCaml
evaluation order. Seven local properties and 88,736 reference comparisons
cover every random-byte pair, initial/final states, delayed queue completions,
receive callbacks and partial faults. The production interpreter is shared by
these tests. Actual network scheduling, flow handles and mutable socket storage
remain runtime boundaries. Guest send-error cases make no packets; native
regressions and all seven agent boots pass.

`kernel_vector.soma` owns iovec traversal, atomic write gathering, partial
read/error results, native signed-counter boundary behavior and getdents
alignment/field layout/position updates. Loop continuation requests carry the
next state; the native interpreter adds no fuel limit. Seven local properties
and 49,997 original-reference trace comparisons cover empty/negative counts,
wrapping arithmetic, partial progress, memory faults and directory positions.
Guest checks verify gathered writes, a readv result that precedes EAGAIN,
small dirent buffers and subsequent directory reads. Directory snapshot
construction and underlying object/VFS primitives remain migration work.

`kernel_mapping.soma` owns brk/mmap/mremap/munmap and discard/advice handlers:
low/high/shared address selection, reservation/extension choices, mapping and
file-mapping updates, shared reuse, file-fill ordering, move/copy decisions and
file-range exclusion from zeroing. Ten local properties and 388,488 original
handler comparisons cover ordered primitive requests, return values and final
process/shared/high state, including signed wraparound, reserve failures and
state changes across suspended file reads. Guest tests grow/shrink mappings,
check shared/private file views and mirrored file writes, and touch/remap/discard
a 1 GiB high reservation without allocating its entire span. The shared native
executor retains allocation/storage, high-frame management, memory operations
and VFS reads as explicit boundaries. These local contracts do not prove full
virtual-memory semantics or memory safety.

`kernel_memory.soma` owns high-frame allocation/recycling, demand-page lookup,
reservation/COW/inherited-page decisions, ordered copying/mapping/caching, and
both release paths (page scan versus hash iteration). Loop requests retain the
native unbounded scan, without a new budget. Nine local properties include
range selection, fault-sensitive ordering and shared-state view preservation. 68,255 original-reference
comparisons check results, primitive traces and final allocator/page state,
including signed edges and injected faults. The guest test forks after touching
a high reservation: the child changes its inherited byte while the parent
retains the original. The production interpreter shares these host tests;
page-table operations, allocation and mutable storage remain boundaries.
These local properties do not prove complete COW or memory safety.

`kernel_image.soma` owns fixed-image sharing/private placement, writable-span
and overlap choices, edge-page copy order, refcount/registration updates,
page-table failure cleanup, fixed-image release and process-memory teardown.
Seven local properties and 488,960 original-reference comparisons check results,
ordered primitive requests and final ownership state, including signed wrapping,
allocation failures and fault prefixes. Guest checks repeatedly re-exec Python
while its parent retains the image, then execute a copied inode at an overlapping
link address; both shared/private paths and cleanup pass. Image/storage and
machine primitives remain runtime boundaries; these are local properties, not
a full ownership or loader-safety proof.

`kernel_process.soma` owns the shared process-state record, fresh-process
defaults and parent inheritance, identifier increments, zero-argument PID/group
selection, session groups and umask transitions. Native process objects retain
one mutable state value; descriptor/thread/waiter/translation/high-memory and
signal-table handles remain opaque runtime resources. Native field writes
explicitly evaluate the RHS before selecting the target and current state,
matching the original evaluation order. Sixteen local properties and 540,649
reference comparisons cover all setters, complete initialization, handle
allocation/registration order and signed boundaries. Guest group/session/umask,
fork/COW and executable-placement regressions plus all seven boots pass.
Resource contents and asynchronous lifecycle orchestration still need migration;
this does not prove complete process or resource-ownership correctness.

`kernel_space.soma` owns the shared high-memory state, initialization, fork/COW
inheritance, state setters and root-allocation selection. Native HVM objects
store one mutable Soma state value; the page table remains an opaque runtime
handle, borrowed by identity by a fork child. Fifteen local properties cover
defaults, ownership, inherited reservations/table handles and selected state
preservation. 127,128 comparisons exercise all state fields, boundary words,
allocation faults, partial process updates, returned values and primitive traces.
The tests extract the current production initialization glue against fake
primitives and compare it with the frozen original, including page-table
identity and live parent-table changes. The memory extraction jointly includes
this state to retain a single native record type; the separate space extraction
provides its audited manifest, `build/soma-kernel_space.json`. Machine operations
and page-table contents remain native boundaries; these local contracts do not
establish complete COW safety or a full lifecycle proof.

`kernel_descriptor.soma` owns unbounded descriptor-slot search and insertion,
open/close reference accounting, pipe/socketpair reader/writer/generation
updates, final socket-flow release ordering, dup/dup3/fcntl, seek, range closes,
exec-entry filtering and clone-entry copying. Actions preserve register-read
order, signed/wrapping words, per-fd cloexec flags, shared-object identity,
table removal before close, and queueing socket shutdown after clearing the
flow. Eighteen local properties cover early-error suppression, search steps
and ordering; the duplicate-equality property explicitly assumes the primitive
comparison reports equality. 415,460 original-reference comparisons check
results, argument/primitive traces, final tables/objects/pipes, deferred close
requests and injected-fault prefixes, including aliased socketpair pipes.
Guest checks verify shared positions/status flags, independent descriptor
flags, replacement-pipe EOF, range flag/close operations and directory snapshot
reset. The production interpreter is shared with host tests. Native storage,
table iteration, queued network execution and guest-memory writes remain
runtime primitives. `build/soma-kernel_descriptor.json` records the audited
contracts; these are not a complete descriptor or resource-ownership proof.

The same module now owns every ioctl handler decision: descriptor cloexec,
terminal termios/termios2, window-size layout and resize reads, process groups,
session constants, available-byte counts, nonblocking flags and error returns.
159,947 additional original-handler comparisons cover all low-16-bit requests,
signed aliases, terminal state/layout, successive reads of changing guest words
and fault prefixes. Resize retains the original two reads, columns first.
Guest regressions roundtrip terminal attributes/window/group data, descriptor
and status flags, and pipe/file byte counts. The added local properties cover
missing descriptors, unknown requests, cloexec ordering and resize-read order.
Native termios byte copying, terminal resizing and memory primitives remain
boundaries. The polymorphic root takes unit to keep generated OCaml generalizable;
generated products are never hand-edited.

`kernel_lifecycle.soma` owns thread/process exit, futex wake iteration, vfork
release, reparenting and parent SIGCHLD selection/queueing. It scopes thread
cleanup under the exiting process's translation, then publishes status, closes
and resets descriptors, releases mappings/images/address space, releases vfork,
reparents children, wakes init if applicable and notifies the parent. Handler
classification preserves the signed 64-bit byte interpretation without adding
a native comparison policy. Thread masks/callbacks are re-read after pending
updates. Futex scanning and thread cleanup use explicit iteration states without
a new limit or a recursively prebuilt action chain. Futex table updates follow
the wakeup prefix, retaining original partial-failure behavior.

Sixteen local properties cover guards, scoped cleanup ordering, clearing vfork
before wakeup, and wake-loop stopping/advance order. 246,817 original-reference
comparisons cover signed handler bytes, translated effects/context restoration,
physical thread identity, duplicate waiters/threads, reparenting, callback/mask
changes, injected failures and a 250,000-thread cleanup list. Guest checks verify child pipe closure/status/
SIGCHLD and a Python worker's event/join/futex/thread-exit path, alongside the
existing COW, exec, shell/syscall and seven-agent boot regressions. Production
and tests share the action executor. Live table iteration, scoped runtime
translation, resource primitives and actual scheduler wakeups remain explicit
boundaries. `build/soma-kernel_lifecycle.json` records the audit; these contracts
do not establish complete lifecycle, scheduler or ownership correctness.

`kernel_clone.soma` owns clone/fork/vfork orchestration: context/register setup,
process/thread selection, ordered inheritance and descriptor copying, mask/
altstack/TID setup, COW eligibility/attempts, fallback stack span/bytes, waiter
registration, spawn, optional waiting, restoration and late PID/TID results.
The existing CLONE_FILES behavior (copying entries) and unmapped non-COW
fork immediate return are retained. Twelve local properties cover COW guards,
altstack/wait decisions, empty cases and ordering. 115,882 original-reference
comparisons include every combination of eight flags, signed/wrapping stack
edges, descriptor identity, live state mutation, fault prefixes and pending/
completed/rejected promises. The executor preserves the original failed-promise
behavior for post-wait faults, including already-resolved waits, and retains
the caller's translation context when resolution occurs elsewhere.

Guest fork/COW, Python thread/event/join, subprocess/retained-image and existing
shell/syscall regressions plus all seven agent boots pass. Runtime resource
creation, context/memory operations, descriptor iteration and actual scheduling
remain explicit primitives. These local contracts do not prove complete clone,
COW or scheduler correctness. The audit is `build/soma-kernel_clone.json`.

`kernel_exec.soma` owns PATH and hashbang dispatch, builtin/ELF replacement,
image/stack/trampoline installation, thread cleanup, metadata/register setup
and vfork release. Explicit steps retain unbounded interpreter dispatch and
list processing. The loader catch boundary and the entire asynchronous
translation-free install scope preserve original error and Lwt behavior.
Twenty-eight local properties and 177,001 original-reference checks cover
all two-byte hashbang suffixes, search subsets, live mutations, every primitive
fault prefix, signed errno and immediate/delayed promises. Native ELF/VFS,
resource and machine operations remain explicit primitives. The audit is
`build/soma-kernel_exec.json`; full loader/exec correctness remains unproved.

`kernel_filesystem.soma` now owns stat/node/object choices, directory-fd bases,
proc-fd tail expansion, synthetic proc files/maps, open/create policies and
filesystem syscall orchestration: stat/statx/access/readlink, cwd, directory
edits, rename/link/symlink, truncation, statfs and memfd. Twenty-seven local
properties and 193,764 original-reference checks cover values,
VFS state, ordered faults/live reads, signed ranges and large argument/map/
thread lists. Explicit tail construction avoids a known nested-alias extraction
pitfall; native guest reads verify first path components and trailing slashes.
Native VFS/storage/formatting remain primitives, with resolve/parent exception
boundaries scoped exactly. Checks include register and memory order, live fd
tables, delayed truncate completion and synchronous versus rejected promise
failures. Guest checks exercise relative directory operations, links, rename,
truncate, cwd and memfd. The audit is `build/soma-kernel_filesystem.json`; complete filesystem
correctness is not proved.

`kernel_network.soma` owns socketpair/socket creation, bind/name handlers,
connect checks, completion updates, nonblocking detach and the unbounded
background read pump, sendto/recvfrom/message I/O and DNS diagnostics.
Thirty-three local properties and 176,537 original-reference
comparisons cover descriptor/address ordering, fake network/state effects,
resolved/delayed failures, callback scope and 100,000 continuation steps.
Data checks include iovec size-before-base order, gather/read source snapshots,
late object/peer reads, native List.init errors and 25,000 DNS labels. DNS
separator execution precedes strict slicing; a second-slice fault retains the
dot and prevents append/log/send, while disabled logging avoids reading contents.
Completion changes stay inside the original Lwt.map; native handles, storage,
network primitives, Lwt and scheduling remain explicit boundaries. Guest tests
cover socketpair sendmsg/recvmsg (including the original first-iovec-only
receive behavior), IPv4/IPv6 UDP bind/peer/name and socket options without sending
packets. The audit is `build/soma-kernel_network.json`; complete network
correctness is not proved.

## Remaining kernel scope

1. Remaining scalar/ABI policies
   and syscall handler bodies. Number selection, aliases, guarded cases,
   compatibility returns, stat/statx/timespec/uname and socket address/option
   layouts are in Soma.
2. Remaining descriptor and positional I/O policies,
   epoll updates and guest-structure layouts.
   Installation, reference lifetime, duplication, fcntl, ioctl, seek and range-close
   policies are in Soma; runtime storage and iteration still need migration.
3. Remaining process/thread resource creation, wait and signal syscall handlers;
   executable search/replacement orchestration now runs through Soma.
   Clone orchestration, exit, futex wake, vfork release, reparenting, parent notification and
   delivery/return/pending policies are in Soma.
4. Remaining high-space integration with clone/exec and resource lifecycle.
   High-space initialization/fork state, frame/page/release, fixed-image
   placement/ownership and memory teardown policies are in Soma. Mapping
   syscall decisions and their ordered requests are in Soma.
5. Scheduling/trap orchestration and the remaining mutable kernel state, with
   native guest-machine operations kept as explicit runtime boundaries.

Commit and verify each slice against the original behavior. Keep the entire
project objective active until all required production policies have moved,
and re-rank remaining production files after validated slices to select the
next largest portion. Incomplete kernel work remains part of the full goal.
