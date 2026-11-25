# Kykeon → Soma handoff for the Mac Mini

Prepared 2026-11-24 UTC. This is the starting document for a fresh Codex session on `zucc`.

## Objective and authorization

Continue until **all first-party handwritten production OCaml in Kykeon is faithfully replaced by Soma**. Generated OCaml is acceptable: it is how Soma's Mirage unikernels work. Existing C libraries/native primitives may remain. Prioritize the handwritten execution adapters introduced during the initial rewrite, working through the largest remaining groups first.

For each group, inspect the current code and prove whether existing Soma can express it. If yes, port it. If a reusable compiler/runtime capability is genuinely missing, implement and test that capability in the appropriate non-Kykeon Rococompute repository, then merge/push its default branch **before** integrating dependent Kykeon changes. Repeat. Do not redefine completion as removing policy alone or reaching a percentage.

The user authorized this Linux Mini as the development machine and parallel agents when useful. Keep at most two coding agents, give them separate clones/branches and disjoint ownership, and review their work before integration. Do not recursively spawn agents. The departing session has stopped its refactor/review agents; they do not carry over into a new Codex session.

The user specifically prioritized Soma rewrites over Solo5-mac improvements. Linux host tests are valid work; do not make future Linux guest execution or C-library rewrites a prerequisite for continuing.

## Non-negotiable fidelity rules

- No new handwritten **production Kykeon** OCaml adapters, forwarders, or bindings to hide the remaining work. Test-only frozen OCaml references are intentional and allowed.
- Do not relocate Kykeon policy into C, Python, or handwritten Soma compiler/runtime code. Reusable typed compiler features are allowed outside Kykeon.
- No manual unsafe casts, new axioms, `Admitted`, guard disabling, artificial fuel/iteration budgets, or logical native evaluators. Ordinary compiler-generated OCaml/extraction scaffolding is allowed; do not add handwritten casts to force a port.
- Preserve live read order, partial mutations, exception identity and throw-versus-rejected-promise phases, aliases, callback arities/labels, ready/pending/cancel behavior, saved Lwt contexts, and relevant object lifetimes. Passing value-only tests is insufficient.
- Keep independent original implementations and byte-exact frozen adapters in tests. Compare original and generated code on **both native and bytecode**. Do not weaken tests to accommodate a rewrite.
- Audit Source/proof assumptions and source/product/schema hashes. The generator contains module-specific trusted-assumption allowlists; do not broaden them to make a port pass.
- Kykeon integration branch is `soma-rewrite`. Soma's default is `gradual`. Do not merge Kykeon into its default branch as part of this handoff.
- Preserve unrelated work. No resets, forced pushes, worktree deletions, or unrequested Solo5/platform changes.

## Where to work

On the Mini:

- Workspace: `/home/zucc/rococompute`
- Kykeon canonical checkout: `/home/zucc/rococompute/kykeon`
- Soma canonical checkout: `/home/zucc/rococompute/soma`
- Solo5-mac checkout: `/home/zucc/rococompute/solo5-mac` (origin is `rococompute/mirage-mac`)
- Coordination/environment/logs: `/home/zucc/rococompute/.coordination`

All relevant origins point to Rococompute repositories. The existing `/home/zucc/pantheon` workspace was left alone. Do not repurpose it.

From the Mac, use **`tailscale ssh zucc@zucc`**. The remote account is `zucc`, not `yev`. Plain `rsync -e 'tailscale ssh'` fails because rsync supplies unsupported `-l`; use stdin scripts/tar streams if transferring files. Do not transfer Mac `_build`, `_opam`, `.vo`, `.cmxs`, or executable artifacts as Linux validation.

## Canonical state at handoff

