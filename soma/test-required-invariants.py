#!/usr/bin/env python3
"""Deleting a required invariant must block publication of generated products."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]
CASES = {
    "allocator": ("invalid_reservation_has_no_plan",),
    "kernel_lifecycle": (
        "futex_scan_history_exists",
        "futex_scan_history_is_prefix",
        "futex_scan_history_has_action_execution",
        "actual_finite_futex_scan_has_history",
        "futex_scan_preserves_waiter_accounting",
        "futex_scan_never_wakes_more_entries_than_present",
        "futex_table_keeps_original_survivor_order",
        "actual_futex_scan_conserves_waiters",
    ),
    "kernel_mapping": ("mmap_requires_valid_rounded_length",),
    "kernel_descriptor": ("descriptor_scan_preserves_free_boundary",),
    "boot_policy": ("restricted_egress_monotone",),
    "kernel_transport": ("denied_datagram_never_reaches_send",),
    "workspace_protocol": (
        "source_workspace_path_is_clean",
        "accepted_workspace_path_is_clean", "decoded_number_respects_frame_limit",
        "decoder_start_respects_field_limit", "decoder_runs_count_fields", "nonempty_decoder_run_cannot_cycle",
        "accepted_entries_have_validated_paths_modes_and_file_sizes", "accepted_entries_have_unique_paths",
    ),
    "pinbox_bid": (
        "successful_bid_checks_every_selected_path", "successful_bid_visits_pending_paths_in_order",
        "completed_execution_validates_pending_paths", "actual_finite_success_has_bid_history",
        "successful_bid_has_actual_finite_execution",
    ),
    "vfs_path": (
        "normalized_components_are_clean", "normalization_preserves_clean_components",
        "component_normalization_is_idempotent", "component_normalization_never_grows",
    ),
    "kernel_network": ("tcp_connect_requires_authorization",),
    "kernel_syscall": ("unlisted_syscall_is_unknown",),
    "kernel_syscall_dispatch": ("unlisted_dispatch_has_no_argument_or_handler_effect",),
    "kernel_signal": ("selected_pending_signal_is_deliverable",),
}


def main():
    configured = os.environ.get("SOMA", str(ROOT.parent / "soma/_build/install/default/bin/soma"))
    compiler = shutil.which(configured) or configured
    extracts = tomllib.loads((ROOT / "kykeon.build.toml").read_text())["build"]["extract"]
    source_files = [p for p in (ROOT / "soma").iterdir()
                    if p.is_file() and p.suffix in {".soma", ".exp", ".ext", ".definition", ".toml", ".c", ".h"}]
    with tempfile.TemporaryDirectory(prefix="kykeon-invariant-gate-") as temporary:
        for module, theorem in ((module, theorem) for module, theorems in CASES.items() for theorem in theorems):
            root = Path(temporary) / (module + "-" + theorem)
            source = root / "soma"
            output = root / "output"
            source.mkdir(parents=True)
            output.mkdir()
            (root / "build").mkdir()
            for path in source_files:
                shutil.copyfile(path, source / path.name)
            proof = source / (module + ".exp")
            text = proof.read_text()
            count = len(re.findall(r"\bTheorem " + theorem + r"\b", text))
            assert count == 1, (module, theorem, count)
            # Keep dependent lemmas valid, isolating the named publication gate
            # rather than succeeding because a later proof no longer compiles.
            proof.write_text(re.sub(r"\b" + theorem + r"\b", "removed_invariant", text))
            for name in ("prog.ml", "prog.mli", "uint63.ml"):
                (output / name).write_bytes(b"previously checked product\n")
            before = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in output.iterdir()}
            environment = dict(os.environ)
            environment.update(SOMA_REQUIRE_VERIFICATION="1", SOMA_SOURCE_ONLY_OCAML="1")
            options = extracts["extract_" + module]
            if "bindings" in options:
                environment["SOMA_OCAML_BINDINGS_MODULE"] = options["bindings"]
            result = subprocess.run([compiler, "extract", module + ".soma", *options.get("options", []),
                                     "-o", str(output)], cwd=source, env=environment, text=True, capture_output=True)
            assert result.returncode != 0, module + " accepted a deleted invariant"
            assert "required invariant " + module + "." + theorem + " is missing" in result.stderr, result.stderr
            after = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in output.iterdir()}
            assert before == after, module + " published unchecked products"
            print("PASS:", module, "rejects deleted", theorem, "before publication", flush=True)


if __name__ == "__main__":
    main()
