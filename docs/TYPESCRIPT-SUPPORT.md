# TypeScript implementation status

The [plan](https://github.com/rococompute/kykeon/blob/typescript-projects-plan/docs/TYPESCRIPT-PROJECTS-PLAN.md)
defines the guest acceptance gates. The reference runs below were executed on
Linux ARM64. Kykeon TypeScript guest acceptance is pending.

| Capability | Linux ARM64 reference | Kykeon guest |
| --- | --- | --- |
| Node 26.13.1 runtime | Async files, symlinks, timers, randomness, worker thread, child exit/output and Wasm probe | Pending |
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
- The first Kykeon image build failed because the pre-existing Soma compiler
  lacks the `project` command. The local `soma-build` switch has OCaml 4.14.2,
  and `kykeon-host` has OCaml 5.5.2. The latter lacks the Linux HVT Mirage
  toolchain.
- The Linux offline launcher attaches a local datagram socket to the tender
  and discards guest Ethernet frames. It reached Solo5's `test_net.hvt` guest
  main with no TAP setup. The smoke ended at its watchdog because the test
  waits for a network peer. The Linux rootfs archive was checked for pax format
  inputs and numeric UID/GID 1000.

Reproduce the Solo5 smoke with the experiment revision, then run these commands
from its checkout.

```sh
./configure.sh
make -j2
timeout 8 tenders/hvt/solo5-hvt --mem=128 tests/test_hello/test_hello.hvt
timeout 8 tenders/hvt/solo5-hvt --mem=128 tests/test_user_memory/test_user_memory.hvt
timeout 8 tenders/hvt/solo5-hvt --mem=384 tests/test_user_memory_high/test_user_memory_high.hvt
```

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
failed its SHA-256 check. The Node guest launch
requires a built Kykeon image. Use `--version-only` to isolate initial process
startup from the runtime behavior probe.