- **Kykeon:** `soma-rewrite` at `4e91e5c6c1ffa7f4104056f625f59349604d03c1`; pushed to `origin/soma-rewrite`.
- **Soma:** `gradual` at `7879a86e5797cbee6e8fbf6f8b1e3ca0c05741e2`; pushed to `origin/gradual`; built and tested on both machines.
- **Solo5-mac:** `master` at `46db5672beba23a8396263ac344439b470a53c76`; unchanged in this work period.
- Canonical Mini checkouts and the corresponding Mac checkouts are clean. There is **no pending integration, cherry-pick conflict, agent coding task, or running build** from this work period.
- Latest Kykeon shell integration commits: `fc11fde` (port), `3c0754e` (schema Make dependency), `4e91e5c` (measured lifetime fixes). They preserve the events integration `461a4ca`.


Current verified inventory: **7,612 handwritten production lines remain (77.40% of baseline)**. **2,223 lines / 22.60% have been removed**. There are 143 tracked production `.ml/.mli` files; 120 remaining `_adapter.ml` files contain 4,426 nonblank lines. Do not count frozen test references as production.

These are nonblank handwritten production `.ml/.mli` lines, including comments; tests, dependencies and generated products are excluded. Eight generated catalog lines embedded in `shell.ml` are also excluded. The original baseline is **9,835 lines at `b10edaf`**. Earlier claims of 90–98% completion used a narrower policy-only scope and are not the metric for this objective.

## What was completed in this work period

1. Built Soma on Fedora Asahi ARM64 and created the matching OCaml 5.5.2 host-test environment. Compiler native/bytecode smoke tests and Kykeon baselines passed. Regenerated/audited 156 module receipts and 2,679 local contracts during initial setup.
2. `kernel_events_adapter.ml`: all 76 production lines moved into checked Soma. Independent review found no code issues. Linux and Mac host suites, Mac image build, and actual guest shell passed. Integrated/pushed as `461a4ca`.
3. Generic labelled native callables and canonical `ascii` → native `char` schema support: integrated/pushed to Soma `gradual` as **`7879a86e57`**. This combines private commits `015bf157…` and `18278d64…`.
   - Review caught a concrete function-result bug: instantiation consumed arrows exposed in a returned type as extra input arguments. Fixed by consuming exactly the original schema value arity and retaining the remaining function result.
   - Native/bytecode positive/negative tests, concrete returned-function/curried-function identity and stage/context/throw checks, old callable/parametric-variant regressions, and cold-cache monomorphic compatibility passed on Linux and Mac.
   - Existing callable/variant guest regressions also passed on the Mac. Nine monomorphic products/hash reports were byte-identical. Mac evidence additionally records actual compiler plugin hashes and Git revisions rather than relying only on the thin CLI loader's hash.
4. `shell_simple_adapter.ml`: all 73 production lines are now integrated and pushed. Independent review and follow-up tests caught and fixed (a) a missing foreign-schema Make prerequisite, (b) native retention of a consumed inspect prefix, and (c) bytecode release of an assignment action before map_s entry. Final validation: 40 local properties with the existing Int63 assumption, 49,880 original/reference comparisons plus additional identity/context/fault probes, 120,000 execution/cleanup transitions, and **84 frozen-versus-Source GC traces per backend**. The combined Mac full host suite, image build and actual guest shell all passed; the canonical Mini checkout was then regenerated and its native/bytecode shell suites passed again. The artifact audit covers 17 native consumers, 683 local contracts and 12 shared schema modules. Image SHA-256: `6edeaee1340be0a29dcaece48a4d24ebfe80e092e6c7212cfc07dcf9a8964b11`.

These are checked local contracts and finite differential evidence, not a claim of complete end-to-end kernel verification. Same-type mutation of primitive record fields was not added to the final shell scope matrix; this finite coverage boundary was recorded during review, not hidden by weakened tests.

The goal remains unfinished. Do not restart completed adapter ports just because historical private branches exist.

## Linux toolchain and commands

The Mini is Fedora Asahi Remix 42, ARM64, with **16 KiB host pages**, 8 cores, about 8 GB RAM plus swap. Use **two build jobs** and serialize heavyweight extraction/build/test commands across agents.

