# TypeScript implementation status

The [plan](https://github.com/rococompute/kykeon/blob/typescript-projects-plan/docs/TYPESCRIPT-PROJECTS-PLAN.md)
defines the guest acceptance gates. The reference runs below were executed on
Linux ARM64. Kykeon TypeScript guest acceptance is pending.

| Capability | Linux ARM64 reference | Kykeon guest |
| --- | --- | --- |
| Node 26.13.1 runtime | Async files, symlinks, timers, randomness, worker thread, child exit/output and Wasm probe | Same probe passed on Asahi HVT |
| npm 11.20.0 and package scripts | Offline locked install, typecheck, build and test | Pending |
| TypeScript 6.0.3 JavaScript compiler | Typecheck, JS and declaration emission, type error with no output | Pending |
| TypeScript 7.0.2 native compiler | Same calculator checks via npm launcher and Linux ARM64 platform executable | Pending |
| Locked dependency | picocolors resolved through ESM and CommonJS, with an offline cache miss control | Pending |
| Fresh-VM restore, live agent and evaluator | Guest-only acceptance | Pending |
| Native addons, install hooks, bundlers and watchers | Outside the initial compatibility class | Pending |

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

Run those commands from the configured `unikernel` directory. On Zucc,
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

The stage-only check produced the Node rootfs on Zucc. An empty sysroot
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
at Next.js's internal TypeScript phase. The fixture keeps its default worker
configuration for the full guest smoke.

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
