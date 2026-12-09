# Fresh coding-agent turns on Docker, Linux microVMs and Kykeon

Kykeon finished first for Codex and Muse. Both Linux runtimes finished faster for the other five CLIs and reached the first tool-bearing model request sooner for all seven. Codex and Muse spent roughly 4.4–5.1 seconds after their final tool result on Linux. The measurements locate this delay but do not identify its cause. OpenCode and Prime show the largest Kykeon startup gaps, about 1.0–1.2 seconds to first request.

Kykeon used less host VM CPU than Docker for four CLIs and less than the Linux microVM for five. The Prime CPU difference versus the microVM was only 0.014 seconds. Kykeon had the lowest absolute host VM footprint for all seven. The Docker VM already occupied about 4 GiB before each measured turn, after image import on this host. Docker container cgroup peaks ranged from 16 to 555 MiB. These measurements do not establish an incremental host-memory cost per Docker container.

## Results

Medians of five measured turns per CLI and runtime (105 measured, 21 warm-ups). In each cell the order is **Kykeon / Docker / Linux microVM**.

| Agent | Elapsed s | VM CPU s | Host physical footprint MiB |
| --- | ---: | ---: | ---: |
| codex | 1.321 / 5.809 / 5.801 | 0.412 / 0.494 / 0.604 | 463.6 / 4083.1 / 714.9 |
| claude | 1.813 / 0.920 / 0.967 | 1.189 / 0.895 / 0.987 | 621.2 / 4083.1 / 780.7 |
| grok | 0.778 / 0.445 / 0.383 | 0.335 / 0.436 / 0.421 | 254.2 / 4083.2 / 573.2 |
| muse | 1.678 / 5.500 / 5.562 | 0.855 / 0.965 / 1.032 | 540.4 / 4109.8 / 917.8 |
| pi | 1.134 / 0.531 / 0.503 | 0.462 / 0.515 / 0.523 | 255.2 / 4110.1 / 520.0 |
| opencode | 3.404 / 2.419 / 2.514 | 2.740 / 2.403 / 2.555 | 817.9 / 4110.2 / 1052.3 |
| prime | 3.017 / 1.800 / 2.031 | 2.077 / 1.788 / 2.091 | 461.3 / 4110.2 / 667.9 |

Docker-only counters below separate the already-resident engine from the container job. Idle footprint is the host measurement immediately before launch.

| Agent | Idle Docker VM MiB | Container peak MiB | Container CPU s |
| --- | ---: | ---: | ---: |
| codex | 4083.1 | 34.9 | 0.232 |
| claude | 4083.1 | 215.8 | 0.689 |
| grok | 4083.2 | 16.2 | 0.178 |
| muse | 4109.7 | 120.1 | 0.527 |
| pi | 4110.1 | 72.6 | 0.311 |
| opencode | 4110.2 | 554.7 | 2.182 |
| prime | 4110.2 | 97.6 | 1.533 |

[Raw samples, including warm-ups](docker-microvm-matched.jsonl)

## Time breakdown

| Agent | Start to first request s | Twelve tool calls s | Final response and teardown s |
| --- | ---: | ---: | ---: |
| codex | 0.783 / 0.281 / 0.333 | 0.480 / 0.449 / 0.415 | 0.043 / 5.099 / 5.046 |
| claude | 1.086 / 0.412 / 0.492 | 0.680 / 0.414 / 0.423 | 0.059 / 0.090 / 0.047 |
| grok | 0.604 / 0.255 / 0.271 | 0.124 / 0.105 / 0.078 | 0.042 / 0.081 / 0.032 |
| muse | 1.104 / 0.390 / 0.494 | 0.483 / 0.693 / 0.434 | 0.092 / 4.419 / 4.623 |
| pi | 1.012 / 0.397 / 0.417 | 0.093 / 0.069 / 0.070 | 0.030 / 0.064 / 0.010 |
| opencode | 2.740 / 1.618 / 1.736 | 0.618 / 0.692 / 0.732 | 0.058 / 0.106 / 0.055 |
| prime | 2.844 / 1.638 / 1.714 | 0.135 / 0.079 / 0.237 | 0.037 / 0.090 / 0.083 |

## Measurement

On the same 24 GiB Apple M4 Pro as the [Apple Container comparison](README.md), each real ARM64 agent CLI initialized a colocated jj workspace and executed the same twelve shell commands against a deterministic local model fixture. The harness checks every shell result and the final model request. Each runtime had one vCPU and a 4 GiB limit. Each round shuffled the order of the three runtimes (seed 137). Round zero warmed the host caches and is excluded from the medians. Images and binaries were already installed. Setup, real model inference, sustained compilation and concurrent agents are outside the measurement.

