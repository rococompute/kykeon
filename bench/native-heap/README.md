# Solo5 native heap after Chromium exits

Two fresh Kykeon VMs ran the headless calculator workload 64 times with the shader disk cache disabled. A diagnostic build sampled the linked Solo5 C allocator using `mallinfo()` at each completed init wait. Both guests completed the final browser check and exited successfully. The CSV records all 128 samples in bytes, other than the free-chunk count. [Wait samples](wait-samples.csv)

| VM | Launch | Arena (MiB) | Allocated (MiB) | Free (MiB) | Free chunks | Top free chunk (bytes) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 1 | 71.41 | 48.16 | 23.25 | 468 | 3,392 |
| 0 | 64 | 315.70 | 270.73 | 44.97 | 12,761 | 4,016 |
| 1 | 1 | 71.35 | 48.36 | 22.98 | 467 | 3,344 |
| 1 | 64 | 326.63 | 275.62 | 51.01 | 12,674 | 134,992 |

About 89–91% of arena growth between launches 1 and 64 was in chunks the allocator still counted as allocated. This includes memory held on behalf of other allocators. These counters measure guest allocations. Determining their contribution to host footprint requires observing which guest pages are resident. The free space at the arena's upper end was at most 132 KiB at the two final checkpoints. In this Solo5 build, shrinking the program break only moves a pointer. [Solo5 program break](../../../solo5-mac/ocaml-solo5/nolibc/sysdeps_solo5.c)

## Paired managed and native measurements

Two further VMs sampled `(Gc.quick_stat ()).heap_words` and native `mallinfo()` at the same completed waits. Each guest ran all 64 launches. An OCaml word is eight bytes in this build. [All 128 paired readings](paired-samples.csv)

| VM | Major heap at exits 1 → 64 (MiB) | Native allocated at exits 1 → 64 (MiB) | Difference between the two growth measures (MiB) |
| --- | ---: | ---: | ---: |
| 0 | 12.62 → 239.61 | 48.01 → 281.35 | 6.34 |
| 1 | 11.86 → 177.27 | 47.42 → 222.70 | 9.87 |

Major-heap capacity growth measured 97.3% and 94.4% of native allocated-byte growth. The Solo5 C library services anonymous memory mappings through its aligned allocator, so the two counters overlap. Major-heap capacity includes space available to the collector as well as live objects. These two VMs were sampled at ordinary waits with no additional collection. [Solo5 mapping implementation](../../../solo5-mac/ocaml-solo5/nolibc/mmap.c)

## Reachability at the final wait

Two separate VMs added a diagnostic only at wait 64. The guest recorded major-heap capacity and native allocated bytes, ran two full major collections, sampled GC and native statistics again, and counted the words reachable from the VFS root with `Obj.reachable_words`. The reachability count includes accessible static OCaml blocks and can include objects also held through other roots. It measures a graph of OCaml objects and excludes native backing outside that graph. [Final readings](exit-64.csv)

| VM | Major heap before → after (MiB) | Live objects after (MiB) | Collector-reported free space after (MiB) | Reachable from VFS root (MiB) | Decrease in native allocated bytes (MiB) |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | 240.48 → 160.65 | 114.73 | 45.76 | 77.94 | 77.80 |
| 1 | 237.53 → 160.27 | 114.20 | 45.92 | 77.94 | 75.31 |

The size of the VFS graph was about 68% of the collector’s live-word count in both VMs. The differing treatment of static blocks prevents an exact ownership attribution. Runtime heap sizing and data kept through the filesystem both contribute to the sustained guest heap. These terminal collections ran after the measured browser work and provide no timing result for a different collection policy.

## Startup with a smaller nursery and a tighter major heap

The candidate combines a 4 MiB nursery with a major-heap space overhead of 60. The control uses 16 MiB and 300. The experimental image changed the two literals in the generated guest, with the corresponding Soma source edit recorded here. Each of six fresh VMs ran 64 separate Chromium processes under the matched headless calculator workload, keeping one profile per launch. The second set reversed platform order. Startup is the mean for launches 2–64 within each VM. Host footprint is the lifetime peak through launch 64. [Source change](paired-sizing.patch) and [384 measured launches](sizing-sustained.csv)

| Platform and settings | Warm startup (ms), VMs 0 / 1 | Lifetime peak (MiB), VMs 0 / 1 |
| --- | ---: | ---: |
| Kykeon, 16 MiB and 300 | 323.76 / 326.71 | 936.64 / 959.96 |
| Kykeon, 4 MiB and 60 | 326.44 / 326.03 | 852.33 / 858.77 |
| Apple container | 206.40 / 206.69 | 781.60 / 782.35 |

The smaller settings reduced peak footprint by 84.31 and 101.19 MiB. In startup time they cost 2.68 ms in VM 0 and saved 0.68 ms in VM 1. Both Kykeon VMs still exceeded the Apple footprint and startup time.

