# Gaps to a formally verified Soma unikernel

The goal is coding-agent unikernels that are faithfully formally verified and
written in Soma. That means two things. All handled OCaml comes from the Soma
compiler. Dynamically typed Python plays no critical role.

This review is against `main` at `751c564` and Soma at `3e78d71880`,
both from 2026-11-27. Read it alongside
[docs/VERIFICATION-PLAN.md](docs/VERIFICATION-PLAN.md) and
[docs/VERIFICATION-PROGRESS.md](docs/VERIFICATION-PROGRESS.md), which already
track many of these items in detail.

Implementation status and requirement-by-requirement evidence are tracked in
[docs/VERIFICATION-GAPS-PROGRESS.md](docs/VERIFICATION-GAPS-PROGRESS.md).
The review below remains the baseline; partial compiler infrastructure does
not close the broader build, semantics or security requirements.

## What holds today

- **All first-party production OCaml comes from Soma.** There are 1,164
  production `.ml`/`.mli` files, including the committed
  `unikernel/lx/kernel.ml` (20.7k lines) and `unikernel/lx/shell.ml`
  (31k lines). All of them come from Soma extraction.
- **Native declarations are names, not code.** Each one in a `.definition`
  file binds a name in Stdlib, Lwt, Re, Digestif, Mirage, another kykeon
  module, or one of 27 `lx_*` C primitives. No raw OCaml text is embedded.
- **Every theorem is closed.** The `.exp` files hold 3,121 theorems, all
  ending in `Qed`. There is no `Admitted` and no `Axiom`. The trusted
  assumptions are only `PrimInt63.int` and `Sint63Axioms.leb_spec`.
