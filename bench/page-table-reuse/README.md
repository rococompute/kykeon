# Reusing Kykeon page-table pages

Kykeon allocates each 4 KiB guest page-table page separately. This experimental patch to the native page-table allocator keeps up to 32 recently released pages while another table remains live. Each allocation clears the full page before use. Freeing the last live table releases every spare. The experiment used the single-vCPU kernel. [Kykeon source patch](reuse.patch)

Run `python3 bench/page-table-reuse/check.py` from the Kykeon checkout. The host test compiles the original and patched allocator and recursive teardown directly from the checkout. It verifies 4 KiB alignment, zeroed contents after dirty reuse, allocation failure, nested table teardown and complete release. For the same sequence of 6,441 table requests, backend allocations and frees both fell to 3,241. [Test](check.py)

Three one-vCPU, 4 GiB VMs per configuration each ran 16 fresh-profile Chromium calculator processes. All 144 launches returned the expected DOM and exited successfully. The two Kykeon arms used identical browser and disk settings. Warm time is the median of the three VM means over launches 2–16. Memory is the median VM process lifetime peak at launch 16. The reuse candidate was slower and consumed more memory in two of the three paired rounds. It remains a benchmark patch. [Browser measurements](browser.csv)

| Configuration | Warm launch (ms) | Peak at launch 16 (MiB) |
|---|---:|---:|
| Kykeon control | 313.10 | 750.83 |
| Kykeon with 32 spare pages | 314.24 | 751.74 |
| Apple container | 213.82 | 704.30 |

Two separate instrumented Kykeon VMs counted allocations until each successful driver wait. Both completed four calculator launches. Roughly 6–7% of requests on launches 2–4 could reuse one of the 32 spares. [Allocation counts](counts.csv)

## Allocating tables in groups

The first experiment used 64 KiB-aligned slabs. Fifteen slots in each slab held zero-initialized 4 KiB page tables and one held metadata. The allocator returned the slab when its last page was freed. In the same 6,441-request host test this required 403 backend allocations and 403 frees. A second experiment used one list of groups per address space, with sixteen table slots per group and ordinary 4 KiB alignment. Teardown released the groups directly. Its host test interleaved three address spaces, forced allocation failures at group boundaries, verified every page's contents across other roots' destruction, and checked that every allocation was freed. Both kernels passed guest runtime, wait, static exec and PIE exec tests. [Shared-slab patch](slab.patch), [address-space-owned group patch](arena.patch) and [host tests](check.py)

Each experiment used three 16-launch VMs per configuration. All 288 launches verified the calculator DOM and guest exit. The values are medians across VMs. Times use per-VM means over launches 2–16. Peaks are host VM lifetime physical footprints through launch 16. The shared slabs raised footprint in every pair. Lower alignment and address-space ownership brought the peak close to control. [Shared-slab launches](slab-browser.csv) and [address-space-owned launches](arena-browser.csv)

| Experiment | Configuration | Warm launch (ms) | Peak (MiB) |
|---|---|---:|---:|
| Shared slabs | Control | 307.18 | 750.74 |
| | Shared slabs | 306.19 | 811.86 |
| | Apple container | 212.46 | 704.10 |
| Address-space groups | Control | 308.68 | 752.03 |
| | Address-space groups | 309.28 | 746.69 |
| | Apple container | 212.36 | 704.11 |

Two further VMs per configuration each ran 64 fresh Chrome processes with fresh profiles, reversing the configuration order in the second round. All 384 launches verified the calculator DOM and exit. The address-space groups increased peak memory in both pairs. The small change in mean warm latency reversed between rounds. [Per-launch measurements](arena-sustained.csv)

| Configuration | Mean warm launch by VM (ms) | Peak at launch 64 by VM (MiB) |
|---|---:|---:|
| Kykeon control | 320.56 / 325.20 | 941.94 / 963.31 |
| Kykeon address-space groups | 321.27 / 322.99 | 968.49 / 968.83 |
| Apple container | 206.45 / 205.45 | 782.14 / 781.67 |

Fresh-VM headless runs with address-space groups took 351.20 ms and peaked at 541.77 MiB, compared with 354.05 ms and 551.48 MiB on control. All six headless footprint pairs favored the candidate. The first visible frame took 358.35 ms versus 447.47 ms on control and 317.80 ms on Apple. One paired frame timing swung 162 ms in the opposite direction. These are six timing rounds and six separate footprint rounds per workload, with all 72 DOM or frame checks passing. [Fresh measurements](arena-fresh.csv)

