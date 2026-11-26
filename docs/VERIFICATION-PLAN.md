# Verification plan for the Soma application code

This is a list of places where theorems or proofs would improve confidence in
the Soma code that defines the kykeon agent unikernel (`soma/*.soma`). It was
written against `main` at 191d554 on 2026-11-25. The C stubs (`lx_stubs.c`,
`machine_adapter.c`) and the OCaml tests are out of scope.

Every item names a file, the definition involved, and the theorem to add. Two
items (A1 and A2) include an arithmetic counterexample that you can reproduce
with the Python snippet at the end. Neither has been run in a guest.

## What the proofs give you, given the threat model

`docs/DESIGN.md` ("Security model, honestly") says the hypervisor is the
isolation boundary. The agent binary runs at EL1 and could write unikernel
memory. So a theorem about in-VM policy does not stop a malicious agent. What
theorems inside the unikernel can buy is:

- **Defense in depth for a cooperating agent.** Egress is checked at
  `connect`/`sendto` in the unikernel, and again by `solo5-vmnet --allow` on
  the host.
- **Correct handling of data that crosses the VM boundary**, such as workspace
  frames and pinbox bids.
- **Linux ABI fidelity.** This is what decides whether node, python, git and
  the agent CLIs behave as they do on Linux.
- **Robustness.** Malformed input should produce an errno, never an OCaml
  exception or an endless loop.

## Current state

| Measure | Value |
|---|---|
| Theorems in `.exp` files | 2,947, all `Qed`, no `Admitted` |
| Trusted assumptions | Rocq's `PrimInt63.int` and `Sint63Axioms.leb_spec` only |
| Theorems whose proof is only `intros; reflexivity` | 1,862 (63%) |
| Closed concrete examples (unit tests as theorems) | 339 |
| Proofs of 4 or more tactics | about 250 |
| `.exp` files with no theorems | 98 |
| Modules where the gate requires named properties | effectively only `allocator` (7) |

Real proofs (4+ tactics) per area, against lines of Soma:

| Area | Soma lines | Theorems | Real proofs |
|---|---:|---:|---:|
| kernel | 13,663 | 662 | 22 |
| shell | 13,027 | 954 | 69 |
| textutil | 4,060 | 301 | 38 |
| boot | 1,878 | 112 | 7 |
| elf | 891 | 40 | 0 |
| vfs | 820 | 65 | 4 |
| guest | 435 | 27 | 0 |

Most theorems restate one step of a definition, for example
`drop_unmaps_before_recycling : drop_frame … = Memory_unmap … (…)`. They pin
the order of operations, which helps keep byte-identical output across
refactors. They say nothing about what holds after a sequence of operations,
or about all inputs.

## Structural improvements (apply everywhere)

### S1. Make the gate require properties per module

`soma/generate-allocator.py` (`MODULES`) gives almost every module an empty
required set, or only a `*_marker_is_canonical` property. Deleting a
theorem from an `.exp` file therefore passes the gate.

**Change:** give each module at least one required invariant, chosen from the
list below. Have the gate fail if the module's required set is empty.

### S2. Separate trace theorems from invariants

Adopt a convention: one-step unfoldings go under a `(** Trace *)` heading, and
each module has a `(** Invariants *)` section with quantified properties.
Have the gate count invariants per module and print the count in the receipt
at `build/soma-<module>.json`.

### S3. Move decisions out of natives, or state their laws

Several security- or ABI-relevant decisions live in native callbacks, so no
Soma theorem can reach them:

| Decision | Where it's delegated | Native |
|---|---|---|
| Lowest free fd | `kernel_descriptor.soma:93` (`install`) | `Descriptor_scan` |
| Egress address match | `boot_policy.soma:92` (`egress_intrinsics`) | `parse_address`, `prefix_contains` |
| Workspace path components | `workspace_protocol.soma:66` | `Path_split`, `Path_contains_nul` |
| Guest page translation | `guest_memory.soma:21` | `native_page`, `native_cow_lo/hi` |

**Options:**
- Port the decision into Soma; lowest free fd and path splitting are both
  small.
- Or declare the native's law as a named axiom, for example
  `concat "/" (split p) = p /\ Forall (fun c => ~ In "/" c) (split p)`. Add it
  to the gate's trusted assumptions so the audit lists exactly which laws each
  proof depends on, as `Sint63Axioms.leb_spec` is today.

### S4. Typed interfaces between first-party modules

2,084 of the 4,368 `OCaml Native External` bindings refer to other kykeon
modules by string name. The generated code bridges the types with `Obj.magic`.