- **No gradual `Any`.** Kykeon's Soma never uses the gradual unknown type.
  The only `Any` is a constructor name for `find -perm /mode`, in
  `find_entry.definition` and `find_predicate.soma`. Pantheon is different;
  see [Pantheon](#pantheon-separate-repository).

The first half of the goal is therefore essentially met for kykeon's own
code. The verification half is not.

## Verification gaps

### 1. Most theorems state no property

- 2,299 of the 3,121 theorems (74%) are proved by reflexivity alone. They
  restate one step of a definition. They pin the order of operations
  across refactors, but they say nothing about all inputs or about what
  holds after a sequence of operations.
- 102 of the 383 `.exp` files contain no theorem, and 96 contain exactly one.
- Only 48 required theorems are classified as invariants, across 12
  modules. These are the allocator, `kernel_lifecycle`, `kernel_mapping`,
  `boot_policy`, `kernel_transport`, `workspace_protocol`, `pinbox_bid`,
  `vfs_path`, `kernel_network`, `kernel_syscall`,
  `kernel_syscall_dispatch` and `kernel_signal`.
- Proofs of four or more tactics, measured by the plan on 2026-11-25:

  | Area | Soma lines | Proofs of 4+ tactics |
  |---|---:|---:|
  | kernel | 13,663 | 22 |
  | shell | 13,027 | 69 |
  | ELF | 891 | 0 |
  | guest | 435 | 0 |

**To close:** report trace equations separately from invariants, and stop
counting trace equations as verification. Require at least one quantified
invariant per module.

### 2. Native programs have no semantics

`Native.program`, defined in Soma's `theories/Soma/Native.v`, is a deep
embedding. Its constructors include `Bind`, `Loop`, `Invoke` and callback
construction over opaque handle ids. No interpreter or step relation exists
in Gallina. Theorems can therefore describe only the shape of a module's
action tree, or a proof-only trace built for that one module. They cannot
describe:

- state after mutating tables, buffers or refs (44 `.definition` files bind
  `Hashtbl`, `Bytes.set` or refs);
- termination of the 82 `Native.Loop` sites, such as the wait, regex, sed and
  search runtimes and the shell parser;
- exceptions raised by callbacks before they return.

**To close:** give `Native.program` a small-step semantics over an abstract
heap of handles, tables and buffers. Prove progress measures for the loops
that guest input drives (plan item S6).

### 3. Security and ABI decisions live in natives

The proofs cannot reach these decisions (plan item S3):

| Decision | Source | Native |
|---|---|---|
| Lowest free fd | `kernel_descriptor.soma` (`install`) | `Descriptor_scan` |
| Egress address match | `boot_policy.soma` (`egress_intrinsics`) | `parse_address`, `prefix_contains` |
| Workspace path components | `workspace_protocol.soma` | `Path_split`, `Path_contains_nul` |
| Guest page translation | `guest_memory.soma` | `native_page`, `native_cow_lo/hi` |

The progress passes deliberately chose not to state native laws. As a
result, the egress and path theorems describe whatever the native predicate
replies, not CIDR geometry or the correctness of string splitting.

**To close:** port the small decisions into Soma, such as the fd scan and
path splitting. State the rest as named axioms that the gate lists per proof.

### 4. Cross-module links are untyped

About 2,000 `OCaml Native External` bindings name other kykeon modules by
string, such as `Vfs.…`, `Guest.…` and `Kernel_process.…`. The generated
code bridges them with `Obj.magic`, which appears on 766 lines of
`kernel.ml` and 1,175 lines of `shell.ml`.

- Rocq checks each module in isolation.
- OCaml cannot catch a wrong native signature.
- No theorem can span modules. For example, nothing can show that
  `kernel_network` actually uses `boot_policy.egress_allowed`.

**To close:** import Soma modules, or bind against a Soma `Module Type`,
instead of strings (plan item S4).

### 5. Arithmetic wraps by default

Most modules use wrapping `PrimInt63.add` and signed `lesb`. The allocator
reservation and `mmap` length rounding are fixed. These remain open:

- `mremap`, `munmap` and `brk` rounding and endpoints, and high-region
  alignment;
- ELF `offset + count * stride` (plan item A7) and guest buffer traversal
  (A8);
- the bound "`FUTEX_WAKE n` wakes at most n";
- allocator disjointness and conservation over arbitrary histories, which
  runtime tests check today, not proofs.

**To close:** build a shared checked-arithmetic library with `PrimInt63`↔`Z`
lemmas, and prove that each syscall entry bounds its inputs (S5).

### 6. There is no specification to prove against

No model of the Linux ABI exists, so syscall handlers cannot be proved
correct against one. Faithfulness to the former OCaml rests on differential
testing against frozen oracles: hundreds of thousands of cases, native and
bytecode, driven by Python. That is strong testing, not proof.

**To close:** start with the security slice: egress, workspace and pinbox
paths, memory mapping and fd lifetime. Write specifications for it and prove
the kernel entry points against them (plan items A3 to A11).

### 7. The guest can overwrite the verified personality

`lx_stubs.c` runs the guest at EL1 (EL1t, with `SP_EL0`). As
[docs/DESIGN.md](docs/DESIGN.md) says, the agent can write unikernel memory
and system registers, TTBR0 included. A verified in-VM policy, such as
egress at `connect`/`sendto`, is defense in depth for a cooperating agent.
It is not a security property against a malicious one. The solo5 hvt tender
also keeps the vtimer masked, so there is no preemption.

**To close:** run the guest at EL0, with the unikernel mapped
privileged-only and traps arriving through the lower-EL vectors. Add timer
injection in a solo5 branch.

### 8. The trusted computing base is not stated in one place

Every proof sits on top of:

- **Soma itself.** It is a fork of Rocq 9.3 with gradual dependent types
  (GCIC^G), which gives up normalization. It is conservative over CIC only
  on terms without `?`. That property depends on the gate rejecting gradual
  evidence, and the gate is Python (see Python gap 1).
- **Soma's extraction and OCaml Native plugin.** Neither is verified.
- **The OCaml compiler and runtime, and ocaml-solo5.**
- **Mirage tcpip, Lwt, Re, Digestif and mirage-crypto.**
- **solo5 hvt and macOS Hypervisor.framework.**
- **`unikernel/lx/lx_stubs.c`** (633 lines: traps, contexts, page tables,
  raw peek and poke) and **`soma/machine_adapter.c`** (153 lines).

**To close:** publish an explicit TCB inventory, next to the gate's trusted
assumptions, and keep it in the receipts.

## Python still in critical roles

### 1. The proof gate

`soma/generate-allocator.py` (4,702 lines) decides which proofs count. It
holds these tables as Python dicts:

- `TRUSTED_ASSUMPTIONS`;
- `REQUIRED_PROPERTIES` and `INVARIANT_PROPERTIES`;
- `MODULES`, where most entries require no property or only a
  `*_marker_is_canonical` one;
- `DEPENDENCIES`, `FOREIGN_SOURCES`, `NATIVE_COMPOSITIONS` and the other
  composition tables.

It also parses the compiler's assumption output. That parse is what rejects
`Admitted`, axioms and gradual evidence. `unikernel/Makefile` runs it once
per module. Deleting a dict entry silently drops an obligation.

**To close:** declare required properties and trusted laws in each `.soma`
file, and have `soma build` enforce them. Then delete the driver.

### 2. Assembly of the compilation units

The 31 `soma/render-*.py` scripts, together with `soma/unit_layout.py` and
`soma/artifact_origin.py`, still write `kernel.ml` and `shell.ml`. They only
copy whole artifacts now, and commit `751c564` moved piece ordering into
Soma recipes (`*.compose.toml`, `*.build.toml`). The Python still executes,
though, and its own Python tags are what enforce copy-only behavior.

**To close:** let Soma's typed native project build graphs (Soma
`36e6963130`) and checked-product assembly (`3e78d71880`) produce the whole
project.

