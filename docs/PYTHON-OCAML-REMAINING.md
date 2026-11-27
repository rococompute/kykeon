# Remaining Python OCaml emission, 2026-11-26

After the syscall type-equation migration, the measured active production
remainder is 103 nonblank Python emitter-block lines producing or rewriting
130 nonblank OCaml declaration lines. The preceding Search milestone
(`bc93e83`) measured 156 -> 454; its predecessor (`b8afd1d`) measured 186 -> 473.
Search removed 30 -> 19, then the syscall helpers removed 53 -> 324.

| Active emission group | Python block lines | OCaml declaration lines |
|---|---:|---:|
| Mem/Stubs public record and endpoint views | 32 | 87 |
| Native layout module aliases | 6 | 16 |
| Block-device record view | 18 | 14 |
| Network includes | 17 | 2 |
| Glob policy aliases | 4 | 2 |
| Tar tuple aliases/signatures | 4 | 4 |
| Kernel bind scope wrapper | 10 | 3 |
| Shell catalog binding headers | 12 | 2 |
| **Total** | **103** | **130** |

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
the NATIVE_LAYOUTS insertion,
blk_public, net_state, glob_public, tar_public, PUBLIC_RECORD_VIEWS and the
kernel_public_bind_root wrapper in soma/generate-allocator.py; the remaining
catalog header reconstruction is declarations in soma/render-shell-catalog.py.

The largest next target by affected OCaml is PUBLIC_RECORD_VIEWS: the Mem and
Stubs public record/endpoint views (87 lines across ML/Mli), followed by layout
aliases (16) and the block-device record view (14). Replacing these must retain
nominal type relationships, all public fields/functions, proof contracts,
allocation and lifetimes; reducing a count alone is not a completion criterion.
The full Soma-only objective remains incomplete.
