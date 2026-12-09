# Chromium startup and guest page lookups

Two diagnostic Kykeon VMs counted page resolution while running 64 separate Chromium calculator processes with fresh profiles. The guest consulted file-backed views first. When a file-backed view supplied a frame, it skipped private page resolution. For the remaining queries, the private resolver checked the current page table before taking the ordinary miss path. Over launches 2–64 the two VMs averaged 84,558 / 84,409 resident-page hits, 20,143 / 20,140 private misses and 1,641 / 1,641 file-backed hits per launch. A private miss need not allocate a new frame. [Counter deltas](page-counts.csv)

Timing comparisons used separate guests without counters, a 4 MiB nursery, major-heap overhead 30, the stable file-object hash and the revised VFS buffer sizes. Each VM completed 64 fresh-profile calculator launches. Warm time and host instructions are means of launches 2–64. Peak is host VM process lifetime footprint at exit 64. The second round reversed configuration order. [VFS baseline](../native-heap/README.md)

## Specializing the resident-page case

This generated-code prototype checks the private page table after the file-backed lookup defers. It returns a resident frame directly and runs the original miss continuation on a miss. [Generated guest change](page-hit-shortcut.patch) All four runtime checks and 384 repeated launches passed. [Per-launch results](page-hit-shortcut.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 331.54 / 330.96 | 3.69 / 3.68 | 785.89 / 770.11 |
| candidate | 328.38 / 329.64 | 3.64 / 3.64 | 763.85 / 771.80 |
| Apple | 206.91 / 207.01 | 1.77 / 1.77 | 781.69 / 781.67 |

## Checking which file views can be skipped

A diagnostic tracked every published file-view range in a global 32 KiB byte array. Each byte represents a 64 KiB address range. Ranges separated by 2 GiB share a byte, and marks persist after unmapping. A saturated index falls back to the full lookup. Two guests ran the complete lookup for all 13,654,646 queries and compared it to the index. The index classified 8,957,748 (65.6%) as definite misses. All 209,708 actual file-backed hits were in marked ranges. This check covers the live browser provider on these workloads. [Per-launch audit](file-index-audit.csv)

## Direct execution of common memory actions

This generated-code prototype runs ten synchronous memory actions and the terminal return in a tail-recursive loop. The remaining actions retain their existing effect handlers. [Tested runner](memory-direct-step.ml) All four runtime checks and 384 repeated launches passed. [Per-launch results](memory-direct-step.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 340.34 / 337.89 | 3.70 / 3.69 | 756.72 / 765.44 |
| candidate | 333.74 / 331.13 | 3.65 / 3.64 | 771.25 / 772.97 |
| Apple | 208.24 / 208.69 | 1.77 / 1.77 | 781.58 / 781.66 |

## Skipping impossible file-view lookups

The timed guest uses the audited byte index to return an immediate miss for unmarked address ranges. Marked ranges use the original file-view lookup. [Generated guest change](file-view-filter.patch) All four runtime checks and 384 repeated launches passed. [Per-launch results](file-view-filter.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 339.92 / 334.77 | 3.70 / 3.68 | 763.83 / 764.99 |
| candidate | 333.94 / 332.69 | 3.63 / 3.64 | 772.10 / 770.14 |
| Apple | 209.08 / 208.75 | 1.77 / 1.77 | 781.81 / 781.61 |

## Fresh startup with direct memory actions

All 72 fresh-VM calculator and visible-frame checks passed. Each median uses six launches per configuration. Timing and lifetime footprint used separate trials. [Fresh measurements](direct-step-fresh.csv)

| Configuration | Headless (ms / MiB) | Visible frame (ms / MiB) |
| --- | ---: | ---: |
| baseline | 384.50 / 533.81 | 389.51 / 576.06 |
| candidate | 383.15 / 533.26 | 357.16 / 563.45 |
| Apple | 324.22 / 961.53 | 327.02 / 989.88 |

## Time spent resolving pages

Two additional guests selected approximately one in 64 requests with a deterministic 32-bit generator. For selected calls they read the guest virtual counter before and after the ordinary file-view lookup. If the lookup deferred, a third reading followed the private resolver. Its lookup callback also recorded whether the current page table supplied the frame. This preserves the normal resolution path while adding the sampling and classification cost. Each wait recorded the counter frequency and the minimum observed cost of 32 adjacent counter-read pairs.

Each estimated duration subtracts that read-pair cost and scales the sampled ticks by the ratio of total calls to samples in that launch. Over launches 2–64 the estimated file-view time was 14.12 / 11.74 ms, private resident-page time 10.01 / 10.85 ms, and private miss time 11.90 / 12.23 ms. The combined estimate was 36.03 / 34.82 ms. The figures include guest scheduling interruptions during sampled intervals and carry sampling uncertainty. [Per-launch raw counts, ticks and estimates](resolution-timing.csv)

## Returning a terminal lookup in the checked interpreter

Soma verified and extracted this change to the browser-patched Kykeon memory interpreter. For an initial lookup, it invokes the existing callback once and returns immediately if the continuation is terminal. Every other continuation enters the original loop. The generated control module was byte-identical to the baseline guest source. [Soma source change](checked-memory-hit.patch) All four runtime checks and 384 repeated launches passed. [Per-launch results](checked-memory-hit.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 343.88 / 337.06 | 3.70 / 3.69 | 772.08 / 772.75 |
| candidate | 341.75 / 338.08 | 3.68 / 3.68 | 784.25 / 760.80 |
| Apple | 211.44 / 209.98 | 1.77 / 1.78 | 781.38 / 782.02 |

## Inlining value checks in three Kykeon modules

The candidate inlines the existing exception-value predicate and check in the scheduler, memory interpreter and guest memory modules. Exceptional values still take the same out-of-line raise path. All direct branches to the three check functions disappeared from the linked guest. [Static branch counts](static-branches.csv) All four runtime checks and 384 repeated launches passed. [Per-launch results](inline-kernel-check.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 343.94 / 338.37 | 3.70 / 3.69 | 770.25 / 761.61 |
| candidate | 342.06 / 337.05 | 3.68 / 3.67 | 776.72 / 771.16 |
| Apple | 210.82 / 210.92 | 1.77 / 1.78 | 781.58 / 781.85 |

## Inlining the Soma callback helper

The browser guest was rebuilt with two inline annotations in the shared Soma runtime. This removed all 1,279 direct branches to the synchronous callback helper and increased the text section by 108 KiB. An arm64 host check covered callback order, exception propagation and whether captured provider data could be collected during the continuation. Both variants passed and released the captured data. [Soma source-template change](soma-invoke-source.patch) All four runtime checks and 384 repeated launches passed. [Per-launch results](inline-soma-invoke.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 338.15 / 336.12 | 3.70 / 3.68 | 784.96 / 776.81 |
| candidate | 336.75 / 335.30 | 3.67 / 3.69 | 776.25 / 778.55 |
| Apple | 210.79 / 209.41 | 1.78 / 1.77 | 781.50 / 782.74 |

## Combined memory loop and file-view index

This holdout uses both the direct memory-action runner and the conservative file-view index. The matched Kykeon baseline has the same VFS growth and heap settings. All four runtime checks and 384 repeated launches passed. [Per-launch results](memory-step-file-index.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 336.98 / 334.48 | 3.69 / 3.68 | 776.75 / 773.80 |
| candidate | 328.25 / 328.07 | 3.58 / 3.59 | 773.83 / 769.08 |
| Apple | 208.85 / 208.51 | 1.77 / 1.77 | 781.08 / 781.70 |

The combined candidate saved 8.73 / 6.41 ms and 2.92 / 4.72 MiB against the matched Kykeon baseline. Apple retained a 119.40 / 119.56 ms advantage in warm startup. All 72 additional fresh-VM checks passed. Each fresh-start cell reports the median of six timing trials and six separate footprint trials. [Fresh holdout](combined-fresh.csv)

| Configuration | Headless (ms / MiB) | First frame (ms / MiB) |
| --- | ---: | ---: |
| baseline | 387.85 / 534.30 | 363.28 / 557.60 |
| candidate | 374.25 / 533.93 | 506.89 / 579.03 |
| Apple | 322.61 / 961.30 | 325.01 / 989.69 |

The initial combined fresh comparison showed a visible-frame slowdown. A separate timing-only comparison ran all four Kykeon configurations in balanced order, 12 fresh VMs each, with the same guest disk and frame check. All 48 passed. [Four-way frame comparison](frame-holdout.csv)

| Configuration | Median frame (ms) | Range (ms) | Trials above 450 ms |
| --- | ---: | ---: | ---: |
| control | 373.09 | 333.47–615.01 | 3 / 12 |
| step | 359.43 | 331.04–539.76 | 3 / 12 |
| filter | 355.19 | 333.59–549.62 | 1 / 12 |
| combined | 353.84 | 338.56–466.08 | 1 / 12 |

## Observed locality of resident page lookups

Two VMs completed 64 checked calculator launches each. A 64-slot observer compared owner identity, virtual page and returned frame after the ordinary lookup. It held weak owner references and always returned the real lookup result. One in approximately 32 calls was timed with the guest counter. The estimated time extrapolates those samples after subtracting the minimum adjacent-counter cost. It covers the resident lookup alone. The warm rows summarize differences between completed init waits for launches 2–64. Changed answers include positive and negative transitions on matching keys. [Per-launch counters](resident-locality.csv)

| VM | Lookups per launch | Resident | Stable positive matches / lookups | Changed answers per launch | Estimated lookup time (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | 126,716 | 68.20% | 56.77% | 777.4 | 6.03 |
| 1 | 126,625 | 68.23% | 56.82% | 773.7 | 5.96 |

### Keep the original map key during span replacement

Two VMs per arm each ran 64 calculator launches. The CSV reports means for launches 2–64 and the host lifetime peak at launch 64. Each candidate was tested independently against the settled syscall control. [Results](span-replace-start.csv) · [Source change](span-replace-start.patch)

### Read protection arguments once per mapping operation

Two VMs per arm each ran 64 calculator launches. The CSV reports means for launches 2–64 and the host lifetime peak at launch 64. Each candidate was tested independently against the settled syscall control. [Results](protect-args.csv) · [Source change](protect-args.patch)

The span replacement also passed 2,700 native comparisons against the original map transformation, covering empty, overlapping, duplicate-start and disjoint inputs. In 72 fresh VM launches the headless median was 356.45 ms against 357.70 ms for the control. The first visible frame took 362.14 ms against 324.85 ms. Those timing medians use the six trials without memory sampling in each arm. The visible-frame result and mixed sustained memory results leave this as an experimental patch. [Fresh results](span-replace-start-fresh.csv)
