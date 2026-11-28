# Trusted computing base

This inventory describes what Kykeon's checked Soma properties currently rely
on. A closed theorem is a property in Soma's logic, under its reported
assumptions. It does not verify extraction, native effects, libraries, the
machine boundary, or the host services listed here. The remaining work is in
[GAPS.md](../GAPS.md) and [the implementation tracker](VERIFICATION-GAPS-PROGRESS.md).

## Proof and compilation

| Component | Trusted responsibility | Current evidence and outstanding work |
|---|---|---|
| Soma kernel, elaboration and tactic infrastructure, derived from Rocq 9.3 | Check source terms, propositions and proofs | Native policy checking rejects gradual assumptions and disabled kernel checking flags. Conservativity of the static fragment and correctness of the implementation remain metatheoretic/implementation assumptions. |
| Native verification, hashing, imports, proof workers and cache implementation | Select source-owned obligations, collect transitive assumptions, join proof checks, retain correct input/proof identities | `vernac/somaVerification.ml`, `somaHash.ml`, `somaImport.ml` and `toplevel/ccompile.ml` in Soma; native positive/negative fixtures. A receipt is an audit record, not a proof of those implementations. |
| Soma OCaml extraction and Native binding/assembly backend | Preserve types, computation, object identity, genericity, initialization, effects and lifetime | Differential/native/bytecode tests provide evidence. Extraction and native implementations are not verified by the logical action-tree proofs. |
| Proof-carrying readonly string extraction | Erase bounds proofs only after checking the Source term; preserve checked byte/slice behavior and native natural-counter representation | `Native.checked_byte` and `checked_substring` have ordinary logical definitions with bounds premises, lowered by `toplevel/somaNative.ml` to `String.unsafe_get` and `String.sub`. Source scanners prove their bounds and logical agreement; compiler/runtime refinement and unchecked foreign callers remain outside those proofs. |
| Opt-in direct natural-case printing | Preserve Source branch bodies, one scrutinee evaluation, captures and custom-mapping behavior while removing eliminator-handler allocation | `Native.direct_nat_cases` is logically identity; `plugins/extraction/ocaml.ml` specializes only regular cases with the exact standard nat/int/constructor/eliminator mapping. Native/bytecode tests cover effects, nested/function results, name capture and alternate mappings. The printer transformation remains trusted compiler code. |
| Checked memory count word boundary | Decode the existing word representation and encode bounded binary integers faithfully | `Soma.CheckedWord` supplies a general logical bridge under inventoried existing Rocq primitive laws. The producer now requires actual decoded count/offset/endpoint bounds and conditional total correctness of `pieces_program` in the Native small-step model. Callback totality on bounded virtual slices is an explicit premise, not an established fact about the C/runtime callbacks. Initial span validation, physical mappings/buffers, intrinsic-function and compiler/runtime refinement, and the remaining loops remain open. |
| Typed Guest provider records | Preserve the checked producer record and its exact native representation | `guest_public_primitives` imports `guest_memory` records; Source constructs their fields and a required consumer theorem uses the actual producer step and numeric bound. Native record aliases make OCaml check the complete provider layout and field types. Implicit type parameters, physical identity, generics, faults, scope and natural Weak release have native/bytecode tests. Compiler/extraction refinement, remaining opaque Guest function links, primitive getter behavior and physical memory correctness remain trusted/open. |
| OCaml compiler, linker, runtime and ocaml-solo5 | Compile and execute extracted code, manage the heap and exceptions | The toolchain and linked runtime are trusted. Their exact identity must eventually be bound into each final image receipt. |
| Native project planner/publisher and Dune/Mirage configuration/linking | Build the intended complete products and image from the checked inputs | Production publication/audit use native graphs and whole-product hashes. Library and root image module selection are closed; legacy generator test dependencies and a complete linked-image inventory remain open. |

The explicitly permitted logical assumptions have the common prefix
`Corelib.Numbers.Cyclic.Int63`:

- `PrimInt63.int`;
- `Sint63Axioms.leb_spec` and `ltb_spec`;
- `Uint63Axioms.add_spec`, `sub_spec`, `eqb_correct`, `eqb_refl`, `leb_spec`,
  `lor_spec`, `lsl_spec`, `lsr_spec`, `ltb_spec` and `of_to_Z`.

The complete 13-name set is declared in `guest_memory` and its two typed
importers, because verification checks imported project proofs as well. Other
source policies retain their own subsets. Native receipts list each proof's
actual assumptions separately from the union used by all checked definitions;
the prior Guest proofs still use only their original word-type assumption.
These are existing Rocq primitive specifications, not newly declared axioms or
proofs of extraction/runtime implementations. A Native binding's logical token
does not itself prove its external behavior.

