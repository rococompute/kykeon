# Browser runtime actions

The browser applies its scheduling policy to Kykeon’s guest execution loop. A guest trap passes through a series of OCaml action values. Each synchronous action calls a provider and returns the next action through an effect thunk. The first experiment executes twelve frequent actions directly in the same loop. Scope, deadline checks, asynchronous waits and unhandled actions retain their original providers. [Direct action patch](direct-actions.patch)

The second experiment also interprets a single guest step directly. It retains the pending-signal check, reads the syndrome after guest entry, and uses the existing syscall exception handler, promise-state dispatch, page population and signal policy. Both patches target the extracted browser runtime module after the browser scheduler overlay. Each patch applies independently to that module. Earlier checked Soma experiments also combined guest entry and syscall handling. The incremental comparison here measures those operations on top of the direct action loop. [Trap patch](direct-trap.patch) and [earlier checked scheduler comparisons](../../../unikernel-browser/benchmarks/elf-ownership/README.md#executing-adjacent-guest-trap-actions-together).

## Direct synchronous actions

The control in this comparison is the checked [event readiness guest](../browser-event-scans/README.md). Each VM ran 64 fresh-profile calculator processes. Results average launches 2–64. The footprint is the lifetime peak of the host VM process at launch 64. All four runtime checks and 384 repeated launches passed. [Per-launch results](runtime-sync-browser.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 319.76 / 324.15 | 3.54 / 3.55 | 777.11 / 754.28 |
| candidate | 312.03 / 312.14 | 3.40 / 3.39 | 769.96 / 761.24 |
| Apple | 208.74 / 208.02 | 1.77 / 1.77 | 781.11 / 781.19 |

Host CPU time is the sum of user and system time for the attributed VM process. The per-launch samples exclude waits between trials.

| Configuration | Host CPU time (ms), rounds 0 / 1 |
| --- | ---: |
| baseline | 319.73 / 324.15 |
| candidate | 311.99 / 312.06 |
| Apple | 203.93 / 203.20 |

## Fresh VM startup with direct actions

Each median covers six trials per configuration. The first set measured latency alone, and the second included memory sampling. Each set used all six configuration orders. The Apple fresh VM trials preloaded browser files before the guest timer started. All 72 fresh VM trials passed. [Measurements](fresh.csv)

| Task | Configuration | Median without sampling (ms) | Median with sampling (ms) | Median peak (MiB) |
| --- | --- | ---: | ---: | ---: |
| headless | baseline | 380.4 | 375.6 | 533.9 |
| headless | candidate | 370.2 | 373.0 | 533.6 |
| headless | Apple | 328.2 | 330.4 | 961.4 |
| headful | baseline | 497.7 | 386.5 | 566.3 |
| headful | candidate | 352.4 | 357.5 | 557.8 |
| headful | Apple | 336.2 | 344.0 | 990.5 |

## Direct guest trap handling

The control is the direct action loop. Both Kykeon guests retain the same 250 µs deadline and 640-trap budget. [Tested guest digests](images.csv) All four runtime checks and 384 repeated launches passed. [Per-launch results](runtime-trap-browser.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 316.27 / 315.04 | 3.41 / 3.39 | 772.63 / 778.44 |
| candidate | 314.42 / 313.34 | 3.37 / 3.37 | 765.30 / 771.96 |
| Apple | 209.58 / 208.70 | 1.77 / 1.76 | 782.00 / 781.33 |

## Time in the OCaml collector

A diagnostic build of the direct-trap guest installed single-domain timing hooks for minor collections and major slices. The hooks read the ARM virtual counter and tracked simultaneous minor and major collection. Both VMs completed 64 independent calculator launches. The table averages differences between successive completed init waits for launches 2–64. The intervals include work between those waits. They can differ from the browser driver’s exec-to-exit interval. [Counter deltas](gc-time.csv) and [hook implementation](gc-timing.c)

| VM | Minor collections per launch | Minor time (ms) | Major slices per launch | Major time (ms) | Overlap (ms) |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | 236.1 | 6.20 | 238.6 | 16.76 | 0.00 |
| 1 | 235.5 | 6.19 | 238.0 | 16.76 | 0.00 |

## Allocation sites in the direct-trap guest

Two more VMs sampled one word in 65,536 with OCaml Memprof between completed init waits 1 and 9. The callbacks recorded 15,000 and 15,101 word samples, corresponding to an estimated 938 and 944 MiB allocated per launch. These are cumulative allocation estimates. The collectors reclaim most of those words. Across the eight launches in each VM, the largest minor allocation site grouped by function was the event watch sampler (581 / 618 samples). The packet driver closure accounted for 405 / 439 samples. The packet symbol is shared by the cleanup and serving functions emitted together. Source locations distinguish them. [Allocation locations](allocation-sites.csv) and [profiler](allocation-profile.ml)

## Preparing packet arguments on demand

The browser packet adapter partially applied its transfer function before dispatch decided whether the syscall used that function. The source change supplies its arguments when the handler actually transfers a packet. Soma verified and extracted the [single expression change](defer-packet-transfer.patch). The control is the direct-trap guest. All four runtime checks and 384 repeated launches passed. [Per-launch results](packet-deferred-transfer.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 313.62 / 333.10 | 3.37 / 3.36 | 782.21 / 778.39 |
| candidate | 314.06 / 331.63 | 3.37 / 3.37 | 785.78 / 764.58 |
| Apple | 208.74 / 209.39 | 1.77 / 1.77 | 781.61 / 782.19 |

## Returning from a completed syscall

The direct loop reads the promise state once, performs the trace read and optional log, checks for a changed program counter, and writes the ordinary result to register zero when appropriate. Pending and failed promises retain the original state dispatcher. Turns where the clock must be sampled still take the original scheduler path. Other turns keep the liveness check, trap budget, pause and scope callback. [Incremental change to the direct trap runner](settled-return.patch) The matched baseline includes the refreshed providers and direct event sampler. All four runtime checks and 384 browser launches passed. Time and instruction counts average launches 2–64. Peak records the host VM process lifetime footprint at launch 64. [Measurements](runtime-settled-return.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| flat sampler control | 306.86 / 305.59 | 3.28 / 3.29 | 773.49 / 781.42 |
| candidate | 305.82 / 302.78 | 3.27 / 3.26 | 773.14 / 759.92 |
| Apple | 209.87 / 208.28 | 1.77 / 1.77 | 782.10 / 781.72 |

Across six fresh VMs per guest, each checking 65,536 thread IDs in the initial namespace and another 65,536 in a child PID namespace, the median cost of one call fell from 460.5 to 443.2 ns in the initial scope and from 332.9 to 312.3 ns in the nested scope. [Per-scope timings](settled-return-gettid.csv)

All 72 fresh VM checks passed. Guest time and VM peak are medians of six separate trials each. Apple preloaded the browser files before the guest timer. [Fresh measurements](runtime-settled-return-fresh.csv)

| Workload | Configuration | Guest time (ms) | Peak (MiB) |
| --- | --- | ---: | ---: |
| headless | flat sampler control | 361.10 | 531.82 |
| headless | candidate | 361.50 | 532.02 |
| headless | Apple | 335.26 | 962.06 |
| headful | flat sampler control | 336.38 | 558.47 |
| headful | candidate | 343.00 | 555.31 |
| headful | Apple | 338.02 | 989.70 |

## Guest execution time by trap in the current experimental loop

Two instrumented VMs each ran 16 independent headless launches. The driver issued markers immediately around each checked launch. The native guest entry routine read the ARM virtual counter before and after each guest entry. It charged the time until the next entry to the preceding trap. An interval can contain scheduling, asynchronous work, or host delays. The estimated time for a syscall includes that intervening work. The marker span also includes the driver’s surrounding setup and output check, which explains the small difference from exec-to-exit time. All 32 browser results and exits passed. [Per-launch counter deltas](settled-trap-time.csv)

| VM | Exec-to-exit (ms) | Inside guest user entries (ms) | Between entries (ms) |
| --- | ---: | ---: | ---: |
| 0 | 307.62 | 133.36 | 174.55 |
| 1 | 304.10 | 132.22 | 172.16 |

The five largest mean intervals across launches 2–16 were as follows. Counts include Chromium descendants.

| Preceding trap | Visits per launch, VM 0 / 1 | Time (ms), VM 0 / 1 |
| --- | ---: | ---: |
| epoll_pwait | 4,530 / 4,478 | 25.92 / 24.71 |
| clone | 114 / 114 | 20.47 / 19.87 |
| mmap | 1,317 / 1,314 | 17.66 / 17.76 |
| lower-EL data abort | 17,172 / 17,160 | 16.85 / 16.37 |
| futex | 2,257 / 2,253 | 8.88 / 9.05 |

## Memory-management and event-wait counts on Apple and Kykeon

Two fresh Apple VMs ran two separate Chromium processes each, using the same one-vCPU, 4 GiB configuration, fresh profiles, offline fixture, and shader-cache-disabled DOM driver as the current Kykeon trap measurements. All four Apple launches passed. The Apple tracer followed descendants with a syscall-number filter. The table counts syscall entries between the driver's resume and completion markers for launch two, including calls that returned an error. The Kykeon counts come from the guest-entry counter in the two completed-syscall diagnostic VMs. The observers differ and can affect scheduling. [Per-VM counts and Kykeon intervals](current-syscall-comparison.csv)

| Syscall | Apple launch 2, VM 0 / 1 | Kykeon launch 2, VM 0 / 1 |
| --- | ---: | ---: |
| mmap | 1,573 / 1,569 | 1,313 / 1,320 |
| munmap | 816 / 815 | 271 / 276 |
| mprotect | 2,872 / 2,860 | 2,861 / 2,866 |
| epoll_pwait | 3,805 / 3,872 | 4,568 / 4,554 |

Apple requested read/write data protection in 2,106 and 2,094 calls. Only three calls per launch included execute permission. [Apple protection flags](apple-protection-flags.csv)

Two more Kykeon VMs enabled the syscall-return logger. All four launches passed. The second-launch traces counted empty, ready and failed calls separately. Tracing affects scheduling and these counts should be compared within the traced runs. [Event returns](current-event-wait-returns.csv)

| VM and platform | Empty waits | Ready waits | Failed waits | Events delivered |
| --- | ---: | ---: | ---: | ---: |
| 0 apple | 2,342 | 1,445 | 0 | 1,551 |
| 0 kykeon | 2,436 | 2,058 | 14 | 2,322 |
| 1 apple | 2,401 | 1,453 | 0 | 1,543 |
| 1 kykeon | 2,387 | 2,066 | 14 | 2,335 |

Two additional diagnostic VMs timed the native instruction-cache synchronization routine, leaving its barriers and invalidation intact. The counter groups each invocation by the most recent guest trap and records requested protection flags. Concurrent guest threads can schedule work between entries. The timer covers the routine itself and includes the counter reads. Later cache refills are outside that timer. All 32 calculator launches passed. [Per-launch counters](protection-sync-time.csv)

| VM | Protection calls per warm launch | Synchronizations following protection calls | Time in those synchronizations (ms) | Time across all synchronization calls (ms) |
| --- | ---: | ---: | ---: | ---: |
| 0 | 2,884 | 1,964 | 0.210 | 0.290 |
| 1 | 2,905 | 1,978 | 0.214 | 0.291 |

Two additional Kykeon VMs counted event masks after each successful write to Chromium’s epoll result buffer. The second launch produced 2,244 and 2,218 plain readable events. In the Apple strace runs, the corresponding counts were 1,529 and 1,521. Across the two platforms the remaining events also included a hangup or error. This puts most of the difference in ordinary read readiness. The counters do not identify which descriptor produced it or how much time those additional deliveries cost. The measurement methods can affect scheduling differently. [Per-mask counts](event-readiness-masks.csv)

In another pair of runs, the Kykeon diagnostic recorded the concrete descriptor type after each event-buffer write. Apple strace annotated descriptor arguments to epoll_ctl. Each returned data value in the second launch matched an active registration by thread, epoll descriptor and user data. Kykeon delivered 1,978 and 1,937 plain readable socket-pair events, compared with 1,110 and 1,095 readable Unix-socket events on Apple. Kykeon delivered 266 and 283 plain readable event-counter notifications, compared with 607 and 610 on Apple. The extra socket notifications account for the direction of the overall difference. Timing and scheduling are sensitive to tracing. These counts do not distinguish repeated notification of the same queued bytes from different scheduling of distinct messages. [Descriptor results](event-descriptor-kinds.csv)

Two diagnostic VMs tracked the previous generation and buffer length for each physical receive pipe, resetting history after each launch. Across launches 2–16, the VMs delivered 29,241 and 29,382 plain readable socket-pair notifications. On each pipe, every delivery after the first observed a different generation. The packet handler advances this counter on consumption as well as on send, so a change does not establish that new payload arrived. The measurement gives no evidence of repeated notifications at the same generation. [Queue observations](socket-queue-at-delivery.csv)

In separate two-launch Apple traces filtered to read/write operations, Chromium received 539 kB through recvmsg on launch two in both runs. The full Kykeon syscall traces recorded 631 and 650 kB. Successful nonempty receives averaged 304 and 311 bytes on Kykeon and 403 and 414 bytes on Apple. Both platforms had a median of 112 bytes. The payload totals differ, so the number of calls reflects both the amount of data exchanged and how it was divided between reads. [Receive sizes](receive-byte-counts.csv)

Two additional diagnostic VMs counted successful packet-handler recvmsg calls by socket type, queue depth, spare user-vector capacity and attached descriptors. Across warm launches, about 1,290 and 1,282 stream calls per startup had another queued packet, room left in the vector, and no descriptors on the first packet. Subsequent packets can still carry ancillary data. [Queue and vector counts](packet-receive-depth.csv)

## Reading queued Unix-stream writes

The original packet adapter returned at most one internal packet per recvmsg. A native prototype reads up to 16 queued writes into one vector, stopping at the page boundary, a change of sender, or a packet with descriptors. It only handles ordinary stream reads on sockets with credential delivery disabled. The ordinary handler still serves peeks and record-oriented sockets. [Prototype](stream-batch-sender.ml) · [Focused Linux and guest comparison](stream-batch-probe.c)

The first prototype compared sender records by physical identity. The standalone sender made 64 receive calls on it, just as on the control, because identity records may be reconstructed. In Chromium this version still removed 417 and 467 receive calls in the two traced launches. [Initial implementation](stream-batch-read.ml) · [Trace](stream-batch-syscalls.csv) · [Warm results](stream-batch-read.csv) · [Fresh results](stream-batch-fresh.csv)

Comparing the stable global sender ID allowed the guest to consume the standalone sender’s 64 three-byte writes in 12 receives with a 17-byte destination, matching Apple Linux. Peeking, descriptor transfer and record boundaries passed on all three platforms. In Chromium’s second launch, recvmsg completions fell from 2,101 to 929 and from 2,114 to 923. For these two traced runs the mean successful payload rose from 304–311 bytes to 692–698 bytes. Both warm timing means improved, by 3.75 and 2.07 ms. Instructions fell by about 70 million per launch. The lifetime peak and fresh visible-frame results varied. [Syscalls](stream-batch-sender-syscalls.csv) · [Warm runs](stream-batch-sender.csv) · [Fresh launches](stream-batch-sender-fresh-summary.csv)

Two VMs separately profiled the settled-syscall control across launches 2–9 using the earlier allocation sampler. The estimated cumulative OCaml allocation per launch was 847 and 859 MiB. The namespace entry dispatcher was the largest individual leaf symbol in both profiles. The VM lifetime peak and this allocation total measure different quantities. [Allocation samples](settled-allocation-sites.csv)

Soma also checked the batching implementation and extracted it into a separate assembly linked before the ordinary receive function. Its adapter compared the global sender ID. The same focused socket test, four runtime and executable checks, 384 sustained launches and 72 fresh launches passed. Mean warm time fell by 4.64 and 2.69 ms and peak footprint fell by 2.48 and 13.19 MiB. The six timing-only fresh visible-frame measurements had a higher median on the candidate, while the headless median was lower. [Warm results](checked-stream-batch.csv) · [Fresh summaries](checked-stream-batch-fresh-summary.csv) · [Syscall traces](checked-stream-batch-syscalls.csv)

### Integrated browser packet module

The final comparison regenerated the complete original and modified packet modules through Soma’s normal public assembly, interface and native bindings. The control assembly matched the prepared browser control byte for byte. The implementation was applied to the browser source. A fresh extraction from the applied source matched all three candidate products byte for byte. Four guest runtime checks passed with a new regression for combining two writes and returning the unread suffix. The standalone comparison also exercised credential reporting, two descriptor transfers, a page crossing, peeking, an empty nonblocking receive and sequenced-packet boundaries. The controlled 192-byte transfer took 64 receives on the reference and 12 on both the updated guest and Apple. [Integrated source change](packet-batch-source.patch) · [Socket probe](stream-batch-probe.c)

All 384 sustained and 72 fresh browser outcomes passed. Each sustained VM started 64 new Chromium processes with fresh profiles. Means cover launches 2–64 and memory is the measured host VM process’s lifetime peak at launch 64. The comparisons use the persistent experimental guest. [Sustained metrics](packet-batch-public.csv) · [Fresh metrics](packet-batch-public-fresh-summary.csv)

| Configuration | Warm browser time (ms), VM 0 / 1 | Host instructions (billions) | Host peak (MiB) |
| --- | ---: | ---: | ---: |
| Original | 298.58 / 302.42 | 3.261 / 3.280 | 783.85 / 784.47 |
| Integrated batching | 294.93 / 295.43 | 3.193 / 3.189 | 763.49 / 763.22 |
| Apple | 207.28 / 207.40 | 1.761 / 1.771 | 781.41 / 781.85 |

Fresh headless median guest time improved from 348.60 to 343.30 ms. The six timing-only visible-frame medians were 320.11 and 390.25 ms respectively. An additional 24 matched pairs measured only visible-frame time, with each build first in 12 pairs. The candidate was faster in 12 pairs and the median paired change was −0.31 ms. The individual differences ranged from −64.83 to +177.76 ms. These runs establish a headless gain and leave the visible-frame effect unresolved. [Visible-frame pairs](packet-batch-frame-pairs.csv)

### Guest execution after batching

Two instrumented VMs each completed 16 launches with the applied guest code. Kykeon averaged 133.35 and 128.20 ms inside user entries and 170.08 and 163.82 ms between them over launches 2–16. The largest intervals between entries still followed epoll waits (22–23 ms), clone (20–21 ms), mmap (17–18 ms) and lower-EL data aborts (16–17 ms). Those intervals include work done for other tasks and host delays. [ARM counter deltas](packet-batch-trap-time.csv)

Two single-vCPU Apple guests ran 32 launches each. The driver read Linux aggregate CPU ticks immediately before forking the browser and after it returned. Across launches 2–32, user time averaged 124.52 and 126.45 ms, system time averaged 63.87 and 64.84 ms, and idle time averaged 17.42 and 16.77 ms. Sampling granularity was 10 ms and the guest counters include other work in the VM. These measurements use different accounting from the ARM guest-entry timer. The similar user totals point to execution outside Chromium user mode as the larger remaining gap. [Apple CPU ticks converted to milliseconds](apple-guest-cpu.csv)

### Fork cost in warm browser launches

A libc interposer timed five fork calls per warm launch in each configuration. Summed parent-side time averaged 24.47 / 25.05 ms on Kykeon and 2.84 / 2.78 ms on Apple across launches 2–16 of two independent VMs. This interval includes libc work and time until the parent runs again. [Parent timings](packet-batch-fork-parent.csv)

A separate Kykeon guest classified all clone traps by their flags. Each warm launch made 13 separate-address-space calls taking 19.74 / 19.92 ms in total. About 98 thread creations took 0.28 / 0.29 ms in total. Three other shared-address-space calls took 0.05 ms. A second guest timed address-space copying. Each launch called the snapshot range routine about 1,650 times, taking 17.80 / 18.25 ms. It invoked the individual-page routine about 114,000 times within those ranges. The page timer adds two counter reads per call and its duration is included in the range total. [Clone and snapshot measurements](packet-batch-clone-stages.csv)

An experimental guest reused the existing file-page inheritance routine to process contiguous archive-backed entries during snapshots. Across 64 launches in each VM, it reduced peak host footprint by 8.31 / 5.64 MiB. Mean warm time changed by +3.24 / −1.40 ms. The mixed timing result did not justify integrating it as a startup-speed improvement. [Experimental patch](fork-file-runs.patch) · [Sustained results](fork-file-runs-batch.csv)

Two more guests counted page outcomes during separate-address-space clone. Warm launches averaged roughly 34,700 existing file-backed leaves, 27,400 read-only leaves whose frame matched the parent's backing and 51,300 pages sampled for their contents. About 26,200 samples required scanning the full 4 KiB for zero. Across both reused and newly inspected pages the guest selected roughly 38,800 zero frames and 39,900 nonzero frames per launch. These counters cover overlapping stages of the individual-page path. [Page counts](packet-batch-fork-pages.csv)

A second experimental guest checked the first 64 bytes of a page for inequality, then compared 256 bytes per iteration. Across two rounds it retired 25 million and 41 million fewer host instructions per warm launch. Mean startup changed by +3.97 and −2.37 ms. Both fork candidates passed the four runtime checks and all 384 sustained launches in their respective comparisons. Neither produced a repeatable speed improvement. [Experimental patch](fork-compare-blocks.patch) · [Sustained results](fork-compare-blocks.csv)

### Page-table switching and mapping costs after packet batching

Two instrumented VMs sampled every 31st page-table switch separately for each direction and cache state. On launches 2–16 they made 97,079 / 96,868 switches per launch. After subtracting adjacent counter-read overhead, estimated time in the switch routine was 1.94 / 1.89 ms per launch. Switching to a different cached user root accounted for 0.21 / 0.20 ms of that. The measurements exclude subsequent translation refills and invalidations performed by page-table editors. [Switch counts and calibrated times](packet-batch-switch-cost.csv)

A separate pair of VMs classified mmap calls by their arguments. On average, 328 non-fixed, private file mappings over 64 KiB accounted for 7.79 ms, 236 non-fixed anonymous reservations over 1 MiB with no access permissions accounted for 3.22 ms, and two fixed private file mappings over 1 MiB accounted for 1.57 ms. Times extend from the mmap trap to the next user entry and may include scheduling. Size bins have inclusive upper bounds. The fixed flag column tests MAP_FIXED. [Mapping counts and times](packet-batch-mmap-kinds.csv)

A third pair recorded synchronous VFS file-read callbacks following mmap traps. Both large fixed private mappings read SwiftShader. One requested 17,143,376 bytes from offset zero and the other requested 11,374,592 bytes from offset 4,579,328. All SwiftShader mmap callbacks together took 1.38 / 1.34 ms on average per warm launch. The equivalent libc callbacks took 0.26 / 0.24 ms. Callback timing ends when the read returns its promise. [File-level measurements](packet-batch-mmap-files.csv)

The archive-layout experiment placed distribution libraries and SwiftShader on 4 KiB boundaries in the same tar, adding 78 PAX padding headers and 112 KiB. Every member retained its name, contents (verified by SHA-256), owner, permissions, timestamps and link target. Both Kykeon arms used the same kernel. Across 384 verified launches, mean warm time changed by +2.03 / −3.87 ms and peak host footprint by −11.25 / +2.27 MiB. The existing archive layout remains in use. [Layout comparison](packet-batch-archive-layout.csv)

Two more VMs separated the faults resumed directly by the native file pager from those returned to the runtime. Writes outside the low-address arena with a level-three translation fault averaged 14,102 / 14,122 visits and 13.00 / 13.36 ms per warm launch. Low-address writes with a level-three permission fault took 1.36 / 1.27 ms. These times include all work until user-mode reentry. [Fault counts and intervals](packet-batch-abort-kinds.csv)

### High-address fault dispatch and reservation scans

The experimental direct-trap loop handled high-address data aborts by invoking the same high-state, resident-page and protected population callbacks in sequence. Existing signal handling ran if the page was already resident or population failed. This shortened warm time by 1.38 / 5.33 ms across two 64-launch rounds. Host instructions fell by 18 / 4 million per launch and peak footprint changed by −14.39 / +4.41 MiB. The six fresh timing-only headless medians were 346.00 ms for control, 343.15 ms for the experiment and 323.97 ms for Apple. The corresponding visible-frame medians were 321.46, 316.03 and 327.83 ms. This change targets the experimental runtime loop. [Patch](high-address-fault.patch) · [Warm measurements](packet-direct-high-fault.csv) · [Fresh measurements](packet-direct-high-fault-fresh-summary.csv)

A prototype replaced the higher-order reservation-list search in the memory and mapping modules with a direct recursive scan. Mean warm time fell by 0.62 / 3.14 ms and peak by 30.44 / 4.68 MiB. A second guest used the source-level scan in all three compiled consumers, including the policy callback. Soma checked equality to the original search for arbitrary addresses and range lists. This full version changed warm time by +0.14 / −0.08 ms and increased peak by 18.61 / 8.21 MiB. The policy source retains its original search. Each of the three experiments in this section passed four runtime checks, 384 sustained launches and 72 fresh launches. [Prototype warm](packet-reservation-scan.csv) · [Prototype fresh](packet-reservation-scan-fresh-summary.csv) · [Verified policy and proof](checked-reservation-scan.patch) · [Verified warm](checked-reservation-scan.csv) · [Verified fresh](checked-reservation-scan-fresh-summary.csv)

### Supplying path arguments during syscall dispatch

The browser entry point tested the existing path-syscall predicate. Calls without a path received the same two empty strings and absent descriptor path directly. Both builds used the checkout's shared dispatcher and the same compiler. All eight runtime checks across the two builds, 384 sustained launches and 72 fresh launches passed. The initial two warm rounds saved 9 / 25 million host instructions and 0.06 / 2.86 ms per launch. In an independent 256-launch comparison the candidate used fewer instructions in all four VM pairs, but changed mean warm time by −1.21, +0.13, +0.49 and +0.32 ms. [Source experiment](direct-empty-paths.patch) · [Warm comparison](packet-direct-paths.csv) · [Independent pairs](packet-direct-paths-holdout.csv)

The fresh visible-frame timing median rose from 311.88 to 385.90 ms. Another 24 matched frame pairs put each build first 12 times. The candidate was faster in eight pairs and the median paired change was +16.81 ms. Individual changes ranged from −207.20 to +216.73 ms. The browser retains the original dispatch path. [Fresh comparison](packet-direct-paths-fresh-summary.csv) · [Frame pairs](packet-direct-paths-frame-pairs.csv)

### Opening files and allocating descriptors

The second traced calculator launch in each of two VMs made 1,110 / 1,123 openat calls on Kykeon and 1,152 / 1,152 on Apple. Kykeon returned ENOENT 252 / 257 times and Apple returned it 168 times in each VM. Both platforms had exactly 66 missing Vulkan search paths. Kykeon's path logger omitted 149 path names per VM, including 33 misses. A separate guest attributed all complete openat intervals by matching the string read from the syscall's pathname argument. The 66 Vulkan misses accounted for 0.23 / 0.30 ms per warm launch. Library directories accounted for 1.64 / 1.64 ms and paths under /tmp, including Chromium profiles, for 3.46 / 3.43 ms. These intervals run through the next user entry and can include scheduling. [Open counts](packet-open-counts.csv) · [Timing by path](packet-open-time.csv)

Two instrumented guests measured the published VFS resolve and lookup functions, including exceptions. The callbacks following openat took 0.88 ms per warm launch in each VM. Library-directory callbacks accounted for 0.29 / 0.31 ms of that time. A prototype accumulated reversed path components while traversing the directory tree and built the complete string on success or when resolving a symlink. In the synthetic missing-file test eight nested directories deep it reduced open time in both rounds. Mean warm browser time changed by +2.91 / −0.72 ms and peak footprint by −6.13 / +8.13 MiB across 384 launches. The release retains its existing path walker. The synthetic CSV uses cases 0 and 1 for shallow success and failure, and 2 and 3 for deep success and failure. Successful opens include close. [Callback measurements](packet-path-resolution.csv) · [Path experiment](deferred-path-prefix.patch) · [Isolated opens](path-open-micro.csv) · [Browser comparison](deferred-path-prefix.csv)

Two further instrumented guests found 1,249 / 1,251 free-descriptor searches per warm launch. They tested 49,125 / 49,055 descriptor numbers. The portion following openat alone tested 34,526 / 34,603 numbers. Total time from the first probe through discovering a free number was 2.44 / 2.76 ms, including diagnostic overhead. Every timed scan completed before reentering user mode. [Probe counts and elapsed time](descriptor-scan-time.csv)

A checked Kykeon experiment ran the same membership checks in ascending order in one loop. In six isolated VMs a test filled 0, 8, 64 or 256 consecutive descriptor slots above a nonzero minimum. It also reopened a hole and verified close-on-exec. With 256 occupied slots, 1,024 duplicate-and-close pairs averaged 9.49 / 9.56 µs per pair on the control and 5.33 / 5.32 µs on the candidate. Apple took 0.34 / 0.28 µs. With every slot above the minimum initially free, the candidate was slower in both rounds. [Policy and proof](fd-scan-loop.patch) · [Isolated descriptor results](fd-scan-micro.csv)

Across 384 sustained browser launches, the scan saved 0.78 / 2.27 ms and 10 / 17 million host instructions per warm launch, while peak footprint rose by 6.83 / 5.68 MiB. Four further VM pairs completed 256 launches. The candidate used fewer host instructions in all four pairs and won two pairs on time. Fresh visible-frame timing was nearly equal and the separately measured median frame footprint rose from 545.20 to 573.02 MiB. These results support a dense-descriptor improvement and leave its end-to-end speed benefit unresolved. [Warm comparison](fd-scan-loop.csv) · [Independent VM pairs](fd-scan-loop-holdout.csv) · [Fresh comparison](fd-scan-loop-fresh-summary.csv)

A separate one-line Kykeon runtime experiment used a direct return in the synchronous syscall callback under the same promise exception handler. Across 384 launches the two warm rounds changed by +2.19 / −0.62 ms. Host instructions also moved in opposite directions. The original runtime remains in use. [Source change](syscall-direct-promise.patch) · [Warm comparison](syscall-direct-promise.csv)

### Time inside Chromium syscall handlers

Two independently booted VMs each ran 16 verified calculator launches. Across launches 2 through 16, the ARM virtual counter measured 123.49 / 122.64 ms per launch inside the handler for the current trap, 36.50 / 36.68 ms with no active handler, and 2.21 / 2.20 ms inside a handler enclosing a nested guest entry. The three buckets sum to the measured intervals between guest entries and exclude guest user-mode execution. Instrumentation overhead is included.

Averaging across the two VMs, separate-process clone accounted for 19.54 ms inside the current handler, mmap for 16.84 ms, openat for 8.07 ms, mprotect for 7.29 ms and execve for 6.51 ms. Epoll waits accounted for 10.72 ms inside the handler and 10.62 ms outside it before guest reentry. Futex contributed 4.17 ms inside and 4.72 ms outside. These intervals follow the VM across scheduling decisions, so they do not give the sleep duration of an individual thread. [Time and promise outcomes by trap](syscall-handler-share.csv)

A prototype in the experimental Kykeon runtime loop handled pending syscalls by calling the existing promise-wait dispatcher directly. It preserved trace logging and used the same resume callback. Four runtime checks and 384 calculator launches passed. The candidate changed warm time by +3.08 / −0.62 ms in the two rounds and retired more host instructions in both. Peak host footprint moved in opposite directions. The prototype remains experimental. [Runtime change](pending-await.patch) · [Warm comparison](pending-await.csv)

Two more VMs tagged completed trap-to-reentry intervals with the promise state observed during that trap. The state-specific intervals summed exactly to the independently accumulated counter ticks for each trap and launch. Across 30 warm launches, about 740 epoll waits per launch returned a pending promise. Their intervals accounted for 10.88 ms outside any handler, compared with 0.62 ms across about 2,858 immediately fulfilled waits. For futex the corresponding totals were 4.32 ms across 803 pending calls and 0.39 ms across 1,477 fulfilled calls. The pending intervals include work to resume a runnable guest thread, which can differ from the caller. [Per-outcome measurements](syscall-handler-outcomes.csv) · [Instrumentation](syscall-handler-outcomes.patch)

### Repeated file reads during mmap

In each of two VMs, the 15 warm calculator launches averaged 662 disk-backed mmap read callbacks per launch. The requested lengths summed to 190.35 MiB. Clipping each request at the end of its tar member left 173.93 MiB, covering 51.37 MiB of distinct file contents per launch. On average 495 calls repeated an earlier file, offset and requested length in the same launch. Those calls spent 2.55 / 2.50 ms inside the synchronous read callbacks, out of 5.34 / 5.01 ms for all disk-backed callbacks. This measures time through promise return. The byte totals describe requested file data and do not quantify physical I/O or account for later faults. [Per-launch results](mmap-read-overlap.csv) · [Analysis from raw MAPREAD records and the root archive](mmap-read-overlap.py)

A static probe mapped two archive files read-only and private, read the first byte and one byte per 4 KiB page, and unmapped the range. All 96 samples across six fresh VMs passed size and checksum comparisons against the browser image. The probe ran under the ordinary initial guest process. Each median below uses the last seven of eight mappings per file. For the 20.13 MiB resources.pak, control Kykeon spent 440.83 / 438.25 µs in mmap itself, while Apple spent 0.96 / 0.88 µs. Walking the pages cost Kykeon 20.21 / 19.88 µs and Apple 281.12 / 285.04 µs. The complete map, read and unmap took 471.00 / 464.21 µs on Kykeon and 423.58 / 421.79 µs on Apple. For the smaller libc file, complete-cycle medians were 47.21 / 47.29 µs and 47.08 / 41.92 µs respectively. The benefit of deferring mapping work depends on which pages Chromium actually touches. [Probe](private-file-mapping-probe.c) · [Raw phase timings](private-file-mapping-micro.csv)

A checked Soma prototype used the existing borrowed-scope primitive across each synchronous mapping operation, eliminating an intermediate pair allocation. It passed extraction, the four guest runtime checks and 384 sustained calculator launches. The two rounds saved 15 / 3 million host instructions per warm launch and 9.49 / 2.36 MiB of peak host footprint. Warm elapsed time changed by +1.71 / −1.20 ms. This does not establish a repeatable speed improvement, so the change remains experimental. [Soma patch](mapping-borrowed.patch) · [Browser comparison](mapping-borrowed.csv)

### File residency across Chromium processes

In two single-vCPU Apple Container VMs, the calculator driver periodically read Linux smaps for Chromium processes from exec through primary-process exit. It used executable identity and the Chromium process-type argument, and checked the calculator output and child exit on all 32 launches. For each launch, file group and role, the sample retained the largest observed resident set in an individual process and its corresponding virtual mapping size. The figures below are medians for launches 2–16, in KiB. Role peaks can occur at different times and must not be added. RSS includes pages installed by fault-around. Sampling can miss short-lived mappings and does not count exact page accesses. The instrumented run is unsuitable for comparing startup latency. [Probe](browser-smaps.c) · [Per-launch observations](apple-file-residency.csv)

| File and role | Mapped at peak | Resident in VM 0 / VM 1 |
| --- | ---: | ---: |
| resources.pak, browser | 20,616 | 256 / 256 |
| resources.pak, renderer | 20,616 | 124 / 124 |
| icudtl.dat, browser | 10,572 | 1,868 / 1,868 |
| SwiftShader, GPU process | 16,504 | 9,340 / 9,340 |
| Other shared libraries, browser | 38,404 | 13,120 / 13,120 |

The corresponding Kykeon mmap trace recorded one disk-backed read each for resources.pak and icudtl.dat on the first launch in each VM, totaling 6.23 / 6.13 ms inside the read callbacks. It recorded zero further disk-backed reads of either file across 30 warm launches. SwiftShader generated four calls per warm launch, taking 1.38 / 1.34 ms in total. Deferring the two large data reads would target the first launch. The main process's sparse Linux residency alone gives no estimate of warm Kykeon time savings. [Kykeon file-level callback times](packet-batch-mmap-files.csv)

### Nursery size and fork page scans

With the packet-batching guest and major-heap space overhead 30, halving the OCaml nursery from 4 MiB to 2 MiB increased warm elapsed time by 3.91 / 0.80 ms and host instructions by 47 / 40 million per launch. Peak host footprint changed by +23.84 / −22.11 MiB. Both rounds used the same browser and fresh-profile policy and reversed platform order. All four guest runtime checks and 384 calculator launches passed. The experiment retains 4 MiB for its control. [Browser comparison](packet-nursery-2m.csv)

A fork prototype checked each 4 KiB source page for zero in 256-byte groups. A guarded native test compared the original and candidate at both ends of a writable region, with every possible single bit set in turn and with the entire page zero. All 65,536 single-bit cases and both zero cases passed. A separate arm64 probe scanned a 16 MiB set of half-zero pages in permuted order, checking its count every time. Median Kykeon time fell from 65.53 to 63.78 ns/page in one VM and from 73.91 to 69.79 in another. The two browser rounds changed warm startup by +1.00 / −1.98 ms. Peak host footprint fell by 2.08 / 2.53 MiB. Four runtime checks and 384 browser launches passed. The browser comparison leaves the speed benefit unresolved. [Fork change](snapshot-zero-256.patch) · [Isolated probe](snapshot-zero-micro.c) · [Isolated timings](snapshot-zero-micro.csv) · [Browser comparison](snapshot-zero-256.csv)

Two independently booted Kykeon VMs then sampled every 31st invocation of eight native routines following separate-address-space clone traps, measuring an adjacent counter-read pair to estimate sampling overhead. Each VM completed 16 calculator launches. Across launches 2–16, full-page equality comparisons accounted for an estimated 7.95 / 8.17 ms per launch, versus 1.18 / 1.17 ms for full-page zero detection. The routine that finds or creates a shared snapshot frame took 4.24 / 4.25 ms inclusive of any page comparisons it made. These figures must not be added. Sampling and instrumentation can affect cache behavior. The larger cost points to investigating how often fork compares the same immutable contents and which call sites request the comparisons. [Per-routine counts, samples and ticks](fork-routine-time.csv) · [Diagnostic patch](fork-routine-time.patch)

### Where fork compares archive pages

Two instrumented guests recorded the first unequal 64-byte block or a full match at each of three comparison sites. Across warm launches 2–16, the archive-run path averaged 62,172 / 62,210 matches and 38,986 / 39,328 mismatches. The individual archive-page fallback averaged 44,035 / 44,426 mismatches and only 148 / 197 matches. No comparison received identical pointers. A separate pair of guests identified tar members by file offset. The main Chromium executable accounted for 41,645 / 41,643 failed archive comparisons and 650 matches per warm launch. GnuTLS, GIO, libunistring and libc each accounted for more than 3,300 matches. The same file page can appear in many comparisons. [Call sites and mismatch positions](fork-equality-sites.csv) · [Archive members](fork-equality-files.csv)

A prototype remembered a mismatching page within a single fork range and took the ordinary private snapshot path when it reached that page. An earlier prototype also tracked the physical page and archive offset. The new version bypassed the fallback archive lookup for that virtual address. Two instrumented VMs reduced individual-page mismatches to 5,172 / 5,249 per warm launch. Across 384 uninstrumented browser launches the warm time changed by −1.15 / +0.47 ms and peak host footprint by −11.14 / −2.45 MiB. All four guest runtime checks passed. [Change](fork-known-different.patch) · [Verified counts](fork-known-sites.csv) · [Browser comparison](fork-known-different.csv) · [Earlier experiment](../../../unikernel-browser/benchmarks/elf-ownership/fork-mismatch/README.md)

A second prototype cleared the archive-offset hint for a physical page once a full comparison proved its bytes differed. Later reads of a complete archive page can record a fresh hint. With no hint the existing private snapshot path handles the page. Two diagnostic VMs averaged 14,678 / 13,917 failed archive comparisons per warm launch, down from 80,803 / 80,403 in the controls. Successful comparisons averaged 62,222 / 62,099 against 62,256 / 62,196. A private-mapping probe verified every byte after changing, restoring and remapping file data across consecutive forks. All 12 combinations of three kernels, two payload alignments and two disk modes passed. [Source change](forget-mismatched-origin.patch) · [File-level counts](forget-origin-files.csv) · [Probe](archive-hint-fork.c) · [Checks](archive-hint-fork.csv)

On the experimental ownership kernel, discarding stale hints saved 1.73 / 2.32 ms and 21 / 37 million host instructions per warm launch in two 64-launch rounds. Across four independent 32-launch VM pairs it retired fewer instructions in all four, with elapsed changes of −1.72, −1.13, −0.80 and +1.05 ms. Peak footprint moved in both directions. In the initial fresh-start test the candidate's timing medians increased by 4.35 ms for headless output and 9.29 ms for visible frames. A larger timing-only comparison put each build first 12 times per workload. The candidate won 14 of 24 pairs for each workload, with median paired differences of −4.05 ms headless and −2.30 ms visible. [Warm results](forget-mismatched-origin.csv) · [Independent warm pairs](forget-mismatched-origin-holdout.csv) · [Fresh timing and footprint](forget-mismatched-origin-fresh-summary.csv) · [Independent fresh pairs](forget-mismatched-origin-fresh-pairs.csv)

The stale-hint change is now in the browser runtime source. A fresh standard build from the modified sibling Kykeon checkout stopped on three unmatched hunks in the existing EL0 patch, before compiling the changed routine. For the default-configuration comparison, an isolated copy of the existing prepared Kykeon tree incorporated the current packet modules and built both kernels with the same release flags. The applied native source matches the prepared candidate byte for byte. The candidate passed four guest runtime checks. The prepared control verified one persistent launch and lost its Chromium zygote on the second, so there is no default-configuration sustained comparison. Earlier default builds also failed their second launch. [Browser source](../../../unikernel-browser/runtime/shared_frames.c) · [Earlier persistent-launch results](../../../unikernel-browser/benchmarks/elf-ownership/placement-only-launches.csv)

Both prepared kernels completed the fresh tests. Across 24 matched pairs per workload, each kernel won 12 pairs for headless output and 12 for first frame. Median paired differences were −0.35 and −0.05 ms respectively. The separate footprint medians changed by +1.43 MiB headless and +0.24 MiB visible. The measured benefit is fewer failed comparisons and less warm CPU work on the ownership kernel. A fresh default-kernel startup improvement remains unverified. [Default-configuration fresh measurements](forget-origin-prepared-fresh.csv) · [Independent fresh pairs](forget-origin-prepared-pairs.csv)

In the two sustained runs of the experimental kernel with the stale-hint fix, host instructions per launch rose by 141 and 139 million between launches 2–17 and 49–64. Mean browser startup rose by 3.24 and 3.04 ms. Over the same windows Apple Containers changed by +4 and −8 million instructions, and startup fell by about 14 ms in each run. Kykeon already took 76 ms longer in the early window. Resource growth during a VM's lifetime explains only part of the observed startup gap. The footprint column records the host's lifetime peak at the end of each window. [Early and late launch windows](forget-origin-warm-drift.csv)

### Single-pass best-fit allocation with the stale-hint change

The experimental ownership kernel selects the shortest fitting contiguous run. Its checked single-pass variant selects the same address while avoiding a temporary list of runs. Both images included the stale archive-hint fix. Across two fresh VM pairs, the variant lowered peak host footprint at launch 64 by 12.20 and 15.71 MiB and retired about 6 and 3 million fewer host instructions per warm launch. Warm startup changed by −0.56 and +0.59 ms. All four guest runtime checks and 384 Chromium launches passed. The default kernel uses a different allocation policy. [Checked allocator change](../../../unikernel-browser/benchmarks/elf-ownership/stream-fit.patch) · [Two warm rounds](origin-stream-fit.csv)

Four additional VM pairs ran 32 launches per guest with the single-pass best-fit allocator. It used less peak footprint in three pairs, with changes of +0.25, −5.38, −9.59 and −15.27 MiB. Warm startup changed by −1.89, −0.13, +0.15 and −0.27 ms. Across both experiments the clearest benefit was lower peak memory in five of six pairs. [Four additional pairs](origin-stream-fit-holdout.csv)

### Standard browser build from committed Kykeon sources

With Kykeon at `22cf2241a3ca89519e0133315862c5646b4ca008`, an isolated source export reused the local Mirage dependencies, regenerated the Kykeon Soma products, and built the current browser through `scripts/build-kernel` with default options. All ten native patches applied and four guest runtime checks passed. Each of the three configurations completed twelve launches per workload. Six measured guest startup time and six measured peak host footprint. The Apple guest primed its browser files before timing. The comparison measures the browser inside the guest and excludes VM creation time. The standard rebuild reached headless output in 343.30 ms and first frame in 334.67 ms, versus 319.85 and 326.30 ms on Apple. Its peak footprint was 542.14 and 601.42 MiB, versus 961.44 and 990.28 MiB. [Fresh startup and footprint](source-rebuild-fresh.csv)

The default build completed the first persistent launch. Chromium then reported that it could not communicate with its zygote on launch two. The verified sustained measurements in this directory therefore continue to use the experimental ownership kernel.

### Ordering the free ranges left after a reservation

A second allocator prototype checks range order during reversal. On discovering a tie or out-of-order address, it falls back to sorting the original list. Its Soma proof establishes that every input produces exactly the original result, including the ordering of equal-address ranges. Both experimental kernels used the same best-fit implementation. In two VM pairs the prototype reduced warm startup by 1.35 and 0.31 ms, while peak memory changed by −13.16 and +8.22 MiB. All four guest runtime checks and 384 Chromium launches passed. [Source and proof](ordered-remnant-reverse.patch) · [Two warm rounds](ordered-remnant-reverse.csv)

The same ordering change was relinked into the default build from committed Kykeon sources, preserving its normal placement policy. The candidate passed four guest checks. Across 72 fresh launches, median headless time moved from 343.05 to 343.10 ms and median first frame from 332.54 to 326.55 ms. Peak host footprint increased by 0.80 and 11.88 MiB respectively. Apple reached the same outputs in 325.00 and 287.64 ms. The ordering change remains experimental. [Default-kernel comparison](ordered-remnant-reverse-fresh.csv)

### Comparing full archive pages during fork

An experiment kept the first-word mismatch check and accumulated all remaining differences across each 4 KiB archive page. Clang generated a loop comparing 32 bytes per iteration with two vector accumulators. The change applied only to the contiguous archive path. A guarded native check covered 65 alignments, both operand orders, equal contents and a difference at each byte. All four guest checks and 384 Chromium launches passed. In two independent 64-launch rounds, the change moved warm startup by −2.31 and +0.93 ms and peak host footprint by +2.91 and +8.74 MiB. The release retains its existing comparison. [Code change](archive-equality-reduction.patch) · [Warm measurements](archive-equality-reduction.csv)

### Host command to verified browser output

A new VM booted for each measurement. A host monotonic clock started immediately before creating the launcher process and stopped when its output contained the calculator result or the guest probe's first-frame marker. The host also timed command exit. Neither platform explicitly preloaded browser files. Images were already local and host file caches were left in place. Each guest used a single vCPU and 4 GiB. Separate observation rounds sampled the VM process's lifetime peak physical footprint and cumulative retired instructions up to its final available sample. These counters exclude other host processes, including the container client.

With Kykeon's offline socket launcher and the standard browser kernel, median host-to-output time was 412.24 ms headless and 430.04 ms for first frame. The Apple Container command took 1,353.74 and 1,357.66 ms. Six separate memory rounds per workload measured median VM peaks of 541.74 and 588.37 MiB for Kykeon, versus 671.34 and 686.85 MiB for Apple. All 48 launches produced the expected output and exited successfully. The guest-only tests above time a different interval, and explicitly preloading Apple's files increases the measured peak in those runs. [Individual host measurements](offline-host-to-browser.csv)

### Removing an opam process from normal macOS startup

Kykeon's toolchain setup now obtains the environment directly from `opam env` and checks its exit status. Previously it also ran `opam switch list` and searched the output before requesting the same environment. A missing switch still exits with status 2. The Solo5 header capability check runs after entering the switch. Across 40 alternating pairs, median toolchain setup fell from 24.89 to 15.31 ms. The updated setup was faster in every pair. The Pi, OpenCode and Prime launcher-support suites passed all 26 tests. [Launcher source](../../scripts/toolchain.sh) · [Setup timings](toolchain-startup.csv)

The normal macOS path used the browser's `scripts/run-hvt`, Kykeon's `run.sh` and the isolated vmnet launcher with a repository-built tender. The two Kykeon arms used the same kernel, disk and browser arguments. The Apple command used the same local image and workload as the offline comparison. Each of the six possible platform orders occurred four times in the timing rounds and once in the footprint rounds. All 180 launches completed and produced the expected output. In the 24 paired timing rounds, the updated launcher reached headless output first in 17 pairs and first frame in 14. Median paired improvements were 26.54 and 5.95 ms respectively. Browser and VM timings fluctuate more than the isolated setup cost. [Individual timings and VM counters](normal-host-to-browser.csv)

| Workload | Launcher | Median host to output (ms) | Median VM peak (MiB) | Median sampled VM instructions (billions) |
| --- | --- | ---: | ---: | ---: |
| Headless result | Kykeon before | 501.77 | 541.03 | 3.71 |
| Headless result | Kykeon updated | 477.32 | 541.33 | 3.71 |
| Headless result | Apple Containers | 1,333.81 | 670.99 | 6.30 |
| First frame | Kykeon before | 502.00 | 584.60 | 3.73 |
| First frame | Kykeon updated | 494.12 | 584.60 | 3.63 |
| First frame | Apple Containers | 1,369.97 | 687.68 | 7.05 |

### Appending the packet readiness marker

Each successful browser Unix-socket send appends one marker to the buffer used to track packet readiness. An experimental source change used Buffer.add_char for the same byte. Soma verified and extracted the modified packet module. Regenerating the reference produced the same assembly, interface and bindings as the control. The candidate passed the stream/record probe, including its 12 payload receives, and all four guest runtime checks. A native fixture compared buffer contents through growth and truncation at five initial capacities. [Source change](packet-marker-char.patch) · [Native timings](packet-marker-char-native.csv)

In four independent 32-launch VM pairs, warm browser time changed by +0.62, −1.07, −1.87 and +1.80 ms. Peak footprint fell in three pairs and rose in one. All 256 launches passed. The benchmark provides no repeatable browser startup improvement and the runtime retains its existing marker append. [Browser measurements](packet-marker-char-holdout.csv)
