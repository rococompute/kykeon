# File object lookup during Chromium startup

The browser's file-object weak table uses physical equality. Its hash function returns zero for every key, putting all live entries into one bucket. The underlying Kykeon record has mutable kind, flags, position, reference count and pathname fields. Hashing those fields could make a key unreachable when the file changes. [Browser key](../../../unikernel-browser/soma/browser_object_key.soma) and [Kykeon file-object layout](../../soma/kernel_objects_native.definition)

Two diagnostic VMs counted successful and unsuccessful lookups in each table after every browser exit. For each lookup the guest checked whether the same object had appeared in that table's preceding 1, 4 or 16 lookups. The history used weak references and reset on every registration. Over launches 2–8 the first table averaged 111 lookups per launch, with 2.7% revisiting an object in its last 16 lookups. The second averaged 331.5 lookups with a 27.2% revisit rate. [Per-table counts](lookup-reuse.csv)

The experimental guest gives each new file object one immutable OCaml integer, assigned by an atomic counter at construction. The browser uses that integer as its weak-table hash. The original physical equality test still resolves collisions. Changing file state, duplicating a descriptor or moving an object during garbage collection preserves its hash. The prototype edits the generated guest and adds one word per file object.

## Measured effect of the hash change

A separately instrumented build counted calls to the physical-equality and hash functions. Across launches 2–64, the constant hash averaged 214,179 and 195,556 equality calls per launch in the two VMs. The stable hash averaged 225 and 223. All four VMs completed 64 fresh profiles and verified the calculator after every launch. [Comparison counts](hash-counts.csv)

The uninstrumented comparison ran two VMs per case with the order reversed in the second round. Startup is the mean over launches 2–64 and memory is the host lifetime peak at exit 64. [Per-launch timing and host counters](sustained.csv) and [generated prototype](stable-hash.patch)

| Configuration | Warm startup in VMs 0 / 1 (ms) | Instructions per launch (billions) | Peak footprint (MiB) |
| --- | ---: | ---: | ---: |
| control | 319.51 / 321.15 | 3.60 / 3.57 | 964.81 / 942.11 |
| hashed | 312.43 / 313.34 | 3.48 / 3.49 | 954.52 / 952.67 |
| apple | 207.63 / 206.68 | 1.78 / 1.76 | 781.35 / 781.27 |

In 72 fresh-VM trials, control and stable-hash headless medians were 369.20 and 366.40 ms, with 550.46 and 549.93 MiB peaks. The visible frame took 376.08 and 377.41 ms, with 597.58 and 607.40 MiB peaks. Six timing and six independent footprint trials were collected per workload and configuration. All DOM and frame checks passed. [Fresh trials](fresh.csv)

## Combining the hash with smaller heaps

The smaller heap used a 4 MiB nursery and a major-heap space-overhead setting of 60. The control used 16 MiB and 300. Two five-way rounds compared each individual change, both changes together, unchanged Kykeon, and Apple. The second round reversed configuration order. [All 640 verified launches](combined-sustained.csv)

| Configuration | Warm startup in VMs 0 / 1 (ms) | Peak footprint in VMs 0 / 1 (MiB) |
| --- | ---: | ---: |
| control | 328.45 / 335.47 | 961.33 / 962.27 |
| small | 332.56 / 330.99 | 859.52 / 846.10 |
| hashed | 323.76 / 322.04 | 950.39 / 942.83 |
| combined | 322.17 / 333.62 | 828.69 / 821.05 |
| apple | 208.09 / 207.81 | 781.38 / 781.49 |

The combined settings also completed all 72 DOM or visible frame checks in the fresh-VM comparison. Six timing and six independent footprint trials contributed to each cell. [Fresh launches](combined-fresh.csv)

| Configuration | Headless startup (ms / MiB) | First frame (ms / MiB) |
| --- | ---: | ---: |
| control | 355.05 / 551.07 | 359.68 / 604.67 |
| combined | 364.20 / 535.64 | 336.43 / 568.71 |
| apple | 331.25 / 961.56 | 327.61 / 989.58 |

## Independent source-built guest

The [source patch](checked-source.patch) spans the file-object factory and native layout in Kykeon and the weak-table key and its extraction expectation in unikernel-browser. Soma verified and extracted the public object factory, early root and browser key. The test image compiled the extracted layout, bindings, factory, key and early-root assembly into the guest. The [guest runtime checks](../../../unikernel-browser/tests/runtime.c) exited successfully.

