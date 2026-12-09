# Browser startup with current Kykeon-generated modules

The benchmark’s private browser guest contained older OCaml output for several frequently used Kykeon services. For example, building file I/O effects allocated intermediate callbacks to load the native operations. The current Kykeon checkout emits direct local bindings for this sequence.

The guest used 60 current generated implementations from the sibling Kykeon checkout. For each selected module the two copies had identical verification records, generated interfaces, binding modules and native manifests. Both implementations matched their respective extractor outputs, and the current checked Soma source matched the recorded source hash. Modules already modified by the browser experiment were excluded. The selected files contain 1,352 explicit calls to `Soma_effect.bind` in the older outputs and three in the current outputs. These are static call sites. [Module manifest and digests](modules.csv)

## Repeated headless launches

The matched control uses the [direct-trap guest](../browser-runtime-loop/README.md). Each value averages launches 2–64 or records the host process lifetime peak at launch 64. All four runtime checks and 384 repeated launches passed. [Per-launch results](kykeon-provider-refresh.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 328.56 / 325.96 | 3.37 / 3.36 | 792.19 / 777.75 |
| candidate | 323.80 / 316.18 | 3.32 / 3.32 | 777.88 / 767.30 |
| Apple | 217.58 / 217.70 | 1.78 / 1.77 | 781.78 / 782.03 |

## Fresh VM startup

All 72 checks passed. The timer covers the headless calculator or first verified frame in a fresh VM. Apple preloads browser files before starting this timer. Timing and footprint medians below use six separate trials each. [Fresh measurements](fresh.csv)

| Task | Configuration | Median time (ms) | Median peak (MiB) |
| --- | --- | ---: | ---: |
| headless | baseline | 390.2 | 533.69 |
| headless | refreshed | 387.4 | 531.81 |
| headless | Apple | 355.9 | 961.26 |
| headful | baseline | 362.95 | 564.05 |
| headful | refreshed | 368.68 | 568.09 |
| headful | Apple | 361.38 | 989.79 |

## Sharing the namespace dispatch closure

The browser source now constructs its dispatch function once and supplies the current thread and syscall on each call. The applied source matched the benchmark input byte-for-byte and passed a separate Soma verification run. The route, argument reads, namespace lookups and fallback are unchanged. The control contains the refreshed providers. Soma verified and extracted the [source patch](entry-shared-dispatch.patch). All four runtime checks and 384 repeated launches passed. [Per-launch results](entry-shared-dispatch.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 310.40 / 308.27 | 3.31 / 3.31 | 785.27 / 770.77 |
| candidate | 309.35 / 306.95 | 3.31 / 3.30 | 758.89 / 758.77 |
| Apple | 210.43 / 209.79 | 1.78 / 1.77 | 782.11 / 781.85 |

## Provider refresh and event sampling together

Each configuration ran 64 launches per VM in two rounds in reversed order. All 512 launches and four runtime checks passed. The time and instruction columns average launches 2–64. Peak is the host VM process lifetime footprint at launch 64. [Per-launch measurements](provider-flat-sample.csv)

| Configuration | Warm time (ms) | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| direct trap | 322.32 / 315.66 | 3.36 / 3.37 | 773.27 / 764.10 |
| refreshed providers | 314.99 / 308.53 | 3.32 / 3.31 | 770.33 / 769.14 |
| refreshed providers with flat sampler | 308.57 / 306.78 | 3.26 / 3.28 | 772.53 / 770.36 |
| Apple | 211.50 / 209.44 | 1.78 / 1.77 | 781.33 / 782.31 |

Mean host VM process CPU time per warm launch was 308.42 / 306.64 ms for the combined Kykeon candidate and 207.05 / 205.23 ms for Apple. The two Kykeon changes also reduced mean host instruction counts relative to the matched direct-trap control in both rounds.

## Fresh startup with shared dispatch

All 72 launches passed. Each cell is the median of six timing-only or six independently memory-sampled trials. Apple preloaded the browser files. [Fresh measurements](entry-fresh.csv)

| Task | Configuration | Guest time (ms) | VM peak (MiB) |
| --- | --- | ---: | ---: |
| headless | shared dispatch | 355.95 | 531.95 |
| headless | refreshed providers | 356.55 | 532.46 |
| headless | Apple | 332.36 | 961.55 |
| headful | shared dispatch | 331.08 | 549.24 |
| headful | refreshed providers | 339.55 | 554.48 |
| headful | Apple | 334.87 | 990.34 |

## Cold startup measured from the host command

Each run started a new single-vCPU VM with 4 GiB and a fresh Chromium profile. All 72 DOM and pixel checks passed. The host clock runs from immediately before launching the VM command through its exit, including Apple container creation, any guest file preloading, and teardown. The guest clock covers Chromium through successful DOM exit, or Xvfb and Chromium through pixel verification. Each timing is the median of six unobserved runs in balanced order. VM peak physical footprint comes from six separate sampled runs. All platforms could use warm host filesystem caches. Kykeon used the refreshed providers and shared namespace dispatcher. [Per-launch measurements](host-startup.csv)

| Task | Configuration | Host command (ms) | Guest browser (ms) | VM peak (MiB) |
| --- | --- | ---: | ---: | ---: |
| headless | Kykeon | 448.42 | 360.75 | 531.49 |
| headless | Apple | 1498.10 | 724.85 | 671.72 |
| headless | Apple with preloaded files | 1559.54 | 325.13 | 961.53 |
| headful | Kykeon | 473.84 | 350.78 | 549.85 |
| headful | Apple | 1503.44 | 694.67 | 684.22 |
| headful | Apple with preloaded files | 1594.32 | 326.14 | 990.16 |

## Regenerating the full sibling checkout

The ordinary browser builder encountered three rejected patch hunks against local changes to the native Kykeon backend. A private copy based on the tracked native files then exposed mixed generations of the assembled kernel and its published fragments. Running both Kykeon Soma product graphs regenerated a kernel containing each expected fragment exactly once. The resulting boot code also required the newer read-only root archive provider. The private link used the sibling checkout’s exact `lx_root_view` function and its local Solo5 ABI header. The four runtime checks passed. These results compare the complete rebuilt guest with the existing browser release. They include multiple build changes and do not isolate any single provider.

All 72 fresh launches passed, using the release root and frame archives. Each timing or peak value is the median of six trials, with timing and memory measured separately. Apple preloaded browser files. [Fresh measurements](regenerated-fresh.csv)

| Task | Configuration | Guest time (ms) | VM peak (MiB) |
| --- | --- | ---: | ---: |
| headless | existing release image | 374.00 | 567.56 |
| headless | regenerated guest | 370.95 | 588.50 |
| headless | Apple | 333.21 | 961.45 |
| headful | existing release image | 436.46 | 650.25 |
| headful | regenerated guest | 347.64 | 642.63 |
| headful | Apple | 326.34 | 990.62 |

Two further rounds ran the repeated-launch driver on both ordinary release-style guests. All four VMs completed the first calculator launch, then ran out of address space for the next position-independent executable image. The driver exited with status 126. Only the experimental guest with executable-image ownership and reuse supplied the sustained results above. [Persistence checks](regenerated-persistence.csv) and [image lifetime experiments](../../../unikernel-browser/benchmarks/elf-ownership/README.md)

## Refreshing assemblies in the persistent guest

The experimental guest replaced only complete assembly fragments that occurred exactly once after the browser overlays. Each fragment matched its own original or regenerated Kykeon kernel receipt, with matching checked source, verification policy, public interface, bindings and other native manifests. Modules whose browser-specific changes overlapped a fragment were skipped. The rebuilt source fragments came from the two complete Kykeon Soma product graphs. [Assembly manifest](kernel-parts.csv) The matched baseline includes the refreshed providers and direct event sampler. All four runtime checks and 384 browser launches passed. Time and instruction counts average launches 2–64. Peak records the host VM process lifetime footprint at launch 64. [Measurements](refresh-kernel-parts.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| flat sampler control | 308.33 / 305.81 | 3.28 / 3.29 | 763.83 / 775.64 |
| candidate | 307.64 / 305.75 | 3.28 / 3.29 | 772.14 / 762.85 |
| Apple | 210.14 / 210.55 | 1.78 / 1.78 | 781.47 / 782.05 |

The ten assemblies contained 487 explicit bind call sites in the old kernel and zero in the refreshed outputs. The mean warm times differed by 0.69 and 0.06 ms. Peak footprint moved in opposite directions.

All eight additional Chromium compatibility runs passed. The two platforms produced identical font inventories, page, iframe and worker font results, viewport pixel hashes and dimensions for both headful and headless mode at default and explicit window sizes. [Rendering comparisons](kernel-parts-rendering.json)

All 72 fresh VM checks passed. Guest time and VM peak are medians of six separate trials each. Apple preloaded the browser files before the guest timer. [Fresh measurements](refresh-kernel-parts-fresh.csv)

| Workload | Configuration | Guest time (ms) | Peak (MiB) |
| --- | --- | ---: | ---: |
| headless | flat sampler control | 370.85 | 531.60 |
| headless | candidate | 362.50 | 532.06 |
| headless | Apple | 340.31 | 961.38 |
| headful | flat sampler control | 331.58 | 542.60 |
| headful | candidate | 349.42 | 551.33 |
| headful | Apple | 337.66 | 990.13 |
