#!/usr/bin/env python3
"""Check a Soma policy/.exp, audit assumptions and extract native code.

Soma supplies complete checked implementation artifacts. Only publish whole
compiler products or authenticated compositions after checking Source/proofs.
"""
import argparse
import fcntl
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import shlex
import subprocess
import tempfile
import tomllib

_origin_spec = importlib.util.spec_from_file_location('kykeon_artifact_origin', Path(__file__).with_name('artifact_origin.py'))
artifact_origin = importlib.util.module_from_spec(_origin_spec)
_origin_spec.loader.exec_module(artifact_origin)

ROOT = Path(__file__).resolve().parents[1]
TRUSTED_ASSUMPTIONS = {
    "Corelib.Numbers.Cyclic.Int63.PrimInt63.int",
    "Corelib.Numbers.Cyclic.Int63.Sint63Axioms.leb_spec",
}
REQUIRED_PROPERTIES = {
    "zero_plan_only_dirty", "reserve_only_zeroes_dirty", "outside_reservation_rejected",
    "coalescing_preserves_memory_class", "cut_keeps_ranges_sorted", "nonpositive_release_unchanged",
    "native_zero_has_dirty_source", "reservation_checks_request", "reservation_inside_bounds",
    "reservation_nonnegative_size", "reservation_arithmetic_monotone", "reservation_signed_bounds",
    "invalid_reservation_has_no_plan", "wrapped_reservation_rejected", "rounding_overflow_rejected",
}
# Explicit classification keeps quantified invariants distinct from trace
# equations and concrete regressions. Adopt this per module as proofs land;
# legacy modules are not silently reclassified as fully verified.
INVARIANT_PROPERTIES = {
    "allocator": {
        "reservation_checks_request", "reservation_inside_bounds", "reservation_nonnegative_size",
        "reservation_arithmetic_monotone", "reservation_signed_bounds", "invalid_reservation_has_no_plan",
    },
    "kernel_lifecycle": {
        "futex_scan_history_exists",
        "futex_scan_history_is_prefix",
        "futex_scan_history_has_action_execution",
        "actual_finite_futex_scan_has_history",
        "futex_scan_preserves_waiter_accounting",
        "futex_scan_never_wakes_more_entries_than_present",
        "futex_table_keeps_original_survivor_order",
        "actual_futex_scan_conserves_waiters",
    },
    "kernel_mapping": {"wrapped_mmap_has_no_effect", "mmap_requires_valid_rounded_length"},
    "boot_policy": {
        "restricted_egress_exactly_matching_rule", "malformed_egress_address_denied",
        "restricted_egress_monotone", "empty_egress_policy_is_unrestricted",
    },
    "kernel_transport": {"datagram_send_requires_authorization", "denied_datagram_never_reaches_send"},
    "workspace_protocol": {
        "accepted_workspace_path_is_clean", "decoded_number_respects_frame_limit",
        "decoder_start_respects_field_limit", "decoder_runs_count_fields", "nonempty_decoder_run_cannot_cycle",
        "accepted_entries_have_validated_paths_modes_and_file_sizes", "accepted_entries_have_unique_paths",
    },
    "pinbox_bid": {
        "successful_bid_checks_every_selected_path", "successful_bid_visits_pending_paths_in_order",
        "completed_execution_validates_pending_paths", "actual_finite_success_has_bid_history",
        "successful_bid_has_actual_finite_execution",
    },
    "vfs_path": {
        "normalized_components_are_clean", "normalization_preserves_clean_components",
        "component_normalization_is_idempotent", "component_normalization_never_grows",
    },
    "kernel_network": {
        "tcp_connect_requires_authorization", "denied_tcp_connect_never_reaches_connection",
        "denied_tcp_connect_only_logs_and_returns_eacces",
    },
    "kernel_syscall": {"unlisted_syscall_is_unknown", "unknown_syscall_ignores_arguments"},
    "kernel_syscall_dispatch": {"unlisted_dispatch_has_no_argument_or_handler_effect"},
    "kernel_signal": {
        "blocked_pending_prefix_is_skipped_for_selection", "all_blocked_pending_has_no_effect",
        "selected_pending_signal_is_deliverable", "sigkill_cannot_be_masked",
    },
}
NATIVE_LAYOUTS = {
    "kernel_image_provider": ("kernel_image_storage_native.fimg", "Layout"),
    "workspace_public_runtime": ("workspace_public_primitives.t", "Layout"),
    "elf_layout": ("elf_layout_native.image", "Layout"),
    "guest_layout": ("guest_layout_native.space", "Layout"),
    'kernel_proc_layout': ('kernel_proc_layout_native.proc', 'Layout'),
    'shell_io': ('shell_io_native.channel', 'Layout'),
    'vfs_storage': ('vfs_storage_native.data', 'Storage'),
    'kernel_objects': ('kernel_objects_native.pipe', 'Layout'),
}
MODULES = {
    "glob_public_types": ("glob_public_types", {"policy_alias_marker_is_canonical"}, set()),
    "mem_public_types": ("mem_public_types", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "stubs_public_types": ("stubs_public_types", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "blk_public_types": ("blk_public_types", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_public_facade": ("search_public_facade", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "vfs_public_facade": ("vfs_public_facade", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "cmd_public_facade": ("cmd_public_facade", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_log_source_root': ('kernel_log_source_root', set(), {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),
    'kernel_logger_root': ('kernel_logger_root', set(), {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),

    'kernel_public_includes_root': ('kernel_public_includes_root', {'layout_markers_are_canonical'}, set()),
    'kernel_public_bind_root': ('kernel_public_bind_root', {'bind_export_marker_is_canonical'}, {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),
    'kernel_public_wait_root': ('kernel_public_wait_root', set(), {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),
    'kernel_public_filesystem_root': ('kernel_public_filesystem_root', set(), {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),
    'kernel_public_ret_root': ('kernel_public_ret_root', {'return_export_marker_is_canonical'}, {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),

    'shell_header_namespace_root': ('shell_header_namespace_root', {'namespaces_are_canonical'}, set()),
    'shell_header_types_root': ('shell_header_types_root', set(), {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),
    'shell_header_layout_root': ('shell_header_layout_root', {'layout_marker_is_canonical'}, set()),
    'shell_header_factory_root': ('shell_header_factory_root', set(), {'Corelib.Numbers.Cyclic.Int63.PrimInt63.int'}),

    'shell_output_lines_root': ('shell_output_lines_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_output_words_root': ('shell_output_words_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_output_format_root': ('shell_output_format_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_dispatch_parse_root': ('shell_dispatch_parse_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_dispatch_lookup_root': ('shell_dispatch_lookup_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_dispatch_external_root': ('shell_dispatch_external_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_image_type_root': ('kernel_image_type_root', {"storage_marker_is_canonical"}, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_storage_types_root': ('shell_storage_types_root', {"storage_marker_is_canonical"}, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_module_aliases_root': ('kernel_module_aliases_root', {"namespace_markers_have_canonical_bodies"}, set()),
    'shell_entry_public_root': ('shell_entry_public_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_entry_binding_root': ('shell_entry_binding_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_entry_body_root': ('shell_entry_body_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_predicate_expr_root': ('shell_predicate_expr_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_predicate_public_root': ('shell_predicate_public_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_predicate_with_root': ('shell_predicate_with_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_execution_bootstrap_root': ('kernel_execution_bootstrap_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_dump_bootstrap_root': ('kernel_dump_bootstrap_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_startup_bootstrap_root': ('kernel_startup_bootstrap_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_arithmetic_tokens_root': ('shell_arithmetic_tokens_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_arithmetic_evaluator_root': ('shell_arithmetic_evaluator_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_arithmetic_public_root': ('shell_arithmetic_public_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_arithmetic_io_root': ('shell_arithmetic_io_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_arithmetic_parameter_root': ('shell_arithmetic_parameter_root', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_early_root": ("kernel_early_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_filesystem_root": ("kernel_filesystem_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_path_root": ("shell_path_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_filesystem_root": ("shell_filesystem_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_descriptor_readiness_root": ("kernel_descriptor_readiness_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_command_runtime_root": ("shell_command_runtime_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_syscall_effects_root": ("kernel_syscall_effects_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_scanner_root": ("shell_scanner_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_lifecycle_root": ("kernel_lifecycle_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_scope_root": ("shell_scope_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_image_mapping_root": ("kernel_image_mapping_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_state_root": ("shell_state_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_io_root": ("kernel_io_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_exec_clone_root": ("kernel_exec_clone_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_program_root": ("kernel_program_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_runtime_root": ("kernel_runtime_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_routing_root": ("kernel_routing_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_parsed": ("shell_parsed", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_command_dispatch": ("shell_command_dispatch", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_command_scope": ("shell_command_scope", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_memory_root": ("kernel_memory_root", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_script_runners': ("shell_script_runners", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_guest_services': ("kernel_guest_services", {
        "service_wait_has_no_ready_value", "service_wait_borrows_deadline_and_thread",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_mutual_entry': ("shell_mutual_entry", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_image_logging': ("kernel_image_logging", {"image_mib_uses_native_unsigned_shift"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_exec_elf': ("kernel_exec_elf", {"exec_load_keeps_chosen_claim", "exec_stack_keeps_supplied_arguments"},
                        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_machine_provider': ("kernel_machine_provider", set(),
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_shared_maps': ("kernel_shared_maps", {"shared_ranges_consults_current_table"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_descriptor_api': ('kernel_descriptor_api', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_runtime_slots': ('kernel_runtime_slots', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_text_provider': ('shell_text_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_command_envelope_provider': ('shell_command_envelope_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_program_provider': ('kernel_program_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_flow_provider': ('kernel_flow_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_lookup_provider': ('shell_lookup_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_process_live': ("kernel_process_live", {"field_reads_selected_state"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_public_providers': ("shell_public_providers", {"public_updates_read_the_current_owner"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_network_effects': ('kernel_network_effects', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_io_effect_provider': ('kernel_io_effect_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_event_providers': ("kernel_event_providers", {
        "supplied_event_callback_stays_borrowed",
        "ready_observation_reads_selected_receiver",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_transport_provider': ('kernel_transport_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_patch_provider': ('shell_patch_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_service_provider': ('kernel_service_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_vfs_commands': ("shell_vfs_commands", {"shell_vfs_reads_the_current_directory"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_file_providers': ("kernel_file_providers", {
        "process_field_reads_the_current_owner",
        "snapshot_update_keeps_the_original_reference",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_descriptor_provider': ('kernel_descriptor_provider', set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_exec_provider': ("kernel_exec_provider", set(),
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_signal_provider': ("kernel_signal_provider", set(),
                                {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_runtime_provider': ("kernel_runtime_provider", set(),
                                 {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_mapping_provider': ("kernel_mapping_provider", set(),
                                {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_image_provider': ("kernel_image_provider", set(),
                              {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_scanner_provider': ("shell_scanner_provider", set(),
                                {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_program_storage': ("kernel_program_storage", set(),
                                {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_inspection_provider': ("shell_inspection_provider", set(),
                                   {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_launch_provider': ("shell_launch_provider", {"launch_updates_the_current_state"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "shell_script_entry": ("shell_script_entry", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_checked_commands': ("shell_checked_commands", {"predicate_operations_observe_live_state"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_wait_root': ("kernel_wait_root", set(),
                         {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "kernel_root_base": ("kernel_root_base", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_runtime_logging': ("kernel_runtime_logging", set(),
                                {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_clone_provider': ("kernel_clone_provider", set(),
                              {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_syscall_providers': ("kernel_syscall_providers", {
        "file_provider_uses_the_given_argument_and_path",
        "mapping_uses_the_original_process",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "shell_read_completion": ("shell_read_completion", {"read_environment_uses_live_state"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_lifecycle_provider': ("kernel_lifecycle_provider", set(),
                                  {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_script_simple': ("shell_script_simple", {"state_reads_before_the_simple_command_field"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_script_redirection': ("shell_script_redirection", {"path_operations_read_the_live_owner"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_script_substitution': ("shell_script_substitution", {"wrapped_numeric_keeps_the_provider_body"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_script_fields': ("shell_script_fields", {"position_source_reads_current_shell_state"},
        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_script': ("shell_script", {"state_projection_reads_the_current_owner"},
                     {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_syscall_support': ("kernel_syscall_support", {
        "trace_reads_its_live_reference", "clear_error_uses_the_original_socket",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_syscall_dispatch': ("kernel_syscall_dispatch", {
        "dispatch_clone_uses_current_registers",
        "dispatch_compatibility_return_does_not_read_an_argument",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_creation_provider': ("kernel_creation_provider", set(),
                                 {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_object_provider': ("kernel_object_provider", set(),
                               {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_mutation_provider': ("shell_mutation_provider", set(),
                                {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_network_provider': ("kernel_network_provider", set(),
                                {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_command_tools': ("shell_command_tools", set(),
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_state_builtins': ("shell_state_builtins", set(),
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_high_provider': ("kernel_high_provider", set(),
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_external_provider': ("shell_external_provider", {"fallback_preserves_the_native_error"},
                                 {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "textutil_root_runtime": ("textutil_root_runtime",
                             {"transform_keeps_the_native_context", "range_parse_returns_the_original_error"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_setup": ("boot_outer_setup", {"setup_exports_the_live_device_providers"},
                         {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_services": ("boot_outer_services", {"worktree_lookup_keeps_the_root"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_net": ("boot_outer_net", {"udp_receive_keeps_source_and_payload"},
                       {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_logging": ("boot_outer_logging", {"reporter_invokes_only_the_wrapped_message"},
                           {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_flow": ("boot_outer_flow", {"jj_success_controls_outer_run"},
                        {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_execution": ("boot_outer_execution", {"console_read_uses_the_live_getter"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_coordinator": ("boot_outer_coordinator", {"start_keeps_the_original_device_and_stack"},
                               {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_outer_arguments": ("boot_outer_arguments", {"original_console_order"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "sed_public_types": ("sed_public_types", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_public_types": ("textutil_public_types", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int", "Corelib.Floats.PrimFloat.float"}),
    "findx_public_types": ("findx_public_types", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_public_types": ("pinbox_public_types", set(), {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_root_runtime": ("pinbox_root_runtime", {
        "request_borrows_its_native_arguments", "live_clock_calls_the_current_callback",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_path_provider': ("shell_path_provider", {"inode_view_reads_the_supplied_owner"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_memory_provider': ("kernel_memory_provider", {"replace_passes_through_the_current_owner"},
                               {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "vfs_root_runtime": ("vfs_root_runtime", {
        "construct_uses_the_original_counter_cell", "default_lookup_keeps_the_supplied_directory",
        "default_file_creation_borrows_the_input",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_transport_runtime': ("pinbox_transport_runtime", {"transport_preserves_the_raw_inbox"},
                                 {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_network_storage': ("kernel_network_storage", {"pipe_borrows_the_supplied_buffer"},
                               {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "search_public_root": ("search_public_root", {"search_routes_use_the_original_context"},
                           {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_scope_provider': ("shell_scope_provider", {"state_patch_retains_the_owner"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'search_output_runtime': ("search_output_runtime", {"output_provider_keeps_the_public_callable"},
                              {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "workspace_root_runtime": ("workspace_root_runtime", {
        "lookup_borrows_the_path_from_root", "create_forwards_the_original_label_values",
        "call_forwards_the_original_request",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_process_access': ("kernel_process_access", {"each_update_uses_the_owner_current_state"},
                               {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_expand_runtime': ("shell_expand_runtime", {"public_expansion_uses_the_checked_entry"},
                               {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'kernel_public_object': ("kernel_public_object", {"explicit_flags_are_borrowed", "explicit_path_is_borrowed"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'boot_layout_runtime': ("boot_layout_runtime", {"namespace_lookup_uses_default_follow_from_root"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'textutil_timestamp': ("textutil_timestamp", {"negative_fraction_renders_as_zero", "nonnegative_fraction_is_unchanged"},
                           {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'textutil_frontend_catalog': ("textutil_frontend_catalog", {"catalog_borrows_its_canonical_tables"},
                                  {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'pinbox_bid_runtime': ("pinbox_bid_runtime", {"archive_mapping_preserves_the_two_operands"},
                           {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    'shell_runtime_top': ("shell_runtime_top", {"standard_output_preserves_the_named_native_channels"},
                           {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),

    "vfs_path_runtime": ("vfs_path_runtime", {"inode_view_reads_the_current_kind"},
                         {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_runtime_scope": ("shell_runtime_scope", {"setter_retains_the_live_owner_and_value"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_root_runtime": ("search_root_runtime", {"primitive_assembly_preserves_the_supplied_matcher"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_descriptor_native": ("kernel_descriptor_native", {"borrow_live_kind_reference"},
                                 {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_hunks_native": ("pinbox_hunks_native", {"printer_preserves_the_borrowed_files"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_ready_native": ("kernel_ready_native", {"has_flow_observes_the_original_option"},
                            {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "workspace_public_runtime": ("workspace_public_runtime", {"sleep_forwards_the_converted_duration"},
                                 {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "elf_root_runtime": ("elf_root_runtime", {"default_claim_routes_to_fresh"},
                         {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "elf_layout": ("elf_layout", {"unsigned_word_keeps_the_native_read_and_masks_high_bits"},
                   {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_core_native": ("textutil_core_native", {"key_uses_the_checked_cursor"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "guest_public_runtime": ("guest_public_runtime", {"space_create_keeps_the_unprotected_defaults", "explicit_cstring_limit_is_preserved"},
                              {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tar_public": ("tar", {"protected_directory_calls_the_checked_handler"},
                   {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_options_runtime": ("search_options_runtime", {"converted_tags_retain_the_name_list"},
                               {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "vfs_projection": ("vfs_projection", {"content_view_is_the_checked_native_entry"},
                       {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_channel_native": ("shell_channel_native", {"channel_list_reads_live_owner"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_initial_state": ("kernel_initial_state", {"initial_exports_the_state"},
                             {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "guest_layout": ("guest_layout", {"space_key_uses_the_existing_scope"},
                      {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "stubs_public": ("stubs", {"stub_run_ignores_shell_stdin"},
                    {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_command_envelope_native": ("shell_command_envelope_native", {"context_with_exports_checked_builder"},
                                      {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tar_fields_native": ("tar_fields_native", {"pax_with_exports_the_checked_loop"},
                          {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_proc_layout": ("kernel_proc_layout", {"owned_span_preserves_all_three_words"},
                           {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'mem_public': ('mem', {'unlabelled_alignment_defaults_to_page', 'explicit_alignment_is_borrowed'},
                   {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_compat_arguments_native': ('shell_compat_arguments_native', {'context_factory_preserves_borrowed_value'},
                                     {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_io': ('shell_io', {'assemble_starts_with_empty_channels'},
                 {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'stubs_formatting': ('stubs_formatting', {'rendering_stays_inside_debug_callback'},
                         {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'glob_public': ('glob', {'omitted_match_flag_is_false', 'explicit_match_flag_is_borrowed'},
                    {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_objects': ('kernel_objects', {'open_read_write_uses_linux_flag'},
                       {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'net_state': ('net', {'allow_destination_defaults_to_true'},
                  {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'blk_public': ('blk', {'load_uses_the_native_operations'},
                   {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'vfs_storage': ('vfs_storage', {'memory_file_borrows_live_buffer'},
                    {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_output_native': ('shell_output_native', {
        'completed_echo_keeps_text_and_stop',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'boot_screen_native': ('boot_screen_native', {
        'completed_screen_returns_the_rendered_text',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_compat_arguments': ('shell_compat_arguments', {
        'strip_initial_empty', 'original_context_precedes_checksum_length',
        'ignore_flag_drops_without_prefix',
        'hidden_flag_drops_after_ignore_test',
        'bfs_dangling_argument_preserves_tail',
        'bfs_empty_preserves_input',
        'bfs_sort_removes_exact_pair',
        'bfs_default_regex_removes_exact_pair',
        'prefix_keeps_original_argument_tail',
        'ugrep_collects_before_context',
        'bfs_strips_before_context',
        'checksum_context_precedes_length',
        'bfs_wrong_regex_preserves_original_list',
        'bfs_unknown_first_stops',
        'encoding_filter_follows_both_exact_tests',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_catalog': ('shell_catalog', {
        'primary_has_seventy_five_names',
        'shell_has_forty_one_names',
        'primary_has_no_duplicates',
        'shell_has_no_duplicates',
        'original_overlap_order',
        'primary_shell_aliases_remain_first',
        'primary_keeps_inbox_last',
        'shell_keeps_compgen_last',
        'primary_excludes_ugrep',
        'primary_excludes_bfs',
        'shell_excludes_shell_executables',
        'shell_only_lookup_names_stay_uninstalled',
        'primary_keeps_patch_aliases',
        'shell_keeps_source_aliases',
    }, set()),
    'kernel_small': ('kernel_small', {
        'sleep_negative_clamps',
        'sleep_nonnegative_borrows',
        'sleep_converts_before_call',
        'absent_ranges_are_empty',
        'present_ranges_are_borrowed',
        'shared_uses_original_layout',
        'ranges_lookup_then_native_map',
        'record_lookup_precedes_materialization',
        'record_materializes_before_prepend',
        'record_replaces_exact_list',
        'flatten_ignores_enumerated_value',
        'flatten_rereads_key',
        'unmap_flattens_before_arguments',
        'flock_argument_before_lookup',
        'flock_missing_is_bad',
        'flock_present_ignores_payload',
        'logging_disabled_skips_emitter',
        'logging_enabled_passes_live_handle',
        'record_captures_tail_before_materialization',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_interpreter': ('shell_interpreter', {
        'capture_allocates_original_capacity',
        'capture_status_precedes_contents',
        'arithmetic_encoding_precedes_expansion',
        'arithmetic_numeric_join_uses_raw_space',
        'arithmetic_value_is_terminal_decimal',
        'arithmetic_error_keeps_payload_and_status',
        'arithmetic_encoding_preserves_raw_payload',
        'missing_ifs_uses_raw_fallback',
        'present_ifs_keeps_borrowed_value',
        'marked_preparation_reads_environment',
        'pattern_disables_marked_splitting',
        'fields_snapshot_positions_after_ifs',
        'word_operand_keeps_original_flags',
        'pattern_operand_keeps_original_flags',
        'parameter_positions_are_read_before_nounset',
        'nonword_entry_skips_expansion',
        'word_entry_preserves_optional_glob',
        'all_completion_requests_native_flatten',
        'stage_without_capture_borrows_output',
        'captured_stage_overrides_only_output',
        'piped_stage_marks_before_input',
        'unpiped_stage_borrows_input',
        'cache_starts_unread',
        'cached_input_avoids_reread',
        'new_input_is_stored_before_return',
        'cache_registration_prepends',
        'cache_context_borrows_output',
        'cache_cleanup_requests_live_filter',
        'cache_cleanup_uses_supplied_identity',
        'script_lex_precedes_parse',
        'missing_script_reports_canonical_diagnostic',
        'parsed_script_is_borrowed',
        'script_report_completion_is_two',
        'test_operand_disables_splitting',
        'test_pattern_is_rendered_before_display',
        'marked_executor_reads_environment_first',
        'parameter_executor_reads_positions_first',
        'capture_executor_writes_subst_before_resuming',
        'cached_executor_returns_borrowed_text',
        'cache_executor_stores_before_resuming',
        'cache_executor_filters_the_live_registry',
        'piped_executor_borrows_original_text',
        'test_executor_converts_pattern_before_display',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'textutil_frontend': ('textutil_frontend', {"public_commands_preserve_the_arbitrary_checksum_name",
        'native_final_runner_keeps_original_promise', 'native_map_keeps_return_status',
        'parse_error_uses_supplied_status',
        'parse_success_forwards_original_handles',
        'diff_error_uses_checked_diff_handler',
        'diff_success_keeps_formatter_runner',
        'seq_success_outputs_without_rewriting',
        'seq_error_uses_default_code',
        'date_error_skips_renderer',
        'date_success_appends_one_newline',
        'cat_uses_canonical_table_and_arguments',
        'wc_uses_canonical_table_and_arguments',
        'sort_uses_canonical_table_and_arguments',
        'uniq_uses_canonical_table_and_arguments',
        'cut_uses_canonical_table_and_arguments',
        'tr_uses_canonical_table_and_arguments',
        'paste_uses_canonical_table_and_arguments',
        'comm_uses_canonical_table_and_arguments',
        'cmp_uses_canonical_table_and_arguments',
        'mktemp_uses_canonical_table_and_arguments',
        'head_rewrite_keeps_tail_and_arguments',
        'diff_rewrite_precedes_getopt',
        'checksum_uses_canonical_table_and_arguments',
        'seq_calls_checked_sequence',
        'date_passes_borrowed_context_to_options',
        'tac_keeps_borrowed_context_for_callback',
        'rev_keeps_borrowed_context_for_callback',
        'cat_routes_parser_error_name_and_code',
        'cat_routes_success_to_checked_runner',
        'wc_routes_parser_error_name_and_code',
        'wc_routes_success_to_checked_runner',
        'sort_routes_parser_error_name_and_code',
        'sort_routes_success_to_checked_runner',
        'uniq_routes_parser_error_name_and_code',
        'uniq_routes_success_to_checked_runner',
        'cut_routes_parser_error_name_and_code',
        'cut_routes_success_to_checked_runner',
        'tr_routes_parser_error_name_and_code',
        'tr_routes_success_to_checked_runner',
        'paste_routes_parser_error_name_and_code',
        'paste_routes_success_to_checked_runner',
        'comm_routes_parser_error_name_and_code',
        'comm_routes_success_to_checked_runner',
        'cmp_routes_parser_error_name_and_code',
        'cmp_routes_success_to_checked_runner',
        'mktemp_routes_parser_error_name_and_code',
        'mktemp_routes_success_to_checked_runner',
        'checksum_error_keeps_early_name',
        'checksum_success_keeps_algorithm_runner',
        'head_error_keeps_early_name_after_rewrite',
        'head_success_keeps_tail_runner',
        'diff_error_keeps_formatter_after_rewrite',
        'diff_start_success_keeps_formatter_runner',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_api': ('shell_api', {
        'zero_index_is_returned',
        'positive_index_is_returned',
        'negative_index_invokes_native_exception',
        'found_value_is_borrowed',
        'failure_uses_failure_constructor',
        'invalid_uses_invalid_constructor',
        'encoded_word_is_borrowed',
        'missing_encoding_invokes_native_exception',
        'parsed_script_is_borrowed',
        'failed_parse_is_absent',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'boot_arguments': ('boot_arguments', {
        'original_eighteen_stages',
        'schema_has_eighteen_registrations',
        'allow_is_last_stage',
        'primary_stops_before_allow',
        'finished_is_stable',
        'cmd_has_original_default',
        'cwd_has_original_default',
        'rows_default_forty',
        'columns_default_one_twenty',
        'timeout_default_zero',
        'nameserver_original_default',
        'workspace_root_original_default',
        'repeated_environment_starts_empty',
        'repeated_dump_starts_empty',
        'repeated_allow_starts_empty',
        'console_uses_opaque_native_values',
        'console_defaults_to_native_raw',
        'trace_requests_native_false_flag',
        'stdin_null_requests_native_false_flag',
        'environment_uses_repeatable_term',
        'late_allow_uses_repeatable_term',
        'finished_has_no_registration',
        'cwd_doc_is_absent',
        'rows_doc_is_absent',
        'columns_doc_is_absent',
        'keys_occurrence_is_empty',
        'broker_occurrence_is_empty',
        'backend_occurrence_is_empty',
        'token_occurrence_is_empty',
        'jj_occurrence_is_empty',
        'console_borrows_native_table',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_command_envelope': ('shell_command_envelope', {
        'empty_entry_has_no_normalization', 'enter_with_empty_skips_all_providers',
        'selected_entry_borrows_remaining_list',
        'repeated_contains_is_an_explicit_request',
        'first_pass_starts_with_contains',
        'second_pass_always_reads_fresh_cwd',
        'first_plain_branch_repeats_contains',
        'first_slash_branch_reads_cwd',
        'context_reads_piped_before_fields',
        'nested_delegate_projects_error_before_owner',
        'successful_first_lookup_basename_precedes_second_pass',
        'missing_first_lookup_still_repeats_contains',
        'second_missing_lookup_goes_directly_to_basename',
        'second_builtin_target_is_borrowed_after_guard',
    }, set()),
    'vfs_creation': ('vfs_creation', {
        'one_initial_link',
        'initial_time_is_zero',
        'first_identifier_is_two',
        'identifier_wraps',
        'counter_store_precedes_construction',
        'stored_handle_reaches_construction',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_scope': ('shell_scope', {
        'native_source_text_keeps_the_borrowed_reply',
        'native_source_error_keeps_the_borrowed_reply',
        'native_source_output_retains_the_map_boundary',
        'native_source_empty_cleanup_uses_the_shared_promise',
        'native_source_cleanup_restores_before_return',
        'native_source_error_formatting_keeps_the_borrowed_callback',
        'native_source_prepare_stops_at_read_handoff',
        'native_source_local_lookup_reads_cwd_before_lookup',
        'native_directory_resolution_classifies_only_the_protected_invocation',
        'native_directory_prepare_stops_after_kind_read',
        'native_directory_prepare_report_has_no_primitive',
        'native_directory_back_maps_stdout_to_success',
        'completed_scope_stable',
        'environment_parser_starts_without_flags',
        'cleanup_keeps_saved_environment',
        'empty_environment_membership',
        'empty_assoc_missing',
        'first_assignment_reuses_tail',
        'empty_unsets_keep_entries',
        'external_environment_is_restored_by_plan',
        'absent_printed_name_is_failure',
        'set_display_uses_borrowed_environment',
        'terminal_environment_display_is_data_only',
        'empty_path_scan_fails',
        'completed_path_stable',
        'path_executor_returns_original_result',
        'path_executor_reads_live_environment',
        'path_executor_reads_live_cwd',
        'path_executor_forwards_native_lookup',
        'scoped_assignment_drops_unrelated_providers',
        'scoped_arguments_drop_unrelated_providers',
        'scoped_display_snapshots_before_render',
        'environment_install_precedes_continuation',
        'environment_fold_excludes_command_and_setters',
        'environment_finalizer_restores_original_snapshot',
        'empty_source_arguments_report_missing',
        'sourcing_without_position_arguments_skips_restore',
        'sourcing_with_position_arguments_restores_snapshot',
        'source_return_is_caught',
        'source_other_errors_keep_identity',
        'missing_source_report_keeps_status_two',
        'source_read_report_keeps_status_one',
        'cd_flag_only_arguments_are_empty',
        'cd_double_dash_is_removed_once',
        'cd_back_requires_one_argument',
        'cd_missing_resolution_reports_target',
        'cd_back_report_is_stdout_success',
        'cd_empty_arguments_read_home',
        'single_variable_uses_borrowed_components',
        'cd_minus_uses_oldpwd_lookup_role',
        'cd_entry_uses_oldpwd_store_role',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_lines': ('shell_lines', {
        'empty_files_select_stdin',
        'first_file_only_is_selected',
        'empty_candidate_skips_get',
        'dash_candidate_is_rejected',
        'line_indices_are_incremented_once',
        'numbered_text_splits_before_mapping',
        'error_suffix_is_built_before_prefix',
        'original_yes_count_is_preserved',
        'each_yes_line_requests_a_separate_append',
        'empty_yes_uses_raw_default_literal',
        'nonempty_yes_joins_original_argument_list',
        'yes_initialization_precedes_output_join',
        'successful_read_selects_stdout_zero',
        'failed_read_selects_stderr_one',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_object_io': ('kernel_object_io', {
        'successful_wait_retries',
        'interrupted_wait_does_not_retry',
        'timed_out_wait_does_not_retry',
        'dead_wait_does_not_retry',
        'pipe_read_observes_writers_before_buffer',
        'pipe_write_observes_generation_before_readers',
        'send_captures_network_before_length',
        'tty_write_never_tests_readability',
        'reader_write_is_bad',
        'writer_read_is_bad',
        'pair_read_selects_rx',
        'pair_write_selects_tx',
        'pair_buffer_read_selects_rx',
        'pair_buffer_write_selects_tx',
        'socket_send_rereads_current_view',
        'file_has_no_buffer',
        'datagram_observes_only_queue_after_type',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_creation': ('kernel_creation', {
        'original_table_capacity',
        'original_thread_defaults',
        'process_reads_counter_first',
        'process_advances_before_allocating',
        'process_rereads_after_counter_store',
        'process_allocates_signal_table_first',
        'no_parent_never_reads_snapshot',
        'parent_snapshot_is_late',
        'initial_receives_opaque_state_and_tables',
        'process_registers_exact_constructor_result',
        'supplied_tid_skips_counter',
        'absent_tid_uses_counter',
        'thread_uses_shared_default_configuration',
        'thread_reads_live_list_after_construction',
        'thread_publishes_exact_constructor_head',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_flow_runtime': ('kernel_flow_runtime', {
        'native_close_uses_original_queue_bind', 'native_write_uses_original_reply_map',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_flow': ('kernel_flow', {
        'close_is_async',
        'callback_is_selected_before_queue',
        'selected_callback_is_forwarded_verbatim',
        'queue_reads_flow_first',
        'missing_flow_has_no_queue_access',
        'selected_flow_precedes_live_queue_read',
        'chain_continuation_publishes_exact_promise',
        'successful_write_is_true',
        'failed_write_is_false',
        'complete_preserves_callback',
        'mapper_is_prepared_before_write',
    }, set()),
    'shell_lexical_native': ('shell_lexical_native', {
        'explicit_lexer_uses_the_same_materializer',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_lexical': ('shell_lexical', {
        'absent_lexer_result_exhausts',
        'present_lexer_result_keeps_handle',
        'lexer_budget_message_is_canonical',
        'materialization_preserves_phase_order',
        'body_lookup_precedes_reference_assignment',
        'word_uses_canonical_handler',
        'operator_uses_canonical_handler',
        'redirect_uses_canonical_handler',
        'heredoc_uses_current_array_reference',
        'raw_run_rejects_before_materialization',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_scanner_api': ('shell_scanner_api', {
        'negative_paren_skips_length',
        'negative_brace_skips_length',
        'negative_dollar_skips_length',
        'negative_tilde_skips_length',
        'paren_past_end_rereads_length',
        'brace_past_end_is_none',
        'dollar_past_end_is_invalid',
        'tilde_past_end_is_invalid',
        'literal_keeps_text_and_result',
        'marker_keeps_payload_and_result',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_checks': ('shell_checks', {
        'test_no_bracket_preserves_input_before_pairing',
        'bracket_starts_with_reverse',
        'double_always_reverses_first',
        'empty_arithmetic_skips_evaluator',
        'nonempty_arithmetic_protects_join_and_evaluator',
        'arithmetic_error_is_silent',
        'empty_let_reports_canonical_usage',
        'let_protects_whole_native_fold',
        'let_error_reports_status_one',
        'test_false_status_one',
        'test_true_status_zero',
        'pair_borrows_both_fields',
        'expr_success_defers_status_until_output_map',
        'expr_error_reports_status_two',
        'double_missing_closer_keeps_original_input',
        'bracket_empty_reports_missing_closer',
        'expression_zero_is_failure',
        'expression_empty_is_failure',
        'numeric_nonzero_is_success',
        'let_empty_map_captures_only_scalar_status',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_clock': ('shell_clock', {
        'whoami_keeps_raw_literal',
        'hostname_keeps_raw_literal',
        'nproc_keeps_raw_literal',
        'default_uname_is_system',
        'all_uname_omits_duplicate_machine_fields',
        'timeout_signal_consumes_exactly_two',
        'timeout_kill_after_consumes_exactly_two',
        'timeout_double_dash_is_stripped',
        'negative_numeric_duration_keeps_command_tail',
        'timeout_non_numeric_flag_retries_tail',
        'timeout_requires_command',
        'timeout_delegates_original_tail',
        'dot_is_duration_character',
        'minus_is_not_duration_character',
        'parse_reads_length_before_last',
        'single_suffix_is_not_removed',
        'sleep_m_uses_minutes',
        'sleep_h_uses_hours',
        'sleep_d_uses_days',
        'sleep_unknown_suffix_uses_seconds',
        'sleep_parses_before_multiplier_scan',
        'sleep_multiplies_before_adding',
        'duration_scales_to_nanoseconds',
        'time_p_strips_only_first_option',
        'time_nonoption_keeps_list',
        'time_reads_start_clock_first',
        'empty_time_still_binds_zero',
        'time_end_clock_precedes_subtraction',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_permissions': ('shell_permissions', {
        'absent_bit_is_dash',
        'present_bit_keeps_character',
        'fixed_permission_length',
        'zero_permissions_are_dashes',
        'full_permissions_repeat_rwx',
        'equal_low_bit_observations_keep_text',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_channel': ('shell_channel', {
        'empty_association',
        'first_association_wins',
        'unequal_association_advances',
        'default_writer_before_reader',
        'default_constructed_before_channels',
        'read_selects_field_then_invokes',
        'write_selects_field_then_invokes',
        'borrowed_channel_is_not_reconstructed',
        'absent_channel_returns_constructed_default',
        'read_promise_is_opaque_and_returned',
        'write_promise_is_opaque_and_returned',
        'installed_keeps_key',
        'installed_keeps_value',
        'installed_keeps_tail',
        'setter_reads_removes_then_stores',
        'removed_result_is_installed',
        'setter_returns_native_store_result',
        'executor_done_identity',
        'executor_channel_selection',
        'executor_read_returns_provider_result',
        'executor_write_returns_provider_result',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_lookup': ('shell_lookup', {
        'native_fold_reuses_original_files',
        'silent_maps_original_unit_promise',
        'type_filter_precedes_flags',
        'which_filter_precedes_flags',
        'empty_type_flags',
        'type_path_flags_both_spellings',
        'empty_operand_never_reads_byte',
        'type_queries_functions_even_with_path_flag',
        'ordinary_which_skips_function_and_builtin_queries',
        'command_mode_reads_functions_before_builtins',
        'type_missing_is_sticky_failure',
        'terse_missing_is_silent_failure',
        'which_missing_keeps_direct_return',
        'path_type_still_checks_builtin_after_function',
        'command_function_shortcircuits_builtin',
        'type_function_success_keeps_previous_status',
        'terse_path_type_renders_file_label',
        'path_type_missing_is_silent',
        'canonical_terse_function_reply',
        'canonical_terse_builtin_reply',
        'canonical_terse_file_reply',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_path_io': ('shell_path_io', {
        'native_read_map_uses_borrowed_literals', 'native_classifier_rethrows_original_error',
        'read_directory_is_error',
        'builtin_image_is_lazy',
        'ordinary_read_uses_map',
        'read_observes_kind_before_dispatch',
        'append_keeps_ready_bind',
        'overwrite_truncates_before_conversion',
        'write_observes_length_before_bytes',
        'missing_write_reloads_cwd',
        'empty_tee_argument_skips_index',
        'short_append_is_selected',
        'long_append_is_selected',
        'empty_tee_arguments_still_output',
        'literal_directory_message',
        'null_read_keeps_shared_empty_result',
        'nonnull_read_reloads_kind',
        'character_write_does_nothing',
        'write_byte_copy_follows_length',
        'overwrite_position_is_zero',
        'append_observes_size_before_bind',
        'tee_defers_flags_and_paths_until_input',
        'dash_tee_argument_is_excluded',
        'tee_filter_preserves_argument_order',
        'tee_filter_does_not_grow_arguments',
        'tee_filter_consumes_one_argument',
        'initial_read_cwd_error_uses_strerror',
        'initial_write_cwd_error_retries_parent_cwd',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_heredoc': ('shell_heredoc', {
        'finish_snapshots_original_buffer', 'running_cursor_keeps_original_callbacks',
        'empty_cursor_stops_without_byte_read',
        'start_snapshots_length_before_buffer',
        'framing_writes_open_kind_payload_close',
        'newline_can_be_escaped',
        'dollar_can_be_escaped',
        'tick_can_be_escaped',
        'slash_can_be_escaped',
        'ordinary_letter_is_not_an_escape',
        'escape_rechecks_next_byte',
        'dollar_cursor_is_delegated',
        'escaped_newline_drops_byte',
        'ordinary_byte_advances_one',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_envelope': ('kernel_envelope', {
        'path_reads_argument_first',
        'path_reads_cstring_before_trace',
        'disabled_trace_expands_without_log',
        'enabled_trace_logs_before_expansion',
        'socket_reads_fd_argument_first',
        'socket_arguments_read_right_to_left',
        'socket_enters_pruned_argument_phase',
        'internet_captures_clear_before_snapshot',
        'internet_snapshots_error_before_type',
        'internet_builds_canonical_view_before_args',
        'missing_socket_still_reads_all_arguments',
        'unknown_checks_membership_before_write',
        'known_unknown_skips_warning_and_write',
        'first_unknown_stores_before_warning',
        'original_enosys_is_negated',
        'missing_uses_its_noop_role',
        'pair_uses_its_noop_role',
        'other_uses_its_noop_role',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_utilities': ('shell_utilities', {
        'echo_accepts_n',
        'echo_accepts_e',
        'echo_accepts_E',
        'echo_rejects_dash',
        'empty_echo_flags',
        'empty_chunk_keeps_position',
        'strip_checks_lower_bound_before_byte',
        'slash_chunk_consumes_one',
        'slash_chunk_stops_on_non_slash',
        'empty_base_flags',
        'multiple_option_is_tail_call',
        'suffix_option_consumes_two',
        'dirname_zero_option_is_filtered',
        'dirname_short_zero_is_filtered',
        'dirname_separator_is_filtered',
        'dirname_dash_is_operand',
        'printf_empty_is_usage',
        'dangling_printf_v_is_format',
        'printf_variable_precedes_separator',
        'printf_removes_only_one_separator',
        'printf_variable_is_assignment',
        'printf_no_variable_is_output',
        'printf_empty_errors_success',
        'printf_any_error_fails',
        'output_mapper_is_closed',
        'full_chunk_continues_without_a_budget',
        'zero_length_ends_scan',
        'shared_chunk_has_exact_size',
        'printf_usage_is_two',
        'chunk_consumes_only_checked_slashes',
        'native_strip_advances_after_full_chunk',
        'native_strip_stops_after_partial_chunk',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_git': ('shell_git', {
        'empty_command_is_none',
        'first_empty_is_a_command',
        'paired_flags_skip_values',
        'dangling_paired_flag_is_skipped',
        'generic_flag_keeps_next_command',
        'selecting_first_preserves_text',
        'status_guidance',
        'stage_is_automatic',
        'restore_and_checkout_agree',
        'empty_subcommand_uses_fallback',
    }, set()),
    'shell_file': ('shell_file', {
        'directory_write_returns_raw_provider', 'resolver_scope_ends_before_next_action',
        'empty_operand_never_reads_first',
        'file_resolves_before_inspection',
        'directory_skips_content_read',
        'builtin_skips_content_read',
        'character_skips_content_read',
        'generic_binds_native_content_read',
        'empty_content_skips_shebang_and_binary',
        'final_mapping_returns_zero',
        'binary_control_nul',
        'binary_space_is_text',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_runtime': ('shell_runtime', {
        'native_prompt_returns_the_same_settled_promise',
        'native_prompt_reads_state_before_dispatch',
        'native_prompt_races_the_original_ordered_promises',
        'native_prompt_reuses_the_shared_timer_box',
        'native_missing_spawn_binds_the_shared_none',
        'native_stderr_maps_a_synchronous_terminal_continuation',
        'native_external_result_keeps_the_native_promise_return',
        'native_external_terminal_value_keeps_the_status',
        'native_restoration_has_a_synchronous_terminal',
        'native_top_publication_precedes_the_remaining_program',
        'native_top_failure_maps_the_original_status',
        'ready_input_preserves_promise',
        'pending_input_has_original_timeout',
        'external_reads_piped_first',
        'spawn_success_has_no_fallback',
        'fallback_reads_live_cwd_first',
        'action_success_writes_stdout_first',
        'missing_action_defers_native_head',
        'exit_request_keeps_status',
        'break_at_boundary_is_zero',
        'unknown_exit_keeps_exception',
        'scope_snapshot_reads_state_first',
        'scope_restore_reads_current_state',
        'top_publication_reads_environment_first',
        'stdin_buffer_capacity_unchanged',
        'empty_stdin_finishes_buffer',
        'nonempty_stdin_appends_before_next_read',
        'complete_snapshot_order',
        'complete_restoration_publication_order',
        'complete_pwd_preparation_order',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_ls': ('shell_ls', {
        'no_arguments_default_to_dot',
        'all_entries_skip_first_character',
        'almost_all_entries_skip_first_character',
        'directory_slash_suffix',
        'empty_total_preserves_accumulator',
        'file_phase_always_outputs',
        'first_flag_written_before_output',
        'header_reads_first_flag_after_listing',
        'nonrecursive_after_output_finishes',
        'no_missing_paths_exit_zero',
        'any_missing_path_exits_two',
        'timestamp_sort_precedes_size_sort',
        'human_1023_stays_decimal',
        'human_1024_uses_kilobytes',
        'human_megabyte_uses_megabytes',
        'default_sort_preserves_entries',
        'recursive_output_visits_snapshot',
        'header_output_retains_children',
        'visibility_scan_preserves_input_order',
        'visibility_scan_does_not_grow_input',
        'resolution_scan_preserves_argument_order',
        'resolution_consumes_one_argument',
        'total_scan_matches_wrapping_fold',
        'single_path_does_not_need_headers',
        'multiple_paths_need_headers_even_if_missing',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_chmod': ('shell_chmod', {
        'who_user_mask',
        'permission_clear_preserves_other_bits',
        'assigning_other_preserves_user',
        'ignored_flags_removed',
        'numeric_parse_before_split',
        'empty_clauses_succeed',
        'uppercase_x_checks_live_directory',
        'update_reads_before_write',
        'who_scan_advances_after_two_reads',
        'nonrecursive_skips_kind',
        'recurse_after_even_false_mode',
        'resolve_before_dummy',
        'options_call_is_not_eliminated',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_mutation': ('shell_mutation', {
        'mode_option_consumes_exactly_two',
        'dangling_mode_option_is_retained',
        'long_mode_option_is_discarded',
        'touch_date_consumes_exactly_two',
        'touch_reference_consumes_exactly_two',
        'dangling_touch_date_is_retained',
        'mkdir_missing_operand_reports_one',
        'forced_empty_remove_keeps_fold',
        'empty_touch_keeps_fold',
        'mkdir_parent_flag_uses_caught_composition',
        'mkdir_without_parent_flag_probes_lookup',
        'rm_probes_parent_before_tables',
        'remove_rereads_live_directory_entries',
        'recursive_rm_skips_directory_length',
        'capital_recursive_rm_skips_directory_length',
        'rmdir_other_kind_reports_error',
        'touch_reads_lookup_before_clock',
        'touch_existing_node_reads_live_clock',
        'touch_no_create_skips_parent_and_write',
        'rmdir_empty_test_precedes_removal',
        'directory_allocation_uses_original_capacity_and_mode',
        'mkdir_handler_omits_paths_and_name',
        'touch_handler_omits_paths_and_name',
        'remove_handler_omits_paths',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_links': ('shell_links', {
        'starts_with_native_option_parser',
        'one_operand_preserves_original_args',
        'empty_operands_fail_without_filesystem',
        'two_operands_keep_native_length_guard',
        'three_operands_keep_native_length_guard',
        'target_lookup_precedes_flags',
        'parent_lookup_precedes_entries',
        'symbolic_choice_precedes_creation',
        'symlinks_use_mode_0777',
        'hardlinks_resolve_before_mutation',
        'hardlink_increment_precedes_add',
        'parent_catch_ends_before_the_continuation',
        'resolve_catch_ends_before_the_continuation',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'regex_root_runtime': ('regex_root_runtime', {
        'absent_case_flag_is_false', 'absent_match_position_is_zero',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'regex_api': ('regex_api', {
        'native_parse_recovers_only_the_parser', 'native_finished_plan_returns_directly',
        'bad_parse_becomes_error',
        'other_parse_exception_is_forwarded',
        'case_mapping_follows_parse_success',
        'compile_prepares_only_success',
        'fixed_has_zero_groups',
        'compilation_precedes_record_allocation',
        'empty_offsets_do_not_call_engine',
        'singleton_offsets_keep_zero_index',
        'paired_offsets_precede_output_construction',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'glob_api': ('glob_api', {
        'negative_guard_precedes_length',
        'nonnegative_guard_reads_length',
        'upper_bound_skips_parser',
        'valid_bound_keeps_exact_index',
        'negative_executor_skips_length',
        'outside_executor_skips_parser',
        'inside_executor_returns_original_result',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_stat': ('shell_stat', {
        'paired_format_wins',
        'paired_format_removed',
        'empty_files',
        'signed_block_wrapping',
        'resolve_only_before_describe',
        'default_permissions_before_kind',
        'completed_scan_calls_finalizer',
        'escaped_percent_only_character',
        'inode_field_is_live',
        'empty_format_still_allocates',
        'plain_cursor_advances_after_three_reads',
        'percent_cursor_advances_two',
        'access_permissions_before_live_kind',
        'output_terminal_carries_original_line',
        'file_fold_terminal_preserves_range',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_compgen': ('shell_compgen', {
        'native_output_uses_original_map', 'live_environment_precedes_names_continuation',
        'empty_parse_preserves_accumulator',
        'flag_categories_are_prepended',
        'unknown_A_value_consumes_two',
        'delimiter_returns_next_operand_without_tail',
        'missing_A_leaves_accumulator',
        'variable_names_read_live_environment',
        'function_names_read_live_functions',
        'commands_read_functions_before_appending',
        'empty_selection_returns_one_without_output',
        'nonempty_selection_renders_before_write',
        'collection_precedes_filter_and_sort',
        'mapped_output_status_is_zero',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'mem_runtime': ('mem_runtime', {
        'initialization_reads_user_window_first',
        'initial_plan_precedes_publication',
        'reserve_reads_free_before_live_high',
        'empty_zero_plan_continues',
        'zero_plan_executes_before_continuation',
        'completed_action_stable',
        'allocation_reads_free_first',
        'free_in_plan_publishes_exact_remaining',
        'failed_reservation_does_not_publish',
        'successful_reservation_zeroes_before_publication',
        'allocation_ignores_reservation_result',
        'allocation_reservation_outcomes_agree',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'workspace_exchange': ('workspace_exchange', {
        'finalize_acquires_raw_close_before_body',
        'historical_frame_bound',
        'historical_pending_bound',
        'empty_frame_size_is_allowed',
        'exact_frame_bound_is_allowed',
        'excessive_frame_size_is_rejected',
        'negative_frame_size_is_rejected',
        'success_response_keeps_original_tail',
        'backend_error_keeps_first_reason',
        'backend_error_requires_reason',
        'response_is_decoded_before_classification',
        'ended_transport_uses_original_error',
        'chunk_length_precedes_pending_length',
        'exact_read_checks_pending_first',
        'successful_write_allocates_receive_state_next',
        'failed_write_keeps_error_string',
        'request_encodes_before_header_allocation',
        'connected_flow_enters_finalizer_before_body',
        'connection_error_creates_failed_promise',
        'denied_endpoint_never_reads_stack',
        'missing_stack_raises_synchronously',
        'permitted_stack_rereads_workspace_fields',
        'port_is_read_before_host_and_egress',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'workspace_control': ('workspace_control', {
        'original_backend_timeout_is_retained',
        'original_timeout_message_is_retained',
        'empty_capability_fails_before_lock',
        'raw_root_slash_is_rejected',
        'raw_root_empty_is_rejected',
        'mutex_is_created_before_root_normalization',
        'normalized_root_is_not_revalidated',
        'timer_is_created_before_exchange',
        'fetch_reads_token_before_call',
        'valid_fetch_reads_root_after_call',
        'empty_fetch_reply_is_rejected',
        'extra_fetch_reply_fields_are_rejected',
        'checkpoint_enters_mutex_scope_before_body',
        'checkpoint_snapshots_before_token_read',
        'checkpoint_ignores_success_payload',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_process_calls': ('kernel_process_calls', {
        'exit_status_masks_to_one_byte',
        'native_wait_success_preserves_child',
        'native_wait_other_tags_interrupt',
        'native_selection_done_preserves_value',
        'empty_children_find_has_no_effect',
        'reap_marks_before_pid',
        'startup_sets_console_first',
        'execve_reads_path_first',
        'wait4_reads_want_first',
        'parent_pid_is_live_before_child_ppid',
        'empty_resid_has_no_effect',
        'set_tid_reads_argument_before_store',
        'getpid_uses_captured_parent',
        'getppid_uses_captured_parent',
        'gettid_uses_thread',
        'exit_removes_thread_before_owner_read',
        'exit_group_reads_status_first',
        'setpgid_argument_precedes_parent_pid',
        'getpgid_argument_precedes_parent_pid',
        'session_update_precedes_result_pid',
        'mask_argument_precedes_state_update',
        'init_context_precedes_tid_read',
        'init_success_reads_live_threads',
        'init_failure_logs_before_127',
        'unsupported_prctl_returns_einval',
        'vma_named_prctl_is_accepted',
        'zero_groups_skips_output_pointer',
        'empty_wait_returns_echild_without_waiting',
        'nonempty_wait_recollects_children',
        'nonblocking_empty_find_skips_wait',
        'missing_status_fault_follows_mark_and_remove',
        'zero_status_output_skips_status_read',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_ready': ('kernel_ready', {
        'poll_observes_kind_first',
        'always_uses_existing_poll_policy',
        'pipe_reader_reads_writers_before_size',
        'socketpair_reads_tx_before_rx_writers_and_size',
        'timer_captures_ticks_then_deadline',
        'epoll_fold_short_circuits_only_callback_body',
        'writer_generation_is_zero',
        'generation_rereads_kind',
        'report_reads_initial_mask_before_object',
        'ready_uses_existing_mask_policy',
        'report_rereads_mask_after_generation',
        'completed_action_yields_the_same_value',
        'fold_boundary_carries_original_owner_and_callback',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_high_init': ('kernel_high_init', {
        'word_patch_targets_the_original_owner',
        'ensure_reads_root_before_high',
        'ready_returns_same_high',
        'existing_root_only_initializes',
        'zero_root_allocates_first',
        'initial_high_stored_before_window_read',
        'cow_reads_low_then_limit',
        'invalid_fork_root_does_not_mutate',
        'valid_fork_stores_root_before_owned_and_parent_read',
        'missing_window_uses_zero_extents',
        'existing_window_is_observed_before_install',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_frontend': ('pinbox_frontend', {
        'empty_invocation_helps_before_config',
        'explicit_help_is_success',
        'configuration_precedes_selection',
        'wait_selection_keeps_rest',
        'command_selection_keeps_arguments',
        'other_exceptions_are_rethrown',
        'failed_report_uses_checked_message',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_sysio': ('kernel_sysio', {
        'mirror_lengths_before_ranges',
        'empty_mirror_plan_has_no_write',
        'directory_pair_preserves_handles',
        'mirror_slice_precedes_write',
        'stderr_preview_is_lazy_and_before_pid',
        'read_starts_with_fd_argument',
        'write_starts_with_fd_argument',
        'missing_read_has_no_data_primitive',
        'found_read_reads_length_before_address',
        'positional_regular_write_copies_guest_before_shared_lookup',
        'directory_reads_live_position_before_capacity',
        'directory_cache_hit_reuses_array',
        'directory_cache_miss_reads_entries',
        'vector_object_reads_bind',
        'vector_object_writes_bind',
        'directory_dtype_read_before_inode',
        'completed_vector_returns_without_extra_effect',
        'pipe_allocates_original_buffer_capacity',
        'pipe_initial_counts_and_generation',
        "native_mirror_terminal_has_no_call",
        "native_mirror_poke_precedes_resume",
        "native_render_keeps_borrowed_terminal_pair",
        "native_log_callback_renders_lazily",
        "native_terminal_returns_promise",
        "native_impossible_preserves_assertion_site",
        "native_read_preserves_tail_primitive",
        "native_write_preserves_tail_primitive",
        "native_pread_preserves_tail_primitive",
        "native_pwrite_preserves_tail_primitive",
        "native_read_bind_has_original_provider_frame",
        "native_write_bind_has_original_provider_frame",
        "native_mirror_finishes_before_resume",
        "native_fold_keeps_original_callback",
        "native_vector_step_has_word_sized_byte_length",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_paths': ('shell_paths', {
        'completed_canonical_forwards_resolved_string',
        'empty_missing_suffix_is_identity',
        'canonical_starts_with_normalization',
        'canonical_success_consumes_component',
        'canonical_failure_counts_only_suffix',
        'empty_count_keeps_accumulator',
        'count_consumes_component',
        'common_empty_keeps_other_path',
        'different_components_keep_original_tails',
        'parent_prefix_keeps_path_suffix',
        'no_files_keep_previous_status',
        'file_loop_consumes_first',
        'link_mode_uses_unfollowed_lookup',
        'exist_mode_requires_all_components',
        'strip_bypass_only_in_last_mode',
        'relative_base_resolves_after_file_success',
        'link_failure_is_silent',
        'single_missing_component_matches_extension',
        'quiet_failures_do_not_report',
        'missing_mode_uses_native_maximum',
        'missing_flag_wins_over_existing_and_follow',
        'ignored_relative_base_is_not_relative_to',
        'components_have_no_empty_suffix_items',
        'parent_components_match_removed_base_count',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'textutil_options': ('textutil_options', {
        'cat_entry_count',
        'head_tail_entry_count',
        'wc_entry_count',
        'sort_entry_count',
        'uniq_entry_count',
        'cut_entry_count',
        'tr_entry_count',
        'paste_entry_count',
        'comm_entry_count',
        'cmp_entry_count',
        'mktemp_entry_count',
        'checksum_entry_count',
        'diff_entry_count',
        'head_tail_numeric_key',
        'uniq_numeric_key',
        'diff_numeric_key',
        'head_label',
        'tail_label',
        'checksum_suffix',
        'ordinary_usage_status',
        'sort_usage_status',
        'cmp_usage_status',
        'output_success_status',
        'cat_declared_options',
        'head_tail_declared_options',
        'wc_declared_options',
        'sort_declared_options',
        'uniq_declared_options',
        'cut_declared_options',
        'tr_declared_options',
        'paste_declared_options',
        'comm_declared_options',
        'cmp_declared_options',
        'mktemp_declared_options',
        'checksum_declared_options',
        'diff_declared_options',
        'ordinary_numeric_defaults',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_persistence': ('pinbox_persistence', {
        'seen_projection_matches_command',
        'checkout_fields_match_command',
        'seen_reads_shared_record',
        'remember_keeps_both_map_stages',
        'remember_absent_write_is_done',
        'checkout_archive_precedes_trim',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'blk_policy': ('blk_policy', {
        'historical_chunk',
        'historical_cache_bound',
        'historical_bypass',
        'order_count_consumes_each_item',
        'order_count_matches_full_fold',
        'split_zero_shares_suffix',
        'split_empty_keeps_empty',
        'split_consumes_only_positive_prefix',
        'load_probes_cache_before_dimensions',
        'cache_hit_keeps_buffer_and_skips_effects',
        'successful_read_replaces_before_order',
        'empty_removal_preserves_continuation',
        'removal_visits_dropped_suffix_in_order',
        'small_order_skips_eviction',
        'overflowing_order_rereads_before_split',
        'nonpositive_iteration_is_done',
        'iteration_starts_at_destination_zero',
        'zero_iteration_does_not_load',
        'nonpositive_guest_read_skips_sector',
        'positive_guest_read_checks_sector',
        'zero_guest_sector_raises_before_buffer',
        'aligned_large_read_allocates_bypass',
        'small_read_uses_cache',
        'string_allocates_before_iteration',
        'load_read_keeps_bind_boundary',
        'guest_read_carries_only_following_action',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_system': ('kernel_system', {
        'interrupted_sleep_returns_eintr',
        'other_sleep_results_return_zero',
        'yield_has_closed_zero_mapper',
        'clock_resolution_rereads_nonzero_address',
        'gettimeofday_reads_real_before_arguments',
        'nanosleep_reads_pointer_before_timespec',
        'relative_sleep_reads_current_clock',
        'affinity_reads_length_before_address',
        'legacy_limit_reads_output_before_resource',
        'modern_limit_reads_output_before_resource',
        'usage_zeroes_full_abi_record',
        'times_divides_signed_native_clock',
        'random_reads_length_before_address_and_rechecks_result',
        'native_poke_runs_before_the_same_continuation', 'native_terminal_keeps_wait_mapper',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'workspace_snapshot': ('workspace_snapshot', {
        'original_node_limit_is_retained',
        'original_file_limit_is_retained',
        'original_total_limit_is_retained',
        'exclusions_are_caller_data',
        'supplied_name_is_excluded',
        'empty_exclusion_list_keeps_metadata',
        'nested_names_ignore_top_exclusions',
        'root_name_uses_supplied_exclusions',
        'root_child_keeps_name_verbatim',
        'child_lookup_precedes_path_construction',
        'root_directory_flattens_without_mode_read',
        'directory_mode_is_read_after_children_flatten',
        'file_length_precedes_total_update',
        'traversal_increments_count_before_kind',
        'exceeded_count_stops_before_kind',
        'empty_snapshot_encodes_version_only',
        'directory_wire_fields_are_ordered',
        'file_wire_fields_keep_raw_data',
        'root_lookup_precedes_walk',
        'missing_root_returns_failed_promise',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_read_native': ('shell_read_native', {'native_span_stops_at_bound'}, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_read': ('shell_read', {
        'native_record_maps_before_assignment',
        'absent_consumable_reads_stdin',
        'consumable_reads_cache_first',
        'cached_string_is_forwarded',
        'missing_cache_reads_stdin',
        'raw_input_skips_unescaping',
        'unescaping_allocates_buffer_first',
        'escaped_byte_is_emitted',
        'slash_sets_pending_escape',
        'emitted_byte_clears_pending',
        'pending_escape_emits_nothing',
        'eof_status_is_one',
        'found_status_is_zero',
        'no_variables_keeps_record_status',
        'empty_environment_uses_default_ifs',
        'empty_arguments_use_reply',
        'count_option_consumes_two',
        'delimiter_option_consumes_two',
        'eof_without_count_forwards_original_line',
        'record_store_preserves_cache_handle',
        'absent_cache_never_stores',
        'multiple_variables_set_before_advancing',
        'final_variable_beyond_end_is_empty',
        'exhausted_input_does_not_check_separator',
        'whitespace_requires_ifs_membership',
        'escaped_instruction_both_emits_and_clears',
        'trailing_escape_has_no_emission',
        'variable_assignment_consumes_first_name',
        'assignment_remainder_is_strictly_smaller',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_signal_calls': ('kernel_signal_calls', {
        'native_wait_maps_the_supplied_continuation',
        'native_sleep_maps_the_supplied_result',
        'pending_query_reads_only_pointer_first',
        'tgkill_reads_signal_before_tid',
        'other_signal_reads_signal_before_pid',
        'queue_probes_pending_before_interrupt',
        'thread_search_preserves_first_match_order',
        'empty_thread_search_has_no_field_effect',
        'suspend_search_reads_live_mask_per_signal',
        'empty_suspend_search_finishes_without_mask_probe',
        'zero_signal_checks_process_membership_first',
        'sigaction_captures_signo_before_pointers',
        'invalid_mask_reads_only_set_pointer_first',
        'mask_output_precedes_new_mask_input',
        'altstack_snapshots_old_tuple_before_pointer_checks',
        'suspend_captures_old_mask_before_memory_read',
        'resumed_suspend_reads_fresh_pending_list',
        'pending_query_writes_zero',
        'timed_wait_ignores_other_arguments',
        'sigreturn_uses_existing_frame_primitive',
        'absent_signal_is_restored_to_old_mask',
        'selected_signal_rereads_pending_before_filter',
        'null_invalid_mask_does_not_probe_heap_bound',
        'low_invalid_mask_does_not_probe_heap_bound',
        'sigkill_still_reads_mask_before_selection',
        'missing_new_mask_pointer_skips_how',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_wait': ('kernel_wait', {
        'native_wait_binds_original_pending',
        'native_futex_cleanup_uses_detached_providers',
        'wait_reads_alive_before_policy',
        'dead_wait_has_no_condition',
        'retry_preserves_condition_identity',
        'finite_wait_creates_change_before_sleep',
        'interrupt_checks_promise_before_waking',
        'cleanup_clears_interrupt_first',
        'successful_wake_does_not_remove_waiter',
        'cleanup_filter_uses_physical_primitive_order',
        'unit_mapper_is_closed',
        'futex_reads_arguments_in_declaration_order',
        'interrupt_mapper_is_built_before_wake_mapper',
        'wake_op_evaluates_second_wake_first',
        'missing_timespec_registers_infinite_deadline',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'guest_abi': ('guest_abi', {
        'guest_bounds_uses_the_checked_primitive',
        'guest_space_uses_the_checked_primitive',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'guest_memory': ('guest_memory', {
        'scalar_applies_before_advancing',
        'raw_poke_preserves_buffer_and_range',
        'untranslated_scalar_keeps_address',
        'paged_translation_calls_original_address',
        'paged_run_end_wraps_after_page',
        'no_space_pieces_calls_even_nonpositive_lengths',
        'translated_pieces_capture_space_once',
        'completed_pieces_do_not_call_callback',
        'no_space_strlen_calls_raw_directly',
        'translated_strlen_captures_space_once',
        'completed_action_stable',
        'active_piece_uses_original_offsets',
        'strlen_response_preserves_original_progression',
        'nonpositive_peek_has_no_primitive_effect',
        'untranslated_peek_forwards_raw_result',
        'nonpositive_poke_does_not_traverse',
        'read_piece_peeks_before_copy',
        'null_cstring_skips_length_and_peek',
        'null_vector_does_not_read_pointer',
        'word16_allocates_before_store_and_translation',
        'string_length_precedes_poke_conversion',
        'signed32_keeps_original_mask',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'tar_load': ('tar_load', {
        'load_starts_at_zero',
        'done_load_stable',
        'completed_pax_replaces_pending',
        'empty_association',
        'zero_size_has_no_padding',
        'exact_block_padding',
        'completed_installation_returns_unit',
        'completed_load_returns_count',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'tar_fields': ('tar_fields', {
        'pax_starts_at_zero',
        'completed_pax_stable',
        'pax_stops_at_end',
        'unterminated_cstr_retains_text',
        'terminated_cstr_keeps_prefix',
        'replacement_retains_original_byte_rule',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'elf_load': ('elf_load', {
        'parsed_record_keeps_native_headers',
        'interpreter_mapping_preserves_final_map_phase',
        'missing_interpreter_fails',
        'found_interpreter_retains_node',
        'no_headers_complete',
        'mismatched_ranges_fail',
        'mismatched_headers_fail',
        'empty_append_retains_right',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'elf_header': ('elf_header', {
        'disk_head_returns_provider_promise',
        'parsed_table_preserves_flat_result_and_header_list',
        'initial_read_size',
        'absent_disk_fails',
        'other_backing_fails',
        'memory_length_uses_signed_minimum',
        'zero_headers_complete',
        'completed_table_stable',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'elf_stack': ('elf_stack', {
        'stack_poke_precedes_exact_continuation', 'stack_failure_raises_native_exception',
        'original_stack_size_retained',
        'empty_aux_flattening',
        'empty_word_count',
        'empty_argv_moves_to_environment',
        'empty_environment_moves_to_fields',
        'completed_words_keep_stack_mapping',
        'finished_stack_stable',
        'auxv_ends_with_null_entry',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'elf_segments': ('elf_segments', {
        'native_segment_failure_builds_a_failed_promise', 'native_segment_raise_remains_synchronous',
        'native_skipped_copy_does_not_touch_guest',
        'no_headers_fail_without_effects',
        'empty_load_selection',
        'empty_claim_ranges',
        'empty_map_ranges',
        'missing_phdr_address_is_zero',
        'explicit_phdr_uses_its_address',
        'fresh_copy_never_zeroes_after_read',
        'shared_readonly_copy_skipped',
        'final_result_keeps_bias_and_break',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_transfer': ('shell_transfer', {
        "clone_child_table_write_follows_recursive_copy", "native_resolution_recovers_only_vfs_errors",
        "native_report_maps_original_provider",
        'clone_reads_kind_first',
        'directory_reads_table_size_before_allocating',
        'memory_reads_mode_before_copying_bytes',
        'copied_mtime_reads_live_source',
        'child_copy_precedes_insertion',
        'disk_handle_is_forwarded',
        'other_kind_handle_is_forwarded',
        'empty_sources_keep_status',
        'source_loop_consumes_first',
        'named_target_keeps_source_list',
        'target_option_consumes_two',
        'legacy_double_dash_is_discarded',
        'single_source_is_not_many',
        'two_sources_are_many',
        'file_cannot_overwrite_directory',
        'other_kind_can_overwrite_directory',
        'move_removes_before_adding',
        'preserve_skips_timestamp_override',
        'ordinary_copy_reads_clock_after_copy',
        'directory_copy_requires_recursive',
        'no_clobber_queries_before_parent',
        'source_resolution_follows_only_cp',
        'target_strip_does_not_grow_arguments',
        'dangling_long_target_is_discarded',
        'dangling_short_target_is_retained',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_runtime': ('kernel_runtime', {
        'first_batch_preserves_existing_quantum',
        'spawn_explicitly_detaches_unbounded_start',
        'dead_check_precedes_yield',
        'exhausted_batch_yields_then_restarts',
        'pending_signal_probe_precedes_guest_entry',
        'pending_delivery_does_not_insert_alive_recheck',
        'no_pending_enters_guest_directly',
        'guest_entry_precedes_esr_read',
        'syscall_counter_precedes_number_read',
        'guest_fault_handler_has_no_log',
        'other_error_logs_before_eio',
        'no_result_skips_pc_probe',
        'no_result_still_emits_enabled_result_log',
        'termination_dumps_before_live_init_and_pid_reads',
        'undefined_instruction_is_sigill',
        'data_abort_is_segv_maperr',
        'alignment_fault_is_sigbus',
        'floating_fault_is_sigfpe',
        'breakpoint_is_sigtrap',
        'unknown_fault_defaults_to_segv_zero',
        'illegal_instruction_address_uses_current_pc',
        'non_memory_fault_never_queries_hvm',
        'page_lookup_reads_live_hvm',
        'missing_page_space_does_not_populate',
        'existing_page_does_not_populate',
        'missing_page_populates_through_live_thread',
        'returned_syscall_continues_remaining_batch',
        'failed_syscall_state_is_forwarded',
        'pending_syscall_restarts_fresh_batch_after_finish',
        'native_page_continuation_is_outside_recovery',
        'native_scope_tails_into_provider',
        'native_ready_await_binds_original_promise',
        'native_runtime_restarts_without_budget',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'workspace_apply': ('workspace_apply', {
        'top_level_jj_is_guest_only',
        'top_level_git_is_guest_only',
        'ordinary_name_is_not_guest_only',
        'empty_directory_walk_keeps_node',
        'directory_reads_entries_before_find',
        'empty_build_continues_before_publication',
        'start_parses_before_any_tree_allocation',
        'publish_looks_up_after_detached_build',
        'missing_root_installs_whole_fresh_tree',
        'removal_checks_fresh_membership_first',
        'top_guest_children_skip_live_lookup',
        'nested_guest_children_are_updated',
        'directory_mode_is_read_after_children',
        'update_reads_fresh_kind_before_current',
        'non_directory_update_reuses_current_node_and_raw_kind',
        'empty_removal_list_has_no_table_effect',
        'removal_order_is_retained',
        'entry_path_is_read_before_components',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'workspace_protocol': ('workspace_protocol', {
        'historical_frame_limit',
        'historical_field_limit',
        'historical_entry_limit',
        'historical_file_limit',
        'historical_total_limit',
        'field_count_preserves_each_element',
        'integer_bytes_are_big_endian',
        'truncated_number_needs_no_byte_read',
        'excessive_count_stops_before_fields',
        'valid_count_starts_at_header_end',
        'complete_decoder_rejects_trailing_bytes',
        'complete_decoder_keeps_field_order',
        'path_splits_before_validation',
        'empty_path_is_rejected_before_nul_check',
        'nonempty_path_checks_nul_before_components',
        'empty_component_is_invalid',
        'dot_component_is_invalid',
        'dotdot_component_is_invalid',
        'ordinary_component_is_valid',
        'zero_permissions_are_valid',
        'all_permission_bits_are_valid',
        'non_permission_bits_are_rejected',
        'negative_permissions_are_rejected',
        'entries_decode_before_version_check',
        'finished_entries_keep_order',
        'incomplete_entry_is_rejected',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "cmd_root_runtime": ("cmd_root_runtime", {
        "getenv_uses_the_original_environment",
        "usage_uses_the_original_error_callback",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'cmd_helpers': ('cmd_helpers', {
        'empty_environment_is_absent',
        'first_environment_entry_wins',
        'lines_use_checked_final_empty_policy',
        'unlines_maps_before_concat',
        'too_short_prefix_skips_substring',
        'too_short_suffix_skips_substring',
        'drop_keeps_signed_native_substring',
        'empty_directory_keeps_name',
        'root_directory_has_one_separator',
        'absent_integer_uses_default',
        'present_integer_trims_before_parse',
        'mapped_usage_returns_original_value',
        'directory_table_is_observed_first',
        'entry_comparator_uses_only_names',
        'empty_generic_membership',
        'comparison_zero_stops_membership',
        'generic_filter_preserves_native_predicate_order',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "cmd_path_factory": ("cmd_path_factory", {
        "resolve_returns_the_original_node",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'cmd_path': ('cmd_path', {
        'read_resolution_catches_only_provider',
        'write_copy_precedes_raw_write',
        'stdin_read_skips_resolution',
        'read_other_path_resolves_first',
        'read_error_formats_only_resolve_failure',
        'read_character_is_empty',
        'read_directory_reports_error',
        'read_builtin_uses_image',
        'ordinary_read_has_closed_mapper',
        'writes_resolve_before_classification',
        'failed_write_resolve_tries_parent',
        'failed_parent_is_noent',
        'create_allocates_before_add',
        'character_write_has_no_effect',
        'truncate_precedes_bound_write',
        'append_reads_size_then_binds',
        'full_write_has_closed_mapper',
        'builtin_image_keeps_binary_header',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'stubs_policy_native': ('stubs_policy_native', {
        'lookup_uses_root_and_default_follow',
        'write_keeps_zero_source_offset',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'stubs_policy': ('stubs_policy', {
        'empty_prefix_matches',
        'nonempty_prefix_rejects_empty_argv',
        'wildcard_consumes_one_word',
        'empty_rule_table_has_no_match',
        'equal_length_keeps_first_rule',
        'nonmatching_rule_keeps_previous',
        'full_prefix_count_preserved',
        'newline_escape_preserved',
        'tab_escape_preserved',
        'escape_escape_preserved',
        'comment_line_has_no_buffer_effect',
        'unescape_allocates_original_capacity',
        'completed_unescape_reads_buffer',
        'cut_outside_input_has_no_substring_effect',
        'paired_git_option_consumes_two_words',
        'nonoption_git_suffix_is_unchanged',
        'prefix_words_preserve_filter_order',
        'file_rules_starts_with_lookup',
        'file_rule_wins_before_default_selection',
        'unmatched_empty_command_succeeds',
        'default_git_error_preserved',
        'record_append_orders_bytes_before_live_size',
        'run_binds_rule_loading',
        'install_maps_after_rule_loading',
        'empty_rule_lines_keep_filter_order',
        'empty_install_has_no_effect',
        'install_reads_rule_head_before_path_work',
        'runtime_completed_action_is_stable',
        'native_append_invokes_provider_then_continuation',
        'native_read_maps_only_after_provider',
        'native_map_catches_only_continuation',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'vfs_content': ('vfs_content', {
        'native_disk_read_preserves_raw_promise',
        'native_pread_uses_raw_mapping_callback',
        'native_materialization_keeps_nested_update_maps',
        'directory_size_is_one_page',
        'disk_size_keeps_reported_value',
        'file_mode_is_regular',
        'builtin_mode_is_regular',
        'symlink_mode_is_preserved',
        'character_dtype_is_preserved',
        'disk_capacity_requests_nothing',
        'materialized_bytes_precede_file_storage',
        'materialization_reads_kind_first',
        'existing_memory_returns_original_buffer',
        'materialization_nonfile_raises_synchronously',
        'nonfile_read_returns_failed_promise',
        'disk_read_is_direct',
        'memory_read_uses_logical_size',
        'zero_count_has_no_available_bytes',
        'beyond_eof_has_no_available_bytes',
        'pread_checks_size_before_second_kind',
        'memory_update_needs_no_materialization',
        'disk_update_materializes_same_node',
        'write_keeps_nested_map_boundary',
        'truncate_keeps_nested_map_boundary',
        'modification_reads_time_before_assignment',
        'new_file_allocates_bytes_before_node',
        'default_file_permissions_are_preserved',
        'write_file_creates_before_install',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'vfs_path': ('vfs_path', {
        'reverse_acc_preserves_list_order',
        'reverse_matches_original',
        'empty_parts_normalize_to_root',
        'parent_steps_clamp_at_root',
        'parent_step_removes_previous_component',
        'filtering_preserves_component_values',
        'split_matches_original_filter',
        'empty_components_are_dropped',
        'dot_components_are_dropped',
        'empty_canonical_path_is_root',
        'nonempty_canonical_path_is_unchanged',
        'exceeded_depth_precedes_normalization',
        'depth_forty_is_still_allowed',
        'empty_walk_returns_current_node',
        'unfollowed_final_component_is_not_inspected',
        'lookup_catches_only_at_resolve_boundary',
        'entries_reject_non_directories',
        'add_reads_directory_before_replace',
        'empty_mkdir_returns_current_node',
        'mkdir_does_not_normalize_dotdot',
        'install_splits_before_creating_parent',
        'empty_install_fails_before_mkdir',
        'native_split_passes_slash_and_original_text',
        'native_replace_advances_after_provider',
        'native_catch_boundary_keeps_body_and_handler',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'boot_screen': ('boot_screen', {
        'newline_appends_cr_then_lf',
        'other_bytes_are_preserved',
        'scan_advances_one_byte',
        'completed_screen_does_not_read_input',
        'initial_screen_begins_at_zero',
        'frame_keeps_label_verbatim',
    }, set()),
    'boot_jj': ('boot_jj', {
        'startup_reads_setting_first',
        'empty_setting_skips_lookup',
        'nonempty_setting_checks_executable',
        'missing_executable_warns',
        'jj_is_checked_before_git',
        'existing_jj_skips_git_check',
        'existing_git_skips_initialization',
        'absent_git_initializes',
        'initialization_reads_clock_before_run',
        'successful_init_runs_commit',
        'failed_init_drops_unused_output',
        'successful_completion_keeps_original_start',
        'failed_completion_keeps_error_untrimmed',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'boot_layout': ('boot_layout', {
        'existing_file_skips_writer',
        'missing_file_invokes_writer',
        'directory_order_is_historical',
        'device_order_is_historical',
        'directory_list_preserves_order',
        'device_mode_is_world_rw',
        'empty_directories_continue',
        'empty_devices_continue',
        'empty_builtins_continue',
        'builtins_use_bin_then_usr_bin',
        'builtin_mode_is_executable',
        'hosts_reads_broker_before_decision',
        'empty_broker_is_not_reread',
        'resolver_reads_only_when_invoked',
        'zone_makes_parent_before_write',
        'localtime_keeps_target_and_mode',
        'initial_tmp_mode_is_sticky',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_launch_native': ('shell_launch_native', {'initial_folder_uses_the_supplied_primitive'}, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_launch': ('shell_launch', {
        'native_direct_script_keeps_provider_promise',
        'empty_options_keep_state',
        'end_options_retains_arguments',
        'short_noexec_is_sticky',
        'plus_noexec_does_not_clear',
        'plus_command_does_not_enable',
        'short_flag_preserves_order',
        'noexec_skips_subshell',
        'executing_body_starts_subshell',
        'empty_flags_continue',
        'unknown_flag_does_not_set',
        'trap_is_cleared_before_status',
        'missing_trap_returns_status',
        'grok_reads_current_environment_first',
        'no_nul_empty_chunk_finishes',
        'nul_chunk_appends_before_finishing',
        'chunk_without_nul_appends_before_reading',
        'stop_flag_consumes_token',
        'short_option_indices_are_bounded',
        'named_option_consumes_two_arguments',
        'ignored_named_option_consumes_two_arguments',
        'short_option_step_consumes_argument',
        'option_parser_does_not_grow_arguments',
        'command_string_flag_is_sticky',
        'noexec_flag_is_sticky',
        'flag_reversal_is_separate_from_initialization',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_simple': ('shell_simple', {
        'native_inspect_finishes_view_scope_before_next',
        'native_assignment_map_borrows_action_during_entry',
        'native_cleanup_done_uses_shared_unit',
        'native_cleanup_reads_live_locals',
        'native_reset_precedes_choose',
        'native_report_uses_map',
        'native_redirect_keeps_labelled_primitive',
        'native_finalizer_wraps_body_and_cleanup',
        'native_catch_keeps_filter_phase',
        'native_direct_command_preserves_promise',
        'native_function_preserves_promise',
        'native_not_found_is_synchronous',
        'native_assignment_map_preserves_phase',
        'native_execution_has_no_budget',

        'empty_scan_prepares',
        'reset_precedes_dispatch',
        'empty_commands_still_expand_assignments',
        'assignment_only_applies_before_trace',
        'command_saves_before_applying',
        'append_reads_live_variable',
        'assignment_trace_outside_finalizer',
        'disabled_trace_does_not_write',
        'empty_exec_does_not_exit',
        'function_reads_positions_before_changing',
        'absent_function_raises_not_found',
        'missing_local_frames_do_not_restore',
        'saved_missing_binding_is_unset',
        'saved_existing_binding_is_restored',
        'read_empty_delimiter_is_nul',
        'plain_exec_persists',
        'exec_with_program_does_not_persist',
        'test_failure_reports_status_two',
        'test_success_boolean_status',
        'assignment_split_preserves_word_count',
        'assignment_split_retains_first_command',
        'accepted_assignment_step_consumes_word',
        'exec_flag_step_consumes_word',
        'command_word_scan_consumes_token',
        'function_cleanup_restores_positions_before_locals',
        'local_restore_keeps_captured_tail',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_patch': ('shell_patch', {
        'missing_begin_rejected',
        'empty_patch_success',
        'failed_operations_keep_status',
        'empty_operations_report_changes',
        'empty_context_matches_without_array',
        'exact_search_falls_back_to_trimmed',
        'trimmed_search_failure_finishes',
        'missing_context_skips_write',
        'command_reads_stdin_without_arguments',
        'command_uses_first_argument',
        'end_patch_stops_parsing',
        'failed_hunk_keeps_private_content',
        'move_deletes_before_building_write',
        'missing_delete_parent_continues',
        'position_search_retries_from_zero',
        'add_prepares_directory_before_recording',
        'tail_count_matches_length',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_program': ('kernel_program', {
        'native_done_returns_the_borrowed_value',
        'synchronous_done_finishes_without_a_promise',
        'native_map_keeps_the_continuation_synchronous',
        'synchronous_wait_preserves_the_original_assertion_site',
        'native_wait_binds_the_original_provider',
        'native_environment_consumes_before_continuing',
        'native_tail_failure_keeps_its_message',
        'native_join_starts_status_then_stderr_then_stdout',
        'empty_environment_remains_empty',
        'environment_bindings_are_reversed',
        'normal_exit_code',
        'signal_exit_code',
        'empty_argv_does_not_find_program',
        'drain_probes_live_buffer_before_writer_count',
        'exited_probes_live_status',
        'cleanup_checks_live_status_before_killing',
        'reaping_precedes_live_identifier_lookup',
        'child_space_is_reset_before_inherited_input',
        'inherited_stdin_reads_parent_fd_zero',
        'explicit_stdin_measures_before_pipe_allocation',
        'output_pipe_allocates_stdout_first',
        'run_child_probes_trace_before_exec',
        'env_parser_checks_first_equals_before_slicing',
        'empty_env_parser_restores_original_order',
        'standalone_run_creates_parent_before_buffers',
        'dummy_thread_defaults',
        'builtin_read_captures_descriptor_before_loop',
        'builtin_write_captures_descriptor_before_empty_check',
        'read_retry_projects_live_kind',
        'regular_read_probes_position_before_length',
        'empty_write_has_no_length_or_object_effect',
        'builtin_setup_constructs_dummy_before_env',
        'builtin_body_maps_after_shell_catch',
        'regular_read_uses_map_continuation',
        'tty_unready_wait_retains_captured_object',
        'empty_pipe_without_writers_returns_eof',
        'empty_pipe_with_writer_waits_without_fuel',
        'builtin_untraced_exit_masks_status',
        'builtin_traced_exit_logs_before_termination',
        'builtin_env_parse_follows_dummy_creation',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'search_command_native': ('search_command_native', {
        'parser_forwards_optional_numeric',
        'directory_reads_kind_once',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'search_command': ('search_command', {
        'empty_patterns_continue',
        'empty_operands_finish',
        'empty_directory_children_finish',
        'grep_parses_numeric_context',
        'first_operand_has_apply_scope',
        'first_child_has_apply_scope',
        'diagnostic_sets_error_first',
        'file_selection_is_live',
        'final_status_reads_errors_then_selection',
        'finished_status_stable',
        'empty_input_has_no_lines',
        'trailing_newline_removed_once',
        'rg_has_no_numeric_alias',
        'empty_extra_rule_files_finish',
        'empty_rule_names_finish',
        'rule_directory_is_live',
        'git_lookup_precedes_parent',
        'empty_rg_operands_finish',
        'first_rg_operand_has_apply_scope',
        'empty_rg_children_finish',
        'rg_file_selection_is_live',
        'rg_final_status_is_mapped_after_iteration',
        'binary_limit_is_original_probe_window',
        'binary_probe_reads_then_clears_selection',
        'failed_binary_probe_has_no_message',
        'empty_split_list_unchanged',
        'count_list_preserves_full_length',
        'binary_scan_matches_exact_span',
        'binary_span_within_input_and_window',
        'binary_lookup_reads_only_input',
        'binary_chunks_match_scan',
        'binary_test_matches_exact_window',
        'native_done_has_no_callback',
        'native_bind_leaves_continuation_unprotected',
        'native_map_catches_only_continuation',
        'native_apply_defers_action_body',
        'native_resolve_continuation_outside_catch',
        'native_emit_drops_unrelated_providers',
        'native_read_drops_unrelated_providers',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'find_command_native': ('find_command_native', {
        'empty_native_stream_does_not_write',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'find_command': ('find_command', {
        'empty_stream_reports_invalid_expression',
        'predicate_precedes_action',
        'predicate_error_raises_bad',
        'action_fallback_preserves_handle',
        'empty_expression_is_true_without_parse',
        'setup_failure_maps_report_to_one',
        'completion_is_deferred_to_traversal_bind',
        'error_prefix_is_find',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'textutil_transform_command': ('textutil_transform_command', {
        'default_uniq_input_is_stdin',
        'uniq_ignores_extra_operands',
        'uniq_reads_before_transform',
        'uniq_read_error_precedes_options',
        'cut_fields_have_precedence',
        'missing_cut_selection_precedes_reads',
        'too_many_tr_sets_precede_stdin',
        'empty_tr_sets_precede_stdin',
        'paste_read_errors_become_empty_columns',
        'cmp_reads_both_before_error_decision',
        'cmp_single_operand_names_missing_input',
        'completed_command_stable',
        'newline_cursor_matches_fold',
        'newline_cursor_reads_only_prefix',
        'empty_newline_cursor_keeps_count',
        'comm_reads_both_before_error_decision',
        'paste_reads_all_before_rendering',
        'tr_single_set_rejection_follows_stdin',
        'quiet_cmp_difference_skips_report',
        'equal_cmp_data_skips_eof_report',
        'newline_count_uses_exact_cursor_length',
        'integer_fields_trim_before_conversion',
        'cut_success_reports_zero',
        'uniq_write_status_is_zero',
        'uniq_stdout_status_is_zero',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'cmd_getopt': ('cmd_getopt', {
        'empty_start_builds_spec',
        'empty_spec_starts_scan',
        'finished_preserves_option_and_operand_order',
        'terminator_keeps_remaining_operands',
        'empty_identity_suffix_agrees',
        'mismatched_identity_is_ambiguous',
        'exact_long_first_wins',
        'exact_long_skips_ambiguity',
        'no_prefix_match_is_unknown',
        'numeric_acceptance_uses_original_tail',
        'numeric_failure_restarts_cluster',
        'completed_cluster_continues_arguments',
        'long_without_equals_keeps_complete_name',
        'long_equals_splits_at_native_index',
        'digit_keeps_native_byte_range',
        'prepared_entry_borrows_original_tuple',
        'parsed_outcome_preserves_lists',
    }, set()),
    'cmd_getopt_native': ('cmd_getopt_native', {
        'missing_stop_option_uses_false',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'boot_network': ('boot_network', {
        'native_connect_maps_with_detached_flow_providers',
        'native_udp_maps_reply_to_unit',
        'native_callback_invokes_before_shared_unit',
        'connect_parses_before_stack',
        'connection_success_wraps_flow',
        'connection_failure_formats_error',
        'read_data_copies_before_return',
        'read_eof_returns_without_conversion',
        'read_failure_formats_error',
        'write_copies_before_request',
        'write_success_skips_error_format',
        'write_failure_formats_error',
        'close_preserves_flow_handle',
        'udp_copies_then_reads_stack_then_parses',
        'udp_reply_is_ignored',
        'receive_copies_before_address_conversion',
        'listen_reads_stack_before_registration',
        'local_reads_stack_before_prefixes',
        'empty_prefixes_use_zero_address',
        'first_prefix_ignores_tail',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'kernel_events': ('kernel_events', {
        'native_done_returns_borrowed_value', 'native_wait_success_preserves_count',
        'native_wait_dead_is_distinct', 'native_wait_interrupt_is_distinct', 'native_wait_timeout_is_distinct',
        'empty_timer_fold_has_no_effect',
        'collection_allocates_fresh_zero_count',
        'packed_event_writes_mask_before_data',
        'collection_reads_current_mask_before_readiness',
        'eventfd_reads_flags_first',
        'timer_create_initializes_zero_state',
        'timer_set_reads_descriptor_first',
        'timer_get_does_not_read_descriptor',
        'epoll_create_allocates_table_before_flags',
        'epoll_control_reads_first_descriptor_argument',
        'adding_entry_checks_membership_first',
        'modifying_entry_checks_existing_registration',
        'collection_iterator_is_not_bounded_by_output_capacity',
        'addition_reads_generation_data_then_mask',
        'missing_target_delete_rereads_fd',
        'missing_target_add_does_not_read_event_pointer',
        'missing_target_control_reads_operation_first',
        'epoll_wait_reads_descriptor_first',
        'ppoll_reads_array_argument_first',
        'pselect_only_requests_timespec_argument',
        'epoll_filters_before_collecting_objects',
        'ppoll_allocates_indices_before_object_reads',
        'epoll_retry_keeps_captured_timer_bound',
        'ppoll_retry_refreshes_captured_objects_timer_bound',
        'epoll_dead_wait_returns_intr',
        'epoll_interrupted_wait_returns_intr',
        'ppoll_timeout_retries_without_new_object_membership',
        'epoll_timeout_retries_without_new_timer_bound',
        'empty_poll_objects_finishes_in_original_order',
        'empty_poll_scan_has_no_memory_effect',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_stream_command_native": ("textutil_stream_command_native", {
        "cursor_keeps_native_byte_providers",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'textutil_stream_command': ('textutil_stream_command', {
        'stream_store_precedes_callback',
        'wc_read_preserves_mapping_before_aggregation',
        'plain_cat_has_no_state_store',
        'head_stores_before_transform',
        'empty_files_read_stdin',
        'render_follows_diagnostics',
        'completed_wc_stable',
        'missing_reads_keep_summary',
        'verbose_header_overrides_quiet',
        'quiet_suppresses_automatic_headers',
        'cat_stores_transformation_state',
        'wc_diagnostics_precede_rendering',
        'tail_count_exact',
        'multiple_is_length_test',
        'single_is_length_test',
        'error_names_preserved',
        'argument_rewrite_preserves_order',
        'selected_count_bounded',
        'checked_count_vector_length',
        'checked_count_vector_bounded',
        'digit_cursor_matches_exact_span',
        'digit_cursor_reads_only_consumed_input',
        'digit_string_uses_exact_length',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    # Native.program itself references the existing primitive Int63 type.
    'sed_native': ('sed_native', {
        'option_arg_required_keeps_names', 'option_arg_optional_keeps_names',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'sed_root_runtime': ('sed_root_runtime', {'raise_layout_keeps_exception'},
                         {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'sed_runtime': ('sed_runtime', {
        'empty_label_lookup',
        'first_label_wins',
        'label_lookup_member',
        'pc_checks_live_length',
        'input_rechecks_live_index',
        'flush_snapshots_queue',
        'output_reads_pending',
        'final_writes_before_status',
        'range_store_active_before_end',
        'empty_flush_clears_after_snapshot',
        'preloaded_first_entry_wins',
        'joined_empty_file_adds_pending_separator',
        'empty_joined_input_is_empty',
        'lexical_cursor_progress',
        'script_error_is_sticky',
        'scripts_iteration_has_apply',
        'preload_iteration_has_apply',
        'writes_iteration_has_apply',
        'backup_without_star_appends',
        'backup_cursor_progress',
        'native_done_borrows_original_result',
        'native_failure_drops_providers_before_callback',
        'native_reference_store_precedes_continuation',
        'native_code_get_preserves_signed_index',
        'native_table_find_keeps_native_lookup',
        'native_buffer_append_precedes_continuation',
        'native_command_getopt_stays_synchronous',
        'native_command_read_bind_keeps_one_scope',
        'native_command_write_map_ignores_original_result',
        'native_command_apply_covers_action_invocation',
        'native_command_try_excludes_continuation',
        'backup_star_comparison_matches_numeric',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_walk': ('pinbox_walk', {
        'empty_relative_uses_root_directory',
        'root_child_uses_name',
        'root_vcs_names_are_skipped',
        'nested_vcs_names_are_kept',
        'empty_name_list_stays_empty',
        'completed_walk_stable',
        'read_completion_prepends_captured_mode',
        'skipped_names_keep_public_order',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'find_xargs': ('find_xargs', {
        'nonpositive_line_group_does_not_progress',
        'chunk_quotes_before_recursing',
        'chunk_unwinds_saved_current_result',
        'empty_chunk_finishes',
        'completed_invocations_keep_status',
        'run_uses_command_callback',
        'status_127_stops',
        'status_126_stops',
        'status_255_reports_with_map',
        'explicit_nul_delimiter_skips_unescape',
        'empty_replacement_cut_keeps_input',
        'quoted_literal_advances',
        'tail_filter_equivalent',
        'tail_append_equivalent',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_action_native": ("find_action_native", {
        "clears_before_emitting",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'find_action': ('find_action', {
        'compile_marks_action_before_reading_printf',
        'execute_marks_failure_before_continuing',
        'prune_does_not_set_action',
        'quit_does_not_set_action',
        'printf_sets_action_before_argument',
        'delete_sets_depth_after_action',
        'missing_exec_argument_has_original_error',
        'empty_exec_command_rejected',
        'noop_has_no_effect',
        'exec_flushes_before_substitution',
        'missing_delete_parent_is_false',
        'empty_flush_has_no_output',
        'failed_batch_marks_status',
        'successful_batch_keeps_status',
        'tail_filter_equivalent',
        'tail_append_equivalent',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'boot_setup': ('boot_setup', {
        'startup_requests_network_first',
        'read_requests_block_before_inspecting_result',
        'successful_block_read_finishes',
        'failed_block_read_requests_formatting',
        'ready_setup_keeps_handles',
        'setup_failure_is_stable',
        'missing_backend_port_rejected',
        'extra_backend_part_rejected',
        'backend_port_converts_before_getters',
        'empty_backend_returns_none_through_return_boundary',
        'reported_read_error_uses_primitive_rejection',
        'fetched_workspace_maps_before_bind',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'boot_run': ('boot_run', {
        'zero_wait_status_exits_zero',
        'wait_exit_byte_is_decoded',
        'signaled_status_adds_shell_offset',
        'successful_checkpoint_keeps_code',
        'failed_checkpoint_changes_zero_only',
        'failed_checkpoint_keeps_nonzero',
        'driver_delay_precedes_keys',
        'successful_checkpoint_returns_true',
        'failed_checkpoint_logs_before_false',
        'dump_console_text_is_deferred_until_log_returns',
        'dump_child_keeps_root_separator',
        'quiet_final_console_skips_screen',
        'zero_timeout_picks_only_main',
        'positive_timeout_rereads_setting',
        'startup_reads_image_bounds_first',
        'terminal_notification_precedes_console',
        'native_driver_waits_before_keys',
        'native_dump_file_remains_mapped',
        'native_outcome_pick_binds_provider',
        'native_checkpoint_preserves_catch_and_map',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_hunks': ('pinbox_hunks', {
        'no_first_header_has_empty_hunks',
        'no_second_header_has_empty_hunks',
        'two_headers_keep_exact_suffix',
        'last_missing_line_has_marker',
        'hunk_stages_retain_order_and_context',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_wait": ("pinbox_wait", {
        "negative_poll_count_is_zero", "excessive_poll_count_is_fifty_five", "exact_poll_cap_preserved",
        "failed_recovery_has_no_request", "successful_recovery_preserved", "failed_status_is_unfinished",
        "finished_wait_stable", "initial_wait_reads_live_clock",
        "native_error_unpack_borrows_message", "native_found_mapping_is_inside_apply",
        "native_finished_mapping_is_unwrapped",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_sort_command_native": ("textutil_sort_command_native", {
        "stable_uses_checked_comparator", "hash_uses_exact_pair_comparison",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_sort_command": ("textutil_sort_command", {
        'default_input_is_stdin',
        'input_errors_reset_status',
        'successful_input_uses_max',
        'input_iteration_is_protected',
        'completed_inputs_stable',
        'last_option_value_wins',
        'collect_empty_input_unchanged',
        'finished_sort_stable',
        'check_ignores_input_status_when_ordered',
        'successful_output_file_retains_input_status',
        'stdout_translates_input_error_to_two',
        'global_key_collection_preserves_order',
        'tail_list_count_exact',
        'hashed_pair_places_hash_first',
        'hashed_pair_borrows_payload',
        'hash_sort_uses_whole_pair_comparator',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_command': ('pinbox_command', {
        'native_output_maps_the_original_reply', 'native_missing_file_uses_return_none',
        'known_identifier_error_keeps_id',
        'empty_seen_list_remembers',
        'missing_checkout_is_rejected',
        'completed_command_stable',
        'empty_install_has_no_vfs_effect',
        'invalid_identifier_skips_actions',
        'remembered_identifier_does_not_write',
        'empty_reply_skips_json_parse',
        'empty_arguments_show_help_with_failure',
        'explicit_help_has_success',
        'command_arguments_require_configuration',
        'read_file_looks_up_from_root',
        'caught_failure_keeps_prefix_and_status',
        'malformed_checkout_error_uses_empty_object',
        'decoded_checkout_error_is_preserved',
        'valid_identifier_has_no_error',
        'wait_selection_keeps_arguments',
        'nonwait_selection_keeps_original',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_policy": ("boot_policy", {
        "restricted_egress_exactly_matching_rule", "malformed_egress_address_denied",
        "restricted_egress_monotone", "empty_egress_policy_is_unrestricted",
        "completed_words_do_not_read_buffer", "words_more_advances", "escape_more_advances",
        "completed_escape_reads_contents", "empty_base_preserves_extra", "enter_key_is_carriage_return",
        "default_environment_has_ten_bindings", "unrestricted_egress_skips_address", "empty_rules_have_no_conversions",
        "split_more_advances", "empty_step_list_stays_empty", "wait_at_zero_still_reads_screen",
        "successful_wait_needs_no_sleep", "original_wait_guard_retained",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_traversal_factory": ("find_traversal_factory", {"checked_resolve_uses_native_catch"}, {
        "Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_traversal": ("find_traversal", {
        "roots_use_ordered_iteration", "traversal_establishes_catch_first", "missing_path_sets_status_before_flush",
        "failed_check_skips_evaluation", "depth_first_skips_before_check", "depth_first_checks_after_children",
        "successful_check_maps_evaluation", "missing_starting_path_has_no_lookup_after_failure", "completed_work_returns",
        "unhandled_error_stays_a_failure",
        "more_advances_via_the_existing_step", "terminal_preserves_evaluator_entry",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_policy": ("tty_policy", {
        "native_dimensions_follow_live_snapshot", "native_complete_action_has_no_storage_effect",
        "zero_not_readable", "negative_not_readable", "one_readable",
        "zero_flags_disabled", "creation_allocates_utf8_first", "termios_allocates_36_bytes",
        "empty_controls_complete", "finished_policy_stable", "empty_grid_finishes_buffer",
        "control_offsets_advance", "default_dimensions_retained",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_redirection': ('shell_redirection', {
        'empty_scan_keeps_state',
        'initial_stdout_is_outer',
        'initial_stderr_is_outer',
        'initial_input_is_outer',
        'null_sink_needs_no_buffer',
        'stdout_sink_uses_current_value',
        'stderr_sink_uses_current_value',
        'closed_source_is_null',
        'zero_descriptor_does_not_change_outputs',
        'new_file_keeps_buffer_handle',
        'word_scan_consumes_one',
        'stderr_duplicate_reads_current_stdout',
        'malformed_input_descriptor_keeps_previous',
        'new_file_keeps_inputs',
        'expanded_heredoc_keeps_slot_handle',
        'heredoc_input_has_precedence',
        'descriptor_only_keeps_piped_flag',
        'missing_contents_are_empty',
        'persist_keeps_channels_on_cleanup',
        'ordinary_cleanup_restores_channels_first',
        'missing_parent_keeps_legacy_piped_behavior',
        'missing_input_restores_both_fields',
        'append_skips_precreation',
        'empty_flush_keeps_body_status',
        'flush_visits_first_buffer_first',
        'delimited_descriptor_reads_one_byte',
        'undelimited_descriptor_reads_chunk',
        'persistent_read_gets_offset_first',
        'persistent_input_targets_stdin',
        'input_file_validation_reexpands',
        'file_writer_keeps_buffer_handle',
        'persistent_allocation_and_channel_order',
        'persistent_thunk_defers_path',
        'persistent_read_prepares_mapper_before_force',
        'persistent_read_reuses_selected_lazy_handle',
        'persistent_reader_forwards_original_count',
        'native_scan_inspects_before_resumption', 'native_slice_reads_before_resumption',
        'native_substring_borrows_signed_arguments', 'native_slice_store_precedes_completion',
        'native_file_result_uses_map', 'native_outer_input_is_borrowed',
        'native_expanded_heredoc_loads_before_encoding', 'native_missing_writer_preserves_not_found',
        'native_cleanup_store_precedes_next', 'native_precreate_protects_invocation_only',
        'native_parent_catches_invocation_only', 'native_post_scan_uses_bind',
        'native_post_finalizes_after_body', 'native_flush_apply_includes_contents', 'native_post_report_maps_status',
        'native_descriptor_writer_projects_provider', 'native_buffer_writer_projects_provider',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_diff_command": ("textutil_diff_command", {
        'finished_command_stable',
        'empty_work_finishes',
        'iteration_uses_resolved_barrier',
        'missing_left_precedes_missing_right',
        'missing_right_precedes_directory',
        'obsolete_unified_rewritten',
        'empty_line_is_blank',
        'vertical_tab_is_not_blank',
        'file_comparison_loads_both',
        'directory_iteration_is_protected',
        'last_missing_newline_marked',
        'nonlast_line_unmarked',
        'prepared_unified_uses_native_leaf',
        'prepared_context_uses_native_leaf',
        'prepared_brief_uses_native_leaf',
        'prepared_identical_uses_native_leaf',
        'prepared_recursive_uses_native_leaf',
        'prepared_new_file_uses_native_leaf',
        'prepared_ignore_blank_uses_native_leaf',
        'prepared_labels_uses_native_leaf',
        'prepared_flags_uses_native_leaf',
        'prepared_version_uses_native_leaf',
        'prepared_unsupported_uses_native_leaf',
        'prepared_key_strip_cr_uses_native_leaf',
        'prepared_key_ignore_case_uses_native_leaf',
        'prepared_key_all_space_uses_native_leaf',
        'prepared_key_space_change_uses_native_leaf',
        'prepared_key_trailing_space_uses_native_leaf',
        'keyed_line_preserves_last_line_test',
        'mapped_keys_keep_generic_mapi',
        'prepared_changes_preserve_pipeline',
        'prepared_blank_slices_before_scan',
        'prepared_unified_render_uses_converted_blocks',
        'prepared_normal_render_uses_converted_blocks',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int", "Corelib.Floats.PrimFloat.float"}),
    "pinbox_bid": ("pinbox_bid", {
        "empty_path_lookup", "first_duplicate_path_selected", "empty_path_list",
        "completed_bid_stable", "failed_bid_stable", "finished_files_keep_order",
        "rejected_path_skips_contents",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_stream_native": ("tty_stream_native", {
        'output_reads_current_callback',
        'change_reads_current_callback',
        'parser_changes_rebuild_variant_wrapper',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_stream": ("tty_stream", {
        'native_stream_loop_has_no_transition_budget',
        'native_stream_output_precedes_continuation',
        'native_stream_screen_keeps_call_through_provider',
        'native_stream_type_borrows_incoming_text',
        "write_reads_output_flags_first", "read_measures_input_first", "empty_feed_has_no_effect",
        "empty_type_finishes", "feed_reads_current_parser", "finished_stream_stable",
        "carriage_return_checks_input_flag", "echo_reads_live_local_flags", "finished_read_preserves_value",
        "reply_appends_before_notification",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_predicate_factory": ("find_predicate_factory", {
        "empty_directory_reads_native_table",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_predicate": ("find_predicate", {
        'follow_updates_the_existing_reference',
        'age_preserves_strict_scalar_order',
        "unknown_predicate_is_unhandled", "true_predicate", "false_predicate",
        "follow_mutation_is_explicit", "depth_mutation_is_explicit", "any_zero_permission_matches",
        "missing_reference_has_original_error", "inode_is_observed_at_evaluation", "age_conversion_is_one_native_expression",
        "directory_executable_skips_mode", "user_argument_consumption_is_explicit", "group_argument_consumption_is_explicit",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_archive": ("pinbox_archive", {
        "run_consumes_the_checked_archive_actions",
        "empty_archive_starts_at_zero", "selected_archive_filters_after_parsing", "empty_selection_preserves_order",
        "zero_size_advances_one_block", "finished_archive_stable", "failed_archive_stable",
        "unsafe_path_keeps_original_name", "parent_path_part_rejected",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "regex_parser_group": ("regex_parser_group", {"group_uses_unnamed_call"}, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "regex_parser": ("regex_parser", {
        "absent_class_rejected", "lowercase_hex_digit", "ordinary_escape_absent",
        "rust_only_digit_class", "empty_bracket_fails", "interval_digit_step_advances",
        "hex_escape_does_not_rewind", "bracket_element_advances", "bracket_step_advances",
        "capturing_group_increments_count", "noncapturing_group_keeps_count", "group_entry_saves_outer_context",
        "empty_regex_builds_sequence", "rust_lazy_quantifier_advances", "bre_quantifier_keeps_question_literal",
        "case_disabled_keeps_ast", "rust_compile_keeps_preference", "fixed_literal_without_case",
        "finish_flags_advances", "flags_step_advances", "flags_fold_tracks_i",
        "flags_fold_tracks_dash", "flags_nonempty_preserved", "nonempty_flag_prefix_marked",
        "flags_case_summary_equivalent",
        "native_scan_terminal_keeps_parser_result", "native_scan_publishes_position_before_advancing",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_network": ("kernel_network", {
        "native_data_reply_borrows_the_payload",
        "native_eof_reply_uses_the_nullary_branch",
        "native_error_reply_borrows_the_message",
        "native_connected_flow_borrows_the_flow",
        "native_completion_returns_synchronously",
        "native_control_terminal_keeps_its_exact_result",
        "native_invalid_argument_keeps_its_message",
        "native_register_lookup_precedes_advancement",
        "native_connection_completion_has_the_original_map_boundary",
        "native_detach_maps_to_unit_inside_its_callback",
        "initial_socket_has_no_flow", "initial_socket_has_no_peer", "initial_socket_is_disconnected",
        "initial_socket_error_zero", "initial_socket_generation_zero", "socketpair_allocates_buffer_before_registers",
        "socket_reads_domain_first", "connect_reads_descriptor_argument_first", "bind_reads_descriptor_argument_first",
        "pump_error_sets_error_before_eof", "pump_data_appends_before_generation", "pump_has_unbounded_read_step",
        "connection_failure_logs_before_mutation", "connection_success_stores_flow_first", "initial_socket_port_zero",
        "initial_socket_not_eof", "blocking_connect_returns_original_promise", "nonblocking_connect_detaches_before_einprogress",
        "sendto_reads_descriptor_first", "recvfrom_reads_descriptor_first", "message_reads_descriptor_first",
        "negative_iov_count_keeps_native_failure", "first_iov_size_precedes_base", "empty_gather_is_empty",
        "gather_reads_first_buffer_before_rest", "dns_at_end_does_not_read_byte", "dns_zero_label_stops",
        "no_message_source_clears_name_length", "empty_message_receive_still_clears_control_and_probes_object", "zero_send_destination_skips_address_decode",
        "ordinary_receive_rechecks_object_after_read", "zero_receive_destination_skips_reply", "dns_separator_precedes_slice_request",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_protocol': ('pinbox_protocol', {
        'native_protocol_finalize_uses_live_close',
        'native_pinbox_network_reply_maps_provider',
        'empty_response_starts_with_boundary_scan',
        'eof_finishes_collection',
        'read_error_keeps_message',
        'completed_collection_stable',
        'exchange_checks_egress_first',
        'original_maximum_retained',
        'informational_status_rejected',
        'success_status_accepted',
        'redirect_status_rejected',
        'call_constructs_timer_first',
        'exchange_follows_timer',
        'timeout_message_is_deferred',
        'successful_reply_keeps_decoded_value',
        'malformed_success_reply_keeps_trimmed_error_object',
        'parse_failure_keeps_position_message',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_root_runtime": ("tty_root_runtime", {
        "window_rows_are_committed_before_columns",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_screen": ("tty_screen", {
        "native_screen_replies_before_continuing", "native_screen_loop_uses_live_state",
        "clamp_reads_current_state", "zero_scroll_has_no_effect", "negative_scroll_has_no_effect",
        "empty_modes_finish", "finished_screen_stable", "empty_params",
        "empty_osc_unanswered", "erase_last_cell_finishes", "glyph_reads_wrap_before_storage",
        "resize_allocates_before_state", "copy_reads_source_before_target", "private_keyboard_query_unanswered",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "findx_root_runtime": ("findx", {
        "successful_parse_returns_original_payload", "catches_only_the_native_bad_constructor",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_expression_native": ("find_expression_native", {
        "primary_observes_written_stream",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_expression": ("find_expression", {
        "empty_selection_uses_current_directory", "no_follow_overrides_follow", "debug_option_consumes_operand",
        "bare_dash_is_path", "missing_primary_is_requested", "missing_close_reports_original_error",
        "wrong_close_is_consumed", "explicit_action_suppresses_default", "absent_action_appends_print",
        "primitive_evaluation_is_direct", "not_uses_map", "comma_sequences_with_bind",
        "negation_consumes_token", "explicit_and_consumes_token",
    }, set()),
    "search_walk_runtime": ("search_walk_runtime", {
        "search_runtime_exports_one_provider_record",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_walk": ("search_walk", {
        "quiet_selected_skips_file", "list_files_precedes_quiet", "regular_file_requests_read",
        "unfollowed_symlink_skipped", "resolved_directory_skips_name_filters", "other_rg_nodes_skipped",
        "quiet_selected_skips_operand", "nonrecursive_directory_rejected", "found_git_stops",
        "root_git_stops", "directory_limit_skips_filters", "file_limit_skips_filters",
        "no_required_git_skips_lookup",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_format_native": ("find_format_native", {
        "permissions_read_mode_before_kind",
        "timestamp_uses_raw_optional_conversion",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_format": ("find_format", {
        "native_format_finishes_without_extra_step",
        "native_format_has_no_iteration_budget",
        "equal_comparison_is_word_equality", "zero_permissions", "builtin_kind_is_file",
        "empty_symbolic_permission_finishes", "finished_format_uses_buffer_contents", "escaped_newline",
        "unknown_escape_retained", "width_dot_is_retained", "decimal_size_prefix",
        "format_literal_advances", "permission_more_advances", "width_scan_advances",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_options": ("search_options", {
        "absent_option", "absent_value", "absent_values",
        "grep_defaults_basic", "rg_defaults_sensitive", "explicit_heading_disabled_by_vimgrep",
        "quiet_match_overrides_grep_errors", "list_files_status_zero", "type_without_separator_unchanged",
        "empty_type_request_has_no_globs", "empty_type_request_has_no_unknown", "disabled_ignores_read_no_rule_files",
        "list_files_needs_no_pattern", "empty_pattern_files", "one_pattern_file_keeps_lines",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_checksum": ("textutil_checksum", {
        "empty_listing_ignored", "binary_listing_marker_removed", "extra_listing_space_kept",
        "unknown_digest_is_blake2b", "default_inputs_read_stdin", "finished_checksum_stable",
        "missing_status_does_not_suppress_output", "ignored_missing_still_increments",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_mktemp": ("textutil_mktemp", {
        "fresh_mktemp_reads_rng_first", "empty_random_name_has_no_draws", "random_name_draw_bound",
        "final_collision_still_looks_up", "empty_template_has_zero_suffix", "trailing_x_count_bounded",
        "empty_directory_join_keeps_name",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_seq": ("textutil_seq", {
        "finished_result_keeps_output", "failed_result_keeps_diagnostic",
        "finished_sequence_stable", "failed_sequence_stable", "empty_sequence_has_no_output",
        "first_dot_controls_decimals", "missing_sequence_argument_message", "original_sequence_limit_retained",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_select_native": ("search_select_native", {
        "forwards_explicit_glob_flags", "verdict_uses_original_rule_list",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_select": ("search_select", {
        "empty_ignore_text", "comment_rule_ignored", "bare_directory_marker_ignored",
        "empty_ignore_verdict", "directory_rule_skips_file", "missing_base_keeps_verdict",
        "empty_globs_preserved", "positive_glob_does_not_exclude_directory", "empty_grep_filters_accept",
        "space_strip_progress",
    }, set()),
    'pinbox_config': ('pinbox_config', {
        "run_exports_the_checked_effect",
        'configuration_reads_file_first',
        'literal_quad_skips_hosts',
        'named_host_reads_hosts',
        'empty_config_has_no_fields',
        'empty_environment_uses_file',
        'empty_environment_value_uses_file',
        'first_environment_binding_selected',
        'empty_identifier_rejected',
        'hyphen_identifier_accepted',
        'zero_mode_not_executable',
        'split_empty_has_one_part',
        'config_key_requires_space',
        'configured_reads_canonical_file',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'search_output': ('search_output', {
        'writes_state_before_continuation', 'terminal_write_returns_raw_promise',
        'passthru_skips_matcher',
        'explicit_limit_preserved',
        'quiet_start_selected',
        'empty_quiet_finishes',
        'quiet_step_advances',
        'count_step_advances',
        'reached_count_limit_skips_matcher',
        'completed_format_flushes',
        'completed_before_range_has_no_effect',
        'text_files_bypass_binary_probe',
        'unmatched_binary_has_no_message',
        'previous_selection_survives_binary',
        'span_count_preserves_full_length',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_date_native": ("textutil_date_native", {
        "scanner_faults_are_recovered_at_the_absolute_boundary",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_date": ("textutil_date", {
        "date_reference_invokes_before_resuming",
        'empty_date_is_now',
        'now_is_now',
        'final_date_reads_clock',
        'empty_format_emits_nothing',
        'unknown_unit_rejected',
        'plural_day_is_day',
        'successful_seconds_scan_stops_fallback',
        'invalid_calendar_stops_fallback',
        'failed_seconds_scan_uses_minutes',
        'universal_flag_preserves_options',
        'missing_date_operand_rejected',
        'unknown_directive_preserved',
        'calendar_missing_time_borrows_epoch',
        'calendar_present_time_borrows_handle',
        'weekday_sunday_is_zero',
        'weekday_monday_is_one',
        'weekday_tuesday_is_two',
        'weekday_wednesday_is_three',
        'weekday_thursday_is_four',
        'weekday_friday_is_five',
        'weekday_saturday_is_six',
        'weekday_schema_preserves_order',
        'missing_january_first_is_one',
        'present_january_first_adds_wrapping_one',
        'absolute_seconds_selects_only_seconds',
        'absolute_minutes_selects_only_minutes',
        'absolute_day_selects_only_day',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_match_native": ("search_match_native", {
        "capture_getter_uses_the_empty_fallback",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_match": ("search_match", {
        "empty_pattern_split", "empty_patterns_flatten", "explicit_icase_wins",
        "collecting_matches_continues_the_checked_step", "completed_replacement_keeps_its_text",
        "failed_pattern_skips_primitive", "empty_spans", "replacement_emit_resets_scanner",
        "past_end_match_skips_engine", "rejected_span_not_emitted", "empty_line_replacement_has_one_slice",
        "disabled_word_uses_native_test", "word_test_uses_group_existence", "replacement_name_moves_or_normalizes",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_filesystem": ("kernel_filesystem", {
        "empty_path_is_relative", "slash_path_is_absolute", "empty_path_parts_preserved",
        "proc_descriptor_tail_preserved", "negative_range_sorts_before_zero", "nonpositive_map_ignored",
        "first_positive_map_ends_with_native_add", "absolute_directory_ignores_descriptor", "empty_stack_list_does_not_read_registers",
        "empty_map_lines_finish", "proc_self_exe_has_no_synthetic_contents", "proc_thread_self_exe_has_no_synthetic_contents",
        "open_starts_by_normalizing", "open_syscall_reads_path_first", "stat_syscall_reads_path_first",
        "readlink_capacity_precedes_output_pointer", "two_directory_arguments_read_old_first", "absolute_two_directory_reads_new_second",
        "missing_fchdir_is_not_directory", "mkdir_reads_path_first", "unlink_reads_path_first",
        "symlink_reads_target_first", "truncate_reads_descriptor_argument_first", "statfs_preserves_complete_write_order",
        "memfd_creates_node_before_reading_name", "finish_is_immediate_return", "chdir_reads_cwd_after_path_expansion",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'pinbox_json_native': ('pinbox_json_native', {
        'native_parse_has_unbounded_driver',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_json": ("pinbox_json", {
        'native_parse_preserves_success_value',
        'native_quote_preserves_completed_text',
        "end_of_input_rejected", "empty_object", "missing_member",
        "first_duplicate_selected", "incomplete_hex_does_not_advance", "invalid_hex_advances_four",
        "ordinary_string_byte_advances", "number_byte_advances", "advance_preserves_source",
        "advance_position_monotone", "ascii_utf8_single_byte", "quote_plain_byte_advances",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "allocator": ("allocator_policy", REQUIRED_PROPERTIES, TRUSTED_ASSUMPTIONS),
    "shell_parser": ("shell_parser", {
        "take_preserves_suffix", "take_advances_position", "take_empty_unchanged",
        "skip_separators_suffix", "redirections_suffix", "zero_fuel_rejects_command",
        "zero_fuel_rejects_script",
    }, set()),
    "shell_words": ("shell_words", {
        "empty_name_rejected", "name_start_is_name_character", "assignment_name_valid",
        "empty_assignment_rejected", "display_character_stable", "display_empty",
        "empty_shell_quote", "empty_backslash_quote",
        "map_tail_equivalent",
        "in_assignment_requires_assignment", "ansi_empty", "ansi_single_byte", "zero_digit_budget_unchanged",
    }, set()),
    "shell_scan": ("shell_scan", {
        "quote_end_in_bounds", "close_paren_in_bounds", "close_brace_in_bounds",
        "find_byte_in_bounds",
        "scan_while_monotone", "tilde_prefix_bounds",
        "ansi_quote_end_in_bounds", "scan_dollar_in_bounds",
    }, set()),
    "shell_encode": ("shell_encode", {
        "empty_encoding", "zero_encoding_budget_rejected", "terminal_encoding_preserves_output",
        "literal_emission_preserved", "marker_emission_enclosed",
    }, set()),
    "shell_lexer": ("shell_lexer", {
        "delimiter_empty_unquoted", "delimiter_empty_text", "trim_end_in_bounds",
        "collect_body_in_bounds", "body_after_input_empty",
        "empty_lexer", "zero_lexer_budget_rejected", "flush_word_preserves_slots",
        "flush_word_finishes_word", "token_preserves_slots", "heredoc_allocates_one_slot",
        "finish_lexer_preserves_slots",
    }, set()),
    "shell_arith": ("shell_arith", {
        "native_arithmetic_write_precedes_the_next_transition",
        "empty_tokenization", "zero_token_budget_rejected", "completed_tokenization_preserves_tokens",
        "zero_digit_value", "explicit_base_empty_value",
        "empty_evaluation", "zero_parser_budget_rejected", "inactive_read_has_no_effect",
        "inactive_assignment_has_no_effect", "inactive_store_has_no_effect", "live_zero_divisor_rejected",
        "inactive_zero_divisor_is_zero", "zero_exponent_is_one",
        "binding_preserves_write_order", "binding_preserves_read_order",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_output": ("shell_output", {
        "empty_options", "option_terminator_consumed", "empty_echo", "echo_stop_preserves_prefix",
        "unknown_echo_escape_preserved", "printf_stop_preserves_output", "empty_printf",
        "unconsumed_format_finishes", "empty_integer_is_zero", "quoted_integer_is_byte",
        "absent_integer_is_zero", "missing_string_argument_empty", "negative_string_precision_rejected",
        "left_pad_keeps_text_first", "option_bundle_keeps_first_flag",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_fields_native': ('shell_fields_native', {
        'substitution_binds_before_advancing',
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_fields": ("shell_fields", {
        'finish_fields_borrows_final_list',
        'empty_path_name_invokes_original_error',
        'marked_dispatch_invokes_only_variable',
        "empty_marked_finishes", "quoted_special_preserved", "unquoted_separator_marked",
        "quoted_at_returns_positions", "pattern_mode_returns_one_pattern", "no_fields_no_glob",
        "empty_fields_without_literal_disappear", "literal_preserves_empty_field", "home_uses_first_binding",
        "tilde_plus_uses_current_directory", "missing_home_uses_agent", "substitution_newlines_removed",
        "empty_path_uses_relative_root", "root_join_has_one_slash", "empty_directory_filter_finishes", "empty_name_rejected",
        "marker_payload_remainder_bounds", "marked_step_consumes_input",
    }, set()),
    "shell_expand": ("shell_expand", {
        "empty_parameter", "parameter_name_end_in_bounds", "zero_replacement_scan_budget",
        "longest_match_bounds", "match_at_in_bounds", "empty_pattern_preserved", "empty_case_preserved",
        "nounset_disabled_preserves_fallback", "failed_slice_arithmetic_is_zero",
        "default_assignment_orders_write", "nonnull_default_preserves_value",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_policy": ("kernel_policy", {
        "closed_pipe_read_hangup", "regular_object_ready", "timer_with_ticks_avoids_clock",
        "disarmed_epoll_quiet", "dead_wait_has_no_effect", "empty_shared_lookup",
        "empty_mirror_plan", "empty_range_removal", "empty_reservations_reject",
        "ready_wait_condition_has_no_further_effect", "interrupted_wait_has_no_clock_effect",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_syscall": ("kernel_syscall", {
        "tree_exactly_declared", "declared_entries_match_tree", "zero_call_is_unknown", "negative_call_is_unknown",
        "maximum_call_is_unknown", "clone3_compatibility_return", "high_madvise_selected",
        "invalid_signal_mask_selected",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_abi_runtime": ("kernel_abi_runtime", {
        "assembly_is_fully_bound_before_execution",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_abi": ("kernel_abi", {
        "stat_clears_before_fields", "statx_clears_before_fields",
        "stat_converts_timestamp_once", "statx_converts_timestamp_once",
        "null_timespec_has_no_read", "null_timespec_performs_no_memory_access", "timespec_nanoseconds_read_first", "uname_clears_before_first_field",
        "timespec_never_converts_timestamp", "uname_never_converts_timestamp",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_signal": ("kernel_signal", {
        "handler_zero_has_no_context_effect", "handler_one_has_no_context_effect",
        "empty_pending_has_no_effect", "sigreturn_requests_stack_pointer_first",
        "removed_pending_has_no_selected_number", "sigchld_default_ignored",
        "sigkill_default_terminates", "binding_preserves_context_write",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_space": ("kernel_space_policy", {
        "fresh_space_has_no_reservations", "fresh_space_uses_supplied_table", "fresh_space_has_no_chunks",
        "fresh_space_has_no_parent", "cow_uses_child_owner", "cow_uses_fresh_table", "cow_borrows_parent_table",
        "cow_inherits_reservations", "cow_records_copy_range", "cow_has_no_owned_chunks",
        "frame_cursor_update_keeps_owner", "recycling_keeps_parent_table", "present_space_kept",
        "missing_zero_root_allocates", "zero_root_invalid",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_descriptor": ("kernel_descriptor", {
        "native_descriptor_scan_continues", "native_descriptor_close_at_provider_boundary",
        "scan_empty_slot_finishes", "scan_busy_slot_increments", "open_reads_kind_first",
        "close_updates_refs_first", "missing_close_has_no_mutation", "same_descriptor_dup_rejected",
        "missing_dup_has_no_mutation", "missing_control_has_no_mutation", "missing_seek_has_no_mutation",
        "clear_cloexec_keeps_entry", "empty_range_has_no_effect", "close_removes_before_object_release",
        "socket_final_close_clears_flow_before_queueing",
        "missing_ioctl_has_no_mutation", "unknown_terminal_ioctl_rejected", "unknown_other_ioctl_rejected",
        "ioctl_cloexec_precedes_kind_lookup", "terminal_resize_keeps_read_order",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_lifecycle": ("kernel_lifecycle", {
        "native_lifecycle_translation_scope", "native_lifecycle_processes_scope", "native_futex_scan_expands_actual_step",
        "missing_handler_disabled", "short_handler_disabled", "default_handler_disabled", "ignored_handler_disabled",
        "negative_handler_disabled", "user_handler_enabled", "zero_mask_unblocked", "futex_translates_before_lookup",
        "futex_empty_removes_entry", "exited_process_has_no_effect", "vfork_clears_before_wakeup",
        "dead_thread_has_no_effect", "empty_thread_list_has_no_effect", "cleanup_scoped_before_status",
        "futex_limit_preserves_remaining", "futex_wakes_before_advancing",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_diff_format": ("textutil_diff_format", {
        "native_file_uses_live_fields",
        "unified_renders_new_before_old",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int", "Corelib.Floats.PrimFloat.float"}),
    "textutil_diff": ("textutil_diff", {
        "native_keys_read_left_length_before_right", "native_frontier_write_keeps_successor",
        "native_format_line_reads_data_and_length",
        "finished_myers_stable", "myers_requests_lengths_first", "failed_prefix_enters_suffix",
        "exhausted_backtrack_finishes", "prefix_comparison_guarded", "search_lower_boundary_uses_right",
        "search_upper_boundary_uses_left", "completed_snake_commits_before_backtrack", "backtrack_keep_precedes_existing_edits",
        "backtrack_insertion_uses_new_coordinate", "finished_format_stable", "empty_format_range_skipped",
        "final_format_range_does_not_increment", "empty_normal_format", "empty_blocks",
        "unchanged_edits_have_no_blocks", "no_key_options_preserve_text", "hunks_are_nonempty",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_core": ("textutil_core", {
        "byte_identity_preserves_character", "byte_members_bounded", "byte_put_get", "byte_put_preserves_size",
        "comm_fuel_adequate", "empty_comparison", "empty_ranges_reject", "empty_reverse", "empty_tac",
        "empty_translation", "empty_translation_set", "join_empty", "split_empty", "suppressed_common_column",
        "tr_set_fuel_adequate", "tr_set_step_consumes_input", "uniq_groups_fuel_adequate", "zero_field_skip_finishes",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_sort_native": ("textutil_sort_native", {
        "public_key_projection_preserves_all_fields",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_sort": ("textutil_sort", {
        "digit_span_consumes_input", "empty_dedup", "empty_dictionary", "empty_disorder", "empty_fields",
        "fields_fuel_adequate", "fields_step_consumes_input", "singleton_dedup", "singleton_disorder", "version_fuel_adequate",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_exec": ("kernel_exec", {
        "empty_path_environment_uses_default", "empty_path_assignment_ignored", "first_nonempty_path_assignment_selected",
        "empty_split_has_one_component", "path_empty_components_preserved", "bare_hashbang_is_not_script",
        "empty_hashbang_parts", "tab_inside_interpreter_is_preserved", "page_up_zero",
        "sigreturn_has_eight_bytes", "empty_directory_search_finishes", "empty_directory_searches_root",
        "exec_reads_parent_first", "empty_thread_work_finishes", "builtin_thread_work_marks_dead_first",
        "empty_mapping_work_finishes", "mapping_work_preserves_order", "zero_register_work_finishes",
        "bad_loader_warns_before_error", "filesystem_loader_negates_errno", "unknown_loader_failure_keeps_error",
        "slash_path_looks_up_before_normalizing", "empty_script_has_no_image_teardown", "script_empty_argv_preserves_tail_failure",
        "script_dispatch_has_no_recursion_budget", "builtin_threads_outside_loader_catch", "nonbuiltin_establishes_loader_catch",
        "first_register_zeroed_before_rest",
        "native_find_terminal_keeps_result",
        "native_find_reloads_cwd",
        "native_find_lookup_precedes_continuation",
        "native_normalize_calls_borrowed_labelled_function",
        "native_directory_work_has_no_budget",
        "native_terminal_returns_promise",
        "native_catch_only_wraps_body_and_handler",
        "native_head_binds_before_dispatch",
        "native_load_binds_before_dispatch",
        "native_translation_scope_preserves_callback_and_promise",
        "native_recursive_dispatch_has_no_budget",
        "native_threads_step_preserves_fresh_work",
        "native_maps_step_preserves_fresh_work",
        "native_stack_keeps_nested_tuple_abi",
        "native_bad_raises_exact_provider_exception",
        "native_failure_keeps_exact_exception",
        "native_tail_failure_preserves_literal",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'shell_predicates_native': ('shell_predicates_native', {'native_expression_intrinsics_have_checked_bindings'}, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_predicates": ("shell_predicates", {
        'native_predicate_return_does_not_run_a_provider', 'native_expr_preserves_terminal_error',
        "empty_expression_starts_call", "completed_expression_keeps_value", "trailing_expression_argument_rejected",
        "false_empty_expression", "false_zero_expression", "empty_index_is_zero",
        "descendant_preserves_tokens", "or_evaluates_right_even_when_left_true", "and_evaluates_right_even_when_left_false",
        "primary_literal_consumes_one", "missing_node_never_matches", "file_identity_looks_up_left_first",
        "numeric_test_evaluates_right_first", "regex_clears_rematch_first", "rematch_prefix_binding_removed",
        "ordinary_binding_preserved", "unknown_test_option_has_no_effect", "nonempty_test_has_no_lookup",
        "test_and_evaluates_right_even_when_false", "test_or_evaluates_right_even_when_true",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "sed_policy": ("sed_policy", {
        "empty_replacement", "normal_case_preserves", "empty_once_preserved",
        "selection_without_address", "missing_regex_fails", "zero_address_never_matches",
        "empty_translation", "empty_visual", "empty_input",
        "delete_command_has_no_effect", "label_command_has_no_effect", "quiet_auto_print_has_no_effect",
        "quit_flushes_first", "missing_delimiter_fails", "empty_literal_flush_unchanged",
        "missing_replacement_fails", "empty_text_finishes", "empty_flatten_work_finishes",
        "empty_flatten_input_advances", "flatten_inspects_before_allocating", "delimiter_step_advances",
        "replacement_step_advances", "text_step_advances", "lexical_step_advances",
        "empty_lexical_scan_terminal", "empty_regex_skips_compilation", "empty_address_keeps_position",
        "empty_flags_finish", "empty_program_finishes", "empty_unclosed_block_fails",
        "global_flag_defers_completion",
        "native_substitution_invokes_checked_step", "native_substitution_uses_original_start",
        "native_replacement_composes_canonical_group", "native_flatten_body_before_resumption",
        "native_flatten_target_starts_zero", "native_flatten_stores_before_resumption",
        "native_flatten_finish_borrows_operations", "native_flatten_array_precedes_mapper",
        "native_flatten_instruction_returns_provider_value", "native_flatten_open_borrows_target_reference",
        "native_flatten_close_borrows_canonical_value",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_clone": ("kernel_clone", {
        "missing_high_zero_root_allows_cow", "high_without_translation_rejects_cow", "borrowed_pages_reject_cow",
        "zero_flags_inherit_altstack", "shared_vm_without_vfork_keeps_default_altstack", "saved_stack_requires_wait",
        "zero_flags_no_saved_stack_does_not_wait", "empty_maps_have_no_stack", "empty_inheritance_has_no_effect",
        "clone_reads_parent_first", "thread_spawn_precedes_id_result", "waiter_stored_before_spawn",
        "native_waiter_keeps_original_pair", "native_await_protects_only_restoration",
        "native_clone_store_preserves_waiter",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_process": ("kernel_process", {
        "initial_pid_selected", "initial_descriptors_fresh", "initial_signal_table_fresh", "initial_owned_space_empty",
        "initial_status_empty", "initial_threads_empty", "initial_maps_empty", "parent_identity_inherited",
        "parent_working_directory_inherited", "parent_translation_inherited", "parent_high_memory_inherited",
        "map_update_preserves_pid", "zero_pid_selects_current", "zero_group_selects_pid",
        "session_uses_own_pid", "umask_returns_previous",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_execution": ("shell_execution", {
        "empty_script_keeps_status", "empty_pipeline_succeeds", "single_command_is_direct",
        "and_selects_success", "or_skips_success", "unknown_list_operator_skips",
        "no_last_pipeline_has_no_exit_check", "successful_pipeline_has_no_exit_check", "enter_reads_before_mutation",
        "leave_reads_current_count", "nonfinal_stage_allocates_capture_first", "final_stage_uses_mapped_boundary",
        "trailing_zero_keeps_pipefail", "trailing_nonzero_sets_pipefail", "empty_pipeline_is_not_negated",
        "multiple_commands_are_not_negated", "command_pauses_before_catch", "group_redirects_before_body",
        "subshell_redirects_outside_scope", "empty_if_succeeds_without_list", "if_success_selects_body",
        "command_failure_returns_status", "unknown_command_error_keeps_handle", "filesystem_error_asks_name_first",
        "zero_negates_to_one", "nonzero_negates_to_zero", "while_guard_preserves_last",
        "while_at_limit_still_tests_condition", "while_next_pauses", "while_continue_keeps_zero_last",
        "while_outer_break_decrements", "for_empty_keeps_last", "for_sets_before_body",
        "for_continue_keeps_zero_last", "unknown_loop_error_propagates", "while_redirects_before_consumable",
        "for_expands_before_loop", "case_redirects_before_subject", "empty_case_succeeds",
        "empty_patterns_produce_original_order", "pattern_step_consumes_token", "nonword_pattern_has_no_expansion",
        "word_pattern_requests_expansion", "empty_match_patterns_is_false", "first_pattern_controls_remainder",
        "function_registration_reads_current_table", "function_empty_table_is_singleton", "function_replaces_first_binding",
        "function_newest_binding_first",
        "native_condition_reads_before_mutation", "native_cleanup_reads_live_condition",
        "native_status_write_precedes_next", "native_direct_returns_provider_promise",
        "native_final_stage_catches_only_continuation", "native_andor_counts_without_bound",
        "native_command_pause_precedes_catch", "native_command_redirect_owns_context_callback",
        "native_command_consumable_installs_finalizer_after_preparation", "native_pattern_expansion_uses_apply",
        "native_report_maps_return_status", "native_report_exit_follows_output",
        "native_sync_execution_dispatch_reenters_loop", "native_sync_command_dispatch_reenters_loop",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_state": ("shell_state", {
        "initial_status_zero", "initial_functions_empty", "env_update_preserves_status", "scope_restores_environment",
        "scope_retains_status", "scope_retains_substitution_status", "newest_binding_selected",
        "removing_first_binding_preserves_tail", "local_without_frame_unchanged", "empty_assign_unchanged",
        "empty_unset_unchanged", "empty_set_unchanged", "negative_shift_count_keeps_positions",
        "default_exit_status_unmasked", "empty_trap_unchanged",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_command": ("shell_command", {
        "tree_exactly_declared", "declared_commands_selected", "echo_has_no_path_query", "empty_name_is_external",
        "git_without_jj_is_external", "git_with_jj_uses_wrapper", "bare_command_uses_lookup",
        "command_operand_recurses", "command_path_operand_recurses", "command_empty_operand_uses_lookup",
        "text_tools_call_their_selected_provider", "non_tools_use_the_original_fallback",
    }, set()),
    "kernel_image": ("kernel_image", {
        "native_image_release_uses_original_iteration", "native_image_bad_preserves_exception_provider",
        "empty_segment_bounds", "empty_writable_segments", "empty_segment_lists_equal",
        "readonly_share_increments_before_recording", "failed_page_table_releases_private_memory",
        "empty_leave_finishes", "empty_space_drop_clears_in_order",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_memory": ("kernel_memory", {
        "native_memory_fault_is_the_supplied_fault", "native_memory_done_returns_the_same_payload",
        "missing_high_page_faults", "empty_scan_finishes", "empty_drop_finishes",
        "recycled_frame_removed_before_zero", "failed_map_does_not_record_frame", "drop_unmaps_before_recycling", "released_entries_in_range", "memory_view_preserves_cursor", "memory_view_preserves_reservations",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_mapping": ("kernel_mapping", {
        "native_mapping_binds_original_file_read", "native_mapping_finished_returns_status",
        "wrapped_mmap_has_no_effect", "mmap_requires_valid_rounded_length", "maximal_mmap_rejected",
        "invalid_mmap_has_no_effect", "zero_break_has_no_effect", "missing_high_unmap_rejected",
        "unknown_high_advice_has_no_effect", "missing_remap_has_no_effect", "fixed_mapping_reserves_first",
        "page_up_crosses_boundary", "page_down_truncates_boundary", "empty_file_discard_zero_plan",
        "contained_break_avoids_allocator",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_vector": ("kernel_vector", {
        "zero_read_vector_finishes", "read_error_after_progress_preserves_total", "empty_directory_has_no_effect",
        "full_gather_finishes_once", "write_vector_initializes_buffer", "directory_without_room_returns_einval",
        "zero_gather_count_still_writes",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_transport": ("kernel_transport", {
        "datagram_send_requires_authorization", "denied_datagram_never_reaches_send",
        "bound_udp_has_no_binding_effect", "unbound_udp_requests_low_random_first",
        "successful_write_completion_has_no_effect", "failed_write_records_error_before_eof",
        "unavailable_datagram_network_rejected", "missing_datagram_destination_rejected", "pending_stream_error_cleared_first",
        "native_queue_boundary_borrows_original_work", "native_send_invokes_provider_before_continuing",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_io": ("kernel_io", {
        "native_send_keeps_primitive_promise", "native_wait_binds_with_the_live_deadline",
        "directory_read_has_no_effect", "invalid_write_has_no_effect", "event_zero_length_has_no_effect",
        "closed_pipe_read_finishes", "closed_pipe_write_rejects_empty", "empty_nonblocking_pipe_read",
        "timer_requests_clock_first", "failed_wait_is_interrupted", "empty_pipe_wait_not_ready", "closed_pipe_wait_ready",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_socket_runtime": ("kernel_socket_runtime", {
        "injected_memory_assembles_before_invocation",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_socket": ("kernel_socket", {
        "completed_socket_performs_no_memory_access",
        "null_address_has_no_read", "null_address_skips_parsing", "missing_option_has_no_effect",
        "unknown_pair_option_has_no_effect", "known_pair_requires_length", "byte_conversion_roundtrip",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_glob": ("shell_glob", {
        "lower_idempotent", "bracket_result_in_bounds", "empty_pattern_characterization",
        "zero_fuel_match_rejected", "zero_fuel_pattern_rejected",
    }, set()),
}
FOREIGN_SOURCES = {
    "glob_public_types": ("glob_public_aliases.definition",),
    "mem_public_types": ("mem_public_aliases.definition", "mem_public_view.definition"),
    "stubs_public_types": ("stubs_public_aliases.definition", "stubs_public_view.definition"),
    "blk_public_types": ("blk_policy_native.definition", "blk_public_types_primitives.definition"),
    "cmd_public_facade": ("cmd_publication.definition", "cmd_root_native.definition", "cmd_path_native.definition", "cmd_path_primitives.definition", "cmd_getopt_primitives.definition"),
    'kernel_log_source_root': ('kernel_logger_types.definition','kernel_log_source_root_primitives.definition'),
    'kernel_logger_root': ('kernel_logger_types.definition','kernel_logger_root_primitives.definition'),

    'kernel_public_includes_root': ('kernel_public_includes_root_primitives.definition',),
    'kernel_public_bind_root': ('kernel_public_bind_root_primitives.definition',),
    'kernel_public_wait_root': ('kernel_proc_layout_native.definition', 'process_wait_protocol.definition', 'kernel_wait_root_primitives.definition', 'kernel_public_wait_root_primitives.definition'),
    'kernel_public_filesystem_root': ('kernel_objects_native.definition', 'kernel_proc_layout_native.definition', 'kernel_public_filesystem_root_primitives.definition'),
    'kernel_public_ret_root': ('kernel_public_ret_root_primitives.definition',),

    'shell_header_namespace_root': ('shell_header_namespace_root_primitives.definition',),
    'shell_header_types_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_header_types_root_primitives.definition'),
    'shell_header_layout_root': ('shell_header_layout_root_primitives.definition',),
    'shell_header_factory_root': ('shell_io_native.definition', 'shell_header_factory_root_primitives.definition'),

    'shell_output_lines_root': ('shell_output_lines_root_primitives.definition',),
    'shell_output_words_root': ('shell_output_words_root_primitives.definition',),
    'shell_output_format_root': ('shell_output_format_root_primitives.definition',),

    'shell_dispatch_parse_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_dispatch_parse_root_primitives.definition'),
    'shell_dispatch_lookup_root': ('shell_io_native.definition', 'shell_lookup_provider_primitives.definition', 'shell_dispatch_lookup_root_primitives.definition'),
    'shell_dispatch_external_root': ('shell_io_native.definition', 'shell_external_provider_primitives.definition', 'shell_dispatch_external_root_primitives.definition'),

    'kernel_image_type_root': ('kernel_image_storage_native.definition', 'kernel_image_type_root_primitives.definition'),
    'shell_storage_types_root': ('vfs_storage_native.definition', 'shell_storage_types_root_primitives.definition'),
    'kernel_module_aliases_root': ('kernel_module_aliases_root_primitives.definition',),
    'shell_entry_public_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_entry_root_types.definition', 'shell_runtime_top_primitives.definition', 'shell_entry_public_root_primitives.definition'),
    'shell_entry_binding_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_entry_root_types.definition', 'shell_entry_binding_root_primitives.definition'),
    'shell_entry_body_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_entry_root_types.definition', 'shell_entry_body_root_primitives.definition'),
    'shell_predicate_expr_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_script_fields_native.definition', 'vfs_storage_native.definition', 'shell_checked_commands_native.definition', 'shell_predicate_expr_root_primitives.definition'),
    'shell_predicate_public_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_script_fields_native.definition', 'vfs_storage_native.definition', 'shell_checked_commands_native.definition', 'shell_predicate_with_root_primitives.definition', 'shell_predicate_public_root_primitives.definition'),
    'shell_predicate_with_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_script_fields_native.definition', 'vfs_storage_native.definition', 'shell_checked_commands_native.definition', 'shell_predicate_with_root_primitives.definition'),
    'kernel_execution_bootstrap_root': ('kernel_proc_layout_native.definition', 'vfs_storage_native.definition', 'elf_layout_native.definition', 'exec_callables.definition', 'kernel_exec_provider_primitives.definition', 'kernel_image_storage_native.definition', 'kernel_runtime_slots_primitives.definition', 'kernel_execution_bootstrap_root_primitives.definition'),
    'kernel_dump_bootstrap_root': ('kernel_proc_layout_native.definition', 'kernel_runtime_logging_primitives.definition', 'kernel_deferred_logging_primitives.definition', 'kernel_dump_bootstrap_root_primitives.definition'),
    'kernel_startup_bootstrap_root': ('process_wait_protocol.definition', 'kernel_objects_native.definition', 'kernel_proc_layout_native.definition', 'kernel_runtime_logging_primitives.definition', 'kernel_process_live_native.definition', 'kernel_image_storage_native.definition', 'kernel_runtime_slots_primitives.definition', 'kernel_startup_bootstrap_root_primitives.definition'),
    'shell_arithmetic_tokens_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_arith_primitives.definition', 'shell_expand_public.definition', 'vfs_storage_native.definition', 'shell_public_providers_native.definition', 'shell_arithmetic_tokens_root_primitives.definition'),
    'shell_arithmetic_evaluator_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_arith_primitives.definition', 'shell_expand_public.definition', 'vfs_storage_native.definition', 'shell_public_providers_native.definition', 'shell_arithmetic_evaluator_root_primitives.definition'),
    'shell_arithmetic_public_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_arith_primitives.definition', 'shell_expand_public.definition', 'vfs_storage_native.definition', 'shell_public_providers_native.definition', 'shell_arithmetic_public_root_primitives.definition'),
    'shell_arithmetic_io_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_arith_primitives.definition', 'shell_expand_public.definition', 'vfs_storage_native.definition', 'shell_public_providers_native.definition', 'shell_arithmetic_io_root_primitives.definition'),
    'shell_arithmetic_parameter_root': ('shell_io_native.definition', 'shell_script_native.definition', 'shell_arith_primitives.definition', 'shell_expand_public.definition', 'vfs_storage_native.definition', 'shell_public_providers_native.definition', 'shell_arithmetic_parameter_root_primitives.definition'),
    "kernel_early_root": ('kernel_proc_layout_native.definition', 'kernel_machine_primitives.definition', 'process_wait_protocol.definition', 'kernel_signal_provider_primitives.definition', 'kernel_image_storage_native.definition', 'kernel_runtime_slots_primitives.definition', 'kernel_root_base_primitives.definition', 'kernel_objects_native.definition', 'kernel_public_object_primitives.definition', 'kernel_initial_state_native.definition', 'kernel_early_root_primitives.definition'),
    "kernel_filesystem_root": ('exec_callables.definition', 'kernel_objects_native.definition', 'kernel_envelope_inspect.definition', 'kernel_socket_runtime_native.definition', 'kernel_syscall_support_native.definition', 'kernel_proc_layout_native.definition', 'kernel_syscall_providers_native.definition', 'vfs_storage_native.definition', 'kernel_file_providers_native.definition', 'kernel_runtime_logging_primitives.definition', 'kernel_file_log_primitives.definition', 'kernel_shared_maps_native.definition', 'kernel_filesystem_root_primitives.definition'),
    "shell_path_root": ('shell_io_native.definition', 'vfs_storage_native.definition', 'shell_path_provider_primitives.definition', 'shell_patch_provider_primitives.definition', 'shell_script_native.definition', 'shell_script_fields_native.definition', 'shell_vfs_commands_native.definition', 'shell_paths_primitives.definition', 'shell_chmod_primitives.definition', 'shell_patch_primitives.definition', 'shell_path_root_primitives.definition'),
    "shell_filesystem_root": ('shell_io_native.definition', 'vfs_storage_native.definition', 'shell_path_provider_primitives.definition', 'shell_patch_provider_primitives.definition', 'shell_script_native.definition', 'shell_script_fields_native.definition', 'shell_vfs_commands_native.definition', 'shell_paths_primitives.definition', 'shell_chmod_primitives.definition', 'shell_patch_primitives.definition', 'shell_filesystem_root_primitives.definition'),
    "kernel_descriptor_readiness_root": ('kernel_proc_layout_native.definition', 'kernel_process_access_primitives.definition', 'net_state_native.definition', 'kernel_objects_native.definition', 'kernel_flow_provider_primitives.definition', 'tty_screen_storage.definition', 'tty_stream_storage.definition', 'kernel_descriptor_provider_primitives.definition', 'kernel_descriptor_api_primitives.definition', 'kernel_shared_maps_native.definition', 'kernel_ready_primitives.definition', 'process_wait_protocol.definition', 'kernel_event_providers_native.definition', 'kernel_wait_root_primitives.definition', 'kernel_root_base_primitives.definition', 'kernel_descriptor_readiness_root_primitives.definition'),
    "shell_command_runtime_root": ('shell_io_native.definition', 'shell_external_provider_primitives.definition', 'shell_runtime_scope_primitives.definition', 'shell_runtime_top_primitives.definition', 'shell_lexical_native_primitives.definition', 'vfs_storage_native.definition', 'cmd_path_native.definition', 'cmd_path_primitives.definition', 'cmd_root_native.definition', 'shell_command_envelope_primitives.definition', 'shell_command_envelope_provider_primitives.definition', 'shell_text_provider_primitives.definition', 'shell_state_builtins_primitives.definition', 'shell_command_tools_primitives.definition', 'shell_command_scope_primitives.definition', 'shell_command_runtime_root_primitives.definition'),
    "kernel_syscall_effects_root": ('process_wait_protocol.definition', 'kernel_objects_native.definition', 'kernel_proc_layout_native.definition', 'kernel_event_providers_native.definition', 'kernel_signal_provider_primitives.definition', 'kernel_socket_runtime_native.definition', 'kernel_socket_addresses.definition', 'kernel_network_provider_primitives.definition', 'network_protocol.definition', 'net_state_native.definition', 'kernel_network_effects_primitives.definition', 'kernel_network_root_labels.definition', 'kernel_runtime_logging_primitives.definition', 'kernel_process_live_native.definition', 'kernel_wait_root_primitives.definition', 'kernel_service_provider_primitives.definition', 'kernel_guest_services_native.definition', 'kernel_deferred_logging_primitives.definition', 'kernel_image_storage_native.definition', 'kernel_runtime_slots_primitives.definition', 'kernel_syscall_effects_root_primitives.definition'),
    "shell_scanner_root": ('shell_scanner_provider_primitives.definition', 'shell_io_native.definition', 'shell_script_native.definition', 'shell_arith_primitives.definition', 'shell_expand_public.definition', 'vfs_storage_native.definition', 'shell_public_providers_native.definition', 'shell_scanner_root_primitives.definition'),
    "kernel_lifecycle_root": ('kernel_proc_layout_native.definition', 'kernel_objects_native.definition', 'kernel_lifecycle_provider_primitives.definition', 'kernel_creation_provider_primitives.definition', 'kernel_image_storage_native.definition', 'kernel_runtime_slots_primitives.definition', 'kernel_lifecycle_root_primitives.definition'),
    "shell_scope_root": ('shell_io_native.definition', 'shell_scope_provider_primitives.definition', 'shell_scope_root_primitives.definition'),
    "kernel_image_mapping_root": ('kernel_proc_layout_native.definition', 'guest_layout_native.definition', 'kernel_memory_provider_primitives.definition', 'kernel_high_provider_primitives.definition', 'kernel_memory_root_primitives.definition', 'kernel_image_storage_native.definition', 'kernel_image_provider_primitives.definition', 'kernel_objects_native.definition', 'vfs_storage_native.definition', 'kernel_mapping_provider_primitives.definition', 'kernel_runtime_logging_primitives.definition', 'kernel_image_logging_native.definition', 'kernel_runtime_slots_primitives.definition', 'kernel_image_mapping_root_primitives.definition'),
    "shell_state_root": ('shell_io_native.definition', 'shell_script_native.definition', 'shell_arith_primitives.definition', 'shell_expand_public.definition', 'vfs_storage_native.definition', 'shell_public_providers_native.definition', 'shell_channel_primitives.definition', 'shell_state_root_primitives.definition'),
    "kernel_io_root": ('kernel_proc_layout_native.definition', 'kernel_objects_native.definition', 'kernel_object_provider_primitives.definition', 'vfs_storage_native.definition', 'process_wait_protocol.definition', 'kernel_io_effect_provider_primitives.definition', 'net_state_native.definition', 'kernel_transport_provider_primitives.definition', 'kernel_flow_provider_primitives.definition', 'kernel_object_io_primitives.definition', 'kernel_io_root_primitives.definition'),
    "kernel_exec_clone_root": ('kernel_proc_layout_native.definition', 'vfs_storage_native.definition', 'elf_layout_native.definition', 'exec_callables.definition', 'kernel_exec_provider_primitives.definition', 'elf_root_native.definition', 'kernel_exec_elf_native.definition', 'guest_layout_native.definition', 'kernel_clone_provider_primitives.definition', 'kernel_objects_native.definition', 'kernel_program_labels.definition', 'kernel_runtime_logging_primitives.definition', 'kernel_deferred_logging_primitives.definition', 'kernel_exec_clone_root_primitives.definition'),
    "kernel_program_root": ('kernel_proc_layout_native.definition', 'kernel_objects_native.definition', 'vfs_storage_native.definition', 'kernel_program_storage_primitives.definition', 'shell_io_native.definition', 'kernel_program_provider_primitives.definition', 'kernel_program_labels.definition', 'kernel_runtime_logging_primitives.definition', 'kernel_deferred_logging_primitives.definition', 'kernel_program_root_primitives.definition'),
    "kernel_runtime_root": ("kernel_proc_layout_native.definition", "guest_layout_native.definition", "kernel_runtime_provider_primitives.definition", "kernel_runtime_logging_primitives.definition", "kernel_deferred_logging_primitives.definition", "kernel_runtime_root_primitives.definition"),
    "kernel_routing_root": ("kernel_objects_native.definition", "kernel_proc_layout_native.definition", "kernel_envelope_inspect.definition", "kernel_socket_runtime_native.definition", "kernel_syscall_support_native.definition", "kernel_syscall_providers_native.definition", "kernel_routing_root_primitives.definition"),
    "shell_parsed": ("shell_io_native.definition", "shell_script_native.definition", "shell_script_fields_native.definition", "shell_script_redirection_native.definition", "shell_script_simple_native.definition", "shell_parsed_primitives.definition"),
    "shell_command_dispatch": ("shell_io_native.definition", "shell_command_dispatch_primitives.definition"),
    "shell_command_scope": ("shell_io_native.definition", "shell_command_scope_primitives.definition"),
    "kernel_memory_root": ('kernel_proc_layout_native.definition', 'guest_layout_native.definition',
        'kernel_memory_provider_primitives.definition', 'kernel_high_provider_primitives.definition',
        'kernel_memory_root_primitives.definition'),

    'shell_script_runners': ("shell_script_runners_primitives.definition",),

    'kernel_guest_services': (
        "kernel_proc_layout_native.definition", "process_wait_protocol.definition",
        "kernel_wait_root_primitives.definition", "kernel_service_provider_primitives.definition",
        "kernel_guest_services_native.definition",
    ),

    'shell_mutual_entry': ('shell_io_native.definition', 'shell_mutual_entry_primitives.definition'),

    'kernel_image_logging': (
        "kernel_proc_layout_native.definition", "kernel_runtime_logging_primitives.definition",
        "kernel_image_logging_native.definition",
    ),

    'kernel_exec_elf': (
        "kernel_proc_layout_native.definition", "vfs_storage_native.definition",
        "elf_layout_native.definition", "elf_root_native.definition", "kernel_exec_elf_native.definition",
    ),

    'kernel_machine_provider': ('kernel_proc_layout_native.definition', 'kernel_machine_primitives.definition'),

    'kernel_wait_root': ("kernel_proc_layout_native.definition", "process_wait_protocol.definition",
                         "kernel_wait_root_primitives.definition"),

    'kernel_shared_maps': (
        "kernel_objects_native.definition", "kernel_proc_layout_native.definition",
        "kernel_shared_maps_native.definition",
    ),

    'kernel_descriptor_api': ('kernel_objects_native.definition', 'kernel_proc_layout_native.definition', 'tty_screen_storage.definition', 'tty_stream_storage.definition', 'kernel_descriptor_provider_primitives.definition', 'kernel_descriptor_api_primitives.definition'),

    'kernel_runtime_slots': ('kernel_proc_layout_native.definition', 'kernel_image_storage_native.definition', 'kernel_runtime_slots_primitives.definition'),

    'shell_text_provider': ('shell_text_provider_primitives.definition',),

    'shell_command_envelope_provider': ('shell_io_native.definition', 'vfs_storage_native.definition', 'cmd_path_native.definition', 'cmd_path_primitives.definition', 'cmd_root_native.definition', 'shell_command_envelope_primitives.definition', 'shell_command_envelope_provider_primitives.definition'),

    'kernel_program_provider': ('kernel_proc_layout_native.definition', 'kernel_objects_native.definition', 'vfs_storage_native.definition', 'kernel_program_storage_primitives.definition', 'shell_io_native.definition', 'kernel_program_provider_primitives.definition',
        "kernel_program_labels.definition",
    ),

    'kernel_flow_provider': ('net_state_native.definition', 'kernel_objects_native.definition', 'kernel_flow_provider_primitives.definition'),

    'shell_lookup_provider': ('shell_io_native.definition', 'shell_lookup_provider_primitives.definition'),

    'kernel_process_live': (
        "process_wait_protocol.definition",
        "kernel_objects_native.definition", "kernel_proc_layout_native.definition",
        "kernel_runtime_logging_primitives.definition", "kernel_process_live_native.definition",
    ),

    'shell_public_providers': ("shell_io_native.definition", "shell_script_native.definition", "shell_arith_primitives.definition", "shell_expand_public.definition", "vfs_storage_native.definition", "shell_public_providers_native.definition"),

    'kernel_network_effects': ('kernel_objects_native.definition', 'kernel_proc_layout_native.definition', 'network_protocol.definition', 'net_state_native.definition', 'kernel_network_effects_primitives.definition',
        "kernel_network_root_labels.definition",
    ),

    'kernel_io_effect_provider': ('kernel_objects_native.definition', 'vfs_storage_native.definition', 'process_wait_protocol.definition', 'kernel_io_effect_provider_primitives.definition'),

    'kernel_event_providers': (
        "process_wait_protocol.definition",
        "kernel_objects_native.definition", "kernel_proc_layout_native.definition",
        "kernel_event_providers_native.definition",
    ),

    'kernel_transport_provider': ('net_state_native.definition', 'kernel_objects_native.definition', 'kernel_transport_provider_primitives.definition'),

    'shell_patch_provider': ('shell_io_native.definition', 'vfs_storage_native.definition', 'shell_patch_provider_primitives.definition'),

    'kernel_service_provider': ('process_wait_protocol.definition', 'kernel_service_provider_primitives.definition'),

    'shell_vfs_commands': ("shell_io_native.definition", "shell_script_native.definition", "shell_script_fields_native.definition", "vfs_storage_native.definition", "shell_vfs_commands_native.definition"),

    'kernel_file_providers': (
        "kernel_objects_native.definition", "kernel_proc_layout_native.definition",
        "kernel_envelope_inspect.definition", "kernel_socket_runtime_native.definition",
        "kernel_syscall_support_native.definition", "kernel_syscall_providers_native.definition",
        "vfs_storage_native.definition", "exec_callables.definition", "kernel_file_providers_native.definition",
        "kernel_runtime_logging_primitives.definition", "kernel_file_log_primitives.definition",
    ),

    'kernel_descriptor_provider': ('kernel_objects_native.definition', 'tty_screen_storage.definition', 'tty_stream_storage.definition', 'kernel_descriptor_provider_primitives.definition'),

    'kernel_exec_provider': ("kernel_proc_layout_native.definition", "vfs_storage_native.definition",
                              "elf_layout_native.definition", "exec_callables.definition",
                              "kernel_exec_provider_primitives.definition"),

    'kernel_signal_provider': ("kernel_proc_layout_native.definition", "process_wait_protocol.definition",
                                "kernel_signal_provider_primitives.definition"),

    'kernel_runtime_provider': ("kernel_proc_layout_native.definition", "guest_layout_native.definition",
                                  "kernel_runtime_provider_primitives.definition"),

    'kernel_mapping_provider': ("kernel_proc_layout_native.definition", "kernel_objects_native.definition",
                                 "vfs_storage_native.definition", "kernel_mapping_provider_primitives.definition"),

    'kernel_image_provider': ("kernel_proc_layout_native.definition", "guest_layout_native.definition",
                              "kernel_image_storage_native.definition", "kernel_image_provider_primitives.definition"),

    'shell_scanner_provider': ("shell_scanner_provider_primitives.definition",),

    'kernel_program_storage': ("kernel_proc_layout_native.definition", "kernel_objects_native.definition",
                                "vfs_storage_native.definition", "kernel_program_storage_primitives.definition"),

    'shell_inspection_provider': ("shell_io_native.definition", "vfs_storage_native.definition",
                                   "shell_inspection_provider_primitives.definition"),

    'shell_launch_provider': ("shell_io_native.definition", "shell_script_native.definition", "shell_script_fields_native.definition", "shell_launch_provider_native.definition"),

    "shell_script_entry": ('shell_io_native.definition', 'shell_script_entry_primitives.definition'),

    'shell_checked_commands': ("shell_io_native.definition", "shell_script_native.definition", "shell_script_fields_native.definition", "vfs_storage_native.definition", "shell_checked_commands_native.definition"),

    "kernel_root_base": ('kernel_proc_layout_native.definition', 'kernel_root_base_primitives.definition'),

    'kernel_runtime_logging': ("kernel_proc_layout_native.definition", "kernel_runtime_logging_primitives.definition", "kernel_deferred_logging_primitives.definition"),

    'kernel_clone_provider': ("kernel_proc_layout_native.definition", "guest_layout_native.definition", "kernel_clone_provider_primitives.definition"),

    'kernel_syscall_providers': (
        "kernel_objects_native.definition", "kernel_proc_layout_native.definition",
        "kernel_envelope_inspect.definition", "kernel_socket_runtime_native.definition",
        "kernel_syscall_support_native.definition", "kernel_syscall_providers_native.definition",
    ),

    "shell_read_completion": ("shell_io_native.definition", "shell_script_native.definition", "shell_script_fields_native.definition", "shell_read_completion_native.definition"),
    'kernel_lifecycle_provider': ("kernel_proc_layout_native.definition", "kernel_objects_native.definition", "kernel_lifecycle_provider_primitives.definition"),

    'shell_script_simple': ("shell_io_native.definition", "shell_script_native.definition",
                            "shell_script_fields_native.definition", "shell_script_redirection_native.definition",
                            "shell_script_simple_native.definition"),

    'shell_script_redirection': ("shell_io_native.definition", "shell_script_native.definition",
                                 "shell_script_fields_native.definition", "shell_script_redirection_native.definition"),

    'shell_script_substitution': ("shell_io_native.definition", "shell_script_native.definition",
                                  "shell_script_substitution_native.definition"),

    'shell_script_fields': ("shell_io_native.definition", "shell_script_native.definition",
                            "shell_script_fields_native.definition"),

    'shell_script': ("shell_io_native.definition", "shell_script_native.definition"),

    'kernel_syscall_support': (
        "kernel_objects_native.definition", "kernel_envelope_inspect.definition",
        "kernel_socket_runtime_native.definition", "kernel_syscall_support_native.definition",
    ),

    'kernel_creation_provider': ("kernel_proc_layout_native.definition", "kernel_creation_provider_primitives.definition"),

    'kernel_object_provider': ("kernel_objects_native.definition", "kernel_object_provider_primitives.definition"),

    'shell_mutation_provider': ("shell_io_native.definition", "vfs_storage_native.definition", "shell_mutation_provider_primitives.definition"),

    'kernel_network_provider': ("kernel_objects_native.definition", "kernel_network_provider_primitives.definition"),

    'shell_command_tools': ("shell_io_native.definition", "shell_command_tools_primitives.definition"),

    'shell_state_builtins': ("shell_io_native.definition", "shell_state_builtins_primitives.definition"),

    'kernel_high_provider': ("kernel_proc_layout_native.definition", "guest_layout_native.definition",
                             "kernel_high_provider_primitives.definition"),

    'shell_external_provider': ("shell_io_native.definition", "shell_external_provider_primitives.definition"),

    "textutil_root_runtime": ("cmd_path_native.definition", "cmd_path_primitives.definition",
                             "cmd_root_native.definition", "vfs_storage_native.definition",
                             "textutil_root_native.definition"),
    "boot_outer_setup": ("boot_outer_setup_native.definition",),
    "boot_outer_services": ("boot_outer_services_native.definition",),
    "boot_outer_net": ("boot_outer_net_native.definition",),
    "boot_outer_logging": ("boot_outer_logging_native.definition",),
    "boot_outer_execution": ("boot_outer_execution_native.definition",),
    "boot_outer_coordinator": ("boot_outer_coordinator_native.definition", "boot_outer_publication.definition", "boot_outer_unit.soma", "boot_outer_unit.exp"),
    "boot_outer_arguments": ("boot_console_recipe.soma", "boot_console_recipe.exp", "boot_outer_arguments_native.definition"),
    "sed_public_types": ("sed_case_publication.definition", "sed_public_types_primitives.definition", "sed_public_result_primitives.definition",
                         "sed_native_abi.definition", "sed_root_native.definition"),
    "textutil_public_types": ("textutil_publication.definition", "textutil_public_types_primitives.definition", "diff_file.definition", "diff_execute.definition",
                              "textutil_sort_types.definition", "textutil_sort_adapter_primitives.definition"),
    "findx_public_types": ("findx_tail_publication.definition", "findx_public_types_primitives.definition", "find_entry.definition",
                           "find_expression_types.definition"),
    "pinbox_public_types": ("pinbox_public_types_primitives.definition", "pinbox_json_primitives.definition",
                            "pinbox_config_native.definition", "pinbox_archive_primitives.definition"),
    "pinbox_root_runtime": ("pinbox_json_primitives.definition", "pinbox_transport_primitives.definition", "pinbox_root_native.definition", "pinbox_public_bindings.definition",
    "pinbox_failf_publication.definition", "pinbox_public_types_primitives.definition", "pinbox_publication.definition", "pinbox_public_recipe.soma", "pinbox_public_recipe.exp",
    "pinbox_archive_primitives.definition", "pinbox_config_native.definition", "pinbox_protocol_native.definition", "pinbox_command_native.definition", "pinbox_frontend_primitives.definition", "pinbox_bid_primitives.definition"),
    'shell_path_provider': ("shell_io_native.definition", "vfs_storage_native.definition",
                             "shell_path_provider_primitives.definition"),

    'kernel_memory_provider': ("kernel_proc_layout_native.definition", "kernel_memory_provider_primitives.definition"),

    "vfs_public_facade": ("vfs_publication.definition", "vfs_storage_native.definition", "vfs_root_native.definition",
    "vfs_projection_primitives.definition", "vfs_content_native.definition", "vfs_path_native.definition", "vfs_path_primitives.definition"),
    "vfs_root_runtime": ("vfs_storage_native.definition", "vfs_root_native.definition",
    "vfs_projection_primitives.definition", "vfs_content_native.definition", "vfs_path_native.definition", "vfs_path_primitives.definition"),
    'pinbox_transport_runtime': ("pinbox_transport_primitives.definition",),

    'kernel_network_storage': ("kernel_objects_native.definition", "kernel_network_storage_primitives.definition"),

    "search_public_facade": ("search_publication.definition", "search_select_primitives.definition", "search_owned.definition", "search_native.definition", "search_match_owned.definition",
                           "cmd_path_native.definition", "cmd_path_primitives.definition", "cmd_root_native.definition", "search_public_primitives.definition"),
    "search_public_root": ("search_owned.definition", "search_native.definition", "search_match_owned.definition",
                           "cmd_path_native.definition", "cmd_path_primitives.definition",
                           "cmd_root_native.definition", "search_public_primitives.definition"),
    'shell_scope_provider': ("shell_io_native.definition", "shell_scope_provider_primitives.definition"),

    "elf_root_runtime": ("vfs_storage_native.definition", "elf_layout_native.definition", "elf_root_native.definition", "elf_segments_native.definition", "elf_publication.definition", "elf_claim_publication.definition", "elf_header_publication.definition"),
    'search_output_runtime': ("search_owned.definition", "search_match_owned.definition", "cmd_path_native.definition",
                              "cmd_path_primitives.definition", "cmd_root_native.definition",
                              "search_output_runtime_primitives.definition"),

    "workspace_root_runtime": ("workspace_public_primitives.definition", "workspace_exchange_native.definition", "vfs_storage_native.definition", "workspace_root_native.definition",
    "workspace_protocol_primitives.definition", "workspace_snapshot_primitives.definition", "workspace_apply_native.definition", "workspace_control_primitives.definition"),
    "sed_root_runtime": ("sed_native_abi.definition", "sed_root_native.definition", "sed_public_types_primitives.definition", "sed_publication.definition"),
    'kernel_process_access': ("kernel_proc_layout_native.definition", "kernel_process_access_primitives.definition"),

    "shell_expand": ("shell_expand_execution.definition",),
    'shell_expand_runtime': ("shell_expand_public.definition",),

    "shell_arith": ("shell_arith_primitives.definition",),
    'kernel_public_object': ("kernel_objects_native.definition", "kernel_public_object_primitives.definition"),

    'boot_layout_runtime': ("vfs_storage_native.definition", "boot_layout_primitives.definition"),

    'textutil_timestamp': ("textutil_timestamp_primitives.definition",),

    'textutil_frontend_catalog': ("textutil_frontend_catalog_primitives.definition",),

    'pinbox_bid_runtime': ("pinbox_bid_primitives.definition",),

    'shell_runtime_top': ("shell_io_native.definition", "shell_runtime_top_primitives.definition"),
"regex_root_runtime": ("regex_root_native.definition", "regex_parser_native.definition"), "vfs_path_runtime": ("vfs_storage_native.definition", "vfs_path_primitives.definition"), "shell_runtime_scope": ("shell_io_native.definition", "shell_runtime_scope_primitives.definition"), "findx_root_runtime": ("find_entry.definition", "find_expression_types.definition", "findx_root_native.definition", "findx_public_types_primitives.definition", "findx_publication.definition"), "search_root_runtime": ("search_owned.definition", "search_native.definition", "search_root_primitives.definition"), "kernel_descriptor_native": ("kernel_objects_native.definition", "kernel_descriptor_primitives.definition"), "pinbox_hunks_native": ("pinbox_hunks_primitives.definition",), "kernel_ready_native": ("kernel_objects_native.definition", "tty_screen_storage.definition", "tty_stream_storage.definition", "kernel_ready_primitives.definition"), "workspace_public_runtime": ("workspace_public_primitives.definition",), "elf_layout": ("elf_layout_native.definition",), "textutil_core_native": ("textutil_core_primitives.definition",), "find_expression_native": ("find_expression_runtime.definition",), "guest_public_runtime": ("guest_layout_native.definition", "guest_public_primitives.definition"), "tar_public": ("vfs_storage_native.definition", "tar_public_primitives.definition"), "search_options_runtime": ("search_options_native.definition",), "pinbox_bid": ("pinbox_config_native.definition",), "vfs_projection": ("vfs_storage_native.definition", "vfs_projection_primitives.definition"), "search_select_native": ("search_select_primitives.definition",), "cmd_root_runtime": ("cmd_path_native.definition", "cmd_path_primitives.definition", "cmd_root_native.definition"), "shell_channel_native": ("shell_io_native.definition", "shell_channel_primitives.definition"), "pinbox_archive": ("pinbox_archive_primitives.definition",), "kernel_initial_state": ("kernel_proc_layout_native.definition", "kernel_initial_state_native.definition"), "pinbox_config": ("pinbox_config_native.definition",), "shell_heredoc": ("shell_heredoc_primitives.definition",), "guest_layout": ("guest_layout_native.definition",), "shell_file": ("shell_file_primitives.definition",), "tty_root_runtime": ("tty_screen_storage.definition", "tty_stream_storage.definition", "tty_root_native.definition"), "stubs_public": ("stubs_public_primitives.definition",), "shell_command_envelope_native": ("shell_command_envelope_primitives.definition",), "tar_fields_native": ("tar_fields_primitives.definition",), "search_walk_runtime": ("search_owned.definition", "search_native.definition", "search_walk_runtime_native.definition"), "kernel_proc_layout": ("kernel_proc_layout_native.definition",), "textutil_seq": ("textutil_seq_primitives.definition",), "mem_public": ("mem_public_native.definition",), "kernel_socket_runtime": ("kernel_socket_runtime_native.definition", "kernel_socket_addresses.definition"), "shell_compat_arguments_native": ("shell_compat_arguments_primitives.definition",), "shell_io": ("shell_io_native.definition",), "shell_lexical_native": ("shell_lexical_native_primitives.definition",), "stubs_formatting": ("stubs_formatting_native.definition",), "glob_public": ("glob_public_native.definition",), "shell_links": ("shell_links_primitives.definition",), "kernel_objects": ("kernel_objects_native.definition",), "net_state": ("net_state_native.definition",), "kernel_abi_runtime": ("kernel_abi_native.definition",), "blk_public": ("blk_public_native.definition",), "vfs_storage": ("vfs_storage_native.definition",), "shell_fields_native": ("shell_fields_primitives.definition",), "workspace_protocol": ("workspace_protocol_primitives.definition",), "pinbox_json_native": ("pinbox_json_primitives.definition",), "boot_screen_native": ("boot_screen_primitives.definition",), "textutil_sort_native": ("textutil_sort_types.definition", "textutil_sort_adapter_primitives.definition"), "shell_output_native": ("shell_output_primitives.definition",), "shell_scanner_api": ("shell_scanner_api_primitives.definition",), "kernel_creation": ("kernel_creation_primitives.definition",), "boot_arguments": ("boot_arguments_primitives.definition",), "cmd_getopt_native": ("cmd_getopt_primitives.definition",), "shell_lines": ("shell_lines_primitives.definition",), "guest_abi": ("guest_abi_native.definition",), "sed_native": ("sed_native_abi.definition",), "find_expression": ("find_expression_types.definition",), "find_command": ("find_entry.definition", "find_command_types.definition"), "find_command_native": ("find_entry.definition", "find_command_types.definition", "find_command_storage.definition"), "boot_jj": ("boot_jj_primitives.definition",), "textutil_options": ("textutil_option_arities.definition",), "shell_utilities": ("shell_utilities_primitives.definition",), "kernel_transport": ("kernel_transport_native.definition",), "kernel_system": ("process_wait_protocol.definition", "kernel_system_native.definition"), "pinbox_walk": ("pinbox_walk_primitives.definition",), "shell_paths": ("shell_paths_primitives.definition",), "find_traversal": ("find_entry.definition", "find_traversal_native.definition"), "find_traversal_factory": ("find_entry.definition", "find_traversal_factory_native.definition"), "cmd_helpers": ("cmd_helpers_primitives.definition",), "regex_parser_group": ("regex_parser_group_native.definition",), "regex_parser": ("regex_parser_native.definition",), "textutil_checksum": ("textutil_checksum_primitives.definition",), "textutil_date": ("textutil_date_types.definition",), "textutil_date_native": ("textutil_date_types.definition", "textutil_date_storage.definition"), "pinbox_frontend": ("pinbox_config_native.definition", "pinbox_command_native.definition", "pinbox_frontend_primitives.definition"), "pinbox_persistence": ("pinbox_config_native.definition", "pinbox_command_native.definition",), "vfs_path": ("vfs_path_native.definition",), "workspace_snapshot": ("workspace_snapshot_primitives.definition",), "workspace_control": ("workspace_control_primitives.definition",), "shell_stat": ("shell_stat_native.definition",), "textutil_mktemp": ("textutil_mktemp_primitives.definition",), "find_xargs": ("find_xargs_primitives.definition",), "shell_ls": ("shell_ls_storage.definition",), "kernel_object_io": ("kernel_object_io_primitives.definition",), "kernel_signal": ("kernel_signal_primitives.definition",), "textutil_transform_command": ("textutil_transform_primitives.definition",), "shell_chmod": ("shell_chmod_primitives.definition",), "cmd_path": ("cmd_path_native.definition",), "cmd_path_factory": ("cmd_path_native.definition", "cmd_path_primitives.definition"), "boot_policy": ("boot_policy_primitives.definition",), "kernel_envelope": ("kernel_envelope_inspect.definition",), "search_match": ("search_match_owned.definition",), "search_match_native": ("search_match_owned.definition", "search_match_storage.definition"), "workspace_apply": ("workspace_apply_native.definition",), "shell_patch": ("shell_patch_primitives.definition",), "workspace_exchange": ("workspace_exchange_native.definition",), "shell_read": ("shell_read_references.definition",), "shell_read_native": ("shell_read_storage.definition",), "shell_predicates": ("shell_predicates_faults.definition",), "shell_predicates_native": ("shell_predicates_faults.definition", "shell_predicates_storage.definition"), "textutil_stream_command": ("textutil_stream_loop.definition",), "textutil_stream_command_native": ("textutil_stream_loop.definition", "textutil_stream_primitives.definition"), "kernel_flow_runtime": ("kernel_flow_primitives.definition",), "shell_launch_native": ("shell_launch_storage.definition",), "boot_setup": ("boot_setup_native.definition",), "textutil_sort_command": ("textutil_sort_types.definition",), "textutil_sort_command_native": ("textutil_sort_types.definition", "textutil_sort_primitives.definition"), "find_action_native": ("find_entry.definition", "find_format_storage.definition", "find_action_storage.definition"), "find_action": ("find_entry.definition", "find_action_loop.definition"), "tty_policy": ("tty_screen_storage.definition", "tty_stream_storage.definition", "tty_policy_storage.definition"), "pinbox_command": ("pinbox_config_native.definition", "pinbox_command_native.definition",), "kernel_mapping": ("kernel_mapping_native.definition",), "blk_policy": ("blk_policy_native.definition",), "kernel_io": ("kernel_io_native.definition",), "shell_path_io": ("shell_path_io_native.definition",), "shell_transfer": ("shell_transfer_native.definition",), "find_format_native": ("find_entry.definition", "find_format_storage.definition"), "find_format": ("find_entry.definition",), "find_predicate_factory": ("find_entry.definition", "find_predicate_types.definition", "find_predicate_native.definition"), "find_predicate": ("find_entry.definition", "find_predicate_types.definition"), "elf_segments": ("elf_segments_native.definition",), "kernel_signal_calls": ("process_wait_protocol.definition",), "textutil_diff": ("diff_execute.definition",), "textutil_diff_format": ("diff_file.definition", "diff_format.definition"), "tty_screen": ("tty_screen_storage.definition",), "tty_stream_native": ("tty_screen_storage.definition", "tty_stream_storage.definition"), "kernel_image": ("kernel_image_native.definition",), "kernel_wait": ("process_wait_protocol.definition", "kernel_wait_native.definition"), "stubs_policy": ("stubs_types.definition",), "stubs_policy_native": ("stubs_types.definition", "stubs_bindings.definition"), "vfs_content": ("vfs_content_native.definition",), "pinbox_protocol": ("pinbox_protocol_native.definition",), "boot_network": ("boot_network_native.definition",), "boot_run": ("boot_run_native.definition",), "search_command": ("search_owned.definition",), "search_command_native": ("search_owned.definition", "search_native.definition"), "shell_simple": ("simple_native.definition",), "kernel_events": ("process_wait_protocol.definition",), "kernel_process_calls": ("process_wait_protocol.definition",), "kernel_filesystem": ("exec_callables.definition",), "textutil_diff_command": ("diff_file.definition", "diff_execute.definition", "diff_native.definition"), "kernel_network": ("network_protocol.definition",), "kernel_exec": ("exec_callables.definition",)}

FOREIGN_SOURCES["glob_public"] += ("glob_public_types.soma", "glob_public_types.exp", "glob_public_aliases.definition")

DEPENDENCIES = {"search_public_facade": ["shell_words", "search_select", "search_public_root"],"sed_root_runtime": ["shell_words", "sed_policy"],"cmd_public_facade": ["cmd_getopt"],"elf_root_runtime": ["elf_segments"],"sed_public_types": ["shell_words", "sed_policy"],
"textutil_public_types": ["shell_words", "shell_scan", "shell_glob", "textutil_core", "textutil_diff"],
"findx_public_types": ["shell_words", "find_expression"],
"pinbox_public_types": ["shell_words", "pinbox_json", "pinbox_config", "pinbox_archive"],
    'kernel_execution_bootstrap_root': ['kernel_exec_provider', 'kernel_runtime_slots'],
    'kernel_dump_bootstrap_root': ['kernel_runtime_logging'],
    'kernel_startup_bootstrap_root': ['kernel_policy', 'kernel_process_calls', 'kernel_process', 'kernel_process_live', 'kernel_runtime_slots'],
    "kernel_early_root": ['kernel_machine_provider', 'kernel_signal_provider', 'kernel_runtime_slots', 'kernel_root_base', 'kernel_public_object', 'kernel_proc_layout', 'kernel_initial_state'],
    "kernel_filesystem_root": ['kernel_policy', 'kernel_filesystem', 'kernel_vector', 'kernel_sysio', 'kernel_syscall', 'kernel_syscall_dispatch', 'kernel_syscall_support', 'kernel_syscall_providers', 'kernel_file_providers', 'kernel_small', 'kernel_process', 'kernel_space', 'kernel_memory', 'kernel_shared_maps'],
    "shell_path_root": ['shell_path_provider', 'shell_patch_provider', 'shell_vfs_commands', 'shell_words', 'shell_output', 'shell_paths', 'shell_chmod', 'shell_permissions', 'shell_patch'],
    "shell_filesystem_root": ['shell_path_provider', 'shell_patch_provider', 'shell_vfs_commands', 'shell_words', 'shell_output', 'shell_paths', 'shell_chmod', 'shell_permissions', 'shell_patch'],
    "kernel_descriptor_readiness_root": ['kernel_process_access', 'kernel_flow_provider', 'kernel_descriptor_api', 'kernel_shared_maps', 'kernel_ready_native', 'kernel_event_providers', 'kernel_wait_root', 'kernel_root_base', 'kernel_small', 'kernel_policy', 'kernel_sysio', 'kernel_process', 'kernel_memory', 'kernel_ready', 'kernel_events', 'kernel_vector', 'kernel_space'],
    "shell_command_runtime_root": ['shell_external_provider', 'shell_runtime_scope', 'shell_runtime_top', 'shell_runtime', 'shell_git', 'shell_lexical_native', 'shell_command_envelope_provider', 'shell_text_provider', 'shell_state_builtins', 'shell_command_tools', 'shell_command_scope'],
    "kernel_syscall_effects_root": ['kernel_event_providers', 'kernel_signal_provider', 'kernel_socket_runtime', 'kernel_network_provider', 'kernel_network_effects', 'kernel_process_live', 'kernel_guest_services', 'kernel_runtime_logging', 'kernel_runtime_slots'],
    "shell_scanner_root": ['shell_scanner_provider', 'shell_public_providers'],
    "kernel_lifecycle_root": ['kernel_lifecycle_provider', 'kernel_creation_provider', 'kernel_runtime_slots'],
    "shell_scope_root": ['shell_scope_provider'],
    "kernel_image_mapping_root": ['kernel_memory_root', 'kernel_memory_provider', 'kernel_image_provider', 'kernel_mapping_provider', 'kernel_image_logging', 'kernel_runtime_slots'],
    "shell_state_root": ["shell_channel_native", "shell_public_providers"],
    "kernel_io_root": ["kernel_object_provider", "kernel_io_effect_provider", "kernel_transport_provider", "kernel_flow_provider"],
    "kernel_exec_clone_root": ["kernel_exec_provider", "kernel_exec_elf", "kernel_clone_provider", "kernel_runtime_logging"],
    "kernel_program_root": ["kernel_program_provider", "kernel_runtime_logging"],
    "kernel_runtime_root": ["kernel_runtime_provider", "kernel_runtime_logging"],
    "kernel_routing_root": ["kernel_syscall", "kernel_syscall_dispatch", "kernel_syscall_support", "kernel_syscall_providers"],
    "shell_parsed": ["shell_script", "shell_script_redirection", "shell_script_simple"],
    "shell_command_dispatch": ["shell_command", "shell_command_envelope"],
    'kernel_exec_elf': ["elf_root_runtime"],

    "kernel_shared_maps": ["kernel_small", "kernel_policy", "kernel_sysio", "kernel_process", "kernel_memory"],
    "kernel_process_live": ["kernel_process_calls", "kernel_process"],
    "kernel_event_providers": ["kernel_ready", "kernel_events"],
    "kernel_file_providers": ["kernel_filesystem", "kernel_sysio", "kernel_syscall_providers"],
    "kernel_syscall_providers": ["kernel_syscall", "kernel_syscall_dispatch", "kernel_syscall_support"],
    "kernel_syscall_dispatch": ["kernel_syscall"],"pinbox_root_runtime": ["shell_words", "pinbox_json", "pinbox_archive", "pinbox_config", "pinbox_protocol", "pinbox_command", "pinbox_wait", "pinbox_frontend", "pinbox_persistence", "pinbox_transport_runtime", "pinbox_bid_runtime"],
    "vfs_public_facade": ["vfs_storage", "vfs_creation", "vfs_projection", "vfs_content", "vfs_path", "vfs_path_runtime", "vfs_root_runtime"],
    "vfs_root_runtime": ["vfs_storage", "vfs_creation", "vfs_projection", "vfs_content", "vfs_path", "vfs_path_runtime"],
    "workspace_root_runtime": ["workspace_protocol", "workspace_public_runtime", "workspace_snapshot", "workspace_apply", "workspace_exchange", "workspace_control"],"regex_root_runtime": ["regex_parser", "regex_api"], "findx_root_runtime": ["shell_words", "find_expression"], "search_select_native": ["search_select"], "cmd_root_runtime": ["cmd_getopt"], "tty_root_runtime": ["tty_stream"], "shell_output_native": ["shell_words", "shell_output"], "boot_screen_native": ["boot_screen"], 'kernel_flow_runtime': ['kernel_flow'], 'shell_compat_arguments': [], 'shell_catalog': [], 'kernel_small': [], 'shell_interpreter': [], 'textutil_frontend': [], 'shell_api': [], 'boot_arguments': [], 'shell_command_envelope': [], 'vfs_creation': [], 'shell_scope': [], 'shell_lines': [], 'kernel_object_io': [], 'kernel_creation': [], 'kernel_flow': [], 'shell_lexical': [], 'shell_scanner_api': [], 'shell_checks': ['shell_words'], 'shell_clock': ['shell_words', 'shell_output'], 'shell_permissions': [], 'shell_channel': [], 'shell_lookup': ['shell_words'], 'shell_path_io': ['shell_words'], 'shell_heredoc': [], 'kernel_envelope': [], 'shell_utilities': [], 'shell_git': [], 'shell_file': [], 'shell_runtime': [], 'shell_ls': ['shell_words', 'shell_output'], 'shell_chmod': ['shell_words'], 'shell_mutation': ['shell_words', 'shell_output'], 'shell_links': [], 'regex_api': [], 'glob_api': [], 'shell_stat': ['shell_words'], 'shell_compgen': [], 'mem_runtime': [], 'workspace_exchange': [], 'workspace_control': [], 'kernel_process_calls': ['kernel_policy'], 'kernel_ready': ['kernel_policy'], 'kernel_high_init': [], 'pinbox_frontend': ['shell_words', 'pinbox_config', 'pinbox_command'], 'kernel_sysio': ['kernel_policy', 'kernel_vector'], 'shell_paths': ['shell_words', 'shell_output'], 'textutil_options': [], 'kernel_system': [], 'blk_policy': [], 'pinbox_persistence': ['shell_words', 'pinbox_config', 'pinbox_command'], 'guest_memory': [], 'kernel_wait': ['kernel_policy'], 'kernel_signal_calls': ['kernel_policy'], 'shell_read': ['shell_words'], 'workspace_snapshot': [], 'tar_fields': [], 'tar_load': ['tar_fields'], 'elf_segments': [], 'elf_stack': [], 'elf_header': [], 'elf_load': [], 'boot_layout': [], 'boot_jj': [], 'boot_screen': [], 'vfs_path': [], 'vfs_content': [], 'stubs_policy': ['shell_words'], 'cmd_path': [], 'cmd_helpers': ['shell_words', 'command_lines'], 'workspace_protocol': [], 'workspace_apply': [], 'kernel_runtime': ['kernel_policy'], 'shell_transfer': ['shell_words', 'shell_output'], 'shell_patch': ['shell_words'], 'shell_simple': ['shell_words'], 'shell_launch': ['shell_words'], 'kernel_program': ['kernel_policy'], 'search_command': ['shell_words', 'search_options', 'search_select', 'search_walk', 'search_output'], 'find_command': ['shell_words'], 'textutil_transform_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], 'cmd_getopt': [], 'boot_network': [], 'kernel_events': ['kernel_policy'], 'textutil_stream_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], 'sed_runtime': ['shell_words', 'sed_policy'], 'pinbox_walk': ['shell_words'], 'find_xargs': ['shell_words', 'command_lines'], 'find_action': ['shell_words'], 'boot_setup': [], 'boot_run': [], 'pinbox_hunks': ['shell_words'], 'pinbox_wait': ['shell_words'], 'textutil_sort_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core', 'textutil_sort'], 'pinbox_command': ['shell_words', 'pinbox_config'], 'boot_policy': ['shell_words'], 'find_traversal': [], 'tty_policy': ['shell_words'], 'shell_redirection': ['shell_words'], 'textutil_diff_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core', 'textutil_diff'], 'pinbox_bid': ['shell_words', 'pinbox_config'], 'tty_stream': ['shell_words'], 'find_predicate': ['shell_words', 'find_format'], 'pinbox_archive': ['shell_words'], 'regex_parser': ['shell_words'], 'kernel_network': ['kernel_policy'], 'pinbox_protocol': ['shell_words'], 'tty_screen': ['shell_words'], 'find_expression': ['shell_words'], 'search_walk': ['shell_words'], 'find_format': ['shell_words'], 'search_options': ['shell_words'], 'textutil_checksum': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], 'textutil_mktemp': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], "textutil_seq": ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], "search_select": ['shell_words'], "pinbox_config": ['shell_words'], "shell_execution": ["shell_words"], "search_output": ["shell_words"], "textutil_date": ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], "search_match": ['shell_words'], "kernel_filesystem": ['kernel_policy'], "pinbox_json": ['shell_words'], "textutil_diff": ["shell_words", "shell_scan", "shell_glob", "textutil_core"], "kernel_exec": ["kernel_policy"], "shell_predicates": ["shell_words", "shell_scan", "shell_glob"], "textutil_core": ["shell_words", "shell_scan", "shell_glob"], "textutil_sort": ["shell_words", "shell_scan", "shell_glob", "textutil_core"], "sed_policy": ["shell_words"], "shell_output": ["shell_words"], "shell_fields": ["shell_words", "shell_scan", "shell_glob"], "shell_state": ["shell_words"], "shell_scan": ["shell_words"], "shell_glob": ["shell_words", "shell_scan"],
                "shell_encode": ["shell_words", "shell_scan"],
                "shell_lexer": ["shell_words", "shell_scan", "shell_encode"],
                "shell_arith": ["shell_words", "shell_scan", "shell_encode", "shell_lexer"],
                "shell_expand": ["shell_words", "shell_scan", "shell_glob"],
                "kernel_clone": ["kernel_policy"], "kernel_lifecycle": ["kernel_policy"], "kernel_descriptor": ["kernel_policy"], "kernel_signal": ["kernel_policy"], "kernel_socket": [], "kernel_io": ["kernel_policy"], "kernel_transport": ["kernel_policy"], "kernel_vector": ["kernel_policy"], "kernel_mapping": ["kernel_policy"], "kernel_memory": ["kernel_policy", "kernel_space"], "kernel_image": ["kernel_policy"]}


MODULES["workspace_public_facade"] = ("workspace_public_facade", set(),
    {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"})
DEPENDENCIES["workspace_public_facade"] = ["workspace_protocol"]
FOREIGN_SOURCES["workspace_public_facade"] = (
    "workspace_public_primitives.definition", "workspace_exchange_native.definition",
    "vfs_storage_native.definition", "workspace_root_native.definition",
    "workspace_protocol_primitives.definition", "workspace_publication.definition")


MODULES["guest_public_facade"] = ("guest_public_facade", set(),
    {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"})
FOREIGN_SOURCES["guest_public_facade"] = (
    "guest_layout_native.definition", "guest_public_primitives.definition",
    "guest_publication.definition", "guest.build.toml")


MODULES["tty_public_facade"] = ("tty_public_facade", set(),
    {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"})
DEPENDENCIES["tty_public_facade"] = ["shell_words", "tty_stream"]
FOREIGN_SOURCES["tty_public_facade"] = (
    "tty_screen_storage.definition", "tty_stream_storage.definition",
    "tty_policy_storage.definition", "tty_publication.definition")


MODULES["regex_public_facade"] = ("regex_public_facade", set(),
    {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"})
DEPENDENCIES["regex_public_facade"] = ["shell_words", "regex_parser", "regex_api"]
FOREIGN_SOURCES["regex_public_facade"] = (
    "regex_parser_native.definition", "regex_root_native.definition", "regex_publication.definition")


# Type views select checked Source records without changing runtime Source bodies.
for _consumer, _policy in (("mem_public", "allocator"), ("stubs_public", "stubs_policy")):
    _schema_sources = [*DEPENDENCIES.get(_policy, []), _policy]
    DEPENDENCIES[_consumer] = list(dict.fromkeys([*DEPENDENCIES.get(_consumer, []), *_schema_sources]))
    DEPENDENCIES[_consumer + "_types"] = _schema_sources
    FOREIGN_SOURCES[_consumer] = tuple(dict.fromkeys((*FOREIGN_SOURCES[_consumer],
        *FOREIGN_SOURCES.get(_policy, ()), _consumer + "_view.definition")))
    FOREIGN_SOURCES[_consumer + "_types"] = tuple(dict.fromkeys((*FOREIGN_SOURCES[_consumer + "_types"],
        *FOREIGN_SOURCES.get(_policy, ()))))

RECORD_VIEW_POLICIES = {"mem_public": "allocator", "mem_public_types": "allocator",
                        "stubs_public": "stubs_policy", "stubs_public_types": "stubs_policy"}

PUBLIC_RECORD_VIEWS = {
    "mem_public": ("allocator", "Allocator_policy", b"range", b"public_memory",
                   b"page round_up round_down lo hi free effects init total_free release "
                   b"reserve_at runs alloc is_free reserve_free_in", ["Policy", "Runtime"]),
    "stubs_public": ("stubs_policy", "Stubs_policy", b"rule", b"public_stubs",
                     b"native storage runtime_native runtime_storage rules_path log_path not_repo "
                     b"defaults unescape cut parse_line matches find git_args file_rules record run install", ["Policy"]),
}


# Native Soma owns each complete facade recipe; this map only routes entry points.
NATIVE_PROJECTS = {
    "guest_public_facade": ("guest.build.toml", "guest_source", "guest.ml"),
    "workspace_public_facade": ("workspace.build.toml", "source", "workspace.ml"),
    "regex_public_facade": ("regex.build.toml", "source", "regex.ml"),
    "search_public_facade": ("search.build.toml", "source", "search.ml"),
    "cmd_public_facade": ("cmd.build.toml", "source", "cmd.ml"),
    "tty_public_facade": ("tty.build.toml", "source", "tty.ml"),
    "vfs_public_facade": ("vfs.build.toml", "source", "vfs.ml"),
}
for _module, (_config, _, _) in NATIVE_PROJECTS.items():
    if _config not in FOREIGN_SOURCES[_module]:
        FOREIGN_SOURCES[_module] += (_config,)

NATIVE_COMPOSITIONS = {
    "blk_public", "mem_public", "stubs_public", "glob_public",
    "findx_root_runtime", "sed_root_runtime", "textutil_root_runtime",
}
for _module in NATIVE_COMPOSITIONS:
    FOREIGN_SOURCES[_module] += (_module + '.compose.toml',)


def compose_products(work, native, destination, module, unit, inputs, names):
    """Publish through Soma; Python only copies complete inputs and origin data.

    The ordered receipt is produced by Soma, not reconstructed from dict order.
    Keep original compiler/receipt origin edges for independent recursive audits.
    """
    artifact_origin.publication_origins(inputs)
    config = work / (module + '.compose.toml')
    sources = {name: hashlib.sha256((work / name).read_bytes()).hexdigest() for name in names}
    inventory = {}
    for alias, data in inputs.items():
        if len(data.origins) != 1 or data.origins[0]['kind'] not in {'compiler', 'receipt'}:
            raise ValueError('native composition requires a complete compiler/receipt input: ' + alias)
        origin = data.origins[0]
        if origin['kind'] == 'compiler':
            source = native / origin['artifact']
        else:
            source = work / 'composition-inputs' / alias / origin['product']
            source.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(destination / origin['product'], source)
            receipt_path = ROOT / 'build' / ('soma-' + origin['owner'] + '.json')
            receipt = json.loads(receipt_path.read_text())
            # Capture the whole dependency closure already checked by the gate.
            for name, digest in receipt['source'].items():
                copied = source.parent / 'source' / name
                copied.parent.mkdir(exist_ok=True)
                shutil.copyfile(ROOT / 'soma' / name, copied)
                sources[str(copied.relative_to(work))] = digest
            copied = source.parent / 'receipt.json'
            shutil.copyfile(receipt_path, copied)
            sources[str(copied.relative_to(work))] = hashlib.sha256(copied.read_bytes()).hexdigest()
        if source.read_bytes() != data:
            raise ValueError('native composition input changed: ' + alias)
        inventory[alias] = {'owner': origin['owner'], 'path': str(source.relative_to(work)),
                            'sha256': hashlib.sha256(data).hexdigest()}
    config_hash = hashlib.sha256(config.read_bytes()).hexdigest()
    lines = ['format = 1', 'config-sha256 = ' + json.dumps(config_hash), '[sources]']
    lines += [json.dumps(path) + ' = ' + json.dumps(digest) for path, digest in sorted(sources.items())]
    for alias, product in inventory.items():
        lines.append('[products.' + json.dumps(alias) + ']')
        lines += [key + ' = ' + json.dumps(value) for key, value in product.items()]
    manifest = native / 'composition-inputs.toml'
    manifest.write_text('\n'.join(lines) + '\n')
    subprocess.run([compiler(), 'project', 'assemble', '--config', str(config),
                    '--inventory', str(manifest), '--unit', unit], cwd=work, check=True)
    recipe = tomllib.loads(config.read_text())['units'][unit]
    output = (work / recipe['output']).read_bytes()
    ordered = tomllib.loads((native / (unit + '.composition.toml')).read_text())
    if (ordered['config-sha256'] != config_hash or ordered['inventory-sha256'] != hashlib.sha256(manifest.read_bytes()).hexdigest()
            or ordered['sha256'] != hashlib.sha256(output).hexdigest()):
        raise ValueError('native composition receipt differs')
    origins, cursor = [], 0
    for part in ordered['parts']:
        if 'whitespace' in part:
            data = artifact_origin.Product.whitespace(part['whitespace'].encode())
        else:
            data = inputs[part['product']]
            if (part['owner'] != inventory[part['product']]['owner'] or part['size'] != len(data)
                    or part['sha256'] != hashlib.sha256(data).hexdigest()):
                raise ValueError('native composition input receipt differs')
        if output[cursor:cursor + len(data)] != data:
            raise ValueError('native output is not the recorded whole product')
        cursor += len(data)
        origins.extend(data.origins)
    if cursor != len(output):
        raise ValueError('unaccounted native composition bytes')
    return artifact_origin.Product(output, origins)


def compiler():
    configured = os.environ.get("SOMA")
    if configured:
        return shutil.which(configured) or configured
    sibling = ROOT.parent / "soma/_build/install/default/bin/soma"
    return str(sibling) if sibling.is_file() else "soma"


def replace_if_changed(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists() and path.read_bytes() == data:
        return
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        stream.write(data)
    temporary.chmod(0o644)
    temporary.replace(path)


def prepare_dune_project(project):
    """Own the language minimum before Mirage compiles its configuration."""
    if not project.is_file():
        replace_if_changed(project, b"(lang dune 3.13)\n")
        return
    text = project.read_text()
    language = re.search(r"\(lang dune ([0-9]+)\.([0-9]+)\)", text)
    if language is None:
        raise RuntimeError("Missing Dune language declaration in " + str(project))
    updated = text
    if tuple(map(int, language.groups())) < (3, 13):
        updated = text[:language.start()] + "(lang dune 3.13)" + text[language.end():]
    # Mirage respects project files without its ownership footer. Otherwise
    # its initial skeleton replaces our minimum with Dune 2.9 before the
    # configuration executable can even be built.
    updated = re.sub(r"(?m)^;; Generated by mirage[^\n]*\n?", "", updated)
    replace_if_changed(project, updated.encode())


def checked_public_type_artifact(destination, module, artifact=None):
    receipt = json.loads((ROOT / "build" / ("soma-" + module + ".json")).read_text())
    for source, digest in receipt["source"].items():
        if hashlib.sha256((ROOT / "soma" / source).read_bytes()).hexdigest() != digest:
            raise RuntimeError("Stale checked public type source: " + source)
    path = destination / (artifact or (module + ".rendered"))
    if not path.is_file():
        path = ROOT / "unikernel/lx" / path.name
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != receipt["products"][path.name]:
        raise RuntimeError("Public type provenance differs: " + module)
    return artifact_origin.receipt_product(module, path.name, data, receipt)


def checked_block_storage(destination):
    """Authenticate the complete original policy and its canonical record owner."""
    checked_public_type_artifact(destination, "blk_policy", "blk_policy.mli")
    data = checked_public_type_artifact(destination, "blk_policy", "blk_policy_native_owned.manifest")
    lines = data.decode().splitlines()
    rows = [shlex.split(row) for row in lines[1:]]
    if lines[0] != "soma-native-owned-v1" or len(rows) != 1 or rows[0][0] != "blk_policy_native.device":
        raise RuntimeError("Missing checked block storage layout")
    _, _, _, filename, digest = rows[0]
    canonical = checked_public_type_artifact(destination, "blk_policy", filename)
    if hashlib.sha256(canonical).hexdigest() != digest:
        raise RuntimeError("Block storage provenance differs: " + filename)
    return Path(filename).stem.capitalize() + ".t"


def checked_namespace_artifact(products, module, kind, namespace, labels):
    rows = [shlex.split(row) for row in products[module + "_native_" + kind + ".manifest"].decode().splitlines()[1:]]
    selected = [row for row in rows if row[1] == namespace]
    if ([row[6] for row in selected] != labels
            or [row[8] for row in selected] != list(map(str, range(len(labels))))
            or any(row[0] != namespace + "." + row[6] for row in selected)
            or len({row[4] for row in selected}) != 1):
        raise RuntimeError("Unexpected checked native publication scope: " + namespace)
    contents = products[selected[0][4]]
    if any(hashlib.sha256(contents).hexdigest() != row[5] for row in selected):
        raise RuntimeError("Checked native publication artifact differs: " + namespace)
    return contents


def checked_namespace_artifact_from_receipt(destination, module, kind, namespace, labels):
    receipt = json.loads((ROOT / ("build/soma-" + module + ".json")).read_text())
    for name, digest in receipt["source"].items():
        if hashlib.sha256((ROOT / "soma" / name).read_bytes()).hexdigest() != digest:
            raise RuntimeError("Stale checked publication Source: " + name)
    products = {}
    for name, digest in receipt["products"].items():
        data = (destination / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != digest:
            raise RuntimeError("Checked publication product provenance differs: " + name)
        products[name] = artifact_origin.receipt_product(module, name, data, receipt)
    rows = [shlex.split(row) for row in products[module + "_native_" + kind + ".manifest"].decode().splitlines()[1:]]
    if any(receipt["source"].get(row[2]) != row[3] for row in rows if row[1] == namespace):
        raise RuntimeError("Checked publication Source provenance differs: " + namespace)
    return checked_namespace_artifact(products, module, kind, namespace, labels)


def compiler_assembly(products, name, product=None):
    """Copy the complete Source-declared assembly emitted by Soma, unchanged."""
    fragment = products[name + ".assembly"]
    product = product or name
    for suffix in (".ml", ".mli", "_bindings.ml", "_bindings.mli"):
        products.pop(product + suffix, None)
    return fragment



def generate(destination, module="allocator"):
    product = MODULES[module][0]
    layout = NATIVE_LAYOUTS.get(module)
    expected_layout = None
    if module == "blk_public_types":
        checked_block_storage(destination)
    with tempfile.TemporaryDirectory(prefix="kykeon-soma-" + module + "-") as temporary:
        work = Path(temporary)
        names = tuple(name + suffix for name in [*DEPENDENCIES.get(module, []), module]
                      for suffix in (".soma", ".exp")) + FOREIGN_SOURCES.get(module, ())
        for name in names:
            shutil.copyfile(ROOT / "soma" / name, work / name)
        native = work / "native"
        compiler_products = artifact_origin.CompilerProducts(module, native)
        extract_env = os.environ.copy()
        # The compiler owns Source requirements, static-fragment checks and
        # complete assumption auditing, including cached project imports.
        extract_env["SOMA_REQUIRE_VERIFICATION"] = "1"
        binding_module = product[:1].upper() + product[1:] + "_bindings"
        if module in FOREIGN_SOURCES:
            extract_env["SOMA_OCAML_BINDINGS_MODULE"] = binding_module
        # Static drivers use plain extraction to preserve their native case and callback scopes.
        compiler_options = ["-no-soma-prelude"] if module in {'kernel_log_source_root','kernel_logger_root', 'kernel_public_includes_root', 'kernel_public_bind_root', 'kernel_public_wait_root', 'kernel_public_filesystem_root', 'kernel_public_ret_root', 'shell_header_namespace_root', 'shell_header_types_root', 'shell_header_layout_root', 'shell_header_factory_root', 'shell_output_lines_root', 'shell_output_words_root', 'shell_output_format_root', 'shell_dispatch_parse_root', 'shell_dispatch_lookup_root', 'shell_dispatch_external_root', 'kernel_image_type_root', 'shell_storage_types_root', 'kernel_module_aliases_root', 'shell_entry_public_root', 'shell_entry_binding_root', 'shell_entry_body_root', 'shell_predicate_expr_root', 'shell_predicate_public_root', 'shell_predicate_with_root', 'kernel_execution_bootstrap_root', 'kernel_dump_bootstrap_root', 'kernel_startup_bootstrap_root', 'shell_arithmetic_tokens_root', 'shell_arithmetic_evaluator_root', 'shell_arithmetic_public_root', 'shell_arithmetic_io_root', 'shell_arithmetic_parameter_root', "kernel_early_root", "kernel_filesystem_root", "shell_path_root", "shell_filesystem_root", "kernel_descriptor_readiness_root", "shell_command_runtime_root", "kernel_syscall_effects_root", "shell_scanner_root", "kernel_lifecycle_root", "shell_scope_root", "kernel_image_mapping_root", "shell_state_root", "kernel_io_root", "kernel_exec_clone_root", "kernel_program_root", "kernel_runtime_root", "kernel_routing_root", "shell_parsed", "shell_command_dispatch", "shell_command_scope", "kernel_memory_root", "shell_script_runners", "kernel_root_base", 'shell_mutual_entry', 'kernel_image_logging', 'shell_script_entry', 'kernel_exec_elf', 'kernel_machine_provider', 'kernel_wait_root', 'kernel_shared_maps', 'kernel_descriptor_api', 'kernel_runtime_slots', 'shell_text_provider', 'shell_command_envelope_provider', 'kernel_program_provider', 'kernel_flow_provider', 'shell_lookup_provider', 'kernel_process_live', 'shell_public_providers', 'kernel_network_effects', 'kernel_io_effect_provider', 'kernel_event_providers', 'kernel_transport_provider', 'shell_patch_provider', 'kernel_service_provider', 'shell_vfs_commands', 'kernel_file_providers', 'kernel_descriptor_provider', 'kernel_exec_provider', 'kernel_signal_provider', 'kernel_runtime_provider', 'kernel_mapping_provider', 'kernel_image_provider', 'shell_scanner_provider', 'kernel_program_storage', 'shell_inspection_provider', 'shell_launch_provider', 'shell_checked_commands', 'kernel_runtime_logging', 'kernel_clone_provider', 'kernel_syscall_providers', "shell_read_completion", 'kernel_lifecycle_provider', 'shell_script_simple', 'shell_script_redirection', 'shell_script_substitution', 'shell_script_fields', 'shell_script', 'kernel_syscall_support', 'kernel_creation_provider', 'kernel_object_provider', 'shell_mutation_provider', 'kernel_network_provider', 'shell_command_tools', "shell_state_builtins", "kernel_abi", "kernel_socket", "shell_compat_arguments", "find_expression_native", "findx_root_runtime", "regex_root_runtime", "pinbox_bid_runtime", "sed_root_runtime", "elf_root_runtime", "search_public_root", "pinbox_transport_runtime", "pinbox_root_runtime", "boot_outer_arguments", "boot_outer_coordinator", "boot_outer_execution", "boot_outer_flow", "boot_outer_logging", "boot_outer_net", "boot_outer_services", "boot_outer_setup", "textutil_root_runtime"} else []
        if module in NATIVE_PROJECTS:
            config, extraction, _ = NATIVE_PROJECTS[module]
            subprocess.run([compiler(), "project", "build", "--config", config],
                           cwd=work, env=extract_env, check=True)
            # Copy whole compiler outputs for the existing proof/provenance audit.
            # Soma's build graph owns selection, ordering and unit assembly.
            shutil.copytree(native / ".extract" / extraction, native, dirs_exist_ok=True)
        else:
            subprocess.run([compiler(), "extract", module + ".soma", *compiler_options, "-o", str(native)],
                           cwd=work, env=extract_env, check=True)
        verification = tomllib.loads((native / "verification.toml").read_text())
        if verification["format"] != 1 or verification["module"] != module:
            raise RuntimeError("Unexpected native verification receipt: " + module)
        definitions = {row["name"]: {k: row[k] for k in ("contract", "witness")}
                       for row in verification.get("definitions", [])}
        invariants = {row["name"] for row in verification.get("invariants", [])}
        required = {row["name"] for row in verification.get("properties", [])} | invariants
        assumptions = set(verification["used-assumptions"])
        # Importing the original record also checks its original policy's
        # expectations. Compose only an already approved, byte-authenticated
        # policy receipt, and require every imported proof fingerprint to match.
        view_policy = RECORD_VIEW_POLICIES.get(module)
        verified_policy_dependencies = {}
        if view_policy is not None:
            checked_public_type_artifact(destination, view_policy, MODULES[view_policy][0] + ".mli")
            policy_receipt = json.loads((ROOT / ("build/soma-" + view_policy + ".json")).read_text())
            checked_policy = tomllib.loads(checked_public_type_artifact(
                destination, view_policy, view_policy + ".verification.toml").decode())
            policy_proofs = {row["name"]: {key: row[key] for key in ("contract", "witness")}
                             for kind in ("properties", "invariants") for row in checked_policy.get(kind, [])}
            if set(policy_proofs) != set(policy_receipt["properties"]):
                raise RuntimeError("Imported policy proof inventory differs: " + view_policy)
            if set(checked_policy["used-assumptions"]) != set(policy_receipt["assumptions"]):
                raise RuntimeError("Unapproved imported policy assumptions: " + view_policy)
            if policy_proofs != policy_receipt["properties"]:
                raise RuntimeError("Imported policy proof differs: " + view_policy)
            for name, proof in policy_receipt["properties"].items():
                if definitions.get(view_policy + "." + name) != proof:
                    raise RuntimeError("Imported policy proof differs: " + view_policy + "." + name)
            verified_policy_dependencies[view_policy] = {
                "source": policy_receipt["source"], "properties": policy_receipt["properties"],
                "assumptions": policy_receipt["assumptions"],
                "interface": policy_receipt["products"][MODULES[view_policy][0] + ".mli"],
            }
        products = {
            module + ".verification.toml": compiler_products.read(native / "verification.toml"),
            "uint63.ml": compiler_products.read(native / "uint63.ml"),
            "soma_nat.ml": compiler_products.read(native / "soma_nat.ml"),
            product + ".mli": compiler_products.read(native / "prog.mli"),
            product + ".ml": compiler_products.read(native / "prog.ml"),
        }
        assembly_manifest = native / "native_assemblies.manifest"
        if assembly_manifest.is_file():
            data = compiler_products.read(assembly_manifest)
            rows = data.decode().splitlines()
            if rows[0] != "soma-native-assemblies-v1":
                raise RuntimeError("Unknown Source assembly manifest")
            seen = set()
            for row in rows[1:]:
                symbol, source, source_hash, filename, digest, program_hash, interface_hash, bindings_hash, layout_hash, contract = shlex.split(row)
                if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                    raise RuntimeError("Source assembly provenance differs: " + symbol)
                if filename not in {module + ".assembly", module + ".assembly-interface"} or filename in seen:
                    raise RuntimeError("Invalid Source assembly filename: " + filename)
                seen.add(filename)
                if definitions.get(symbol, {}).get("contract") != contract:
                    raise RuntimeError("Source assembly owner contract differs: " + symbol +
                                       " manifest=" + contract + " report=" + str(definitions.get(symbol)))
                for artifact, expected in [("prog.ml", program_hash), ("prog.mli", interface_hash), (binding_module[:1].lower() + binding_module[1:] + ".ml", bindings_hash)]:
                    if hashlib.sha256(compiler_products.read(native / artifact)).hexdigest() != expected:
                        raise RuntimeError("Source assembly input differs: " + artifact)
                abi_rows = [shlex.split(line) for line in
                            (native / "native_abi.manifest").read_text().splitlines()[1:]]
                # ABI strings use OCaml's escaped newline spelling. Assembly
                # identities contain checked identifiers and pattern structure only.
                layouts = [identity.replace("\\n", "\n")
                           for owner, namespace, captured_source, identity in abi_rows
                           if owner == symbol and captured_source == source_hash and
                           identity.startswith(("native-local-assembly-v1\\n", "native-static-assembly-v1\\n", "native-public-assembly-v1\\n"))]
                if len(layouts) != 1 or hashlib.sha256(layouts[0].encode()).hexdigest() != layout_hash:
                    raise RuntimeError("Source assembly layout differs: " + symbol)
                contents = compiler_products.read(native / filename)
                if hashlib.sha256(contents).hexdigest() != digest:
                    raise RuntimeError("Source assembly output differs: " + filename)
                products[filename] = contents
            products[module + "_native_assemblies.manifest"] = data
            if module + ".assembly-interface" in products:
                if seen != {module + ".assembly", module + ".assembly-interface"}:
                    raise RuntimeError("Incomplete compiler-owned public implementation/interface")
                products[product + ".ml"] = products[module + ".assembly"]
                products[product + ".mli"] = products[module + ".assembly-interface"]
        literal_contracts = {}
        literals = native / "native_literal_declarations.manifest"
        if module == "shell_catalog" and not literals.is_file():
            raise RuntimeError("Missing checked catalog literal declarations")
        if literals.is_file():
            data = compiler_products.read(literals)
            lines = data.decode().splitlines()
            if lines[0] != "soma-native-literal-declarations-v1":
                raise RuntimeError("Unknown literal declaration manifest")
            rows = [shlex.split(line) for line in lines[1:]]
            if module == "shell_catalog" and [(row[3], row[4]) for row in rows] != [("shell_catalog." + name, name) for name in ("builtins", "shell_builtins")]:
                raise RuntimeError("Unexpected checked catalog declaration inventory")
            abi = compiler_products.read(native / "native_abi.manifest")
            abi_rows = [shlex.split(line) for line in abi.decode().splitlines()[1:]]
            seen = set()
            for owner, source, source_hash, symbol, name, filename, digest, signature_hash, ml, mli, identity_hash, contract in rows:
                if owner != module + ".main" or not symbol.startswith(module + ".") or symbol in seen:
                    raise RuntimeError("Invalid literal declaration owner")
                seen.add(symbol)
                if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                    raise RuntimeError("Literal declaration Source differs")
                if not re.fullmatch(r"soma_literal_[0-9a-f]{64}\.declaration", filename):
                    raise RuntimeError("Invalid literal declaration filename")
                if hashlib.sha256(compiler_products.read(native / "prog.ml")).hexdigest() != ml or hashlib.sha256(compiler_products.read(native / "prog.mli")).hexdigest() != mli:
                    raise RuntimeError("Literal declaration complete inputs differ")
                identity = "\n".join(("native-literal-declaration-v1", module, symbol))
                if hashlib.sha256(identity.encode()).hexdigest() != identity_hash or not any(row[:3] == [owner, module, source_hash] and row[3].replace("\\n", "\n") == identity for row in abi_rows):
                    raise RuntimeError("Literal declaration ABI identity differs")
                if definitions.get(owner, {}).get("contract") != contract:
                    raise RuntimeError("Literal declaration owner contract differs")
                literal_contracts[symbol] = {"owner": owner, "contract": contract, "name": name, "artifact": filename}
                for suffix, expected in (("", digest), ("-interface", signature_hash)):
                    contents = compiler_products.read(native / (filename + suffix))
                    if hashlib.sha256(contents).hexdigest() != expected:
                        raise RuntimeError("Literal declaration artifact differs")
                    products[filename + suffix] = contents
            products[product + "_native_literal_declarations.manifest"] = data
            products[product + "_native_abi.manifest"] = abi
        expected_view = {
            "mem_public": ("mem_public_native.range", "mem_public_view.range_view", "Allocator_policy.range", "range"),
            "stubs_public": ("stubs_public_primitives.rule", "stubs_public_view.rule_view", "Stubs_policy.rule", "rule"),
        }
        views = native / "native_record_views.manifest"
        if module in expected_view and not views.is_file():
            raise RuntimeError("Missing checked native record view: " + module)
        if views.is_file():
            data = compiler_products.read(views)
            lines = data.decode().splitlines()
            if lines[0] != "soma-native-record-views-v1" or len(lines) != 2 or module not in expected_view:
                raise RuntimeError("Invalid native record view manifest")
            owner, source, source_hash, original, marker, target, name, ml, mli, identity_hash = shlex.split(lines[1])
            if owner != module + ".main" or (original, marker, target, name) != expected_view[module]:
                raise RuntimeError("Unexpected checked native record view inventory")
            if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                raise RuntimeError("Native record view Source differs")
            if hashlib.sha256(compiler_products.read(native / "prog.ml")).hexdigest() != ml or hashlib.sha256(compiler_products.read(native / "prog.mli")).hexdigest() != mli:
                raise RuntimeError("Native record view complete products differ")
            abi = compiler_products.read(native / "native_abi.manifest")
            identities = [row[3].replace("\\n", "\n") for line in abi.decode().splitlines()[1:]
                          if (row := shlex.split(line))[:3] == [owner, module, source_hash]
                          and row[3].startswith("native-extraction-record-view-v1\\n")]
            if len(identities) != 1 or hashlib.sha256(identities[0].encode()).hexdigest() != identity_hash:
                raise RuntimeError("Native record view ABI identity differs")
            products[product + "_native_record_views.manifest"] = data
            products[product + "_native_abi.manifest"] = abi
        required_equations = {
            "kernel_syscall_dispatch": ("kernel_syscall", "syscall_kind", "0"),
            "kernel_syscall_providers": ("kernel_syscall_dispatch", "routes", "14"),
        }
        type_equations = native / "native_type_equations.manifest"
        if module in required_equations and not type_equations.is_file():
            raise RuntimeError("Missing checked native type equation: " + module)
        if type_equations.is_file():
            data = compiler_products.read(type_equations)
            lines = data.decode().splitlines()
            if lines[0] != "soma-native-type-equations-v1":
                raise RuntimeError("Unknown native type equation manifest")
            abi = compiler_products.read(native / "native_abi.manifest")
            abi_rows = [shlex.split(line) for line in abi.decode().splitlines()[1:]]
            seen = set()
            for row in lines[1:]:
                owner, source, source_hash, original, target, name, arity, program_hash, interface_hash, identity_hash = shlex.split(row)
                if owner != module + ".main" or original in seen or not arity.isdecimal():
                    raise RuntimeError("Invalid native type equation ownership")
                seen.add(original)
                if module not in required_equations:
                    raise RuntimeError("Unregistered native type equation dependency")
                upstream, expected_name, expected_arity = required_equations[module]
                expected_target = MODULES[upstream][0].capitalize() + "." + expected_name
                if (original, target, name, arity) != (upstream + "." + expected_name, expected_target, expected_name, expected_arity):
                    raise RuntimeError("Unexpected checked native type equation inventory")
                checked_public_type_artifact(destination, upstream, MODULES[upstream][0] + ".mli")
                if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                    raise RuntimeError("Native type equation Source differs")
                if (hashlib.sha256(compiler_products.read(native / "prog.ml")).hexdigest() != program_hash
                        or hashlib.sha256(compiler_products.read(native / "prog.mli")).hexdigest() != interface_hash):
                    raise RuntimeError("Native type equation complete products differ")
                identities = [identity.replace("\\n", "\n") for symbol, namespace, captured_source, identity in abi_rows
                              if symbol == owner and namespace == module and captured_source == source_hash
                              and identity.startswith("native-extraction-type-equation-v1\\n")]
                identities = [identity for identity in identities if hashlib.sha256(identity.encode()).hexdigest() == identity_hash]
                if len(identities) != 1 or identities[0].splitlines()[2:] != [original, target, arity]:
                    raise RuntimeError("Native type equation ABI identity differs")
            if len(seen) != 1:
                raise RuntimeError("Incomplete checked native type equation inventory")
            products[product + "_native_type_equations.manifest"] = data
            products[product + "_native_abi.manifest"] = abi
        # Shared execution code is compiler output, never a handwritten
        # project adapter. Bind it to the same checked product receipt.
        for support in ("soma_effect.ml", "soma_handles.ml", "soma_word64.ml", "float64.ml"):
            if (native / support).is_file():
                products[support] = compiler_products.read(native / support)
        if module in FOREIGN_SOURCES:
            bindings = binding_module[:1].lower() + binding_module[1:] + ".ml"
            products[bindings] = compiler_products.read(native / bindings)
            interface = bindings + "i"
            if (native / interface).is_file():
                products[interface] = compiler_products.read(native / interface)
            for manifest_name, header in (("native_variants.manifest", "soma-native-variants-v1"),
                                           ("native_owned.manifest", "soma-native-owned-v1"),
                                           ("native_callables.manifest", "soma-native-callables-v1"),
                                           ("native_algebraic.manifest", "soma-native-algebraic-v1"),
                                           ("native_enums.manifest", "soma-native-enums-v1"),
                                           ("native_record_aliases.manifest", "soma-native-record-aliases-v1"),
                                           ("native_static_data.manifest", "soma-native-static-data-v1"),
                                           ("native_binding_initializers.manifest", "soma-native-binding-initializers-v1")):
                manifest = native / manifest_name
                if manifest_name in {"native_algebraic.manifest", "native_enums.manifest", "native_record_aliases.manifest", "native_static_data.manifest", "native_binding_initializers.manifest"} and not manifest.is_file():
                    continue
                data = compiler_products.read(manifest)
                lines = data.decode().splitlines()
                if lines[0] != header:
                    raise RuntimeError("Unknown native schema manifest format")
                for line in lines[1:]:
                    symbol, source, source_hash, filename, generated_hash = shlex.split(line)
                    if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                        raise RuntimeError("Native schema source provenance differs: " + symbol)
                    if Path(filename).name != filename or not filename.endswith(".ml"):
                        raise RuntimeError("Invalid generated native schema filename")
                    if manifest_name == "native_static_data.manifest" and not re.fullmatch(r"soma_data_[0-9a-f]{64}\.ml", filename):
                        raise RuntimeError("Invalid generated static data filename")
                    if manifest_name == "native_binding_initializers.manifest" and not re.fullmatch(r"soma_published_[0-9a-f]{64}\.ml", filename):
                        raise RuntimeError("Invalid generated initialized binding filename")
                    contents = compiler_products.read(native / filename)
                    if hashlib.sha256(contents).hexdigest() != generated_hash:
                        raise RuntimeError("Native schema product provenance differs: " + symbol)
                    products[filename] = contents
                    if layout is not None and symbol == layout[0]:
                        expected_layout = (layout[1].encode(), Path(filename).stem.capitalize().encode())
                products[product + "_" + manifest_name] = data
            projection_manifest = native / "native_binding_projections.manifest"
            if projection_manifest.is_file():
                data=compiler_products.read(projection_manifest);lines=data.decode().splitlines()
                if lines[0]!="soma-native-binding-projections-v1":raise RuntimeError("Unknown native projection manifest")
                seen=set()
                for row in lines[1:]:
                    symbol,namespace,source,source_hash,filename,digest,labels,owner,order=shlex.split(row)
                    if symbol in seen or not symbol.startswith(namespace+".") or not order.isdecimal():raise RuntimeError("Invalid projection ownership/order")
                    seen.add(symbol)
                    if source not in names or hashlib.sha256(compiler_products.read(work/source)).hexdigest()!=source_hash:raise RuntimeError("Projection Source provenance differs")
                    if Path(filename).name!=filename or not re.fullmatch(r"soma_values_[0-9a-f]{64}\.exports",filename):raise RuntimeError("Invalid projection artifact")
                    contents=compiler_products.read(native/filename)
                    if hashlib.sha256(contents).hexdigest()!=digest:raise RuntimeError("Projection artifact provenance differs")
                    products[filename]=contents
                products[product+"_native_binding_projections.manifest"]=data
            source_types = native / "native_source_type_reexports.manifest"
            if source_types.is_file():
                data = compiler_products.read(source_types)
                lines = data.decode().splitlines()
                if lines[0] != "soma-native-source-type-reexports-v1":
                    raise RuntimeError("Unknown Source type reexport manifest")
                entries = set()
                for line in lines[1:]:
                    symbol, namespace, source, source_hash, filename, generated_hash, public, target, order = shlex.split(line)
                    if not symbol.startswith(namespace + ".") or symbol in entries:
                        raise RuntimeError("Invalid or duplicate Source type reexport")
                    entries.add(symbol)
                    if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                        raise RuntimeError("Source type reexport source provenance differs")
                    if Path(filename).name != filename or not re.fullmatch(r"soma_source_types_[0-9a-f]{64}\.exports", filename):
                        raise RuntimeError("Invalid Source type export filename")
                    if not order.isdecimal():
                        raise RuntimeError("Invalid Source type export order")
                    contents = compiler_products.read(native / filename)
                    if hashlib.sha256(contents).hexdigest() != generated_hash:
                        raise RuntimeError("Source type export product provenance differs")
                    products[filename] = contents
                products[product + "_native_source_type_reexports.manifest"] = data
            type_manifest = native / "native_algebraic_reexports.manifest"
            if type_manifest.is_file():
                data = compiler_products.read(type_manifest)
                lines = data.decode().splitlines()
                if lines[0] != "soma-native-algebraic-reexports-v1":
                    raise RuntimeError("Unknown native algebraic reexport manifest")
                entries = set()
                for line in lines[1:]:
                    symbol, namespace, source, source_hash, filename, generated_hash, owner, target, order = shlex.split(line)
                    if not symbol.startswith(namespace + ".") or symbol in entries:
                        raise RuntimeError("Invalid or duplicate native type reexport")
                    entries.add(symbol)
                    if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                        raise RuntimeError("Native type reexport source provenance differs")
                    if Path(filename).name != filename or not re.fullmatch(r"soma_types_[0-9a-f]{64}\.exports", filename):
                        raise RuntimeError("Invalid native type export filename")
                    if not order.isdecimal():
                        raise RuntimeError("Invalid native type export order")
                    contents = compiler_products.read(native / filename)
                    if hashlib.sha256(contents).hexdigest() != generated_hash:
                        raise RuntimeError("Native type export product provenance differs")
                    products[filename] = contents
                products[product + "_native_algebraic_reexports.manifest"] = data
            value_manifest = native / "native_value_reexports.manifest"
            if value_manifest.is_file():
                data=compiler_products.read(value_manifest);lines=data.decode().splitlines()
                if lines[0] != 'soma-native-value-reexports-v1': raise RuntimeError('Unknown native value export manifest')
                seen=set()
                for row in lines[1:]:
                    symbol,namespace,source,source_hash,filename,digest,label,owner,order=shlex.split(row)
                    if symbol != namespace+'.'+label or symbol in seen: raise RuntimeError('Invalid/duplicate native value export')
                    seen.add(symbol)
                    if source not in names or hashlib.sha256(compiler_products.read(work/source)).hexdigest()!=source_hash: raise RuntimeError('Native value export source provenance differs')
                    if Path(filename).name!=filename or not re.fullmatch(r'soma_values_[0-9a-f]{64}\.exports',filename) or not order.isdecimal(): raise RuntimeError('Invalid native value export artifact/order')
                    contents=compiler_products.read(native/filename)
                    if hashlib.sha256(contents).hexdigest()!=digest: raise RuntimeError('Native value export product provenance differs')
                    products[filename]=contents
                products[product+'_native_value_reexports.manifest']=data
            declarations_manifest = native / "native_module_declarations.manifest"
            if declarations_manifest.is_file():
                data = compiler_products.read(declarations_manifest)
                lines = data.decode().splitlines()
                if lines[0] != "soma-native-module-declarations-v1":
                    raise RuntimeError("Unknown native module-declaration manifest")
                entries = set()
                for line in lines[1:]:
                    kind, symbol, namespace, source, source_hash, filename, generated_hash, label, target, order = shlex.split(line)
                    if kind not in {'alias','include'} or symbol != namespace + '.' + label or (namespace,label) in entries:
                        raise RuntimeError("Invalid or duplicate native module declaration: " + symbol)
                    entries.add((namespace,label))
                    if source not in names or hashlib.sha256(compiler_products.read(work/source)).hexdigest() != source_hash:
                        raise RuntimeError("Native module declaration source hash differs")
                    if Path(filename).name != filename or not re.fullmatch(r'soma_modules_[0-9a-f]{64}\.exports',filename) or not order.isdecimal():
                        raise RuntimeError("Invalid native module declaration artifact/order")
                    generated = compiler_products.read(native/filename)
                    if hashlib.sha256(generated).hexdigest() != generated_hash:
                        raise RuntimeError("Native module declaration product hash differs")
                    products[filename] = generated
                products[product + '_native_module_declarations.manifest'] = data
            module_manifest = native / "native_module_aliases.manifest"
            if module_manifest.is_file():
                data = compiler_products.read(module_manifest)
                lines = data.decode().splitlines()
                if lines[0] != "soma-native-module-aliases-v1":
                    raise RuntimeError("Unknown native module-alias manifest")
                entries = set()
                for line in lines[1:]:
                    symbol, namespace, source, source_hash, filename, generated_hash, alias, target, order = shlex.split(line)
                    if symbol != namespace + "." + alias or (namespace, alias) in entries:
                        raise RuntimeError("Invalid or duplicate native module alias: " + symbol)
                    entries.add((namespace, alias))
                    if source not in names or hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                        raise RuntimeError("Native module-alias source provenance differs: " + symbol)
                    if Path(filename).name != filename or not re.fullmatch(r"soma_modules_[0-9a-f]{64}\.exports", filename):
                        raise RuntimeError("Invalid native module export filename")
                    if not order.isdecimal():
                        raise RuntimeError("Invalid native module declaration order")
                    contents = compiler_products.read(native / filename)
                    if hashlib.sha256(contents).hexdigest() != generated_hash:
                        raise RuntimeError("Native module-alias product provenance differs: " + symbol)
                    products[filename] = contents
                products[product + "_native_module_aliases.manifest"] = data
            products[product + "_native_abi.manifest"] = compiler_products.read(native / "native_abi.manifest")
        if layout is not None:
            if expected_layout is None or module + ".assembly-interface" not in products:
                raise RuntimeError("Missing checked native storage publication: " + layout[0])
            for suffix in (".ml", ".mli"):
                aliases = re.findall(rb"^module ([A-Z][A-Za-z0-9_']*) = ([A-Z][A-Za-z0-9_']*)$",
                                     products[product + suffix], re.MULTILINE)
                if aliases.count(expected_layout) != 1:
                    raise RuntimeError("Checked native storage alias differs: " + layout[0])
        def compose(unit, inputs):
            return compose_products(work, native, destination, module, unit, inputs, names)

        if module == "blk_public":
            # Authenticate the original upstream storage and the complete
            # Source-owned public view before copying either artifact.
            owner = checked_block_storage(destination)
            prefix = checked_public_type_artifact(destination, "blk_public_types", "blk_public_types.rendered")
            manifest = checked_public_type_artifact(destination, "blk_public_types", "blk_public_types_native_source_type_reexports.manifest")
            exports = [shlex.split(row) for row in manifest.decode().splitlines()[1:]]
            if (len(exports) != 1 or exports[0][0] != "blk_public_types_primitives.t"
                    or exports[0][6:] != ["t", owner, "0"]):
                raise RuntimeError("Unexpected checked block record publication")
            for suffix in (".ml", ".mli"):
                output = product + suffix
                products[output] = compose(suffix[1:], {"prefix": prefix, "body": products[output]})
        if module == "findx_root_runtime":
            assembly = compiler_assembly(products, "findx_root_runtime", product)
            for row in products[product + "_native_binding_initializers.manifest"].decode().splitlines()[1:]:
                namespace, source, digest, filename, product_hash = shlex.split(row)
                if namespace != "findx_publication" or products[filename] not in assembly:
                    raise RuntimeError("Checked Findx prefix capture differs: " + filename)
                products.pop(filename)
            products["findx.ml"] = compose("ml", {"body": assembly, "tail": checked_public_type_artifact(destination, "findx_public_types", "findx_public_tail.rendered")})
        if module == "elf_root_runtime":
            products["elf.ml"] = compiler_assembly(products, "elf_root_runtime")
        if module == "guest_public_facade":
            products["guest.ml"] = compiler_products.read(native / "guest.ml")
        if module == "search_public_facade":
            checked_public_type_artifact(destination, "search_select", "search_select.mli")
            types = [shlex.split(row) for row in products[module + "_native_source_type_reexports.manifest"].decode().splitlines()[1:]]
            aliases = checked_namespace_artifact(products, module, "module_aliases", "search_publication", ["W", "Command"])
            alias_rows = [shlex.split(row) for row in products[module + "_native_module_aliases.manifest"].decode().splitlines()[1:]]
            values = [shlex.split(row) for row in products[module + "_native_value_reexports.manifest"].decode().splitlines()[1:]]
            projections = [shlex.split(row) for row in products[module + "_native_binding_projections.manifest"].decode().splitlines()[1:]]
            initializers = [shlex.split(row) for row in products[module + "_native_binding_initializers.manifest"].decode().splitlines()[1:]]
            if ([row[7] for row in alias_rows] != ["Search_walk", "Search_command_native"]
                    or [row[1] for row in types] != ["search_publication"] * 4
                    or [row[6] for row in types] != ["matcher", "opts", "state", "rule"]
                    or [row[8] for row in types] != list(map(str, range(4))) or len({row[4] for row in types}) != 1
                    or [row[1] for row in values] != ["search_publication"] * 5
                    or [row[6] for row in values] != ["grep_spec", "rg_spec", "rg_types", "parse_ignore", "ignore_verdict"]
                    or [row[8] for row in values] != list(map(str, range(5)))
                    or len(projections) != 1 or projections[0][0] != "search_publication.members"
                    or projections[0][6] != "build,word_ok,spans,expand_replacement,replace_line,primitives,native,search_text_with,search_text,search_file_with,search_file,grep_with,rg_with,grep,rg"
                    or projections[0][8] != "5" or len(initializers) != 1 or initializers[0][0] != "search_publication"):
                raise RuntimeError("Unexpected checked Search public declaration inventory")
            products["search.ml"] = compiler_products.read(native / "search.ml")
            products.pop(initializers[0][3])
            for suffix in (".ml", ".mli", "_bindings.ml", "_bindings.mli"):
                products.pop(module + suffix, None)
        if module == "workspace_public_facade":
            rows = [shlex.split(row) for row in products[module + "_native_source_type_reexports.manifest"].decode().splitlines()[1:]]
            if ([row[1] for row in rows] != ["workspace_publication"] * 2
                    or [row[6] for row in rows] != ["entry", "t"]
                    or len({row[4] for row in rows}) != 1):
                raise RuntimeError("Unexpected checked Workspace public type namespace")
            values = checked_namespace_artifact(products, module, "value_reexports", "workspace_publication",
                ["limit", "put_int", "encode", "decode", "parts", "entries", "guest_only", "snapshot", "apply",
                 "exchange_operations", "exchange", "control_operations", "create", "call", "fetch", "checkpoint"])
            products["workspace.ml"] = compiler_products.read(native / "workspace.ml")
        if module == "sed_root_runtime":
            assembly = compiler_assembly(products, "sed_root_runtime")
            for row in products[module + "_native_binding_initializers.manifest"].decode().splitlines()[1:]:
                namespace, source, digest, filename, product_hash = shlex.split(row)
                if namespace != "sed_publication" or products[filename] not in assembly:
                    raise RuntimeError("Checked Sed prefix capture differs: " + filename)
                products.pop(filename)
            products["sed.ml"] = compose("ml", {"body": assembly,
                "case": checked_namespace_artifact_from_receipt(destination, "sed_public_types", "value_reexports", "sed_case_publication", ["apply_case"]),
                "result": checked_public_type_artifact(destination, "sed_public_types", "sed_public_result_types.rendered")})
        if module == "cmd_public_facade":
            type_rows = [shlex.split(row) for row in products[module + "_native_source_type_reexports.manifest"].decode().splitlines()[1:]]
            if ([row[0] for row in type_rows] != ["cmd_publication.public_ctx", "cmd_publication.public_arg"]
                    or [row[1] for row in type_rows] != ["cmd_publication", "cmd_publication"]
                    or [row[6] for row in type_rows] != ["ctx", "arg"]
                    or [row[8] for row in type_rows] != ["0", "1"]
                    or len({row[4] for row in type_rows}) != 1):
                raise RuntimeError("Unexpected checked Cmd public type declarations")
            types = products[type_rows[0][4]]
            # Validate the public scope; inline its entire canonical body below.
            checked_namespace_artifact(products, module, "value_reexports", "cmd_publication",
                ["lines", "unlines", "starts_with", "ends_with", "drop", "join", "no_input", "has", "value", "values", "getenv", "abs", "read_path", "write_path", "int_value", "usage", "strerror", "builtin_image", "sorted_entries", "is_binary"])
            initializers = [shlex.split(row) for row in products[module + "_native_binding_initializers.manifest"].decode().splitlines()[1:]]
            projections = [shlex.split(row) for row in products[module + "_native_binding_projections.manifest"].decode().splitlines()[1:]]
            if (len(initializers) != 1 or initializers[0][0] != "cmd_publication"
                    or len(projections) != 1 or projections[0][0] != "cmd_publication.public_getopt"
                    or projections[0][6] != "getopt" or projections[0][8] != "20"):
                raise RuntimeError("Unexpected checked Cmd publication inventory")
            filename = initializers[0][3]
            products["cmd.ml"] = compiler_products.read(native / "cmd.ml")
            products.pop(filename)
            for suffix in (".ml", ".mli", "_bindings.ml", "_bindings.mli"):
                products.pop(module + suffix, None)
        if module == "tty_public_facade":
            types=[shlex.split(row)for row in products[module+"_native_source_type_reexports.manifest"].decode().splitlines()[1:]]
            aliases=[shlex.split(row)for row in products[module+"_native_module_aliases.manifest"].decode().splitlines()[1:]]
            values=[shlex.split(row)for row in products[module+"_native_value_reexports.manifest"].decode().splitlines()[1:]]
            projections=[shlex.split(row)for row in products[module+"_native_binding_projections.manifest"].decode().splitlines()[1:]]
            if ([row[6]for row in types]!=["screen","parser_state","pstate","t"] or len({row[4]for row in types})!=1
                    or [row[6]for row in aliases]!=["Screen","Stream","Policy"] or len({row[4]for row in aliases})!=1):
                raise RuntimeError("Unexpected terminal type/module publications")
            ordered=sorted(values+projections,key=lambda row:int(row[8]))
            labels=[label for row in ordered for label in row[6].split(",")]
            if (any(row[1]!="tty_publication"for row in ordered) or len({row[4]for row in ordered})!=1
                    or [row[8]for row in ordered]!=list(map(str,range(len(ordered))))
                    or labels!=["blank","create","default_termios","flag","icanon","echo","icrnl","onlcr","screen_text","screen_contains","readable","scroll_up","scroll_down","clamp","linefeed","put_glyph","erase_line","resize","feed_byte","write","type_","read","reply","params","csi","osc"]):
                raise RuntimeError("Unexpected terminal value/projection publications")
            products["tty.ml"] = compiler_products.read(native / "tty.ml")
        if module == "net_state":
            path = native / "native_canonical_includes.manifest"
            if not path.is_file():
                raise RuntimeError("Missing checked Net canonical include")
            data = compiler_products.read(path)
            lines = data.decode().splitlines()
            if len(lines) != 2 or lines[0] != "soma-native-canonical-includes-v1":
                raise RuntimeError("Unexpected checked Net canonical include inventory")
            owner, source, source_hash, symbol, member, target, schema_hash, ml, mli, identity_hash = shlex.split(lines[1])
            if (owner, source, symbol, member) != ("net_state.main", "net_state.soma", "net_state_native.t", "t"):
                raise RuntimeError("Unexpected checked Net canonical include owner")
            if hashlib.sha256(compiler_products.read(work / source)).hexdigest() != source_hash:
                raise RuntimeError("Net canonical include Source differs")
            schemas = products[product + "_native_algebraic.manifest"].decode().splitlines()
            if len(schemas) != 2:
                raise RuntimeError("Missing checked Net storage group")
            schema_symbol, _, _, filename, digest = shlex.split(schemas[1])
            if schema_symbol != "net_state_native.flow" or target != Path(filename).stem.capitalize() or schema_hash != digest:
                raise RuntimeError("Net canonical include schema differs")
            if hashlib.sha256(compiler_products.read(native / "prog.ml")).hexdigest() != ml or hashlib.sha256(compiler_products.read(native / "prog.mli")).hexdigest() != mli:
                raise RuntimeError("Net canonical include complete products differ")
            abi = compiler_products.read(native / "native_abi.manifest")
            identities = [row[3].replace("\\n", "\n") for line in abi.decode().splitlines()[1:]
                          if (row := shlex.split(line))[:3] == [owner, module, source_hash]
                          and row[3].startswith("native-canonical-include-v1\\n")]
            if len(identities) != 1 or hashlib.sha256(identities[0].encode()).hexdigest() != identity_hash:
                raise RuntimeError("Net canonical include ABI identity differs")
            products[product + "_native_canonical_includes.manifest"] = data
        if module == "glob_public":
            producer = "glob_public_types"
            receipt = json.loads((ROOT / ("build/soma-" + producer + ".json")).read_text())
            if (set(receipt["properties"]) != {p["name"] for p in receipt["verification"].get("properties", [])} or receipt["assumptions"]
                    or set(receipt["source"]) != {producer + ".soma", producer + ".exp", "glob_public_aliases.definition"}):
                raise RuntimeError("Unexpected checked Glob alias proof inventory")
            alias = checked_namespace_artifact_from_receipt(destination, producer, "module_aliases", "glob_public_aliases", ["Policy"])
            rows = [shlex.split(row) for row in (destination / (producer + "_native_module_aliases.manifest")).read_text().splitlines()[1:]]
            if len(rows) != 1 or rows[0][7] != "Shell_glob":
                raise RuntimeError("Unexpected checked Glob policy alias target")
            for suffix in (".ml", ".mli"):
                output = product + suffix
                products[output] = compose(suffix[1:], {"body": products[output], "alias": alias})
        if module == "tar_public":
            if module + ".assembly-interface" not in products:
                raise RuntimeError("Missing checked Tar public assembly")
            exports = re.findall(rb"^val (\w+) :", products[product + ".mli"], re.MULTILINE)
            if any(exports.count(name) != 1 for name in (b"octal", b"cstr", b"pax")):
                raise RuntimeError("Checked Tar public exports differ")
        if module in PUBLIC_RECORD_VIEWS:
            schema, owner, declaration, record, exports, aliases = PUBLIC_RECORD_VIEWS[module]
            checked_public_type_artifact(destination, schema, owner.lower() + ".mli")
            if module + ".assembly-interface" not in products:
                raise RuntimeError("Missing checked public record assembly: " + module)
            fields = re.findall(rb"\bapi_(\w+)\s*:", products[product + ".mli"])
            interface_exports = re.findall(rb"^val (\w+) :", products[product + ".mli"], re.MULTILINE)
            if set(fields) != set(exports.split()) or any(interface_exports.count(name) != 1 for name in exports.split()):
                raise RuntimeError("Checked public record exports differ: " + module)
            prefix = checked_namespace_artifact_from_receipt(destination, module + "_types", "module_aliases", module + "_aliases", aliases)
            for suffix in (".ml", ".mli"):
                products[product + suffix] = compose(suffix[1:], {"prefix": prefix, "body": products[product + suffix]})
        if module == 'shell_entry_body_root':
            products['shell_entry_body_root.rendered'] = compiler_assembly(products, 'shell_entry_body_root')
        if module == 'shell_entry_binding_root':
            products['shell_entry_binding_root.rendered'] = compiler_assembly(products, 'shell_entry_binding_root')
        if module == 'shell_storage_types_root':
            manifest = products[product + '_native_algebraic_reexports.manifest'].decode().splitlines()
            if len(manifest) != 2:
                raise RuntimeError('Expected one complete storage type reexport')
            symbol, namespace, source, source_hash, filename, digest, owner, target, order = shlex.split(manifest[1])
            if namespace != module + '_primitives' or order != '0':
                raise RuntimeError('Unexpected storage type export namespace')
            products[product + '.rendered'] = products[filename]
            for suffix in ('.ml', '.mli', '_bindings.ml', '_bindings.mli'):
                products.pop(product + suffix, None)
        if module == 'kernel_image_type_root':
            manifest = products[product + '_native_algebraic_reexports.manifest'].decode().splitlines()
            if len(manifest) != 2:
                raise RuntimeError('Expected one complete storage type reexport')
            symbol, namespace, source, source_hash, filename, digest, owner, target, order = shlex.split(manifest[1])
            if namespace != module + '_primitives' or order != '0':
                raise RuntimeError('Unexpected storage type export namespace')
            products[product + '.rendered'] = products[filename]
            for suffix in ('.ml', '.mli', '_bindings.ml', '_bindings.mli'):
                products.pop(product + suffix, None)
        if module == 'kernel_module_aliases_root':
            manifest = products['kernel_module_aliases_root_native_module_aliases.manifest'].decode().splitlines()
            scopes = {}
            for row in manifest[1:]:
                symbol, namespace, source, source_hash, filename, digest, alias, target, order = shlex.split(row)
                if not namespace.startswith('kernel_module_aliases_root_primitives.'):
                    raise RuntimeError('Unexpected Kernel module export namespace')
                phase = namespace.rsplit('.', 1)[1].lower()
                if phase in scopes and scopes[phase] != filename:
                    raise RuntimeError('Kernel namespace has multiple export artifacts')
                scopes[phase] = filename
            if set(scopes) != {'header', 'sysio', 'objectio', 'filesystem', 'creation', 'exec', 'program', 'events', 'runtime'}:
                raise RuntimeError('Incomplete Kernel provider namespace phases')
            for phase, filename in scopes.items():
                products['kernel_module_aliases_root_' + phase + '.rendered'] = products[filename]
            # The compiler's exact alias exports are embedded in Kernel's
            # lexical scopes. The unused logical unit-marker program and its
            # standalone binding namespace are not runtime adapters.
            for suffix in ('.ml', '.mli', '_bindings.ml', '_bindings.mli'):
                products.pop('kernel_module_aliases_root' + suffix, None)
        if module == 'kernel_log_source_root':
            products[module+'.rendered']=compiler_assembly(products, module)
        if module == 'kernel_logger_root':
            products[module+'.rendered']=compiler_assembly(products,module)
        if module == 'kernel_public_includes_root':
            rows = [shlex.split(row) for row in products[module + '_native_module_declarations.manifest'].decode().splitlines()[1:]]
            scopes = {}
            for kind,symbol,namespace,source,source_hash,filename,digest,label,target,order in rows:
                if kind != 'include' or not namespace.startswith(module + '_primitives.') or order != '0':
                    raise RuntimeError('Unexpected Kernel include ownership')
                phase = namespace.rsplit('.',1)[1].lower()
                if phase in scopes: raise RuntimeError('Duplicate Kernel include phase')
                scopes[phase] = filename
            if set(scopes) != {'public','objects','processes'}:
                raise RuntimeError('Incomplete Kernel layout includes')
            for phase,filename in scopes.items(): products[module+'_'+phase+'.rendered'] = products[filename]
            for suffix in ('.ml','.mli','_bindings.ml','_bindings.mli'): products.pop(module+suffix,None)
        if module == 'kernel_public_wait_root':
            products[module+'.rendered'] = compiler_assembly(products, module)
        if module == 'kernel_public_filesystem_root':
            products[module+'.rendered'] = compiler_assembly(products, module)
        if module in {'kernel_public_ret_root','kernel_public_bind_root'}:
            rows=[shlex.split(row)for row in products[module+'_native_value_reexports.manifest'].decode().splitlines()[1:]]
            if len(rows)!=1: raise RuntimeError('Expected one public Kernel return export')
            symbol,namespace,source,source_hash,filename,digest,label,owner,order=rows[0]
            if namespace!=module+'_primitives' or label!=('ret'if module=='kernel_public_ret_root'else'bind') or order!='0': raise RuntimeError('Unexpected Kernel return export ownership')
            fragment=products[filename]
            if module=='kernel_public_bind_root':
                if module + '.assembly-interface' not in products:
                    raise RuntimeError('Missing checked Kernel bind publication frame')
                interface = products[module + '.assembly-interface']
                modules = re.findall(rb"^module ([A-Z][A-Za-z0-9_']*) : sig$", interface, re.MULTILINE)
                operators = re.findall(rb'^val \( ([^)]*) \) :', interface, re.MULTILINE)
                if modules != [('Checked_' + module).encode()] or operators != [b'let*']:
                    raise RuntimeError('Unexpected checked Kernel bind frame exports')
                fragment=compiler_assembly(products,module)
            products[module+'.rendered']=fragment
            for suffix in ('.ml','.mli','_bindings.ml','_bindings.mli'): products.pop(module+suffix,None)
        if module in {'shell_header_namespace_root','shell_header_layout_root'}:
            manifest_name = module + ('_native_module_aliases.manifest' if module == 'shell_header_namespace_root' else '_native_module_declarations.manifest')
            rows = [shlex.split(row) for row in products[manifest_name].decode().splitlines()[1:]]
            expected = 5 if module == 'shell_header_namespace_root' else 1
            if len(rows) != expected:
                raise RuntimeError('Incomplete public Shell header declarations')
            filenames = set()
            for row in rows:
                if module == 'shell_header_layout_root':
                    kind, *row = row
                    if kind != 'include': raise RuntimeError('Expected native layout include')
                symbol, namespace, source, source_hash, filename, digest, label, target, order = row
                if namespace != module + '_primitives': raise RuntimeError('Unexpected header declaration namespace')
                filenames.add(filename)
            if len(filenames) != 1: raise RuntimeError('Header phase split across artifacts')
            products[module + '.rendered'] = products[filenames.pop()]
            for suffix in ('.ml','.mli','_bindings.ml','_bindings.mli'):
                products.pop(module + suffix,None)
        if module == 'shell_header_types_root':
            products[module + '.rendered'] = compiler_assembly(products, module)
        if module == 'shell_header_factory_root':
            products[module + '.rendered'] = compiler_assembly(products, module)
        if module == 'shell_output_lines_root':
            products['shell_output_lines_root.rendered'] = compiler_assembly(products, 'shell_output_lines_root')
        if module == 'shell_output_words_root':
            products['shell_output_words_root.rendered'] = compiler_assembly(products, 'shell_output_words_root')
        if module == 'shell_output_format_root':
            products['shell_output_format_root.rendered'] = compiler_assembly(products, 'shell_output_format_root')
        if module == 'shell_dispatch_parse_root':
            products['shell_dispatch_parse_root.rendered'] = compiler_assembly(products, 'shell_dispatch_parse_root')
        if module == 'shell_dispatch_lookup_root':
            products['shell_dispatch_lookup_root.rendered'] = compiler_assembly(products, 'shell_dispatch_lookup_root')
        if module == 'shell_dispatch_external_root':
            products['shell_dispatch_external_root.rendered'] = compiler_assembly(products, 'shell_dispatch_external_root')
        if module == 'shell_entry_public_root':
            products['shell_entry_public_root.rendered'] = compiler_assembly(products, 'shell_entry_public_root')
        if module == 'shell_predicate_public_root':
            products['shell_predicate_public_root.rendered'] = compiler_assembly(products, 'shell_predicate_public_root')
        if module == 'shell_predicate_expr_root':
            products['shell_predicate_expr_root.rendered'] = compiler_assembly(products, 'shell_predicate_expr_root')
        if module == 'shell_predicate_with_root':
            products['shell_predicate_with_root.rendered'] = compiler_assembly(products, 'shell_predicate_with_root')
        if module == 'kernel_execution_bootstrap_root':
            products['kernel_execution_bootstrap_root.rendered'] = compiler_assembly(products, 'kernel_execution_bootstrap_root')
        if module == 'kernel_dump_bootstrap_root':
            products['kernel_dump_bootstrap_root.rendered'] = compiler_assembly(products, 'kernel_dump_bootstrap_root')
        if module == 'kernel_startup_bootstrap_root':
            products['kernel_startup_bootstrap_root.rendered'] = compiler_assembly(products, 'kernel_startup_bootstrap_root')
        if module == 'shell_arithmetic_tokens_root':
            products['shell_arithmetic_tokens_root.rendered'] = compiler_assembly(products, 'shell_arithmetic_tokens_root')
        if module == 'shell_arithmetic_evaluator_root':
            products['shell_arithmetic_evaluator_root.rendered'] = compiler_assembly(products, 'shell_arithmetic_evaluator_root')
        if module == 'shell_arithmetic_public_root':
            products['shell_arithmetic_public_root.rendered'] = compiler_assembly(products, 'shell_arithmetic_public_root')
        if module == 'shell_arithmetic_io_root':
            products['shell_arithmetic_io_root.rendered'] = compiler_assembly(products, 'shell_arithmetic_io_root')
        if module == 'shell_arithmetic_parameter_root':
            products['shell_arithmetic_parameter_root.rendered'] = compiler_assembly(products, 'shell_arithmetic_parameter_root')
        if module == "kernel_early_root":
            products["kernel_early_root.rendered"] = compiler_assembly(products, 'kernel_early_root')
        if module == "kernel_filesystem_root":
            products["kernel_filesystem_root.rendered"] = compiler_assembly(products, 'kernel_filesystem_root')
        if module == "shell_path_root":
            products["shell_path_root.rendered"] = compiler_assembly(products, 'shell_path_root')
        if module == "shell_filesystem_root":
            products["shell_filesystem_root.rendered"] = compiler_assembly(products, 'shell_filesystem_root')
        if module == "kernel_descriptor_readiness_root":
            products["kernel_descriptor_readiness_root.rendered"] = compiler_assembly(products, 'kernel_descriptor_readiness_root')
        if module == "kernel_syscall_effects_root":
            products["kernel_syscall_effects_root.rendered"] = compiler_assembly(products, 'kernel_syscall_effects_root')
        if module == "shell_command_runtime_root":
            products["shell_command_runtime_root.rendered"] = compiler_assembly(products, 'shell_command_runtime_root')
        if module == "shell_scanner_root":
            products["shell_scanner_root.rendered"] = compiler_assembly(products, 'shell_scanner_root')
        if module == "kernel_lifecycle_root":
            products["kernel_lifecycle_root.rendered"] = compiler_assembly(products, 'kernel_lifecycle_root')
        if module == "shell_scope_root":
            products["shell_scope_root.rendered"] = compiler_assembly(products, 'shell_scope_root')
        if module == "kernel_image_mapping_root":
            products["kernel_image_mapping_root.rendered"] = compiler_assembly(products, 'kernel_image_mapping_root')
        if module == "shell_state_root":
            products["shell_state_root.rendered"] = compiler_assembly(products, 'shell_state_root')
        if module == "kernel_io_root":
            products["kernel_io_root.rendered"] = compiler_assembly(products, 'kernel_io_root')
        if module == "kernel_exec_clone_root":
            products["kernel_exec_clone_root.rendered"] = compiler_assembly(products, 'kernel_exec_clone_root')
        if module == "kernel_program_root":
            products["kernel_program_root.rendered"] = compiler_assembly(products, 'kernel_program_root')
        if module == "kernel_runtime_root":
            products["kernel_runtime_root.rendered"] = compiler_assembly(products, 'kernel_runtime_root')
        if module == "kernel_routing_root":
            products["kernel_routing_root.rendered"] = compiler_assembly(products, 'kernel_routing_root')
        if module == "shell_parsed":
            products["shell_parsed.rendered"] = compiler_assembly(products, 'shell_parsed')
        if module == "shell_command_dispatch":
            products["shell_command_dispatch.rendered"] = compiler_assembly(products, 'shell_command_dispatch')
        if module == "regex_public_facade":
            types=[shlex.split(row)for row in products[module+"_native_source_type_reexports.manifest"].decode().splitlines()[1:]]
            values=[shlex.split(row)for row in products[module+"_native_value_reexports.manifest"].decode().splitlines()[1:]]
            if ([row[6]for row in types]!=["syntax","t","Bad"] or len({row[4]for row in types})!=1
                    or [row[6]for row in values]!=["word_char","hexval","posix_class","parse_with","parse","api","to_re_with","to_re","compile_with","compile","fixed_with","fixed","exec","matches","all"]
                    or len({row[4]for row in values})!=1
                    or any(row[1]!="regex_publication"for row in types+values)
                    or [row[8]for row in types]!=list(map(str,range(len(types))))
                    or [row[8]for row in values]!=list(map(str,range(len(values))))):
                raise RuntimeError("Unexpected Regex type/exception/value publications")
            products["regex.ml"] = compiler_products.read(native / "regex.ml")
        if module == "textutil_root_runtime":
            public_modules = checked_namespace_artifact_from_receipt(destination, "textutil_public_types", "module_aliases", "textutil_publication",
                ["P", "A", "S", "SA", "D", "SQ", "MT", "CS", "DC", "SC", "ST", "TC", "O"])
            public_values = checked_namespace_artifact_from_receipt(destination, "textutil_public_types", "value_reexports", "textutil_publication",
                ["split_keep_last", "parse_key", "is_blank", "fields", "key_text", "leading_number", "human", "version_compare", "compare_by", "tr_set", "myers", "blocks", "iso_time", "range_u", "range_n", "format_normal", "digest"])
            products["textutil.ml"] = compose("ml", {"modules": public_modules, "types": checked_public_type_artifact(destination, "textutil_public_types"), "values": public_values, "body": compiler_assembly(products, "textutil_root_runtime")})
        if module == "vfs_public_facade":
            storage = checked_public_type_artifact(destination, "vfs_storage", "vfs_storage.mli")
            storage_receipt = json.loads((ROOT / "build/soma-vfs_storage.json").read_text())
            storage_rows = [shlex.split(row) for row in products[module + "_native_algebraic.manifest"].decode().splitlines()[1:]]
            storage_rows = [row for row in storage_rows if row[0] == "vfs_storage_native.data"]
            if len(storage_rows) != 1:
                raise RuntimeError("Missing checked VFS storage owner")
            storage_name, storage_hash = storage_rows[0][-2:]
            storage_module = Path(storage_name).stem.capitalize()
            if (storage_hash != storage_receipt["products"][storage_name]
                    or ("module Storage = " + storage_module + "\n").encode() not in storage):
                raise RuntimeError("VFS storage ownership provenance differs")
            declarations = [shlex.split(row) for row in products[module + "_native_module_declarations.manifest"].decode().splitlines()[1:]]
            values = [shlex.split(row) for row in products[module + "_native_value_reexports.manifest"].decode().splitlines()[1:]]
            projections = [shlex.split(row) for row in products[module + "_native_binding_projections.manifest"].decode().splitlines()[1:]]
            initializers = [shlex.split(row) for row in products[module + "_native_binding_initializers.manifest"].decode().splitlines()[1:]]
            ordered = sorted(values + projections, key=lambda row: int(row[8]))
            if (len(declarations) != 1 or declarations[0][0] != "include"
                    or declarations[0][1] != "vfs_publication.storage_members" or declarations[0][8:] != ["Vfs_storage.Storage", "0"]
                    or any(row[1] != "vfs_publication" for row in ordered)
                    or [row[8] for row in ordered] != list(map(str, range(7)))
                    or [row[6] for row in values] != ["content_operations", "path_operations", "split", "entries"]
                    or [row[6] for row in projections] != [
                        "next_ino,creation_native,mk,root,disk,now",
                        "enoent,enotdir,eexist,eloop,eisdir,enotempty,einval",
                        "size,s_ifmt,dtype,normalize,resolve,lookup,parent,list_entries,add,mkdir_p,install,to_mem,read_string,pread_guest,ensure_cap,write_bytes,truncate,new_file,write_file"]
                    or len(initializers) != 1 or initializers[0][0] != "vfs_publication"):
                raise RuntimeError("Unexpected checked VFS public declaration inventory")
            products["vfs.ml"] = compiler_products.read(native / "vfs.ml")
            products.pop(initializers[0][3])
            for suffix in (".ml", ".mli", "_bindings.ml", "_bindings.mli"):
                products.pop(module + suffix, None)
        if module in {"boot_outer_execution", "boot_outer_logging", "boot_outer_net", "boot_outer_setup", "boot_outer_services", "boot_outer_arguments", "boot_outer_coordinator"}:
            assembly = compiler_assembly(products, module)
            # The checked lexical scope embeds every declared callable artifact.
            # Authenticate those complete bytes before omitting standalone copies
            # whose types may refer to the containing functor's abstract modules.
            for line in products[module + "_native_callables.manifest"].decode().splitlines()[1:]:
                filename = shlex.split(line)[3]
                contents = products.get(filename)
                if contents is not None:
                    if contents not in assembly:
                        raise RuntimeError("Checked lexical callable capture is missing: " + filename)
                    products.pop(filename)
            if module == "boot_outer_coordinator":
                rows=[shlex.split(row)for row in products[module+"_native_binding_initializers.manifest"].decode().splitlines()[1:]]
                for namespace,source,digest,filename,product_hash in rows:
                    contents=products[filename]
                    if contents not in assembly:
                        raise RuntimeError("Checked lexical publication capture is missing: "+filename)
                    products.pop(filename)
            products[module + ".rendered"] = assembly
        if module == "glob_public_types":
            if module + "_native_module_aliases.manifest" not in products:
                raise RuntimeError("Missing checked Glob alias publication")
            alias = checked_namespace_artifact(products, module, "module_aliases", "glob_public_aliases", ["Policy"])
            rows = [shlex.split(row) for row in products[module + "_native_module_aliases.manifest"].decode().splitlines()[1:]]
            if len(rows) != 1 or rows[0][7] != "Shell_glob":
                raise RuntimeError("Unexpected checked Glob policy alias target")
            products[module + ".rendered"] = alias
            for suffix in (".ml", ".mli", "_bindings.ml", "_bindings.mli"):
                products.pop(module + suffix, None)
        if module in {"mem_public_types", "stubs_public_types"}:
            stem = module.removesuffix("_types")
            labels = PUBLIC_RECORD_VIEWS[stem][5]
            products[module + ".rendered"] = checked_namespace_artifact(products, module, "module_aliases", stem + "_aliases", labels)
            for suffix in (".ml", ".mli", "_bindings.ml", "_bindings.mli"):
                products.pop(module + suffix, None)
        type_publishers = {
            "blk_public_types": [("blk_public_types_primitives", ["t"], "blk_public_types.rendered")],
            "pinbox_public_types": [("pinbox_public_types_primitives", ["json_value", "json", "inbox", "entry"], "pinbox_public_types.rendered")],
            "findx_public_types": [("findx_public_types_primitives", ["entry", "expression", "expr"], "findx_public_types.rendered")],
            "textutil_public_types": [("textutil_public_types_primitives", ["key", "dfile", "edit"], "textutil_public_types.rendered")],
            "sed_public_types": [
                ("sed_public_types_primitives", ["address", "second_address", "piece", "addr", "addr2", "cmd"], "sed_public_types.rendered"),
                ("sed_public_result_primitives", ["result"], "sed_public_result_types.rendered"),
            ],
        }
        if module in type_publishers:
            if module + "_native_source_type_reexports.manifest" not in products:
                raise RuntimeError("Missing checked public type declarations: " + module)
            rows = [shlex.split(line) for line in products[module + "_native_source_type_reexports.manifest"].decode().splitlines()[1:]]
            selected = 0
            for namespace, public_names, output in type_publishers[module]:
                entries = [row for row in rows if row[1] == namespace]
                files = {row[4] for row in entries}
                if len(files) != 1 or [row[6] for row in entries] != public_names:
                    raise RuntimeError("Missing checked public type declarations: " + namespace)
                products[output] = products[files.pop()]
                selected += len(entries)
            if selected != len(rows):
                raise RuntimeError("Unexpected checked public type declarations: " + module)
            for suffix in (".ml", ".mli", "_bindings.ml", "_bindings.mli"):
                products.pop(module + suffix, None)
        if module == "findx_public_types":
            checked_namespace_artifact(products, module, "value_reexports", "findx_tail_publication",
                ["cmp_ok", "xargs_spec", "split_quoted", "delim_of", "xargs"])
            rows = [shlex.split(row) for row in products[module + "_native_binding_initializers.manifest"].decode().splitlines()[1:]]
            if len(rows) != 1 or rows[0][0] != "findx_tail_publication":
                raise RuntimeError("Unexpected checked Findx tail initialization")
            products["findx_public_tail.rendered"] = products.pop(rows[0][3])
        if module == "pinbox_root_runtime":
            assembly=compiler_assembly(products,"pinbox_root_runtime")
            for row in products[module+"_native_binding_initializers.manifest"].decode().splitlines()[1:]:
                namespace,source,digest,filename,product_hash=shlex.split(row)
                contents=products[filename]
                if contents not in assembly:raise RuntimeError("Checked Pinbox publication capture missing: "+filename)
                products.pop(filename)
            products["pinbox.ml"] = assembly
        product_origins = artifact_origin.publication_origins(products)
        for name, data in products.items():
            replace_if_changed(destination / name, data)
        native_modules = sorted({path.stem[:1].upper() + path.stem[1:]
                                 for pattern in ("soma_published_*.ml", "soma_data_*.ml", "soma_variant_*.ml", "soma_owned_*.ml", "soma_callable_*.ml", "soma_algebraic_*.ml", "soma_enum_*.ml", "soma_record_*.ml", "*_bindings.ml")
                                 for path in destination.glob(pattern)})
        if native_modules:
            prepare_dune_project(destination.parent / "dune-project")
        replace_if_changed(destination / "native_schema_modules.sexp",
                           ("(" + " ".join(json.dumps(name) for name in native_modules) + ")\n").encode())
        manifest = {
            "verification": verification,
            "source": {name: hashlib.sha256(compiler_products.read(work / name)).hexdigest()
                       for name in names},
            "products": {name: hashlib.sha256(data).hexdigest() for name, data in products.items()},
            "properties": {name: definitions[module + "." + name] for name in sorted(required)},
            "assumptions": sorted(assumptions),
            "compiler_artifacts": compiler_products.artifacts,
            "product_origins": product_origins,
        }
        if verified_policy_dependencies:
            manifest["verified_policy_dependencies"] = verified_policy_dependencies
        if literal_contracts:
            manifest["literal_declarations"] = literal_contracts
        if invariants:
            manifest["invariants"] = {name: definitions[module + "." + name] for name in sorted(invariants)}
            manifest["invariant_count"] = len(invariants)
        replace_if_changed(ROOT / f"build/soma-{module}.json", (json.dumps(manifest, indent=2) + "\n").encode())
    print(f"Soma {module}: proofs checked, assumptions audited and native policy extracted.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "unikernel/lx")
    parser.add_argument("--module", choices=MODULES, default="allocator")
    parser.add_argument("--prepare-build", action="store_true", help="prepare Mirage-generated Dune configuration without extraction")
    args = parser.parse_args()
    if args.prepare_build:
        prepare_dune_project(args.output.resolve().parent / "dune-project")
        raise SystemExit(0)
    (ROOT / "build").mkdir(exist_ok=True)
    with (ROOT / "build/soma-allocator.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        generate(args.output.resolve(), args.module)