### 3. The audit that backs the Soma-only claim

`soma/audit-source-ownership.py --require-soma-only` and
`soma/audit-production.py` are Python checking the output of Python
orchestration.

**To close:** fold origin checking into Soma's build receipts.

### 4. The host credential broker

`broker/auth-broker.py` (462 lines) runs on the host and:

- holds every provider credential;
- binds each run's capability token to a single route;
- refreshes OAuth tokens;
- scrubs server-side web tools from request bodies, so that agents cannot
  reach the internet around the egress allow-list.

The broker is security-critical, dynamically typed and unverified.
`scripts/broker-login.py` sits beside it.

**To close:** port the broker to Soma. Soma has `Host.v`, `HostSpec.v` and
`Crypto.v`. Then prove token→route binding and tool scrubbing.

### 5. Adjacent Python in the trust path

- **Pantheon's `scripts/inbox-http.py`** is the endpoint VMs reach for
  market bids. It lives outside this repo.
- **Payload fetchers.** `scripts/jj-payload.py`, `pi-payload.py`,
  `opencode-payload.py`, `prime-payload.py` and `fetch-pi-runtime.py` pin
  hashes. The Codex, Claude Code, Grok and Muse binaries are placed into
  `payloads/dl/` by hand, without pinning.

### Python that is not critical

- **Test harnesses and oracles**, such as `test/*.py`, `soma/test-*.py` and
  `unikernel/lx/test/*.py`. The faithfulness evidence depends on them, but
  they are tests.
- **Prime Agent's in-guest Python REPL.** It belongs to the agent payload,
  not to kykeon.

## Pantheon (separate repository)

Pantheon (`~/rococompute/pantheon`, at `a28a448`) is the market that
kykeon agents bid into. It is about 18.7k lines of Soma, with 368 theorems
and no `Admitted`. Its core state machines rest on the gradual `Any` type.

### 1. Market and agent state are untyped dictionaries

`core/util.soma` defines `obj : Type := list (string * Any)`, with
`getf : obj -> string -> Any` and `setf : obj -> string -> Any -> obj`.
Its own comment says that "a wrong field is a run-time error, not a static
one". The state held this way includes:

- **Market** (`new_market`, `core/market.soma:353-371`): about 50 fields,
  including `leader`, `term`, `history`, `bids`, `pending`, `nonces`,
  `keys`, `chain`, `leader_entries`, the merge votes and terminals,
  `finish_votes`, `finished` and `verdicts`. These are the consensus-critical
  parts of the market.
- **Agent** (`core/agent.soma:51-63`): about 25 fields, including `deny`,
  `inflight`, `queue`, `attempts`, `reqs`, `done_marks` and `merge_seen`.