```sh
cd /home/zucc/rococompute
source .coordination/env.sh
```

This exports:

```sh
SOMA=/home/zucc/rococompute/soma/_build/install/default/bin/soma
SOMA_NATIVE_TEST_SWITCH=kykeon-host
SOMA_TEST_HVF=0
KYKEON_HOST_WORKSPACE=/home/zucc/rococompute/.coordination/host-workspace
ROCO_HEAVY_LOCK=/home/zucc/rococompute/.coordination/heavy.lock
OPAMJOBS=2
DUNEJOBS=2
```

- Soma compiler switch: `soma-build`, OCaml **4.14.2**. Its existing switch was reused; only missing dependencies were added.
- Kykeon host switch: `kykeon-host`, OCaml **5.5.2**. Packages include Dune, findlib, Lwt 6.1.2, logs, re, digestif, ptime, cstruct, fmt, ipaddr, and **cmdliner**.
- `rg` is absent on the Mini; use `git grep` or Python rather than installing unrelated tooling mid-task.
- The default-only workspace disables the unnecessary Solo5 cross context. Always pass it to Linux host Dune commands.

Typical targeted host gate, run from a Kykeon checkout:

```sh
source /home/zucc/rococompute/.coordination/env.sh
flock "$ROCO_HEAVY_LOCK" \
  opam exec --switch=kykeon-host -- dune build \
  --root unikernel --workspace "$KYKEON_HOST_WORKSPACE" \
  --profile release -j2 @lx/test/runtest
```

Extraction (also under the heavy lock):

```sh
flock "$ROCO_HEAVY_LOCK" \
  python3 soma/generate-allocator.py --module MODULE_NAME
```

Build the shared compiler only if its source changed; it is already built at the canonical revision above:

```sh
flock "$ROCO_HEAVY_LOCK" bash -c '
  set -e
  cd /home/zucc/rococompute/soma
  opam exec --switch=soma-build -- make dunestrap
  opam exec --switch=soma-build -- dune build --profile release -j2 @install
'
```

Generic callable standalone regression:

```sh
cd /home/zucc/rococompute/soma
flock "$ROCO_HEAVY_LOCK" bash dev/native-parametric-callable-check.sh
```

The helper `.coordination/seed-kykeon.py TARGET_CHECKOUT` copies ignored textual generated inputs, Dune/Mirage metadata and baseline `build/soma-*.json` receipts into an isolated checkout. It excludes binaries/build directories. Call it only after baseline setup is ready. Regenerate the modules you modify with the current compiler; copied receipts are not proof of new changes.

**Important setup lessons:**

- `scripts/setup-toolchain.sh` explicitly rejects non-Darwin hosts; do not run or weaken it on Linux.
- A Git clone lacks ignored Dune/Mirage metadata. `unikernel/dune-project` must exist (currently language 3.13), along with the copied textual Dune/Mirage files.
- `make soma-shell` deliberately omits kernel products. Initial setup needed an additional pass over missing `MODULES` in `soma/generate-allocator.py`; do not interpret a missing generated module as a Source/platform defect.
- Full host tests need `cmdliner`; the first broad events run failed solely because it was missing. It is now installed and the full suite subsequently passed.
- Do not regenerate products while a Dune/test gate is running in that same checkout. Do not run two Dune builds in one checkout.
- For private compiler work use a separate Soma clone, never mutate the stable compiler while another worker extracts. Linux-to-Linux reflink build-cache reuse is only a speed aid; rebuild/check the actual candidate source and record current receipts.

## Patterns and traps learned from the ports

