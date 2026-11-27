# Network canonical include ownership

`net_state.soma` now declares `OCaml Native Canonical Include main From
net_state_native.t`. Soma emits the complete canonical schema include and
suppresses the original extracted `t` alias. Python authenticates the whole
fresh implementation, interface, schema artifact, Source and ABI identity;
it no longer formats an include or edits an OCaml type declaration.

The compiler publication prefixes the complete program, preserving the former
constructor/label visibility and initialization order. All canonical `flow`
and `t` fields, labels and nominal relationships remain public. No new runtime
unit, conversion, wrapper, logical axiom, adapter or native law is introduced.

Validation:

- Soma release `@install` build passed. Its canonical-include fixture passed
  in native and bytecode: complete before/after implementation/interface ASTs
  identical without omissions or normalizations; reciprocal full interfaces;
  canonical record/variant constructors and live mutable identity; unrestricted
  generic values; original objects/functions/promises; caller context, faults,
  cancellation and natural Weak retention/release. Exact initialization
  allocation matched at 66,411,408 native and 66,451,456 bytecode bytes per
  1,000 factory applications. Call allocation also matched.
- Wrong owner, unreachable/non-schema operands, duplicate schema includes and
  colliding extracted aliases were rejected. Source/program/schema/ABI hashes,
  owner semantic hashing, imported-entrypoint isolation and obsolete metadata
  cleanup passed. The existing record-view fixture passed in both backends.
- Actual Kykeon extraction passed the original
  `allow_destination_defaults_to_true` contract/witness fingerprints and
  assumption inventory unchanged. The complete `net.ml` and `net.mli` ASTs
  matched their pre-migration outputs exactly. Every other old product except
  the expected owner ABI manifest was byte-identical. A new authenticated
  `net_native_canonical_includes.manifest` records the publication.
- Complete old/new actual implementations and interfaces compiled with the
  host build's canonical schema modules and vendored Lwt. Reciprocal full
  module-interface applications passed.
- `soma/test-network-canonical-include.py`: eight real-extraction rejection
  cases passed for missing declaration and corrupted owner, Source, schema,
  implementation, interface, identity and ABI evidence. Prior products remained
  unchanged and no receipt was published on rejection.
- Host `kernel_network_storage_test`, `boot_network_test` and
  `kernel_network_test` passed in native and bytecode. This includes 50,000
  live-storage mutation checks, 12,752 boot networking cases and 176,545 network
  comparisons per backend, plus frozen lifetime, fault/context/cancellation,
  partial-application, borrowed-payload, promise-phase and exact allocation
  checks. Existing test oracles and assertions were unchanged.
- Production ownership audit passed: 378 receipts, 2,387 Source hashes, 5,867
  products and 3,055 local contracts; zero unowned nonblank production OCaml
  lines in the five tracked files and zero tracked adapters. This establishes
  receipt coverage, not Soma-only generation.

The measured active Python emission remainder is now 16 nonblank emitter-block
lines producing four OCaml declaration lines: Glob policy aliases and shell
catalog binding headers. Dormant bootstrap emitters and comment/banner ownership
remain outside this active-path count. The full Soma-only goal is incomplete.
No guest image build, install, restart or marketplace change was performed.