**Consequences:**
- Rocq checks each module in isolation.
- No theorem can state that, for example, `kernel_network` actually uses
  `boot_policy.egress_allowed`.
- A wrong native signature isn't caught by OCaml either.

**Long-term fix:** import the Soma module, or bind against a Soma `Module
Type`, instead of a string. Until then, keep a property that spans modules
inside one module, or state it as an explicit assumption.

### S5. Checked word arithmetic

Nearly every module defines `add := PrimInt63.add` (wrapping) and
`le := PrimInt63.lesb` (signed). Items A1, A2 and A7 below come from this.

**Change:** provide a shared library in Soma with:
- `add_checked : int -> int -> option int`;
- `round_up_checked`;
- a `range` record with an invariant (`0 <= start`, `start <= start + len`,
  no wrap);
- lemmas linking `PrimInt63` operations to `Z` when no overflow occurs.

Then prove that each syscall entry point bounds its inputs before doing
arithmetic.

### S6. Progress measures for interpreters driven by guest input

Many modules use "explicit unbounded steps" (`Native.Loop`), for example
`kernel_wait.soma:302`, the regex/sed/search runtimes, and the shell parser.

**Change:** give each a measure and a theorem that each step strictly
decreases it, or that each step consumes input. A few such lemmas already
exist (`words_more_advances`, `split_more_advances` in `boot_policy.exp`).
That shows the pattern; extend it to the kernel loops.

## Concrete targets (ranked)

### A1. Allocator range overflow: `allocator.soma:78` (`reserve_at`)

```coq
Definition reserve_at lo hi addr size xs :=
  let stop := round_up (add addr size) in
  let addr := round_down addr in
  if within lo hi addr stop then ... else None.
Definition within lo hi addr stop := negb (lt addr lo || lt hi stop).
```

**The bug:** `within` never checks that `stop >= addr`. With
`lo = 0x1000`, `hi = 0x4000_0000`, `addr = 0x2000` and `size = 2^62 - 1`,
`add addr size` wraps, so `stop` is negative and `within` returns `true`.
`cut addr stop xs` then takes nothing, and `reserve_at` returns `Some`: the
reservation "succeeds" without reserving anything.

**The existing required property doesn't catch it.**
`outside_reservation_rejected` only restates the `else` branch of the
definition.

**Theorem to add, and make required:**
```coq
Theorem reservation_inside_bounds : forall lo hi addr size xs out zeros,
  reserve_at lo hi addr size xs = Some (out, zeros) ->
  le lo (round_down addr) = true /\
  le (round_down addr) (round_up (add addr size)) = true /\
  le (round_up (add addr size)) hi = true.
```
It is false today. The fix is to reject a negative `size` and a wrapped `stop`.
Add a companion theorem that reservations never overlap after any sequence of
`reserve_at`, `allocation` and `release`, and that free plus reserved stays
constant.

### A2. Wrapping in the `mmap`/`mremap`/`brk` calls: `kernel_mapping.soma`

- **`map_up` (line 9) wraps.** For example,
  `map_up 0x3fff_ffff_ffff_f001 = min_int`.
- **`mmap` (line 92) rejects `length <= 0` only before rounding.** A huge
  positive length therefore becomes a negative `rounded` and reaches
  `low_mapping` (line 77). Under `MAP_FIXED`, that issues
  `Mapping_reserve address rounded`.
- **Possible chain into A1.** If the provider's `reserve` is the allocator's
  `reserve_at`, the call succeeds without reserving and `Mapping_add` records
  a range with negative length. The provider wiring goes through a string
  binding (see S4) that I didn't trace.
- **Same pattern elsewhere:**
  - `add address rounded` in the upper-memory bounds check (line 104);
  - `add old old_length` in `mremap` (line 118);
  - `munmap` (line 131) doesn't validate `length`.

**Theorems:**
- `mmap` returns a non-negative address only when `rounded >= length` and
  `[address, address + rounded)` lies inside the low region or
  `[high_base, high_top)`.
- After any sequence of `mmap`/`munmap`/`mremap`/`brk`, `map_ranges` is
  sorted, page-aligned and free of overlaps.
- `brk` keeps `break_lower <= break_current <= break_upper`.

**A Linux behaviour to pin down:** `munmap` of a range inside a shared
mapping returns 0 without unmapping (line 131). A theorem would record this
as intended, or expose it as a bug.

### A3. Egress enforcement: `boot_policy.soma:106`, `kernel_network.soma:137`, `kernel_transport.soma:42`