The guest used the normal heap settings for this comparison. All 384 launches passed. The stable hash saved 5.49 and 7.28 ms per warm launch and about 110 million host instructions per launch in both rounds. Its lifetime peak increased by 1.30 and 5.19 MiB. [Source-built sustained trials](checked-sustained.csv)

| Configuration | Warm startup in VMs 0 / 1 (ms) | Instructions per launch (billions) | Peak footprint in VMs 0 / 1 (MiB) |
| --- | ---: | ---: | ---: |
| control | 325.44 / 327.50 | 3.59 / 3.59 | 946.69 / 945.21 |
| hashed | 319.95 / 320.22 | 3.48 / 3.48 | 947.99 / 950.39 |
| apple | 207.75 / 206.78 | 1.78 / 1.77 | 781.89 / 781.53 |

All 72 independent fresh-VM checks passed. Each timing and footprint median uses six trials. [Source-built fresh trials](checked-fresh.csv)

| Configuration | Headless startup (ms / MiB) | First frame (ms / MiB) |
| --- | ---: | ---: |
| control | 353.45 / 550.69 | 334.78 / 606.28 |
| hashed | 351.35 / 547.10 | 356.96 / 590.56 |
| apple | 327.63 / 961.60 | 326.84 / 989.32 |

## Source-built hash with major-heap space overhead 30

The hashed guest also used a 4 MiB nursery. The control used the constant hash with a 16 MiB nursery and major-heap space overhead 300. The second round reversed the order. All 384 DOM checks passed. [Per-launch measurements](heap-30-sustained.csv)

| Configuration | Warm startup in VMs 0 / 1 (ms) | Instructions per launch (billions) | Peak footprint in VMs 0 / 1 (MiB) |
| --- | ---: | ---: | ---: |
| control | 336.81 / 328.97 | 3.59 / 3.58 | 932.52 / 964.38 |
| hashed | 330.34 / 333.70 | 3.64 / 3.66 | 798.53 / 791.10 |
| apple | 208.74 / 209.87 | 1.78 / 1.78 | 781.64 / 781.78 |

## Source-built hash with major-heap space overhead 15

The hashed guest also used a 4 MiB nursery. The control used the constant hash with a 16 MiB nursery and major-heap space overhead 300. The second round reversed the order. All 384 DOM checks passed. [Per-launch measurements](heap-15-sustained.csv)

| Configuration | Warm startup in VMs 0 / 1 (ms) | Instructions per launch (billions) | Peak footprint in VMs 0 / 1 (MiB) |
| --- | ---: | ---: | ---: |
| control | 330.30 / 329.13 | 3.60 / 3.59 | 930.53 / 938.24 |
| hashed | 347.48 / 343.82 | 3.82 / 3.79 | 780.96 / 775.31 |
| apple | 208.16 / 208.24 | 1.77 / 1.77 | 783.10 / 781.35 |

The guest with overhead 15 finished 2.14 and 6.03 MiB below Apple's host lifetime peak in these two rounds. It took 139.32 and 135.58 ms longer per warm launch and retired more than twice as many instructions. Reducing major-heap headroom moves collection work into the measured startup path. The 4 MiB nursery and overhead settings are the two constants shown in the [browser heap-sizing patch](../native-heap/paired-sizing.patch), with the final overhead replaced by the value named in each comparison.

The fresh-VM test passed all 72 DOM and first-frame checks. Each cell reports the median startup and peak footprint from separate sets of six trials. [Fresh trials at overhead 15](heap-15-fresh.csv)

| Configuration | Headless startup (ms / MiB) | First frame (ms / MiB) |
| --- | ---: | ---: |
| control | 358.25 / 550.43 | 348.06 / 598.59 |
| hashed | 404.10 / 532.79 | 389.21 / 548.85 |
| apple | 333.10 / 961.71 | 326.70 / 988.56 |

## File-object lifetime checks

A diagnostic guest appended this [key-lifetime check](key-lifetime-probe.ml) to the assembled kernel. It created real file objects with the checked factory. The same object remained findable after all five mutable fields changed, a minor collection and compaction. A second object had a different hash and compared unequal. After the last strong reference to it went out of scope, two major collections cleared its weak witness, and cleaning the ephemeron table left just the first object. All four guest runtime boots printed the success marker and exited successfully. The timing images excluded this check.