* **Kykeon** starts its normal agent launcher, prepares the payload, boots its Solo5 unikernel and tears it down for each turn.
* **Linux microVM** boots a fresh minimal QEMU 10.0.2 ARM virt machine accelerated by HVF. It uses Linux 6.12.28, a static PID 1, virtio disk and network, and the agent's Debian OCI root filesystem with private writes. Boot and shutdown are timed. This tests one microVM implementation on macOS.
* **Docker** starts and removes a fresh container on a running Docker Engine 29.10.1 inside a dedicated Lima 2.3.0 VZ VM. It uses the same OCI root layers as the Linux microVM. The engine stays up between turns. An internal Docker bridge reaches the fixture through a TCP relay in the VM. Docker Desktop could not start its backend on this host.

Elapsed time includes launcher entry through teardown. Host CPU is the VM process's user plus system CPU time, sampled every 10 ms. For the persistent Docker VM it is the change during the launch. Host memory is the largest sampled current physical footprint of the VM process, including any already-resident engine and filesystem cache. Docker cgroup peak memory and CPU describe the job inside the guest separately. Docker's total host footprint is relevant to dedicating a VM to these runs. Its cgroup peak is relevant to adding a container to an existing engine. The two memory measurements count different things. Host-side helper processes and energy are unmeasured.

## Reproduction

Use the Kykeon and Solo5 build, installed payloads, and seven prepared Apple OCI images described in the [benchmark README](README.md). Apple Container must already have created the corresponding unpacked snapshots. From this directory, on the benchmark host:

```sh
limactl start --name=kykeon-docker-bench --vm-type=vz --cpus=1 --memory=4 --disk=16 --mount-none --tty=false template:docker-rootful
python3 prepare_docker.py
python3 microvm.py prepare
# Leave this running in a separate terminal for the benchmark.
limactl shell kykeon-docker-bench -- python3 -u - < docker_relay.py
python3 compare_runtimes.py -n 5 > docker-microvm-matched.jsonl
limactl stop kykeon-docker-bench
```

## Launcher follow-up

Pi and OpenCode now reuse the same immutable-distribution archive mechanism as Prime on supported macOS launches. Per-run credentials, agent configuration and workspaces are packed afresh. The jj check and profile staging also defer downloader imports. A sequential before/after pilot on the same machine excluded one warm-up in each group and retained three before and four after turns per CLI. All twelve outputs matched in every launch. These are separate series, so changing machine load can affect the comparison.

| CLI | Median seconds to first VM sample, before / after | Median complete turn seconds, before / after |
| --- | ---: | ---: |
| Grok | 0.570 / 0.443 | 0.950 / 0.825 |
| Pi | 0.753 / 0.381 | 1.283 / 0.874 |
| OpenCode | 0.778 / 0.414 | 3.889 / 3.326 |

Grok uses the same jj check but does no distribution archive reuse. Its change shows why the full before/after timing difference cannot be attributed to the cache alone. Pi and OpenCode still trail the earlier Docker and QEMU medians. [Raw pilot data](launcher-prefix.jsonl)

### Guest CPU profile

A separate diagnostic tender requested a vCPU stop approximately every 500 µs during two validated turns per CLI. It recorded the guest execution mode, program counter and link register. Timing comparisons use the ordinary tender. Kernel-mode samples cover time spent executing guest code and can cluster immediately after a blocking instruction. [Profile counts by CLI and symbol](guest-pc-profile.jsonl)

* OpenCode had 226 of 1,805 kernel-mode samples in page mapping. Of those, 206 landed immediately after the barrier following a whole-ASID TLB invalidation. Claude showed the same instruction in 89 of 101 mapping samples.
* Prime had 644 of 3,240 kernel-mode samples in memcpy with the link register in the bigarray-to-string copy routine. Its installed Python ELF has a 27-byte PT_INTERP at file offset 19,598,016. The loader requests bytes zero through the end of this field before slicing it.
* Grok and Prime both spent kernel samples converting characters into numbers in filesystem code. The extracted path splitter converted every byte to an integer to find slash delimiters, even on ordinary paths that cannot match a synthetic proc file.

A separate packer-only trial randomized ordinary packing and archive cloning within five pairs per executable. Both paths included jj and a fresh home configuration. Grok's median dropped from 182 to 124 ms and Claude's from 281 to 129 ms. A guest build was running during this isolated trial. These numbers measure host packaging and exclude VM execution. [Packer measurements](executable-pack.jsonl)

The seven production entry points subsequently passed a full fixture turn each after enabling the immutable-executable cache for Codex, Claude, Grok and Muse as well. The six newly cached profiles used about 1.48 GiB of persistent host disk in this checkout, in addition to the existing 475 MiB Prime cache. This is a disk-for-launch-time tradeoff.

The [resource measurements](RESOURCE-USAGE.md) include subsequent guest optimizations, per-workspace disk costs and a fresh comparison on all four runtimes.