`docs/DESIGN.md` ("Where Soma could help") already asks for "every connect
target is the broker". Today there are two egress theorems, both covering the
unrestricted and empty-rules cases.

**Theorems:**
- **Soundness of the decision:**
  `egress_allowed net false rules a p = true -> exists r, In r rules /\
  prefix_contains net a' (fst r) = true /\ port_ok (snd r) p`, where `a'` is
  the parsed address. This needs the law for `prefix_contains` from S3.
- **Complete enforcement in each module:**
  - In `connect_socket`, `begin_connection` is reached only in the
    `allowed = true` branch, and a denial returns `-EACCES` (13) without
    touching the socket.
  - In `datagram_send`, `Transport_send` is reached only when allowed.
  - Every other path that opens network effects goes through one of these
    two. List the constructors that create flows and prove each sits under an
    allowed check.
- **Fail-open is explicit:** `egress_policy_with` treats an empty entry list
  as unrestricted (line 203). State this as a theorem so that changing it is
  a visible decision. Better, require the boot path to reject an empty list
  when not run in a development mode.
- **Malformed rules fail closed.** A rule whose address or port doesn't parse
  admits nothing. Today `text_integer` on a malformed port yields some
  integer; prove that the result can't match a real port, or reject the rule.

### A4. Workspace and pinbox paths: `workspace_protocol.soma:65`, `pinbox_bid.soma`

Validation of workspace paths is covered only by examples
(`dot_component_is_invalid`, and so on). The limit theorems
(`historical_frame_limit = 67108864`) restate constants.

**Theorems:**
- **Accepted paths are clean.** For every accepted path: it is non-empty, has
  no NUL, and every component is non-empty and not `.` or `..`. It is not
  absolute, which follows from the leading empty component when combined with
  the `Path_split` law from S3.
- **Limits are enforced.** The decoder never accepts a frame above
  `frame_limit`, more than `entry_limit` entries, a file above `file_limit`,
  or a total above `total_limit`. State each as a property of the decoder
  over all inputs, not as a constant equation.
- **Decoding round-trips.** For valid entries, decode after encode is the
  identity. Encoding is in `workspace_snapshot`, decoding in
  `workspace_protocol`.
- **pinbox:** every path that appears in an emitted bid diff passed the same
  validation. `rejected_path_skips_contents` covers one step of this.

### A5. VFS path normalization and resolution: `vfs_path.soma:19-25, 64, 171`

The current theorems are examples such as `["..";".."]` normalizing to `/`.

**Theorems:**
- **Normalized paths are canonical.** For every `cwd` and path,
  `normalize cwd path` starts with `/` and contains no empty, `.` or `..`
  component.
- **Normalization is idempotent.**
- **Resolution stays inside the root.** `resolve` never yields a node outside
  the root, and `..` at the root stays at the root.
- **Symlink resolution terminates.** Each symlink consumes one unit of
  `depth`, and running out returns ELOOP (40).

### A6. File descriptors and object lifetime: `kernel_descriptor.soma`

**Theorems:**
- **Lowest free number.** `install minimum` returns the lowest free number
  `>= minimum`. This needs `Descriptor_scan` moved into Soma (S3).
- **Reference counts.** `open_object` (line 97) increments the count, `close`
  decrements it, and an object is released exactly when its count reaches 0.
  Pipe read/write counts reach 0 exactly when the last end closes; EOF and
  EPIPE depend on this.
- **`dup2` and `dup3` (`duplicate_to`, line 124).** `dup2(fd, fd)` is a no-op
  that returns `fd`. The new descriptor has `FD_CLOEXEC` cleared, except for
  `dup3` with `O_CLOEXEC`.
- **`exec`** closes exactly the descriptors marked cloexec.

### A7. ELF header and segment validation: `elf_header.soma:52`, `elf_segments.soma`, `elf_load.soma`

**The issue:** `required := add offset (mul count stride)` with signed `le`.
A large `e_phoff` or `e_phnum * e_phentsize` can wrap and pass the
`le required length` check. Malformed input then reaches native `String.sub`
with a bad offset and raises an OCaml exception instead of returning
ENOEXEC. The agent's own binary is the input, so this is a robustness issue,
not an isolation one.

**Theorems:**
- **Accepted headers are in bounds.** An accepted header has
  `0 <= offset` and `offset + count * stride <= length`, computed without
  wrapping.
