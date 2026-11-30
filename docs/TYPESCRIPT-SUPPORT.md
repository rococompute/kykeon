# TypeScript implementation status

The [plan](https://github.com/rococompute/kykeon/blob/typescript-projects-plan/docs/TYPESCRIPT-PROJECTS-PLAN.md)
defines the guest acceptance gates. The reference runs below were executed on
Linux ARM64. The Next.js fixture has passed in the Kykeon guest. The broader
TypeScript acceptance gates have the status listed below.

| Capability | Linux ARM64 reference | Kykeon guest |
| --- | --- | --- |
| Node 26.13.1 runtime | Async files, symlinks, timers, randomness, worker thread, child exit/output and Wasm probe | Same probe passed on Asahi HVT and macOS HVF |
| npm 11.20.0 and package scripts | Offline locked install, typecheck, build and test | Pending |
| TypeScript 6.0.3 JavaScript compiler | Typecheck, JS and declaration emission, type error with no output | Pending |
| TypeScript 7.0.2 native compiler | Same calculator checks via npm launcher and Linux ARM64 platform executable | Pending |
| Locked dependency | picocolors resolved through ESM and CommonJS, with an offline cache miss control | Pending |
| Fresh-VM restore, live agent and evaluator | Guest-only acceptance | Pending |
| Next.js 16.4.6 TypeScript App Router | Offline install, Webpack build, typecheck and HTTP smoke | Production build and HTTP smoke passed on Asahi HVT |
| General native addons, install hooks, bundlers and watchers | Outside the initial compatibility class | Pending |

## Linux baseline

- Fedora Asahi Remix 42, kernel `6.17.12-400.asahi.fc42.aarch64+16k`, 16 KiB
  host pages, GCC 15.2.1 and KVM API 12. The invoking account could open
  `/dev/kvm`.
- Kykeon baseline `19c926ac688bd0ef26d53a0065a14d75739c0951`, Soma baseline
  `e6f5e6c65f90435f3aef21ff41be1092b7cf5393`, Mirage overlay
  `46db5672beba23a8396263ac344439b470a53c76`.
- Solo5 `372bed5` failed `KVM_CREATE_VM(0)` with `EINVAL`. A direct ioctl
  check reported a 36-bit maximum IPA, and an explicit 36-bit VM succeeded.
  After the IPA fix, the standard 4 KiB ELF layout hit a segment-load error
  where the preceding segment's host protection covered part of the next
  segment. The [Solo5 experiment](https://github.com/rococompute/solo5/commit/d023ab8)
  selected the host-supported IPA and host-page-aligned ELF segments. Its
  `test_hello.hvt` and `test_user_memory.hvt` each exited 0 with a 128 MiB VM.
  The high-memory fixture then revealed that GNU ld evaluated the linker script
  before the wrappers defined the text-start symbol. The
  [linker fix](https://github.com/rococompute/solo5/commit/cfc186b) moved the
  symbol definition earlier. The fixture linked at `0x10000000` and executed
  instructions from three locations in its declared memory, exiting 0.
  These fixtures exercise Solo5 directly.
- The pre-existing Soma compiler lacked `project`. The published Soma
  baseline was built with OCaml 4.14.2, and the Linux HVT tools were installed
  in a separate OCaml 5.5.2 switch using the Mirage overlay and patched
  Solo5. Mirage configured the HVT target successfully.
- Two Kykeon builds using parallel Soma imports stopped when a newly compiled
  library was missing from a worker's directory listing. Serial import
  checking advanced beyond both failures. A targeted cold extraction of
  `kernel_descriptor_readiness_root.soma` also passed with the
  [Soma directory refresh patch](https://github.com/rococompute/soma/commit/3e804b266).
  A subsequent tmpfs build completed Soma generation. After declaring the
  `re` package in the image manifest, the refreshed 44-entry dependency
  lock linked the HVT image on Asahi.
- The Linux offline launcher attaches a local datagram socket to the tender
  and discards guest Ethernet frames. It reached Solo5's `test_net.hvt` guest
  main with no TAP setup. The smoke ended at its watchdog because the test
  waits for a network peer. The [HVT layout test](../test/hvt-layout/run.sh)
  also booted through `scripts/run.sh` with a 4 GiB VM. It exercised the
  Kykeon text address, guest memory region, offline network attachment and
  rootfs block read in a small Solo5 fixture. The Linux rootfs archive used
  pax format and numeric UID/GID 1000.

Reproduce the Solo5 smoke with the experiment revision, then run these commands
from its checkout.

```sh
./configure.sh
make -j2
timeout 8 tenders/hvt/solo5-hvt --mem=128 tests/test_hello/test_hello.hvt
timeout 8 tenders/hvt/solo5-hvt --mem=128 tests/test_user_memory/test_user_memory.hvt
timeout 8 tenders/hvt/solo5-hvt --mem=384 tests/test_user_memory_high/test_user_memory_high.hvt
```

## Asahi image build notes

Use the current Soma runtime and core, and an isolated Mirage switch with the
patched Solo5. For a Soma Dune build, set `ROCQLIB` to
`_build/install/default/lib/coq` under the Soma checkout. The image Makefile
accepts `SOMA` and `KYKEON_SWITCH`. `SOMA_PROOF_JOBS=0` checks imports serially.
Limit Dune concurrency with `DUNE_JOBS`.

Mirage configuration produces `mirage/agent-hvt.opam`. For the isolated Linux
switch, the default monorepo solver selected packages lacking Dune builds.
Providing the local opam repository mirrors and explicit platform variables
produced a 43-entry cross-build lock and fetched all 43 repositories. The
repository order below selects the Dune ports, then the Rococompute overlay,
then the standard package index.

```sh
opam_repository_root=$(opam var root)/repo
repos="[file://$opam_repository_root/opam-overlays,file://$opam_repository_root/kykeon-ts-overlay,file://$opam_repository_root/default]"
vars="[[opam-version,$(opam --version)],[os,linux],[arch,arm64],[os-family,fedora],[monorepo,opam-monorepo]]"
opam exec --switch "$linux_switch" -- opam monorepo lock \
  --require-cross-compile --build-only agent-hvt --ocaml-version 5.5.2 \
  --opam-repositories="$repos" --add-global-opam-vars="$vars" \
  -l "$run/agent-hvt.opam.locked"
opam exec --switch "$linux_switch" -- opam monorepo pull \
  -l "$run/agent-hvt.opam.locked" -r "$PWD"
```

Run those commands from the configured `unikernel` directory. On the Linux build host,
`kykeon-ts-overlay` is the local mirror of the pinned Rococompute Mirage
overlay. Keep build and staging directories off the small `/tmp` tmpfs.

## Host reference recipe

From Kykeon, run the reference suite in an isolated directory. Fetching the
toolchain and populating the npm cache require network access. The `npm ci`
checks themselves run offline with install hooks disabled.

```sh
run=$(mktemp -d)
timeout 90 scripts/fetch-typescript-toolchain.py "$run/toolchain"
timeout 60 scripts/test-typescript-reference.sh "$run/toolchain" "$run"
```

The [manifest](../scripts/typescript-toolchain.json) pins the distribution
archives and records their direct ELF dependencies. Guest packaging still needs
a pinned transitive libc and library closure and a versioned staging path.

## Standalone Node guest experiment

Use the [guest probe](../scripts/test-typescript-guest.py) with a Linux ARM64
sysroot. It reuses the ELF dependency resolver, records the exact files in the
rootfs, and checks the probe's success marker under a host watchdog. On Asahi
the local system root can serve as the sysroot for this experiment.

```sh
scripts/test-typescript-guest.py "$run/toolchain" / "$run" --stage-only
KYKEON_IMAGE=/path/to/agent.hvt KYKEON_HVT=/path/to/solo5-hvt \
  scripts/test-typescript-guest.py "$run/toolchain" / "$run"
```

The stage-only check produced the Node rootfs on the Linux build host. An empty sysroot
correctly failed while resolving the dynamic loader, and an altered executable
failed its SHA-256 check. The linked Asahi image ran `node --version` and the Node behavior probe
successfully. The Linux runner supplies a documentation-range address with no
gateway so Mirage can start on the offline tender without DHCP. Use `--version-only` to isolate initial process
startup from the runtime behavior probe.

## Next.js acceptance fixture

[`test/typescript/next`](../test/typescript/next) pins a TypeScript App Router
application with Next.js 16.4.6 and React 19.3.1. It builds with Webpack and
runs the real production server. The smoke test starts the server on an
ephemeral IPv4 loopback port, fetches the rendered page, and verifies that a
route handler echoes a fresh value supplied in the HTTP request. This checks
request-time behavior and uses no guest-facing host listener or uplink.

Use the pinned Node/npm to populate a cache in a disposable Linux ARM64
reference checkout. After the cache is populated, these commands exercise
the build and server with lifecycle scripts and Next.js telemetry disabled.

```sh
export NEXT_TELEMETRY_DISABLED=1
npm ci --offline --ignore-scripts --no-audit --fund=false
npm run build
npm run typecheck
npm test
```

The offline installation, build, type check and HTTP smoke passed on the
Linux ARM64 host. Kykeon still needs to execute the same build and test inside
the unikernel. Its current syscall dispatch returns `EOPNOTSUPP` for `listen`,
`accept` and `accept4`. The fixture needs guest-local TCP handling while the
tender continues to discard outbound Ethernet frames.

The guest runner can stage the locked dependency tree from a prepared npm
cache. Staging does an offline install without lifecycle scripts and records
the ELF closure for Node and the native dependencies. The guest command then
builds from source, type-checks and runs the HTTP smoke. The tar payload
contains neither host build output nor the npm cache.

```sh
KYKEON_IMAGE=/path/to/agent.hvt KYKEON_HVT=/path/to/solo5-hvt \
  scripts/test-typescript-guest.py "$run/toolchain" / "$run" \
  --next-cache "$npm_cache"
```

Use `--stage-only` with `--next-cache` to validate assembly without an image.
On the ARM64 host this produced a 499 MiB rootfs with the source and native
SWC module. The Linux launch uses the existing offline attachment.

The first Asahi HVT Next.js run loaded the staged rootfs and began executing
the real Next.js build. The tender terminated on a KVM translation fault
at guest PC `0xbf17e714`, before a completed build or HTTP response. A
bounded syscall trace reproduced the same PC. The unmodified Node probe
passed on the same image and tender.

The fault was traced to libuv's process-title update. It computed the size
of the title buffer from the first and last argument addresses, which Kykeon
had laid out in descending order. The Soma ELF stack now lays out the
argument and environment strings in ascending address order. The Node
process-title regression failed on the old image and passed after relinking.
The Next.js fixture then reached Webpack startup and stopped when glibc
could not map a segment of the native ARM64 SWC module.

The SWC trace showed glibc reserving about 89 MiB with `PROT_NONE` and
then overlaying that address with a fixed file mapping. The initial
reservation had been routed into the demand-paged high arena, which cannot
back a fixed file overlay. The Soma mapping policy now keeps medium-sized
loader reservations in the file-capable allocation range and retains the
high-arena path for explicit `MAP_NORESERVE` requests. Both policy branches
are checked by the Soma extraction.

With the relinked image, the Node probe still passed and the Next.js build
loaded native SWC and reached optimized Webpack compilation. Its build worker
then took a guest `SIGSEGV` in glibc `getenv`, reproducible with a bounded
trace. No production build or HTTP response has passed inside Kykeon yet.

On the same image, invoking `tsc --noEmit` directly passed for the Next.js
fixture. The guest runner exposes this check with `--next-cache "$npm_cache"
--next-typecheck`. A diagnostic run with `experimental.webpackBuildWorker`
disabled compiled successfully in the main Next.js process, then timed out
at Next.js's internal TypeScript phase. That initial diagnostic kept the default worker configuration for the
full guest smoke.

The guest runner supplies an explicit `127.0.0.1/32` TCP allow-list. The
offline tender still discards Ethernet frames, and there is no configured
gateway. Run the Node probe with `--loopback-only` to check that nonlocal
connections are denied, local TCP can echo bytes, and wildcard listeners
are rejected. The current image denies the nonlocal connection in its
guest egress policy and returns `ENOTSUP` on the loopback listener.

Two additional diagnostic configurations compiled with Webpack in the
guest. Moving the type check outside Next.js reached page-data collection,
where the guest watchdog expired. Switching to Next.js's experimental
thread-based workers still timed out in the internal TypeScript phase.
Neither diagnostic configuration is part of the fixture.

Use `--next-worker-probe` with `--next-cache` to isolate Next.js worker
execution from bundling. A simple request/reply passed with both worker modes.
When the worker launched a second Node process to run `tsc --showConfig`,
the guest's process worker reproduced the `getenv` fault before returning
a reply. This reproducer requires neither Webpack compilation nor native
SWC. The worker probe checks both process and thread modes and exits
successfully only after both replies have been verified.

The [fixed-address fork regression](../test/fork-environment/README.md)
reproduces the underlying environment corruption without Node. A nested
child's write to its own glibc `environ` is visible to the second executable
instance in Kykeon. The same program preserves both parents' environment
on Linux ARM64. The failure occurs on the stack-only fork fallback for
parents with private image remapping.

The Soma serialized fork fallback now also saves and restores the
private ELF window around the wait. The fixed-address regression exited
zero on the relinked Asahi image, and the nested Next.js worker probe
passed in both process and thread modes. The fallback still borrows the
parent's page table while the child runs, so these checks establish
restoration after the wait. The production Webpack run continued beyond
the earlier worker crash, emitted `pthread_getschedparam` errors, and
reached the 120-second watchdog. The syscall trace showed Node attempting
unimplemented `pwritev` on a compile-cache file. The same scheduler
messages appeared with the Node compile cache disabled.

Soma now dispatches ARM64 `pwritev` to the existing vector gather and
regular-file positioned write paths. A guest probe passed for multiple
vectors, an empty vector list, an invalid negative offset, and an
unchanged descriptor position. The relinked image also passed the fork
and nested worker probes. A 30-second Webpack rerun still reached the
watchdog with the scheduler errors.

A later syscall trace showed the parent could reap the Webpack worker but
deadlocked before its next `clone`, waiting on libuv's spawn read-write
lock. A fixed-address pthread probe reproduced the lost lock ownership.
Soma now applies `CLONE_CHILD_SETTID` in the child mapping once COW is
established. The serialized fallback restores the calling thread's TID
slot after the wait. The nested pthread probe and the environment probe
passed in the relinked Asahi guest.

The fixture runs Webpack inline on the single-CPU guest. Next.js still
runs its TypeScript and page-data workers, generates the static pages,
and emits the dynamic route. The first production smoke with this
configuration reached the server and returned `ENOTSUP` from the IPv4
loopback listener. The default process-based Webpack worker is still
under investigation.

The guest-local listener policy is checked in Soma. It admits only
`127.0.0.1`, checks the selected port against the allow-list, rejects port
collisions, and bounds the FIFO of pending connections by the listener
backlog. The extracted policy passed checks for port-range exhaustion
and the highest ephemeral port. The Node guest probe now also checks the
reported bound address, duplicate binds, connection refusal after
listener close, and rejection of wildcard and nonloopback listeners.
These checks cover the listener policy independently of socket dispatch.

The Soma loopback implementation now has a registry per kernel instance
and an in-memory duplex connection. The registry owns port reservations,
listener backlog, and pending endpoints. It returns the listener identity
when a connection is queued so the socket layer can notify epoll. Each
stream direction holds one pending write, preserves queued data across a
write shutdown, and wakes a blocked peer when the connection closes.
Native and bytecode checks exercised the extracted connection code.
These checks cover the extracted transport independently of Linux descriptors.

The Linux IPv4 stream `bind`, `listen`, and `getsockname` paths now
use that registry. The socket's existing final-descriptor close path
releases its port. The guest probe checks that closing one copy of a
duplicated descriptor preserves the reservation and closing the final
copy releases it. It also exercises an allow-list restricted to a
single ephemeral port.
With only `127.0.0.1:50001` permitted, an ephemeral bind selected port
50001 in the HVT guest. The allow-list is read when each operation runs,
after boot has installed the guest's policy.

Ephemeral binds rotate through 49152-65535 instead of always taking the
lowest free port: each scan starts after the previous ephemeral choice and
wraps, roughly as Linux does. With the lowest-free choice, a server that
closed while `fetch` (undici) still pooled kept-alive connections to it
handed its port straight to the next server, and the client's first request
to that server reused a dead connection and failed with `ECONNRESET`. Two
`node --test --test-isolation=none` files that each start a server, as the
Node calculator example does, hit this. `kernel_loopback.exp` proves the
scan start, the wrap and that a just-released port is not chosen next.

Linux IPv4 stream connect and accept now attach the in-memory endpoints
to guest descriptors. The listener signals EPOLLIN only when a connection
is queued. The Asahi HVT stream probe passed epoll, bidirectional I/O,
write shutdown, and refusal after close. The Node probe passed loopback
echo and confirmed that the guest denied nonlocal egress and rejected
wildcard and nonloopback listeners.

The production Next.js smoke builds and type-checks the app in the guest,
starts its production server on an ephemeral IPv4 loopback port, fetches
the rendered page, and verifies that the dynamic route echoes a fresh
request value. The guest runner uses Node's single-process test mode.
The isolated Node test-worker mode still hit a guest fault. The tested
socket subset includes nonblocking accept and write shutdown.

## Local loopback socket corrections

The bound-port reservation and established stream are now distinguished when
connecting. A client can bind a loopback source port before connecting, retains
that reservation across duplicated descriptors, and releases it on final close.
Accepted streams inherit the listener's local port independently of their peer
port. `getsockname` returns the loopback address for both connection endpoints.

Receive EOF no longer rejects writes in the opposite direction. The stream
backend still reports errors for its closed write direction. This corrects the
half-close case exposed by a bound Node client sending data with `socket.end()`.
The listener-state distinction and half-close send decision have mandatory Soma
proofs; the production outputs continue to come from the native Soma build graph.

Validation on the laptop (2026-11-29):

- The checked library/image-product builds and targeted Kernel, Loopback and
  Transport source-origin audits passed.
- The [socket contract](../test/loopback-socket-contract/README.md) passed against
  native macOS sockets and as a Linux ARM64 ELF inside the local Kykeon HVF guest.
  It covers simultaneous clients, explicit source binding, local/peer endpoint
  metadata, write-after-receive-EOF, duplicated descriptors and final-close cleanup.
- The strengthened Node loopback/isolation probe passed with an explicitly bound
  client and accepted-socket address checks. Nonlocal egress and wildcard/nonlocal
  listeners remained denied.
- The general Node runtime probe passed on the same image.
- Mapping, clone, syscall dispatch, routing initialization, ELF stack, ELF root
  and transport regressions passed in both native and bytecode modes. The frozen
  transport reference remains intact; its write branch is used for the intentional
  receive-EOF correction while preserving the original read-EOF state.

These checks used a disposable local build image. The installed image was not
replaced and changes were not synced to the Mac mini. The full Next.js build/HTTP
smoke was not rerun on the laptop; its Asahi evidence and worker/test-mode
restrictions above remain the recorded Next.js result.

## Copy-on-write fork for remapped images

Agent-launched Next.js builds in the chess market aborted with exit 134 after
page generation (`double free or corruption (!prev)`), while the same build
passed as a standalone guest command. Under an agent, the agent's own program
already holds 0x400000, so each `node` (fixed at 0x400000-0x71ad000) is
remapped privately. A parent with a private window forked on the serialized
fallback: the child ran on the parent's memory, and only the stack, window
and TID slot were restored afterwards. glibc's arena (in libc's data, outside
the window) kept the child's frees, and the parent's next `free` failed.

Such a parent now forks copy-on-write. `kernel_high_init.soma` copies the
window into frames the child owns before it runs, and builds a table that
maps the copy writable at the window's addresses and the rest of guest
memory read-only. `guest_memory.soma` translates the window instead of
paging it. `kernel_clone.soma` admits the fork, and the fallback remains for
a failed copy allocation. On the build before this change, a fixed-address
launcher at 0x400000 running `node /opt/kykeon/chess-check/verify.mjs && sh
scripts/check.sh` reproduced the abort: exit 134, `corrupted size vs.
prev_size while consolidating`. The same check passed three times with the
change: typecheck, tests, production build and HTTP smoke.
`test/fork-environment` probes `heap.c` and `probe.c` failed before the change
and passed with it; `rwlock.c` passed both times. The offline seven-agent
version matrix passed. The OCaml differential suite under `unikernel/lx/test`
did not build at the base commit, so it was not run; its references were
updated for the new fork path.