Every accessor is an implicit cast out of `Any`, for example
`inflight (a : obj) : nat := getf a "inflight"`. The `.soma` sources contain
66 `getf` and 198 `setf` uses across 23 files. A missing key yields
`unk`, and a mistyped field raises `Gradual_rt.Cast_error` at the point of
use.

**Consequences:**

- **Type checking cannot catch a mistyped market field.** Neither can
  extraction. The error appears only when a node reads the field.
- **Cast failures can crash nodes.** For example, `runtime/node.soma:168`
  matches `["agent", k, v] => set_agent n k (v : Any)`. It stores a string
  under any agent key from setup input. Setup could therefore set
  `inflight` or `queue` to a string, and the next read would raise
  `Cast_error` in the node.
- **The proofs mostly avoid the state.** Pure functions over `nat`, bool
  lists and vote lists carry the general market theorems: quorum
  intersection, approved/rejected exclusivity, draw windows and holding
  back. For whole-state behavior, `core/market.exp` relies on 32 `Example`s
  evaluated on hand-built objects, plus field-frame lemmas like
  `getf_setf_other`. No theorem says the market state stays well-typed, or
  that a field always holds the type its accessor expects.
- **The logic is weaker wherever `Any` appears.** GCIC^G gives up
  normalization, so `Any` admits a non-terminating `omega : Any`. Soma is
  conservative over CIC only on terms that avoid `?`, which the market state
  does not.

**To close:** replace `obj` with Soma records, `Record market := { ... }`
and `Record agent := { ... }`, typed per field. Turn `getf`/`setf` into
projections and record updates, and make setup commands parse into typed
values or reject the input. Then state invariants over the typed state, such
as one leader per term, nonces only increasing, and `finished` meaning every
roster member voted. `core/consensus.exp` (82 theorems) and
`runtime/node.exp` (72) already avoid `getf`/`setf`. They show the pattern.

### 2. The market rewards `Any` in bids

The bid prompts present untyped code as acceptable:

- `prompts/patch.soma`: "plain code with loose types (Any) and no theorems
  is a fine bid".
- `prompts/draft.soma` says proofs can improve a bid "without being
  required".
- `prompts/pick.soma` only weighs "how much of its code is typed precisely
  rather than Any".

Agents working on kykeon or Pantheon through the market are thus told that
`Any` is fine. That pulls against the goal.

**To close:** let the operator's policy reject new `Any` in verified areas,
such as kernel, consensus and market state, and say so in the prompts.

### 3. Pantheon's critical Python

- **`deploy/ci-command.py`** (299 lines) builds the CI command that judges
  bids. It rejects new assumption declarations and escape hatches. Its
  docstring calls this "a lexical guard, not a semantic audit". It is the
  market's proof gate, and it is Python.
- **`scripts/inbox-http.py`** (308 lines) is the inbox HTTP API that
  kykeon VMs reach, through `pantheon-inbox` in the guest.
- **Not critical:** `integrations/cmux/events.py` and
  `integrations/c11/plan-html.py` are UI, and `test/*.py` are tests.

**To close:** have CI ask Soma for each product's assumption set, as the
kykeon gate should (Python gap 1), instead of scanning tokens. Port
`inbox-http.py` to Soma.

## Documentation drift

`README.md` is out of date:

- Its introduction says "the remaining personality is still OCaml".
- Its Layout section describes `mem.ml` as a native adapter.

## Suggested order

1. Move the gate and build graph into Soma, then delete
   `generate-allocator.py`, the renderers and the audits.
2. Give `Native.program` a semantics, and name native laws as tracked axioms.
3. Type the cross-module imports to remove the `Obj.magic` bridges.
4. Run the guest at EL0.
5. Build the checked-arithmetic library, then write specifications for the
   security slice and prove against them.
6. Port the broker to Soma.
7. Report trace equations separately from invariants, and require an
   invariant in every module.
8. In Pantheon:
   - replace `obj = list (string * Any)` with typed market and agent records;
   - stop rewarding `Any` in bid prompts;
   - move CI's assumption check and `inbox-http.py` into Soma.