- **Every PT_LOAD segment is well-formed.** For each one:
  - `p_offset + p_filesz <= file size`;
  - `p_filesz <= p_memsz`;
  - it doesn't overlap any other PT_LOAD segment;
  - it lies below `high_base`.
- **Malformed input fails cleanly.** Every malformed input yields
  `Parse_fail` or `Resolved_fail`, and no native read is issued with an
  out-of-range offset.

### A8. Guest buffer traversal: `guest_memory.soma:21-60`

This matters for correctness, not isolation, because the agent already runs
at EL1. Every syscall that copies from or to the guest uses it.

**Theorems:**
- **Pieces partition the buffer.** `pieces beginning length` yields callbacks
  whose ranges partition `[beginning, beginning + length)` in order. No piece
  crosses a page boundary of a paged region, and their offsets sum to
  `length`.
- **`strlen` is bounded.** `strlen address maximum` issues reads only inside
  `[address, address + maximum)` and returns at most `maximum`.
- **`peek` and `poke` stay in bounds.** `peek` and `poke_sub` never pass
  `offset + count` beyond the buffer's length.

### A9. Syscall table and dispatch: `kernel_syscall.soma`, `kernel_syscall_dispatch.soma`

`tree_exactly_declared` is a good start.

**Theorems:**
- **Unknown numbers have no effect.** Every number not in `declared_entries`
  dispatches to `Sys_unknown` and returns ENOSYS with no other effect. Today
  this is proven only for 0 and negative numbers.
- **Argument reads match arity.** Each handler reads only the argument
  registers its declared arity allows. This generalizes
  `dispatch_compatibility_return_does_not_read_an_argument`.

### A10. Signals, wait and futex: `kernel_signal.soma`, `kernel_wait.soma`

**Theorems:**
- **Signal frames round-trip.** `sigreturn` after `deliver` restores the
  saved registers and signal mask.
- **Blocking is respected.** A blocked signal is never delivered.
  SIGKILL/SIGSTOP can't be blocked, ignored or caught.
- **futex.** `FUTEX_WAKE n` wakes at most `n` waiters. `FUTEX_WAIT` with a
  value mismatch returns EAGAIN without sleeping. A timed wait ends by
  deadline or wake, never both.
- **wait4/waitid.** A reaped child is never reported twice. `WNOHANG` never
  blocks.

### A11. Process lifecycle: `kernel_process*.soma`, `kernel_clone.soma`, `kernel_exec.soma`

**Theorems:**
- **Process IDs.** Thread-group membership and parent links stay acyclic, and
  a pid is unique among live processes.
- **`exec` resets signal state.** Handlers reset to default, except that
  ignored signals stay ignored. The pending set and mask are preserved.
- **`clone` validates flags.** Combinations Linux rejects (for example
  `CLONE_THREAD` without `CLONE_SIGHAND`) return EINVAL.

### A12. Shell, textutil, sed, regex and search (lower priority)

These already have most of the real proofs, and they run inside the guest's
own dummy shell.

**Next steps if wanted:**
- Prove the regex matcher against a small reference semantics.
- Prove `sort` stable and a permutation of its input.
- Prove sed range addresses match the POSIX definition.

## Suggested order

1. **S1 plus A1, A2 and A3.** These are small, security-adjacent, and A1/A2
   are likely real bugs.
2. **S3 (native laws).** This unlocks A3's soundness proof, A4 and A6.
3. **S5 (checked arithmetic).** Do it before tackling A7 and A8 broadly.
4. **A5 to A11,** one module per change, each adding a required property.
5. **S4 (typed interfaces between modules)** as the longer-term structural
   fix.

## Reproducing the numbers

Run these from the repo root.

```sh
# proof constructs
cat soma/*.exp | grep -o 'Qed\.' | wc -l
cat soma/*.exp | grep -o 'Admitted\.' | wc -l

# native bindings
cat soma/*.definition soma/*.soma | grep -c 'OCaml Native External'
```

Arithmetic counterexamples for A1 and A2 (signed `PrimInt63` semantics):

```python
M = 1 << 63
signed = lambda v: v - M if v >= 1 << 62 else v
round_up = lambda v: ((v + 4095) % M) & ((M - 1) ^ 4095)
# A2: map_up wraps
print(signed(round_up(0x3fff_ffff_ffff_f001)))       # -4611686018427387904
# A1: reserve_at's `within` accepts a wrapped stop
lo, hi, addr, size = 0x1000, 0x4000_0000, 0x2000, (1 << 62) - 1
stop = signed(round_up((addr + size) % M))
print(stop, not (addr < lo or hi < stop))           # negative, True
```