- `Native.Loop`/`Native.loop_then` provide typed unbounded state transitions. Typed callbacks can handle fixed boolean/unit child computations without erasing result types or adding a logical interpreter.
- Generic native callable declarations use existing syntax such as `OCaml Native Callable name := forall(T Q:Type), ...`. The exact primitive labels, including `persist` and `delimiter`, are preserved. Do not replace them with an unlabelled forwarding closure.
- `Native.Pure_callback` + `Native.call_then` can consume a pure continuation before entering its next program, preserving original native closure lifetimes.
- For synchronous provider calls, the borrowed action sometimes must remain reachable through the provider and be released before the following pure continuation. Existing Source helpers use `Native.opaque(owner,value)` **after** the primitive for that boundary.
- `Native.Borrowed_scope` represents the original incoming frame without forcing native liveness: bytecode may retain it while native drops a dead owner. Pinning every owner with `opaque` is not equivalent.
- A separate `Bind(Loop ...)` can retain an initial state longer than the original. Use the existing explicit `Native.loop_then` when frozen Weak traces demonstrate that exact boundary is required.
- Promise provider exceptions, immediate continuation exceptions, and delayed continuation rejection differ. Preserve map/bind/apply/finally/catch boundaries; compare exact frozen behavior rather than assuming all throws become failed promises.
- Add every new foreign `.definition` source both to `FOREIGN_SOURCES` and to the normal Make target's prerequisites. Shell-simple review caught and fixed a stale-generation dependency here.

## Remaining work and next action

**Start with `unikernel/lx/search_command_adapter.ml` (72 lines).** No new port beyond shell-simple has been started. Inspect its actual dependencies and current Soma capabilities first. The next adapters by size are:

| Nonblank lines | Production adapter |
|---:|---|
| 72 | `unikernel/lx/search_command_adapter.ml` |
| 69 | `unikernel/lx/boot_run_adapter.ml` |
| 69 | `unikernel/lx/boot_network_adapter.ml` |
| 68 | `unikernel/lx/stubs_policy_adapter.ml` |
| 68 | `unikernel/lx/kernel_descriptor_adapter.ml` |
| 67 | `unikernel/lx/pinbox_protocol_adapter.ml` |
| 65 | `unikernel/lx/vfs_content_adapter.ml` |
| 65 | `unikernel/lx/tty_stream_adapter.ml` |

The canonical branch is ready to continue directly. The old private agent branches below are completed evidence, **not unmerged work to replay**. If an old mutual-record prototype appears relevant to Search, inspect it against today's compiler and reproduce a missing capability before reusing it.

For every subsequent group:

1. Fetch current Rococompute branch state, inspect dirty work and existing `AGENTS.md` instructions, and fast-forward only clean checkouts. Never discard uncommitted work.
2. Measure the largest outstanding production groups; prioritize adapters before small convenience cleanups.
3. Prototype with current Soma. A real checked failure is evidence for missing compiler capability; do not introduce another adapter to bypass it.
4. Port Source and wire the existing primitive factory directly to generated types/entry points. Freeze the original adapter in tests; leave the independent full original oracle unchanged.
5. Run relevant native **and bytecode** comparisons, including alias/lifetime/fault/context/async/resource cases. Preserve failed-before evidence when fixing a mismatch.
6. Audit proof assumptions, exact source/product/schema receipts and normal Make regeneration dependencies. Run the appropriate full host gate before integration.
7. Review and merge supporting repo defaults first; then integrate Kykeon into `soma-rewrite`, resolve shared generator/Dune edits carefully, regenerate with the stable installed compiler, test and push. Commit along the way.
8. Recount real handwritten production OCaml. Stop only at zero after a whole-repository completion audit, not merely zero files named `_adapter.ml`.

## Evidence and preserved branches

All paths in this section are on the Mini unless explicitly marked Mac.

