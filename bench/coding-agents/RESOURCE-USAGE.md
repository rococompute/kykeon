# Coding-agent resource measurements on Apple Silicon

Seven pinned ARM64 coding CLIs each initialize a jj repository and complete twelve checked shell commands against a local model fixture. Measurements use the ordinary launchers on a 24 GiB Apple M4 Pro. The [workload and earlier results](README.md) and [Docker and Linux microVM setup](DOCKER-MICROVM.md) describe the fixtures and host.

## Retained configuration and measured results

The seven-agent, 48-command comparison gives the following win counts for Kykeon. Each cell counts CLIs with a lower per-CLI median. Docker uses a warm dedicated VM, and its whole-VM footprint includes the resident OS and engine. [Per-CLI results and Docker job accounting](#48-checked-commands-with-the-shell-byte-conversion-release)

| Compared with | Complete session | Final tool result | VM CPU | Peak host VM memory |
| --- | ---: | ---: | ---: | ---: |
| Apple Container | 7/7 | 7/7 | 7/7 | 7/7 |
| Warm Docker | 3/7 | 2/7 | 5/7 | 7/7 |
| QEMU-HVF Linux microVM | 3/7 | 3/7 | 6/7 | 7/7 |

The compact seven-agent installation used 3.374 GiB allocated, compared with 4.252 GiB for the ordinary Kykeon inventory, 4.353 GiB for Apple Container, 4.361 GiB for QEMU with image inputs and 6.258 GiB for the dedicated Docker installation. These are component inventories on APFS. [Installation accounting](#seven-agent-install-with-compressed-source-executables)

After that seven-agent comparison, direct staging reduced host preparation time, CPU and peak helper RSS for OpenCode, Pi and Prime. The launcher retains this change. The final OpenCode comparison below uses the updated launcher. The experimental allocator scan and trap-loop change remain benchmark patches. [Retained launcher change and final comparison](#direct-staging-of-opencode-pi-and-prime-at-launch) · [Allocator experiment](#allocator-scans-for-contiguous-ranges) · [Trap-loop experiment](#allocation-sites-in-the-guest-trap-loop)

The companion unikernel-browser measurements distinguish active footprint, retained resources after a session, and persistent disk caches. Here those correspond to VM peaks during tool cycles, private bytes in completed workspaces, and installed payloads, cached archives and Linux image stores.

## What occupies disk

The payload cache originally saved time by keeping the agent distribution in a reusable tar. Each new workspace still got a separate copy of jj and, for Codex, its code-mode helper. The launcher now puts those pinned helpers in the shared prefix as well. Fresh configuration, capability tokens and workspace contents remain outside that cache. The remaining tar entries stream directly into the clone. Custom root overlays keep their ordinary packing behavior.

| CLI | Earlier private MiB per workspace | New private MiB per workspace | New cached prefix MiB | Unpacked Linux root allocated MiB |
| --- | ---: | ---: | ---: | ---: |
| Codex | 97.75 | 0.047 | 374.34 | 551.00 |
| Claude | 31.32 | 0.047 | 370.81 | 547.48 |
| Grok | 29.30 | 0.062 | 198.13 | 372.80 |
| Muse | 29.09 | 0.062 | 427.16 | 605.81 |
| Pi | 32.11 | 3.094 | 153.73 | 329.12 |
| OpenCode | 32.01 | 2.766 | 231.83 | 406.50 |
| Prime | 36.07 | 5.922 | 504.11 | 699.16 |

One retained workspace for every agent went from 287.65 to 12.00 MiB private, saving 275.65 MiB. Building all seven caches costs an extra 273.22 MiB once. The net disk saving for the first complete set is about 2.4 MiB. The default run directory replaces the previous archive for the same agent. Savings accumulate when multiple independent workspaces retain archives. [Before](runtime-storage.jsonl) and [after](runtime-storage-shared.jsonl).

The installed pinned source payloads, helpers and corresponding sysroots occupy 2.04 GiB allocated, with shared inputs counted once. The new cache occupies 2.21 GiB and the Kykeon guest image is 38.65 MiB. The seven Linux root snapshots used by Apple Container and QEMU together occupy 3.43 GiB allocated. Their shared OCI store has 0.91 GiB of compressed layer contents counted once per digest. The Linux kernel is 14.07 MiB and each QEMU command-specific initramfs is about 1.17 MiB. Those inventories exclude build checkouts, toolchains, unrelated images and host service installations. [Installed input inventory](installed-disk.jsonl) and [image inventory](runtime-storage.jsonl).

APFS private bytes are the bytes immediately reclaimable when that particular file is unlinked. A clone may show hundreds of MiB allocated while owning only a few private blocks. Snapshots and surviving clones affect the private counter. The per-workspace measurements cover regular files and sample transient peaks every 10 ms. Absolute allocated file sizes on APFS can double-count shared extents. The Linux root images have 512 GiB logical capacity each.

The pinned Kykeon inputs, all seven caches and the guest image add up to about 4.28 GiB of allocated file sizes. The Linux root snapshots, compressed OCI layers and kernel add up to about 4.35 GiB. These sums cover the listed files only and are close enough that filesystem sharing and runtime support files matter to an installed-size comparison.

## Guest changes with measured effects

| Change | CLI | Median elapsed s, before → after | VM CPU s | VM peak footprint MiB |
| --- | --- | ---: | ---: | ---: |
| Avoid path splitting for non-proc files and unary character conversions | Grok | 0.675 → 0.591 | 0.327 → 0.227 | 254.1 → 253.8 |
| Same guest build | Prime | 2.905 → 2.732 | 2.039 → 1.805 | 461.3 → 460.2 |
| Read the interpreter path directly from its ELF segment | Prime | 2.732 → 2.655 | 1.830 → 1.760 | 460.3 → 428.8 |
| Skip whole-ASID invalidation when installing a previously invalid leaf mapping | OpenCode | 3.331 → 3.038 | 2.778 → 2.589 | 814.8 → 801.9 |
| Same page-mapping change | Claude | 1.502 → 1.397 | 1.086 → 1.004 | 623.1 → 622.8 |

Each trial shuffled old and new guest images within pairs and excluded the warm-up. The path comparison used the earlier guest image as its baseline, so regeneration of the checked build can also contribute. The ELF trial used five measured pairs, the other trials four. Prime's 27-byte interpreter path starts at offset 19,598,016. Reading only that interval avoids constructing a 19.6 MB prefix. The page-mapping change preserves invalidation on replacement, block splits and removal. [Path measurements](guest-path-ab.jsonl), [ELF measurements](elf-window-ab.jsonl), [page mapping measurements](leaf-map-ab.jsonl).

## Fresh turns on four runtimes

Five measured turns per CLI and runtime, following one warm-up per cell, produced 140 measured turns and 28 warm-ups. Runtime order was shuffled within each round. The guest image was SHA-256 `777affdfb037073becf03f7e1d7a48c94f2a845cda5c8c6ef9e4bc48ce7fa504`. Each cell lists **Kykeon / Apple Container / Docker / QEMU-HVF Linux**. [Raw measurements](four-runtime-shared.jsonl)

| CLI | Elapsed s | Host VM CPU s | Host VM peak physical footprint MiB |
| --- | ---: | ---: | ---: |
| codex | 1.15 / 2.05 / 5.83 / 6.12 | 0.39 / 0.80 / 0.53 / 0.81 | 464 / 516 / 4104 / 715 |
| claude | 1.45 / 2.18 / 0.97 / 1.00 | 1.08 / 1.28 / 0.95 / 1.01 | 620 / 646 / 4108 / 790 |
| grok | 0.61 / 2.04 / 0.45 / 0.38 | 0.24 / 0.78 / 0.44 / 0.43 | 254 / 435 / 4108 / 574 |
| muse | 1.15 / 2.24 / 5.49 / 5.73 | 0.62 / 1.19 / 1.00 / 1.20 | 541 / 616 / 4109 / 916 |
| pi | 0.85 / 1.99 / 0.56 / 0.53 | 0.44 / 0.88 / 0.54 / 0.56 | 255 / 426 / 4109 / 519 |
| opencode | 3.11 / 4.05 / 2.53 / 2.68 | 2.68 / 3.24 / 2.51 / 2.72 | 811 / 1076 / 4109 / 1054 |
| prime | 3.29 / 3.67 / 1.91 / 2.34 | 1.82 / 2.27 / 1.87 / 2.39 | 429 / 498 / 4109 / 677 |

Kykeon has the lowest median elapsed time, VM CPU and peak host footprint against Apple Container for every CLI here. Across the 35 matched Apple pairs, Kykeon finished sooner in 33 and used less VM CPU and peak host footprint in all 35. Against Docker and QEMU it has the lowest median total elapsed time on Codex and Muse. The other five finish sooner on both Linux baselines. Docker runs newly created containers on an already-resident engine. Its absolute VM footprint includes that engine and its filesystem cache. Docker job cgroups recorded peak memory of 16–552 MiB. The benchmark does not measure whole-host energy, real-model latency or simultaneous agents.

## Writable storage during a Linux turn

Apple figures sample private extents in the named container directory. QEMU figures sample a named qcow2 overlay backed by the same read-only Linux root, so its writes are observable. The normal QEMU command uses an automatically unlinked overlay. Docker figures use its own final writable-layer counter immediately before container removal. Those counters measure different stages and units of accounting. Every probe completed all twelve commands. [Disk probe data](linux-turn-storage.jsonl)

| CLI | Apple peak private MiB | QEMU peak private MiB | Docker final writable MiB |
| --- | ---: | ---: | ---: |
| codex | 4.20 | 11.94 | 3.50 |
| claude | 0.95 | 6.69 | 0.72 |
| grok | 2.59 | 2.88 | 1.91 |
| muse | 13.89 | 42.19 | 8.66 |
| pi | 0.60 | 4.75 | 0.50 |
| opencode | 30.34 | 9.94 | 0.91 |
| prime | 24.88 | 36.82 | 23.68 |

The dedicated Docker VM disk had 6.23 GiB allocated after image import and 6.26 GiB at the end. Docker reported 3.444 GB of images and zero remaining containers, volumes or build cache. The first disk sample was during VM provisioning. The difference between that sample and import includes provisioning activity. The disposable VM was then stopped and removed. [Host disk stages](docker-disk-stages.jsonl)

## Keeping four workspaces per agent

We kept four independent Kykeon workspaces for each CLI and measured their private regular-file bytes together before removing them. The 28 retained workspaces summed to 110.56 MiB private. This series shows the variability in the single-run figures above. For instance, the four Codex archives had 2.39–6.05 MiB private apiece. A separate three-run Grok check confirmed the run tar itself owned the variable blocks. [All 28 workspace measurements](retained-workspaces.jsonl)

| CLI | Private MiB for four workspaces combined |
| --- | ---: |
| codex | 16.39 |
| claude | 11.52 |
| grok | 14.10 |
| muse | 12.43 |
| pi | 17.59 |
| opencode | 14.25 |
| prime | 24.29 |

## Four cycles in one live CLI

Grok and Pi each completed 48 shell commands in one process. Each twelve-command cycle used a fresh workspace subdirectory. The fixture validated every result. Two measured sessions per runtime followed a warm-up. Values in the footprint column are the median of the highest samples during each cycle. Docker includes its resident engine. This is a short pilot, and a background checked source build overlapped part of it. [Session and per-cycle samples](sustained-four-runtime.jsonl)

| CLI | Runtime | Complete session s | VM peak MiB during cycles 1 / 2 / 3 / 4 |
| --- | --- | ---: | ---: |
| grok | kykeon | 0.83 | 253 / 255 / 256 / 257 |
| grok | apple | 4.20 | 434 / 435 / 437 / 437 |
| grok | docker | 0.77 | 4111 / 4111 / 4111 / 4111 |
| grok | microvm | 0.59 | 569 / 572 / 573 / 574 |
| pi | kykeon | 1.09 | 253 / 262 / 268 / 269 |
| pi | apple | 4.05 | 426 / 428 / 435 / 436 |
| pi | docker | 0.77 | 4111 / 4111 / 4111 / 4111 |
| pi | microvm | 0.76 | 518 / 524 / 528 / 530 |

## Reproduction

After preparing the engine, relay and local OCI snapshots as in the [Docker benchmark](DOCKER-MICROVM.md), run these commands serially on macOS. Output is newline-delimited JSON. `linux_storage.py` creates and removes disposable named Docker containers and temporary private QEMU overlays.

```sh
python3 compare_runtimes.py --modes kykeon,apple,docker,microvm -n 5 > four-runtime-local.jsonl
python3 summarize_turns.py four-runtime-local.jsonl --rounds 5
# For a kernel change, use two saved guest images and the same launcher.
python3 compare_launch.py --seed 2718 --baseline-image /path/to/before.hvt --image /path/to/after.hvt -n 5
# For a launcher or packer change, keep the guest and tender fixed.
python3 compare_launch.py --baseline-launcher /other/checkout/scripts/agent.sh -n 5
python3 measure_storage.py --copies 4
python3 linux_storage.py
python3 compare_runtimes.py --cycles 4 --modes kykeon,apple,docker,microvm -n 2 grok pi
```

## Launcher profile and retained changes

The four-runtime series exposed a variable Prime start. The first tool-bearing request took a median 3.12 s on Kykeon versus 2.84 s on Apple Container, even though Kykeon completed the turn sooner. Prime's host dependency resolver examined 8,481 files. Its warm index now checks file identities, sizes, mtimes and ctimes before skipping files previously found to have no ELF header. It rereads identified ELF headers and resolves libraries against the current sysroot. The 22 KiB index reduced the median warm dependency check from 138 to 93 ms over seven shuffled pairs. Every pair found the same twelve libraries. This change followed the four-runtime series. [Dependency measurements](prime-elf-index.jsonl)

Instrumentation on the checked launch path puts Grok's median packaging at 93 ms, broker check at 29 ms and toolchain setup at 25 ms. Prime spent 148 ms staging its profile and 175 ms packing. A second implementation for staging the suffix produced median complete times of 0.560 / 0.560 s on Grok, 0.858 / 0.848 s on Pi and 2.638 / 2.658 s on Prime. The original implementation was retained. A checked build overlapped these diagnostic trials. [Launcher phases](launcher-phases.jsonl), [suffix experiment](staged-suffix-ab.jsonl)

## Verification

The isolated native ELF header and loader tests and the bounded-read regressions passed. The tar loader passed 8,692 result/state/effect checks and five lifetime checks. The filesystem helper passed 112,521 comparisons. Its separate syscall stress test failed the same open/mutated-register case on both the older generated module and the candidate (case 76,435). The aggregate native Dune test target also had unresolved support modules in this checkout. The measured guest runs validated all tool results.

An experimental shell-byte conversion passed the checked build, 256 exhaustive byte comparisons and 7,280 differential lexer cases. The five-pair whole-image trial improved OpenCode's median from 3.946 to 3.693 s but worsened Claude from 2.087 to 2.494 s and Muse from 1.318 to 1.571 s. The source experiment was reverted and the measured guest image restored. [All seven paired series](shell-byte-ab.jsonl)

A final Prime confirmation used five fresh Kykeon/Apple pairs after one warm-up. With the retained guest and the dependency index, median elapsed was 2.716 / 3.678 s, first model request 2.546 / 2.945 s, VM CPU 1.871 / 2.434 s and peak host footprint 429.1 / 497.7 MiB. The dedicated Docker engine had been removed before this confirmation. The difference from the earlier four-runtime series includes host conditions as well as the launcher change. [Prime confirmation](prime-index-apple.jsonl)

The final production rebuild succeeded. Its ELF entry point, loadable segment contents, addresses, permissions and sizes match the four-runtime benchmark image exactly. All seven CLIs passed a fresh turn using the rebuilt image and retained launcher. [Final launch checks](final-guest-check.jsonl)

## Writing session files directly into the shared archive

The default launcher previously staged the dynamic layers into another tree before streaming them into the cloned archive. The direct writer validates the input layout and writes the launcher-owned regular files and directories into the archive. The ordinary packer handles custom workspace overlays, links and conflicting entries. Credentials remain private to each run. Inventory checks compared regular-file bytes, directory and file modes, uid and gid against the ordinary packer.

Five shuffled pairs per CLI followed one warm-up pair. The table shows medians on the same guest and tender. All 84 turns passed all twelve tool-output checks. [Paired launcher samples](direct-session-ab.jsonl)

| CLI | First VM sample ms, old → direct | Complete turn s, old → direct |
| --- | ---: | ---: |
| grok | 325 → 267 | 0.630 → 0.592 |
| pi | 369 → 309 | 0.867 → 0.793 |
| prime | 552 → 472 | 2.674 → 2.524 |
| claude | 315 → 265 | 1.394 → 1.339 |
| opencode | 370 → 301 | 3.028 → 2.950 |
| muse | 312 → 253 | 1.092 → 1.051 |
| codex | 327 → 278 | 1.019 → 0.988 |

In a separate suffix-only trial, median parent-plus-child CPU fell from 37.9 to 0.9 ms for the Grok fixture, 49.7 to 3.3 ms for Pi and 53.3 to 4.6 ms for Prime. The Pi and Prime fixtures included the real runtime libraries. Four retained workspaces per CLI totaled 69.0 MiB private in this series. APFS private allocation varied between series. Prime’s median peak allocated bytes above the final run-directory allocation fell from 11.45 to 5.73 MiB. [Suffix CPU](direct-session-packer.jsonl), [workspace storage](direct-session-storage.jsonl)

Against a freshly booted QEMU/HVF Linux microVM, Kykeon finished first for Codex and Muse. Kykeon had lower median host footprint on all seven and lower VM CPU on six, with only 5 ms difference on OpenCode. Grok finished in 0.499 s versus 0.350 s. For Grok, the median from first VM sample to first model request was 158 ms on Kykeon and 238 ms on QEMU, while time from launcher entry to first VM sample was 238 versus 15 ms. That locates the remaining Grok gap in host launch preparation. [Matched microVM series](direct-session-microvm.jsonl)

OpenCode returned an empty directory listing in Kykeon round two of the first microVM series. The fixture rejected the turn. The reported microVM medians use the five complete CLI groups from the first series and the complete repeated OpenCode group and Prime group. OpenCode then passed eight additional pairs across the direct and previous packers. The intermittent failure remains unexplained. [First attempt](direct-session-microvm-first.jsonl), [repeat](direct-session-microvm-retry.jsonl), [additional OpenCode checks](direct-session-opencode-check.jsonl)

## Installed executable compression on macOS

The Pi, OpenCode, Prime and jj installers can store large executables with transparent filesystem compression before publishing a fresh download. The installer keeps the compressed copy only after checking its mode, size, allocated blocks and SHA-256 against the verified original. Existing shared archive prefixes stay in their normal format. In a 16 MiB probe, appending configuration to a clone of a compressed archive caused the entire run file to become privately allocated.

| Managed input | Ordinary allocated MiB | Compressed allocated MiB |
| --- | ---: | ---: |
| Pi | 117.3 | 58.4 |
| OpenCode | 202.8 | 96.0 |
| Prime and its Python executable | 82.4 | 35.4 |
| jj | 29.0 | 12.0 |

The measured inputs for fresh managed installations went from 431.5 to 201.9 MiB allocated, saving 229.6 MiB. Temporary copies of all ten executables, including manually installed agents and the Codex helper, went from 1,684.5 to 811.1 MiB. Compression took 3.1 seconds in total, excluding verification. Every copy matched its source SHA-256. Those are per-file allocated bytes on this APFS volume. Existing files can share extents with other installations, which affects what their removal would reclaim. [Measurements by executable](source-compression.jsonl)

Two separate temporary installations were used to validate compressed sources. Each CLI initialized its own cache once and ran three additional shuffled pairs. All 32 turns passed every shell result. Grok exercised the compressed jj installation. Pi, OpenCode and Prime exercised their compacted agent binaries as well. The warm elapsed medians, ordinary / compact, were 0.800 / 0.816 s for Grok, 0.812 / 0.771 s for Pi, 2.937 / 2.958 s for OpenCode and 2.665 / 2.680 s for Prime. Each installation had only one cold launch per CLI. [Cold and warm launches](compressed-install-turns.jsonl). To check another executable on the same volume, run `python3 measure_compression.py /path/to/executable` from the benchmark directory.

## Runtime confirmation with the direct writer

The Apple and dedicated warm Docker comparison used five shuffled measured rounds per CLI following one warm-up. A second matched series paired Kykeon and QEMU/HVF. The two Kykeon columns give the contemporaneous baseline for each series.

| CLI | Kykeon s | Apple s | Docker s | Kykeon s, QEMU series | QEMU s |
| --- | ---: | ---: | ---: | ---: | ---: |
| codex | 0.974 | 1.987 | 5.856 | 1.095 | 5.791 |
| claude | 1.405 | 2.244 | 0.936 | 1.329 | 0.906 |
| grok | 0.551 | 1.975 | 0.461 | 0.499 | 0.350 |
| muse | 1.076 | 2.216 | 5.485 | 1.044 | 5.536 |
| pi | 0.780 | 1.899 | 0.555 | 0.734 | 0.470 |
| opencode | 3.050 | 3.995 | 2.498 | 2.825 | 2.451 |
| prime | 2.754 | 3.541 | 1.892 | 2.566 | 1.993 |

In all 35 Apple pairs Kykeon finished sooner, consumed less VM CPU and reached a lower peak host physical footprint. Against Docker it finished sooner in 11 pairs, used less VM CPU in 26 and had a lower absolute VM footprint in all 35. Per CLI, only Codex and Muse beat Docker or QEMU on median wall time. Docker occupied a dedicated resident VM, and the container-level median cgroup peaks ranged from 16.4 to 548.5 MiB. The disposable Docker VM was removed after the run. [Apple and Docker samples](direct-session-apple-docker.jsonl), [QEMU samples](direct-session-microvm.jsonl).


## Reusing the running broker and Linux libraries

The launcher now checks the existing broker PID and token-file argument with one host process lookup. A missing or mismatching broker goes through the existing locked startup helper. Ordinary single-line CLI arguments also avoid a separate quoting process. In five shuffled pairs per CLI after a warm-up pair, median time to the first VM sample fell for all seven. Complete turns improved by 18–58 ms for six. Prime moved from 2.513 to 2.532 s. All 84 turns passed the twelve tool-output checks. [Broker and argument handling samples](broker-launch-ab.jsonl)

The Pi, OpenCode and Prime launchers previously copied their resolved Linux libraries into every session and wrote those bytes into the private end of every archive. The packer now includes them in the fingerprinted shared prefix. The stager still checks the dependency closure each time. Standalone stages and project overlays keep their ordinary library copies.

| CLI | Linux library entries checked | Added to shared prefix MiB | Private run archive MiB, old → shared | First VM sample ms, old → shared | Complete turn s, old → shared |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pi | 9 | 3.04 | 4.26 → 1.43 | 241 → 234 | 0.685 → 0.684 |
| OpenCode | 6 | 2.72 | 6.47 → 1.32 | 251 → 234 | 2.817 → 2.812 |
| Prime | 12 | 5.69 | 6.03 → 0.63 | 429 → 400 | 2.493 → 2.509 |

Each variant had its own cache and five measured launches after a warm-up. The library contents, permissions and owners matched across the archived outputs. Private bytes are APFS per-file private extent measurements taken immediately after each completed turn. They can vary between clones. [Shared library timing and storage samples](library-prefix-ab.jsonl)

A fresh Kykeon/QEMU comparison after both changes used the same workload and five measured pairs after a warm-up. Kykeon used less peak host memory on all seven CLIs and less VM CPU on six. Only Codex and Muse finished sooner. [Matched QEMU samples](library-prefix-microvm.jsonl)

| CLI | Elapsed s, Kykeon / QEMU | VM CPU s, Kykeon / QEMU | Peak host MiB, Kykeon / QEMU |
| --- | ---: | ---: | ---: |
| codex | 0.946 / 5.782 | 0.380 / 0.577 | 464 / 726 |
| claude | 1.331 / 0.957 | 1.039 / 0.989 | 622 / 795 |
| grok | 0.513 / 0.405 | 0.244 / 0.442 | 254 / 576 |
| muse | 1.021 / 5.518 | 0.600 / 0.974 | 541 / 917 |
| pi | 0.741 / 0.528 | 0.434 / 0.546 | 256 / 522 |
| opencode | 2.807 / 2.536 | 2.515 / 2.580 | 814 / 1060 |
| prime | 2.460 / 2.043 | 1.775 / 2.113 | 429 / 677 |

With four separately launched archives retained per CLI, the 12 archives used **47.07 → 2.88 MiB** of private extents (pi 12.72 → 1.54 MiB, opencode 11.20 → 0.67 MiB, prime 23.16 → 0.67 MiB). The three reusable prefixes grew by a combined 11.45 MiB. All storage figures exclude the temporary baseline installations used for the comparison. During the original retained series, the baseline OpenCode launcher once returned '(no output)' for the grep step. The check rejected the turn. The complete Pi group was kept and the OpenCode and Prime groups were repeated. [Initial storage series](library-prefix-retained.jsonl), [repeated groups](library-prefix-retained-retry.jsonl).

Prime's warm dependency index still resolves shared-library paths for individual ELF executables and extensions. Reusing each lookup within a single staging process preserves a fresh sysroot check on the next launch. In ten measured shuffled pairs using the installed Prime payload, median staging CPU fell from 155.4 to 129.0 ms and elapsed time from 158.3 to 131.3 ms. All eleven pairs produced identical library manifests, including warm-up. [Isolated Prime staging measurements](prime-library-staging.jsonl).

Seven measured pairs per CLI after a warm-up also checked the full turn. Median elapsed times were prime 2.473 → 2.439 s, pi 0.719 → 0.742 s, opencode 2.860 → 2.761 s. All 48 turns returned the expected twelve outputs. [Whole-turn library lookup measurements](library-lookup-ab.jsonl).

## Four-runtime comparison with shared libraries

These runs include the broker, archive, and dependency lookup changes. Each CLI has one warm-up and five measured shuffled rounds on all four runtimes. All 168 turns passed every tool-output check. The freshly provisioned dedicated Docker Engine remained up between turns. [Four-runtime samples](library-final-four-runtime.jsonl)

| CLI | Kykeon s | Apple Container s | Docker s | QEMU/HVF s |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.911 | 1.866 | 5.811 | 5.867 |
| claude | 1.319 | 2.186 | 0.882 | 0.920 |
| grok | 0.493 | 2.036 | 0.442 | 0.401 |
| muse | 0.989 | 2.049 | 5.452 | 5.679 |
| pi | 0.727 | 1.899 | 0.530 | 0.494 |
| opencode | 2.892 | 3.642 | 2.438 | 2.473 |
| prime | 2.412 | 3.315 | 1.814 | 2.058 |

Docker and QEMU reached the first tool-bearing request sooner on all seven CLIs in this series. Codex and Muse spent 4.45–5.09 s after the last tool result on Linux, which accounts for most of Kykeon’s complete-turn advantage. OpenCode on Kykeon reached its first request in 2.103 s versus 1.668 s on Docker, then completed the tool phase in 0.595 s versus 0.687 s. Prime reached its first request in 2.136 s versus 1.651 s on Docker. [Phase samples](overlap-profile-four-runtime.jsonl)

Kykeon wins below count CLI medians, with individual matched-round wins in parentheses. Host footprint uses the peak sampled current footprint for every runtime. Docker includes its resident VM. The raw samples also contain its idle footprint and workload cgroup peaks.

| Compared with | Elapsed | VM CPU | Peak host footprint |
| --- | ---: | ---: | ---: |
| apple | 7/7 (35/35) | 7/7 (35/35) | 7/7 (35/35) |
| docker | 2/7 (10/35) | 5/7 (25/35) | 7/7 (35/35) |
| microvm | 2/7 (11/35) | 5/7 (27/35) | 7/7 (35/35) |

## Combining jj setup with archive packing

Every default launch used a separate Python interpreter to check the pinned jj manifest and ELF magic, followed by shell commands to create the same config and editor. The archive packer now performs the check in its existing interpreter and writes the two private files in the original overlay order. The fresh and previous files matched byte-for-byte, including their modes. The ordinary standalone payload check and the optional behavior when jj is absent remain available.

All 84 fresh launches passed the twelve tool-output checks. The comparison used the same guest, tender and cache, with five randomized pairs per CLI after a warm-up. [Paired jj staging samples](combined-jj-ab.jsonl)

| CLI | First VM sample ms, old → combined | Complete turn s, old → combined |
| --- | ---: | ---: |
| codex | 210 → 187 | 0.938 → 0.865 |
| claude | 204 → 171 | 1.296 → 1.253 |
| grok | 186 → 155 | 0.466 → 0.445 |
| muse | 205 → 157 | 0.995 → 0.939 |
| pi | 240 → 205 | 0.729 → 0.678 |
| opencode | 233 → 183 | 2.825 → 2.803 |
| prime | 367 → 350 | 2.455 → 2.404 |

The closest elapsed-time comparison was Grok. After the combined jj change, one warm-up and seven measured rounds per runtime again checked all twelve tool outputs. [Grok four-runtime confirmation](combined-jj-grok-four-runtime.jsonl).

| Runtime | Elapsed s | First model request s | VM CPU s | Peak sampled host footprint MiB |
| --- | ---: | ---: | ---: | ---: |
| kykeon | 0.466 | 0.339 | 0.231 | 254 |
| apple | 1.892 | 1.063 | 0.682 | 435 |
| docker | 0.435 | 0.252 | 0.417 | 4101 |
| microvm | 0.362 | 0.260 | 0.402 | 575 |

The dedicated Docker VM disk occupied 6.18 GiB allocated after image import and 6.26 GiB after the workloads. [Docker VM disk samples](library-docker-disk.jsonl).

## Overlapping host preparation

The original launcher waited for the archive and broker before selecting the toolchain. A direct probe of 20 warm opam environment lookups on this host took a median 12.1 ms. The launcher now builds the archive and registers its token in a child process with the original host environment while the parent selects the toolchain and prepares the VM arguments. Boot waits for both. Archive failure stops launch and removes the private stage.

The first overlap experiment waited immediately after toolchain selection. All 112 launches passed the twelve output checks. The table excludes one warm-up pair and uses seven measured pairs per CLI. [Paired overlap samples](overlap-launch-ab.jsonl)

| CLI | First VM sample ms, old → new | Elapsed s, old → new |
| --- | ---: | ---: |
| grok | 164 → 135 | 0.435 → 0.414 |
| pi | 187 → 162 | 0.669 → 0.642 |
| claude | 161 → 137 | 1.234 → 1.218 |
| opencode | 186 → 161 | 2.786 → 2.733 |
| prime | 335 → 310 | 2.346 → 2.318 |
| muse | 166 → 138 | 0.949 → 0.922 |
| codex | 183 → 163 | 0.872 → 0.844 |

A separate timing trace with this first implementation placed median Grok toolchain completion at 43 ms after shell entry, archive completion at 61 ms, and exec of vmnet at 84 ms. Pi completed its profile at 49 ms and its archive at 97 ms. [Phase samples](overlap-launch-phases.jsonl)

Moving the wait immediately before boot let terminal, network and argument preparation overlap as well. Nine measured pairs followed one warm-up for each CLI. All 60 turns passed. Grok reached the VM sooner, but its median complete turn was 17 ms slower in this series. It finished sooner in seven of the nine individual pairs. [Late wait samples](late-wait-ab.jsonl)

| CLI | First VM sample ms, old → new | Elapsed s, old → new |
| --- | ---: | ---: |
| grok | 143 → 119 | 0.408 → 0.425 |
| pi | 161 → 158 | 0.635 → 0.617 |
| prime | 310 → 290 | 2.337 → 2.322 |

## Staging managed profiles inside the packer

Pi, OpenCode, and Prime previously started a Python interpreter for the CLI's staging routine, then started another for the archive. The packer now calls the same profile entry point directly. Standalone payload staging remains available. The normal merged overlay and the cached distribution use their original layer order. The capability is removed from the packer's environment after profile staging.

All 48 launches passed the twelve tool-output checks. Seven measured pairs per CLI followed a warm-up. [Paired profile staging samples](combined-profile-ab.jsonl)

| CLI | First VM sample ms, old → new | Elapsed s, old → new |
| --- | ---: | ---: |
| pi | 164 → 119 | 0.637 → 0.603 |
| opencode | 138 → 113 | 2.655 → 2.593 |
| prime | 301 → 249 | 2.208 → 2.177 |

## Four-runtime comparison with overlapping preparation

These runs include overlapping host preparation, the late wait, and combined profile staging. They use the same guest image as the previous four-runtime series. Each CLI has one warm-up and five measured shuffled rounds on all four runtimes. All 168 turns passed every tool-output check. The freshly provisioned dedicated Docker Engine remained up between turns. [Four-runtime samples](overlap-profile-four-runtime.jsonl)

| CLI | Kykeon s | Apple Container s | Docker s | QEMU/HVF s |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.846 | 1.865 | 5.792 | 5.759 |
| claude | 1.234 | 2.355 | 0.916 | 0.949 |
| grok | 0.420 | 1.855 | 0.440 | 0.369 |
| muse | 0.892 | 1.976 | 5.454 | 5.515 |
| pi | 0.608 | 1.828 | 0.536 | 0.514 |
| opencode | 2.739 | 3.769 | 2.453 | 2.528 |
| prime | 2.294 | 3.315 | 1.821 | 2.065 |

Docker and QEMU reached the first tool-bearing request sooner on all seven CLIs in this series. Codex and Muse spent 4.45–5.09 s after the last tool result on Linux, which accounts for most of Kykeon’s complete-turn advantage. OpenCode on Kykeon reached its first request in 2.103 s versus 1.668 s on Docker, then completed the tool phase in 0.595 s versus 0.687 s. Prime reached its first request in 2.136 s versus 1.651 s on Docker. [Phase samples](overlap-profile-four-runtime.jsonl)

Kykeon wins below count CLI medians, with individual matched-round wins in parentheses. Host footprint uses the peak sampled current footprint for every runtime. Docker includes its resident VM. The raw samples also contain its idle footprint and workload cgroup peaks.

| Compared with | Elapsed | VM CPU | Peak host footprint |
| --- | ---: | ---: | ---: |
| apple | 7/7 (35/35) | 7/7 (35/35) | 7/7 (35/35) |
| docker | 3/7 (15/35) | 5/7 (25/35) | 7/7 (35/35) |
| microvm | 2/7 (10/35) | 6/7 (31/35) | 7/7 (35/35) |


In a separate fifteen-round check, Grok took **0.410 s on Kykeon, 0.404 s on Docker, and 0.365 s on QEMU**. Kykeon beat Docker in 7/15 pairs, following 5/5 in the first series. The Grok result against Docker is close enough to change order across these runs. Pi took 0.576 / 0.503 / 0.460 s and finished behind both in every pair. [Close comparisons](overlap-close-runtimes.jsonl)

## Host preparation CPU and memory

These host-only launches stop immediately before exec of the VM network helper. Each still builds a real disk, checks the broker identity and publishes a fresh token. A dummy process stands in for the already-running broker. The baseline uses sequential preparation and the older separate profile stagers. The updated launcher overlaps preparation and calls managed profiles in the packer. Seven shuffled measured pairs per CLI followed a warm-up. CPU is the child process tree's user plus system CPU from wait4. Maximum RSS is the maximum reported by wait4, not a sum of simultaneously resident processes. [Host preparation resource samples](overlap-host-resources.jsonl)

| CLI | Host preparation ms, old → new | Host preparation CPU ms, old → new | Maximum RSS MiB, old → new |
| --- | ---: | ---: | ---: |
| codex | 106 → 73 | 95 → 96 | 22.9 → 23.0 |
| claude | 110 → 78 | 99 → 101 | 23.0 → 23.0 |
| grok | 105 → 72 | 95 → 97 | 23.0 → 23.0 |
| muse | 104 → 72 | 95 → 97 | 23.0 → 23.0 |
| pi | 139 → 78 | 127 → 103 | 23.0 → 25.7 |
| opencode | 134 → 73 | 122 → 98 | 23.0 → 25.6 |
| prime | 269 → 201 | 255 → 219 | 32.8 → 33.0 |

## Browser page-table experiment on coding agents

The browser experiment retains the last two final-level page tables visited by its software walker. The candidate applies the same lookup to this guest and clears both entries when the address space is freed. The checked-in browser differential harness was adapted to the coding guest walker. It passed 200,000 mixed operations including address-space recycling and block splitting, also under LLVM AddressSanitizer and UndefinedBehaviorSanitizer. [Browser experiment](../browser-startup-phases/README.md#caching-both-sides-of-a-forks-page-table-walk)

Both experimental images were freshly linked from the same generated OCaml files with the same compiler options. The initial direct-build control has larger generated Shell and Kernel code than the installed guest used in the four-runtime comparison. All 112 turns passed. Seven measured pairs followed a warm-up. [Paired coding-agent samples](two-leaf-agent-ab.jsonl)

| CLI | Complete turn s, control → candidate | VM CPU s, control → candidate | Peak host MiB, control → candidate | Faster candidate pairs |
| --- | ---: | ---: | ---: | ---: |
| opencode | 2.698 → 2.678 | 2.522 → 2.500 | 819.0 → 816.6 | 5/7 |
| prime | 2.281 → 2.280 | 1.752 → 1.762 | 429.7 → 429.8 | 5/7 |
| claude | 1.222 → 1.215 | 1.026 → 1.023 | 624.2 → 624.7 | 5/7 |
| pi | 0.609 → 0.598 | 0.421 → 0.422 | 256.5 → 256.9 | 5/7 |
| grok | 0.407 → 0.396 | 0.231 → 0.229 | 254.8 → 254.7 | 7/7 |
| muse | 0.918 → 0.910 | 0.592 → 0.590 | 541.2 → 541.3 | 5/7 |
| codex | 0.831 → 0.823 | 0.366 → 0.362 | 464.1 → 465.3 | 7/7 |

A second series used the normal checked build. Its five ELF loadable segments reproduced the installed control byte for byte. With a different shuffle seed and the CLI order reversed, all 112 turns passed. The candidate won 34 of 49 elapsed-time pairs. Six medians improved by 4–13 ms, but OpenCode took 13 ms longer, used 12 ms more VM CPU and peaked 1.5 MiB higher. Four of seven VM CPU medians rose. We kept the original walker because the speed benefit was small and the resource improvements did not repeat. The source and installed guest were verified against the control after the experiment. [Checked samples](two-leaf-checked-ab.jsonl) · [Candidate patch](two-leaf-coding.patch)

| CLI | Complete turn s, control → candidate | VM CPU s, control → candidate | Peak host MiB, control → candidate | Faster candidate pairs |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.793 → 0.781 | 0.340 → 0.339 | 463.6 → 463.8 | 6/7 |
| muse | 0.874 → 0.870 | 0.550 → 0.561 | 540.8 → 540.3 | 4/7 |
| grok | 0.395 → 0.382 | 0.221 → 0.214 | 254.0 → 253.9 | 5/7 |
| pi | 0.568 → 0.561 | 0.386 → 0.384 | 255.6 → 256.0 | 6/7 |
| claude | 1.172 → 1.167 | 0.983 → 0.989 | 624.3 → 623.0 | 6/7 |
| prime | 2.172 → 2.164 | 1.654 → 1.655 | 429.1 → 429.6 | 5/7 |
| opencode | 2.500 → 2.513 | 2.330 → 2.342 | 815.5 → 817.0 | 2/7 |

## Before the first model request

Three sampled turns per CLI passed output validation. On Prime, 740 of 2,308 kernel samples before the first model request landed in memcpy called by the OCaml bigstring-to-string conversion. That is 32% of kernel samples and 10% of all 7,290 samples in that phase. On OpenCode, the agent accounted for 6,171 of 7,416 startup samples (83%). These profiles suggest different targets for the two CLIs. Sampling changes execution time, so the timing comparison above uses separate runs. [Phase profiles](agent-phase-pc.jsonl)

One earlier instrumented OpenCode turn returned an empty result for a shell command that should have printed two lines. A dedicated repeat checked 576 command results on Kykeon and 576 on QEMU. Every result matched. The intermittent failure remains unexplained. [Initial profiles](agent-phase-pc-first.jsonl) · [Output checks](opencode-output-reliability.jsonl)

## Prime archive reads

An instrumented guest logged the offset and size of each conversion of a root-disk slice to a string. Matching the offsets against the actual run tar showed that Prime read 9,472 archive headers, totalling 4.625 MiB, out of 4.807 MiB converted. Pi read 275 headers and OpenCode read 38. Each session completed all twelve shell commands. Wall times below come from separate guests with logging disabled. [Root slices](root-slice-diagnostics.jsonl)

The candidates buffered in-range 512-byte reads of the immutable root through the existing Solo5 block hypercall. Other lengths and tenders without the streaming feature used the ordinary copy. Each cell is the median of five shuffled measured rounds after warm-up. [Window measurements](header-window-trial.jsonl)

| CLI | Complete seconds, direct / 16 KiB / 64 KiB | VM CPU seconds, same order | Peak host MiB, same order |
| --- | ---: | ---: | ---: |
| Prime | 2.270 / 2.252 / 2.215 | 1.737 / 1.729 / 1.726 | 428.9 / 429.8 / 429.3 |
| Pi | 0.610 / 0.605 / 0.611 | 0.419 / 0.412 / 0.418 | 256.5 / 256.5 / 256.2 |
| OpenCode | 2.657 / 2.663 / 2.668 | 2.480 / 2.483 / 2.480 | 817.8 / 818.2 / 818.3 |

Seven additional Prime rounds tested exact 512-byte transfers against the direct mapping and 64 KiB window. Complete turns took 2.238, 2.234 and 2.190 seconds respectively. The 64 KiB window reached the first request sooner in all seven pairs. Its 1,662 fills would request 103.875 MiB to serve the headers, and it showed no repeatable peak-memory improvement. These are requested bytes, which can be served by the host filesystem cache. We kept the direct reader. [Confirmation](header-size-confirmation.jsonl) · [Read volume at the observed offsets](header-read-volume.jsonl)

## Host ELF dependency reads

The host scanner now reads only the part of the ELF dynamic string table starting at the earliest library or search-path reference. Across all inspected binaries, both versions returned exactly the same interpreter, dependency names, search paths and resolved library inventory. The instrumented file reads measure bytes returned to the process. [Byte counts](elf-dynstr-bytes.jsonl)

| CLI | Dynamic string table bytes, old → new | Distinct ELF paths | Resolved libraries |
| --- | ---: | ---: | ---: |
| Prime | 2,174,214 → 18,073 | 222 | 12 |
| Pi | 89,569 → 1,070 | 10 | 9 |
| OpenCode | 69,430 → 752 | 6 | 6 |

An initial change confined to splitting an already-read table saved little time and still read the complete table. [Initial trial](elf-string-range-ab.jsonl)

Eleven measured pairs in separate child processes followed one warm-up per CLI. Peak host RSS fell by 0.36 MiB for Prime, 0.13 MiB for Pi and 0.10 MiB for OpenCode. Dependency-check elapsed medians changed by less than one millisecond in either direction. [Resolver measurements](elf-dynstr-tail-ab.jsonl)

## Fewer launcher subprocesses

On an ordinary headless launch, the shell now skips redundant directory creation and empty key escaping and assembles guest options with shell builtins. When exactly one Grok or Muse binary matches, the launcher uses it directly. Multiple installed versions still go through version sorting. When TERM is absent the launcher uses the same fallback dimensions.

The host-only test created a new archive and token for each run, ending immediately before VM exec. Eleven measured randomized pairs followed a warm-up per CLI. The full-turn test used seven measured pairs and the same installed guest. All 112 full launches passed the twelve shell checks. Both launcher variants used the updated ELF reader. [Host-only samples](launcher-process-resources.jsonl) · [Complete turns](launcher-process-turns.jsonl)

| CLI | Host preparation ms, old → new | Host process-tree CPU ms | Peak helper RSS MiB | Complete turn s |
| --- | ---: | ---: | ---: | ---: |
| codex | 73.0 → 69.9 | 97.7 → 92.9 | 23.0 → 23.0 | 0.790 → 0.794 |
| claude | 79.0 → 75.4 | 103.0 → 97.2 | 23.1 → 23.0 | 1.103 → 1.108 |
| grok | 73.0 → 67.9 | 98.6 → 89.8 | 23.0 → 23.0 | 0.376 → 0.374 |
| muse | 72.3 → 67.9 | 98.1 → 89.9 | 23.0 → 23.0 | 0.877 → 0.876 |
| pi | 78.2 → 75.3 | 102.5 → 98.2 | 25.7 → 25.7 | 0.567 → 0.566 |
| opencode | 74.0 → 71.3 | 99.5 → 94.5 | 25.6 → 25.7 | 2.573 → 2.583 |
| prime | 195.8 → 193.2 | 218.4 → 212.1 | 32.9 → 32.9 | 2.265 → 2.266 |

A separate output-checked Prime trace confirmed all twenty CPython execs still occur before the first tool-bearing model request with this launcher. One checks the REPL interface, eighteen probe imports (including NumPy, SciPy and pandas), and one starts the module. The twelve recorded shell execs occurred after that first request. Only executable names, module/function names and phase counts were retained. [Exec counts](prime-exec-phases.jsonl) · [Import probes](prime-exec-imports.jsonl)

## Updated four-runtime launch results

The production launcher and ELF reader completed 168 fresh turns with every command output checked. Each median excludes its warm-up and uses five shuffled measured rounds. Docker includes its resident VM in absolute peak host memory. [Complete results](launcher-process-four-runtime.jsonl)

| CLI | Kykeon s | Apple Container s | Docker s | Linux microVM s |
| --- | ---: | ---: | ---: | ---: |
| grok | 0.389 | 1.891 | 0.410 | 0.358 |
| pi | 0.588 | 1.797 | 0.532 | 0.490 |
| claude | 1.171 | 2.135 | 0.862 | 0.892 |
| opencode | 2.696 | 3.668 | 2.395 | 2.513 |
| prime | 2.235 | 3.263 | 1.775 | 2.030 |
| codex | 0.816 | 2.605 | 5.790 | 5.755 |
| muse | 0.899 | 2.040 | 5.469 | 5.554 |

Kykeon wins by CLI median below, with matched-round wins in parentheses.

| Compared with | Complete elapsed | VM CPU | Peak host footprint |
| --- | ---: | ---: | ---: |
| apple | 7/7 (35/35) | 7/7 (35/35) | 7/7 (35/35) |
| docker | 3/7 (14/35) | 5/7 (25/35) | 7/7 (35/35) |
| microvm | 2/7 (10/35) | 6/7 (28/35) | 7/7 (35/35) |

## Matched precompiled Python on all four runtimes

Both Linux images had identical file-content digests for the non-bytecode files under /opt/prime. The 741 compiled files were checked against the matched Linux image by SHA-256 before cloning the same bytes into the Kykeon payload. Docker’s imported layer IDs matched Apple Container, and QEMU booted the corresponding Apple root snapshot. The installed compiler was the pinned Linux CPython 3.11.18 used in the earlier matching study. All 48 turns passed the twelve output checks. The order of all eight runtime and payload combinations was shuffled in each round. Medians exclude one warm-up per combination. [Four-runtime bytecode results](prime-bytecode-four-runtime.jsonl)

| Runtime | Complete turn s, pinned → precompiled | VM CPU s | Peak VM footprint MiB |
| --- | ---: | ---: | ---: |
| kykeon | 2.549 → 2.291 | 1.711 → 0.973 | 429.6 → 400.1 |
| apple | 3.357 → 2.504 | 2.065 → 1.210 | 497.5 → 481.8 |
| docker | 1.879 → 0.934 | 1.817 → 0.917 | 4110.2 → 4110.2 |
| microvm | 2.227 → 1.205 | 2.337 → 1.256 | 679.2 → 648.0 |

The extra bytecode files contain 20.66 MiB. The reusable Kykeon tar grew by 21.21 MiB and the summed compressed OCI layer sizes grew by 7.62 MiB. Kykeon’s first VM observation on the precompiled payload ranged from 0.408 to 1.980 s in measured rounds. The pinned and precompiled variants shared a run directory, had distinct prefix caches, and the precompiled distribution was an APFS clone in a temporary directory. Those host-side differences affect the complete-turn comparison. VM CPU fell by 0.738 s and peak host footprint by 29.5 MiB. All runtimes benefited from precompilation. [Storage inventory](prime-bytecode-disk.json)

Eight additional paired Kykeon rounds kept each payload in its own run directory on the workspace volume. Neither prefix inode nor modification time changed after warm-up. The complete turn took **2.163 → 1.649 s**, VM CPU **1.652 → 0.890 s**, and peak footprint **428.900 → 399.947 MiB**. The precompiled payload finished earlier in all eight pairs. This comparison isolates the Kykeon effect after cleanup of the dedicated Docker VM. [Independent workspace confirmation](prime-bytecode-isolated.jsonl)

## Sharing the Prime payload scan

Prime’s dependency resolver and archive packer previously walked the pinned payload separately. On a cached launch the archive walk now supplies the resolver with eligible guest filenames and the same metadata signature used to check the reusable prefix. Directory symlinks still contribute their contents to the archive fingerprint, while the ELF scan considers symlinks to files. A cold archive rebuild checks the source and helpers again before publishing. Standalone checks continue to discover their own inputs.

The successful Python package-version check is cached separately using the payload signature and the complete set of required versions. A changed requirement or payload reruns validation. Executable checks, sysroot resolution and per-run credentials still run each time. The stamp is 64 bytes and occupied 4 KiB on APFS. The leaner filename inventory replaced a first prototype which retained both host and guest path strings. [First host trial](prime-one-walk-host-first.jsonl) · [First complete-turn trial](prime-one-walk-turns-first.jsonl)

Fifteen measured pairs and one warm-up per host preparation comparison. Fresh archive contents were produced each time. Both variants used the same prefix inode and size throughout the measured rounds. The baseline fixture initially lacked jj and was rejected by the output check. Its helper path was corrected before the reported measurements. Complete-turn comparisons used separate shuffled runs with all twelve tool results checked.

| Change | Host preparation ms | Host process-tree CPU ms | Maximum host helper RSS MiB | Complete turn s | Earlier turns |
| --- | ---: | ---: | ---: | ---: | ---: |
| Shared scan | 209.0 → 168.7 | 226.2 → 187.5 | 32.7 → 31.4 | 2.208 → 2.178 | 9/11 |
| Package-validation stamp after sharing the scan | 168.7 → 151.4 | 185.6 → 168.4 | 31.5 → 27.2 | 2.166 → 2.155 | 7/9 |
| Both changes vs previous launcher | 207.9 → 151.2 | 225.5 → 168.0 | 32.9 → 27.2 | 2.164 → 2.109 | 9/9 |

[Shared scan host samples](prime-one-walk-host.jsonl) · [Shared scan turns](prime-one-walk-turns.jsonl) · [Intermediate three-runtime check](prime-one-walk-runtimes.jsonl) · [Stamp host samples](prime-metadata-host.jsonl) · [Stamp turns](prime-metadata-turns.jsonl) · [Combined host samples](prime-scan-combined-host.jsonl) · [Combined turns](prime-scan-combined-turns.jsonl)

The final changes were exercised in a fresh four-runtime comparison for the three managed profiles. All 72 turns passed. Each CLI has one warm-up and five measured rounds per runtime. The other four CLIs use the preceding seven-CLI comparison. Cells follow the order **Kykeon / Apple Container / Docker / QEMU-HVF Linux**. [Four-runtime follow-up](prime-scan-four-runtime.jsonl)

| CLI | Complete turn s | VM CPU s | Peak VM host footprint MiB |
| --- | ---: | ---: | ---: |
| prime | 2.276 / 3.290 / 1.799 / 2.058 | 1.702 / 2.065 / 1.782 / 2.154 | 429 / 498 / 4002 / 679 |
| pi | 0.571 / 1.752 / 0.509 / 0.469 | 0.388 / 0.733 / 0.489 / 0.483 | 256 / 427 / 4003 / 520 |
| opencode | 2.572 / 3.595 / 2.293 / 2.370 | 2.371 / 2.818 / 2.275 / 2.404 | 819 / 1002 / 4067 / 1056 |

## Clock result stores in OpenCode and Claude

The candidate replaced the intermediate two-element ABI write list for a clock result with the same two guest stores, in order, using the same signed division and remainder. The unmodified control reproduced the installed ELF loadable segments. A static ARM64 probe performed 100,000 direct system calls per measurement, three repeats per boot and nine measured boot pairs after warm-up. The median getpid, monotonic-clock and realtime-clock times in milliseconds were 41.63 → 41.66, 45.69 → 44.70, 131.20 → 130.06, respectively. [Clock probe](timespec-direct-micro.jsonl)

| CLI | Complete turn s, control → candidate | VM CPU s | Peak host footprint MiB | Faster candidate pairs |
| --- | ---: | ---: | ---: | ---: |
| opencode | 2.575 → 2.592 | 2.396 → 2.426 | 817.2 → 819.9 | 4/7 |
| claude | 1.121 → 1.124 | 0.944 → 0.943 | 624.8 → 623.8 | 3/7 |

All 32 complete real-agent turns passed their output checks. The prototype was discarded. The microbenchmark gain was about one millisecond per 100,000 monotonic reads, and OpenCode used more CPU and elapsed time with the candidate. [Paired agent measurements](timespec-direct-turns.jsonl)

## Time to the first checked shell result

All seven real CLIs used the same local model fixture, initialized a jj workspace and completed twelve verified shell commands. Each CLI and runtime had one warm-up plus five measured rounds in shuffled runtime order. First result runs from host launch until the fixture receives the checked output of mkdir, printf and cat. First command measures the interval from the first tool-bearing request to that result, including fixture transport. Each cell is a median, in the order **Kykeon / Apple Container / Docker / QEMU-HVF Linux**. [168 raw turns](first-tool-four-runtime.jsonl)

| CLI | Launch to first result s | First command ms | Complete turn s | VM CPU s | Peak sampled host VM footprint MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| grok | 0.292 / 1.110 / 0.250 / 0.273 | 6 / 65 / 8 / 8 | 0.404 / 1.873 / 0.415 / 0.366 | 0.225 / 0.658 / 0.396 / 0.415 | 254 / 435 / 4085 / 575 |
| pi | 0.492 / 1.068 / 0.408 / 0.423 | 13 / 12 / 9 / 10 | 0.590 / 1.784 / 0.525 / 0.488 | 0.400 / 0.768 / 0.507 / 0.515 | 255 / 427 / 4093 / 519 |
| claude | 0.667 / 1.240 / 0.477 / 0.523 | 116 / 93 / 77 / 82 | 1.169 / 2.071 / 0.855 / 0.867 | 0.979 / 1.084 / 0.839 / 0.903 | 623 / 645 / 4093 / 792 |
| opencode | 2.224 / 2.681 / 1.972 / 2.124 | 194 / 305 / 368 / 408 | 2.650 / 3.644 / 2.367 / 2.490 | 2.464 / 2.863 / 2.360 / 2.541 | 820 / 1003 / 4093 / 1051 |
| prime | 2.030 / 2.485 / 1.625 / 1.675 | 43 / 33 / 39 / 52 | 2.140 / 3.218 / 1.790 / 1.984 | 1.673 / 2.015 / 1.752 / 2.065 | 430 / 498 / 4093 / 680 |
| codex | 0.371 / 1.232 / 0.310 / 0.480 | 60 / 121 / 42 / 109 | 0.809 / 1.840 / 5.788 / 5.892 | 0.353 / 0.721 / 0.487 / 0.644 | 464 / 516 / 4093 / 724 |
| muse | 0.485 / 1.433 / 0.422 / 0.500 | 33 / 60 / 60 / 43 | 0.911 / 2.032 / 5.456 / 5.557 | 0.562 / 1.086 / 0.869 / 1.053 | 540 / 617 / 4093 / 918 |

Kykeon wins out of 35 matched rounds. The Docker CPU measurement subtracts the resident VM’s pre-turn CPU counter. Its absolute footprint includes the warm engine and filesystem cache. The raw data also includes per-container cgroup peaks.

| Compared with | First result | Complete turn | VM CPU | Host footprint |
| --- | ---: | ---: | ---: | ---: |
| apple | 35 | 35 | 35 | 35 |
| docker | 0 | 15 | 26 | 35 |
| microvm | 10 | 11 | 31 | 35 |

OpenCode took 2.033 s to request its first tool on Kykeon, against 1.601 s on Docker and 1.698 s on QEMU. Once requested, that command returned in 194 ms on Kykeon, against 368 and 408 ms. Prime likewise took 1.987 / 1.586 / 1.625 s to request its first tool. Codex and Muse finished the complete turn much earlier on Kykeon, but both reached the first result earlier on Docker. After the last checked output, Codex spent 5.093 s on Docker and 5.053 s on QEMU, against 0.040 s on Kykeon. Muse spent 4.430 / 4.698 / 0.084 s respectively. These intervals include client shutdown.

## Sharing jj across agent archives on APFS

Each of seven cached distributions contained the same 29 MiB jj executable. The prototype cloned a common jj tar prefix before appending each agent distribution. All seven reconstructed inventories matched on path, type, permissions, numeric ownership, link destination and SHA-256 of every file. Archive timestamps are set when packing. With run directories removed, all original archives were fully private. Counting the new archives’ APFS private allocations plus the common prefix once gave 2271.56 → 2097.50 MiB, saving 174.06 MiB. This measures the cache files only. [Per-archive measurements](shared-jj-prefix-disk.jsonl)

All seven warm elapsed medians increased in five shuffled pairs per CLI. A second series on the three largest relative regressions ran after hashing all archive contents. A compact variant removed six duplicate directory records and recovered the original tar lengths. A final control compared the original layout on both paths using the restored packer. The table shows median seconds from launch to verified process exit, control → candidate. The four series contained 84, 48, 36 and 36 validated turns including warm-ups.

| CLI | First layout | Repeat | Compact layout | Restored control |
| --- | ---: | ---: | ---: | ---: |
| prime | 2.198 → 2.476 | 2.212 → 2.487 | 2.163 → 2.476 | 2.104 → 2.124 |
| muse | 0.951 → 1.028 | 0.952 → 0.991 | 0.952 → 0.988 | 0.854 → 0.860 |
| grok | 0.414 → 0.432 | 0.428 → 0.459 | 0.387 → 0.401 | 0.370 → 0.373 |

The shared layout was discarded. [Seven-CLI comparison](shared-jj-prefix-ab.jsonl) · [Warm repeat](shared-jj-prefix-repeat.jsonl) · [Compact layout](shared-jj-compact-ab.jsonl) · [Restored controls](shared-jj-restored-control.jsonl)

## Sparse agent archives

On macOS the builder now scans a newly packed cache in bounded chunks and releases filesystem blocks that contain only zeros. This runs once per cache build. A warm launch clones the prefix as before. Existing valid caches remain usable. Unsupported filesystems keep ordinary allocations. A block-aligned run can cross chunk boundaries. A partial final block keeps its bytes.

All seven ordinary and sparse archives matched by SHA-256. Allocated cache bytes fell by 31.52 MiB, including 24.00 MiB for Prime. The seven scans and block releases took 0.54 s total on this host. The SHA-256 verification ran outside that timing. Shared extents remain allocated as long as a dense control or retained dense clone references them. [Allocated bytes and digests](sparse-cache-disk.jsonl)

An initial implementation tested Prime alone and freed 23.89 MiB. Its nine measured pairs took 2.108 → 2.115 s. The final bounded scanner finds individual aligned zero blocks too. [Initial Prime storage](prime-sparse-cache.json) · [Prime matched turns](prime-sparse-turns.jsonl) · [Zero-run inventory](archive-zero-runs.jsonl)

Five shuffled measured pairs per CLI followed a warm-up. The first series rebuilt the candidate and retained the previous control cache. The second series wrote a fresh dense control, cloned it, released zero blocks in the clone, and verified the two hashes. The comparable-byte series isolates the sparse representation more closely. The larger differences in the first series warrant treating cache construction and placement as additional variables in archive benchmarks. [Fresh build vs existing cache](sparse-cache-turns.jsonl) · [Same-content pairs](sparse-cache-identical-turns.jsonl)

| CLI | Freed MiB | Fresh build vs existing, elapsed s | Same content, elapsed s | Same content, VM CPU s | Same content, peak host MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| codex | 0.30 | 0.823 → 0.841 | 0.834 → 0.837 | 0.348 → 0.344 | 463.845 → 465.251 |
| claude | 2.38 | 1.213 → 1.251 | 1.115 → 1.124 | 0.919 → 0.917 | 625.642 → 623.704 |
| grok | 0.01 | 0.427 → 0.442 | 0.371 → 0.372 | 0.211 → 0.210 | 254.142 → 253.970 |
| muse | 0.18 | 0.910 → 0.990 | 0.888 → 0.884 | 0.548 → 0.547 | 540.704 → 540.564 |
| pi | 2.43 | 0.603 → 0.613 | 0.557 → 0.561 | 0.388 → 0.381 | 255.907 → 254.610 |
| opencode | 2.23 | 2.626 → 2.737 | 2.499 → 2.526 | 2.333 → 2.354 | 816.970 → 818.861 |
| prime | 24.00 | 2.274 → 2.476 | 2.117 → 2.129 | 1.647 → 1.650 | 428.939 → 429.033 |

A separate nine-pair Prime experiment compared a freshly prepared dense control against an identical archive rewritten after requesting contiguous Darwin preallocation, followed by releasing zero blocks. Complete turns took 2.139 → 2.262 s, first result 2.032 → 2.154 s and VM CPU 1.637 → 1.647 s. The allocation request succeeded. F_LOG2PHYS_EXT reported more ranges in the rewritten file even before releasing zero blocks. We discarded the preallocation step. These results establish sensitivity to host file layout on this volume. They do not establish that contiguous allocation can be guaranteed or that physical seek time accounts for the delay. [Allocation measurements](prime-preallocated-disk.json) · [Preallocation pairs](prime-preallocated-turns.jsonl)

## Host access to archive header pages

Prime’s reusable tar has 9,451 ordinary member headers. Their 4.61 MiB of metadata occupies 3,695 distinct 16 KiB host pages, spanning 57.74 MiB in 1,434 runs of adjacent pages. OpenCode’s 19 headers occupy eight pages and Pi’s 254 occupy 92. The page count measures archive layout and does not establish how many bytes Darwin fetched from physical storage. [Page inventory](host-header-pages.jsonl)

An isolated signed tender compared the normal file mapping, Darwin MADV_RANDOM on the mapped disk, and a host pass that touched the size field of each ordinary tar header before mapping it into the guest. The guest loaded and verified the same filesystem in every case. Results follow that order. Each CLI has one warm-up and five measured rounds per variant. [Read-hint trial](host-header-hints.jsonl)

| CLI | First result s | Complete turn s | VM CPU s | Peak sampled host footprint MiB |
| --- | ---: | ---: | ---: | ---: |
| prime | 2.150 / 2.256 / 2.137 | 2.267 / 2.377 / 2.255 | 1.766 / 1.776 / 1.753 | 428.986 / 428.658 / 429.408 |
| opencode | 2.308 / 2.316 / 2.231 | 2.764 / 2.771 / 2.691 | 2.573 / 2.568 / 2.504 | 815.845 / 789.189 / 813.845 |
| pi | 0.494 / 0.479 / 0.499 | 0.599 / 0.577 / 0.602 | 0.421 / 0.395 / 0.417 | 255.860 / 256.017 / 256.892 |

Random-read advice increased Prime’s median complete turn by 110 ms. Reading the headers ahead of the guest saved 12 ms on Prime and increased its sampled host footprint slightly. Neither hint was adopted.

## Mapping immutable archive pages across launches

The private run tar is an APFS clone. Each launch opens a different inode even when the underlying data blocks are shared. The alternative maps complete host pages from the immutable archive prefix into the same read-only logical disk view. The last partial prefix page and all private session bytes retain the run file as their backing. No archive contents or persistent files are added.

An exploratory comparison held each cache inode and modification time fixed for the complete series. All 84 full CLI turns passed output verification. Each cell gives ordinary / shared backing. [All seven CLI comparisons](host-shared-prefix-pages.jsonl)

| CLI | First result s | Complete turn s | VM CPU s | Peak sampled host footprint MiB |
| --- | ---: | ---: | ---: | ---: |
| prime | 2.040 / 1.857 | 2.149 / 1.967 | 1.669 / 1.651 | 429.095 / 429.439 |
| opencode | 2.164 / 2.250 | 2.552 / 2.726 | 2.380 / 2.536 | 821.392 / 818.611 |
| claude | 0.688 / 0.653 | 1.180 / 1.134 | 0.973 / 0.940 | 625.173 / 625.923 |
| grok | 0.269 / 0.266 | 0.373 / 0.373 | 0.214 / 0.217 | 253.923 / 254.126 |
| pi | 0.469 / 0.467 | 0.563 / 0.559 | 0.390 / 0.387 | 256.392 / 256.751 |
| muse | 0.485 / 0.482 | 0.890 / 0.889 | 0.548 / 0.550 | 540.564 / 540.564 |
| codex | 0.406 / 0.411 | 0.839 / 0.839 | 0.343 / 0.346 | 463.095 / 463.705 |

Prime’s production launcher records the cache inode identity while the packer holds the cache lock and records the final run inode, size and modification time after appending the private files. The tender checks both open descriptors before mapping. An absent or stale identity uses the regular run archive. Current caches remain usable and the temporary identity file is removed with the staging directory.

Nine fresh, shuffled Prime pairs used the production launcher and tender with the feature disabled and enabled. The feature reached the first checked shell result sooner, finished earlier and used less VM CPU in all nine pairs. [Production verification](prime-shared-pages-verified.jsonl)

| CLI | First result s | Complete turn s | VM CPU s | Peak sampled host footprint MiB |
| --- | ---: | ---: | ---: | ---: |
| prime | 2.149 / 1.924 | 2.271 / 2.034 | 1.758 / 1.697 | 429.595 / 429.424 |

## Serving large reads from the verified prefix

Large read hypercalls originally still used the private run file descriptor. The final tender pins the verified prefix descriptor for the lifetime of the view. The tender reads requests wholly inside those pages from the prefix. Requests crossing into the private tail use the self-contained run archive. It keeps the streaming read path for large transfers. This uses one additional open descriptor for an active optimized guest.

Five measured rounds after warm-up, in the order ordinary / shared mapped pages / shared mapped pages plus large reads. [Three-way trial](host-shared-prefix-reads.jsonl)

| CLI | First result s | Complete turn s | VM CPU s | Peak sampled host MiB |
| --- | ---: | ---: | ---: | ---: |
| prime | 2.045 / 1.842 / 1.770 | 2.153 / 1.950 / 1.879 | 1.656 / 1.632 / 1.631 | 429.283 / 429.345 / 429.642 |
| opencode | 2.108 / 2.132 / 2.143 | 2.531 / 2.543 / 2.552 | 2.351 / 2.366 / 2.365 | 818.455 / 818.501 / 816.392 |
| claude | 0.654 / 0.650 / 0.636 | 1.124 / 1.119 / 1.109 | 0.924 / 0.924 / 0.916 | 624.408 / 623.486 / 625.033 |

The default enables prefix reuse for Prime. OpenCode ran more slowly with it. An additional eleven-pair Claude trial of the mapped-page change took 1.259 → 1.252 s, with VM CPU 1.028 → 1.033 s. [Claude follow-up](claude-shared-pages-verified.jsonl)

Nine measured pairs on the final production code, default vs disabled on the same tender, gave the following medians. Each of the nine enabled turns reached the first result sooner, finished sooner and used less VM CPU. [Final paired turns](prime-shared-prefix-reads-verified.jsonl)

| Mode | First result s | Complete turn s | VM CPU s | Peak sampled host MiB |
| --- | ---: | ---: | ---: | ---: |
| Disabled | 2.123 | 2.233 | 1.690 | 429.127 |
| Enabled | 1.802 | 1.911 | 1.651 | 429.205 |

Ten guest probes checked matching, unaligned, sub-page, malformed, missing, symlinked, modified and replaced inputs. Distinct byte patterns identify which descriptor supplied the data. Both 512-byte reads and 64 KiB streams preserved the private tail. The existing eight full-view/extent-view ABI cases also passed. Reproduce with `python3 test/agent-prefix-view.py` and `sh build/local-solo5/tests/hvt_block_view.sh`. [Page checks](guarded-prefix-checks.jsonl) · [Stream and boundary checks](guarded-prefix-stream-checks.jsonl)

The intermediate mapped-page build ran 24 Prime turns across all four runtimes. It completed in 2.008 / 3.194 / 1.722 / 1.963 s on Kykeon / Apple / Docker / QEMU respectively. [Intermediate four-runtime comparison](shared-pages-four-runtime.jsonl)

## Final four-runtime comparison with shared prefix reads

All 176 turns passed the same twelve checked shell commands. Each cell had one warm-up. Prime had seven measured rounds per runtime and the other six CLIs had five each. The within-round runtime order was shuffled. The same Docker Engine stayed resident after importing all seven images. Each cell gives Kykeon / Apple Container / Docker / QEMU-HVF Linux. [Prime samples](shared-prefix-reads-four-runtime.jsonl) · [Six other CLIs](shared-prefix-final-six-runtimes.jsonl)

| CLI | First checked result s | Complete turn s | VM CPU s | Peak sampled host VM footprint MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.421 / 1.226 / 0.316 / 0.359 | 0.851 / 1.850 / 5.795 / 5.749 | 0.343 / 0.715 / 0.495 / 0.546 | 463 / 516 / 4104 / 719 |
| claude | 0.725 / 1.288 / 0.503 / 0.539 | 1.255 / 2.144 / 0.898 / 0.907 | 1.027 / 1.132 / 0.869 / 0.935 | 623 / 647 / 4104 / 789 |
| grok | 0.273 / 1.071 / 0.252 / 0.257 | 0.379 / 1.818 / 0.416 / 0.356 | 0.217 / 0.639 / 0.388 / 0.388 | 254 / 434 / 4104 / 575 |
| muse | 0.508 / 1.445 / 0.429 / 0.483 | 0.928 / 2.035 / 5.459 / 5.517 | 0.559 / 1.073 / 0.904 / 1.014 | 540 / 615 / 4104 / 918 |
| pi | 0.477 / 1.042 / 0.390 / 0.397 | 0.573 / 1.752 / 0.499 / 0.460 | 0.391 / 0.726 / 0.488 / 0.482 | 255 / 426 / 4104 / 522 |
| opencode | 2.268 / 2.670 / 2.001 / 2.127 | 2.705 / 3.618 / 2.471 / 2.509 | 2.459 / 2.786 / 2.399 / 2.557 | 818 / 926 / 4104 / 1057 |
| prime | 1.876 / 2.623 / 1.699 / 1.769 | 1.993 / 3.378 / 1.842 / 2.076 | 1.723 / 2.126 / 1.869 / 2.178 | 429 / 498 / 4104 / 680 |

Kykeon wins counted by CLI median and by individual paired round in parentheses. Host footprint includes the existing Docker VM. Its container-level cgroup peaks in this run ranged from 16.2 to 581.5 MiB.

| Compared with | First result | Complete turn | VM CPU | Host footprint |
| --- | ---: | ---: | ---: | ---: |
| apple | 7/7 (37/37) | 7/7 (37/37) | 7/7 (37/37) | 7/7 (37/37) |
| docker | 0/7 (1/37) | 3/7 (15/37) | 5/7 (27/37) | 7/7 (37/37) |
| microvm | 0/7 (3/37) | 3/7 (18/37) | 6/7 (32/37) | 7/7 (37/37) |

Prime completed sooner than QEMU in all seven paired rounds and sooner than Docker in zero. Its first tool-bearing model request took 1.832 / 2.588 / 1.658 / 1.715 s respectively. Its twelve tool calls took 0.125 / 0.572 / 0.079 / 0.235 s and final response plus shutdown took 0.036 / 0.202 / 0.105 / 0.125 s.

## Files read repeatedly during startup

In separately instrumented complete turns, the tender counted large read requests satisfied from the verified prefix and matched each byte range to an installed archive member. Repeated ranges contribute on every request. Distinct bytes count the union of the requested ranges inside that file. Darwin can satisfy these reads from its filesystem cache. The timing results above used the ordinary uninstrumented tender. [Request totals](shared-prefix-read-counts.jsonl) · [Per-file ranges and totals](shared-prefix-read-files.jsonl)

| CLI | Large reads | Requested MiB | Largest source | Requested / distinct MiB in that file |
| --- | ---: | ---: | --- | ---: |
| prime | 3,440 | 788.0 | `./opt/prime/python/bin/python3.11` | 374.14 / 18.71 |
| claude | 1,620 | 403.8 | `./usr/bin/claude` | 340.23 / 340.23 |
| opencode | 1,079 | 268.0 | `./opt/opencode/opencode` | 202.67 / 202.67 |

The Prime Python executable contributed 374.14 MiB of reads over 18.71 MiB of distinct content. That ratio agrees with the earlier trace of 19 Python validation commands plus one REPL module launch. OpenBLAS accounted for another 143.58 MiB over 27.05 MiB. Claude and OpenCode each read their own main executable once over the measured ranges. All three repeatedly read jj. The requested bytes establish repeated host-to-guest transfers, and leave their individual contributions to elapsed time unmeasured. [Prime executions](prime-exec-phases.jsonl) · [Validation imports](prime-exec-imports.jsonl)

## Cost of validating the Prime payload on the host

The portable directory walk took 49.05 ms. Traversal and stat calls alone took 42.42 ms with hashing, name sorting and ELF inventory construction removed. Using byte paths for traversal took 48.81 ms and reproduced the fingerprint and ordered inventory. Twelve measured rounds followed a warm-up. [Scan cost breakdown](prime-validation-cost.jsonl)

A Darwin getattrlistbulk prototype obtained the file attributes for regular files in batches while continuing to stat directories and follow symbolic links. All thirteen measured pairs reproduced the fingerprint and the ordered inventory of 8,481 files on the pinned installation. The isolated walk took 52.29 → 34.59 ms. [Isolated bulk scan](prime-validation-bulk.jsonl)

The saving was smaller through the launcher. Fifteen paired host preparations took 157.51 → 150.47 ms and used 171.51 → 165.26 ms of process-tree CPU. The bulk candidate finished sooner in all fifteen pairs. Peak helper RSS increased from 27.36 to 27.95 MiB. In a separate nine-pair complete-turn comparison, the ordinary and bulk launches took 1.985 → 1.980 s, with the bulk candidate earlier in six pairs. The first checked result took 1.867 → 1.861 s. Both launchers used the retained shared-prefix tender. The whole-turn file labels the bulk candidate `old` because it was supplied as the alternate launcher. The portable validator remains in production. [Host preparations](prime-validation-bulk-host.jsonl) · [Complete turns](prime-validation-bulk-turns.jsonl)

## Aligning the Prime Python executable in the run archive

The installed Python executable begins 7,680 bytes into a 16 KiB host page. Its two non-writable ELF load segments have matching file and virtual offsets modulo 16 KiB. Page-aligned archive placement would put 16.53 MiB of complete read-only segment interiors on matching boundaries. This is a layout prerequisite for a direct mapping, not a measurement of shared pages.

Two temporary prefixes placed the same 8,704-byte global PAX comment immediately after or before Python. Their tar lengths and extracted inventories matched, including file contents, timestamps, modes, owners and link targets. Only the second put Python on a 16 KiB boundary. The packed sizes on APFS were 509,435,904 and 509,427,712 allocated bytes. Both used the production packer’s sparse-block logic and the verified prefix-read path. [ELF segments and archive measurements](prime-python-alignment-disk.jsonl)

Nine measured pairs after warm-up gave ordinary-offset / aligned medians of 1.958 / 1.971 s to completion, 1.845 / 1.862 s to the first checked result, 1.685 / 1.678 s of VM CPU, and 429.20 / 429.03 MiB of peak sampled footprint. The aligned archive finished sooner in three of nine pairs. A separate instrumented turn per layout counted 3,434 large prefix reads in each, totaling 787.52 / 787.62 MiB. Alignment alone did not remove the repeated transfers on this guest and tender. The production tar layout remains unchanged. [Paired turns](prime-python-alignment-turns.jsonl) · [Large reads](prime-python-alignment-reads.jsonl)

## Serving repeated large reads from the host mapping

All three strategies used the same archive inode, verified prefix and guest image. The control used pread for large prefix reads. A diagnostic restricted memcpy to large requests wholly inside the installed Python executable. A third strategy recorded exact offset and length in a 4,096-slot direct-mapped table and used memcpy on a later match. Collisions evicted the prior entry. The table occupied 64 KiB in the test tender. Guest destinations and transfer lengths were unchanged.

Nine shuffled measured rounds after a warm-up. [Three-way turns](prime-repeated-map-turns.jsonl) · [Request counters](prime-repeated-map-volume.jsonl)

| Read strategy | First result s | Complete turn s | VM CPU s | Peak sampled host footprint MiB | Peak sampled RSS MiB | Mapped MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| normal | 1.781 | 1.890 | 1.647 | 429.611 | 511.719 | 0.00 |
| python | 1.772 | 1.881 | 1.639 | 429.314 | 530.156 | 374.14 |
| repeat | 1.762 | 1.872 | 1.629 | 429.064 | 601.359 | 604.14 |

A second series used thirteen fresh measured pairs and a new shuffle seed. Complete turns took 1.877 → 1.859 s and VM CPU 1.631 → 1.616 s. The repeat strategy finished earlier in all thirteen pairs. Peak sampled physical footprint was 429.05 → 429.41 MiB and peak sampled RSS was 511.33 → 601.31 MiB. RSS includes resident file-backed mappings and does not establish a 90 MiB increase in uniquely owned physical memory. We retained the production pread path because the speed gain came with substantially higher resident memory. [Confirmation pairs](prime-repeated-map-confirmation.jsonl)

Three separately instrumented turns per strategy timed host service for large verified-prefix requests only. Median cumulative service time was 37.62 ms for pread, 26.50 ms for the Python-only strategy, and 22.94 ms for repeated ranges. These timings exclude guest copies from the scratch buffer, mapping setup, hypercall transitions and Python execution. They bound the directly timed part of the startup gap even though the transfer volume approaches 788 MiB. [Service times](prime-repeated-map-service.jsonl)

## Launch to first VM observation across the seven CLIs

The table uses matched-round differences from the final four-runtime comparison. The final column subtracts each runtime’s first VM observation from its own first-result time before comparing Kykeon with QEMU. Negative values mean Kykeon returned the result sooner during that interval. The monitor discovers a new process by polling approximately every 10 ms. Time to discovery includes process creation, polling delay and the first resource sample. Docker already has a running VM. [Prime samples](shared-prefix-reads-four-runtime.jsonl) · [Other six CLIs](shared-prefix-final-six-runtimes.jsonl)

| CLI | Kykeon launch to first VM observation ms | First result gap vs Docker ms | First result gap vs QEMU ms | Gap vs QEMU after observation ms |
| --- | ---: | ---: | ---: | ---: |
| claude | 152 | 203 | 155 | 41 |
| codex | 179 | 113 | 63 | -99 |
| grok | 108 | 15 | 14 | -70 |
| muse | 138 | 74 | 25 | -98 |
| opencode | 164 | 303 | 144 | 8 |
| pi | 110 | 92 | 77 | -26 |
| prime | 228 | 185 | 103 | -114 |

## Python site initialization in the archive packer

Paired launcher copies used the same Python executable, payload, guest image and tender. The candidate started the standard-library packer with Python’s -S option. Fifteen host-preparation pairs and nine full-turn pairs per CLI followed one warm-up pair. Values are medians for ordinary / disabled site initialization. [Host samples](packer-site-host.jsonl) · [Verified turns](packer-site-turns.jsonl)

| CLI | Host prep ms | Host CPU ms | Peak helper RSS MiB | First result s | Complete turn s | Earlier complete turns |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| grok | 65.4 / 63.4 | 87.0 / 85.4 | 23.34 / 22.97 | 0.263 / 0.263 | 0.367 / 0.369 | 5/9 |
| pi | 74.4 / 72.7 | 97.2 / 95.5 | 26.00 / 25.70 | 0.469 / 0.464 | 0.563 / 0.559 | 6/9 |
| prime | 157.3 / 157.2 | 170.8 / 170.2 | 27.33 / 27.06 | 1.750 / 1.747 | 1.857 / 1.860 | 2/9 |

## Overlapping the broker identity check with packing

The warm process identity query took a median 1.92 ms across 30 measurements after warm-up. A prototype started archive packing in a child and checked the broker concurrently. After successful packing it verified the PID file still named the same live process before registering the token. If that check failed, it used the ordinary locked helper. A failed pack exited with status 23 and appended zero tokens in the failure probe. A replaced PID triggered the locked-helper stub; an unchanged live broker skipped it. Both successful probes appended one token. [Process query timings](broker-ps-latency.jsonl) · [Failure and replacement probes](parallel-broker-check-cases.jsonl)

Fifteen host-preparation pairs and nine verified complete-turn pairs per CLI after warm-up. Values are control / candidate medians. [Host preparation](parallel-broker-check-host.jsonl) · [Complete turns](parallel-broker-check-turns.jsonl)

| CLI | Host prep ms | Host CPU ms | First result s | Complete turn s | VM CPU s |
| --- | ---: | ---: | ---: | ---: | ---: |
| grok | 65.75 / 63.27 | 87.44 / 87.29 | 0.262 / 0.262 | 0.368 / 0.366 | 0.210 / 0.211 |
| pi | 74.83 / 72.17 | 98.11 / 97.57 | 0.466 / 0.465 | 0.559 / 0.557 | 0.383 / 0.385 |
| prime | 155.31 / 151.08 | 170.76 / 169.79 | 1.747 / 1.746 | 1.856 / 1.857 | 1.614 / 1.616 |

The overlap saved 2–4 ms of host preparation across the three profiles. Complete-turn medians moved by less than 2 ms in either direction. The production launcher retains its sequential broker identity check.

## Handoff from the agent launcher to the network helper and tender

A native timestamp shim recorded the handoff to solo5-vmnet and the handoff from that helper to solo5-hvt using the same monotonic clock as the benchmark. Each shim logged its timestamp and executed the ordinary program. Three measured rounds per CLI followed a warm-up, with agent order shuffled in each round. These are descriptive timings, including shim startup and logging. The final column also includes process discovery and sampling delay. All 28 turns passed their twelve shell checks. [Handoff measurements](vmnet-tender-handoff.jsonl)

| CLI | Launch to vmnet handoff ms | vmnet to tender handoff ms | Tender handoff to first observation ms |
| --- | ---: | ---: | ---: |
| claude | 102.6 | 15.0 | 11.2 |
| codex | 142.9 | 14.9 | 19.2 |
| grok | 73.8 | 13.7 | 13.9 |
| muse | 97.9 | 18.0 | 11.9 |
| opencode | 80.8 | 16.1 | 25.5 |
| pi | 82.1 | 17.1 | 9.3 |
| prime | 165.2 | 14.8 | 13.4 |

## Effect of host resource sampling on latency

The harness can shuffle both sampler settings and all four runtimes within each round using `compare_runtimes.py --modes kykeon,apple,docker,microvm --compare-sampler`. The unsampled launches omit host VM discovery and the sampling thread. Both settings retain timing, the local model fixture, all twelve shell output checks and Docker's end-of-turn cgroup counters. Each cell had one warm-up. All 176 launches passed. Grok had nine measured rounds and Pi and Prime had five each. The Docker VM stayed resident across the three agents. [Grok samples](sampler-grok-four-runtime.jsonl) · [Pi and Prime samples](sampler-pi-prime-four-runtime.jsonl)

The first two columns give median unsampled elapsed times. The last two give the median within-round difference (sampling on minus off). All values are milliseconds.

| CLI | Runtime | Unsampled first result | Unsampled complete turn | Sampling difference, first | Sampling difference, complete |
| --- | --- | ---: | ---: | ---: | ---: |
| Grok | Kykeon | 282 | 390 | +10 | +8 |
| Grok | Apple | 1123 | 1893 | −16 | −26 |
| Grok | Docker | 248 | 418 | +12 | +12 |
| Grok | QEMU | 258 | 353 | +5 | +9 |
| Pi | Kykeon | 482 | 574 | −4 | −3 |
| Pi | Apple | 1044 | 1756 | −3 | −12 |
| Pi | Docker | 393 | 500 | −11 | −7 |
| Pi | QEMU | 400 | 464 | +4 | +4 |
| Prime | Kykeon | 1817 | 1927 | −27 | −31 |
| Prime | Apple | 2580 | 3318 | +11 | +9 |
| Prime | Docker | 1656 | 1796 | −3 | −5 |
| Prime | QEMU | 1734 | 2053 | −23 | −46 |

The runtime rankings for both latency metrics stayed the same with sampling on and off for each CLI. In unsampled matched rounds, Kykeon's first result trailed Docker / QEMU by 37 / 24 ms for Grok, 100 / 76 ms for Pi and 178 / 147 ms for Prime. The sign and size of the sampling differences varied across agents. These small cohorts do not support applying a fixed correction to the seven-agent matrix.

## Cloning the archive prefix during host launch

Eleven measured randomized rounds followed one warm-up. Each run started a fresh Python worker with the packer's ordinary imports loaded before the timer. The candidate called Darwin clonefile through ctypes and restricted the output permissions. Its timing includes importing ctypes, loading the symbol and setting permissions. The control invoked the packer's existing cp -c command. Each worker cloned the same real cached prefix to a new pathname on the same APFS volume. After timing, the harness appended 32 KiB and measured the resulting private extents. [Per-clone samples](host-clone-call.jsonl)

| CLI | cp -c ms | Native call ms | Private KiB after append, both |
| --- | ---: | ---: | ---: |
| Grok | 2.03 | 1.95 | 36 |
| Pi | 2.09 | 1.89 | 44 |
| Prime | 2.13 | 1.98 | 40 |

The packer retains cp -c. The probe also found that cp -c produced mode 0644 for Grok and Pi when their cache prefixes had that mode, despite a 0077 umask. The packer now sets the private run archive to 0600 on its open descriptor before appending session files. All seven normal CLI launches completed the twelve checked shell commands and published mode 0600 archives. Their observed private allocations were 24–36 KiB in this run. The permission change applies when a new run archive is built. [Published file modes and sizes](private-clone-launches.jsonl)

## Starting the archive packer earlier

A one-shot Python process loaded the ordinary packer, its Linux payload helper and the selected managed profile before the timed launch. The launcher passed its pack arguments and fresh fixture capability through a private pipe. The worker built the normal run archive and exited. All 48 ordinary and preloaded launches passed the twelve shell checks. For Grok, Pi and Prime respectively, the median within-pair first-result savings were 19.4, 31.2 and 34.3 ms over seven measured pairs after warm-up. All 21 measured pairs favored preloading. Starting this experimental worker took about 35 ms before the timer and its idle physical footprint was 14.5–14.6 MiB, including the benchmark imports. This series measures the latency available if a worker is already ready. [Preloaded packer turns](preloaded-packer-turns.jsonl)

A separate prototype started a fresh worker inside the timed launch, with pipe creation, imports, packing and cleanup all on the clock. It had no idle service between launches. All 48 launches passed. In 15 additional host-only pairs per CLI, the launcher exited immediately before starting vmnet and wait4 measured its process tree. The table gives median paired changes for the full-turn latencies and ordinary / overlapping medians for host preparation and CPU. [Fresh launches](early-packer-turns.jsonl) · [Host preparations](early-packer-host.jsonl)

| CLI | First result change ms | Complete turn change ms | Host preparation ms | Host preparation CPU ms |
| --- | ---: | ---: | ---: | ---: |
| Grok | −8.5 | −6.4 | 66.1 / 59.8 | 88.1 / 97.9 |
| Pi | −15.8 | −13.8 | 75.1 / 63.6 | 98.4 / 107.1 |
| Prime | −15.8 | −14.2 | 150.7 / 143.8 | 168.5 / 177.9 |

Starting Python early accounts for a measurable fraction of first-result latency. This implementation spent 9–10 ms more host CPU per launch, so the production launcher retains its ordinary packer.

## Reselecting an already active opam switch

Both trial launchers inherited the environment from opam for the named kykeon switch. The candidate skipped the opam subprocess when the switch name, prefix and first PATH component matched and both Solo5 tools were executable. The header and vmnet capability checks still ran. Both launchers resolved identical vmnet and tender paths in four probes covering the active switch, a different starting switch, a reordered PATH and an explicit alternate switch. These checks cover binary selection on this host. Custom package environment updates would require independent handling.

| CLI | Host preparation ms, ordinary / reuse | Host preparation CPU ms | First checked result ms | Complete turn ms |
| --- | ---: | ---: | ---: | ---: |
| Grok | 66.9 / 66.1 | 89.1 / 69.5 | 269.8 / 269.9 | 380.4 / 381.0 |
| Pi | 76.8 / 76.4 | 100.6 / 80.9 | 478.7 / 480.3 | 576.2 / 579.2 |
| Prime | 161.9 / 162.3 | 176.0 / 155.7 | 1836.4 / 1839.0 | 1952.0 / 1955.2 |

Fifteen randomized host preparation pairs and nine complete-turn pairs per agent followed warm-up. All 60 full launches passed the twelve shell checks. Toolchain selection already overlaps archive preparation. Avoiding it saved about 20 ms of host process-tree CPU with little change in first-result latency. The normal benchmark environment starts in a different switch, where both launchers follow the ordinary path. Production switch selection remains unchanged. [Host CPU and elapsed](active-switch-host.jsonl) · [Verified turns](active-switch-turns.jsonl)

## JavaScript compilation during Claude and OpenCode turns

The pinned standalone CLIs accept Bun JavaScriptCore runtime options in their guest environment. Ordinary, DFG-disabled and JIT-disabled launches used the same CLI binary, archive, guest and twelve shell commands. Claude completed all eighteen launches. Its five measured pairs with JIT disabled reached the first result sooner, completed sooner, used less VM CPU and used less peak host VM memory in every pair. Median paired changes were −22 ms, −115 ms, −112 ms and −47 MiB respectively. On OpenCode, successful JIT-disabled turns took about 7.05 s versus 2.68 s with normal compilation. The trial stopped when one JIT-disabled OpenCode turn in round five returned an empty first shell result. OpenCode medians here use four successful measured samples per variant. A previous reliability probe also observed an empty result; attribution to the JIT setting is unresolved. [Tier trials](javascript-tier-turns.jsonl)

Six further measured rounds compared Claude on all four runtimes. Each runtime started with its default compilation settings or received BUN_JSC_useJIT=false in the guest. QEMU used the same Linux init executable and a temporary copy of its initramfs with the extra guest environment argument. Within each round all eight configurations ran in shuffled order. All 56 launches passed. Values are median ordinary / JIT-disabled. [Matched four-runtime comparison](claude-javascript-four-runtime.jsonl)

| Runtime | First checked result ms | Complete turn ms | VM CPU ms | Peak host VM footprint MiB |
| --- | ---: | ---: | ---: | ---: |
| Kykeon | 676 / 653 | 1157 / 1043 | 948 / 828 | 625 / 576 |
| Apple Container | 1221 / 1196 | 2087 / 1988 | 1058 / 929 | 645 / 599 |
| Docker | 459 / 430 | 827 / 710 | 802 / 675 | 4096 / 4096 |
| QEMU microVM | 512 / 470 | 841 / 709 | 881 / 741 | 790 / 723 |

At 48 commands per Claude session, the Kykeon median paired benefit narrowed to 42 ms for complete-turn latency and 42 ms for VM CPU. The median paired footprint reduction was 41 MiB. All sixteen sessions passed the 48 shell checks. [48-command sessions](claude-javascript-long.jsonl)

At 96 commands, Claude's JIT-disabled configuration reached the first checked result earlier and had a lower peak footprint in all seven measured pairs, but finished later and used more VM CPU in every pair. Median paired changes were −28.5 ms to first result, +409.5 ms for completion, +388.3 ms of CPU and −58.0 MiB of peak footprint. This workload-length reversal is why Claude retains normal JIT compilation. [96-command sessions](claude-javascript-96-commands.jsonl)

## Foreground JavaScript compilation and garbage collection in OpenCode

OpenCode can keep all compiler tiers while running compilation and garbage collection in the foreground. The Kykeon guest has one vCPU. Six short turns per configuration included one warm-up; the table gives successful measured medians. Two of the five measured OpenCode turns with foreground compilation alone produced empty first shell results. All measured turns using both foreground settings passed. Claude showed no consistent latency gain from the combination. [Twelve-command trials, including failures](javascript-concurrency-turns.jsonl)

| OpenCode configuration | First result s | Complete turn s | VM CPU s | Peak host VM MiB | Correct measured turns |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 2.098 | 2.513 | 2.332 | 821 | 5/5 |
| Foreground compilation | 2.086 | 2.504 | 2.335 | 810 | 3/5 |
| Foreground GC | 1.967 | 2.380 | 2.208 | 790 | 5/5 |
| Both foreground | 1.945 | 2.347 | 2.176 | 783 | 5/5 |

All 48 follow-up OpenCode sessions passed, including the warm-ups. Each session ran either 48 or 96 verified commands in the same CLI process. The table gives medians for ordinary / both foreground over seven measured rounds per configuration. [48-command trials](opencode-concurrency-long.jsonl) · [96-command trials](opencode-concurrency-96-commands.jsonl)

| Commands | First result s | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| 48 | 2.105 / 1.960 | 3.610 / 3.362 | 3.417 / 3.179 | 846 / 818 |
| 96 | 2.121 / 1.946 | 4.751 / 4.555 | 4.562 / 4.358 | 855 / 824 |

For OpenCode's headless run subcommand, the launcher now supplies BUN_JSC_useConcurrentGC=false and BUN_JSC_useConcurrentJIT=false. Users can override either value using the existing --env option. Interactive OpenCode and other CLIs retain their existing settings. This changes process configuration without adding a service or disk cache.

The production OpenCode launcher was checked against the previous launcher and against both engine configurations on each Linux baseline. All 56 turns passed their twelve shell checks, including warm-ups. Six measured rounds each contained all eight configurations in shuffled order. The table gives median ordinary / foreground results. Docker's absolute host footprint includes its resident engine VM. [Four-runtime verification](opencode-concurrency-four-runtime.jsonl)

| Runtime | First result s | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| Kykeon | 2.188 / 2.029 | 2.618 / 2.434 | 2.429 / 2.235 | 818 / 782 |
| Apple Container | 2.606 / 2.632 | 3.577 / 3.600 | 2.807 / 2.718 | 1017 / 970 |
| Docker | 1.908 / 1.784 | 2.312 / 2.203 | 2.299 / 2.186 | 4081 / 4081 |
| QEMU microVM | 2.014 / 1.912 | 2.372 / 2.295 | 2.403 / 2.320 | 1060 / 1027 |

With the same foreground settings, median time to the first tool-bearing model request was 1.816 s on Kykeon, 2.266 s on Apple, 1.468 s on Docker and 1.567 s on QEMU. From that request through the twelve tool calls, Kykeon took 525 ms versus 1068, 601 and 634 ms respectively. The remaining Docker and QEMU latency advantage was already present by the first model request.

## Delaying Claude's optimizing compiler

The baseline-tier trial set BUN_JSC_thresholdForJITAfterWarmUp=2000. The DFG trial set BUN_JSC_thresholdForOptimizeAfterWarmUp=8000. A fourth configuration set both. With JIT still available in every configuration, all 48 exploratory launches passed at 12 or 96 shell commands. Each cell had five measured rounds after a warm-up. Lowering the Claude binary’s baseline-tier threshold from 5000 to 2000 increased complete-turn time and VM CPU at both lengths. Delaying only DFG reduced complete-turn time and VM CPU in every pair at these lengths. [12-command samples](claude-tier-threshold-short.jsonl) · [96-command samples](claude-tier-threshold-long.jsonl)

The table gives median within-round changes for DFG 8000 relative to the ordinary pinned CLI. The final column counts matched rounds in which DFG 8000 completed sooner.

| Commands | First result ms | Complete turn ms | VM CPU ms | Peak host VM MiB | Earlier turns |
| --- | ---: | ---: | ---: | ---: | ---: |
| 12 | −13.6 | −41.6 | −34.6 | −3.2 | 5/5 |
| 96 | −0.6 | −141.5 | −139.0 | −6.3 | 5/5 |
| 192 | −8.8 | −139.7 | −136.9 | −11.9 | 4/7 |

All sixteen 192-command sessions passed. At that length, the separate elapsed-time medians were 7.326 s ordinary and 7.378 s with DFG 8000. Between-round variability was large enough for that difference to have the opposite sign to the median paired difference. Footprint decreased in all seven pairs. [192-command confirmation](claude-dfg-192-commands.jsonl)

One additional holdout used 384 commands and a fresh seed. All twelve launches passed. Ordinary / later-DFG medians were 14.114 / 14.967 s and 790 / 775 MiB peak footprint. Within the five measured pairs the median complete-turn difference was −33 ms, with the candidate earlier in three pairs. Peak footprint fell in every pair. The small short-turn gain and variable long-session throughput did not justify making this Claude's unbounded print default. [384-command holdout](claude-dfg-384-commands.jsonl)

## JavaScript engine settings in Pi print mode

Pi retained all twelve checked shell results with each of four engine configurations. Disabling JIT saved 30.7 ms per complete twelve-command turn in matched rounds but cost 68.0 ms over 96 commands. Foreground compilation plus foreground GC and delaying the DFG compiler each reduced complete-turn latency and VM CPU at both lengths. [Exploratory 12-command turns](pi-javascript-short.jsonl) · [96-command turns](pi-javascript-long.jsonl)

A new seed compared those two alternatives separately and together with ordinary Pi. All 64 sessions passed. At each length, the combination reached the first shell result earlier, finished earlier, used less VM CPU and had a lower peak host VM footprint in all seven measured pairs. Medians are ordinary / combined. [12-command confirmation](pi-jsc-combined-short.jsonl) · [192-command confirmation](pi-jsc-combined-long.jsonl)

| Commands | First result ms | Complete turn ms | VM CPU ms | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| 12 | 471 / 442 | 568 / 514 | 386 / 339 | 255 / 249 |
| 192 | 473 / 446 | 1323 / 1234 | 1108 / 1023 | 308 / 296 |

The launcher applies the combined settings to Pi invocations beginning with --print or -p. Each explicit launcher --env assignment takes precedence. Interactive Pi keeps its normal engine settings. The change needs no new cache, resident process or image layer. In the pinned Pi binary, the engine option dump reports concurrent JIT and GC enabled and an optimizing warm-up threshold of 1000. The combined configuration disables those two concurrency options and raises the threshold to 8000. Claude also reported an ordinary optimizing threshold of 1000 and a baseline JIT warm-up threshold of 5000, compared with Pi's 500.

All 112 short launches in the two four-runtime comparisons completed the twelve shell checks. Each CLI had one warm-up and six measured turns for each runtime and configuration, shuffled within rounds. These are medians for Pi with ordinary / combined settings and Claude with ordinary / optimizing threshold 8000. [Pi four-runtime samples](pi-jsc-four-runtime.jsonl) · [Claude four-runtime samples](claude-dfg-four-runtime.jsonl)

| CLI | Runtime | First result ms | Complete turn ms | VM CPU ms | Peak host VM MiB |
| --- | --- | ---: | ---: | ---: | ---: |
| Pi | Kykeon | 497 / 456 | 600 / 530 | 411 / 336 | 255 / 247 |
| Pi | Apple Container | 1048 / 1080 | 1754 / 1777 | 727 / 706 | 426 / 419 |
| Pi | Docker | 390 / 373 | 500 / 473 | 479 / 453 | 4101 / 4101 |
| Pi | QEMU microVM | 415 / 387 | 480 / 439 | 501 / 462 | 520 / 514 |
| Claude | Kykeon | 686 / 669 | 1170 / 1126 | 951 / 916 | 624 / 620 |
| Claude | Apple Container | 1219 / 1234 | 2065 / 2030 | 1055 / 1005 | 645 / 640 |
| Claude | Docker | 461 / 447 | 830 / 787 | 804 / 762 | 4101 / 4101 |
| Claude | QEMU microVM | 513 / 501 | 849 / 813 | 884 / 851 | 796 / 787 |

### Repeating a matched guest environment comparison

Prepare the four runtimes as in the reproduction section and start the Docker relay. The runner places these settings inside each guest. For QEMU, it extracts the control initramfs into a temporary directory, verifies the prepared command matches the profile, and repacks the original init executable with the alternate agent command. The normal initramfs stays available throughout the experiment. Both cohorts validate the same shell outputs. For the current Pi launcher, specify its pinned upstream defaults for the control.

```sh
python3 bench/coding-agents/compare_runtimes.py --modes kykeon,apple,docker,microvm \
  --control-env BUN_JSC_useConcurrentGC=true --control-env BUN_JSC_useConcurrentJIT=true \
  --control-env BUN_JSC_thresholdForOptimizeAfterWarmUp=1000 \
  --compare-env BUN_JSC_useConcurrentGC=false --compare-env BUN_JSC_useConcurrentJIT=false \
  --compare-env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000 --seed 79907 -n 6 pi
```

Nine fresh matched production-launcher pairs for Pi, after a warm-up pair, gave 493 / 470 ms to first result, 597 / 549 ms to completion, 415 / 363 ms VM CPU and 256 / 249 MiB peak footprint (previous / current). All nine measured pairs improved on every metric. [Launcher verification](pi-engine-launcher-verification.jsonl)

A separate disk check ran the previous launcher, the updated launcher with --print and the updated launcher with -p. Each published a 164,429,824-byte archive, with 161,869,824 allocated bytes and 32,768 private APFS bytes. All three had mode 0600 and passed all twelve shell checks. The explicit-control reproduction also passed twelve launches spanning Kykeon and QEMU with the current Pi launcher. [Archive checks](pi-engine-archive-check.jsonl) · [Explicit-control smoke run](pi-engine-explicit-control.jsonl)

## Worker and allocator settings on Grok and Codex

Five shuffled measured rounds per CLI followed one warm-up. The worker trial supplied TOKIO_WORKER_THREADS=1 and RAYON_NUM_THREADS=1. The arena trial supplied MALLOC_CONF=narenas:1. A fourth configuration supplied all three. All 48 launches passed. Median complete turns across the four configurations covered 368–372 ms on Grok and 833–835 ms on Codex. Sampled peak footprint differed by less than one MiB per CLI. The trials measured the observable effects of setting those variables; they did not instrument how the pinned binaries configured their pools. Neither launcher changed. [Worker and arena trials](rust-worker-arena-turns.jsonl)

## Prime's per-launch bytecode writes

A diagnostic shell command launched the guest interpreter with bytecode writes and site initialization disabled after the twelve ordinary shell checks. It counted files below /opt/prime/python/lib/python3.11. The installed tree had four bytecode files totalling 33,436 bytes. An ordinary guest ended with 741 files totalling 21,659,170 bytes. With PYTHONDONTWRITEBYTECODE=1 it ended with the original four. The files written by the ordinary guest live in its session filesystem. [Guest inventories](prime-guest-bytecode-inventory.jsonl)

Suppressing those writes lowered the sampled footprint but subsequent interpreter launches had to compile the modules again. During seven measured pairs, Kykeon with writes disabled took a median paired 930 ms longer to finish, used 919 ms more VM CPU, and saved 29 MiB of peak footprint. QEMU's separate complete-turn medians were 1.896 s ordinary and 2.822 s with writes disabled. All 32 launches passed. [Matched Kykeon and QEMU turns](prime-bytecode-write-turns.jsonl)

## Verified Prime bytecode in the shared archive

First, four configurations used separate prefix caches and run directories. The partial alternatives added checked-hash bytecode to private APFS copies of the distribution. Six measured turns per configuration followed a warm-up. Host validation of the cloned source trees contributed to elapsed times. The complete set lowered both elapsed time and VM CPU, and the partial sets had smaller CPU benefits. [Subset trials](prime-bytecode-subsets.jsonl)

| Precompiled modules | Files | Bytecode MiB | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ordinary installation | 0 added | 0 | 1.959 | 1.622 | 429 |
| Standard library | 176 | 4.59 | 1.973 | 1.447 | 424 |
| pandas | 251 | 9.03 | 2.063 | 1.309 | 419 |
| Full startup set | 741 | 20.66 | 1.268 | 0.858 | 400 |

The production packer generates a temporary cache overlay when KYKEON_PRIME_BYTECODE=1 is set, the managed payload needs a new shared archive and a local python3.11 is available. It compiles the listed source files under their guest paths and verifies a digest over the complete ordered list of names and bytecode contents against the pinned Linux CPython 3.11.18 reference. A missing compiler, missing source or mismatched result uses the source payload. Four files supplied by the distribution retain their original contents. All 8,481 installed files and 737 additional bytecode files were checked by SHA-256 in the archive. Host CPython 3.11.15 reproduced the complete reference. Modified and missing source probes were rejected. [Verification results](prime-verified-bytecode-proof.jsonl)

Eight measured production-launcher pairs followed a warm-up; separate cache roots prevented toggling a setting from rebuilding the cache inside the comparison. The source distribution was shared by both. Every tuned launch was faster to first result, completed sooner, used less VM CPU and had a lower peak footprint. [Production verification](prime-verified-bytecode-prefix.jsonl)

| Prime | First result s | Complete turn s | VM CPU s | Peak host VM MiB | Shared prefix MiB | Median private KiB per run archive |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 1.749 | 1.856 | 1.611 | 429.5 | 509.79 | 28 |
| Verified bytecode | 1.054 | 1.166 | 0.847 | 399.7 | 531.06 | 32 |

The shared prefix's logical size grew by 21.27 MiB once. The installed source tree acquired no files. The host compiler and reference list participate in cache invalidation. The ordinary source archive remains the default.

### Mixed-runtime comparison and APFS startup cost

The Linux comparison image adds precisely the 737 generated files to the original OCI layers. All 741 guest bytecode files matched the Kykeon archive, including the four supplied by the installation. Apple Container and QEMU used the corresponding root snapshot. Docker's imported layer IDs matched Apple's manifest. In the first experiment the Docker engine held the normal seven images plus the new image. The host volume reported about 2 GiB available during the comparison. Six measured rounds followed one warm-up, and every round contained all eight runtime and bytecode combinations in shuffled order. All 56 turns passed. [Four-runtime samples](prime-verified-bytecode-four-runtime.jsonl)

| Runtime | First result s, ordinary / verified | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| Kykeon | 2.694 / 3.564 | 2.805 / 3.688 | 1.653 / 0.888 | 429 / 400 |
| Apple Container | 2.604 / 3.815 | 3.379 / 4.488 | 2.031 / 1.497 | 498 / 482 |
| Docker | 1.621 / 0.805 | 1.755 / 0.902 | 1.744 / 0.917 | 4088 / 4088 |
| QEMU microVM | 1.710 / 0.919 | 2.132 / 1.165 | 2.161 / 1.206 | 679 / 650 |

Kykeon's median time to the first VM observation grew from 1.084 to 2.742 s. The cache inodes remained stable after warm-up. A separate trial preceded each Kykeon launch with the same Apple guest. Median host packer time was 0.948 s for the ordinary prefix and 2.178 s for the verified one. A Python call profile attributed the largest delay to BufferedWriter.truncate when padding the completed clone. This call includes flushing Python's buffered data. Processing the agent profile and cloning the file accounted for much less time in the verified warm runs. [Stage timings](prime-verified-bytecode-mixed-profile.jsonl) · [Call profiles](prime-verified-bytecode-packer-profile.jsonl)

Standalone probes cloned the same archive, appended 10 KiB, checked the full tail bytes and measured private APFS allocation. With seven measured rounds, extending with truncate took 452 ms at the padding and close stage, appending zeros 433 ms, and seeking then writing a final byte 410 ms. Explicit writes used 48 KiB private versus 20 KiB with truncate. In a separate six-round test, a clone with pre-reserved space took 373 ms for the update versus 413 ms for the ordinary clone; it used 32 KiB private. Rewriting the prefix densely reduced the update time relative to the existing sparse prefix in a third series. Keeping only the ten largest holes made it slower in that trial. Physical layout and free space varied between experiments. The production packer retains its compact padding and sparse format. [Padding](prime-apfs-clone-padding.jsonl) · [Reserved tail](prime-apfs-reserved-tail.jsonl) · [Prefix layout](prime-bytecode-hole-granularity.jsonl)

The repeat used a dedicated Docker engine containing only the two Prime images. All 56 turns passed again. Median complete-turn seconds (ordinary / verified) were Kykeon 2.740 / 3.934, Apple 3.363 / 4.467, Docker 1.756 / 0.880 and QEMU 2.250 / 1.254. More free disk did not reverse the latency result. The bytecode option remains opt-in. [Two-image engine repeat](prime-verified-bytecode-two-image-engine.jsonl)

Unbuffered syscall probes placed the delay in the first write to the APFS clone. Truncating the file after that write and closing the descriptor were both sub-millisecond at the median. [Syscall samples](prime-apfs-padding-syscalls.jsonl)

In the unbuffered split-write case the median clone took 3.74 ms, the first 10 KiB write took 434 ms, and truncation took 0.05 ms. Padding separate copies of the cached prefix to different boundaries before cloning also left the first write expensive. Five measured rounds produced medians of 541 ms unaligned and 469–648 ms across 4 KiB through 1 MiB alignments. These were file-operation probes and did not execute an agent. [EOF alignment samples](prime-apfs-eof-alignment.jsonl)

Two further live Prime turns checked all twelve shell outputs and hashed the bytecode after agent startup. With precompilation enabled, all 737 added files retained their expected contents. The four distribution-supplied files changed with normal Python writes and stayed intact with bytecode writes disabled. A final ordinary launch restored the default 534,552,064-byte shared archive, checked that it held four bytecode files, and found 741 in the running guest. [Opt-in guest checks](prime-verified-bytecode-live.jsonl) · [Default guest check](prime-default-bytecode-live.jsonl)

### Placement of private writes on APFS

Seven measured rounds wrote 10 KiB to a fresh clone of the ordinary 510 MiB Prime prefix. Median first-write latency was 42 ms at the head, 40 ms in the middle, 40 ms at the tail and 42 ms when appending. The first write remained expensive at every offset relative to the size of the write. The ordinary prefix and the available space differed from the earlier verified-bytecode syscall experiment. These measurements give no reason to move session files ahead of the payload. [Write-offset samples](prime-apfs-write-offset.jsonl)

A second probe tested whether replaying identical bytes at the head or tail of a reusable clone would make its descendants cheaper to append to. Eight measured rounds per template gave median first-write-and-close times of 37.8–38.7 ms, including the unmodified original and pristine clone. Each descendant owned 20 KiB privately after its 10 KiB append. All five templates retained the same SHA-256. [Clone-priming samples](prime-apfs-clone-priming.jsonl)

### Size-limited Prime bytecode caches

Four separate cold builds used the same verified compilation step, then retained either no generated files, files up to 8 KiB, files up to 32 KiB, or all generated files. Each Kykeon turn followed an ordinary Apple Container turn. All 48 turns passed the twelve shell checks. One warm-up per setting was excluded from timing. [Partial-cache samples](prime-small-bytecode-turns.jsonl)

| Maximum bytecode size | Archived pyc files | Extra prefix MiB | First result s | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Ordinary | 4 | 0.00 | 2.514 | 2.625 | 1.644 | 429.6 |
| 8 KiB | 311 | 1.30 | 2.249 | 2.359 | 1.601 | 428.2 |
| 32 KiB | 560 | 5.77 | 2.207 | 2.322 | 1.434 | 423.3 |
| All | 741 | 21.27 | 1.427 | 1.540 | 0.865 | 399.8 |

Small files alone recovered a fraction of the CPU savings. In this series the full cache also gave the shortest median turn. The earlier two Docker-resident four-runtime trials found a latency regression with the same full cache. This series used a freshly built prefix per setting, without a resident Docker VM. It does not isolate which change in host conditions moved the latency result. The ordinary cache remains the default.

### Prime bytecode freshness checks

Two clones of the same verified prefix received writes to the same twelve header bytes in each of the 737 added caches. One retained its checked-hash headers. The other used CPython's timestamp and length from the corresponding source tar member. Both had identical compiled code bodies, a 556,851,712-byte logical prefix and 32 KiB median private storage per run archive. In nine shuffled pairs the timestamp version reached the first result 54 ms sooner, completed 56 ms sooner and used 41 ms less VM CPU at the median paired difference. Both live guests imported a source edit that changed the module's size. [Paired turns and live checks](prime-bytecode-validation-modes.jsonl)

A separate CPython 3.11 check edited a file without changing its length and restored its modification time. The timestamp cache returned the old value; the checked hash returned the new one. The opt-in packer keeps hash validation. [Same-size edit](prime-bytecode-same-metadata.jsonl)

## Deployed unikernel and linked debug image

Release builds keep the fully linked ELF at `unikernel/_build/solo5/main.exe` for address lookup and deploy a stripped `unikernel/dist/agent.hvt`. Development builds keep their previous copy rule. The release file shrank from 40,524,672 to 29,033,552 bytes (28.4%). Both have the same entry point. Every program header has the same type, flags, file offset, addresses, sizes and alignment, and the contents of each file-backed range match by SHA-256, including the Solo5 notes. A clean build from a separate source directory produced the same stripped file by SHA-256 and passed the same checks. [ELF segment checks](release-image-segments.json) · [Clean build](release-image-clean-build.json)

Keeping two independent copies would increase development disk use. The packager clones the linked image, then applies the strip tool's output to the clone using the system rsync's in-place delta transfer. In an isolated pair, the resulting stripped file owned 20 KiB privately and matched the strip tool output byte for byte. [Image allocation](release-image-storage.json)

A fresh Dune fixture tested the previous copy rule, straightforward stripping, and clone-backed stripping with the same linked image and the normal distribution promotion rule. After checking the output bytes, we measured each image file's APFS private allocation immediately before unlinking it, so that extents shared between files were counted when their final owner was removed. Total reclaimable allocation for the linked and packaged image files was **77.30 MiB** with the previous copy rule, **94.03 MiB** with independent stripping, and **66.36 MiB** with clone-backed stripping. This measures the named image files in the fixture and excludes compiler objects and Dune caches. [Per-file reclaimed bytes](release-image-reclaim.json)

All 56 turns in an initial seven-CLI comparison and all 84 in a second series passed. Each turn checked twelve tool outputs. The benchmark shuffled fully linked and compact images within each pair. Across the measured pairs the compact image took 7.8 ms longer to finish in the first series (21 pairs), and 11.8 ms longer in the second (35 pairs). Median paired VM CPU differences were −1.0 and −1.6 ms. Most of the elapsed-time difference appeared before the first result. The linked and deployed files occupied different filesystem locations. [First series](release-image-turns.jsonl) · [Repeat](release-cloned-image-turns.jsonl)

A placement control wrote two fresh full images and two fresh compact images into the same directory, then shuffled all four within each CLI and round. All 96 turns passed on Grok, Pi and Claude. Across 21 measured rounds, averaging the two copies of each format before pairing gave a median compact-minus-full difference of +0.5 ms elapsed, −1.1 ms to first result, −1.4 ms VM CPU, and −0.17 MiB peak host footprint. The elapsed difference was positive in 11 of 21 rounds. The earlier timing gap did not consistently follow the ELF contents. [Fresh-copy control](release-image-placement-turns.jsonl)

The ordinary and compact Dune rules were also exercised in separate fresh deployment directories. Both launch paths pointed at their promoted `dist/agent.hvt`. All 84 turns passed. Across 35 measured pairs the compact deployment took a median 7.7 ms longer to finish and 6.5 ms longer to the first result, with a VM CPU difference of −0.7 ms and a peak-footprint difference of 24 bytes. The release packaging change saves disk; it gives no demonstrated launch-speed improvement. [Matched deployed images](release-image-deployed-pairs.jsonl)

## Mapping the writable kernel image segment

The deployed kernel has a 12,303,360-byte writable, file-backed ELF segment. A temporary HVF tender mapped its aligned pages privately from the kernel snapshot using the existing file-mapping callback. The loader kept its ordinary path for partial pages and zero-filled memory. Five matched rounds followed one warm-up on four agents, with all twelve tool outputs checked. Relative to the installed tender, median paired peak physical footprint fell by 15.6 MiB on Grok, 13.8 MiB on Pi, 19.6 MiB on Claude and 15.6 MiB on Prime. Complete turns took 38.5, 38.2, 27.2 and 26.7 ms longer respectively. [Initial mapping comparison](guest-image-data-mapping.jsonl)

A first follow-up rebuilt several variants too quickly for make to see each source change. An audit reproduced the issue and found the same executable text for all six configurations. We excluded those launch timings from the variant comparison. [Build audit](guest-map-build-audit.json) · [Excluded samples](guest-image-map-unverified-builds.jsonl)

A corrected follow-up forced recompilation and checked eight distinct executable text hashes before running. Its copy control matched the installed tender. Five paired measured rounds per setting on Grok and Claude followed a warm-up, for 96 checked turns. Mapping the full writable segment added 41.7 and 43.9 ms respectively. Mapping just its first 2 MiB added 8.0 and 16.7 ms. Asking macOS to read ahead immediately before the full mapping reduced the complete-turn penalty to 0.2 and 5.7 ms, with 15.6 and 15.9 MiB less peak footprint. First results still arrived 2.6 and 3.8 ms later. The installed tender retains its copy path. [Verified image mapping variants](guest-image-map-window-verified.jsonl)

## Four isolation runtimes with host I/O accounting

All 168 fresh turns passed twelve checked shell commands using the local model fixture. The benchmark included one warm-up and five measured turns per CLI and runtime. Each round shuffled the four runtimes. All used one vCPU and a 4 GiB limit. The dedicated Docker VM remained resident after importing all seven verified OCI images. Pi and OpenCode received the production Kykeon JavaScript engine settings on every runtime. This series uses the compact release image. [All samples](release-resource-four-runtime.jsonl) · [Host, tool versions, executable hashes and OCI layer identities](release-runtime-environment.json)

Each cell gives Kykeon / Apple Container / Docker / QEMU-HVF microVM.

| CLI | First result s | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.448 / 1.354 / 0.316 / 0.472 | 0.888 / 1.928 / 5.803 / 5.863 | 0.358 / 0.730 / 0.479 / 0.669 | 463.7 / 516.7 / 4108.4 / 725.0 |
| claude | 0.686 / 1.204 / 0.473 / 0.523 | 1.172 / 2.068 / 0.844 / 0.859 | 0.957 / 1.057 / 0.828 / 0.888 | 623.7 / 645.0 / 4080.1 / 794.0 |
| grok | 0.289 / 1.096 / 0.266 / 0.270 | 0.400 / 1.846 / 0.438 / 0.363 | 0.223 / 0.662 / 0.407 / 0.419 | 253.9 / 434.6 / 4078.1 / 577.2 |
| muse | 0.529 / 1.450 / 0.439 / 0.514 | 0.954 / 2.007 / 5.482 / 5.633 | 0.582 / 1.058 / 0.872 / 1.091 | 540.5 / 617.7 / 4108.4 / 917.8 |
| pi | 0.476 / 1.065 / 0.376 / 0.410 | 0.553 / 1.773 / 0.488 / 0.463 | 0.356 / 0.730 / 0.472 / 0.489 | 249.1 / 419.0 / 4080.1 / 513.7 |
| opencode | 2.014 / 2.610 / 1.838 / 1.912 | 2.413 / 3.620 / 2.237 / 2.312 | 2.216 / 2.755 / 2.229 / 2.326 | 782.7 / 966.9 / 4080.4 / 1026.6 |
| prime | 1.877 / 2.488 / 1.644 / 1.690 | 1.990 / 3.278 / 1.795 / 2.088 | 1.675 / 2.057 / 1.816 / 2.145 | 429.5 / 497.8 / 4078.1 / 680.0 |

| Kykeon wins by CLI median | First result | Complete turn | VM CPU | Peak host VM |
| --- | ---: | ---: | ---: | ---: |
| apple | 7/7 | 7/7 | 7/7 | 7/7 |
| docker | 0/7 | 3/7 | 6/7 | 7/7 |
| microvm | 1/7 | 3/7 | 6/7 | 7/7 |

The I/O counters come from macOS libproc on the VM process. A new VM starts at zero. The resident Docker VM counters are measured as a difference from immediately before launch. Sampling stops at process exit and can miss final I/O. These counters exclude operations charged to external helpers, including the host archive packer.

| CLI | Page-ins | Disk reads MiB | Disk writes MiB |
| --- | ---: | ---: | ---: |
| codex | 729 / 10 / 0 / 230 | 398.4 / 267.0 / 2.3 / 59.0 | 0.0 / 4.7 / 15.9 / 10.5 |
| claude | 724 / 10 / 0 / 113 | 392.2 / 218.5 / 1.2 / 0.1 | 0.0 / 1.2 / 11.0 / 0.2 |
| grok | 689 / 10 / 0 / 113 | 221.8 / 202.5 / 5.5 / 1.1 | 0.0 / 3.8 / 24.0 / 0.2 |
| muse | 690 / 20 / 0 / 230 | 450.7 / 333.3 / 11.3 / 20.3 | 0.0 / 34.8 / 77.5 / 23.0 |
| pi | 782 / 10 / 0 / 115 | 177.7 / 145.8 / 1.2 / 0.7 | 0.0 / 0.7 / 9.3 / 0.2 |
| opencode | 708 / 10 / 0 / 166 | 255.9 / 173.5 / 1.4 / 2.3 | 0.0 / 37.0 / 15.7 / 1.2 |
| prime | 681 / 10 / 0 / 113 | 23.7 / 196.5 / 2.0 / 3.6 | 0.0 / 24.9 / 34.3 / 19.1 |

After these 168 turns the dedicated Docker VM disk had 16 GiB logical capacity, 6.262 GiB allocated and 4.026 GiB private on APFS. [Docker disk sample](release-resource-docker-disk.json)

Docker peak host memory includes its VM. Individual Docker jobs peaked at 16.1–538.9 MiB inside their cgroups. The page-in count and disk-read bytes describe different macOS counters and should not be converted into each other.

To reproduce, prepare the Docker engine, relay, and QEMU disks as described in [the setup instructions](DOCKER-MICROVM.md#reproduction). Run `compare_runtimes.py -n 5 --seed 17523 --modes apple,docker,kykeon,microvm AGENT` once per CLI. For both Pi and OpenCode add `--env BUN_JSC_useConcurrentGC=false --env BUN_JSC_useConcurrentJIT=false`. For Pi also add `--env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000`.

## Shared archive reads across the seven CLIs

The first series shuffled the six additional CLIs each round (seven measured pairs per CLI). A separate holdout ran consecutive pairs for each CLI (nine measured pairs). The final series shuffled both Kykeon settings, Apple Container, Docker and QEMU together in each round (five measured rounds per CLI). Warm-ups were excluded. All 96, 120 and 210 launches, respectively, checked all twelve shell results. [Interleaved agents](shared-prefix-io-pairs.jsonl) · [Repeated agents](shared-prefix-io-holdout.jsonl) · [Four-runtime trials](shared-prefix-four-runtime-io.jsonl)

The first three columns show median paired changes in complete-turn time, shared minus private; negative values finished sooner. Resource columns use only the mixed-runtime pairs. Disk reads are the separate median values for private and shared mode.

| CLI | Interleaved ms | Repeated ms | Four-runtime ms | VM CPU change ms | Peak footprint change MiB | Disk reads MiB, private / shared |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | -9.2 | -12.6 | -12.6 | -0.9 | -1.38 | 398.4 / 24.8 |
| claude | -1.9 | +7.7 | +5.4 | +11.5 | +1.94 | 392.2 / 24.4 |
| grok | +4.7 | -8.2 | -6.0 | -4.5 | +0.05 | 221.8 / 23.7 |
| muse | -17.3 | +5.0 | +21.8 | +13.3 | +0.50 | 450.7 / 23.7 |
| pi | -28.0 | -8.6 | -11.6 | +2.4 | +0.64 | 177.7 / 23.7 |
| opencode | -15.8 | +16.9 | +5.1 | +8.7 | -1.98 | 255.9 / 23.7 |
| prime | — | — | -358.9 | -48.7 | -0.06 | 302.6 / 23.7 |

Run `compare_runtimes.py --modes kykeon --compare-shared-prefix -n 9` to pair private and shared reads. Adding `--compare-shared-prefix` to the four-runtime reproduction runs each Linux baseline once for each pair of Kykeon launches.

The production launcher now enables verified shared reads for Codex, Grok and Pi alongside Prime. Codex and Pi finished sooner in all three series by median paired difference. Grok finished sooner in every measured repeated and mixed-runtime pair, although its median interleaved pair took 4.7 ms longer. Pi used 2.4 ms more VM CPU in the mixed-runtime trial. Claude, Muse and OpenCode retain private reads by default because full shared reads took longer and used more VM CPU in the four-runtime comparison. Both explicit overrides are supported.

A separate temporary tender kept small reads on the run archive and used the shared file descriptor only for large reads inside the verified boundary. Twenty probes covered matching, unaligned, stale, short and missing inputs under both modes, including reads crossing the private tail. All 126 real turns passed on six CLIs. Restricting reuse to large reads still took more VM CPU than private reads on Claude and OpenCode. We kept the existing tender. [Boundary probes and three-way trial](prefix-stream-only-trial.jsonl)

## Production results with shared reads for four CLIs

All 168 fresh turns passed twelve checked shell commands using the local model fixture. The benchmark included one warm-up and five measured turns per CLI and runtime. Each round shuffled the four runtimes. All used one vCPU and a 4 GiB limit. The dedicated Docker VM remained resident after importing all seven verified OCI images. Pi and OpenCode received the production Kykeon JavaScript engine settings on every runtime. This series uses the compact release image. [All samples](shared-prefix-default-four-runtime.jsonl)

Each cell gives Kykeon / Apple Container / Docker / QEMU-HVF microVM.

| CLI | First result s | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.415 / 1.210 / 0.317 / 0.360 | 0.850 / 1.785 / 5.797 / 5.745 | 0.335 / 0.703 / 0.478 / 0.539 | 463.5 / 517.1 / 4108.5 / 728.0 |
| claude | 0.672 / 1.205 / 0.467 / 0.495 | 1.155 / 2.051 / 0.850 / 0.833 | 0.944 / 1.040 / 0.831 / 0.865 | 625.2 / 644.6 / 4108.5 / 789.0 |
| grok | 0.271 / 1.072 / 0.237 / 0.261 | 0.379 / 1.843 / 0.389 / 0.348 | 0.216 / 0.644 / 0.395 / 0.397 | 254.0 / 434.7 / 4108.5 / 576.2 |
| muse | 0.519 / 1.431 / 0.423 / 0.502 | 0.943 / 2.018 / 5.474 / 5.597 | 0.575 / 1.085 / 0.871 / 1.102 | 540.1 / 618.0 / 4108.5 / 917.8 |
| pi | 0.438 / 1.044 / 0.376 / 0.385 | 0.512 / 1.742 / 0.482 / 0.435 | 0.338 / 0.700 / 0.462 / 0.461 | 249.4 / 419.4 / 4108.5 / 514.2 |
| opencode | 2.060 / 2.651 / 1.824 / 1.930 | 2.468 / 3.548 / 2.227 / 2.299 | 2.258 / 2.601 / 2.213 / 2.342 | 781.9 / 893.6 / 4108.5 / 1022.0 |
| prime | 1.862 / 2.504 / 1.628 / 1.671 | 1.972 / 3.286 / 1.792 / 2.121 | 1.650 / 2.039 / 1.783 / 2.105 | 429.3 / 497.8 / 4108.5 / 681.8 |

| Kykeon wins by CLI median | First result | Complete turn | VM CPU | Peak host VM |
| --- | ---: | ---: | ---: | ---: |
| apple | 7/7 | 7/7 | 7/7 | 7/7 |
| docker | 0/7 | 3/7 | 5/7 | 7/7 |
| microvm | 0/7 | 3/7 | 6/7 | 7/7 |

The I/O counters come from macOS libproc on the VM process. A new VM starts at zero. The resident Docker VM counters are measured as a difference from immediately before launch. Sampling stops at process exit and can miss final I/O. These counters exclude operations charged to external helpers, including the host archive packer.

| CLI | Page-ins | Disk reads MiB | Disk writes MiB |
| --- | ---: | ---: | ---: |
| codex | 717 / 10 / 0 / 113 | 24.4 / 267.0 / 2.5 / 0.4 | 0.0 / 4.7 / 16.4 / 0.2 |
| claude | 724 / 10 / 0 / 113 | 392.2 / 218.5 / 1.4 / 0.0 | 0.0 / 1.3 / 11.6 / 6.7 |
| grok | 685 / 10 / 0 / 113 | 23.7 / 202.4 / 1.4 / 0.1 | 0.0 / 3.8 / 24.6 / 0.2 |
| muse | 689 / 10 / 0 / 115 | 450.7 / 333.2 / 11.3 / 3.5 | 0.0 / 34.8 / 78.2 / 8.9 |
| pi | 678 / 10 / 0 / 113 | 23.7 / 145.8 / 1.2 / 0.1 | 0.0 / 0.9 / 9.9 / 0.2 |
| opencode | 708 / 10 / 0 / 113 | 255.9 / 172.1 / 1.4 / 0.0 | 0.0 / 19.2 / 16.3 / 10.0 |
| prime | 681 / 10 / 0 / 113 | 23.7 / 206.3 / 1.6 / 17.9 | 0.0 / 24.9 / 35.5 / 35.9 |

Docker peak host memory includes its VM. Individual Docker jobs peaked at 16.3–543.9 MiB inside their cgroups. The page-in count and disk-read bytes describe different macOS counters and should not be converted into each other.

To reproduce, prepare the Docker engine, relay, and QEMU disks as described in [the setup instructions](DOCKER-MICROVM.md#reproduction). Run `compare_runtimes.py -n 5 --seed 60133 --modes apple,docker,kykeon,microvm AGENT` once per CLI. For both Pi and OpenCode add `--env BUN_JSC_useConcurrentGC=false --env BUN_JSC_useConcurrentJIT=false`. For Pi also add `--env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000`.

The launcher and VM startup account for much of the remaining first-result gap. The Kykeon VM first appeared in the host sampler 108–270 ms after launching, depending on CLI. QEMU appeared in 10–11 ms and Docker was already running. Measured from first VM observation, Kykeon returned its first result sooner than QEMU on Codex, Grok, Muse, Pi and Prime. Claude still took 53 ms longer and OpenCode took 23 ms longer in that interval. First observation includes sampler delay. Codex and Muse also spent 4.5–5.1 s exiting on Docker and QEMU, which contributes to their complete-turn results.

Fourteen ordinary launches checked default selection and explicit overrides. Ten boundary checks exercised fallback and archive identity. [Default launches](shared-prefix-default-launches.jsonl) · [Boundary checks](shared-prefix-default-boundaries.jsonl) · [Environment and image identities](shared-prefix-default-environment.json)

### Installed and retained storage in the production comparison

| CLI | Cached archive, allocated MiB | One workspace, private MiB | Two workspaces, private MiB | Linux root snapshot, allocated MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 374.04 | 0.035 | 0.070 | 551.00 |
| claude | 368.44 | 0.035 | 0.070 | 547.48 |
| grok | 198.12 | 0.023 | 0.047 | 372.80 |
| muse | 426.98 | 0.023 | 0.047 | 605.81 |
| pi | 154.35 | 0.031 | 0.062 | 329.12 |
| opencode | 232.32 | 0.023 | 0.047 | 406.50 |
| prime | 485.79 | 0.027 | 0.055 | 699.16 |

Across the seven profiles, two retained workspaces each totaled 0.40 MiB private. Each pair coexisted during measurement. The seven cached archives totaled 2.188 GiB allocated, installed payload inputs totaled 2.038 GiB and the deployed guest used 27.69 MiB allocated. The sum for those files is 4.253 GiB. The Linux fixture used 3.430 GiB allocated for unpacked root disks, 0.909 GiB in unique compressed OCI layers, 14.07 MiB for its kernel and 8.20 MiB for its seven QEMU initramfs files, a sum of 4.361 GiB. File sums can count blocks shared through APFS clones twice. They exclude system tools, metadata and build trees. [Workspace and Linux files](shared-prefix-default-storage.jsonl) · [Installed input files](shared-prefix-default-inputs.jsonl)

After the full comparison, the resident Docker VM disk had 6.284 GiB allocated and 4.048 GiB private against a 16 GiB logical capacity. Docker reported 3.444 GB of images with zero retained containers. Its VM disk includes the engine and the guest OS. The dedicated VM was removed after sampling. [Host disk usage](shared-prefix-default-docker-disk.json) · [Docker engine accounting](shared-prefix-default-docker-df.txt)

An independent host-only probe timed the first 10 KiB write into a fresh clone, including open and close. Seven shuffled measured rounds followed a warm-up. Ordinary seek-and-write took 2.43 ms on Grok and 34.81 ms on Prime. Disabling caching took 2.49 and 36.43 ms. Extending the file first took 3.05 and 36.71 ms. Append mode took 3.46 and 35.55 ms. Each result was read back from the clone and checked. None of these flag changes addresses Prime's first-write cost. [First append probes](archive-first-append-flags.jsonl)

## How much of the first-result gap comes from host preparation?

Each prepared turn used a fresh capability token, fresh workspace, and the production launcher's ordinary disk packing, broker registration and arguments. The timed command started at solo5-vmnet. Each control timed the entire normal launcher. Both paths started a new network helper and VM and checked all twelve shell outputs. Preparation in the prepared column happened before the clock started. This estimates the available latency savings from host-side work. It does not measure a deployed speed improvement. Six randomized paired rounds per CLI included one warm-up. [All 84 turns](prepared-workspace-turns.jsonl)

| CLI | Normal first result ms | Prepared first result ms | Median paired first-result saving ms | Median paired complete-turn saving ms |
| --- | ---: | ---: | ---: | ---: |
| codex | 382 | 268 | 110 | 118 |
| claude | 669 | 589 | 93 | 87 |
| grok | 269 | 200 | 67 | 64 |
| muse | 495 | 408 | 92 | 93 |
| pi | 444 | 363 | 81 | 78 |
| opencode | 2055 | 2005 | 80 | 74 |
| prime | 1807 | 1685 | 157 | 155 |

## Read-ahead on the private kernel image

The macOS HVF tender clones the kernel and unlinks its private snapshot before it starts the guest. A bounded read-ahead request on that snapshot overlaps kernel I/O with parsing the manifest, option processing and VM setup. Both tested implementations kept the same snapshot and validations. One retained the ordinary writable-segment copy. The other used a private mapping for aligned full pages of initialized data, with the existing copy path for partial pages or a failed mapping. Guest writes to those mappings use copy-on-write.

The initial trial used five configurations on Grok, Claude and Prime over seven measured rounds after a warm-up. All 120 turns passed. A second trial rebuilt the three selected configurations and ran five measured rounds on each of seven CLIs after a warm-up. All 126 turns passed. Each build checked distinct executable code hashes and matched its control to the existing installed tender. The following values are median within-round differences against that control in the second trial. A positive disk value means macOS charged more read bytes to the tender. Both configurations capped the request at the first 32 MiB of the image. [Five configurations](kernel-snapshot-readahead.jsonl) · [Seven-CLI confirmation](kernel-snapshot-confirmation.jsonl)

| CLI | Read-ahead alone, turn ms | Read-ahead and private mapping, first result ms | Turn ms | VM CPU ms | Peak footprint MiB | Peak RSS MiB | Disk read MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | -42.8 | -42.2 | -38.9 | -6.2 | -16.0 | -12.1 | +3.3 |
| claude | -4.7 | -41.9 | -44.1 | +1.7 | -15.4 | -11.4 | +3.3 |
| grok | -39.1 | -38.7 | -39.6 | +2.0 | -15.5 | -11.6 | +4.0 |
| muse | -34.2 | -38.7 | -43.4 | -4.6 | -15.1 | -11.1 | +4.0 |
| pi | -47.0 | -40.5 | -45.4 | -1.4 | -15.5 | -11.6 | +4.0 |
| opencode | -47.0 | -38.6 | -32.3 | +7.2 | -14.6 | -10.7 | +4.0 |
| prime | -62.7 | -27.6 | -32.0 | -0.7 | -15.7 | -11.7 | +4.0 |

The normal local Solo5 tender now applies the read-ahead hint and the private mapping. The installed binary differs from the trial in one disassembled instruction, the source line number passed to an assertion. On the installed build, the ELF bounds and alignment tests, eight block-device cases, and a three-guest writable-image regression passed. Two live guests modified separate copies of initialized data, verified zeroed BSS and retained their bytes after the launcher image was truncated. A fresh guest read the original values from the restored fixture. The source image remained byte-identical through the guest writes. [Build comparison](kernel-snapshot-production-build.json) · [Three-configuration write checks](kernel-snapshot-write-isolation.jsonl)

## Production comparison after kernel snapshot read-ahead

All 168 fresh turns passed twelve checked shell commands using the local model fixture. The benchmark included one warm-up and five measured turns per CLI and runtime. Each round shuffled the four runtimes. All used one vCPU and a 4 GiB limit. The dedicated Docker VM remained resident after importing all seven verified OCI images. Pi and OpenCode received the production Kykeon JavaScript engine settings on every runtime. This series uses the compact release image. [All samples](kernel-snapshot-four-runtime.jsonl) · [Host and image identities](kernel-snapshot-environment.json)

Each cell gives Kykeon / Apple Container / Docker / QEMU-HVF microVM.

| CLI | First result s | Complete turn s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.409 / 1.276 / 0.351 / 0.428 | 0.854 / 1.843 / 5.830 / 5.860 | 0.380 / 0.781 / 0.548 / 0.651 | 449.1 / 516.3 / 4082.7 / 726.4 |
| claude | 0.628 / 1.197 / 0.491 / 0.516 | 1.102 / 2.055 / 0.886 / 0.849 | 0.923 / 1.031 / 0.855 / 0.901 | 608.9 / 646.8 / 4086.3 / 795.8 |
| grok | 0.279 / 1.191 / 0.466 / 0.305 | 0.394 / 1.930 / 0.851 / 0.441 | 0.233 / 0.691 / 0.476 / 0.465 | 238.5 / 434.8 / 4082.1 / 577.1 |
| muse | 0.515 / 1.597 / 0.457 / 0.862 | 0.947 / 2.221 / 5.506 / 6.076 | 0.609 / 1.174 / 1.053 / 1.463 | 525.2 / 616.3 / 4086.3 / 917.5 |
| pi | 0.446 / 1.110 / 0.405 / 0.433 | 0.529 / 1.793 / 0.514 / 0.502 | 0.383 / 0.769 / 0.501 / 0.529 | 234.0 / 419.7 / 4082.7 / 516.5 |
| opencode | 2.180 / 3.000 / 2.001 / 2.188 | 2.644 / 3.902 / 2.472 / 2.646 | 2.442 / 2.937 / 2.453 / 2.661 | 762.3 / 893.7 / 4101.6 / 1022.5 |
| prime | 1.954 / 2.771 / 1.702 / 1.776 | 2.107 / 3.634 / 1.922 / 2.157 | 1.757 / 2.205 / 1.866 / 2.256 | 414.0 / 498.0 / 4086.3 / 681.1 |

| Kykeon wins by CLI median | First result | Complete turn | VM CPU | Peak host VM |
| --- | ---: | ---: | ---: | ---: |
| apple | 7/7 | 7/7 | 7/7 | 7/7 |
| docker | 1/7 | 3/7 | 6/7 | 7/7 |
| microvm | 4/7 | 5/7 | 6/7 | 7/7 |

The I/O counters come from macOS libproc on the VM process. A new VM starts at zero. The resident Docker VM counters are measured as a difference from immediately before launch. Sampling stops at process exit and can miss final I/O. These counters exclude operations charged to external helpers, including the host archive packer.

| CLI | Page-ins | Disk reads MiB | Disk writes MiB |
| --- | ---: | ---: | ---: |
| codex | 1311 / 20 / 0 / 231 | 28.1 / 267.1 / 2.9 / 10.0 | 0.0 / 4.7 / 16.2 / 0.2 |
| claude | 1317 / 10 / 0 / 113 | 395.5 / 218.5 / 1.3 / 0.0 | 0.0 / 1.3 / 11.0 / 0.2 |
| grok | 1278 / 10 / 0 / 113 | 27.7 / 202.5 / 5.1 / 1.2 | 0.0 / 3.8 / 23.7 / 0.2 |
| muse | 1283 / 10 / 0 / 230 | 454.7 / 333.8 / 13.5 / 264.7 | 0.0 / 34.8 / 77.3 / 35.8 |
| pi | 1275 / 10 / 0 / 115 | 27.7 / 145.7 / 1.0 / 0.0 | 0.0 / 0.9 / 9.5 / 3.6 |
| opencode | 1302 / 10 / 0 / 113 | 259.9 / 171.5 / 1.5 / 9.2 | 0.0 / 11.5 / 16.1 / 0.2 |
| prime | 1275 / 10 / 0 / 230 | 27.7 / 199.1 / 2.8 / 18.6 | 0.0 / 25.0 / 34.7 / 29.9 |

Docker peak host memory includes its VM. Individual Docker jobs peaked at 16.3–540.4 MiB inside their cgroups. The page-in count and disk-read bytes describe different macOS counters and should not be converted into each other.

To reproduce, prepare the Docker engine, relay, and QEMU disks as described in [the setup instructions](DOCKER-MICROVM.md#reproduction). Run `compare_runtimes.py -n 5 --seed 704917 --modes apple,docker,kykeon,microvm AGENT` once per CLI. For both Pi and OpenCode add `--env BUN_JSC_useConcurrentGC=false --env BUN_JSC_useConcurrentJIT=false`. For Pi also add `--env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000`.

A targeted holdout repeated Grok and OpenCode with a fresh seed on the same warmed Docker engine after the longer sessions. Seven measured rounds per CLI followed a warm-up. For Grok, first results took 255 / 247 / 275 ms on Kykeon / Docker / QEMU, and complete turns took 372 / 410 / 374 ms. The first-result ordering against Docker reversed. For OpenCode, first results took 2.076 / 1.910 / 1.966 s and complete turns took 2.523 / 2.360 / 2.428 s. Its small apparent QEMU advantage in the original sample reversed on both timings. The seven-CLI counts describe that series. Neither close comparison establishes a repeatable lead. [All 64 holdout samples](kernel-snapshot-short-holdout.jsonl)

## Forty-eight checked shell operations in a live agent

Each of the seven real CLIs ran four successive twelve-command cycles in distinct subdirectories in a single session. One warm-up and three measured rounds per CLI and configuration yielded 140 verified sessions. The new local tender, the previous tender, Apple Container, the resident Docker Engine and QEMU/HVF were shuffled together in each round. Every runtime received the same guest CLI configuration. The reported later-cycle duration is the median of cycles 2–4 within each session and then the median across the three sessions. It starts at the fixture issuing the first command in a cycle and ends on receipt of its twelfth checked result. The complete session includes fresh launch, initialization, all commands and exit. [Raw sessions and per-cycle timing, CPU and memory](kernel-snapshot-sustained-four-runtime.jsonl)

Each cell is ordered Kykeon / Apple Container / Docker / QEMU-HVF.

| CLI | Complete session s | Later twelve-command cycle s | Session VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 2.048 / 3.139 / 7.080 / 6.978 | 0.416 / 0.451 / 0.411 / 0.374 | 0.782 / 1.302 / 0.918 / 1.006 | 466.2 / 527.8 / 4102.2 / 740.3 |
| claude | 2.441 / 4.426 / 1.756 / 1.661 | 0.438 / 0.778 / 0.310 / 0.278 | 2.277 / 1.944 / 1.731 / 1.711 | 645.5 / 653.6 / 4103.2 / 824.0 |
| grok | 0.572 / 3.844 / 0.661 / 0.576 | 0.076 / 0.679 / 0.086 / 0.058 | 0.431 / 1.101 / 0.706 / 0.615 | 241.6 / 437.8 / 4103.3 / 582.1 |
| muse | 1.960 / 3.303 / 5.472 / 5.773 | 0.361 / 0.434 / 0.523 / 0.390 | 1.262 / 1.940 / 2.127 / 2.046 | 553.2 / 632.3 / 4103.3 / 934.3 |
| pi | 0.599 / 3.700 / 0.594 / 0.535 | 0.044 / 0.630 / 0.037 / 0.028 | 0.455 / 0.958 / 0.565 / 0.563 | 261.3 / 430.5 / 4103.2 / 530.2 |
| opencode | 3.381 / 5.996 / 2.949 / 3.177 | 0.311 / 0.751 / 0.258 / 0.259 | 3.228 / 3.660 / 2.924 / 3.221 | 803.0 / 1127.9 / 4102.6 / 1064.7 |
| prime | 2.191 / 4.927 / 1.916 / 2.766 | 0.083 / 0.550 / 0.043 / 0.198 | 1.902 / 2.249 / 1.908 / 2.844 | 428.2 / 500.2 / 4103.3 / 684.6 |

| Kykeon wins | Complete session | Later cycle | VM CPU | Peak host VM |
| --- | ---: | ---: | ---: | ---: |
| apple | 7/7 | 7/7 | 6/7 | 7/7 |
| docker | 3/7 | 2/7 | 5/7 | 7/7 |
| microvm | 4/7 | 2/7 | 5/7 | 7/7 |

Within-round changes from the previous tender to the new tender in this mixed-runtime series.

| CLI | First result ms | Complete session ms | Later cycle ms | VM CPU ms | Peak host MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| codex | -52.3 | -62.8 | -0.7 | -8.4 | -16.2 |
| claude | -52.2 | -53.1 | +1.2 | +2.0 | -16.3 |
| grok | -35.1 | -38.7 | +0.9 | -0.5 | -15.4 |
| muse | -63.8 | -43.3 | +4.9 | -9.1 | -9.5 |
| pi | -43.3 | -44.6 | -2.0 | -13.6 | -13.7 |
| opencode | -84.8 | -61.9 | +8.7 | +16.7 | -12.6 |
| prime | -39.6 | -40.3 | +0.0 | -2.1 | -16.1 |

Claude used 2.277 s of VM CPU versus Apple's 1.944 s in the 48-command workload. All seven used less VM CPU than Apple in the shorter production series. Codex and Muse's multi-second Linux shutdown times also affect complete-session comparisons. The later-cycle timings isolate tool execution from launch and shutdown. The new kernel mapping consistently changed first-result latency and peak memory, while later-cycle paired changes ranged from −2.0 to +8.7 ms.

Reproduce the longer sessions with `compare_runtimes.py -n 3 --cycles 4 --seed 184039 --modes apple,docker,kykeon,microvm --baseline-tender PATH AGENT` and the same per-CLI guest settings as the short comparison. PATH is the saved executable from before the snapshot change. [Sustained session environment](kernel-snapshot-sustained-environment.json)

The fourteen retained workspaces used 0.40 MiB private across seven separately measured pairs. The immutable archive allocations totaled 2.188 GiB. The deployed kernel remained 29,033,552 bytes. The dedicated Docker engine reported seven images, zero remaining containers, and 3.444 GB of images. Its host VM disk had 6.260 GiB allocated and 4.026 GiB private before removal. [Retained workspaces](kernel-snapshot-workspaces.jsonl) · [Docker disk](kernel-snapshot-docker-disk.json) · [Docker engine](kernel-snapshot-docker-df.txt)

### Investigating repeated tool cycles

An instrumented copy of the production tender sampled the guest instruction pointer, privilege mode and link register approximately every 500 µs. Loadable segments in the symbol-bearing image matched the deployed image. All twelve sessions passed 48 shell checks each. Across the last three cycles in Claude, 2,389 samples landed in the guest kernel and 3,320 in the agent. Two functions performing the lexer’s numeric conversions accounted for 422 kernel samples. On OpenCode, 1,135 samples landed in the kernel and 3,237 in the agent. This instrumentation perturbs execution, so the timing tables use the uninstrumented tender. [Phase and symbol counts](kernel-snapshot-steady-pc.jsonl)

A second trial compared the ordinary root-disk path with two advice policies for archive data. One hinted the first 32 MiB in the selected file. The other hinted up to 4 MiB beyond consecutive large reads. All 108 launches passed. OpenCode took 7.8 and 37.4 ms longer respectively with its private archive. Claude took 5.3 and 19.9 ms longer. Muse's private-archive differences were −2.0 and −3.0 ms. On Muse the shared-prefix configuration with sequential hints took 23.8 ms less than ordinary private reads, but ordinary shared reads also took 12.3 ms less in this cohort and previously took longer in the mixed-runtime validation. Production archive defaults remain as in the seven-CLI shared archive trial. [Archive read-ahead trial](root-disk-readahead.jsonl)


## Copying an ordinary shell word byte directly

The shell lexer’s ordinary-word branch already had the original command string and a valid byte position. It converted the byte into an integer and constructed a one-byte string from that integer. The candidate takes a one-byte substring at the same position. This branch consumes one byte of input and the same amount of lexer fuel. The extraction passed the source-owned Soma checks. Independently compiled versions returned identical token streams, heredoc contents and slot IDs on 70,798 inputs, including all one- and two-byte strings. The control image matched the installed guest byte for byte. Both images were 29,033,552 bytes. [Build identities and coverage](lexer-direct-byte-build.json)

Each row gives median within-round changes with the new lexer. Seven measured pairs followed one warm-up pair per CLI. Every shell output was checked. [Twelve-command turns](lexer-direct-byte-short.jsonl) · [Forty-eight-command sessions](lexer-direct-byte-long.jsonl)

| Shell commands | CLI | First result ms | All tool cycles ms | Complete turn ms | VM CPU ms | Peak VM footprint MiB |
| ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 12 | codex | +4.4 | +1.1 | +1.6 | -3.9 | -0.3 |
| 12 | claude | +2.2 | -49.1 | -40.4 | -40.6 | -0.1 |
| 12 | grok | -1.1 | -1.5 | -1.2 | -3.5 | +0.0 |
| 12 | muse | -5.6 | -0.7 | -4.6 | +3.2 | +0.3 |
| 12 | pi | +5.7 | +0.2 | +1.5 | +0.3 | -0.1 |
| 12 | opencode | -2.7 | -7.6 | -10.7 | -10.8 | +0.2 |
| 12 | prime | +0.0 | +0.7 | -0.6 | +3.1 | +0.2 |
| 48 | claude | -4.3 | -130.0 | -121.7 | -121.8 | +0.4 |
| 48 | opencode | -14.1 | -1.1 | -2.5 | -18.5 | +1.7 |
| 48 | pi | -3.7 | -3.0 | -8.8 | -9.6 | -1.3 |
| 48 | prime | +2.1 | -0.5 | -2.1 | -7.4 | -0.6 |

A native allocation probe parsed the benchmark’s twelve shell commands 200 times per sample using the checked extracted modules. Nine measured paired rounds followed a warm-up. Median CPU seconds fell from 0.1342 to 0.0654 and cumulative OCaml allocation fell from 511,462,496 to 253,059,296 bytes (50.5% less). This measures managed-heap allocation traffic in the lexer on the host. The preceding VM footprint figures include live memory from the complete agent. [Native lexer CPU and allocation](lexer-direct-byte-allocation.jsonl)


The canonical Soma build verified thirteen lexer properties with zero trusted declarations and zero used assumptions. The new property proves equality between the old reconstructed byte and the one-byte substring for every valid input position. The published production image was byte-identical to the tested candidate. [Build record](lexer-direct-byte-production-build.json)

## Current production release across four runtimes

This comparison uses the verified lexer change and the installed HVF tender with bounded read-ahead and private writable mappings. Each CLI ran its ordinary launcher and initialized a fresh jj workspace. Pi and OpenCode received the same JavaScript options on all four runtimes. Docker jobs shared one already-running engine. Kykeon, Apple Container and QEMU created a fresh guest per session. The limits were one vCPU and 4 GiB. The fixture checked every shell output against a local deterministic model. [Environment, images, and build identities](lexer-direct-byte-environment.json)

Each cell is ordered Kykeon / Apple Container / Docker / QEMU-HVF. Peak host memory includes the whole Docker VM. A later cycle measures twelve tool operations inside the same running agent after its first cycle.

### 12 checked shell operations

One warm-up and 5 measured sessions per CLI and runtime yielded 168 validated sessions. [All samples](lexer-direct-byte-four-runtime-short.jsonl)

| CLI | First result s | Complete session s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.373 / 1.215 / 0.315 / 0.366 | 0.810 / 1.791 / 5.808 / 5.742 | 0.339 / 0.730 / 0.502 / 0.546 | 447.8 / 516.4 / 4106.0 / 725.4 |
| claude | 0.632 / 1.232 / 0.475 / 0.520 | 1.099 / 2.080 / 0.852 / 0.854 | 0.934 / 1.074 / 0.824 / 0.894 | 607.1 / 645.1 / 4085.1 / 792.2 |
| grok | 0.240 / 1.102 / 0.251 / 0.256 | 0.346 / 1.855 / 0.428 / 0.345 | 0.214 / 0.648 / 0.399 / 0.393 | 238.3 / 434.7 / 4106.0 / 577.5 |
| muse | 0.535 / 1.430 / 0.453 / 0.498 | 0.966 / 2.025 / 5.501 / 5.598 | 0.593 / 1.064 / 0.968 / 1.080 | 524.5 / 618.0 / 4106.0 / 918.1 |
| pi | 0.407 / 1.060 / 0.376 / 0.390 | 0.479 / 1.749 / 0.488 / 0.446 | 0.338 / 0.698 / 0.465 / 0.473 | 233.3 / 419.5 / 4087.1 / 517.1 |
| opencode | 2.054 / 2.659 / 1.832 / 1.932 | 2.490 / 3.664 / 2.267 / 2.310 | 2.290 / 2.761 / 2.217 / 2.322 | 766.4 / 975.9 / 4106.0 / 1020.4 |
| prime | 1.861 / 2.662 / 1.623 / 1.729 | 1.978 / 3.375 / 1.748 / 2.101 | 1.658 / 2.136 / 1.759 / 2.148 | 413.4 / 497.7 / 4085.1 / 679.3 |

| Kykeon wins by CLI median | First result s | Complete session s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| apple | 7/7 | 7/7 | 7/7 | 7/7 |
| docker | 1/7 | 4/7 | 5/7 | 7/7 |
| microvm | 1/7 | 3/7 | 6/7 | 7/7 |

Individual Docker jobs peaked at 16.0–547.5 MiB inside their cgroups.

### 48 checked shell operations

One warm-up and 3 measured sessions per CLI and runtime yielded 112 validated sessions. [All samples](lexer-direct-byte-four-runtime-long.jsonl)

| CLI | First result s | Complete session s | Later cycle s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| codex | 0.391 / 1.256 / 0.322 / 0.422 | 2.119 / 3.181 / 7.083 / 6.965 | 0.427 / 0.448 / 0.424 / 0.378 | 0.864 / 1.339 / 0.982 / 1.078 | 468.5 / 527.1 / 4106.0 / 742.0 |
| claude | 0.683 / 1.256 / 0.480 / 0.554 | 2.497 / 4.585 / 1.834 / 1.826 | 0.433 / 0.833 / 0.329 / 0.287 | 2.321 / 2.099 / 1.815 / 1.874 | 647.3 / 657.1 / 4106.0 / 827.4 |
| grok | 0.234 / 1.077 / 0.225 / 0.254 | 0.565 / 3.920 / 0.640 / 0.518 | 0.075 / 0.698 / 0.087 / 0.058 | 0.426 / 1.152 / 0.691 / 0.587 | 241.5 / 437.8 / 4106.0 / 579.3 |
| muse | 0.477 / 1.424 / 0.377 / 0.634 | 1.970 / 3.254 / 5.414 / 5.933 | 0.359 / 0.429 / 0.539 / 0.394 | 1.268 / 1.913 / 2.214 / 2.126 | 553.3 / 630.6 / 4106.1 / 933.8 |
| pi | 0.421 / 1.070 / 0.370 / 0.407 | 0.636 / 3.648 / 0.597 / 0.568 | 0.045 / 0.637 / 0.039 / 0.031 | 0.485 / 0.973 / 0.575 / 0.579 | 260.0 / 430.8 / 4106.0 / 529.5 |
| opencode | 2.144 / 2.836 / 1.930 / 2.033 | 3.710 / 6.793 / 3.178 / 3.312 | 0.338 / 0.774 / 0.265 / 0.286 | 3.527 / 4.285 / 3.159 / 3.345 | 804.2 / 1108.3 / 4106.0 / 1043.4 |
| prime | 2.181 / 2.654 / 1.751 / 1.825 | 2.624 / 5.214 / 2.121 / 3.462 | 0.091 / 0.525 / 0.046 / 0.211 | 2.046 / 2.479 / 2.012 / 3.111 | 427.8 / 500.1 / 4106.0 / 684.3 |

| Kykeon wins by CLI median | First result s | Complete session s | Later cycle s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| apple | 7/7 | 7/7 | 7/7 | 6/7 | 7/7 |
| docker | 0/7 | 3/7 | 2/7 | 4/7 | 7/7 |
| microvm | 3/7 | 3/7 | 2/7 | 5/7 | 7/7 |

Individual Docker jobs peaked at 17.0–626.1 MiB inside their cgroups.


Reproduce the short sessions with `compare_runtimes.py -n 5 --seed 802357 --modes apple,docker,kykeon,microvm AGENT` and the long sessions with `-n 3 --cycles 4 --seed 815369`. For Pi and OpenCode, add `--env BUN_JSC_useConcurrentGC=false --env BUN_JSC_useConcurrentJIT=false`. For Pi also add `--env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000`.

The Mac was shared during the tests. Two existing macOS virtualization processes each registered about 200% CPU before and between the series, where 100% represents one logical core. Docker Desktop was also active separately from the dedicated benchmark engine. The benchmark left those workloads running and shuffled runtime order in each measured round. Tight margins varied in repeat series, including Grok versus Docker and OpenCode versus QEMU. Interpret the paired optimization trials independently of differences across benchmarking sessions. [Host load snapshots](lexer-direct-byte-host-load.jsonl)

The deterministic fixture exercises the real CLIs and their shell tools. It excludes remote inference time and the real credential broker’s provider calls. The speed advantage in the shared kernel snapshot primarily affects startup. In the final longer sessions, Kykeon ran the later twelve-command cycle sooner than Docker on Grok and Muse, and sooner than QEMU on Muse and Prime. Claude used 2.321 s of VM CPU compared with 2.099 s on Apple Container.
### Disk usage on the same release

Two completed workspaces per CLI used 0.40 MiB private in total, measured with each pair retained at the same time. One workspace for each agent totaled 0.20 MiB private. The seven cached archives used 2.188 GiB allocated. The installed inputs used 2.038 GiB and the deployed guest used 27.69 MiB. Their sum is 4.253 GiB. The comparable Linux root snapshots, unique compressed OCI layers, kernel and QEMU initramfs files totaled 4.361 GiB. These component sums can count APFS-shared blocks twice and exclude installation tooling. [Workspace and Linux file samples](lexer-direct-byte-workspaces.jsonl) · [Deduplicated inputs](lexer-direct-byte-inputs.jsonl)

After the timing runs the dedicated Docker engine reported seven images and zero containers. Its disk used 6.258 GiB allocated, of which 4.023 GiB was private. The disk includes the engine and guest OS. The benchmark VM was removed after measurement. [Host disk accounting](lexer-direct-byte-docker-disk.json) · [Docker engine accounting](lexer-direct-byte-docker-df.txt)

### Guest memory traversal follow-up

In the later-cycle profiles, guest-memory arithmetic appeared repeatedly in both Claude and OpenCode. The extracted page-boundary function converts native words into arbitrary-precision integers while finding the size of each paged chunk. A host-only probe compared the released function with a native-word formula on ordered, nonnegative positions. It computed the page base by shifting right and left by twelve bits, then limited the count to the smaller of the remaining span and the bytes left in that page. Other inputs used the release path. Both versions returned identical end positions and lengths on 40,990 cases, including signed-word endpoints. On 20,000 synthetic low- and high-address spans per repetition, median CPU time was 140.899 ms for the release and 0.184 ms for the native formula. Cumulative OCaml allocations were 406,530,432 and 480,136 bytes respectively. These are host function costs. The release still uses the checked arithmetic. A source-level refinement proof and an end-to-end guest comparison are outstanding. [Raw boundary and timing data](guest-page-window-host.jsonl)

## Verified guest page traversal across four runtimes

The kernel computes the bytes left in the current guest page using native integer operations. The signed-word proof covers every input, including a span that ends on the final representable address. The reference implementation remains available to the prover. [Source](../../soma/guest_memory.soma) · [Refinement proof](../../soma/guest_memory.exp)

An isolated prototype ran 32 validated sessions over Claude and OpenCode, with one warm-up and seven measured pairs. Median paired session savings were 217 and 102 ms respectively. VM CPU savings were 184 and 98 ms. [Prototype samples](guest-page-window-long-prototype.jsonl)

The project build extracted 388 modules. The release image matched the independent link byte for byte and shrank from 29,033,552 to 29,000,784 bytes. The guest-memory verification has 26 properties and four invariants under the existing trust policy. Native and bytecode tests each passed 67,066 comparisons. Both the new and preceding release exposed an outdated fork-window overlap expectation in the frozen reference. The reference now models the precedence already shipped in commit 094c6b1. Million-piece and million-pointer tests passed. [Build and regression evidence](guest-page-window-build.json)

In a separate host test, the two actual extracted modules agreed on 40,990 spans. On 20,000 synthetic spans the median CPU time fell from 142.690 to 0.231 ms and cumulative OCaml allocation from 406,530,432 to 480,136 bytes. The session measurements below cover the whole agent and VM. [Extracted-module measurements](guest-page-window-extracted-host.jsonl)

All four runtimes used one vCPU, 4 GiB and a deterministic local model. The installed tender was identical for both Kykeon images. Both Pi and OpenCode used the same JavaScript settings on all runtimes as the preceding release. Each Docker job started in a warm dedicated VM. Only the current agent image was installed, then removed and its disk space trimmed after both workloads. Jobs were sequential. The host had unrelated running VMs so small timing differences are sensitive to load. [Host load and disk samples](guest-page-window-host-state.jsonl)

Across both workloads, Kykeon finished sooner and peaked lower in host VM memory than Apple for every CLI. At 48 commands, Claude used 2.047 s of VM CPU versus 2.011 s on Apple. Kykeon finished the longer sessions sooner than Docker and QEMU for three of seven CLIs each. Codex and Muse include multi-second Linux shutdowns. Later cycles isolate tool execution within the same running agent.

### 12 commands on the verified page traversal release

Each CLI ran one warm-up and three measured rounds of each runtime and the prior Kykeon guest. Runtime order was shuffled within each round. Times are seconds. Each cell gives the medians for Kykeon / Apple Container / Docker / QEMU-HVF. [All release and control samples](guest-page-window-four-runtime-short.jsonl)

| CLI | first | total | CPU | peak MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 0.388 / 1.339 / 0.343 / 0.404 | 0.847 / 1.958 / 5.848 / 5.815 | 0.376 / 0.784 / 0.540 / 0.630 | 447.7 / 516.1 / 3646.2 / 727.8 |
| claude | 0.617 / 1.209 / 0.468 / 0.516 | 1.046 / 2.016 / 0.839 / 0.864 | 0.885 / 1.077 / 0.813 / 0.904 | 609.1 / 647.0 / 3251.5 / 792.4 |
| grok | 0.231 / 1.085 / 0.238 / 0.261 | 0.332 / 1.825 / 0.388 / 0.354 | 0.206 / 0.626 / 0.397 / 0.388 | 238.5 / 434.7 / 3498.6 / 574.3 |
| muse | 0.454 / 1.426 / 0.424 / 0.491 | 0.859 / 1.979 / 5.461 / 5.568 | 0.544 / 1.032 / 0.875 / 1.028 | 524.4 / 617.7 / 3645.3 / 917.5 |
| pi | 0.400 / 1.058 / 0.374 / 0.400 | 0.468 / 1.763 / 0.474 / 0.458 | 0.333 / 0.716 / 0.462 / 0.487 | 233.7 / 419.5 / 3415.9 / 515.8 |
| opencode | 2.038 / 2.715 / 1.832 / 1.947 | 2.443 / 3.675 / 2.257 / 2.327 | 2.256 / 2.860 / 2.245 / 2.364 | 768.5 / 972.0 / 3413.8 / 1014.8 |
| prime | 1.866 / 2.595 / 1.662 / 1.751 | 1.981 / 3.323 / 1.803 / 2.042 | 1.706 / 2.145 / 1.799 / 2.154 | 414.0 / 497.9 / 3488.1 / 681.6 |

| Baseline | Lower first | Lower total | Lower CPU | Lower peak MiB |
| --- | ---: | ---: | ---: | ---: |
| Previous Kykeon guest | 7/7 | 6/7 | 5/7 | 3/7 |
| Apple Container | 7/7 | 7/7 | 7/7 | 7/7 |
| Docker | 1/7 | 4/7 | 5/7 | 7/7 |
| QEMU-HVF | 4/7 | 4/7 | 7/7 | 7/7 |

Number of CLIs for which Kykeon was lower in all three matched rounds.

| Baseline | Session | VM CPU | Peak host memory |
| --- | ---: | ---: | ---: |
| Previous Kykeon guest | 4/7 | 4/7 | 1/7 |
| Apple Container | 7/7 | 7/7 | 7/7 |
| Docker | 3/7 | 5/7 | 7/7 |
| QEMU-HVF | 3/7 | 6/7 | 7/7 |

Docker ran one job at a time inside the dedicated engine. Host VM footprint includes the engine and guest OS. The incremental column is the sampled increase over that process immediately before each job. The cgroup column measures the job inside Linux. Values are medians.

| CLI | Whole engine peak MiB | Engine increase MiB | Job cgroup peak MiB | Job cgroup CPU s |
| --- | ---: | ---: | ---: | ---: |
| codex | 3646.2 | 0.0 | 34.3 | 0.245 |
| claude | 3251.5 | 0.0 | 216.0 | 0.616 |
| grok | 3498.6 | 0.1 | 16.3 | 0.158 |
| muse | 3645.3 | 0.1 | 128.1 | 0.476 |
| pi | 3415.9 | 0.0 | 67.0 | 0.275 |
| opencode | 3413.8 | 0.9 | 530.4 | 2.017 |
| prime | 3488.1 | 4.0 | 97.7 | 1.522 |

Median of three within-round differences (new guest minus previous guest).

| CLI | Session ms | VM CPU ms | Peak MiB |
| --- | ---: | ---: | ---: |
| codex | -5.6 | +5.8 | +0.1 |
| claude | -68.2 | -69.2 | -1.1 |
| grok | -14.9 | -6.0 | +0.2 |
| muse | -37.3 | -22.3 | -0.6 |
| pi | -15.4 | -16.9 | +0.0 |
| opencode | -29.4 | -29.8 | +2.4 |
| prime | -26.6 | +12.4 | -0.0 |

### 48 commands on the verified page traversal release

Each CLI ran one warm-up and three measured rounds of each runtime and the prior Kykeon guest. Runtime order was shuffled within each round. Times are seconds. Each cell gives the medians for Kykeon / Apple Container / Docker / QEMU-HVF. [All release and control samples](guest-page-window-four-runtime-long.jsonl)

| CLI | first | total | CPU | peak MiB | later cycle |
| --- | ---: | ---: | ---: | ---: | ---: |
| codex | 0.369 / 1.258 / 0.303 / 0.435 | 2.063 / 3.222 / 7.066 / 6.948 | 0.784 / 1.334 / 0.885 / 1.009 | 465.4 / 528.5 / 3646.2 / 743.3 | 0.421 / 0.459 / 0.423 / 0.370 |
| claude | 0.610 / 1.266 / 0.479 / 0.523 | 2.227 / 4.427 / 1.793 / 1.748 | 2.047 / 2.011 / 1.763 / 1.790 | 646.2 / 653.1 / 3247.0 / 827.7 | 0.382 / 0.778 / 0.318 / 0.294 |
| grok | 0.247 / 1.146 / 0.239 / 0.258 | 0.569 / 3.864 / 0.688 / 0.534 | 0.418 / 1.049 / 0.707 / 0.604 | 241.3 / 437.7 / 3498.3 / 582.4 | 0.073 / 0.661 / 0.094 / 0.060 |
| muse | 0.483 / 1.492 / 0.459 / 0.884 | 2.048 / 3.584 / 5.490 / 5.948 | 1.334 / 2.218 / 2.411 / 2.436 | 555.1 / 630.7 / 3643.3 / 935.2 | 0.375 / 0.484 / 0.668 / 0.440 |
| pi | 0.413 / 1.057 / 0.372 / 0.400 | 0.603 / 3.672 / 0.594 / 0.550 | 0.462 / 0.986 / 0.561 / 0.578 | 263.3 / 430.0 / 3415.8 / 529.5 | 0.041 / 0.636 / 0.037 / 0.030 |
| opencode | 1.997 / 2.666 / 1.851 / 2.095 | 3.347 / 6.113 / 2.998 / 3.302 | 3.191 / 4.002 / 2.975 / 3.291 | 800.6 / 1115.1 / 3405.7 / 1035.1 | 0.289 / 0.761 / 0.266 / 0.273 |
| prime | 1.983 / 2.754 / 1.708 / 2.032 | 2.388 / 5.144 / 2.034 / 3.087 | 2.058 / 2.391 / 1.985 / 3.163 | 428.8 / 500.2 / 3479.9 / 686.3 | 0.087 / 0.537 / 0.046 / 0.208 |

| Baseline | Lower first | Lower total | Lower CPU | Lower peak MiB | Lower later cycle |
| --- | ---: | ---: | ---: | ---: | ---: |
| Previous Kykeon guest | 4/7 | 5/7 | 6/7 | 4/7 | 7/7 |
| Apple Container | 7/7 | 7/7 | 6/7 | 7/7 | 7/7 |
| Docker | 0/7 | 3/7 | 4/7 | 7/7 | 3/7 |
| QEMU-HVF | 5/7 | 3/7 | 6/7 | 7/7 | 2/7 |

Number of CLIs for which Kykeon was lower in all three matched rounds.

| Baseline | Session | VM CPU | Peak host memory |
| --- | ---: | ---: | ---: |
| Previous Kykeon guest | 3/7 | 4/7 | 1/7 |
| Apple Container | 7/7 | 6/7 | 6/7 |
| Docker | 3/7 | 4/7 | 7/7 |
| QEMU-HVF | 3/7 | 5/7 | 7/7 |

Docker ran one job at a time inside the dedicated engine. Host VM footprint includes the engine and guest OS. The incremental column is the sampled increase over that process immediately before each job. The cgroup column measures the job inside Linux. Values are medians.

| CLI | Whole engine peak MiB | Engine increase MiB | Job cgroup peak MiB | Job cgroup CPU s |
| --- | ---: | ---: | ---: | ---: |
| codex | 3646.2 | 0.0 | 41.6 | 0.555 |
| claude | 3247.0 | 4.1 | 244.8 | 1.535 |
| grok | 3498.3 | 0.2 | 17.2 | 0.393 |
| muse | 3643.3 | 9.8 | 133.1 | 1.588 |
| pi | 3415.8 | 0.0 | 75.7 | 0.374 |
| opencode | 3405.7 | 0.6 | 527.5 | 2.729 |
| prime | 3479.9 | 1.7 | 97.7 | 1.660 |

Median of three within-round differences (new guest minus previous guest).

| CLI | Session ms | VM CPU ms | Peak MiB |
| --- | ---: | ---: | ---: |
| codex | +5.0 | +2.6 | -0.7 |
| claude | -195.6 | -200.7 | -3.0 |
| grok | -4.4 | -11.6 | -0.2 |
| muse | -26.7 | -42.9 | +1.4 |
| pi | -32.4 | -22.9 | +2.3 |
| opencode | -115.0 | -108.0 | -0.2 |
| prime | +49.9 | +18.0 | +1.4 |

Run the comparison with `compare_runtimes.py -n 3 --cycles 4 --seed 185721 --modes kykeon,apple,docker,microvm --baseline-image PREVIOUS_GUEST AGENT`. For twelve commands use `--cycles 1 --seed 268135`. Prepare the Docker image with `prepare_docker.py AGENT`. For Pi and OpenCode pass `--env BUN_JSC_useConcurrentGC=false --env BUN_JSC_useConcurrentJIT=false`. Pi additionally used `--env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000`. Remote model latency is outside these workloads.

### Storage on the page traversal release

Seven completed workspaces used 0.20 MiB private in total. Two simultaneous workspaces for each CLI, measured one pair at a time, totaled 0.40 MiB private. The seven cached archives used 2.188 GiB allocated, deduplicated input files used 2.038 GiB, and the shipped kernel used 27.66 MiB allocated. These components total 4.253 GiB versus 4.361 GiB for the matching Linux fixture. File sums can count shared APFS extents twice. The measured inputs exclude installation tools and build directories. [Workspaces and Linux storage](guest-page-window-workspaces.jsonl) · [Installed inputs](guest-page-window-inputs.jsonl)

The dedicated Docker VM with one agent image installed used 1.16–1.64 GiB of private disk immediately after a workload. The earlier seven-image engine used 4.02 GiB private. The benchmark VM was deleted after the comparisons. [Per-job host storage](guest-page-window-host-state.jsonl) · [Seven-image fixture](lexer-direct-byte-docker-disk.json)

### Independent 48-command holdout and browser memory routines

The release, prior guest, and a third guest using the browser project’s AArch64 memory-fill routine ran in shuffled order. One warm-up and five measured pairs per CLI yielded 126 full sessions and 6,048 checked shell results. Each table reports the median within-round difference. Negative values indicate a reduction. [Holdout samples](guest-page-window-fill-holdout.jsonl)

Verified page traversal release minus the prior guest.

| CLI | First result ms | Session ms | VM CPU ms | Peak MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | +1.1 | -12.9 | -4.8 | -0.9 |
| claude | -42.0 | -179.0 | -170.5 | -3.6 |
| grok | -0.9 | -17.2 | -18.4 | +0.0 |
| muse | -17.2 | -72.3 | -67.6 | -5.0 |
| pi | -3.1 | -17.3 | -22.1 | +0.3 |
| opencode | -12.0 | -82.4 | -83.1 | -1.3 |
| prime | -42.5 | -21.6 | +13.2 | +1.5 |

Browser memory-fill routine minus the page traversal release.

| CLI | First result ms | Session ms | VM CPU ms | Peak MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | +0.1 | -14.8 | -13.6 | -0.2 |
| claude | +0.3 | +8.4 | +16.0 | +1.0 |
| grok | +3.9 | +15.4 | +3.2 | -0.2 |
| muse | +6.3 | +11.9 | -3.7 | -3.0 |
| pi | -2.3 | -0.1 | -6.6 | -2.4 |
| opencode | +2.8 | -26.4 | -19.3 | +2.2 |
| prime | +12.2 | -6.2 | +0.8 | -0.1 |

A preceding 64-session screen also tested the browser project’s copy routine and the combination of copy and fill on four agents. Source verification was running concurrently during that screen. Only the fill routine advanced to the independent holdout. [Initial screen](guest-bulk-copy-screen.jsonl) · [Source and candidate identities](guest-bulk-copy-build.json)

The release finished sooner than the prior guest for all seven CLIs in this holdout. Prime used 13.2 ms more VM CPU, consistent with its 18.0 ms increase in the four-runtime comparison. Its elapsed-time change varied from 21.6 ms faster here to 49.9 ms slower there. The browser fill routine saved 26.4 ms on OpenCode and 14.8 ms on Codex, while Claude, Grok and Muse took longer. The deployed kernel continues to use its existing fill routine.

### Remaining CPU costs on the verified release

An instrumented tender sampled twelve more sessions across Claude, OpenCode, Pi and Prime. The release image’s loadable segments matched the debug symbols, and every session passed its 48 output checks. During Claude’s later cycles, 115 of 1,584 guest-kernel samples landed in two shell lexer numeric conversions. Prime startup spent 233 of 1,212 kernel samples in memcpy and 193 in the guest buffer copy function. OpenCode’s later cycles had 57 of 930 kernel samples in the wall-clock function. These counts identify candidates to test separately from the timing runs. [Per-phase samples and callers](guest-page-window-steady-pc.jsonl)

The previous guest used for reproduction is available locally at `build/benchmark-tools/guest-before-native-page-window.hvt`. [Measured image identities](guest-page-window-build.json)

## Shell byte conversion release across four runtimes

Across 280 randomized sessions with 8,400 checked command results, Kykeon finished sooner and used less VM CPU and peak host VM memory than Apple Container on all seven CLIs at both lengths, comparing per-CLI medians. Its full-session median beat warm Docker on three CLIs at both lengths and QEMU on four at 12 commands and three at 48. At 48 commands it returned the final tool result sooner than Docker on two CLIs. Three measured rounds per cell and concurrent host load limit the precision of narrow margins.

The lexer was rebuilding the four bytes used to recognize an unquoted `[[` each time it finished a word. The twelve fixture commands caused 77 such word completions, accounting for 308 of 320 calls converting a number to a character. The release builds the marker once. Shell word classification and scanning now use the standard byte lookup. A source theorem shows it returns the original numeric value for every character. [Lexer](../../soma/shell_lexer.soma) · [Word policies and proof](../../soma/shell_words.exp)

The isolated extracted lexer gave identical token streams, heredocs and slots on 70,798 inputs. Over 2,400 fixture commands the prior parser used 65.726 ms CPU and allocated 253,059,296 bytes. Hoisting the marker used 40.237 ms and 154,129,696 bytes. Both changes together used 12.920 ms and 51,057,696 bytes. These are native parser costs. In seven paired 48-command Claude sessions the marker change alone saved 35.2 ms elapsed and 52.9 ms VM CPU, with a 1.0 MiB increase in median paired peak memory. [Native samples](shell-byte-code-native.jsonl) · [Marker-only Claude sessions](shell-bracket-hoist-pairs.jsonl) · [Build and checks](shell-byte-code-build.json)

Seven real CLIs used the deterministic local model, one vCPU, 4 GiB, and 12 or 48 checked shell operations. One warm-up and three measured shuffled rounds included the previous guest alongside all four runtimes. Docker stayed running with just the current agent image installed. Kykeon, Apple and QEMU started a guest per session. Pi and OpenCode had matching JavaScript settings on all platforms. Codex and Muse total times include Linux shutdown. Unrelated VMs were running on this host. [Host load and Docker disk](shell-byte-code-host-state.jsonl)

### 12 checked commands with the shell byte conversion release

Per-CLI medians in order Kykeon / Apple Container / Docker / QEMU-HVF. The MiB·s integral uses trapezoids between the first and last host VM memory observations. Each raw sample records the observation interval. [All 140 sessions](shell-byte-code-four-runtime-short.jsonl)

| CLI | First result s | Last result s | Session s | VM CPU s | Peak MiB | Measured MiB·s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | 0.378 / 1.229 / 0.318 / 0.365 | 0.775 / 1.593 / 0.731 / 0.708 | 0.817 / 1.810 / 5.828 / 5.755 | 0.336 / 0.746 / 0.534 / 0.581 | 447.4 / 516.6 / 3650.4 / 726.6 | 221 / 615 / 21239 / 3992 |
| claude | 0.663 / 1.290 / 0.515 / 0.562 | 1.050 / 2.022 / 0.838 / 0.875 | 1.101 / 2.154 / 0.916 / 0.937 | 0.891 / 1.169 / 0.897 / 0.965 | 607.9 / 650.0 / 3289.2 / 790.3 | 418 / 911 / 2985 / 541 |
| grok | 0.248 / 1.158 / 0.263 / 0.278 | 0.320 / 1.795 / 0.354 / 0.338 | 0.357 / 1.933 / 0.440 / 0.378 | 0.217 / 0.682 / 0.426 / 0.424 | 238.4 / 434.7 / 3550.0 / 576.6 | 36 / 606 / 1535 / 137 |
| muse | 0.463 / 1.454 / 0.413 / 0.488 | 0.797 / 1.883 / 0.961 / 0.855 | 0.883 / 2.060 / 5.455 / 5.600 | 0.561 / 1.090 / 0.939 / 1.080 | 525.0 / 618.0 / 3650.4 / 919.1 | 309 / 811 / 19873 / 4737 |
| pi | 0.449 / 1.137 / 0.387 / 0.450 | 0.492 / 1.726 / 0.435 / 0.500 | 0.520 / 1.831 / 0.493 / 0.516 | 0.358 / 0.790 / 0.473 / 0.526 | 225.3 / 419.6 / 3520.5 / 515.8 | 56 / 552 / 1696 / 184 |
| opencode | 2.066 / 2.731 / 1.886 / 2.001 | 2.392 / 3.443 / 2.178 / 2.319 | 2.480 / 3.719 / 2.315 / 2.406 | 2.323 / 2.887 / 2.298 / 2.437 | 765.9 / 970.1 / 3520.4 / 1028.7 | 1187 / 2187 / 8147 / 1758 |
| prime | 1.929 / 2.607 / 1.696 / 1.769 | 1.999 / 3.136 / 1.734 / 1.952 | 2.037 / 3.347 / 1.841 / 2.114 | 1.718 / 2.138 / 1.849 / 2.194 | 413.5 / 497.8 / 3547.4 / 681.9 | 423 / 1279 / 6504 / 1119 |

Number of CLIs whose Kykeon median was lower.

| Compared with | First result s | Last result s | Session s | VM CPU s | Peak MiB | Measured MiB·s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Apple Container | 7/7 | 7/7 | 7/7 | 7/7 | 7/7 | 7/7 |
| Docker | 1/7 | 2/7 | 3/7 | 6/7 | 7/7 | 7/7 |
| QEMU-HVF | 3/7 | 3/7 | 4/7 | 7/7 | 7/7 | 7/7 |
| Prior Kykeon | 4/7 | 5/7 | 5/7 | 6/7 | 6/7 | 6/7 |

Median within-round difference for the new guest minus the prior guest.

| CLI | Session ms | VM CPU ms | Peak MiB | Measured MiB·s |
| --- | ---: | ---: | ---: | ---: |
| codex | +13.8 | -5.3 | -0.0 | -1.9 |
| claude | -73.3 | -39.8 | -0.4 | -32.5 |
| grok | +1.6 | -3.3 | -0.2 | -0.9 |
| muse | -2.6 | +2.2 | -0.8 | +2.4 |
| pi | +10.7 | -3.5 | -5.0 | -0.3 |
| opencode | -0.1 | +1.5 | +0.3 | -0.6 |
| prime | +25.1 | -8.1 | -0.6 | -6.4 |

The Docker host VM includes its engine and OS. The signed incremental integral subtracts the pre-job VM footprint throughout the observation interval and can be negative. The Linux cgroup peak covers the individual job.

| CLI | Docker incremental MiB·s | Docker job peak MiB | Docker job CPU s |
| --- | ---: | ---: | ---: |
| codex | 0.0 | 35.7 | 0.239 |
| claude | 0.0 | 215.3 | 0.683 |
| grok | 0.0 | 16.3 | 0.170 |
| muse | 0.2 | 126.2 | 0.520 |
| pi | 0.0 | 66.8 | 0.286 |
| opencode | 0.2 | 540.6 | 2.086 |
| prime | 0.0 | 97.7 | 1.533 |

### 48 checked commands with the shell byte conversion release

Per-CLI medians in order Kykeon / Apple Container / Docker / QEMU-HVF. The MiB·s integral uses trapezoids between the first and last host VM memory observations. Each raw sample records the observation interval. [All 140 sessions](shell-byte-code-four-runtime-long.jsonl)

| CLI | First result s | Last result s | Session s | VM CPU s | Peak MiB | Measured MiB·s | Later cycle s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | 0.409 / 1.310 / 0.357 / 0.688 | 2.143 / 3.130 / 2.128 / 2.186 | 2.201 / 3.403 / 7.232 / 7.272 | 0.869 / 1.465 / 1.046 / 1.261 | 466.7 / 528.0 / 3650.4 / 738.9 | 837 / 1414 / 26374 / 5048 | 0.441 / 0.479 / 0.450 / 0.383 |
| claude | 0.637 / 1.321 / 0.507 / 0.624 | 2.157 / 4.455 / 1.839 / 1.920 | 2.196 / 4.587 / 1.922 / 1.991 | 2.016 / 2.139 / 1.891 / 2.047 | 649.6 / 653.5 / 3275.1 / 833.3 | 1137 / 2488 / 6285 / 1370 | 0.396 / 0.834 / 0.342 / 0.323 |
| grok | 0.258 / 1.280 / 0.263 / 0.299 | 0.568 / 3.944 / 0.666 / 0.556 | 0.603 / 4.093 / 0.757 / 0.596 | 0.443 / 1.152 / 0.770 / 0.657 | 241.5 / 437.7 / 3548.5 / 580.4 | 92 / 1510 / 2669 / 257 | 0.077 / 0.684 / 0.104 / 0.066 |
| muse | 0.468 / 1.445 / 0.440 / 0.498 | 1.901 / 3.268 / 2.844 / 2.102 | 1.991 / 3.453 / 5.483 / 5.604 | 1.306 / 2.099 / 2.298 / 2.123 | 551.2 / 630.8 / 3650.4 / 934.8 | 906 / 1693 / 19960 / 4806 | 0.366 / 0.465 / 0.563 / 0.413 |
| pi | 0.434 / 1.110 / 0.393 / 0.422 | 0.608 / 3.621 / 0.570 / 0.569 | 0.638 / 3.742 / 0.632 / 0.583 | 0.480 / 1.045 / 0.606 / 0.621 | 261.3 / 431.4 / 3520.5 / 529.5 | 88 / 1369 / 2209 / 226 | 0.044 / 0.641 / 0.043 / 0.034 |
| opencode | 2.206 / 2.845 / 1.907 / 2.193 | 3.643 / 5.822 / 3.053 / 3.390 | 3.705 / 6.375 / 3.154 / 3.447 | 3.513 / 4.261 / 3.128 / 3.436 | 803.6 / 1148.2 / 3519.3 / 1029.5 | 2102 / 5090 / 11057 / 2708 | 0.318 / 0.769 / 0.268 / 0.282 |
| prime | 1.885 / 2.622 / 1.681 / 1.815 | 2.189 / 4.821 / 1.859 / 2.611 | 2.249 / 5.025 / 1.957 / 2.862 | 1.945 / 2.379 / 1.974 / 2.979 | 428.2 / 500.3 / 3547.3 / 683.5 | 523 / 2105 / 6925 / 1584 | 0.077 / 0.549 / 0.046 / 0.203 |

Number of CLIs whose Kykeon median was lower.

| Compared with | First result s | Last result s | Session s | VM CPU s | Peak MiB | Measured MiB·s | Later cycle s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Apple Container | 7/7 | 7/7 | 7/7 | 7/7 | 7/7 | 7/7 | 7/7 |
| Docker | 1/7 | 2/7 | 3/7 | 5/7 | 7/7 | 7/7 | 3/7 |
| QEMU-HVF | 3/7 | 3/7 | 3/7 | 6/7 | 7/7 | 7/7 | 2/7 |
| Prior Kykeon | 4/7 | 4/7 | 3/7 | 4/7 | 4/7 | 4/7 | 6/7 |

Median within-round difference for the new guest minus the prior guest.

| CLI | Session ms | VM CPU ms | Peak MiB | Measured MiB·s |
| --- | ---: | ---: | ---: | ---: |
| codex | +0.4 | -17.4 | -1.4 | -1.3 |
| claude | -165.6 | -158.4 | +2.9 | -104.8 |
| grok | +9.8 | -2.6 | +0.2 | -0.7 |
| muse | +4.3 | +17.6 | -3.2 | +4.6 |
| pi | +0.2 | -8.2 | +0.4 | -3.1 |
| opencode | +16.2 | +10.1 | +2.1 | -19.2 |
| prime | -55.8 | -34.3 | -0.4 | -14.6 |

The Docker host VM includes its engine and OS. The signed incremental integral subtracts the pre-job VM footprint throughout the observation interval and can be negative. The Linux cgroup peak covers the individual job.

| CLI | Docker incremental MiB·s | Docker job peak MiB | Docker job CPU s |
| --- | ---: | ---: | ---: |
| codex | 0.2 | 41.4 | 0.654 |
| claude | 3.7 | 239.2 | 1.658 |
| grok | 0.3 | 17.2 | 0.426 |
| muse | 29.8 | 126.5 | 1.516 |
| pi | 0.0 | 73.9 | 0.398 |
| opencode | 12.6 | 539.4 | 2.866 |
| prime | 0.2 | 97.7 | 1.627 |

From the Kykeon checkout, reproduce with `python3 bench/coding-agents/compare_runtimes.py --modes kykeon,apple,docker,microvm --baseline-image build/benchmark-tools/guest-before-shell-byte-code.hvt -n 3 --cycles 4 --seed 571863 AGENT`. For 12 commands use `--cycles 1 --seed 307142`. Pass `--env BUN_JSC_useConcurrentGC=false --env BUN_JSC_useConcurrentJIT=false` for Pi and OpenCode, and `--env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000` for Pi.

### Coverage of host memory measurements

Median percentage of complete session wall time between the first and last VM footprint samples, across all measured trials. Docker’s existing VM can be sampled from command launch. A fresh VM is observed after its host process appears and its final sample precedes process exit.

| Commands | Kykeon | Apple Container | Docker | QEMU-HVF |
| ---: | ---: | ---: | ---: | ---: |
| 12 | 81.2% | 93.9% | 99.6% | 99.1% |
| 48 | 89.7% | 96.7% | 99.8% | 99.2% |

### Independent 48-command Kykeon confirmation

A second shuffle ran 126 sessions across three guest images under the same tender. Each CLI had one warm-up and five measured rounds. All 6,048 command outputs passed. Negative values mean the new release used less. Each entry is the median of the five within-round differences. [Individual sessions](shell-byte-code-holdout.jsonl)

| CLI | Session vs previous, ms | VM CPU vs previous, ms | Peak vs previous, MiB | Session vs marker-only, ms | VM CPU vs marker-only, ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| codex | -3.5 | -6.3 | -0.4 | +2.0 | -11.3 |
| claude | -154.1 | -170.7 | +0.0 | -134.6 | -142.0 |
| grok | -19.6 | -19.4 | -0.5 | -4.7 | -7.4 |
| muse | -1.4 | -11.5 | -1.5 | +34.3 | +4.8 |
| pi | -6.5 | +0.5 | +0.3 | -9.3 | -1.3 |
| opencode | -43.6 | -42.5 | -0.7 | -22.6 | -29.8 |
| prime | -30.3 | -28.1 | -1.2 | -76.8 | -33.9 |

### Disk occupied by seven installed agents and their workspaces

The deployed Kykeon image is 28,738,640 bytes (-262,144 bytes vs the previous release). Seven cached roots occupy 2.188 GiB. The launcher's pinned source payloads occupy 2.038 GiB after hardlink deduplication. One retained workspace per CLI adds 0.20 MiB private across seven. Each CLI’s two workspaces were retained together. Their private allocations summed to 0.40 MiB across fourteen workspaces. [Workspace samples](shell-byte-code-workspaces.jsonl) · [Payload inputs](shell-byte-code-inputs.jsonl)

| Installed components | GiB |
| --- | ---: |
| Kykeon inputs + cached roots + guest | 4.252 |
| Apple Container OCI layers + root snapshots + kernel | 4.353 |
| QEMU boot files alone, root snapshots + kernel + initramfs | 3.451 |
| QEMU with its source OCI layers retained | 4.361 |
| Docker VM with seven agents installed, earlier measurement | 6.258 |

Component sums can count APFS-shared extents twice and exclude runtime installation tools. QEMU boots the same prepared root snapshots as Apple Container. Docker’s disk includes its Linux OS and engine. The earlier Docker measurement retained all seven images and zero containers. During this release run one image was installed at a time. [Seven-image Docker disk](lexer-direct-byte-docker-disk.json) · [Docker engine accounting](lexer-direct-byte-docker-df.txt) · [Current per-image disk samples](shell-byte-code-host-state.jsonl)

The full release extracted 388 modules and booted the offline shell regression to the success marker with exit status zero on an isolated socket and static IP. The ordinary macOS host-only network helper stalled before starting that test guest. The repository’s combined host test target also failed to build because its test graph referenced missing adapters and unbound modules. An isolated native run exercised the released word and encoding modules against the repository’s original OCaml reference on 80,846 byte strings, including every one- and two-byte input and a 1 MiB word. The three changed shell modules report 35 checked properties in total and no trusted declarations or used assumptions. The build also required giving the sort byte accessor a distinct name in its source and native binding. [Release identities and verification receipts](shell-byte-code-build.json)

### Garbage collector settings from unikernel-browser

The released coding-agent guest reported a 2 MiB OCaml nursery and a major-heap space-overhead setting of 120. An isolated rebuild reproduced its exact image hash. At boot, two experimental images used the browser study’s 4 MiB nursery with overhead 45 and 16 MiB with overhead 300, respectively. Each CLI ran one warm-up and three measured rounds per workload and configuration. All 2,160 shell outputs in 72 sessions passed. Values are median within-round changes from the release to each candidate. [Agent GC data](browser-gc-agent-probe.jsonl) · [Browser experiments](../browser-startup-phases/README.md)

| CLI | Commands | Nursery / overhead | Session ms | VM CPU ms | Peak MiB | Measured MiB·s |
| --- | ---: | --- | ---: | ---: | ---: | ---: |
| claude | 12 | 4 MiB / 45 | -14.7 | +12.0 | -0.9 | +7.1 |
| claude | 12 | 16 MiB / 300 | -28.0 | +4.0 | +13.4 | +11.9 |
| opencode | 12 | 4 MiB / 45 | +25.7 | +42.1 | -5.2 | +26.9 |
| opencode | 12 | 16 MiB / 300 | +22.4 | +30.1 | -1.2 | +35.8 |
| prime | 12 | 4 MiB / 45 | -20.9 | +12.9 | +0.3 | +1.5 |
| prime | 12 | 16 MiB / 300 | -27.7 | -3.9 | +13.6 | +22.8 |
| claude | 48 | 4 MiB / 45 | +7.9 | +22.4 | -0.0 | +7.0 |
| claude | 48 | 16 MiB / 300 | -5.9 | +3.6 | +13.4 | +25.1 |
| opencode | 48 | 4 MiB / 45 | +36.6 | +33.4 | -7.5 | +42.5 |
| opencode | 48 | 16 MiB / 300 | -17.9 | -10.0 | +20.8 | +45.9 |
| prime | 48 | 4 MiB / 45 | +7.1 | +15.5 | -8.1 | +2.6 |
| prime | 48 | 16 MiB / 300 | -16.8 | -10.0 | +12.8 | +32.0 |

Both browser configurations increased measured host memory-time for all six CLI and workload combinations. The 4 MiB nursery saved OpenCode 7.5 MiB peak at 48 commands while adding 36.6 ms elapsed. The 16 MiB nursery saved it 17.9 ms while adding 20.8 MiB peak. The release keeps the measured 2 MiB default for these agents.

Twelve instrumented guest sessions passed 576 further command checks. Across three Claude runs, the two lexer conversion functions that accounted for 115 of 1,584 later-cycle kernel samples on the previous release dropped out of the reported top sites. The new profiles contained 1,181 later-cycle Claude kernel samples. For Prime, 399 of 1,191 startup kernel samples landed in memcpy or the guest buffer copy function. OpenCode spent 43 of 909 later-cycle kernel samples reading the wall clock. These profiles used a sampling tender and are separate from the elapsed-time results. [Release phase profiles](shell-byte-code-steady-pc.jsonl)

## Copying large executable ranges into guest memory

Both isolated control builds reproduced the installed guest image byte for byte. The release reads large immutable archive ranges into a reused 256 KiB buffer before copying them to the validated destination. One variant enlarged that buffer to 1 MiB. Another used fixed 128-byte copies for each full block and the ordinary copy for the tail. Transfer offsets, destinations and archive contents stayed identical. Each table shows median within-round differences against the release. Parentheses give the number of measured rounds in which the variant used less. A separate warm-up per configuration is excluded. All workload outputs were checked. [First 63 sessions](executable-page-copy-probe.jsonl)

| CLI | Commands | Change | First result ms | Session ms | VM CPU ms | Peak MiB | Memory-time MiB·s |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| prime | 12 | block128 | -12.5 (6/6) | -13.7 (6/6) | -0.6 (4/6) | +0.3 (3/6) | -0.5 (4/6) |
| prime | 12 | chunk1m | -5.2 (3/6) | -7.3 (3/6) | -7.3 (3/6) | +1.6 (0/6) | +0.7 (3/6) |
| claude | 12 | block128 | -1.3 (4/6) | -4.8 (5/6) | -3.0 (3/6) | -0.4 (3/6) | -1.0 (3/6) |
| claude | 12 | chunk1m | -0.3 (3/6) | -4.5 (3/6) | -4.2 (4/6) | +1.0 (3/6) | -0.7 (4/6) |
| opencode | 12 | block128 | -4.4 (5/6) | +2.9 (2/6) | +3.3 (3/6) | +0.8 (1/6) | +1.7 (3/6) |
| opencode | 12 | chunk1m | -9.3 (4/6) | -7.9 (4/6) | +1.0 (3/6) | +1.3 (2/6) | +5.6 (1/6) |

A second experiment kept the 256 KiB transfer size and read directly into the final guest pages. The guesttouch variant first wrote one byte inside the destination range for each 4 KiB page it covered. Both retained the range checks and the fallback copy. [45 direct-read sessions](executable-first-touch-probe.jsonl)

| CLI | Commands | Change | First result ms | Session ms | VM CPU ms | Peak MiB | Memory-time MiB·s |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| prime | 12 | direct | +19.1 (0/4) | +21.0 (1/4) | +6.3 (0/4) | +229.3 (0/4) | +189.5 (0/4) |
| prime | 12 | guesttouch | +17.0 (0/4) | +19.7 (1/4) | +17.0 (0/4) | +323.3 (0/4) | +310.9 (0/4) |
| claude | 12 | direct | -8.0 (4/4) | -6.4 (4/4) | -16.4 (4/4) | +85.6 (0/4) | +53.7 (0/4) |
| claude | 12 | guesttouch | -1.8 (2/4) | +5.3 (1/4) | +2.2 (2/4) | +361.1 (0/4) | +289.5 (0/4) |
| opencode | 12 | direct | +0.4 (2/4) | -6.2 (3/4) | -10.9 (3/4) | +77.1 (0/4) | +126.0 (0/4) |
| opencode | 12 | guesttouch | +17.8 (1/4) | +14.4 (1/4) | +8.2 (0/4) | +225.8 (0/4) | +479.7 (0/4) |

### Independent copy-loop check on seven CLIs

The 128-byte copy brought Prime’s first result forward in all six pilot pairs. A different seed compared that candidate with the release across all seven agents and both workload lengths. [140 shuffled sessions](executable-block-copy-holdout.jsonl)

| CLI | Commands | Change | First result ms | Session ms | VM CPU ms | Peak MiB | Memory-time MiB·s |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| codex | 12 | block128 | +4.8 (2/4) | +4.8 (2/4) | +10.8 (0/4) | +1.5 (0/4) | +3.4 (0/4) |
| claude | 12 | block128 | +2.1 (2/4) | +2.1 (2/4) | +8.9 (1/4) | -1.5 (3/4) | +4.5 (1/4) |
| grok | 12 | block128 | -3.7 (3/4) | -5.9 (3/4) | +0.9 (2/4) | +0.2 (2/4) | -0.0 (2/4) |
| muse | 12 | block128 | +1.1 (2/4) | -2.1 (2/4) | -5.8 (3/4) | -0.0 (2/4) | -2.7 (3/4) |
| pi | 12 | block128 | +1.7 (2/4) | +2.8 (2/4) | +2.4 (1/4) | +2.3 (1/4) | +0.5 (1/4) |
| opencode | 12 | block128 | +4.1 (1/4) | +1.4 (2/4) | -0.4 (2/4) | -2.3 (3/4) | -3.0 (3/4) |
| prime | 12 | block128 | -39.4 (2/4) | -37.2 (2/4) | +18.3 (1/4) | +0.7 (1/4) | +6.4 (1/4) |
| codex | 48 | block128 | +12.2 (2/4) | +35.3 (1/4) | -3.3 (3/4) | -0.7 (3/4) | -2.7 (3/4) |
| claude | 48 | block128 | -25.2 (3/4) | -24.1 (2/4) | -9.0 (3/4) | -0.7 (2/4) | -9.6 (3/4) |
| grok | 48 | block128 | +8.8 (2/4) | +16.5 (0/4) | +6.8 (1/4) | +0.1 (2/4) | +2.1 (0/4) |
| muse | 48 | block128 | +14.9 (1/4) | +13.0 (2/4) | +26.2 (1/4) | +6.1 (0/4) | +10.1 (1/4) |
| pi | 48 | block128 | +2.1 (1/4) | +4.6 (1/4) | +10.6 (1/4) | -1.8 (4/4) | +2.2 (1/4) |
| opencode | 48 | block128 | -9.1 (3/4) | -35.7 (3/4) | -49.7 (3/4) | -0.8 (3/4) | -56.6 (3/4) |
| prime | 48 | block128 | +35.4 (1/4) | +23.2 (1/4) | -6.0 (3/4) | -0.3 (3/4) | -3.8 (3/4) |

The copy-loop holdout split by CLI and session length. Prime’s 12-command paired median was 37.2 ms faster, with 18.3 ms more VM CPU and 0.7 MiB more peak memory. At 48 commands it finished 23.2 ms later. Direct reads added 77–229 MiB of peak footprint across the three tested CLIs. Touching each destination page in the guest before the host read added 226–361 MiB over the control. All five image variants had the same 28,738,640-byte file size. These comparisons favor retaining the release copy path.

## System call classification for clocks and file closes

Previously collected syscall traces put clock_gettime first for Claude and OpenCode and close first for Prime. An isolated extracted classifier tested those two syscall numbers before its lookup tree. The control image reproduced the deployed release digest. A native check compared results and argument reads across 35,875 input combinations. In native replays of each trace’s 16 most frequent calls in shuffled order, median CPU savings per replay were 0.26 ms for Claude, 0.64 ms for OpenCode, and 0.93 ms for Prime. Allocations were identical. Each measurement replayed the same distribution twenty times. [Trace counts](syscall-counts.jsonl) · [Native replay samples](clock-close-dispatch-native.jsonl)

| CLI | Commands | Change | First result ms | Session ms | VM CPU ms | Peak MiB | Memory-time MiB·s |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| claude | 12 | hot | -7.6 (4/5) | -9.2 (5/5) | -1.0 (4/5) | +2.8 (1/5) | -0.8 (3/5) |
| opencode | 12 | hot | -0.5 (3/5) | +19.0 (1/5) | +13.9 (1/5) | +6.3 (2/5) | +12.6 (1/5) |
| prime | 12 | hot | +5.1 (2/5) | +5.2 (1/5) | +11.6 (1/5) | -0.3 (3/5) | +3.4 (1/5) |
| claude | 48 | hot | -1.8 (3/5) | -14.7 (3/5) | -13.1 (3/5) | -1.5 (4/5) | -0.2 (3/5) |
| opencode | 48 | hot | -13.3 (4/5) | -24.2 (3/5) | -20.8 (3/5) | -1.3 (4/5) | -13.3 (3/5) |
| prime | 48 | hot | -5.5 (3/5) | -3.5 (3/5) | -3.2 (4/5) | +0.0 (2/5) | -1.9 (3/5) |

In the short sessions OpenCode used 13.9 ms more VM CPU and Prime used 11.6 ms more. At 48 commands the median CPU difference favored the candidate on all three, with lower CPU in three or four of the five measured rounds per CLI. The native lookup savings alone are under one millisecond per sampled workload. The release retains its existing classifier. All 72 guest sessions passed their command checks. [Full CLI samples](clock-close-dispatch-probe.jsonl)

## Where the remaining latency occurs

In the four-runtime release run, the first broker request exposed a large part of OpenCode's disadvantage against warm Docker. For Claude, the gap grew throughout the session. Prime spent less time in its tool loop on Kykeon than on QEMU, enough to overcome a slower start. Each cell below is the median within-round Kykeon minus comparator difference in milliseconds over three measured rounds of 48 commands. Startup ends at the first model request. The tool loop ends when the broker verifies the last command result. Exit includes CLI and isolation shutdown. The medians are computed separately. [Four-runtime measurements](shell-byte-code-four-runtime-long.jsonl)

| CLI | Startup vs Docker | Tool loop vs Docker | Exit vs Docker | Startup vs QEMU | Tool loop vs QEMU | Exit vs QEMU |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Codex | +37 | −3 | −5056 | −209 | +170 | −5023 |
| Claude | +128 | +190 | −42 | +46 | +280 | −29 |
| Grok | −6 | −93 | −50 | −38 | +44 | −5 |
| Muse | +72 | −971 | −2524 | −14 | −184 | −3415 |
| Pi | +31 | +6 | −34 | +7 | +33 | +14 |
| OpenCode | +376 | +149 | −44 | +103 | +7 | +7 |
| Prime | +203 | +126 | −53 | +80 | −494 | −230 |

A fresh Kykeon/QEMU comparison recorded the interval between each pair of successive model requests. Each interval includes CLI work, shell execution and the model-fixture round trip. The intervals sum exactly to the recorded tool-loop duration in all 36 sessions (1,728 checked outputs). The table uses paired medians across five rounds per CLI after one warm-up. The two runtimes used matching CLI settings. [Claude and Prime samples](tool-latency-claude-prime.jsonl) · [OpenCode samples](tool-latency-opencode.jsonl)

| Kykeon minus QEMU | Startup ms | Tool loop ms | Total ms | VM CPU ms | Peak footprint MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| Claude | +98 | +315 | +414 | +202 | −178 |
| OpenCode | +220 | +29 | +247 | +36 | −225 |
| Prime | +123 | −506 | −515 | −887 | −255 |

For Claude, eleven of the twelve command positions took longer on Kykeon in the median over repeats. Copying and reading a file had the largest gap (16.7 ms). Prime was faster at all twelve positions (7.5–11.8 ms). OpenCode's startup difference accounted for most of its session difference.

## Broker socket buffering

Five randomized paired rounds after warm-up compared TCP_NODELAY on and off in the scripted model server. Each run started a fresh CLI and checked 48 shell outputs. All 48 sessions passed, with matching CLI settings on Kykeon and QEMU. With TCP_NODELAY, the median paired elapsed time on Kykeon changed by +5.7 ms for Claude and −31.0 ms for OpenCode. QEMU changed by +12.7 ms and +23.2 ms respectively. OpenCode's Kykeon peak footprint was higher in all five pairs. The default broker socket configuration is unchanged. [Socket samples](broker-tcp-nodelay-probe.jsonl)

## Production broker capability lookup

The production broker authorizes every model request against a file that grows by one record per launch. It rebuilt a dictionary containing every capability on every request. The new lookup still reads the current file on each request and checks the complete first field of matching lines, searching from the end to preserve the most recent binding. It retains no cache of accepted tokens. Header priority, duplicate entries, legacy tokens without a route, rotation and removal were checked. An additional differential test agreed with the previous lookup on 10,000 synthetic requests.

With 8,063 synthetic historical records, matching the observed entry count in the benchmark installation, the median CPU time for 48 mixed lookups fell from 77.7 to 7.3 ms. With one record, the medians were 0.622 and 0.609 ms. Each measurement used a fresh process and exercised first, middle, last and missing records. Seven samples per version and size. [Lookup measurements](broker-lookup-local.jsonl)

Two actual CLIs then ran through the production HTTP broker, which verified a freshly generated capability and forwarded requests to a local HTTPS model fixture. The upstream checked the synthetic provider credential. Broker CPU excludes the model process, and peak broker RSS is reported separately from guest footprint. All 24 sessions passed their 48 command checks. Five measured pairs per CLI followed one warm-up pair. The following are median paired differences with 8,063 historical entries. [Full sessions](broker-lookup-guests.jsonl) · [Reproduction harness](production_broker_ab.py)

| CLI | Total ms | Tool loop ms | Broker CPU ms | Peak broker RSS MiB | VM CPU ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Claude | −53.4 | −41.8 | −73.2 | −0.5 | −7.5 |
| OpenCode | −72.4 | −95.3 | −77.9 | −0.6 | −6.1 |

Broker CPU and tool-loop time fell in every measured pair on both CLIs. Whole-session time fell in four of five Claude pairs and five of five OpenCode pairs. The historical four-runtime benchmarks talk directly to the model fixture. Their runtime rankings therefore require no adjustment for this separately measured host service.

A second five-pair measurement with the reproduction harness again saved broker CPU in every pair (73.6 ms for Claude and 73.1 ms for OpenCode, median). Sessions finished 46.7 ms and 77.3 ms sooner. The peak broker RSS difference reversed sign (+0.3 and +0.1 MiB). A fresh-install control with one historical entry and three measured pairs saved only 0.6 and 0.3 ms of broker CPU. The benefit grows with launch history. Across the two large-registry series and the fresh-registry series, all 64 guest sessions passed all 3,072 checked outputs. [Independent large-registry samples](broker-lookup-holdout.jsonl) · [Fresh-registry samples](broker-lookup-fresh-guests.jsonl)

To repeat from the checkout, run `python3 bench/coding-agents/production_broker_ab.py /path/to/previous/auth-broker.py`. Use `--tokens 1 --rounds 3` for the fresh-install control. The harness uses a temporary capability registry and local TLS certificate. It requires the benchmark's normal Kykeon guest and network helper.

## Seven-agent install with compressed source executables

An isolated installation on the same APFS volume stored ten pinned executables with macOS transparent compression. Each resulting file matched the pinned SHA-256. The experiment used the existing installer compression routine on the full set, including the manually installed Codex, Claude, Grok and Muse payloads. Each CLI built its cache from these inputs and then booted again from that cache. All fourteen sessions passed all 672 checked tool outputs. The cached archive member names, file types, sizes and link targets matched the corresponding release caches. [Per-file disk use, archive sizes and guest runs](compact-seven-agent-install.jsonl) · [Reproduction harness](compact_install_check.py)

| Allocated component | GiB |
| --- | ---: |
| Full pinned inputs before compression | 2.038 |
| Same inputs after compression | 1.160 |
| Seven rebuilt cache prefixes | 2.188 |
| Deployed kernel | 0.027 |
| Compact Kykeon total | **3.374** |
| Ordinary Kykeon total from release inventory | 4.252 |
| QEMU boot files alone | 3.451 |
| Apple Container with OCI inputs | 4.353 |
| QEMU with OCI inputs | 4.361 |
| Earlier dedicated Docker VM with seven images | 6.258 |

Compression saved **899.6 MiB** in the input tree. The seven cache prefix measurements were taken sequentially to bound scratch space. The total sums per-file APFS allocations and excludes installation tools. Filesystem sharing can affect space recovered by deleting an installation. The compact result applies to the tested installation recipe. Existing manually downloaded executables in the release checkout retain their prior storage format.

## Private workspace disk when launching through a directory symlink

The launcher obtained a logical checkout path, while its Python packer identified pinned helpers relative to the physical scripts directory. When the checkout was reached through a directory symlink, the paths disagreed. The Codex code-mode helper and Claude's musl libraries were appended privately on every launch. Resolving the checkout directory once with `pwd -P` puts those immutable files back into the shared prefix. The same binaries are present in the guest.

Two randomized A/B series used identical release guests and payloads. Each launcher had an independent cache and a checkout directory symlink. Each session got a fresh workspace and verified twelve tool results. Round zero populated the caches and was excluded from timings. All 56 sessions passed 672 checks. Elapsed changes below are medians of within-round differences. [First five pairs per CLI](checkout-alias-workspaces.jsonl) · [Seven independent pairs per CLI](checkout-alias-holdout.jsonl) · [Reproduction harness](alias_checkout_ab.py)

| CLI | Private disk per workspace before | Private disk after | Session change, first series | Session change, repeat |
| --- | ---: | ---: | ---: | ---: |
| Codex | 68.72 MiB | 36 KiB | −325 ms (5/5 sooner) | −124 ms (5/7 sooner) |
| Claude | 1.42 MiB | 36 KiB | +117 ms (1/5 sooner) | −208 ms (6/7 sooner) |

The workspace allocation savings repeated in all 24 measured pairs. Codex finished sooner in both series. Claude's timing changed direction. The original four-runtime release launches already used a physical checkout path.

## Configured guest RAM and actual host memory

The released kernel's entry address is 0xc0000800. A 2 GiB tender rejected it before the first OpenCode request. The release links its kernel above a user-memory grant beginning at 0x200000. At 3.5 and 4 GiB both OpenCode and Prime completed 48 commands on Kykeon and QEMU. All 32 sessions passed all 1,536 command checks. The table reports median within-round changes from 4 GiB to 3.5 GiB over three shuffled rounds after warm-up, using identical CLI settings. [Boot diagnostic](guest-ram-boot-limit.json) · [Per-session samples](guest-ram-opencode-prime.jsonl) · [Reproduction harness](guest_memory_ab.py)

| CLI | Runtime | First request ms | Session ms | VM CPU ms | Peak host footprint MiB |
| --- | --- | ---: | ---: | ---: | ---: |
| OpenCode | Kykeon | −7.0 | −10.2 | −11.6 | +1.1 |
| OpenCode | QEMU | −10.7 | −17.3 | −32.1 | +59.6 |
| Prime | Kykeon | +805.7 | +848.8 | +220.5 | +125.4 |
| Prime | QEMU | +15.4 | −3.4 | +0.6 | −6.4 |

Prime's Kykeon tender recorded 1,272 page-ins at 4 GiB and 20,827 at 3.5 GiB in every measured pair. Host disk reads rose from about 27 to 313 MiB per turn. The ~510 MiB Prime root archive cannot fit above the kernel in the smaller configuration. The tender's direct read-only mapping requires room for the archive plus free memory above the kernel. The ~235 MiB OpenCode archive fits. The 4 GiB configuration therefore consumes less physical memory on Prime despite allowing a larger guest address space.

## OpenCode headless optimizing compiler threshold

OpenCode's foreground compiler and garbage collector already work well on the single-vCPU guest. Setting `BUN_JSC_thresholdForOptimizeAfterWarmUp=8000` delays the next optimizing compilation tier while keeping it available throughout the session. An exploratory A/B used the pinned CLI with both foreground options in every cell. In five measured 48-command pairs, the threshold cut Kykeon session time by 269 ms, VM CPU by 257 ms and sampled memory-time by 172 MiB·s (median within-round differences). All three measures fell in every pair. The tool loop accounted for 192 ms of the median improvement. QEMU saved 182 ms elapsed and 181 ms CPU with the same option. [Matched Kykeon and QEMU](opencode-dfg-latency-48.jsonl)

A longer test verified 384 shell results per session. Across three measured pairs after warm-up, the Kykeon session finished 626 ms sooner, used 608 ms less VM CPU and consumed 741 MiB·s less sampled memory-time (paired medians). The last 192 commands ran 249 ms sooner in the median pair. Peak physical footprint was lower in two of three pairs. All 3,072 command checks passed across eight sessions. [384-command results](opencode-dfg-latency-384.jsonl)

A fresh four-runtime A/B used identical engine settings within each profile. The option dump from OpenCode 1.19.6 reported a default optimizing threshold of 1000. Both profiles disabled concurrent compilation and GC. The candidate raised the threshold to 8000. One warm-up and four measured rounds per cell produced 80 sessions with 2,400 verified commands. The table shows separate candidate medians, followed by the median paired change versus 1000. [12 commands](opencode-dfg-four-runtime-12.jsonl) · [48 commands](opencode-dfg-four-runtime-48.jsonl)

| Commands | Runtime | Last checked result s | Session s | VM CPU s | Peak host VM MiB | Change in session ms | Change in VM CPU ms |
| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 12 | Kykeon | 2.370 | 2.415 | 2.250 | 759 | −145 | −99 |
| 12 | Apple Container | 3.688 | 4.061 | 3.137 | 964 | +175 | +163 |
| 12 | Warm Docker | 2.253 | 2.361 | 2.337 | 3142 | −39 | −49 |
| 12 | QEMU-HVF | 2.302 | 2.353 | 2.391 | 1031 | −49 | −42 |
| 48 | Kykeon | 3.249 | 3.292 | 3.117 | 790 | −217 | −190 |
| 48 | Apple Container | 5.713 | 6.215 | 4.038 | 1185 | −11 | −92 |
| 48 | Warm Docker | 2.880 | 2.974 | 2.961 | 3148 | −223 | −215 |
| 48 | QEMU-HVF | 2.991 | 3.040 | 3.087 | 1083 | −217 | −213 |

At 48 commands, startup to the first model request took 1.841 s on Kykeon, 1.532 s on Docker and 1.607 s on QEMU. These differences account for most of the distance to the last checked result. Docker's resident host VM is charged in full for the peak comparison. The median peak of its individual OpenCode job was 532 MiB. On Kykeon the change reduced peak footprint in all four 48-command pairs (10.8 MiB median) and reduced memory-time in all four (161 MiB·s). The change adds no image, cached input, or resident process.

The production launcher now sets 8000 for the headless `opencode run` subcommand. Explicit `--env` overrides take precedence, including restoring 1000. Seven packaging and launcher tests passed, covering the headless, interactive and override paths. Four production launches with no benchmark engine overrides passed 192 command checks. The median of the three measured 48-command sessions was 3.270 s elapsed and 3.103 s VM CPU. [Production runs](opencode-dfg-production.jsonl)

To repeat the paired comparison, use `compare_runtimes.py --modes kykeon,apple,docker,microvm --cycles 4 -n 4 --seed 94321 opencode` with three `--control-env` assignments and three `--compare-env` assignments. Set `BUN_JSC_useConcurrentGC=false` and `BUN_JSC_useConcurrentJIT=false` in both profiles, and `BUN_JSC_thresholdForOptimizeAfterWarmUp=1000` for control or `8000` for comparison. For twelve commands use one cycle and seed 24351.

## Cost of first-use OpenCode database creation

A disposable pinned OpenCode 1.19.6 container created a 249,856-byte SQLite database using its own `opencode db "SELECT 1"`. SQLite integrity checking returned OK. The database had 38 migration records and zero rows in every other table. Two randomized Kykeon launchers used the new production compiler setting. One copied that database into the fresh agent home before boot. The other used the ordinary empty home. All 24 sessions and 720 command checks passed, with one warm-up and five measured pairs at each length. [Full guest and APFS measurements](opencode-schema-seed.jsonl)

| Commands | First request change ms | Session change ms | VM CPU change ms | Peak footprint change MiB | Added private disk per workspace |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 12 | −5.7 | −2.1 | −0.4 | +2.8 | 240 KiB |
| 48 | −0.8 | −0.2 | −4.9 | 0.0 | 240 KiB |

The initialized database recovered less than 6 ms of startup at either length. Each workspace grew by 240 KiB private. The production launcher continues to let OpenCode initialize its own fresh database.

## Prime host file validation and guest allocator

The portable scan fingerprints file metadata and builds an ordered inventory of 8,481 files before Prime boots. A Darwin FTS prototype streamed the same fingerprint input and ordered inventory using a 34,144-byte executable. On the installed payload, all eleven comparisons produced identical fingerprints and inventories. Tests on modified files, renamed files, hard links, directory links and an external symlink's changing target agreed with Python. The prototype declined directory cycles, dangling links and a non-ASCII filename so the ordinary implementation could handle them. This APFS volume rejected creation of an invalid UTF-8 name. [Scanner source](prime_fts_probe.c) · [Isolated samples](prime-native-tree-scan.jsonl) · [Filesystem cases](prime-native-tree-equivalence.jsonl)

| Median over ten measured pairs | Portable Python walk | Native walk, including subprocess |
| --- | ---: | ---: |
| Validation elapsed ms | 50.75 | 25.98 |
| Validation CPU ms, parent plus children | 50.66 | 26.23 |

The native walk returned both streams through Python's subprocess buffers. Separate fresh-process measurements put the parent at 27.69 MiB peak RSS versus 24.63 MiB for the portable scan. The helper itself peaked at 1.61 MiB. These are individual process peaks. [Host RSS measurements](prime-native-tree-rss.jsonl)

A matched 48-command benchmark ran the two Kykeon launchers and a fresh QEMU guest in randomized order. All 24 sessions passed 1,152 command checks. The release kernel, Prime payload, shared archive and guest settings were identical between the Kykeon launchers. In seven measured pairs the native walk reached the first checked result sooner in all seven (16.1 ms median paired saving). It finished sooner in six (15.6 ms median). VM CPU changed by +1.0 ms and peak VM footprint by +0.2 MiB. The ordinary / native / QEMU complete-session medians were 2.191 / 2.169 / 2.697 s. The native launcher still reached its first model request 111 ms later than QEMU, despite finishing the workload sooner. The buffered prototype increased parent RSS, prompting a streaming comparison. [Full agent sessions](prime-native-tree-guests.jsonl)

Prime also starts its pinned Python interpreter repeatedly inside the guest. Selecting the system allocator with `PYTHONMALLOC=malloc` increased median paired 48-command session time and VM CPU by 172 and 175 ms on Kykeon, and by 177 and 176 ms on QEMU. Peak footprint changed by −0.1 and −7.1 MiB respectively. All 24 sessions passed 1,152 command checks. Prime retains the interpreter's default allocator. [Matched allocator results](prime-python-allocator-48.jsonl)

### Streaming the Prime fingerprint and inventory

A second helper streamed bounded 32 KiB frames to Python. Across ten measured pairs the scan took 25.4 ms elapsed and 27.3 ms of combined host CPU versus 52.4 and 52.3 ms for the portable scan. Parent peak RSS was 24.41 MiB with streaming and 24.68 MiB with the portable walk. The helper's separate peak was 1.61 MiB. The process peaks occur at potentially different times. [Scan timings](prime-stream-scan.jsonl) · [Process RSS](prime-stream-rss.jsonl)

In a second shuffle of seven measured 48-command pairs after warm-up, streaming saved 24.7 ms to the first VM observation (seven of seven pairs), 29.2 ms to the first checked result and 29.2 ms to completion (six of seven each). The separate full-session medians were 2.255 s for the portable scan and 2.257 s for streaming. Round pairing matters at this scale. All sixteen sessions passed 768 command checks. [Full sessions](prime-stream-guests.jsonl)

On macOS, Prime's archive preparation now builds the optional streaming helper with the available host C compiler. It occupies 36 KiB allocated once and runs before the VM starts. The packer continues scanning on every launch and falls back to its portable implementation if the helper fails. The installed helper reproduced all 8,481 ordered paths and the complete metadata fingerprint. Regression checks covered cross-frame input, both kinds of symlink, hard links, changed content and rollback of a partially emitted inventory. [Production scanner](../../scripts/prime-tree-scan.c) · [Verification and binary size](prime-production-scanner.json)

The production launcher and a portable-walk control then ran alongside Apple Container, warm Docker and QEMU-HVF. The host helper ran outside the guest. One warm-up and four measured rounds per configuration produced 50 sessions and 1,500 verified command outputs. Each row is a separate median with the production scanner enabled for Kykeon. [Twelve commands](prime-scanner-four-runtime-12.jsonl) · [48 commands](prime-scanner-four-runtime-48.jsonl)

| Commands | Runtime | Last checked result s | Complete session s | VM CPU s | Peak host VM MiB |
| ---: | --- | ---: | ---: | ---: | ---: |
| 12 | Kykeon | 1.967 | 2.004 | 1.721 | 413 |
| 12 | Apple Container | 3.164 | 3.470 | 2.188 | 498 |
| 12 | Warm Docker | 1.773 | 2.057 | 1.948 | 3388 |
| 12 | QEMU-HVF | 1.996 | 2.362 | 2.329 | 682 |
| 48 | Kykeon | 2.222 | 2.269 | 1.947 | 428 |
| 48 | Apple Container | 4.767 | 5.121 | 2.404 | 500 |
| 48 | Warm Docker | 1.901 | 2.140 | 2.069 | 3391 |
| 48 | QEMU-HVF | 2.574 | 3.010 | 3.003 | 684 |

At twelve commands, the production scanner's paired session difference versus the portable Kykeon control was −74.9 ms (three of four sooner). At 48 commands it was +20.1 ms (two of four sooner). The first VM observation moved −44.3 and +43.7 ms respectively. Host preparation varies materially between sessions. Docker returned the final checked result sooner at both lengths. Its individual Prime job used about 98 MiB peak inside the warm VM.

A separate host-only comparison reused resolved ELF library search paths within one dependency check. Twenty measured rounds resolved the same twelve libraries in the same order. Median wall time fell from 7.42 to 6.80 ms. The production dependency resolver keeps its current implementation. [Lookup samples](prime-dependency-resolution.jsonl)

A nine-pair 48-command holdout measured the actual packer during real Prime launches. Both sides used the same launcher instrumentation. The candidate recorded successful native traversal in every turn. The table gives separate medians, followed by the median within-round difference. All twenty sessions passed 960 command checks. Packer CPU includes its child processes. Packer elapsed covers its Python entry point through archive completion. Child RSS is the maximum across subprocesses. [Packer and guest measurements](prime-scanner-host-full-turn.jsonl)

| Measure | Python walk | Streaming walk | Paired change | Pairs lower |
| --- | ---: | ---: | ---: | ---: |
| Packer elapsed ms | 127.0 | 108.9 | −14.8 | 9/9 |
| Packer process-tree CPU ms | 134.6 | 118.8 | −15.6 | 9/9 |
| Packer peak RSS MiB | 27.66 | 27.72 | 0.00 | 2/9 |
| Peak child RSS MiB | 1.19 | 1.59 | +0.41 | 0/9 |
| First model request ms | 1877 | 1872 | −12.3 | 6/9 |
| Whole session ms | 2295 | 2288 | −16.5 | 7/9 |

The measured saving occurs on the host, before Prime starts. It covers a fraction of the startup gap. Docker reached its first model request 195 ms earlier than Kykeon in the four-runtime 48-command comparison.

Four final uninstrumented production launches passed 192 command checks after adding the end-of-stream marker. The three measured medians were 2.180 s elapsed and 1.920 s VM CPU. [Final production runs](prime-scanner-production.jsonl)

### Pi launcher CPU and baseline JIT compilation

Every warm Pi launch fingerprinted 209 payload files, then reopened the regular files to discover two ELF binaries. The packer now reuses the fingerprint and inventory for ELF discovery. The cache occupies 175 bytes (4 KiB allocated on this host). The launcher still resolves the indexed binaries' library dependencies against the current sysroot. Regression tests exercise additions to the payload and removal of an external library.

Nine randomized pairs after warm-up ran the same 48-command Pi workload with each packer. Median packer elapsed fell from 32.41 to 29.69 ms and process-tree CPU from 52.72 to 49.72 ms. The median within-pair savings were 2.97 and 3.24 ms respectively, with all nine pairs improving both. First model request moved 6.17 ms earlier and full-session completion 1.11 ms earlier (seven of nine each). Guest CPU changed by +2.71 ms and peak footprint by +0.05 MiB. All twenty sessions passed 960 command checks. [Full launches and host measurements](pi-indexed-launches.jsonl)

Pi also compiles JavaScript during headless tool calls. The baseline compilation experiment changes only Bun's `BUN_JSC_thresholdForJITAfterWarmUp` from 500 to 5000. Foreground GC and JIT and the optimizing threshold of 8000 stay fixed. With five measured pairs, Kykeon's 48-command session finished 29.3 ms earlier, used 24.2 ms less VM CPU and peaked 3.3 MiB lower (all five pairs). At 192 commands the paired changes were −14.7 ms, −16.4 ms and −3.8 MiB respectively. QEMU also used less CPU at both lengths. [48-command pairs](pi-baseline-tier-4.jsonl) · [192-command pairs](pi-baseline-tier-16.jsonl)

The matched four-runtime series ran one warm-up and four measured pairs per runtime at each length (80 sessions, 2,400 checked command outputs). Each runtime received identical engine settings. Rows give separate medians with baseline threshold 5000. Last result includes host launch and ends when the fixture receives the final checked output. [12-command runs](pi-baseline-tier-four-runtime-12.jsonl) · [48-command runs](pi-baseline-tier-four-runtime-48.jsonl)

| Commands | Runtime | Last result s | Complete session s | VM CPU s | Peak host VM MiB |
| ---: | --- | ---: | ---: | ---: | ---: |
| 12 | Kykeon | 0.473 | 0.502 | 0.353 | 232 |
| 12 | Apple Container | 1.691 | 1.803 | 0.743 | 418 |
| 12 | Warm Docker | 0.432 | 0.493 | 0.485 | 2743 |
| 12 | QEMU-HVF | 0.470 | 0.497 | 0.512 | 512 |
| 48 | Kykeon | 0.581 | 0.611 | 0.465 | 257 |
| 48 | Apple Container | 3.552 | 3.666 | 0.994 | 426 |
| 48 | Warm Docker | 0.546 | 0.608 | 0.585 | 2744 |
| 48 | QEMU-HVF | 0.545 | 0.561 | 0.595 | 521 |

At 48 commands Kykeon saved 16.1 ms elapsed and 17.6 ms VM CPU within pairs at the higher threshold. The final checked result still arrived 35 ms after Docker and 36 ms after QEMU by separate median. Docker's complete host VM was resident before launch. The Pi job's marginal cgroup peak was 64 MiB for twelve commands and 71 MiB for 48.

The gap has two different causes in this Pi run. Median time to first model request was 408 ms on Kykeon, 388 ms on Docker and 406 ms on QEMU. Median time from that request through the last checked result was 173, 160 and 139 ms respectively. Earlier startup accounted for roughly 20 ms of Docker's advantage, while the QEMU advantage was concentrated in repeated tool execution.

To reproduce the four-runtime comparison with the prepared benchmark runtimes, run the following in Bash. Set cycles to 1 for twelve commands or 4 for 48. The harness excludes the warm-up from the measured rounds.

```bash
settings=()
for variant in control compare; do
  tier=500
  if [[ $variant == compare ]]; then tier=5000; fi
  for opt in useConcurrentGC=false useConcurrentJIT=false thresholdForOptimizeAfterWarmUp=8000 thresholdForJITAfterWarmUp=$tier; do
    settings+=("--${variant}-env" "BUN_JSC_$opt")
  done
done
python3 bench/coding-agents/compare_runtimes.py --modes kykeon,apple,docker,microvm \
    --cycles 4 -n 4 --seed 74125 "${settings[@]}" pi
```

Session length changed the result. An initial four-pair 768-command series overlapped the host packer update. An independent run kept the launcher fixed throughout. Over seven 768-command pairs the later compiler threshold cost 15.5 ms elapsed and 19.5 ms VM CPU (three of seven pairs improved), with a 0.84 MiB lower paired peak. At 1,536 commands it cost 135.0 ms elapsed and 109.4 ms VM CPU, with all three pairs slower and more CPU-intensive, and a 7.25 MiB higher median paired peak. Both clean series completed all 24,576 command checks. Pi keeps its existing headless compiler defaults. [Initial 768-command series](pi-baseline-tier-768-commands.jsonl) · [Independent 768-command series](pi-baseline-tier-768-repeat.jsonl) · [1,536-command series](pi-baseline-tier-1536.jsonl)

Four uninstrumented launches using the final production Pi packer and normal compiler defaults passed 192 more command checks. The three measured sessions had medians of 0.666 s elapsed and 0.508 s VM CPU. [Production verification](pi-index-production.jsonl)

## Size and execution time of the jj binary across agent archives

Pi's four 48-command rounds at the higher baseline compiler threshold included four actual executions of `jj --version` per session. The median time across those four tool calls combined was 40.1 ms on Kykeon, 20.6 ms on Docker and 19.3 ms on QEMU. These intervals include agent and fixture transport. The upstream pinned jj is a statically linked 30,432,168-byte executable with a symbol table. LLVM strip reduced it to 22,043,352 bytes. Both versions had identical entry points, program headers and bytes in loadable segments beyond the initial 64-byte ELF header. Only section-table fields changed in that header. [ELF checks](jj-compact-segments.json)

Fresh private installations packed the full and stripped executable separately, keeping the same deployed Kykeon kernel, tender, upstream agent and settings. Each launched the real agent, initialized the workspace with jj and checked all 48 shell outputs. The paired elapsed and CPU measurements include the full session. Archive allocation comes from APFS file block counts after packing. Run `python3 bench/coding-agents/jj_archive_ab.py pi --strip-tool /path/to/llvm-strip -n 6 --seed 55174` to reproduce the Pi comparison. [Benchmark harness](jj_archive_ab.py)

| Agent | Measured pairs | Archive change MiB | Four jj calls, change ms | Session change ms | VM CPU change ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| [claude](jj-compact-claude-48.jsonl) | 3 | -8.00 | -1.2 | +66.9 | +12.3 |
| [codex](jj-compact-codex-48.jsonl) | 3 | -8.00 | -0.7 | -46.2 | +1.4 |
| [grok](jj-compact-grok-48.jsonl) | 6 | -8.00 | -3.9 | -19.7 | -14.7 |
| [muse](jj-compact-muse-48.jsonl) | 3 | -8.00 | +1.6 | -8.0 | +10.8 |
| [opencode](jj-compact-opencode-48.jsonl) | 3 | -8.00 | -3.1 | -40.5 | +3.0 |
| [pi](jj-compact-pi-48.jsonl) | 6 | -8.00 | +1.7 | -1.6 | +9.0 |
| [prime](jj-compact-prime-48.jsonl) | 3 | -8.00 | -1.1 | +10.1 | +2.3 |

Across seven independently packed prefixes the stripped binary saved 56.0 MiB of allocated storage. All 68 sessions passed 3,264 checked command outputs. Grok used less VM CPU in five of six pairs, while the other six agents had higher median paired CPU. Moving or rebuilding the archive can affect launch timing, and three pairs for five agents limit precision. The production installation keeps upstream jj. A fresh run of the saved reproduction harness exercised both Pi archives and passed another 192 checks. [Harness verification](jj-archive-harness-smoke.jsonl)

## What each additional jj invocation costs

The local model fixture asked the real Pi, Grok and OpenCode agents to execute either one or four jj invocations inside a single shell tool call. Each session included three calls per batch size for each operation, shuffled before launch. The version output from every invocation and the output of every repository query were checked. The query was `jj log --no-graph -r @ -T '"JJ-LOG-OK\n"'` against the initialized workspace. For each session, subtracting median single-call latency from median four-call latency and dividing by three estimates the cost per additional invocation while holding the number of model-tool round trips fixed.

The production Kykeon tender and QEMU ran without read instrumentation. A third, temporary Kykeon tender timed the existing pread calls, then attributed requests contained in the archived jj executable to individual tools using monotonic timestamps. These counts exclude metadata and small mapped reads. The counter measures host read service, including filesystem-cache hits. The elapsed results include all guest work. [Per-command samples](jj-exec-read-phases.jsonl)

| CLI | Operation | Kykeon ms per added invocation | QEMU-HVF ms | Host pread ms on Kykeon | Large read MiB per added invocation |
| --- | --- | ---: | ---: | ---: | ---: |
| Pi | version | 5.39 | 2.08 | 1.02 | 21.01 |
| Pi | log | 7.63 | 4.14 | 1.06 | 21.01 |
| Grok | version | 5.50 | 2.31 | 1.10 | 20.98 |
| Grok | log | 7.32 | 3.99 | 1.10 | 20.98 |
| OpenCode | version | 6.96 | 2.89 | 1.10 | 20.98 |
| OpenCode | log | 8.07 | 6.17 | 1.09 | 20.98 |

The initial OpenCode timing series overlapped an isolated kernel build, so the table uses a separate OpenCode repeat after the build finished. All 60 sessions in the two series passed 1,800 individual jj output checks plus 60 final markers. [OpenCode repeat](jj-exec-read-opencode-repeat.jsonl)

Four measured sessions per configuration followed a warm-up. Pi issued 86 large reads per additional invocation and Grok issued 85. In these two profiles, even eliminating the entire measured host pread cost would leave most of the gap with QEMU. The figures do not assign the remaining time to a specific guest routine.

A release-image trial reduced the guest's reusable archive transfer buffer from 256 KiB to 128 or 64 KiB. Each isolated image occupied the same 28,738,640 bytes. The ELF load segments reserved 128 or 192 KiB less memory respectively. The control SHA-256 reproduced the deployed release. All 54 shuffled full-agent sessions passed all 2,592 checked shell results. Values are median within-round changes from the 256 KiB control over five rounds. [Image inventory](executable-small-buffer-images.json) · [Real CLI runs](executable-small-buffer-48.jsonl)

| CLI | Buffer KiB | Session change ms | VM CPU change ms | Peak host VM change MiB |
| --- | ---: | ---: | ---: | ---: |
| Pi | 128 | −0.86 | +7.02 | −0.22 |
| Pi | 64 | +7.14 | +11.60 | +1.09 |
| Grok | 128 | +1.06 | +0.23 | −0.06 |
| Grok | 64 | +5.62 | +5.88 | −0.34 |
| OpenCode | 128 | +5.76 | +18.88 | +0.91 |
| OpenCode | 64 | +13.20 | +18.75 | +1.95 |

Both smaller buffers used more median paired VM CPU on every tested agent. The release keeps the 256 KiB buffer.

### Larger copies through the guest C runtime

The linked release has two ARM64 memcpy implementations. Disassembly shows both the executable loader's `lx_poke_ba` and Cstruct's `caml_blit_bigstring_to_string` calling the public libc symbol. The trial used the linker's memcpy wrapper to copy non-overlapping ranges of at least 1 KiB in 64-byte blocks, using the ordinary function for short copies and tails. Disassembly confirmed paired 128-bit loads and stores in the new loop. The control and candidate guest files were both 28,738,640 bytes. A native byte and guard-region comparison passed 19,456 length and alignment combinations. [Image hashes and allocation](large-copy-images.json)

The first 48-command series had five measured pairs on Pi, Claude, OpenCode and Prime. OpenCode saved 7.6 ms elapsed and 8.5 ms VM CPU in the median pair. Prime changed by −0.4 and +0.2 ms respectively. A host diagnostic used a CPU core during the early part of this series. A separate seven-agent series below measured the same images after that diagnostic exited. [First four-agent series](large-memcpy-48.jsonl)

The independent jj workload used six measured pairs per CLI, shuffling operations and batch sizes within each session. For Pi, the median paired difference per extra invocation was −0.27 ms for version and +0.02 ms for log. For Grok, the changes were +0.02 and +0.02 ms. Grok used 8.4 ms more VM CPU per session in the median pair and more in all six pairs. All 28 sessions checked all 840 jj outputs and 28 final markers. [Repeated jj operations](large-copy-jj-repeat.jsonl)

The seven-agent holdout used four measured pairs per CLI, with one additional warm-up per image. All 70 sessions passed 3,360 checked shell outputs. Negative numbers favor the candidate. [Independent sessions](large-copy-seven-48.jsonl)

| Agent | Last result change ms | Complete session change ms | VM CPU change ms | Peak change MiB |
| --- | ---: | ---: | ---: | ---: |
| claude | +2.14 | +4.20 | +3.64 | +0.37 |
| codex | -1.24 | -1.16 | -8.68 | -1.39 |
| grok | -2.34 | -2.00 | +4.45 | -0.14 |
| muse | -1.42 | -0.87 | +2.41 | +5.66 |
| opencode | -4.59 | -1.77 | +8.68 | +1.01 |
| pi | +4.90 | +4.97 | +2.68 | +0.06 |
| prime | +3.81 | +6.43 | +7.67 | -0.05 |

The seven-agent holdout did not reproduce a general speed and CPU saving. The production kernel retains its existing memcpy implementation.

## When the loader can reuse jj executable pages

Kykeon's fixed-address image registry shares read-only segments when a second instance uses a registered image. A conflicting executable receives a private mapping. The registry removes an ordinary image when its final owner leaves. To distinguish these paths, the fixture invoked either one or four `jj --version` children inside a shell. The second treatment used the same shell as a temporary editor invoked by `jj --quiet config edit --user`, keeping a jj parent alive while the children ran. Each version output was validated, and each guest used a disposable workspace. The difference between four and one children, divided by three, estimates the marginal cost without charging a whole extra agent round trip. [Image claim and release rules](../../soma/kernel_image.soma) · [Loader rules](../../soma/elf_segments.soma)

In the shell-only control, each additional direct child triggered 22,000,184 bytes of large reads. Keeping a jj parent alive reduced that to 673,792 bytes per additional child (96.9% less). The nested runs logged one shared image for one child and four shared images for four children. In the pinned agent archives, six agent executables are fixed-address ELF images whose spans overlap jj's entire fixed span. Prime is position-independent. None of the seven archives has jj's read-only segment at a congruent 4 KiB or 16 KiB archive offset for direct page mapping. [Shell controls](jj-live-owner-shell.jsonl) · [Layout inventory](jj-image-layout.jsonl) · [Inspection script](jj_image_layout.py)

Pi and Grok retained the full 21 MiB of large reads per additional child with either treatment. Across four measured sessions per configuration, Pi's marginal direct/nested latency was 5.35/6.40 ms on Kykeon and 2.11/1.93 ms on QEMU. Grok measured 5.47/5.54 ms on Kykeon and 2.13/2.18 ms on QEMU. Ordinary timing runs used the release tender and separate instrumented guests counted reads. [Kykeon and QEMU samples](jj-live-owner.jsonl)

A seven-agent repeat measured two rounds per configuration after warm-up. All 42 sessions checked 1,260 child version outputs and 42 completion markers. Prime was the only agent for which keeping the parent alive reduced the bytes transferred by the marginal child. The times include measurement noise from the agent and fixture. [Seven-agent samples](jj-live-owner-seven.jsonl)

| Agent | Direct child MiB | Nested child MiB | Direct child ms | Nested child ms |
| --- | ---: | ---: | ---: | ---: |
| Codex | 20.98 | 20.98 | 5.58 | 5.41 |
| Claude | 21.00 | 21.00 | 8.16 | 8.49 |
| Grok | 20.98 | 20.98 | 5.32 | 5.27 |
| Muse | 20.98 | 20.98 | 8.09 | 3.69 |
| Pi | 21.01 | 21.01 | 5.86 | 5.87 |
| OpenCode | 20.98 | 20.98 | 10.86 | 9.56 |
| Prime | 20.92 | 0.67 | 5.61 | 2.78 |

### Private page tables and the first executable in the guest

An isolated kernel built uniform leaf page-table entries without repeating range checks for each 4 KiB page fully inside a private mapping. It retained the generic path at boundaries and in the low boot region. In six measured pairs the median extra version invocation moved −0.29 ms on Pi and −0.20 ms on Grok. The repository query moved +0.06 ms on both. Full-session VM CPU moved −0.66 ms on Pi and +3.83 ms on Grok. All 28 diagnostic sessions returned 840 correct jj outputs. The release keeps its existing page-table builder. [Paired sessions](jj-uniform-page-table.jsonl)

Changing launch order can give jj its fixed addresses before the main agent starts. A diagnostic used jj's config editor as a parent for the full agent session. Both arms packed the same small startup script and used the same release image. Over five measured 48-command pairs, Pi's four jj tool calls took 12.0 ms less and peak host footprint fell 6.2 MiB. The extra launch cost 16.0 ms to the first model request and the whole session finished 7.0 ms later. Prime's four jj calls took 7.8 ms less but peak footprint rose 26.2 MiB and VM CPU rose 23.3 ms. [48-command comparisons](jj-first-owner-session-48.jsonl)

At 192 commands, Pi's sixteen jj calls saved 34.6 ms in the median pair. Every one of six pairs finished sooner and used less CPU (15.1 and 13.1 ms median savings), but every pair peaked higher (8.5 MiB median increase). Complete-session medians were 1.247 s for ordinary Kykeon, 1.227 s with the jj parent and 1.116 s for QEMU. A Grok editor test failed before its first model request because the guest shell could not launch Grok from the editor script. The following trial uses jj's ordinary external-command interface. [192-command Pi and QEMU sessions](jj-first-owner-pi-192.jsonl)

### Launching the agent through jj util exec

The candidate starts the installed agent using `/usr/bin/jj util exec --` and the agent's ordinary arguments. The control boots the agent directly. Both run the same released kernel, upstream binaries, workspace initialization and private archive packaging. No new executable, disk image or service is installed. The extra guest process lives for the agent session and can change which executable owns the fixed address range. The command also provides jj's external-command environment to the child. The table gives the median change within three measured pairs per CLI after warm-up. All 56 sessions passed 2,688 command checks. [Full session measurements](jj-util-seven-48.jsonl) · [Reproduction harness](jj_owner_ab.py)

| Agent | Time to first model request ms | Complete session ms | VM CPU ms | Peak VM MiB | Four jj tool calls ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| codex | +10.5 | +562.8 | +552.7 | +281.8 | +34.0 |
| claude | +29.2 | +11.6 | +6.3 | +6.6 | -15.0 |
| grok | +71.8 | +405.2 | +397.0 | +397.5 | +17.3 |
| muse | +16.6 | +734.2 | +726.1 | +405.9 | +59.5 |
| pi | +4.2 | -11.9 | -1.1 | -5.1 | -10.8 |
| opencode | +15.1 | +18.3 | +14.2 | -0.6 | -9.8 |
| prime | -30.6 | -20.9 | -4.0 | +25.9 | -7.5 |

The sampled memory trace locates the largest penalties. With the jj parent, Grok was already near 632 MiB before its first model request, versus 209 MiB with direct launch. For Codex, memory in the interval up to the first request was about 351 versus 329 MiB and in the first tool interval it reached about 709 versus 408 MiB. Muse reached about 902 versus 477 MiB in its first tool interval. These costs are consistent with the kernel's fork path copying a remapped parent's private window. The measurements locate the growth in time and do not attribute individual allocations. [Fork and private-window implementation notes](../../docs/TYPESCRIPT-SUPPORT.md#copy-on-write-fork-for-remapped-images)

### Pi across four runtimes at 192 commands

Four measured rounds followed one warm-up, with both Kykeon launch orders, fresh Apple Container and QEMU guests, and a warm dedicated Docker VM shuffled within each round. Each used the same Pi engine settings and the same 192 checked commands. All 25 sessions passed 4,800 command checks. Medians below are calculated separately. [Raw samples](jj-util-pi-four-runtime-192.jsonl)

| Runtime | Last checked result s | Complete session s | VM CPU s | Peak host VM MiB |
| --- | ---: | ---: | ---: | ---: |
| Kykeon, ordinary | 1.237 | 1.272 | 1.078 | 281 |
| Kykeon, jj parent | 1.234 | 1.264 | 1.057 | 284 |
| Apple Container | 11.153 | 11.273 | 2.343 | 455 |
| Warm Docker | 1.198 | 1.267 | 1.194 | 2704 |
| QEMU-HVF | 1.278 | 1.317 | 1.379 | 560 |

The jj parent saved 40.3 ms on the sixteen jj tool calls in the median pair (four of four). Paired whole-session time and CPU fell by 41.0 and 33.8 ms (three of four each), while paired peak rose by 2.9 MiB. Warm Docker reached the last checked result 36 ms earlier than the candidate and its job peaked at 93 MiB inside the resident VM. The 3 ms difference in complete-session medians between the candidate and Docker is too small to establish a repeatable speed advantage. QEMU startup was slower here than in the separate Pi/QEMU comparison. The release continues to launch agents directly.

Both Kykeon launch orders used the same 154.4 MiB allocated prefix and 27.4 MiB kernel. Docker's dedicated disk with the Pi image occupied 3.41 GiB allocated, including the OS and engine. The Docker disk had 1.14 GiB private on APFS before its VM was removed. These component figures have different coverage. The earlier seven-agent installation table includes the Kykeon source inputs and the other runtimes' boot and image files. [Pi disk sample](jj-util-pi-disk.json) · [Seven-agent installation](#seven-agent-install-with-compressed-source-executables)

## Host service for cleared guest memory

A diagnostic HVF tender timed the service of large guest zero requests. Three sessions each for Pi, Grok and Prime ran groups of one and four `jj --version` and workspace `jj log` invocations. All 270 invocations produced the expected output. The difference between four and one, divided by three, estimates the incremental service for another invocation. The table takes the median across three sessions per CLI, including the first. [Request trace and checked sessions](jj-zero-service.jsonl)

| CLI | Host zero service per extra version, ms | Host zero service per extra log, ms |
| --- | ---: | ---: |
| Pi | 0.347 | 0.362 |
| Grok | 0.342 | 0.364 |
| Prime | 0.613 | 0.533 |

The median extra version requested 41.445 MiB in eight clears. A log requested 41.457 MiB in eight clears. A frequent 22,147,072-byte request matches the page-rounded span of the jj executable. The trace measures bytes requested and time inside the host service. Subsequent guest access can incur page faults, and the trace cannot establish physical bytes written or peak resident memory. [Executable layout](jj-image-layout.jsonl)

An independent three-CLI pilot varied the 64 KiB minimum size dispatched to this service. Five shuffled rounds per CLI included a warm-up. All 45 sessions passed their 48 command checks. Compared with 64 KiB, the paired median complete Pi session took 17.5 ms longer at 16 KiB and 47.3 ms longer at 256 KiB. Prime took 228.5 and 20.7 ms longer. OpenCode's paired medians improved by 59.0 and 68.5 ms, but its peak footprint rose 0.4 and 4.5 MiB. The release retains the 64 KiB threshold. [Threshold samples](zero-cutoff-pilot.jsonl)

## Allocator scans for contiguous ranges

The guest allocator constructs a list of contiguous free runs before choosing the highest fitting address or checking whether an interval is free. The candidate scans ranges directly, accumulating the current run across clean and dirty boundaries. The control image rebuilt byte-for-byte from release sources. The candidate used the Soma compiler's checked extraction. [Experimental source patch](allocator-scan-experiment.patch)

A native differential compared 200,000 lookup results over 5,000 free lists, including empty lists, adjacent and separated ranges, unaligned queries and addresses near integer wraparound. All matched. For lists of 32 ranges, a pair of lookups allocated 3,597 bytes in the control and 293 bytes in the candidate. Across five repetitions of 100,000 pairs, median native CPU time fell from 34.4 to 22.3 ms. This isolates the allocator from the rest of the guest. [Native samples](allocator-scan-native.jsonl)

The complete workload ran 48 checked shell commands through each real CLI, with randomized image order, one warm-up and four measured pairs. All 70 sessions passed 3,360 command checks. Values are median within-round differences, candidate minus release. Peak is host VM footprint. [Full sessions](allocator-scan-seven-48.jsonl)

| CLI | Complete time change, ms | VM CPU change, ms | Peak change, MiB |
| --- | ---: | ---: | ---: |
| claude | +6.69 | +1.15 | -0.71 |
| codex | -6.79 | +9.59 | +0.62 |
| grok | -3.34 | +5.36 | -0.07 |
| muse | +58.78 | -0.73 | +1.95 |
| opencode | -8.14 | -18.78 | +1.66 |
| pi | +1.42 | +10.27 | +1.21 |
| prime | -27.30 | -32.01 | -0.34 |

A fresh shuffle repeated Prime and OpenCode over seven measured pairs after warm-up. All 32 sessions passed 1,536 command checks. OpenCode saved 21.1 ms elapsed and 24.0 ms VM CPU, with a 1.0 MiB higher paired peak. Five of seven pairs were faster. Prime saved 13.8 ms elapsed in the median pair, while VM CPU rose 6.7 ms and peak rose 0.08 MiB. Two of seven Prime pairs saved CPU. The two compiled images measured 28,738,640 bytes for the control and 28,755,024 for the candidate. The experiment shows a reproducible native allocator improvement and an OpenCode CPU benefit. The seven-CLI whole-session evidence supports retaining the release allocator. [Independent repeat](allocator-scan-prime-opencode-repeat.jsonl)

## Guest garbage collection during full-agent sessions

A previous instruction-pointer profile identified guest-kernel collection work during OpenCode tool execution. In the three runs' later cycles, 37 of 909 kernel samples landed in marking, 18 in pool sweeping and six in darkening. To test the effect on the complete workload, the release image ran with alternate Mirage GC settings. These affect the OCaml unikernel and leave the guest agent engine configuration identical. [Instruction-pointer samples](shell-byte-code-steady-pc.jsonl) · [Reproduction harness](guest_gc.py)

In a separate 48-command OpenCode session the default collector reported 282,051,398 words allocated in the minor heap (2.10 GiB cumulatively), 3,552,713 words promoted, 1,089 minor collections and 24 major collections. At 65,536 words, the minor heap required 4,387 collections. At 1,048,576 words, it required 290. Cumulative allocations include memory reused repeatedly during the session. [Exit counters from three diagnostic runs](guest-gc-opencode-counters.jsonl)

In the timing pilot, five shuffled rounds per CLI included one warm-up. All 45 sessions passed all 2,160 command checks. Differences below are median within-round changes against ordinary Kykeon. Peak is the host VM physical footprint. [Minor-heap pilot](guest-minor-heap-pilot.jsonl)

| CLI | Minor heap, words | Complete time change, ms | VM CPU change, ms | Peak change, MiB |
| --- | ---: | ---: | ---: | ---: |
| OpenCode | 65,536 | +19.2 | +21.2 | +1.7 |
| OpenCode | 1,048,576 | +7.4 | +16.4 | +5.5 |
| Claude | 65,536 | +45.1 | +48.6 | −0.4 |
| Claude | 1,048,576 | +16.3 | +22.2 | +6.4 |
| Pi | 65,536 | +5.2 | +6.2 | −1.1 |
| Pi | 1,048,576 | −4.7 | −4.1 | +4.2 |

The larger minor heap increased peak VM memory for all twelve measured pairs. OpenCode's four measured pairs all used more CPU at the smaller setting. The release keeps its ordinary minor heap.

A second pilot varied the major collector's space-overhead target. At 240%, OpenCode finished 31.8 ms sooner in the median pair and used 38.6 ms less VM CPU (four of four CPU pairs), but its peak increased 6.6 MiB (four of four). Claude took 123.3 ms longer and used 47.6 ms more CPU. Pi took 8.4 ms less elapsed and 1.5 ms more CPU. At 40%, all three CLIs took longer and used more CPU in the median pair. The 45 sessions passed 2,160 command checks. The guest retains its normal collector settings. [Major-heap pilot](guest-major-gc-pilot.jsonl)

### Allocation sites in the guest trap loop

A diagnostic image sampled OCaml allocations at one sample per 100,000 allocated words, with up to twelve stack frames per sampled block. Two independently booted 48-command sessions per CLI passed 288 command checks. The runtime's trap-loop functions `advance` and `continue` were the allocating function for 1,047 of 6,173 minor-heap samples (17.0%) for OpenCode, 852 of 6,261 (13.6%) for Claude, and 158 of 1,174 (13.5%) for Pi. These fractions describe allocated words, not CPU time. The profiling image was used only for attribution. [Allocation samples by site and stack](guest-allocation-stacks.jsonl)

Each step previously created a deferred primitive call and a continuation that separately wrapped the next state as progress and a return operation. An experimental one-line change expresses these in a single deferred call. The provider still runs once, before the state transition. Checked Soma extraction retained the public interface and discharged the 33 existing source properties. The control reproduced the release image SHA-256, and both kernel files are 28,738,640 bytes.

To reproduce the allocation-site probe, prepend the [sampling hook](guest-allocation-profiler.ml) to `mirage/main.ml` in a scratch copy of `unikernel`, build its release image, and run 48 checked commands. The guest writes the sampled word counts and twelve-frame stacks to stderr at exit. Apply the [one-line experiment](runtime-advance-experiment.patch) in a separate copy for timing and regenerate the checked compiler product before building. The release and experimental kernel SHA-256 values are `f52c367d96efa3904425cc4badb6044e1f11f59d33c7c628be35d8a0a9198e64` and `a57864e443c7091a46b3c809c1bbc48ae5317691774bfb09e7a2f5cf42bb33dd`, respectively.

Seven CLIs ran 48 commands each in one warm-up and four measured paired rounds. All 70 sessions passed 3,360 checked commands. In OpenCode the candidate ran first in the first three measured rounds, so the independent QEMU comparison balances the order. Differences in this table are candidate minus release within round. [Seven-CLI timing](runtime-advance-seven-48.jsonl)

| CLI | Complete time change, ms | VM CPU change, ms | Peak change, MiB |
| --- | ---: | ---: | ---: |
| Claude | −5.2 | +0.5 | −1.7 |
| Codex | +19.9 | +0.6 | +0.2 |
| Grok | −5.7 | −14.9 | +0.1 |
| Muse | +12.1 | −14.8 | −2.2 |
| OpenCode | +64.7 | +58.1 | −2.1 |
| Pi | −17.6 | −13.1 | +1.0 |
| Prime | −29.2 | −3.6 | +0.2 |

An independent OpenCode series compared the two images directly with QEMU/HVF. All six possible runtime orders occurred once after warm-up. The same three Bun engine settings applied to OpenCode on every runtime. All 21 sessions passed 1,008 command checks. The experimental image is labeled `kykeon-baseline` in the raw file. [Balanced QEMU comparison](runtime-advance-opencode-qemu.jsonl)

| Runtime | First VM observation, s | First model request, s | Final checked result, s | Complete session, s | VM CPU, s | Peak VM footprint, MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Ordinary Kykeon | 0.118 | 1.846 | 3.213 | 3.256 | 3.082 | 791 |
| One-call trap step | 0.119 | 1.822 | 3.209 | 3.255 | 3.090 | 790 |
| QEMU-HVF | 0.014 | 1.587 | 2.929 | 2.973 | 3.005 | 1,056 |

The single-call step finished sooner in three of six matched rounds. Its median paired elapsed change was +6.2 ms and its CPU change was −4.6 ms. Looking at ordinary Kykeon and QEMU, 259 ms of the 283 ms difference between complete-session medians was present by the first model request. The 104 ms difference at first VM observation includes launcher work and the process-sampling interval. These checkpoints precede the first shell command.

Exit counters from three matched 48-command pairs each for OpenCode, Claude and Pi showed fewer minor-heap words allocated in all nine pairs. The median reduction was 114.1 MiB for OpenCode, 113.9 MiB for Claude and 20.8 MiB for Pi, with 55, 57 and 10 fewer minor collections respectively. Both native and bytecode differential executables passed the 107,559 runtime comparisons and contracts, including trap handling, pending promises and 5,000-trap restarts, and the separate lifetime and exception checks. The release retains the existing trap step given the mixed whole-session timings. [Counters](runtime-advance-gc-counters.jsonl) · [Differential checks](runtime-advance-differential.txt)

The earlier four-runtime OpenCode comparison also had a gap before the first model request: 1.976 s on Kykeon, 1.570 s on warm Docker, 1.823 s on QEMU and 2.458 s on Apple Container. Full sessions in that series took 3.705, 3.154, 3.447 and 6.375 s respectively. The fraction present before the first model request varies between runs, but startup contributed to the Docker and QEMU differences in both comparisons where those systems were present. [Earlier four-runtime samples](shell-byte-code-four-runtime-long.jsonl)

## Direct staging of OpenCode, Pi and Prime at launch

The Python archive packer already knew the payload, runtime, destination and broker URL. It converted those values into command-line arguments, then imported and constructed the profile helper's CLI parser to recover them. It now calls a staging function with those values directly. The standalone commands still use their CLI parsers and share the same token checks and profile staging functions. Existing ELF discovery, cached archives, model selection and per-run credentials continue to use the same inputs.

In a 24-pair OpenCode pilot after warm-up, the new path saved a median 8.9 ms of host preparation time, 8.5 ms of process-tree CPU and 2.49 MiB of peak helper RSS. A separate eight-pair pilot finished the 48-command session 29.3 ms sooner in the median pair (seven of eight faster). [Host pilot](opencode-direct-stage-host.jsonl) · [Guest pilot](opencode-direct-stage-guests.jsonl)

The production change went through a fresh balanced-order comparison across three CLIs, with one warm-up, 16 measured host pairs and six measured full-session pairs per CLI. Host preparation ends immediately before vmnet starts and includes rootfs publication and broker registration. Every one of the 48 measured host pairs used less elapsed time, CPU and peak RSS. In the table, positive values are savings, calculated within each pair. Whole-session timing includes the VM and all 48 checked commands. [Host preparation](managed-direct-stage-host.jsonl) · [Guest sessions](managed-direct-stage-guests.jsonl)

| CLI | Host elapsed saved, ms | Host CPU saved, ms | Host peak RSS saved, MiB | Full-session elapsed saved, ms | Faster session pairs |
| --- | ---: | ---: | ---: | ---: | ---: |
| OpenCode | 9.97 | 10.07 | 2.48 | 57.85 | 5/6 |
| Pi | 9.12 | 9.81 | 2.48 | 32.54 | 5/6 |
| Prime | 6.20 | 8.18 | 2.55 | −9.53 | 2/6 |

The change is retained for its reproducible host savings. Whole-session variation can exceed the host saving, especially on Prime. The 18 guest pilot sessions and 42 guest holdout sessions passed 2,880 checked shell commands. The existing OpenCode, Pi, Prime and archive test suites passed all 44 checks. For reproduction, pass the directory containing the four previous packer/profile scripts to `python3 bench/coding-agents/managed_stage_ab.py`. Use `--host-only --pairs 16 --seed 534890` for the host series. [Reproduction harness](managed_stage_ab.py)

The retained launcher then ran the matched OpenCode workload on all four runtimes. The reported series includes one warm-up and five randomized measured rounds per runtime, the same Bun settings, and all 1,152 checked shell outputs. An earlier attempt stopped before Docker completed its warm-up because its filesystem became read-only. The timed series below used a fresh Docker VM that passed a write preflight. [Four-runtime samples](managed-stage-opencode-four-runtime.jsonl) · [Disk inventory](managed-stage-opencode-disk.json)

| Runtime | Final tool result, s | Complete session, s | VM CPU, s | Peak host VM memory, MiB |
| --- | ---: | ---: | ---: | ---: |
| Kykeon | 3.290 | 3.338 | 3.163 | 790 |
| Apple Container | 5.572 | 5.837 | 3.779 | 1099 |
| Warm Docker | 2.766 | 2.861 | 2.850 | 3268 |
| QEMU-HVF | 2.911 | 2.950 | 2.975 | 1042 |

The dedicated Docker VM peaked at 3,268 MiB on the host. OpenCode itself had a 535 MiB median cgroup peak inside it. The temporary Docker VM was removed after recording the samples and disk inventory.
