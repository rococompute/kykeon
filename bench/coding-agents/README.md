# Coding-agent launch benchmark

The [retained configuration and measured results](RESOURCE-USAGE.md#retained-configuration-and-measured-results) cover installed disk, per-workspace private storage and the [seven-CLI production comparison](RESOURCE-USAGE.md#shell-byte-conversion-release-across-four-runtimes).

The [48-command comparison](RESOURCE-USAGE.md#48-checked-commands-with-the-shell-byte-conversion-release) covers complete sessions and repeated tool execution across all four runtimes. The [kernel snapshot trials](RESOURCE-USAGE.md#read-ahead-on-the-private-kernel-image) compare early read-ahead and private writable mappings on the host.

The current OpenCode headless launcher uses an optimizing compiler threshold of 8000. For a matched comparison, pass `--env BUN_JSC_useConcurrentGC=false --env BUN_JSC_useConcurrentJIT=false --env BUN_JSC_thresholdForOptimizeAfterWarmUp=8000` on all runtimes. Use 1000 to reproduce the earlier OpenCode profile. [Four-runtime OpenCode measurements](RESOURCE-USAGE.md#opencode-headless-optimizing-compiler-threshold)

The [Pi measurements](RESOURCE-USAGE.md#pi-launcher-cpu-and-baseline-jit-compilation) cover host archive preparation and matched four-runtime headless sessions. Delaying Pi's baseline compiler improved short sessions and regressed on the 1,536-command holdout.

The [192-command Pi comparison](RESOURCE-USAGE.md#pi-across-four-runtimes-at-192-commands) measures both agent launch orders on Kykeon against Apple Container, Docker and QEMU. The [executable reuse measurements](RESOURCE-USAGE.md#when-the-loader-can-reuse-jj-executable-pages) explain why identical jj commands have different costs across the seven CLIs.

Current four-runtime samples also include `pageins`, `disk_read_bytes` and `disk_write_bytes` from macOS libproc for the sampled VM process. For Docker, the harness subtracts each cumulative counter immediately before the turn because its VM stays up. The counts exclude I/O charged to other processes, including Kykeon's host archive packer. They describe macOS process accounting and do not measure all filesystem traffic issued by an agent. Use `compare_runtimes.py --env NAME=VALUE` to set the same guest option on all four runtimes for a single profile. Add `--compare-shared-prefix` to measure both Kykeon read paths in each round, and run `summarize_turns.py --rounds N --io SAMPLES` to summarize host I/O.

Pass `--baseline-tender /path/to/previous/solo5-hvt` to include that Kykeon build alongside the installed build and the Linux runtimes in each shuffled round. Use `--baseline-image /path/to/previous/agent.hvt` to compare guest builds under the same tender. With `--cycles 4`, each session executes 48 checked commands. Each recorded cycle includes the elapsed seconds from its first command request to its final checked result.

Seven upstream Linux ARM64 coding agents run one scripted turn against a local model fixture. Each agent has to create, read, search, copy, rename and delete files, run a pipeline and invoke jj. The harness checks stdout for each of the twelve commands, including the final marker. The fixture serves model responses over the API each CLI expects. This isolates launch and tool execution from remote model latency.

For the same seven CLIs on Docker Engine and a QEMU/HVF Linux microVM, see the [three-runtime comparison](DOCKER-MICROVM.md).

## Final release with bounded root-disk reads

Two matched runs on the M4 Pro completed all twelve tool-output checks on 224 fresh VM launches. The first series used nine measured pairs per agent. The confirmation reversed agent order and used five measured pairs per agent with a different seed. Each series also included one warm-up pair per agent. Each agent had lower Kykeon medians on all four metrics in each series separately. One Apple Pi attempt was repeated when its VM process could not be uniquely identified. The table shows pooled Kykeon / Apple medians over fourteen measured pairs per agent.

| Agent | Elapsed s | VM CPU s | Peak footprint MiB | Sampled peak RSS MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 1.223 / 1.988 | 0.373 / 0.763 | 464.1 / 516.5 | 479.1 / 761.1 |
| claude | 1.762 / 2.137 | 1.044 / 1.078 | 622.4 / 645.7 | 637.4 / 821.7 |
| grok | 0.735 / 1.966 | 0.300 / 0.724 | 254.3 / 434.5 | 269.0 / 616.3 |
| muse | 1.917 / 2.108 | 0.790 / 1.059 | 540.4 / 617.4 | 555.1 / 925.3 |
| pi | 1.313 / 1.915 | 0.440 / 0.837 | 255.8 / 426.7 | 272.1 / 561.5 |
| opencode | 3.552 / 3.691 | 2.575 / 2.779 | 812.4 / 970.9 | 827.1 / 1157.1 |
| prime | 3.155 / 3.438 | 1.991 / 2.056 | 461.3 / 497.8 | 563.0 / 672.2 |

Across 98 matched pairs, Kykeon finished faster in 92, used less VM CPU in 92, and had lower peak physical footprint in 98 and lower sampled peak RSS in 98. Elapsed time covers packaging, workspace initialization, the CLI turn and teardown. Memory and CPU are measured on the VM process. The comparison excludes model inference, shared-service overhead and host-wide energy. Raw rows are in `stream-matched.jsonl` and `stream-confirmation.jsonl`.

Read-only root mappings avoided intermediate block-cache allocations, but loading an executable also made many source file pages resident alongside the guest destination pages. For large copies, the new guest asks the tender to read into a reusable 256 KiB guest buffer and then copies from there into translated user pages. Small reads still use the mapped root. This keeps both peak physical footprint and sampled RSS low. The updated guest passed the nested fork/exec, heap and lock probes on the selected tender, the earlier mapped-root tender and the older switch installation. The large unaligned read test also preserved both boundary bytes.

## Earlier comparison with a private kernel snapshot and cached Prime payload

On the M4 Pro, all 112 fresh launches passed the twelve tool-output checks. Kykeon finished sooner and used less peak physical footprint in all 49 measured pairs. It used less VM CPU in 46 of 49 pairs, with a lower median for each CLI. The table gives Kykeon / Apple medians from seven measured pairs after one warm-up pair. One Apple Claude attempt was retried because its VM process could not be uniquely attributed. Raw measurements are in `snapshot-matched.jsonl`.

| Agent | Elapsed s | VM CPU s | Peak physical footprint MiB | Sampled peak RSS MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 1.185 / 1.843 | 0.389 / 0.738 | 463.8 / 516.3 | 844.9 / 760.8 |
| claude | 1.608 / 2.150 | 1.039 / 1.069 | 624.3 / 645.1 | 1001.2 / 821.4 |
| grok | 0.774 / 1.985 | 0.334 / 0.747 | 253.6 / 434.5 | 458.4 / 616.0 |
| muse | 1.644 / 2.095 | 0.821 / 1.045 | 540.3 / 617.5 | 973.7 / 925.7 |
| pi | 1.131 / 1.903 | 0.440 / 0.834 | 255.2 / 426.3 | 411.8 / 561.3 |
| opencode | 3.281 / 3.574 | 2.584 / 2.730 | 809.1 / 929.0 | 1049.7 / 1101.8 |
| prime | 3.014 / 3.383 | 1.960 / 2.074 | 460.7 / 497.5 | 703.5 / 672.1 |

The macOS tender takes a private filesystem clone of the open kernel image before reading its manifest. Aligned whole pages of read-only ELF segments share file backing. Partial pages, writable data and BSS retain their ordinary loading behavior. Unsupported snapshot or mapping configurations fall back to copying. The live guest finished after its original launch file was rewritten. The fork/exec, heap and lock probes passed on the updated tender. RSS includes resident file-backed pages and stayed higher for Codex, Claude, Muse and Prime.

Prime reuses a 475 MiB payload archive after checking the source tree. Credentials, workspace files and the remaining layers are packed fresh. In the separate nine-pair Prime test with the previous tender, Kykeon won all nine measured pairs on elapsed time, VM CPU and physical footprint. The initial cache-building launch took 4.01 s on Kykeon and 3.42 s on Apple. Subsequent elapsed medians were 2.99 s and 3.30 s. Raw measurements are in `prime-cached-matched.jsonl`.

## Earlier release comparison

All 112 fresh launches passed the twelve tool-output checks. Each agent ran one warm-up pair and seven measured pairs in shuffled platform order. The columns show median Kykeon / Apple values. The release build produced the same guest image as the tagged-translation trials below. This run includes the faster host dependency scan. The raw rows are in `release-matched.jsonl`.

| Agent | Elapsed s | VM CPU s | Peak physical footprint MiB | Sampled peak RSS MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 1.466 / 1.956 | 0.390 / 0.758 | 490.8 / 516.3 | 860.6 / 761.2 |
| claude | 1.741 / 2.142 | 1.063 / 1.058 | 650.1 / 644.5 | 1015.9 / 820.9 |
| grok | 0.836 / 1.964 | 0.322 / 0.745 | 280.4 / 434.6 | 474.5 / 616.5 |
| muse | 1.856 / 2.159 | 0.821 / 1.065 | 565.9 / 616.9 | 988.7 / 925.6 |
| pi | 1.344 / 2.034 | 0.466 / 0.920 | 281.6 / 426.9 | 427.6 / 561.3 |
| opencode | 3.616 / 3.773 | 2.648 / 2.900 | 818.2 / 1002.7 | 1048.1 / 1178.0 |
| prime | 3.637 / 3.466 | 1.951 / 2.124 | 487.3 / 497.7 | 719.3 / 672.0 |

Codex, Grok, Muse, Pi and OpenCode had lower median elapsed time, VM CPU and peak physical footprint. Grok, Pi and OpenCode also had lower sampled peak RSS. Claude finished faster in all seven pairs and had higher peak physical footprint in all seven. Prime used less CPU and physical footprint in every pair, and took longer in six of seven. Its VM was first observed at 1.665 s on Kykeon and 0.177 s on Apple. Time to its first tool-enabled model request was 3.472 s and 2.661 s respectively. Both platforms used the same pinned agent payload and local model fixture.

## Earlier launches with tagged guest address translations

On an M4 Pro with one vCPU and 4 GiB configured per VM, all 84 retained launches completed twelve checked shell commands. Each entry gives the Kykeon / Apple median from five measured pairs after one warm-up pair. Elapsed time includes packaging and teardown. CPU, physical footprint and RSS cover the attributed VM process. Two Apple Codex attempts and one Apple Claude attempt were retried because the sampler could not identify a unique VM process.

| Agent | Elapsed s | CPU s | Peak footprint MiB | Sampled peak RSS MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 1.514 / 2.022 | 0.403 / 0.744 | 490.8 / 516.2 | 860.7 / 760.5 |
| claude | 2.090 / 2.242 | 1.144 / 1.169 | 648.3 / 646.3 | 1014.0 / 822.7 |
| grok | 0.828 / 2.012 | 0.340 / 0.761 | 280.4 / 434.6 | 474.5 / 616.2 |
| muse | 1.557 / 2.120 | 0.831 / 1.046 | 566.3 / 616.6 | 989.0 / 925.4 |
| pi | 1.154 / 2.033 | 0.442 / 0.831 | 281.9 / 426.3 | 428.0 / 560.9 |
| opencode | 3.581 / 3.771 | 2.636 / 2.794 | 838.3 / 953.7 | 1068.2 / 1127.2 |
| prime | 3.481 / 3.482 | 1.936 / 2.077 | 487.3 / 497.8 | 719.3 / 672.4 |

Claude used about 2 MiB more peak physical footprint. Prime’s elapsed medians differed by 1 ms. Codex, Claude, Muse and Prime used more sampled RSS on Kykeon. The RSS and physical-footprint counters account for clean file-backed pages differently. These trials do not measure host-wide cache, shared services, energy or real-provider latency.

The raw rows are in `asid-matched.jsonl`. The measured guest image SHA-256 is `0804ec5b20e910470cbe502a265a6cb96075d589b8b8fac66230651835d50044`. The matching Solo5 macOS tender and ABI came from `a6146fb`.

## Earlier launches with the read-only root disk

Five measured pairs per agent, one additional warm-up pair, same upstream payloads and writable package directories. All 84 launches passed the complete workload. Each cell is Kykeon / Apple. Physical footprint and RSS are host VM process metrics. Timing includes launch, the twelve commands and teardown. Raw data is in `readonly-matched.jsonl`. The guest SHA-256 is `1bc9baeed317865e00fe3a272f4365f64d87cf4d5d3adfb0b5dc15fe2ed0083e`.

| Agent | Elapsed s | CPU s | Peak footprint MiB | Sampled peak RSS MiB |
| --- | ---: | ---: | ---: | ---: |
| codex | 1.19 / 1.86 | 0.41 / 0.72 | 490.3 / 517.2 | 860.1 / 761.0 |
| claude | 1.80 / 2.17 | 1.27 / 1.11 | 648.2 / 645.2 | 1013.9 / 821.5 |
| grok | 0.77 / 2.01 | 0.33 / 0.76 | 280.4 / 434.4 | 474.4 / 616.2 |
| muse | 1.67 / 2.12 | 0.88 / 1.00 | 566.9 / 616.6 | 989.7 / 925.2 |
| pi | 1.04 / 1.87 | 0.44 / 0.81 | 282.5 / 427.7 | 428.5 / 562.7 |
| opencode | 3.90 / 3.76 | 3.07 / 2.94 | 828.6 / 1014.8 | 1058.5 / 1189.5 |
| prime | 3.58 / 3.63 | 1.97 / 2.12 | 487.4 / 497.7 | 719.4 / 672.4 |

Codex, Grok, Muse, Pi and Prime had lower median elapsed time, CPU and physical footprint. Prime's wall-time margin was 0.05 s. Claude used 3 MiB more footprint and 0.16 s more CPU. OpenCode used less physical memory but more elapsed time and CPU. Clean file-backed pages contribute differently to RSS and to macOS physical footprint. Kykeon's sampled RSS remained higher for Codex, Claude, Muse and Prime. The monitor does not measure host-wide filesystem cache, energy or shared-service costs.

## Earlier launches with matched payload ownership

Both platforms run the agent as UID 1000 and allow it to write bytecode beside the installed Python packages. The original Apple images copied those directories as root. Five paired trials plus a warm-up for each agent gave the medians below. Each of the 84 retained runs completed all twelve commands with the expected output. Pi's group was restarted after one launch could not be attributed to a unique VM process. The other groups used their first complete run. The raw data is in `ownership-matched.jsonl`.

| Agent | Kykeon s | Apple s | Kykeon MiB | Apple MiB | Kykeon CPU s | Apple CPU s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | 1.54 | 1.93 | 529.1 | 517.1 | 0.46 | 0.79 |
| claude | 2.17 | 2.23 | 686.5 | 647.3 | 1.35 | 1.17 |
| grok | 0.93 | 2.00 | 313.6 | 434.5 | 0.36 | 0.76 |
| muse | 1.94 | 2.16 | 596.0 | 617.8 | 1.00 | 1.12 |
| pi | 1.14 | 1.89 | 325.5 | 426.0 | 0.50 | 0.82 |
| opencode | 3.69 | 3.68 | 876.3 | 1017.2 | 3.02 | 2.82 |
| prime | 3.17 | 3.30 | 639.7 | 497.5 | 2.05 | 2.00 |

Grok, Muse and Pi used less elapsed time, peak footprint and VM CPU. Claude and OpenCode had close elapsed-time medians. The Prime ownership correction materially changed Apple's time and CPU. The version 2 image permits Python to reuse bytecode generated by earlier checks during the same launch. Prime won three of five paired wall-time trials on Kykeon, Claude four, and OpenCode two.

## Earlier fresh launches with the original Apple image permissions

Five measured rounds per platform and agent, plus one warm-up. Each of the 84 runs passed all twelve output checks. The raw results are in `root-read.jsonl`. These runs used version 1 Apple images, whose installed files under /opt were root-owned. Use `build/benchmark-tools/agent-root.hvt` with the reproduction command below. Its SHA-256 is `4812840ee8532a85c35e223774ef48e1f2f5b14fbf5f0789fbd496d9e8b4ce5e`.

| Agent | Kykeon s | Apple s | Kykeon MiB | Apple MiB | Kykeon CPU s | Apple CPU s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | 1.36 | 7.03 | 528.4 | 517.6 | 0.45 | 0.81 |
| claude | 1.84 | 2.34 | 684.0 | 646.8 | 1.29 | 1.16 |
| grok | 0.80 | 2.05 | 313.5 | 434.7 | 0.36 | 0.74 |
| muse | 1.76 | 2.34 | 595.2 | 616.2 | 0.97 | 1.13 |
| pi | 1.20 | 1.99 | 325.0 | 426.3 | 0.49 | 0.87 |
| opencode | 3.71 | 3.84 | 875.9 | 1009.9 | 3.03 | 2.91 |
| prime | 3.61 | 4.93 | 638.3 | 474.6 | 2.12 | 3.19 |

Kykeon's median elapsed time was lower for all seven agents. Three used less peak memory and CPU as well (Grok, Muse and Pi). OpenCode's elapsed-time margin was 0.14 s and its VM used more CPU. Four of the five measured Apple Codex runs spent over five seconds in teardown. The earlier matched run measured 2.04 s for Apple Codex and 1.30 s for Kykeon. All teardown samples are included.

## Prime packaging follow-up

Streaming the validated Prime distribution into the archive reduced median pre-VM time from **4.35 s to 1.42 s**. In seven paired fresh runs, Prime finished in **3.75 s on Kykeon and 5.00 s on Apple**, with 2.28 and 3.32 VM CPU seconds respectively. Peak physical footprint was **661 MiB on Kykeon and 475 MiB on Apple**. The other six agents use their earlier packing paths. See `prime-direct.jsonl` for the follow-up and `prime-startup.jsonl` for the preceding run.

The bsdtar path reads the pinned files directly using an mtree manifest. The archive comparison matched types, modes, owners, link targets and file content hashes across all 9,436 entries in the isolated payload images. Project root overlays and relocated workspaces keep the full staging path so they can replace distribution files.

## Results before direct Prime packing on December 4, 2026

Medians from the matched run in `measured.jsonl`. Memory is peak host VM-process physical footprint. The earlier Kykeon column is a historical fresh-launch baseline from checkout 926e75e with an older image and installed tender, using ten measured turns. It gives the size of the overall change across configurations. Isolated experiments below attribute individual gains.

| Agent | Earlier Kykeon s | Kykeon s | Apple s | Kykeon MiB | Apple MiB | Kykeon CPU s | Apple CPU s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | 6.03 | 1.30 | 2.04 | 543.6 | 516.7 | 0.48 | 0.77 |
| claude | 4.56 | 1.93 | 2.34 | 691.7 | 646.4 | 1.35 | 1.16 |
| grok | 2.12 | 0.82 | 2.06 | 321.9 | 434.6 | 0.38 | 0.74 |
| muse | 5.83 | 1.78 | 2.23 | 615.7 | 616.3 | 1.03 | 1.12 |
| pi | 2.31 | 1.20 | 1.99 | 333.2 | 427.3 | 0.53 | 0.82 |
| opencode | 5.50 | 3.89 | 4.07 | 872.8 | 1013.5 | 3.05 | 2.95 |
| prime | 14.22 | 6.78 | 5.02 | 655.2 | 474.7 | 2.22 | 3.20 |

Grok and Pi have clear margins on all three metrics. Muse's median memory difference is under 1 MiB. OpenCode's wall-time distributions overlap and its VM consumed slightly more CPU on Kykeon. Prime's median time to the first request was 6.60 s on Kykeon and 4.13 s on Apple. Its twelve tool calls then took 0.13 s and 0.73 s, respectively. The full-launch penalty is in setup. In a separate three-round Prime check, the Kykeon VM first appeared 4.35 s after invocation and then took 2.04 s to reach the fixture. Apple took 0.15 s and 3.92 s respectively. The raw observations are in `prime-startup.jsonl`.

## Installed-toolchain check

The normal launcher also completed the workload with the previously installed HVT and guest built against its headers. Three fresh measured launches per platform followed one warm-up. These results show what this checkout achieved before upgrading the HVT. Data are in `installed.jsonl`.

| Agent | Kykeon s | Apple s | Kykeon MiB | Apple MiB | Kykeon CPU s | Apple CPU s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| codex | 1.53 | 2.21 | 582.3 | 516.6 | 0.58 | 0.78 |
| claude | 1.84 | 2.23 | 704.2 | 645.6 | 1.33 | 1.05 |
| grok | 0.78 | 2.04 | 342.9 | 434.6 | 0.41 | 0.74 |
| muse | 1.71 | 2.15 | 630.4 | 617.5 | 1.07 | 1.01 |
| pi | 1.19 | 1.95 | 438.8 | 425.6 | 0.56 | 0.80 |
| opencode | 3.84 | 3.97 | 918.2 | 943.5 | 3.02 | 2.57 |
| prime | 6.51 | 4.83 | 708.5 | 474.7 | 2.28 | 2.96 |

## Causes and changes

- Mirage splits root disk reads into single sectors. Moving the launcher from 512-byte sectors to 32 KiB reduces a 256 KiB cache fill from 512 read hypercalls to eight. The rootfs writer pads the last block. This also works with the older tender.
- Restricted launches previously let libc retry an unreachable DNS server after the last tool response. A trace showed refused sends for GitHub, ChatGPT and Meta names followed by timed polls. The restricted resolver now uses local host entries and ends failed lookups promptly. In prepared-image runs the Codex and Muse delays fell by roughly two seconds.
- The launcher uses APFS clones for individual staged payload files and avoids validating the same profile twice. Prime's packer follows the validated distribution into the image once. The dependency scan computes guest paths per directory. On the installed Prime payload that scan fell from 0.322 s to 0.192 s, with the same twelve resolved libraries. Restricted pax also avoids redundant time headers. A previous Prime disk contained 9,461 per-entry pax headers.
- The guest image uses 16 KiB segment alignment so a compatible macOS tender can select native stage-2 granularity. With compatible headers and tender, large writes of zero can go through the host's page-aware zero operation. Paired runs reduced Pi's footprint from 443 to 333 MiB and Prime's from 726 to 664 MiB before the compact archive change. An additional experiment clearing released regions eagerly moved median footprint by about 4 MiB or less across four agents and was discarded.
- Kykeon's ELF loader reads fresh loadable segments into guest RAM up front. On the same prepared Codex disk a shell probe peaked around 64 MiB, while starting Codex just to print its version reached about 381 MiB. Codex has around 271 MiB in its executable segment. That measurement isolates a Codex startup cost. The contribution of executable loading to the full Prime and Claude peaks is still unknown. Demand-paged loading is a candidate for a separate kernel change.

## Large root disk reads

The root disk supplies complete sectors. A large executable read used to allocate a new 4 MiB buffer for every 4 MiB of contiguous data. It now reuses that buffer within the request. Concurrent requests own separate buffers and the block cache retains independent entries. In three alternating prototype runs per agent this reduced median peak footprint by 17 MiB for Codex, 10 MiB for Claude, 39 MiB for OpenCode and 12 MiB for Prime. The checked build passed 2,423 block comparisons in each of the native and bytecode tests, including concurrent reads, and passed the VFS root test.

## Where the memory peak appears

An additional instrumented turn sampled the VM footprint around each model request. Prime had already reached 653 MiB before the first request on Kykeon, out of a 656 MiB peak. Apple measured 472 MiB at that point and peaked at 475 MiB. Almost the entire Prime gap arose during startup.

Codex followed a different pattern. Its Kykeon VM had reached only 393 MiB before the first request, below Apple's 469 MiB. It reached 491 MiB before the jj version command and 543 MiB during that command. Apple rose from 512 to 517 MiB there. Claude's Kykeon VM reached 566 MiB before the first request and peaked at 703 MiB, compared with 548 and 645 MiB on Apple. Pass `--phase-memory` to reproduce this breakdown. The `spans` field in `phase-footprint.jsonl` reports maximum sampled MiB before the first request, between successive tool requests, and after the final request. A null indicates that the interval ended between samples.

A follow-up Prime trace showed 147 MiB at the initial agent exec after workspace setup. Prime then launched the same CPython executable 20 times. The first invocation checked the runtime, 18 invocations imported individual modules, and the last launched the REPL. Peak footprint at those exec boundaries rose from 207 MiB to 618 MiB before reaching 633 MiB during the shell turn. These observations identify the affected startup phase. They do not establish which guest pages were duplicated or retained. An isolated archive-header reader changed peak footprint by less than 1 MiB for Prime, Claude and Codex and was discarded.

Prime generated 741 bytecode files during guest startup. A private copy of its distribution with the corresponding checked-hash bytecode added about 20 MiB on disk. Across three alternating Kykeon trials (`prime-bytecode-ab.jsonl`), this changed median elapsed time from 3.89 to 2.81 s, CPU from 2.36 to 1.50 s, and peak footprint from 640 to 553 MiB. All twelve commands passed. The experiment used host CPython 3.11.15 bytecode with guest CPython 3.11.18. The production payload still uses the pinned distribution. A separate comparison regenerated all 741 files with the pinned Linux 3.11.18 compiler and installed the same files on both platforms. With writable distribution directories on both sides, Prime measured 3.12 s, 548 MiB and 1.49 CPU s on Kykeon versus 2.57 s, 482 MiB and 1.24 CPU s on Apple. See `prime-bytecode-matched.jsonl`. This configuration is experimental.

## Read-only root disk

On a compatible Solo5 HVF tender the launcher attaches the immutable root archive read-only. The tender can expose a direct mapping outside mutable guest RAM. The boot code verifies the attachment handle, byte length and sector size. Root file reads can then copy directly from the mapping. Text reads still return independent strings, and guest reads still go through the existing guest memory copy operation. Other devices, out-of-range requests and tenders without a full mapping use the regular block driver. Atomic publication of the archive preserves the inode that an existing VM is reading.

Three alternating prototype trials per agent (`readonly-ab.jsonl`) reduced median peak footprint by about 37 MiB for Codex and Claude, and 151 MiB for Prime. The production build passed 2,429 native and 2,429 bytecode block tests, including fallback, device identity, read boundaries and ownership of returned strings.

## Address-space switching

On a single-vCPU guest, the new tender can advertise a non-global AArch64 boot map. Kykeon then keeps one address-space identifier for the current guest table and leaves Solo5 on its original identifier. It invalidates guest translations before modifying or freeing that table, and when assigning the identifier to another table. Older tenders keep the full-flush path. Three alternating runs per agent (`asid-ab.jsonl`) reduced Claude's median CPU from 1.28 to 1.06 s and OpenCode's from 2.80 to 2.48 s. The repository's nested fork/exec environment, parent heap and pthread lock regressions passed on both images.

The normal checked release build produced the same image hash as the benchmark. Its nested fork/exec, heap and lock probes passed on both the matched tender and the older installed tender.

## CPU leads

In one traced full turn, 99,492 of 117,787 completed OpenCode syscalls were `clock_gettime`. Claude made 42,690 such calls out of 61,896. Prime made 48,936 `close` calls on already-closed descriptors. These counts identify operations worth timing. The CPU medians in the comparison come from runs with tracing disabled. Counts are in `syscall-counts.jsonl`.

A follow-up static ARM64 executable timed 100,000 direct syscalls in each of three rounds on each platform. Median durations for getpid, monotonic clock reads and realtime clock reads were respectively 40.0, 44.2 and 123.7 ms on Kykeon, versus 11.5, 13.2 and 13.2 ms on Apple. Both platforms used the same syscall instructions. Most OpenCode reads requested monotonic or coarse monotonic time (115,455 of 118,783 in one trace). The microbenchmark times are elapsed durations and include syscall entry and return. A Linux libc caller can also obtain time through its vDSO.

Six alternating scans of the installed Prime distribution resolved the same twelve libraries. Using directory-entry file types, reading the first 64 bytes unbuffered and reading ELF program headers together reduced the dependency scan median from 193 to 133 ms. This measures host preparation separately from VM CPU.

An additional three-pair experiment with the OCaml GC space-overhead setting at 30 saved 22 MiB for Prime and 35 MiB for OpenCode. It increased median elapsed time for each of the four tested agents, so the production settings are unchanged.

A Prime trace showed twelve children attempting to open `/proc/self/fd` before falling back to scanning descriptor numbers. Every child issued 4,078 failing closes. The checked release took a median 20.47 ms to execute the same 48,936 invalid closes in a standalone guest probe across seven repetitions. This accounts for a small part of the 171 ms elapsed gap in the release comparison.

Routing large immutable block reads directly from the host into guest RAM lowered Claude’s median RSS from 1,014 to 736 MiB in three alternating pairs, while physical footprint rose from 648 to 732 MiB. A host scratch-buffer variant showed the same tradeoff. Both prototypes were discarded.

## Reproduce on the measurement host

Start Apple Container and install the Kykeon agent payloads. From the Kykeon repository root, build the Apple images once if missing, then run the comparison.

```sh
python3 bench/coding-agents/images.py  # only if the local images are missing
python3 bench/coding-agents/compare_launch.py -n 9
python3 bench/coding-agents/compare_launch.py -n 5 --seed 73 prime opencode pi muse grok claude codex
```

The measured workspaces are adjacent Kykeon and Solo5 checkouts. Build the signed macOS tender in the Solo5 tree, link the checkout as `build/local-solo5` in Kykeon, and run `make -C unikernel`. This selects the same header for the guest and tender for the launcher. The commands above use that selection. Explicit `KYKEON_HVT_ABI_HEADER` and `KYKEON_HVT` paths also work.

| Component | Measured configuration |
| --- | --- |
| Machine | Apple M4 Pro, 14 logical CPUs, 24 GiB RAM |
| Operating system | macOS 26.6.1, build 25G76 |
| Apple Container CLI | 0.1.0, commit 0fd8692 |
| Kykeon | 22cf224 with the working-tree changes |
| Soma compiler checkout | 3b052568d4 |
| Solo5 host and HVT ABI header | a6146fb with the working-tree snapshot loader and streaming block-read changes |
| Final HVT binary SHA-256 | be9f012566561fc8c517b66613e78ca4bf03bf5e0cc11e7f512f8d56394e5055 |
| Final guest image SHA-256 | 366a621df4609e34b80c73af0ea314ec2def032cec2a11e27ded64e9cbffcb0c |

Each fresh VM has one vCPU and a 4 GiB memory budget. Both platforms initialize a colocated jj workspace and commit the starting files before the CLI runs. The executable hashes in `payload-sha256.json` match across the Kykeon payloads and the Apple image build inputs. The tested versions were Codex 0.169.0, Claude 2.1.328, Grok 1.0.89, Muse 1.4.24, Pi 1.5.2, OpenCode 1.19.6 and Prime 0.10.5. Apple uses Debian trixie-slim userspace. Kykeon uses its own Linux ABI implementation and guest shell. No live model or production broker is required.

Each reported series excludes its initial warm-up pair per agent. Platform order is shuffled with a fixed seed within each round. Kykeon's clock starts before image packaging and ends when the launcher exits. Apple's clock includes starting a new VM from its prebuilt local image and removing the container. The host filesystem cache and the Apple Container service stay warm. This measures a fresh turn on a developer machine. Image downloads, model inference, long-running sessions and project compilation are outside the measured workload.

## Reading the raw records

The values in `measured.jsonl` use seconds and bytes. Round zero is the warm-up. `ready` runs from invocation to the first model request with tools, `tools` spans the first through last such request, and `exit` includes the final response and teardown. `total` covers all three. Some Apple launches spent about five seconds in teardown. Those samples remain in the data.

`cpu` is the last sampled VM-process user and system CPU time. `peak_foot` is the maximum reported lifetime physical footprint up to the last sample. `foot` and `rss` are the largest sampled current physical footprint and resident set. In two samples the reported lifetime peak lagged the observed footprint by one page. Using the larger value leaves the reported medians unchanged. The monitor samples every 10 ms and identifies a new VM process on each launch. `command_cpu` records the separate macOS time(1) command result. Its accounting boundary differs across launchers, and it is unsuitable for comparing all host-side preparation costs. Kykeon's VM runs under its launcher, while Apple's Virtualization VM runs outside the CLI process tree. Adding those fields together would double-count VM CPU on Kykeon. The measurements do not include host-wide energy use or the footprint of all shared services.

`memory-zero.jsonl` contains paired full Kykeon launches with the same new tender. The base image uses ordinary zeroing. The zero image can hand large cleared guest ranges to macOS. Each pair uses the same guest build inputs apart from the zeroing change. The Apple workspace setup correction applies to the final paired benchmark in `measured.jsonl`.
