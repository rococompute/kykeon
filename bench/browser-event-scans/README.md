# Browser event polling during startup

Kykeon visited about 49,000 event watches per warm Chromium calculator launch. About 2,276 visits returned an event. Neither instrumented VM scanned an empty table across 64 launches. [Scan counts](scans.csv)

An independent diagnostic evaluated both readiness callbacks at each visit. Across 128 launches, the 1,539,347 event counter checks and 4,684,538 socket-pair checks returned identical masks. The workload exercised these two descriptor kinds. The candidate reads their current counters and queue state and uses Kykeon’s existing poll and mask policy. Other descriptor kinds retain the original callback. [Checked source](checked/ready_fast.soma)

Each sustained round started one VM per configuration and launched 64 independent Chromium processes with fresh profiles. The second round reversed configuration order. Time and instruction counts average launches 2–64. Memory is the lifetime peak of the attributed host VM process at launch 64. The baseline incorporates the earlier [guest memory and file lookup changes](../browser-page-lookup/README.md).

## Direct prototype

The first guest implements the shortcut in extracted code. All four runtime checks and 384 repeated launches passed. [Per-launch results](ready-mask-fast.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 325.61 / 326.33 | 3.58 / 3.58 | 764.97 / 777.86 |
| candidate | 321.72 / 324.93 | 3.55 / 3.55 | 772.97 / 772.99 |
| Apple | 206.69 / 207.31 | 1.76 / 1.77 | 781.94 / 781.94 |

## Soma implementation

The second guest links a separately extracted Soma function. The corresponding [descriptor-root source patch](descriptor-readiness.patch) is supplied for integration. All four runtime checks and 384 repeated launches passed. [Per-launch results](checked-ready-mask.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 325.93 / 326.90 | 3.57 / 3.57 | 774.17 / 785.10 |
| candidate | 324.39 / 326.37 | 3.55 / 3.55 | 771.81 / 772.66 |
| Apple | 208.62 / 207.82 | 1.77 / 1.77 | 781.86 / 781.94 |

## Fresh VM startup

The Apple fresh VM trials preloaded browser files before the guest timer started. All 72 fresh VM trials passed. Each set of six trials used all six platform orders. The first set measured latency without a memory sampler. The second measured elapsed time with memory sampling. [Per-trial results](fresh.csv)

| Task | Configuration | Median without sampling (ms) | Median with sampling (ms) | Median peak (MiB) |
| --- | --- | ---: | ---: | ---: |
| headless | baseline | 386.1 | 396.9 | 534.4 |
| headless | candidate | 386.4 | 385.6 | 534.2 |
| headless | Apple | 328.3 | 339.1 | 961.2 |
| headful | baseline | 563.0 | 396.7 | 564.2 |
| headful | candidate | 405.0 | 562.9 | 581.9 |
| headful | Apple | 336.8 | 329.5 | 992.2 |

## Time spent collecting events

Four diagnostic VMs sampled approximately one in sixteen calls to the event table collector using an ARM virtual counter. The elapsed estimate scales sampled ticks by the actual ratio of total calls to sampled calls in each launch. Over launches 2–64, the collector averaged 11.10 / 11.60 ms in the baseline VMs and 8.16 / 8.35 ms in the candidate VMs. The collector includes callback execution. The sampler ran in separate guests from the end-to-end benchmark. [Per-launch timing and sample counts](collection-time.csv)

The descriptor-root patch applied, verified and extracted against a copy of the current Kykeon sources using the configured opam toolchain. The timed Soma guest used the standalone checked module. Its warm launches still took 116–119 ms longer than Apple’s and consumed roughly twice the host instructions. Its sustained peak footprint was 9–10 MiB lower. Fresh visible-frame timing varied enough between trial sets to reverse the ordering of the two Kykeon guests.

## Direct sampling of an event watch

This experiment executes the existing callbacks in order without creating an effect thunk for each callback. Its control is the [direct-trap guest](../browser-runtime-loop/README.md). A host differential check exercised 13,056 combinations of masks, reported readiness, output capacity, prior count and exceptions raised from individual callbacks. The ordered calls, entry fields, counter and exception matched the original sampler. [Guest sampler](direct-sample.ml) All four runtime checks and 384 repeated launches passed. [Per-launch results](browser-flat-sample.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 307.55 / 309.19 | 3.37 / 3.35 | 766.05 / 772.27 |
| candidate | 305.78 / 307.78 | 3.33 / 3.34 | 760.66 / 763.49 |
| Apple | 208.72 / 208.26 | 1.77 / 1.77 | 781.89 / 782.45 |

## Direct reporting of a ready watch

This prototype uses the existing mask policy and reads descriptor state in the same order as the action interpreter. It reads the object and mask twice, including when either value changes between callbacks. Generation reads use the appropriate provider for each descriptor kind. Both implementations matched in 7,091 native OCaml comparisons, including typed callbacks that raise at each observation and nested epoll folds. [Prototype](direct-report.ml), [comparison cases](report-check.ml) and [host test runner](check-report.py) The matched baseline includes the refreshed providers and direct event sampler. All four runtime checks and 384 browser launches passed. Time and instruction counts average launches 2–64. Peak records the host VM process lifetime footprint at launch 64. [Measurements](live-epoll-report.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| flat sampler control | 294.59 / 300.88 | 3.30 / 3.29 | 771.53 / 778.36 |
| candidate | 297.49 / 299.18 | 3.28 / 3.28 | 774.13 / 776.35 |
| Apple | 206.30 / 208.55 | 1.77 / 1.77 | 782.58 / 781.67 |

## Source-verified event reporting

Soma verified the report’s initial mask read and the generation provider’s kind read alongside the existing properties. Its complete generated OCaml implementation was linked with the existing public interface. The module prefix before the mask implementation matched the control byte-for-byte. The same 7,091 native OCaml comparisons passed against the reference interpreter. [Source patch against the browser’s prepared Kykeon policy](checked-report.patch) The matched baseline includes the refreshed providers and direct event sampler. All four runtime checks and 384 browser launches passed. Time and instruction counts average launches 2–64. Peak records the host VM process lifetime footprint at launch 64. [Measurements](checked-epoll-report.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| flat sampler control | 307.27 / 305.94 | 3.29 / 3.29 | 778.17 / 781.55 |
| candidate | 308.05 / 305.05 | 3.29 / 3.29 | 765.58 / 779.24 |
| Apple | 209.32 / 208.76 | 1.77 / 1.77 | 781.33 / 781.44 |

Neither direct report produced a repeatable reduction in elapsed time. The verified source lowered the peak in both rounds, by 12.59 and 2.31 MiB. Both versions remain benchmark experiments.

### Read-only watches

A specialized branch for the exact EPOLLIN mask skips reading the transmit buffer. Soma verified its return value against the general readiness policy for arbitrary socket queue sizes, writer counts and event-counter values. Four runtime checks and 384 calculator launches passed. Warm means changed from 295.38 to 296.48 ms in one round and from 299.60 to 299.26 ms in the other. The change remains experimental. [Source and proofs](read-only-watch.patch) · [Benchmark](read-only-watch.csv)

### Visiting an event table directly

An experimental visitor passed the existing watch sampler directly to the table's iteration callback and then read its count. A differential test compared the extracted reference and candidate in 3,060 cases, including retained callbacks, faults at successive provider calls, empty tables, and tables larger than the output capacity. All four guest checks and 384 Chromium launches passed. In two independently booted VM pairs, the candidate retired 14 and 22 million fewer host instructions per warm launch. Elapsed time changed by +0.44 and −2.56 ms and peak host footprint by −8.03 and +12.95 MiB. [Visitor](direct-visitor.ml) · [Warm browser results](event-table-visitor.csv)

### Grouping liveness and condition checks

A checked Kykeon wait interpreter runs its initial liveness check and the policy-selected condition check within one step. The same policy supplies the next action and the same callbacks supply the values. On the host, a native OCaml benchmark used the actual extracted control and candidate with Lwt. Across six alternating rounds of 80,000 calls per path, the immediate-ready fixture fell from 1,328 to 1,216 allocated bytes per wait and from 56.2 to 50.0 ns. Each measurement includes the fixture and operation record. A wait that needed one wake fell from 3,912 to 3,744 bytes and from 188.3 to 183.6 ns. Dead, interrupted, and timed-out waits also allocated fewer bytes. [Checked source change](grouped-wait-checks.patch) · [Native wait benchmark](grouped-wait-micro.csv)

Both experimental guest images passed the browser workload. In two 64-launch VM pairs, the grouped checks changed warm browser startup by +2.90 and −0.94 ms, and retired about 2 and 3 million more host instructions per launch. The isolated wait savings did not yield a consistent warm startup gain. [Browser measurements](initial-wait-checks.csv)

On the default kernel, the grouped checks passed the four runtime checks. The 72 fresh launches put headless output at 348.20 ms versus 349.90 ms on the control. First frame took 381.85 ms versus 333.65 ms. Peak footprint increased for both workloads. [Default-kernel measurements](grouped-wait-fresh.csv)

Another implementation uses the existing wait policy to obtain the initial outcome, creating the recursive action-loop callback only when needed. In the host fixture an immediately ready wait fell from 56.0 to 28.3 ns and from 1,328 to 720 allocated bytes. In the browser the two warm changes were +2.93 and −0.28 ms. Peak footprint changed by +2.23 and −3.03 MiB. All four guest checks and 384 launches passed. Both wait experiments passed Kykeon's 10,109 wait/futex comparisons in native and bytecode. The private test build extended the projection scripts' syntax match to recognize the current extractor's direct getter calls and retained their checks on provider targets and arguments. [Checked change](wait-ready-before-loop.patch) · [Native timings](wait-ready-before-loop-micro.csv) · [Browser measurements](wait-ready-before-loop.csv)

### What a warm browser wait does

Two diagnostic VMs counted wait starts, initial promise states, and the results of the first and subsequent condition checks during 16 verified Chromium launches. Across launches 2–16, the VMs averaged 941 and 935 wait starts per launch. About 85 and 86 returned a ready value immediately, one timed out, and 855 and 848 returned a pending promise. After the first check, the VMs averaged 831 and 824 checks that returned a value and 11,074 and 10,295 that returned empty. These are calls to the wait condition, which can inspect multiple descriptors. Retries can belong to a wait started before the measurement window. [Per-launch counts](wait-outcomes.csv)

Two further diagnostic VMs recorded the most recent guest trap when the condition was retried. The classified rows sum to the outcome counters on every launch. On launches 2–16, 75.3% and 76.1% of empty retries followed an epoll_pwait trap, and 15.0% and 15.3% followed futex. This identifies the execution context at the time of observation. An earlier operation or timer might have scheduled the wake. [Retry counts by trap](wake-retry-traps.csv)

### Interpreting the wait policy on each retry

The direct interpreter runs the existing checked wait policy on the initial call and after every wake. It calls the same providers in policy order and binds the selected change or timer promise. Soma checked the returned payload and both finite and infinite wait paths. Each extracted binary passed the same 10,109 native and bytecode comparisons. In the isolated fixture, a wait that woke once fell from 187.3 to 122.5 ns and from 3,912 to 2,496 allocated bytes. [Kykeon source and proofs](../../../unikernel-browser/benchmarks/elf-ownership/direct-wait-plan.patch) · [Native measurements](direct-wait-plan-micro.csv)

Across two 64-launch pairs, the experimental browser kernel saved 1.30 and 1.37 ms per warm startup. Four independent 32-launch pairs saved 2.42, 1.84, 1.08 and 2.88 ms. Host CPU time and instruction counts fell in every pair. Peak VM footprint rose in three pairs and fell in three. The two Apple VMs averaged 207.25 and 207.86 ms, versus 292.16 and 293.27 ms with the direct interpreter. [64-launch comparison](direct-wait-plan.csv) · [Independent pairs](direct-wait-plan-holdout.csv)

On the standard kernel the 72-launch fresh comparison put the candidate at 328.60 ms for headless output and 328.77 ms for first frame. Apple measured 328.95 and 319.82 ms respectively. In a separate 24-pair timing test per workload, the candidate reached headless output first 11 times and first frame first nine times. Median paired changes were +0.85 and +6.12 ms. The direct interpreter is available in the experimental ownership build for repeated launches. [Fresh startup and footprint](direct-wait-plan-fresh.csv) · [Paired timings](direct-wait-plan-fresh-pairs.csv)

The documented experimental build option was also tested on Kykeon commit `22cf2241`, after regenerating the Soma products and applying the current browser overlays. The ownership builder now locates the unique range-provider expression independently of the surrounding generated continuation. In an older prepared tree this produced the byte-for-byte result of the previous patch. That older tree retained an outdated packet implementation and failed the socket batching probe. The newly prepared direct-wait image passed all four guest runtime checks. In two additional eight-launch comparisons of the ownership kernels with otherwise default settings, the option reduced warm time by 0.91 and 2.15 ms and retired 15 and 14 million fewer host instructions per launch. Its footprint rose by 1.09 and 0.89 MiB. All 48 calculator launches passed. [Freshly built ownership kernels and Apple](direct-wait-plan-clean-build.csv)

### Which notifications wake Chromium

Two diagnostic guests tracked the actual change and timer promises for each wait. A sequence counter at the global broadcast provider identified the first broadcast after registration. Across launches 2–16, change alone preceded 168,639 and 169,146 empty retries. Timer alone preceded 14 and 16. No retry in either set had both promises resolved. Of the change-associated empty retries, about 35% followed broadcasts in a recvmsg trap context, 22% sendto, 19% write, 9% close and 9% read. A separate pair of guests also recorded the trap at wait entry. About 64% of empty retries came from waits entered in an epoll_pwait context and 16–17% from ppoll. Trap context alone cannot identify which code issued a broadcast. [Per-launch promise outcomes](wake-source.csv) · [Wait and notification contexts](wake-source-by-wait.csv)

Two more guests tagged the notify callback supplied to the browser packet send, receive and batched receive implementations. The packet paths accounted for 57.5% and 56.5% of empty retries. Per warm launch, sends accounted for 2,530 and 2,372, ordinary receives for 2,695 and 2,584, and batched receives for 978 and 968. Counts reconcile with all retry outcomes in each of the 32 launches. The tags identify the active notification callback scope. These measurements do not establish whether a particular descriptor was affected or whether a broadcast can be omitted. [Packet notification counts by waiting context](packet-wake-source.csv)

### Cost of a condition wait

Three experimental changes to the bundled Lwt condition implementation specialized waits without a mutex. Each browser comparison used two 64-launch VMs per arm and four guest runtime checks. Returning the raw waiter saved 4.8–5.0 ms per warm launch, but changed observable callback ordering in 171 of 1,890 native differential cases. It is unsuitable for adoption. [Raw waiter measurements](condition-without-mutex.csv)

Sharing the finalizer callbacks preserved results in all 1,890 cases and 48 nested resolution traces. It saved 96 allocated bytes per wait in the native fixture with 1, 4 and 16 waiters. Warm browser time fell 3.40 ms in one VM and rose 1.37 ms in the other. Forwarding success and failure through a fresh Lwt promise also passed those tests and saved 256 bytes per wait in the fixture. It saved 1.56 and 0.65 ms per launch, while raising peak footprint by 17.17 and 8.03 MiB. Both changes remain experiments. [Native allocation and timing measurements](condition-native.csv) · [Shared finalizer](condition-shared-finish.csv) · [Forwarded result](condition-forward-result.csv)

### Does the notified packet pipe occur in the previous scan?

Two diagnostic guests recorded the pipe passed to the packet notification callback. For each epoll retry, they compared it by physical identity with both ends of every socket pair and each pipe observed by the readiness-mask provider on the preceding condition check. Other descriptor kinds were recorded as a separate category. A bounded sequence-stamped history associated each wait registration with its next broadcast. No history entry needed for this comparison had been overwritten.

Across launches 2–16, the previous scan contained the notified pipe for 2,665 and 2,822 empty epoll retries. It lacked the notified pipe and had inspected at least one other descriptor kind for 52,251 and 55,845 empty retries. That second category also contained 1,914 and 1,936 retries that **found** work, or about 128 and 129 per launch. Skipping the whole scan solely on the packet identity would therefore suppress observed ready results. Waits with no readiness-mask calls on the preceding check remain unclassified by descriptor. Each guest completed all 16 launches and its per-launch categories reconcile with both outcome counters. [Pipe matches and condition results](packet-pipe-match.csv)

A further 32 launches recorded descriptor kinds in the group with an unmatched pipe and at least one other descriptor kind. Of the 51,228 and 56,844 empty warm epoll retries in that group, 35,256 and 38,992 followed scans of event counters alone. Even those scans returned a ready event counter 127 and 128 times. The remaining watches combined socket pairs and event counters. In this group, retries delivered readiness on socket pairs alone, counters alone, or both. Each launch's classified results reconcile with its count of matched-scope retries. [Kinds inspected before the broadcast and ready on retry](packet-wake-mask-kinds.csv)

### Computing event-counter readiness directly

For an event counter, the ready mask equals the requested mask intersected with 5 when the counter is positive under the kernel's signed comparison, or 4 otherwise. A stand-alone Rocq proof covers every 63-bit mask and both outcomes of that comparison. The proof uses the standard library's primitive-integer laws. Kykeon's existing Soma verification policy rejected those additional assumptions, so the benchmark uses an experimental assembly substitution. The default readiness provider retains its existing verification policy. [Assembly change](event-counter-ready-bits.patch) · [Rocq proof](CounterMask.v)

All four guest runtime checks and 384 launches passed. In the two 64-launch pairs, the change reduced peak host footprint by 10.00 and 8.68 MiB and retired about 9 million and 11 million fewer host instructions per warm launch. Warm elapsed time changed by +2.42 and −1.05 ms. The candidate used less peak memory than Apple in both rounds, but took 286.69 and 289.76 ms per launch versus Apple's 207.46 and 211.72 ms. [Measurements](event-counter-ready-bits.csv)

Four independent 32-launch pairs did not reproduce the lower footprint. Peak changes were +1.80, −1.67, +10.39 and +3.70 MiB. The candidate was faster in one pair. Across both launch counts there is no repeatable time and footprint improvement that justifies adopting this change. [Independent pairs](event-counter-ready-bits-holdout.csv)

Two more 16-launch guests tracked every global broadcast from the first unmatched packet notification through the retry observation. Within the same group of epoll waits, the two guests recorded 27,328 and 26,779 warm retries where that interval contained only packet notifications for pipes absent from the previous scan. All were empty. Every retry that found work had an intervening broadcast from a watched pipe or from outside the tagged packet callbacks. The correlation supports testing a selective notification mechanism that keeps later broadcasts observable. It does not establish that notifications cover every possible change to a watch table, descriptor, signal or timeout. [Intervening notifications and outcomes](packet-wake-later-notifications.csv)

### Deferring packet-triggered event-counter checks

The first experimental kernel used the normal global change promise. After a condition check that inspected only event counters, a packet-only wake postponed its retry until the next change or the next Lwt event-loop iteration, whichever came first. Other scans used the ordinary wake. All four guest checks and 384 calculator launches passed. Warm time changed by +3.04 and −2.40 ms, with 12 and 17 million more host instructions per launch and 3.83 and 7.31 MiB less peak footprint. An extra promise and registration on the packet path bought no consistent speedup. [Matched browser measurements](event-only-deferred-retry.csv)

The second kernel registered event-counter-only waits together on a condition specific to their original notification channel. A packet broadcast woke ordinary waiters immediately and scheduled one fallback for that group on the next scheduler turn. A subsequent ordinary broadcast woke both groups immediately. In two instrumented guests, 3,803 and 3,706 registrations per warm launch used the group. They scheduled 203 and 196 callbacks per launch, of which just 1.8 and 1.6 actually woke a group at the next turn. The remaining callbacks found that a normal notification had already superseded their group. Each VM completed 16 verified launches. [Per-launch group counters](event-only-grouped-count.csv)

Four runtime checks and all 384 launches passed with the shared group. Warm time rose by 14.76 and 5.84 ms, and the guest retired about 61 million and 54 million additional host instructions per warm launch. Peak footprint moved in opposite directions. [Grouped browser measurements](event-only-grouped-wake.csv)

Native checks exercised ordinary and packet broadcasts, mixed object kinds, channel isolation, cancellation, and idle wakeup. A separate comparison ran both experiments through Kykeon's extracted wait interpreter. All 22 scenarios agreed with its control on the final result, including readiness, signals, timeouts, thread death, and cancellation. Grouping changes the order and timing of callbacks. These checks cover the specified scenarios.

A third implementation allowed all successively superseded groups to share one pending scheduler callback. Its native test ran 1,000 such groups before advancing the loop and verified that a newly registered quiet wait remained asleep. It also matched the reference in the 22 wait-interpreter scenarios and passed the four guest runtime probes. It was slower in all four independent 32-launch VM pairs, by 3.07, 5.57, 1.69 and 4.57 ms per warm launch. Instructions rose in every pair and peak footprint rose in three. These results rule out this scheduling change as a warm startup improvement. [Four independent pairs](event-only-shared-turn-holdout.csv)

### Allocation during condition broadcasts

Lwt snapshots its waiters before waking any of them. Two experimental implementations detached the queue before running callbacks and woke waiters in FIFO order. One additionally handled a single waiting thread directly. Each passed the six bundled Lwt condition tests, 1,890 differential cases, 48 nested-resolution traces, and 2,058 traces that notified, canceled, and registered waiters recursively on the same condition. Exception broadcasts retained the existing implementation. [Detached queue](broadcast-detached-queue.patch) · [Single-waiter variant](broadcast-small-queue.patch)

In six native rounds with 160,000 waits per configuration, the single-waiter path reduced allocation from 1,096 to 952 bytes per wait and time from 69.0 to 63.2 ns. With four waiting threads it allocated 42 fewer bytes per wait and took 2.54 ns longer. With 16 it allocated 28.5 fewer bytes and took 2.30 ns less. The detached queue without the single-waiter path slowed the one-waiter fixture to 81.4 ns. [Native measurements](broadcast-queue-native.csv)

Across two 64-launch pairs the detached queue changed warm browser time by −2.02 and +0.19 ms, and raised peak VM footprint by 11.42 and 16.52 MiB. All four runtime checks and 384 launches passed. [Browser measurements](broadcast-detached-queue.csv)

The single-waiter variant passed the same guest checks and 384 launches. Warm time fell by 0.25 and 2.31 ms, while peak host footprint rose by 16.46 and 14.48 MiB. It remains experimental. [Single-waiter browser measurements](broadcast-small-queue.csv)

### Allocation in the event interpreter

Two Kykeon guests sampled allocations during launches 2–9 and 57–64. Each sample was assigned once to the closest Kykeon frame in the captured stack, skipping the shared Soma effect, handle and integer helpers. Allocations with no matching frame are listed as unassigned. The event module accounted for an estimated 92–95 MiB per launch across the four windows. The browser syscall entry accounted for 73–75 MiB. These figures describe allocated bytes over each launch, not live or peak memory. [Estimates by kernel module](allocation-by-kernel-module.csv)

Two helpers inside the event interpreter stood out. The callback-followed-by-continuation helper accounted for 15–17 MiB of allocations with the helper at the top of the stack. The helper that invokes a primitive while retaining the event accounted for 25–27 MiB. Those estimates motivated separate browser tests against the kernel with the namespace wait improvement. [Allocation samples by source location](../browser-startup-phases/age-allocation-sites.csv)

The first experiment used Soma's existing call_then worker directly. Mean warm elapsed time changed by +1.81 and −2.84 ms and peak VM footprint fell by 6.02 and 10.06 MiB. Four separate guests with runtime counters measured 9.95 and 7.53 MiB less minor allocation per launch. They averaged about two fewer minor collections, while time inside minor collection changed by +0.04 and +0.03 ms. One additional instrumented control guest reached 47 validated launches and Chromium exited unsuccessfully on launch 48. Its incomplete run was excluded and the complete control was repeated from boot. [Uninstrumented timings](event-call-then.csv) · [Guest allocation and collection time](event-callback-allocation.csv)

A second candidate used the callback implementation generated by the current sibling Kykeon checkout. Only that helper was transferred into the benchmark kernel, with its call_then binding resolved to the same shared Soma worker. The generated source's recorded hash matched the checked-out kernel_events.soma. Across two fresh VM pairs the candidate saved 5.3 and 8.7 million host instructions per warm launch and 2.7 and 5.9 MiB of peak footprint. Mean latency changed by +0.31 and −0.78 ms. Both callback candidates passed the four guest runtime checks. [Current Kykeon helper in the matched browser](event-call-published.csv)

A third candidate changed the primitive invocation helper. A single worker called the primitive, kept the event reachable through its return, and passed the result to the continuation. Host native and bytecode checks verified deferred execution, callback order, reachability during a forced collection, and exception propagation. Four guest runtime checks passed. Over 256 verified launches, peak footprint fell by 7.4 and 20.1 MiB, and warm time changed by +0.66 and −0.62 ms. None of the three experiments produced a repeatable warm latency improvement. [Tested helper](event-owner-invoke.patch) · [Browser measurements](event-owner-invoke.csv)