The semantic/word proof-library audits also expose the existing kernel
primitives `PrimInt63.sub`, `ltb`, `eqb`, `land`, `lor`, `lsl` and `lsr`, alongside
the `int` type. These implementations are part of the kernel primitive TCB;
their names are explicitly inventoried in Soma's contract-assumption fixture.
The newer `CheckedWord` bridge also uses native addition, multiplication and
signed/unsigned comparisons and their explicitly inventoried specifications.
Its exact per-theorem sets are versioned in Soma's
`test-suite/misc/soma_checked_word.assumptions.json`. The primitive function
inventory is separate from the source gate's logical-assumption classification.

## Runtime and machine boundary

| Component | Trusted responsibility |
|---|---|
| Lwt | Scheduling, callbacks, promises and exception propagation |
| Mirage tcpip, arp/charrua, network devices and related protocol libraries | Packet handling, addressing, network transport and the behavior below checked egress decisions |
| Egress configuration native primitives | `Stdlib.int_of_string` retains the existing signed-port syntax, values and errors; `Ipaddr.Parse_error` constructs the existing exception and retains its payload. `boot_egress.soma` now owns IPv4 parsing, colon/slash scans and CIDR membership. Query proofs use the existing kernel word-equality primitive explicitly. Configuration primitive behavior, exception identity, compiler/extraction refinement and the link from policy to packet transport remain trusted/tested boundaries. |
| Re | Regular-expression compilation and matching used by native bindings |
| Digestif, mirage-crypto and RNG libraries, certificates/TLS dependencies | Hashes, cryptography, entropy and authenticated provider transport |
| Other linked/vendored OCaml libraries | Every library in `unikernel/dune.build`, the generated Mirage graph and `unikernel/duniverse`; the named libraries above are not an exhaustive package lock |
| `unikernel/lx/lx_stubs.c` | Guest contexts, exception/trap machinery, page tables, raw access and transfers into/out of guest execution |
| `soma/machine_adapter.c` and its foreign interface | Machine operations used by the separate executable-boundary Soma fixture |
| solo5 bindings and hvt tender | Guest memory/device interfaces, vCPU setup, host exit handling and virtual interrupts |
| macOS Hypervisor.framework, the host kernel and Apple silicon | The underlying virtualization, memory protection, timers and hardware execution |

At this review baseline the guest runs at EL1 and can modify personality memory
and system registers. Guest/agent binaries therefore remain trusted for
cooperating execution; isolation against a malicious guest has **not** been
established. Moving them outside the security TCB requires the EL0,
privileged-only mapping, lower-EL trap and timer work in verification gap 7.

## Host and distribution boundary

The provider broker and its login/refresh path hold credentials, bind tokens to
routes and scrub server-side tools. They are trusted host code; their current
Python implementation remains to be replaced and proved. Pantheon's inbox HTTP
service, CI admission and gradual market/agent state, and Agora's provisioning,
workspace/checkpoint transport and lifecycle controller are also trusted for the
end-to-end marketplace operation. Kykeon's own theorem receipts do not verify
these separate programs.

Payload acquisition/staging, the package overlay, build tools and local
filesystem are supply-chain inputs. Some payloads are hash-pinned; manually
provisioned Codex, Claude, Grok and Muse binaries are not yet uniformly pinned.
Pinned bytes establish identity, not correctness. The final machine-readable
inventory must include the actual linked package closure and payload hashes,
rather than infer them from the installed package list.

## Observed development baseline, 2026-11-27

These values were read locally while implementing the native gate. They are a
review snapshot, not a lock or an image attestation:

- Soma native gate commit: `d3fa75e7d8` on `verification-gaps`.
- solo5-mac checkout: `46db5672beba23a8396263ac344439b470a53c76`.
- Kykeon switch: OCaml `5.5.2`, ocaml-solo5 `1.3.4+hvf.2`, solo5
  `0.13.0+hvf.4`, Mirage `4.11.2+hvf.2`, Lwt `6.1.2`, Re `1.14.0`,
  Digestif `1.4.1`, mirage-crypto and mirage-crypto-rng `2.4.1+hvf.4`.
  The vendored image dependency closure can differ from the installed switch.
- Host: macOS `26.6.1`, build `25G76`.
- `lx_stubs.c`: 633 lines, SHA-256
  `f0d934b71f47484df796b0ebe9e70e89996b24171cdc8f0b02d3842788edf2ae`.
- `machine_adapter.c`: 153 lines, SHA-256
  `6902df8ed2debbdeba879b5ebba69c08fd98f69dfddb1269b26ac11b87fbf087`.

Binding a complete versioned inventory into native build/image receipts remains
open. This document alone does not close verification gap 8.


The root image's versioned `unikernel/dune.build` selects the native boot module
inventory plus Mirage's generated `Main`. Mirage's configuration entry point
and generated platform code remain external trusted build inputs; their hashes,
the versioned image rules, full linked library/toolchain closure and final
image still need binding into a native image receipt. Closing module selection
alone does not close this inventory requirement.
