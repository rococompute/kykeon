# Remaining Python OCaml emission, 2026-11-26

After the block-device record-view migration, the measured active production
remainder is 80 nonblank Python emitter-block lines producing or rewriting
23 nonblank OCaml declaration lines. The preceding layout-alias milestone
(`9f6701a`) measured 98 -> 37. Moving the complete block record view removed
18 Python emitter-block lines -> 14 OCaml declaration lines (ML/Mli counted
separately). Python now authenticates and concatenates whole Soma artifacts.
Earlier milestones measured 104 -> 53 (`23a1dbf`), 103 -> 130 (`4bc3c13`),
156 -> 454 (`bc93e83`) and 186 -> 473 (`b8afd1d`).

| Active emission group | Python block lines | OCaml declaration lines |
|---|---:|---:|
| Mem/Stubs record equations and module aliases | 33 | 10 |
| Network includes | 17 | 2 |
| Glob policy aliases | 4 | 2 |
| Tar tuple aliases/signatures | 4 | 4 |
| Kernel bind scope wrapper | 10 | 3 |
| Shell catalog binding headers | 12 | 2 |
| **Total** | **80** | **23** |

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
net_state, glob_public, tar_public, PUBLIC_RECORD_VIEWS and the
kernel_public_bind_root wrapper in soma/generate-allocator.py; the remaining
catalog header reconstruction is declarations in soma/render-shell-catalog.py.

The largest next target by affected OCaml is the Mem/Stubs record equations
and module aliases (10 lines across ML/Mli), followed by Tar tuple aliases and
signatures (4). The block record view, all eight canonical layout aliases and
the Mem/Stubs endpoint bindings/signatures are now emitted entirely by Soma.
Replacing the remaining groups must retain nominal type relationships, all
public fields/functions, proof contracts, allocation and lifetimes; reducing a
count alone is not a completion criterion. The full Soma-only objective remains
incomplete.