The fresh-VM comparison verified the calculator DOM or the visible frame on all 72 runs. Each cell is the median of six launches. Timing and footprint were measured in separate rounds, with all six platform orders represented in each set. [Fresh startup measurements](sizing-fresh.csv)

| Workload | Configuration | Startup (ms) | Peak (MiB) |
| --- | --- | ---: | ---: |
| headless | control | 354.70 | 550.33 |
| headless | sizing | 356.80 | 535.44 |
| headless | apple | 318.61 | 961.45 |
| headful | control | 344.73 | 605.88 |
| headful | sizing | 391.62 | 572.05 |
| headful | apple | 319.53 | 990.35 |

## Nursery size at major-heap overhead 15

Both Kykeon guests used the stable file-object hash and a major-heap overhead of 15. The only configuration change between them was the nursery. Two rounds ran all three configurations in reverse order across rounds. Each VM completed 64 calculator launches with retained profiles. Startup and instructions are means across launches 2–64, and footprint is the host process lifetime peak at launch 64. [384 launches](nursery-at-15.csv)

| Configuration | Warm startup (ms), rounds 0 / 1 | Host instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| 4 MiB | 339.24 / 346.78 | 3.81 / 3.82 | 780.97 / 770.31 |
| 16 MiB | 342.50 / 342.94 | 3.73 / 3.71 | 787.00 / 802.92 |
| Apple | 207.91 / 208.92 | 1.77 / 1.77 | 781.72 / 781.36 |

## Retained file payloads after 64 launches

At the 64th completed init wait, two diagnostic guests walked the live VFS tree, visiting each inode once. Both counted 11,265 inodes and 6,990 memory-backed regular files. Profiles remained on disk as in the sustained timing test. Each VM held 54.61 MiB of logical file data in 75.52 MiB of byte buffers. Basenames whose aggregate logical size was zero still accounted for 9.51 MiB of capacity, including 4.50 MiB in 64 empty History journals. [Per-basename census](vfs-payload.csv)

The probe divided each file's logical bytes into 4 KiB pieces plus its final short piece. It compared the bytes themselves and counted the length of each distinct piece once across all files. The distinct content occupied 3.47 and 3.46 MiB in the two VMs. Neither VM had a wholly zero-filled piece. These figures bound the payload savings possible with ideal sharing. A real implementation would also use space for indexes, references and writable copies. All census work ran after the last browser exit. [Distinct content](vfs-distinct-pages.csv) and [guest probe](vfs-payload-probe.ml)

A second diagnostic compared four possible sharing granularities. For this measurement it keyed each piece by length and MD5 fingerprint to limit the diagnostic's own memory use. An initial attempt to retain the full contents at all four granularities exhausted its diagnostic VM heap and was excluded. Each completed VM had 4,046 nonempty memory-backed files. Whole-file fingerprints accounted for 27.10 and 27.11 MiB of distinct bytes. Using 64 KiB pieces reduced this to 14.80 MiB in both VMs, 16 KiB pieces to 7.85 and 7.85 MiB, and 4 KiB pieces to 3.44 and 3.45 MiB. Sharing granularity changes both the available savings and the number of references needed. The four-granularity diagnostic used separate VMs from the exact-byte comparison above. [Counts by granularity](vfs-chunk-sizes.csv)

## VFS buffer sizing with a 4 MiB nursery and major-heap overhead 30

The candidate releases the byte buffer when truncating a regular file to zero if capacity is at least 4 KiB. Once capacity reaches 4 KiB, growth reserves the larger of the requested size and 125% of the current capacity. Both Kykeon configurations used the stable file-object hash. Soma verified the edited VFS source and extracted the implementation compiled into the candidate. Four runtime boots passed. Separate writer and reader descriptors verified shrink and regrow, file size, offset preservation and zero filling at six initial sizes, including 4,095, 4,096 and 4,097 bytes. [Kykeon source patch](vfs-buffer-sizing.patch) and [descriptor check](vfs-buffer-check.c)

All 384 sustained launches passed. Each warm-start value averages launches 2–64 in one VM. Peak is the host process lifetime peak through launch 64. [Sustained trials](vfs-buffer-sustained.csv)

| Configuration | Warm startup (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| control | 336.89 / 332.22 | 3.67 / 3.65 | 797.36 / 787.44 |
| vfs | 338.07 / 334.48 | 3.70 / 3.69 | 776.97 / 768.64 |
| apple | 208.20 / 209.03 | 1.76 / 1.76 | 781.41 / 781.28 |

All 72 fresh-VM launches passed the calculator or visible-frame check. Each median uses six timing trials or six separate footprint trials. [Fresh trials](vfs-buffer-fresh.csv)

| Configuration | Headless (ms / MiB) | First frame (ms / MiB) |
| --- | ---: | ---: |
| control | 381.90 / 534.35 | 354.00 / 552.45 |
| vfs | 382.35 / 534.27 | 362.58 / 557.02 |
| apple | 326.06 / 961.37 | 323.82 / 990.31 |
