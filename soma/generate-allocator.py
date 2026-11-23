#!/usr/bin/env python3
"""Check a Soma policy/.exp, audit assumptions and extract native code.

Generated OCaml is a compiler product. No native C files or libraries change.
Only replace products after checking the complete source and its proofs.
"""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TRUSTED_ASSUMPTIONS = {
    "Corelib.Numbers.Cyclic.Int63.PrimInt63.int",
    "Corelib.Numbers.Cyclic.Int63.Sint63Axioms.leb_spec",
}
REQUIRED_PROPERTIES = {
    "zero_plan_only_dirty", "reserve_only_zeroes_dirty", "outside_reservation_rejected",
    "coalescing_preserves_memory_class", "cut_keeps_ranges_sorted", "nonpositive_release_unchanged",
    "native_zero_has_dirty_source",
}
MODULES = {
    'kernel_program': ('kernel_program', {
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
    }, set()),
    'boot_network': ('boot_network', {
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
    'textutil_stream_command': ('textutil_stream_command', {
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
    'find_action': ('find_action', {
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
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_sort_command": ("textutil_sort_command", {
        "default_input_is_stdin", "input_errors_reset_status", "successful_input_uses_max",
        "input_iteration_is_protected", "completed_inputs_stable", "last_option_value_wins",
        "collect_empty_input_unchanged", "finished_sort_stable", "check_ignores_input_status_when_ordered",
        "successful_output_file_retains_input_status", "stdout_translates_input_error_to_two", "global_key_collection_preserves_order",
        "tail_list_count_exact",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_command": ("pinbox_command", {
        "known_identifier_error_keeps_id", "empty_seen_list_remembers", "missing_checkout_is_rejected",
        "completed_command_stable", "empty_install_has_no_vfs_effect", "invalid_identifier_skips_actions",
        "remembered_identifier_does_not_write", "empty_reply_skips_json_parse", "empty_arguments_show_help_with_failure",
        "explicit_help_has_success", "command_arguments_require_configuration", "read_file_looks_up_from_root",
        "caught_failure_keeps_prefix_and_status",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "boot_policy": ("boot_policy", {
        "completed_words_do_not_read_buffer", "words_more_advances", "escape_more_advances",
        "completed_escape_reads_contents", "empty_base_preserves_extra", "enter_key_is_carriage_return",
        "default_environment_has_ten_bindings", "unrestricted_egress_skips_address", "empty_rules_have_no_conversions",
        "split_more_advances", "empty_step_list_stays_empty", "wait_at_zero_still_reads_screen",
        "successful_wait_needs_no_sleep", "original_wait_guard_retained",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_traversal": ("find_traversal", {
        "roots_use_ordered_iteration", "traversal_establishes_catch_first", "missing_path_sets_status_before_flush",
        "failed_check_skips_evaluation", "depth_first_skips_before_check", "depth_first_checks_after_children",
        "successful_check_maps_evaluation", "missing_starting_path_has_no_lookup_after_failure", "completed_work_returns",
        "unhandled_error_stays_a_failure",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_policy": ("tty_policy", {
        "zero_not_readable", "negative_not_readable", "one_readable",
        "zero_flags_disabled", "creation_allocates_utf8_first", "termios_allocates_36_bytes",
        "empty_controls_complete", "finished_policy_stable", "empty_grid_finishes_buffer",
        "control_offsets_advance", "default_dimensions_retained",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_redirection": ("shell_redirection", {
        "empty_scan_keeps_state", "initial_stdout_is_outer", "initial_stderr_is_outer",
        "initial_input_is_outer", "null_sink_needs_no_buffer", "stdout_sink_uses_current_value",
        "stderr_sink_uses_current_value", "closed_source_is_null", "zero_descriptor_does_not_change_outputs",
        "new_file_keeps_buffer_handle", "word_scan_consumes_one", "stderr_duplicate_reads_current_stdout",
        "malformed_input_descriptor_keeps_previous", "new_file_keeps_inputs", "expanded_heredoc_keeps_slot_handle",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_diff_command": ("textutil_diff_command", {
        "finished_command_stable", "empty_work_finishes", "iteration_uses_resolved_barrier",
        "missing_left_precedes_missing_right", "missing_right_precedes_directory", "obsolete_unified_rewritten",
        "empty_line_is_blank", "vertical_tab_is_not_blank", "file_comparison_loads_both",
        "directory_iteration_is_protected", "last_missing_newline_marked", "nonlast_line_unmarked",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_bid": ("pinbox_bid", {
        "empty_path_lookup", "first_duplicate_path_selected", "empty_path_list",
        "completed_bid_stable", "failed_bid_stable", "finished_files_keep_order",
        "rejected_path_skips_contents",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_stream": ("tty_stream", {
        "write_reads_output_flags_first", "read_measures_input_first", "empty_feed_has_no_effect",
        "empty_type_finishes", "feed_reads_current_parser", "finished_stream_stable",
        "carriage_return_checks_input_flag", "echo_reads_live_local_flags", "finished_read_preserves_value",
        "reply_appends_before_notification",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_predicate": ("find_predicate", {
        "unknown_predicate_is_unhandled", "true_predicate", "false_predicate",
        "follow_mutation_is_explicit", "depth_mutation_is_explicit", "any_zero_permission_matches",
        "missing_reference_has_original_error", "inode_is_observed_at_evaluation", "age_conversion_is_one_native_expression",
        "directory_executable_skips_mode", "user_argument_consumption_is_explicit", "group_argument_consumption_is_explicit",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "pinbox_archive": ("pinbox_archive", {
        "empty_archive_starts_at_zero", "selected_archive_filters_after_parsing", "empty_selection_preserves_order",
        "zero_size_advances_one_block", "finished_archive_stable", "failed_archive_stable",
        "unsafe_path_keeps_original_name", "parent_path_part_rejected",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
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
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_network": ("kernel_network", {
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
    "pinbox_protocol": ("pinbox_protocol", {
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
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "tty_screen": ("tty_screen", {
        "clamp_reads_current_state", "zero_scroll_has_no_effect", "negative_scroll_has_no_effect",
        "empty_modes_finish", "finished_screen_stable", "empty_params",
        "empty_osc_unanswered", "erase_last_cell_finishes", "glyph_reads_wrap_before_storage",
        "resize_allocates_before_state", "copy_reads_source_before_target", "private_keyboard_query_unanswered",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_expression": ("find_expression", {
        "empty_selection_uses_current_directory", "no_follow_overrides_follow", "debug_option_consumes_operand",
        "bare_dash_is_path", "missing_primary_is_requested", "missing_close_reports_original_error",
        "wrong_close_is_consumed", "explicit_action_suppresses_default", "absent_action_appends_print",
        "primitive_evaluation_is_direct", "not_uses_map", "comma_sequences_with_bind",
        "negation_consumes_token", "explicit_and_consumes_token",
    }, set()),
    "search_walk": ("search_walk", {
        "quiet_selected_skips_file", "list_files_precedes_quiet", "regular_file_requests_read",
        "unfollowed_symlink_skipped", "resolved_directory_skips_name_filters", "other_rg_nodes_skipped",
        "quiet_selected_skips_operand", "nonrecursive_directory_rejected", "found_git_stops",
        "root_git_stops", "directory_limit_skips_filters", "file_limit_skips_filters",
        "no_required_git_skips_lookup",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "find_format": ("find_format", {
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
        "finished_sequence_stable", "failed_sequence_stable", "empty_sequence_has_no_output",
        "first_dot_controls_decimals", "missing_sequence_argument_message", "original_sequence_limit_retained",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_select": ("search_select", {
        "empty_ignore_text", "comment_rule_ignored", "bare_directory_marker_ignored",
        "empty_ignore_verdict", "directory_rule_skips_file", "missing_base_keeps_verdict",
        "empty_globs_preserved", "positive_glob_does_not_exclude_directory", "empty_grep_filters_accept",
        "space_strip_progress",
    }, set()),
    "pinbox_config": ("pinbox_config", {
        "configuration_reads_file_first", "literal_quad_skips_hosts", "named_host_reads_hosts",
        "empty_config_has_no_fields", "empty_environment_uses_file", "empty_environment_value_uses_file",
        "first_environment_binding_selected", "empty_identifier_rejected", "hyphen_identifier_accepted",
        "zero_mode_not_executable", "split_empty_has_one_part", "config_key_requires_space",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    'search_output': ('search_output', {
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
    "textutil_date": ("textutil_date", {
        "empty_date_is_now", "now_is_now", "final_date_reads_clock",
        "empty_format_emits_nothing", "unknown_unit_rejected", "plural_day_is_day",
        "successful_seconds_scan_stops_fallback", "invalid_calendar_stops_fallback", "failed_seconds_scan_uses_minutes",
        "universal_flag_preserves_options", "missing_date_operand_rejected", "unknown_directive_preserved",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "search_match": ("search_match", {
        "empty_pattern_split", "empty_patterns_flatten", "explicit_icase_wins",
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
    "pinbox_json": ("pinbox_json", {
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
    "shell_fields": ("shell_fields", {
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
    "kernel_abi": ("kernel_abi", {
        "stat_clears_before_fields", "statx_clears_before_fields",
        "stat_converts_timestamp_once", "statx_converts_timestamp_once",
        "null_timespec_has_no_read", "timespec_nanoseconds_read_first", "uname_clears_before_first_field",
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
        "scan_empty_slot_finishes", "scan_busy_slot_increments", "open_reads_kind_first",
        "close_updates_refs_first", "missing_close_has_no_mutation", "same_descriptor_dup_rejected",
        "missing_dup_has_no_mutation", "missing_control_has_no_mutation", "missing_seek_has_no_mutation",
        "clear_cloexec_keeps_entry", "empty_range_has_no_effect", "close_removes_before_object_release",
        "socket_final_close_clears_flow_before_queueing",
        "missing_ioctl_has_no_mutation", "unknown_terminal_ioctl_rejected", "unknown_other_ioctl_rejected",
        "ioctl_cloexec_precedes_kind_lookup", "terminal_resize_keeps_read_order",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_lifecycle": ("kernel_lifecycle", {
        "missing_handler_disabled", "short_handler_disabled", "default_handler_disabled", "ignored_handler_disabled",
        "negative_handler_disabled", "user_handler_enabled", "zero_mask_unblocked", "futex_translates_before_lookup",
        "futex_empty_removes_entry", "exited_process_has_no_effect", "vfork_clears_before_wakeup",
        "dead_thread_has_no_effect", "empty_thread_list_has_no_effect", "cleanup_scoped_before_status",
        "futex_limit_preserves_remaining", "futex_wakes_before_advancing",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "textutil_diff": ("textutil_diff", {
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
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_predicates": ("shell_predicates", {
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
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_clone": ("kernel_clone", {
        "missing_high_zero_root_allows_cow", "high_without_translation_rejects_cow", "borrowed_pages_reject_cow",
        "zero_flags_inherit_altstack", "shared_vm_without_vfork_keeps_default_altstack", "saved_stack_requires_wait",
        "zero_flags_no_saved_stack_does_not_wait", "empty_maps_have_no_stack", "empty_inheritance_has_no_effect",
        "clone_reads_parent_first", "thread_spawn_precedes_id_result", "waiter_stored_before_spawn",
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
    }, set()),
    "kernel_image": ("kernel_image", {
        "empty_segment_bounds", "empty_writable_segments", "empty_segment_lists_equal",
        "readonly_share_increments_before_recording", "failed_page_table_releases_private_memory",
        "empty_leave_finishes", "empty_space_drop_clears_in_order",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_memory": ("kernel_memory", {
        "missing_high_page_faults", "empty_scan_finishes", "empty_drop_finishes",
        "recycled_frame_removed_before_zero", "failed_map_does_not_record_frame", "drop_unmaps_before_recycling", "released_entries_in_range", "memory_view_preserves_cursor", "memory_view_preserves_reservations",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_mapping": ("kernel_mapping", {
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
        "bound_udp_has_no_binding_effect", "unbound_udp_requests_low_random_first",
        "successful_write_completion_has_no_effect", "failed_write_records_error_before_eof",
        "unavailable_datagram_network_rejected", "missing_datagram_destination_rejected", "pending_stream_error_cleared_first",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_io": ("kernel_io", {
        "directory_read_has_no_effect", "invalid_write_has_no_effect", "event_zero_length_has_no_effect",
        "closed_pipe_read_finishes", "closed_pipe_write_rejects_empty", "empty_nonblocking_pipe_read",
        "timer_requests_clock_first", "failed_wait_is_interrupted", "empty_pipe_wait_not_ready", "closed_pipe_wait_ready",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "kernel_socket": ("kernel_socket", {
        "null_address_has_no_read", "null_address_skips_parsing", "missing_option_has_no_effect",
        "unknown_pair_option_has_no_effect", "known_pair_requires_length", "byte_conversion_roundtrip",
    }, {"Corelib.Numbers.Cyclic.Int63.PrimInt63.int"}),
    "shell_glob": ("shell_glob", {
        "lower_idempotent", "bracket_result_in_bounds", "empty_pattern_characterization",
        "zero_fuel_match_rejected", "zero_fuel_pattern_rejected",
    }, set()),
}
DEPENDENCIES = {'kernel_program': ['kernel_policy'], 'search_command': ['shell_words', 'search_options', 'search_select', 'search_walk', 'search_output'], 'find_command': ['shell_words'], 'textutil_transform_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], 'cmd_getopt': [], 'boot_network': [], 'kernel_events': ['kernel_policy'], 'textutil_stream_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], 'sed_runtime': ['shell_words', 'sed_policy'], 'pinbox_walk': ['shell_words'], 'find_xargs': ['shell_words'], 'find_action': ['shell_words'], 'boot_setup': [], 'boot_run': [], 'pinbox_hunks': ['shell_words'], 'pinbox_wait': ['shell_words'], 'textutil_sort_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core', 'textutil_sort'], 'pinbox_command': ['shell_words', 'pinbox_config'], 'boot_policy': ['shell_words'], 'find_traversal': [], 'tty_policy': ['shell_words'], 'shell_redirection': ['shell_words'], 'textutil_diff_command': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core', 'textutil_diff'], 'pinbox_bid': ['shell_words', 'pinbox_config'], 'tty_stream': ['shell_words'], 'find_predicate': ['shell_words', 'find_format'], 'pinbox_archive': ['shell_words'], 'regex_parser': ['shell_words'], 'kernel_network': ['kernel_policy'], 'pinbox_protocol': ['shell_words'], 'tty_screen': ['shell_words'], 'find_expression': ['shell_words'], 'search_walk': ['shell_words'], 'find_format': ['shell_words'], 'search_options': ['shell_words'], 'textutil_checksum': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], 'textutil_mktemp': ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], "textutil_seq": ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], "search_select": ['shell_words'], "pinbox_config": ['shell_words'], "shell_execution": ["shell_words"], "search_output": ["shell_words"], "textutil_date": ['shell_words', 'shell_scan', 'shell_glob', 'textutil_core'], "search_match": ['shell_words'], "kernel_filesystem": ['kernel_policy'], "pinbox_json": ['shell_words'], "textutil_diff": ["shell_words", "shell_scan", "shell_glob", "textutil_core"], "kernel_exec": ["kernel_policy"], "shell_predicates": ["shell_words", "shell_scan", "shell_glob"], "textutil_core": ["shell_words", "shell_scan", "shell_glob"], "textutil_sort": ["shell_words", "shell_scan", "shell_glob", "textutil_core"], "sed_policy": ["shell_words"], "shell_output": ["shell_words"], "shell_fields": ["shell_words", "shell_scan", "shell_glob"], "shell_state": ["shell_words"], "shell_scan": ["shell_words"], "shell_glob": ["shell_words", "shell_scan"],
                "shell_encode": ["shell_words", "shell_scan"],
                "shell_lexer": ["shell_words", "shell_scan", "shell_encode"],
                "shell_arith": ["shell_words", "shell_scan", "shell_encode", "shell_lexer"],
                "shell_expand": ["shell_words", "shell_scan", "shell_glob"],
                "kernel_clone": ["kernel_policy"], "kernel_lifecycle": ["kernel_policy"], "kernel_descriptor": ["kernel_policy"], "kernel_signal": ["kernel_policy"], "kernel_socket": ["kernel_policy"], "kernel_io": ["kernel_policy"], "kernel_transport": ["kernel_policy"], "kernel_vector": ["kernel_policy"], "kernel_mapping": ["kernel_policy"], "kernel_memory": ["kernel_policy", "kernel_space"], "kernel_image": ["kernel_policy"]}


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


def generate(destination, module="allocator"):
    product, required, trusted = MODULES[module]
    with tempfile.TemporaryDirectory(prefix="kykeon-soma-" + module + "-") as temporary:
        work = Path(temporary)
        names = tuple(name + suffix for name in [*DEPENDENCIES.get(module, []), module]
                      for suffix in (".soma", ".exp"))
        for name in names:
            shutil.copyfile(ROOT / "soma" / name, work / name)
        native = work / "native"
        subprocess.run([compiler(), "extract", module + ".soma", "-o", str(native)], cwd=work, check=True)
        hashes = subprocess.check_output([compiler(), "hash", module + ".soma"], cwd=work, text=True)
        definitions = {}
        assumptions = set()
        for line in hashes.splitlines():
            match = re.fullmatch(r"([0-9a-f]{64}) ([0-9a-f]{64}) (\S+)(?:  assumes (.+))?", line)
            if not match:
                raise RuntimeError("Unrecognized Soma hash report: " + line)
            contract, witness, name, assumed = match.groups()
            definitions[name] = {"contract": contract, "witness": witness}
            if assumed:
                assumptions.update(assumed.split(", "))
        missing = {module + "." + name for name in required} - definitions.keys()
        unexpected = assumptions - trusted
        if missing or unexpected:
            raise RuntimeError(f"Soma policy proof audit failed: missing={sorted(missing)}, untrusted={sorted(unexpected)}")
        banner = f"(* Generated from soma/{module}.soma and its checked .exp; do not edit. *)\n".encode()
        products = {
            "uint63.ml": (native / "uint63.ml").read_bytes(),
            "soma_nat.ml": (native / "soma_nat.ml").read_bytes(),
            product + ".mli": banner + (native / "prog.mli").read_bytes(),
            product + ".ml": banner + (native / "prog.ml").read_bytes(),
        }
        for name, data in products.items():
            replace_if_changed(destination / name, data)
        manifest = {
            "source": {name: hashlib.sha256((work / name).read_bytes()).hexdigest()
                       for name in names},
            "products": {name: hashlib.sha256(data).hexdigest() for name, data in products.items()},
            "properties": {name: definitions[module + "." + name] for name in sorted(required)},
            "assumptions": sorted(assumptions),
        }
        replace_if_changed(ROOT / f"build/soma-{module}.json", (json.dumps(manifest, indent=2) + "\n").encode())
    print(f"Soma {module}: proofs checked, assumptions audited and native policy extracted.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "unikernel/lx")
    parser.add_argument("--module", choices=MODULES, default="allocator")
    args = parser.parse_args()
    (ROOT / "build").mkdir(exist_ok=True)
    with (ROOT / "build/soma-allocator.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        generate(args.output.resolve(), args.module)
