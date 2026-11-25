# Kykeon → Soma laptop handoff

November 24, 2026. The migration is in progress. The goal remains zero first-party handwritten production OCaml in Kykeon, including the actual Kernel and Shell roots. Generated OCaml and existing platform primitives are part of the build.

## Start here

- Verified and published Kykeon baseline is `rococompute/kykeon`, `soma-rewrite`, commit `923d53d06ccd06e7c8df271042f01601f8454e38`. Linux native and bytecode suites and standalone production Lx/outer passed. Fresh extraction matched 304 receipts, 1,490 source hashes, 4,095 products and 2,992 local contracts. 812 handwritten lines remain in Kernel and Shell, with zero handwritten adapter files.
- The next release candidate is the pushed `handoff/2026-11-24/after-ninth-wave` at `5b97e5a0fd7f48f6fb354e9a6a384f5324944af3`. It contains verified donor ports for object I/O, public Program/Shell launch, runtime callback publication, labelled creation/clone, utility routing, and deferred image/mapping logs. The staged source/product audit counted 305 receipts and 798 handwritten lines. Its full integration gate was started on the Mini. Check `handoff/evidence/FINAL-STATE.md` for the outcome.
- The following integration checkpoint is `handoff/2026-11-24/after-tenth-wave` at `5673419a`. It adds checked socket addresses, fused parser preparation with original GC behavior, stderr reporting, and the mutually recursive Shell command/script entry. The fused parser and stderr/socket ports passed standalone production and their focused native and bytecode tests. The mutual entry passed full native/byte interpreter, envelope and compat comparisons against the e2686a7-based donor. The combination at 5673419a still needs its integrated compatibility and focused gate.
- Stable Soma `gradual` is `dc5ec9f5a3122d9540e512ce71b483a7f99aa7ef`. The compiler checkpoint `rococompute/soma` branch `handoff/2026-11-24/native-callback-pair` at `1ce721396cf553d403fba42d155660ea85769132` passed release build, native and bytecode mutually recursive callback regressions, and existing native effect tests. It supports separate argument slots and heterogeneous result types, with compiler-generated native recursive closures. Promote it to `gradual` only after the latest combined Kykeon compatibility and behavior gate. Keep the stable compiler for the earlier release candidate.

## Reproduce on the laptop

In your Kykeon clone, fetch the checkpoints and create a detached worktree. The handoff checkout contains the archives, audit scripts, and branch-to-revision map.

```sh
git fetch origin 'refs/heads/handoff/2026-11-24/*:refs/remotes/origin/handoff/2026-11-24/*'
git worktree add --detach ../kykeon-handoff origin/handoff/2026-11-24/laptop
git worktree add --detach ../kykeon-resume origin/handoff/2026-11-24/after-ninth-wave
python3 ../kykeon-handoff/handoff/tools/restore-generated.py after-ninth-wave ../kykeon-resume
python3 ../kykeon-handoff/handoff/tools/audit-canonical-receipts.py ../kykeon-resume
```

The archives include only generated textual products, receipts, schema listings and the host Dune project declaration. Restore into an exact checkout. The helper verifies the archive and refuses to overwrite differing files. Snapshots `after-eighth-wave`, `after-ninth-wave`, and `after-tenth-wave` are available. `after-eighth-wave` means 923d53d, `after-ninth-wave` means 5b97e5a0, and `after-tenth-wave` means 5673419a. The latest published branch and its status are in FINAL-STATE.

For host validation, run in the selected Kykeon checkout with the compatible Soma CLI and your host opam switch installed.

```sh
export SOMA=/path/to/soma/_build/install/default/bin/soma
opam exec --switch=kykeon-host -- dune build --root unikernel \
  --workspace "$(realpath ../kykeon-handoff/handoff/tools/host-workspace)" \
  --profile release -j2 @lx/test/all @lx/test/runtest
```

The Mini used `soma-build` for the compiler release build and `kykeon-host` for generated code and Lwt test cases. Run compiler bootstrap `opam exec --switch=soma-build -- make dunestrap` and release `opam exec --switch=soma-build -- dune build --profile release -j2 @install` from the exact Soma checkout. The original handoff describes dependencies and the Mac/Mini setup. This handoff did not execute the later revisions in a Mac guest. Heavy checks were serialized with a single lock and `-j2`. Saved Linux gate scripts retain Mini-specific paths. Use the portable commands above or adjust those paths.

## Remaining work

All source checkpoints are mapped in [KYKEON-REVISIONS](handoff/KYKEON-REVISIONS). Names map to `handoff/2026-11-24/<name>` on Kykeon. Some branches include private draft attempts. Keep them separate until the matching native and bytecode, original-reference, production interface, and receipt gates pass.

- First reproduce the latest combined Shell mutual-entry check at 5673419a using the Soma checkpoint. The saved integrated-candidate script lists the eight receipt comparisons and the four Shell suites. The compiler branch is required for the assembled recursive entry and the separate `shell-script-runners` draft.
- `shell-script-runners` extracted successfully with the candidate, but its actual nested list/command runner tests are pending. `shell-parsed-providers` preserves the exact raw region, but adding the wrappers to the two original modules changed their proof hashes. Move the new wiring into a separately checked companion with the old receipts intact. `shell-command-routing` has checked direct-entry control and proofs, but its corrected host harness has not run.
- `kernel-log-source` passed exact source/level/header/tag logging tests and production interfaces. `kernel-root-base`, `kernel-memory-root`, `kernel-network-wiring`, `kernel-program-adapters`, `kernel-descriptor-setup`, and `kernel-guest-services` are separate checkpoints. See FINAL-STATE and the evidence excerpts for gate results. In particular, the Kernel memory and clock root drafts exclude their real-Mirage bindings from the generic fake Shell host library once carried forward, while keeping them in the real production interface check.
- Finish the remaining actual Kernel and Shell wrappers and recursive bodies in checked Source. Preserve observable lifetimes, callback arity/labels, fault identity, cancellation, and native/bytecode phase behavior. Keep generated products and receipts reproducible. The old adapter milestone and line counts are progress measures.

[Original handoff](handoff/ORIGINAL-HANDOFF.md) and [working progress](handoff/PROGRESS.md) give provenance. [Build evidence](handoff/evidence/FINAL-STATE.md) distinguishes tested checkpoints from queued work.
