# Checkpoint status

The source branches and content-addressed generated snapshots in this handoff are independent of the Mini's build caches.

| Checkpoint | Validation at handoff |
| --- | --- |
| Kykeon `923d53d0` | Published. Full Linux host suites, native and bytecode. Production Lx/outer typechecked. 304 receipts independently reproduced. |
| Kykeon `5b97e5a0` | Published and verified at GitHub on `soma-rewrite`. Standalone production Lx/outer, full host build and native/bytecode suites passed. All 305 receipts independently reproduced. 798 handwritten lines remain. |
| Kykeon combined checkpoint `5673419a` | Generated archive audited. Its full combined compiler/behavior run is pending. |
| Soma `dc5ec9f5` | Stable published compiler on `gradual`. |
| Soma candidate `1ce721396` | Published as handoff ref. Release install, typed recursion native/bytecode and existing native effects passed. Stable `gradual` still points to dc5ec9f5. |
| Shell mutual-entry donor `fe3765b` | Native and bytecode interpreter, command envelope and compat suites passed, plus real production interfaces. The combined 5673419a integration must be checked separately. |
| `shell-lexical-entry`, `kernel-socket-addresses`, `kernel-stderr-report`, `kernel-log-source` | Focused native/byte comparisons and real production interfaces passed. The first three are in 5673419a. |
| `kernel-root-base` | Standalone extraction passed. Host fake library initially compiled bindings for real Guest.get/set. Its draft excludes those bindings from the fake library. Corrected gate is pending. |
| `kernel-memory-root` | Both strict extractions passed. Host replay hit the old `let ensure_hvm p =` boundary in `extract-high-bindings.py`. Update that observed fixture to use the checked native provider and rerun both modes. |
| `kernel-descriptor-setup`, `kernel-network-wiring`, `kernel-program-adapters` | Strict extraction passed. Host/real production gates for the saved checkpoints remain pending. |
| `kernel-guest-services` | Exact frozen native/byte baseline passed. Extraction and actual checked tests remain pending. |
| `shell-command-routing` | Extraction and proofs passed. Host gate initially reached a missing bytecode target. Draft enables both modes and updates the extracted envelope fixture. Rerun. |
| `shell-parsed-providers` | Both standalones extracted. Existing proof digests recanonicalized. Retain the exact older receipts and move new wiring to an independent checked companion. |
| `shell-script-runners` | Strict extraction with Soma candidate passed. Both actual host modes remain pending. |

Completed source work is preserved in the branch manifest. Queued focus retries were canceled before they started. The final full release gate finished, published, and replayed independently. No migration builds remain active and no repository visibility changed.