Two instrumented VMs per variant counted group allocations over four browser launches. The shared-slab variant allocated a median 189.5 groups per warm launch, with a median peak of 146 live groups. The address-space variant allocated 205.5 groups, with a median peak of 141.5. Both peaks represent about 9 MiB of requested group storage. This excludes the native allocator's overhead, fragmentation and backing retained after release. [Live and allocated group counts](backing-groups.csv)

## Where the leaf tables come from

During six warm launches in two instrumented VMs, Kykeon split 2,603–2,659 existing 2 MiB mappings into 4 KiB leaf tables per launch. A second pair of VMs attributed 1,518 such splits per warm launch to inheriting archive-backed pages during fork, and 552 to mapping executables from the archive. At creation of a new address space, zero initially generated leaf tables qualified for replacement by an aligned block in these runs. [Creation by level](creation.csv) and [split sites](split-sites.csv)

A third pair of VMs examined the source descriptors at fork. In each warm launch, 1,440–1,446 inherited bands consisted of 512 present file pages with consecutive physical addresses and identical attributes. None of those groups had the physical alignment needed for a 2 MiB block on the measured archive. The same number of calls copied all 512 entries on their first access to the destination band. [File-mapping measurements](inherited-bands.csv)

A separate browser fork prototype installs a private copy of the parent leaf table when the entire destination band is being overwritten. It verifies the source file flags, the offset records and the unused destination records, and uses the existing path for partial bands and active translation roots. The child receives an independent table with the parent's exact page permissions. This skips clearing a new table and expanding an identity block whose descriptors would immediately be overwritten. Two diagnostic VMs confirmed the operation actually ran during Chromium startup. The runtime, wait, static executable and PIE executable tests passed. A two-generation archive probe also checked that a child's private replacement left the parent's contents intact on both builds, using two archive offsets and two disk modes. [Prototype](copy-leaf.patch), [executed copies](direct-counts.csv) and [isolation checks](direct-isolation.csv)

Three 16-launch VMs per configuration gave 308.64 ms and 749.47 MiB for direct installation, 309.94 ms and 752.63 MiB for control, and 213.58 ms and 704.02 MiB for Apple. Separate fresh headless medians were 347.25 ms and 550.92 MiB for direct installation, versus 350.80 ms and 549.72 MiB for control. The candidate's visible frame took 337.29 ms versus 329.68 ms on control. Every browser verified the calculated DOM or the visible digits. [Repeated launches](direct-browser.csv) and [fresh launches](direct-fresh.csv)

The direct installer gave mixed results in two 64-launch VMs per configuration. Each column lists VM 0 and VM 1 in order. Startup is the arithmetic mean over launches 2–64. Footprint is the host lifetime peak at launch 64. The second round reversed the order of configurations. [All 384 launches](direct-sustained.csv)

| Configuration | Warm startup (ms) | Lifetime peak (MiB) |
| --- | ---: | ---: |
| Kykeon control | 322.62 / 326.77 | 938.85 / 958.94 |
| Kykeon direct installation | 325.09 / 326.16 | 948.94 / 935.97 |
| Apple container | 206.46 / 205.85 | 781.66 / 781.86 |

Direct installation made both metrics worse in VM 0 and improved both in VM 1. The measurements leave the prototype experimental.

## Archive page tables at child exit

Two diagnostic VMs recorded the initial descriptor and virtual address of each directly installed child table whose 512 descriptors formed an exact arithmetic progression. The diagnostic compared all 512 descriptors at address-space destruction. All 5,768 direct installations per VM qualified and all were released by the end of the fourth launch. In each VM, 5,735 tables (99.43%) still matched exactly at destruction. Thirty-three had at least one changed mapping. An intermediate edit that was later reverted would also count as a final match. Up to 780 tracked tables were live simultaneously, about 3.05 MiB of table storage. [Per-wait lifetime counts](leaf-lifetime.csv)

A separate prototype keeps up to 256 released leaf tables (1 MiB plus the pointer array). Each cached table has a single owner. The first descriptor selects a cache slot. At checkout, the guest checks every descriptor for equality and copies the source on any mismatch before publishing the table. Competing tables can evict each other. The cache is available across address-space lifetimes. [Experimental guest patch on top of the direct installer](leaf-recycle.patch)

Two diagnostic VMs avoided the copy for 385–683 of the 1,440–1,446 direct installations per launch. A final match at teardown therefore translated to a smaller number of usable hits at the next installation. In the matched 16-launch comparison, the medians of three VM means for launches 2–16 were 309.65 ms for control, 306.44 ms for direct installation, 310.61 ms with recycling and 213.14 ms for Apple. Median host lifetime peaks were 750.86, 750.75, 753.10 and 704.10 MiB respectively. [Cache counters](leaf-recycle-counts.csv) and [192 measured launches](leaf-recycle-browser.csv)

