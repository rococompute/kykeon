# Remaining Python OCaml emission, 2026-11-26

After the Network canonical-include migration, the measured active production
remainder is 16 nonblank Python emitter-block lines producing or rewriting
4 nonblank OCaml declaration lines. The preceding Kernel bind milestone
(`0372428`) measured 33 -> 6. Moving the complete canonical schema include
and alias suppression into Soma removed 17 Python emitter-block lines ->
2 OCaml declaration lines. Python now authenticates the whole fresh compiler
outputs, complete schema and publication identity. The preceding Tar milestone
(`0ebe5bd`) measured 43 -> 9. Moving the bind scope module/operator wrapper
removed 10 Python emitter-block lines -> 3 OCaml declaration lines. Python now
authenticates the whole compiler frame and its public export inventory.
Earlier milestones measured 47 -> 13 (`9e8a140`), 80 -> 23 (`d84c041`),
98 -> 37 (`9f6701a`), 104 -> 53 (`23a1dbf`), 103 -> 130 (`4bc3c13`),
156 -> 454 (`bc93e83`) and 186 -> 473 (`b8afd1d`).

| Active emission group | Python block lines | OCaml declaration lines |
|---|---:|---:|
| Glob policy aliases | 4 | 2 |
| Shell catalog binding headers | 12 | 2 |
| **Total** | **16** | **4** |

Python counts cover the complete selected implementation blocks, including
validation/control flow, rather than only string literals. They exclude blank
lines, Python comments, separate configuration dictionaries and the rest of the
orchestrator. OCaml counts include both implementation and interface outputs,
counting a declaration in each output separately. Complete declarations that
Python rewrites are counted, even if their fields/cases came from Soma. Whole
unchanged Soma bodies merely copied/concatenated into products are excluded;
only the Python-authored catalog binding headers are counted, not their copied
Soma list expressions. Generated comment banners and region-marker comments
are also excluded.

These are **active-path measurements, not a complete zero-emission audit**.
Dormant first-migration bootstrap branches in the render scripts still contain
OCaml strings and need review/removal. Comment/banner ownership also needs a
consistent final policy under the strict requirement. Tests and third-party
Mirage/build output are outside these production counts. No defensible overall
completion percentage is claimed from these numbers.

The measurements use AST-located function/if-block spans and verify each counted
OCaml fragment against the current generated artifact. The local reproducible
measurement and exact per-output breakdown are in ignored
build/python-emission-count.py, .json and .log. The named driver blocks are
glob_public in soma/generate-allocator.py; the remaining
catalog header reconstruction is declarations in soma/render-shell-catalog.py.

The two remaining active groups each affect two OCaml declaration lines:
Glob policy aliases and shell catalog binding headers. Catalog headers contain
the largest remaining Python implementation block (12 lines). Network includes,
the Kernel bind frame and all previously migrated groups are now emitted by
Soma. Replacing the remaining groups must retain nominal type relationships,
all public fields/functions, proof contracts, allocation and lifetimes; reducing
a count alone is not a completion criterion. Dormant bootstrap emitters and
comment/banner ownership remain outside this active-path count. The full
Soma-only objective remains incomplete.