- `.coordination/final-state.json`: freshly verified canonical commits, clean state, exact line counts, all 156 source/product receipts and **2,698 local contracts**, finished private branch heads, and no active repository builds.
- `.coordination/agents-final.json`: completed branch inventory. All current coding/review agents stopped before handoff.
- `.coordination/mac-validation/`: copied textual Mac gate logs and artifact audits. Includes `shell-simple-host-image.log`, `shell-simple-guest-shell.log`, `soma-native-shell-simple-final-audit.json`, corresponding events logs, default Soma regression logs, and cold-cache compatibility receipts/plugin hashes. Original Mac paths inside JSON reports are historical evidence; the copies are in this directory. No Mac binaries were copied for Linux use.
- `.coordination/logs/final-shell-simple-{extract,build,native,bytecode}.log`: final **canonical Mini** checkout results with stable Soma `7879a86e57`.
- `.coordination/logs/stable-soma-787-{bootstrap,build,check}.log`: successful stable Mini compiler update and generic callable test.
- `.coordination/logs/shell-simple-retention-{native,bytecode}-before.log`: intentionally failing pre-fix traces (42 native and 28 bytecode failures out of 84 each).
- `.coordination/logs/shell-simple-retention-{native,bytecode}-loop.log`: passing final fixed traces plus original suites. Later final canonical logs also contain the 84 passing traces.
- `.coordination/logs/shell-simple-schema-make-dependency.json`: schema-only edit correctly invalidates the normal Make target.
- `.coordination/logs/shell-simple-function-result-repro/`: before/after concrete returned-function compiler bug repro.
- `.coordination/logs/shell-simple-function-result-monomorphic-v2/receipt.json`: nine byte-identical monomorphic artifacts, SHA-256 `1f7fdf839412bf7d16e82969346722e101d11cab76a7b8e8c4bf3d129dda3884`.
- `agents/events/kykeon/build/events-host-final.exit`: `0` after the missing host `cmdliner` dependency was installed. Event-specific native/bytecode results are in `events-host.log`.
- `agents/shell-simple/HANDOFF.md`: detailed component history. Its old “integration remains” statements are superseded by this central handoff and the canonical state above.

Preserved, clean private clones:

| Path under workspace | Branch | Final private commit | Integrated counterpart |
|---|---|---|---|
| `agents/events/kykeon` | `rewrite-zucc-events` | `c18da0d4e8beb8e392ae257ee2b7767035571784` | Kykeon `461a4ca` |
| `agents/shell-simple/kykeon` | `rewrite-zucc-shell-simple` | `aaa200ded4f708283fc2ef3e4df4ff239c6d2b0b` | Kykeon `fc11fde`, `3c0754e`, `4e91e5c` |
| `agents/shell-simple/soma` | `generic-native-callables` | `18278d64d44f326afff081779f9b1c3daae5c7d5` | Soma `7879a86e57` (squashed final support) |

Keep their logs and branches for evidence; do not re-merge them. No additional unpublished feature code remains in dirty files.

Historical Mac worktrees from older agents were preserved, not deleted or treated as current. They include an unvalidated old mutual-schema prototype; do not blindly cherry-pick it into today's Soma. Inspect current capabilities and reproduce a real missing feature first. The canonical branch heads and current finished ports above take precedence over stale agent summaries.

## Handoff boundary

The user requested this tidy handoff **before any next refactor unit**. All current agent work was completed, reviewed, committed, integrated, pushed and synchronized. All current coding/review agents are stopped, and the final Mini process check found no active builds/tests in these repository trees. Historical private clones/logs were preserved rather than destructively removed. `HANDOFF.md` lives outside the canonical Git repos, so it does not dirty them. Resume new work only in the fresh session under the user's instruction.

The previous session's goal controller was reported as `paused`. Its status does not establish a background scheduler on the Mini. No always-on review daemon was installed. Do not assume the old agents, old local tool session IDs, or automatic continuation survive into this new session. Work from actual Git state, logs, live PIDs and fresh test results.

Suggested first prompt for the new Codex session:

> Read `/home/zucc/rococompute/HANDOFF.md`, verify the canonical repos and any pending branch state, and continue the complete Kykeon handwritten-OCaml-to-Soma goal under its fidelity rules. Prioritize the largest remaining group, make commits, and merge reusable supporting capabilities to their defaults before dependent Kykeon integration.