Two further 64-launch rounds reversed platform order. Mean startup covers launches 2–64. Footprint is the host lifetime peak at launch 64. [All 384 launches](leaf-recycle-sustained.csv)

| Configuration | Warm startup in VMs 0 / 1 (ms) | Lifetime peak in VMs 0 / 1 (MiB) |
| --- | ---: | ---: |
| Kykeon control | 322.60 / 334.95 | 980.81 / 945.89 |
| Released leaf cache | 322.65 / 326.13 | 937.89 / 929.28 |
| Apple container | 207.02 / 206.22 | 781.75 / 781.58 |

The fresh-VM comparison used six separate timing runs and six footprint runs per workload and configuration. All 72 runs verified the calculated DOM or first rendered digits. [Fresh-browser measurements](leaf-recycle-fresh.csv)

| Workload | Configuration | Median startup (ms) | Median peak (MiB) |
| --- | --- | ---: | ---: |
| headless | control | 371.65 | 551.13 |
| headless | recycle | 371.20 | 550.92 |
| headless | apple | 327.11 | 961.60 |
| headful | control | 363.03 | 606.10 |
| headful | recycle | 363.49 | 591.10 |
| headful | apple | 338.04 | 990.85 |

The guest runtime, wait, fixed-address executable and PIE executable checks passed. The two-generation archive fork probe verified isolation in whole-device and forced-extent modes with both archive offsets (4,096 and 4,608 bytes). A native ownership test verified eviction, exact reuse, last-descriptor mismatch and independent writable tables under UndefinedBehaviorSanitizer. AddressSanitizer stalled in macOS runtime initialization before the test entered main. The cache remains experimental.

The stalled host sanitizer overlapped part of the preceding measurements. A second fresh-VM comparison ran after it was stopped, with a new platform order. All 72 launches passed. [Fresh comparison after stopping the host check](leaf-recycle-fresh-repeat.csv)

| Workload | Configuration | Median startup (ms) | Median peak (MiB) |
| --- | --- | ---: | ---: |
| headless | control | 351.25 | 550.48 |
| headless | recycle | 353.50 | 551.66 |
| headless | apple | 315.95 | 961.92 |
| headful | control | 362.18 | 584.78 |
| headful | recycle | 327.97 | 614.11 |
| headful | apple | 325.06 | 989.29 |

The second 64-launch comparison also ran after the host test was stopped. The candidate’s peak was lower in VM 0 and higher in VM 1. [Repeated sustained comparison](leaf-recycle-sustained-repeat.csv)

| Configuration | Warm startup in VMs 0 / 1 (ms) | Lifetime peak in VMs 0 / 1 (MiB) |
| --- | ---: | ---: |
| Kykeon control | 326.56 / 329.19 | 944.08 / 933.61 |
| Released leaf cache | 326.95 / 331.96 | 927.36 / 953.13 |
| Apple container | 207.05 / 210.75 | 781.83 / 781.67 |

## Fork duration during repeated Chromium startup

Four fresh VMs ran 16 headless calculator launches each. Both platforms used the same driver executable and the same arm64 fork timing library. The Kykeon disk included the probe at the end of the archive and grew by 2 MiB, preserving existing member offsets and the disk-size residue modulo 2 MiB. The probe recorded successful calls through libc fork in Chromium from entry through return in the parent. For every launch, five observed calls appeared before the driver verified the DOM and reported completion. The table averages launches 2–16 and merges overlapping intervals within each launch. [Per-call intervals](fork-persistent-calls.csv), [per-launch durations](fork-persistent-timing.csv) and [probe source](../../../unikernel-browser/benchmarks/elf-ownership/browser-fork-timing.c)

| Round | Kykeon startup (ms) | Apple startup (ms) | Time inside observed forks, Kykeon / Apple (ms) | Difference outside those intervals (ms) |
| --- | ---: | ---: | ---: | ---: |
| 0 | 312.94 | 216.19 | 26.44 / 2.55 | 72.86 |
| 1 | 318.90 | 217.22 | 26.84 / 3.08 | 77.92 |

The difference inside the observed parent-side calls was about 24 ms in each round, or 23–25% of the instrumented startup gap. The intervals include any time the caller waited to run. Child-side work after parent return and process creation through other entry points fall outside this coverage. The measurements identify where elapsed time fell and cannot predict how much startup would improve if the calls became cheaper.
