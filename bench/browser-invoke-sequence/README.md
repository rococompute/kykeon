# Lowering immediate Soma callbacks into OCaml bindings

A local Soma compiler variant recognizes `Native.Invoke` when both its primitive and continuation are function literals. It emits a thunk whose body evaluates the primitive, binds its result and executes the continuation. Named and dynamically supplied callbacks continue through the existing helper. This removes intermediate closures without changing the Soma program. [Compiler patch](compiler.patch)

A test extracted two successive invocations and ran the result under both OCaml bytecode and native compilation. It checked that constructing the thunk had no effects, running it twice invoked both primitives twice in the specified order, and exceptions from either primitive propagated. [Soma test](sequence.soma) and [executable checks](sequence-check.ml)

The first browser guest replaced the outputs for seven modules on the [direct-trap configuration](../browser-runtime-loop/README.md). Re-extracting with the unmodified compiler reproduced all seven original OCaml outputs byte for byte. [Generated call counts](calls.csv)

## Seven re-extracted modules

The control is the direct-trap guest. Host-side compiler preparation overlapped parts of this comparison. Both Apple rounds also ran slower than in adjacent batches. The wall-clock comparison has that limitation. All four runtime checks and 384 repeated launches passed. [Per-launch results](soma-invoke-sequence.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 317.80 / 322.78 | 3.36 / 3.37 | 772.88 / 768.97 |
| candidate | 322.77 / 324.27 | 3.33 / 3.33 | 785.61 / 777.56 |
| Apple | 232.25 / 231.84 | 1.78 / 1.78 | 781.85 / 781.61 |

## Ten additional modules

The candidate also regenerates the namespace, Unix I/O, thread, file, frame, span, clone, mapping, wait and PID modules. The control already contains the seven re-extracted modules. Stock extraction reproduced all ten additional original outputs byte for byte. All four runtime checks and 384 repeated launches passed. [Per-launch results](soma-invoke-expanded.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions), rounds 0 / 1 | Peak (MiB), rounds 0 / 1 |
| --- | ---: | ---: | ---: |
| baseline | 313.96 / 310.28 | 3.33 / 3.32 | 765.00 / 768.22 |
| candidate | 312.97 / 311.22 | 3.33 / 3.32 | 762.31 / 775.97 |
| Apple | 209.84 / 210.52 | 1.77 / 1.77 | 781.55 / 781.86 |

The existing Soma callback-bind and native-effects suites passed with the modified compiler, including native and bytecode lifetime checks. In the seven-module guest the mean instruction count fell in both rounds, but warm time and peak footprint increased in both. Adding ten modules produced opposite timing and footprint movements in the two rounds. These measurements do not justify changing the default compiler.

## Inlining value checks in six kernel modules

Sampling identified value-check calls in the runtime, memory, events, guest-memory, wait and readiness modules. This trial applied two OCaml inlining annotations to the embedded Soma runtime in those six modules. The ordinary check for an exceptional block and its existing exception handler were preserved. The compiler template patch expresses the corresponding emitter change. [Soma template patch](inline-gradual-check.patch) The matched baseline includes the refreshed providers and direct event sampler. All four runtime checks and 384 browser launches passed. Time and instruction counts average launches 2–64. Peak records the host VM process lifetime footprint at launch 64. [Measurements](inline-gradual-check.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| flat sampler control | 305.17 / 303.66 | 3.29 / 3.28 | 758.96 / 774.03 |
| candidate | 304.11 / 304.97 | 3.27 / 3.27 | 781.19 / 780.61 |
| Apple | 209.28 / 211.42 | 1.77 / 1.78 | 781.69 / 781.20 |

## A shared exceptional path for the inlined check

The six-module variant also kept the exception-raising function out of line. This retains the original exception payload and shares the less frequent branch across call sites. Both variants passed eight existing cast assertions and host checks of ordinary values and 1,026 exceptional values under native and bytecode OCaml. The matched baseline includes the refreshed providers and direct event sampler. All four runtime checks and 384 browser launches passed. Time and instruction counts average launches 2–64. Peak records the host VM process lifetime footprint at launch 64. [Measurements](inline-cold-gradual-check.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| flat sampler control | 310.97 / 306.68 | 3.28 / 3.28 | 765.96 / 776.14 |
| candidate | 309.26 / 305.57 | 3.27 / 3.27 | 766.00 / 768.14 |
| Apple | 210.84 / 210.76 | 1.78 / 1.77 | 781.53 / 781.80 |

In the six selected modules, both variants removed all 255 direct branches to the check helper. The measured native code ranges grew by 56,032 bytes with both helpers inlined, and by 17,552 bytes when exception raising stayed out of line. The latter saved 1.71 and 1.11 ms per warm launch. [Linked code measurements](gradual-check-branches.csv) and [template patch with shared error handling](cold-gradual-check.patch)

## Applying the inlining policy across the guest library

This variant applied the same two inline directives and shared exception function to all matching embedded runtimes in the staged Kykeon library. The matched control retained the original embedded code. [Staged runtime copies](embedded-runtime-copies.csv) and [Soma template change](cold-gradual-check.patch) The matched baseline includes the refreshed providers and direct event sampler. All four runtime checks and 384 browser launches passed. Time and instruction counts average launches 2–64. Peak records the host VM process lifetime footprint at launch 64. [Measurements](inline-all-gradual-check.csv)

| Configuration | Warm time (ms), rounds 0 / 1 | Instructions (billions) | Peak (MiB) |
| --- | ---: | ---: | ---: |
| flat sampler control | 306.76 / 304.71 | 3.28 / 3.28 | 769.61 / 776.92 |
| candidate | 306.08 / 304.63 | 3.26 / 3.26 | 770.00 / 784.17 |
| Apple | 208.86 / 208.79 | 1.77 / 1.77 | 781.35 / 781.13 |

The wider trial covered 178 embedded runtime copies in 173 staged files. Its 0.68 and 0.08 ms differences coincided with 0.39 and 7.25 MiB higher peaks. The measurements do not support changing the global Soma template.
