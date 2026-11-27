# Build the agent unikernel. The duniverse is vendored (copied from
# solo5-mac's test matrix), so `make depends` is never needed: the tools come
# from kykeon's opam switch (../scripts/setup-toolchain.sh creates it), or
# from PATH with OPAM_EXEC= .
#
# The generated config.ml links the unikernel at 3 GiB (~text_start) and declares the solo5
# user memory below it (~user_memory), where the guest's non-PIE Linux
# executables (linked at 0x400000 or 0x1000000) are loaded and run. Run with
# --mem=4096. Needs solo5 and mirage with user memory (solo5-mac).

KYKEON_SWITCH ?= kykeon
SOMA ?= soma
OPAM_EXEC ?= opam exec --switch=$(KYKEON_SWITCH) --

all: dist/agent.hvt

# Recheck proofs and assumptions even when source mtimes/products look fresh.
# Extraction replaces files only when their bytes change.
soma-allocator:
	python3 ../soma/generate-allocator.py

soma-shell:
	python3 ../soma/generate-allocator.py --module shell_header_namespace_root
	python3 ../soma/generate-allocator.py --module shell_header_types_root
	python3 ../soma/generate-allocator.py --module shell_header_layout_root
	python3 ../soma/generate-allocator.py --module shell_header_factory_root
	python3 ../soma/render-shell-header.py --write
	python3 ../soma/generate-allocator.py --module shell_output_lines_root
	python3 ../soma/generate-allocator.py --module shell_output_words_root
	python3 ../soma/generate-allocator.py --module shell_output_format_root
	python3 ../soma/render-shell-output-bindings.py --write
	python3 ../soma/generate-allocator.py --module shell_dispatch_parse_root
	python3 ../soma/generate-allocator.py --module shell_dispatch_lookup_root
	python3 ../soma/generate-allocator.py --module shell_dispatch_external_root
	python3 ../soma/render-shell-dispatch-helpers.py --write
	python3 ../soma/generate-allocator.py --module shell_storage_types_root
	python3 ../soma/render-public-storage-types.py --part shell --write
	python3 ../soma/generate-allocator.py --module shell_arithmetic_tokens_root
	python3 ../soma/generate-allocator.py --module shell_arithmetic_evaluator_root
	python3 ../soma/generate-allocator.py --module shell_arithmetic_public_root
	python3 ../soma/generate-allocator.py --module shell_arithmetic_io_root
	python3 ../soma/generate-allocator.py --module shell_arithmetic_parameter_root
	python3 ../soma/render-shell-arithmetic.py --write
	python3 ../soma/generate-allocator.py --module shell_predicate_with_root
	python3 ../soma/generate-allocator.py --module shell_predicate_public_root
	python3 ../soma/generate-allocator.py --module shell_predicate_expr_root
	python3 ../soma/render-shell-predicates.py --write
	python3 ../soma/generate-allocator.py --module shell_entry_body_root
	python3 ../soma/generate-allocator.py --module shell_entry_binding_root
	python3 ../soma/generate-allocator.py --module shell_entry_public_root
	python3 ../soma/render-shell-entry.py --write
	python3 ../soma/generate-allocator.py --module shell_path_root
	python3 ../soma/render-shell-path.py --write
	python3 ../soma/generate-allocator.py --module shell_filesystem_root
	python3 ../soma/render-shell-filesystem.py --write
	python3 ../soma/generate-allocator.py --module shell_command_runtime_root
	python3 ../soma/render-shell-command-runtime.py --write
	python3 ../soma/generate-allocator.py --module shell_scanner_root
	python3 ../soma/render-shell-scanner.py --write
	python3 ../soma/generate-allocator.py --module shell_scope_root
	python3 ../soma/render-shell-scope.py --write
	python3 ../soma/generate-allocator.py --module shell_state_root
	python3 ../soma/render-shell-state.py --write
	python3 ../soma/generate-allocator.py --module shell_command_dispatch
	python3 ../soma/render-shell-command.py --write
	python3 ../soma/generate-allocator.py --module shell_parsed
	python3 ../soma/render-shell-parsed.py --write
	python3 ../soma/generate-allocator.py --module shell_command_scope
	python3 ../soma/generate-allocator.py --module shell_script_runners
	python3 ../soma/generate-allocator.py --module shell_mutual_entry
	python3 ../soma/generate-allocator.py --module shell_lookup_provider
	python3 ../soma/generate-allocator.py --module shell_command_envelope_provider
	python3 ../soma/generate-allocator.py --module shell_text_provider
	python3 ../soma/generate-allocator.py --module shell_patch_provider
	python3 ../soma/generate-allocator.py --module shell_compat_arguments
	python3 ../soma/generate-allocator.py --module shell_compat_arguments_native
	python3 ../soma/generate-allocator.py --module shell_interpreter
	python3 ../soma/generate-allocator.py --module textutil_frontend
	python3 ../soma/generate-allocator.py --module textutil_frontend_catalog
	python3 ../soma/generate-allocator.py --module shell_api
	python3 ../soma/generate-allocator.py --module boot_arguments
	python3 ../soma/generate-allocator.py --module shell_command_envelope
	python3 ../soma/generate-allocator.py --module shell_command_envelope_native
	python3 ../soma/generate-allocator.py --module vfs_creation
	python3 ../soma/generate-allocator.py --module vfs_storage
	python3 ../soma/generate-allocator.py --module vfs_projection
	python3 ../soma/generate-allocator.py --module shell_scope
	python3 ../soma/generate-allocator.py --module shell_scope_provider
	python3 ../soma/generate-allocator.py --module shell_lines
	python3 ../soma/generate-allocator.py --module shell_lexical
	python3 ../soma/generate-allocator.py --module shell_lexical_native
	python3 ../soma/generate-allocator.py --module shell_scanner_api
	python3 ../soma/generate-allocator.py --module shell_scanner_provider
	python3 ../soma/generate-allocator.py --module shell_checks
	python3 ../soma/generate-allocator.py --module shell_clock
	python3 ../soma/generate-allocator.py --module shell_permissions
	python3 ../soma/generate-allocator.py --module shell_channel
	python3 ../soma/generate-allocator.py --module shell_channel_native
	python3 ../soma/generate-allocator.py --module shell_io
	python3 ../soma/generate-allocator.py --module shell_lookup
	python3 ../soma/generate-allocator.py --module shell_path_io
	python3 ../soma/generate-allocator.py --module shell_path_provider
	python3 ../soma/generate-allocator.py --module shell_heredoc
	python3 ../soma/generate-allocator.py --module shell_utilities
	python3 ../soma/generate-allocator.py --module shell_git
	python3 ../soma/generate-allocator.py --module shell_file
	python3 ../soma/generate-allocator.py --module shell_inspection_provider
	python3 ../soma/generate-allocator.py --module shell_runtime
	python3 ../soma/generate-allocator.py --module shell_external_provider
	python3 ../soma/generate-allocator.py --module shell_runtime_scope
	python3 ../soma/generate-allocator.py --module shell_ls
	python3 ../soma/generate-allocator.py --module shell_chmod
	python3 ../soma/generate-allocator.py --module shell_mutation
	python3 ../soma/generate-allocator.py --module shell_mutation_provider
	python3 ../soma/generate-allocator.py --module shell_links
	python3 ../soma/generate-allocator.py --module regex_api
	python3 ../soma/generate-allocator.py --module glob_api
	python3 ../soma/generate-allocator.py --module glob_public_types
	python3 ../soma/generate-allocator.py --module glob_public
	python3 ../soma/generate-allocator.py --module shell_stat
	python3 ../soma/generate-allocator.py --module shell_compgen
	python3 ../soma/generate-allocator.py --module workspace_exchange
	python3 ../soma/generate-allocator.py --module workspace_control
	python3 ../soma/generate-allocator.py --module workspace_public_runtime
	python3 ../soma/generate-allocator.py --module pinbox_frontend
	python3 ../soma/generate-allocator.py --module shell_paths
	python3 ../soma/generate-allocator.py --module textutil_options
	python3 ../soma/generate-allocator.py --module shell_parser
	python3 ../soma/generate-allocator.py --module shell_words
	python3 ../soma/generate-allocator.py --module shell_scan
	python3 ../soma/generate-allocator.py --module shell_glob
	python3 ../soma/generate-allocator.py --module shell_encode
	python3 ../soma/generate-allocator.py --module shell_lexer
	python3 ../soma/generate-allocator.py --module shell_arith
	python3 ../soma/generate-allocator.py --module shell_expand
	python3 ../soma/generate-allocator.py --module shell_expand_runtime
	python3 ../soma/generate-allocator.py --module shell_fields
	python3 ../soma/generate-allocator.py --module shell_fields_native
	python3 ../soma/generate-allocator.py --module shell_output
	python3 ../soma/generate-allocator.py --module shell_output_native
	python3 ../soma/generate-allocator.py --module shell_command
	python3 ../soma/generate-allocator.py --module shell_command_tools
	python3 ../soma/generate-allocator.py --module shell_state
	python3 ../soma/generate-allocator.py --module shell_state_builtins
	python3 ../soma/generate-allocator.py --module shell_execution
	python3 ../soma/generate-allocator.py --module textutil_date
	python3 ../soma/generate-allocator.py --module textutil_date_native
	python3 ../soma/generate-allocator.py --module search_match
	python3 ../soma/generate-allocator.py --module search_match_native
	python3 ../soma/generate-allocator.py --module search_output
	python3 ../soma/generate-allocator.py --module pinbox_json
	python3 ../soma/generate-allocator.py --module pinbox_json_native
	python3 ../soma/generate-allocator.py --module textutil_seq
	python3 ../soma/generate-allocator.py --module textutil_mktemp
	python3 ../soma/generate-allocator.py --module textutil_checksum
	python3 ../soma/generate-allocator.py --module search_options
	python3 ../soma/generate-allocator.py --module search_options_runtime
	python3 ../soma/generate-allocator.py --module find_format
	python3 ../soma/generate-allocator.py --module find_format_native
	python3 ../soma/generate-allocator.py --module search_walk
	python3 ../soma/generate-allocator.py --module search_walk_runtime
	python3 ../soma/generate-allocator.py --module find_expression
	python3 ../soma/generate-allocator.py --module find_expression_native
	python3 ../soma/generate-allocator.py --module tty_screen
	python3 ../soma/generate-allocator.py --module pinbox_protocol
	python3 ../soma/generate-allocator.py --module pinbox_transport_runtime
	python3 ../soma/generate-allocator.py --module regex_parser_group
	python3 ../soma/generate-allocator.py --module regex_parser
	python3 ../soma/generate-allocator.py --module regex_root_runtime
	python3 ../soma/generate-allocator.py --module regex_public_facade
	python3 ../soma/generate-allocator.py --module boot_policy
	python3 ../soma/generate-allocator.py --module pinbox_command
	python3 ../soma/generate-allocator.py --module textutil_sort_command
	python3 ../soma/generate-allocator.py --module textutil_sort_command_native
	python3 ../soma/generate-allocator.py --module pinbox_wait
	python3 ../soma/generate-allocator.py --module pinbox_archive
	python3 ../soma/generate-allocator.py --module find_predicate
	python3 ../soma/generate-allocator.py --module find_predicate_factory
	python3 ../soma/generate-allocator.py --module tty_stream
	python3 ../soma/generate-allocator.py --module tty_stream_native
	python3 ../soma/generate-allocator.py --module shell_redirection
	python3 ../soma/generate-allocator.py --module pinbox_persistence
	python3 ../soma/generate-allocator.py --module shell_read
	python3 ../soma/generate-allocator.py --module shell_read_native
	python3 ../soma/generate-allocator.py --module workspace_snapshot
	python3 ../soma/generate-allocator.py --module boot_layout
	python3 ../soma/generate-allocator.py --module boot_layout_runtime
	python3 ../soma/generate-allocator.py --module boot_jj
	python3 ../soma/generate-allocator.py --module boot_screen
	python3 ../soma/generate-allocator.py --module boot_screen_native
	python3 ../soma/generate-allocator.py --module vfs_path
	python3 ../soma/generate-allocator.py --module vfs_path_runtime
	python3 ../soma/generate-allocator.py --module vfs_content
	python3 ../soma/generate-allocator.py --module vfs_root_runtime
	python3 ../soma/generate-allocator.py --module vfs_public_facade
	python3 ../soma/generate-allocator.py --module stubs_policy
	python3 ../soma/generate-allocator.py --module stubs_policy_native
	python3 ../soma/generate-allocator.py --module stubs_formatting
	python3 ../soma/generate-allocator.py --module stubs_public_types
	python3 ../soma/generate-allocator.py --module stubs_public
	python3 ../soma/generate-allocator.py --module cmd_path
	python3 ../soma/generate-allocator.py --module cmd_path_factory
	python3 ../soma/generate-allocator.py --module cmd_helpers
	python3 ../soma/generate-allocator.py --module workspace_protocol
	python3 ../soma/generate-allocator.py --module workspace_apply
	python3 ../soma/generate-allocator.py --module workspace_root_runtime
	python3 ../soma/generate-allocator.py --module workspace_public_facade
	python3 ../soma/generate-allocator.py --module shell_transfer
	python3 ../soma/generate-allocator.py --module tar_fields
	python3 ../soma/generate-allocator.py --module tar_fields_native
	python3 ../soma/generate-allocator.py --module tar_load
	python3 ../soma/generate-allocator.py --module tar_public
	python3 ../soma/generate-allocator.py --module shell_patch
	python3 ../soma/generate-allocator.py --module shell_simple
	python3 ../soma/generate-allocator.py --module shell_launch
	python3 ../soma/generate-allocator.py --module shell_launch_native
	python3 ../soma/generate-allocator.py --module tty_policy
	python3 ../soma/generate-allocator.py --module tty_root_runtime
	python3 ../soma/generate-allocator.py --module tty_public_facade
	python3 ../soma/generate-allocator.py --module find_traversal
	python3 ../soma/generate-allocator.py --module find_traversal_factory
	python3 ../soma/generate-allocator.py --module pinbox_bid
	python3 ../soma/generate-allocator.py --module pinbox_bid_runtime
	python3 ../soma/generate-allocator.py --module textutil_diff_command
	python3 ../soma/generate-allocator.py --module search_select
	python3 ../soma/generate-allocator.py --module search_select_native
	python3 ../soma/generate-allocator.py --module pinbox_config
	python3 ../soma/generate-allocator.py --module shell_predicates
	python3 ../soma/generate-allocator.py --module shell_predicates_native
	python3 ../soma/generate-allocator.py --module sed_policy
	python3 ../soma/generate-allocator.py --module textutil_core
	python3 ../soma/generate-allocator.py --module textutil_core_native
	python3 ../soma/generate-allocator.py --module textutil_sort
	python3 ../soma/generate-allocator.py --module textutil_sort_native
	python3 ../soma/generate-allocator.py --module textutil_diff
	python3 ../soma/generate-allocator.py --module textutil_diff_format
	python3 ../soma/generate-allocator.py --module textutil_timestamp
	python3 ../soma/generate-allocator.py --module textutil_public_types
	python3 ../soma/generate-allocator.py --module textutil_root_runtime
	python3 ../soma/generate-allocator.py --module boot_setup
	python3 ../soma/generate-allocator.py --module boot_run
	python3 ../soma/generate-allocator.py --module pinbox_hunks
	python3 ../soma/generate-allocator.py --module pinbox_hunks_native
	python3 ../soma/generate-allocator.py --module textutil_stream_command
	python3 ../soma/generate-allocator.py --module textutil_stream_command_native
	python3 ../soma/generate-allocator.py --module sed_runtime
	python3 ../soma/generate-allocator.py --module sed_public_types
	python3 ../soma/generate-allocator.py --module sed_root_runtime
	python3 ../soma/generate-allocator.py --module pinbox_walk
	python3 ../soma/generate-allocator.py --module pinbox_public_types
	python3 ../soma/generate-allocator.py --module pinbox_root_runtime
	python3 ../soma/generate-allocator.py --module find_xargs
	python3 ../soma/generate-allocator.py --module find_action
	python3 ../soma/generate-allocator.py --module find_action_native
	python3 ../soma/generate-allocator.py --module boot_network
	python3 ../soma/generate-allocator.py --module boot_outer_flow
	python3 ../soma/generate-allocator.py --module boot_outer_arguments
	python3 ../soma/generate-allocator.py --module boot_outer_net
	python3 ../soma/generate-allocator.py --module boot_outer_setup
	python3 ../soma/generate-allocator.py --module boot_outer_services
	python3 ../soma/generate-allocator.py --module boot_outer_execution
	python3 ../soma/generate-allocator.py --module boot_outer_logging
	python3 ../soma/generate-allocator.py --module boot_outer_coordinator
	python3 ../soma/generate-allocator.py --module search_command
	python3 ../soma/generate-allocator.py --module search_command_native
	python3 ../soma/generate-allocator.py --module search_root_runtime
	python3 ../soma/generate-allocator.py --module search_output_runtime
	python3 ../soma/generate-allocator.py --module search_public_root
	python3 ../soma/generate-allocator.py --module search_public_facade
	python3 ../soma/generate-allocator.py --module find_command
	python3 ../soma/generate-allocator.py --module find_command_native
	python3 ../soma/generate-allocator.py --module findx_public_types
	python3 ../soma/generate-allocator.py --module findx_root_runtime
	python3 ../soma/generate-allocator.py --module textutil_transform_command
	python3 ../soma/generate-allocator.py --module cmd_getopt
	python3 ../soma/generate-allocator.py --module cmd_root_runtime
	python3 ../soma/generate-allocator.py --module cmd_public_facade
	python3 ../soma/generate-allocator.py --module shell_script
	python3 ../soma/generate-allocator.py --module shell_script_fields
	python3 ../soma/generate-allocator.py --module shell_script_substitution
	python3 ../soma/generate-allocator.py --module shell_script_redirection
	python3 ../soma/generate-allocator.py --module shell_script_simple
	python3 ../soma/generate-allocator.py --module shell_public_providers

soma-kernel:
	python3 ../soma/generate-allocator.py --module kernel_log_source_root
	python3 ../soma/generate-allocator.py --module kernel_logger_root
	python3 ../soma/render-kernel-logger.py --write
	python3 ../soma/generate-allocator.py --module kernel_public_includes_root
	python3 ../soma/generate-allocator.py --module kernel_public_bind_root
	python3 ../soma/generate-allocator.py --module kernel_public_wait_root
	python3 ../soma/generate-allocator.py --module kernel_public_filesystem_root
	python3 ../soma/generate-allocator.py --module kernel_public_ret_root
	python3 ../soma/render-kernel-public-bindings.py --write
	python3 ../soma/generate-allocator.py --module kernel_execution_bootstrap_root
	python3 ../soma/generate-allocator.py --module kernel_dump_bootstrap_root
	python3 ../soma/generate-allocator.py --module kernel_startup_bootstrap_root
	python3 ../soma/render-kernel-execution-bootstrap.py --write
	python3 ../soma/generate-allocator.py --module kernel_image_type_root
	python3 ../soma/render-public-storage-types.py --part image --write
	python3 ../soma/generate-allocator.py --module kernel_module_aliases_root
	python3 ../soma/render-kernel-module-aliases.py --write
	python3 ../soma/generate-allocator.py --module kernel_early_root
	python3 ../soma/render-kernel-early.py --write
	python3 ../soma/generate-allocator.py --module kernel_filesystem_root
	python3 ../soma/render-kernel-filesystem.py --write
	python3 ../soma/generate-allocator.py --module kernel_descriptor_readiness_root
	python3 ../soma/render-kernel-descriptor-readiness.py --write
	python3 ../soma/generate-allocator.py --module kernel_syscall_effects_root
	python3 ../soma/render-kernel-syscall-effects.py --write
	python3 ../soma/generate-allocator.py --module kernel_lifecycle_root
	python3 ../soma/render-kernel-lifecycle.py --write
	python3 ../soma/generate-allocator.py --module kernel_image_mapping_root
	python3 ../soma/render-kernel-image-mapping.py --write
	python3 ../soma/generate-allocator.py --module kernel_io_root
	python3 ../soma/render-kernel-io.py --write
	python3 ../soma/generate-allocator.py --module kernel_exec_clone_root
	python3 ../soma/render-kernel-exec-clone.py --write
	python3 ../soma/generate-allocator.py --module kernel_program_root
	python3 ../soma/render-kernel-program.py --write
	python3 ../soma/generate-allocator.py --module kernel_runtime_root
	python3 ../soma/render-kernel-runtime.py --write
	python3 ../soma/generate-allocator.py --module kernel_routing_root
	python3 ../soma/render-kernel-routing.py --write
	python3 ../soma/generate-allocator.py --module kernel_memory_root
	python3 ../soma/generate-allocator.py --module kernel_root_base
	python3 ../soma/generate-allocator.py --module kernel_descriptor_api
	python3 ../soma/generate-allocator.py --module kernel_program_provider
	python3 ../soma/generate-allocator.py --module kernel_runtime_slots
	python3 ../soma/generate-allocator.py --module kernel_flow_provider
	python3 ../soma/generate-allocator.py --module kernel_transport_provider
	python3 ../soma/generate-allocator.py --module kernel_descriptor_provider
	python3 ../soma/generate-allocator.py --module net_state
	python3 ../soma/generate-allocator.py --module guest_abi
	python3 ../soma/generate-allocator.py --module guest_layout
	python3 ../soma/generate-allocator.py --module kernel_small
	python3 ../soma/generate-allocator.py --module kernel_object_io
	python3 ../soma/generate-allocator.py --module kernel_object_provider
	python3 ../soma/generate-allocator.py --module kernel_objects
	python3 ../soma/generate-allocator.py --module kernel_public_object
	python3 ../soma/generate-allocator.py --module kernel_proc_layout
	python3 ../soma/generate-allocator.py --module kernel_initial_state
	python3 ../soma/generate-allocator.py --module kernel_creation
	python3 ../soma/generate-allocator.py --module kernel_creation_provider
	python3 ../soma/generate-allocator.py --module kernel_flow
	python3 ../soma/generate-allocator.py --module kernel_flow_runtime
	python3 ../soma/generate-allocator.py --module kernel_envelope
	python3 ../soma/generate-allocator.py --module mem_runtime
	python3 ../soma/generate-allocator.py --module mem_public_types
	python3 ../soma/generate-allocator.py --module mem_public
	python3 ../soma/generate-allocator.py --module kernel_process_calls
	python3 ../soma/generate-allocator.py --module kernel_ready
	python3 ../soma/generate-allocator.py --module kernel_ready_native
	python3 ../soma/generate-allocator.py --module kernel_high_init
	python3 ../soma/generate-allocator.py --module kernel_high_provider
	python3 ../soma/generate-allocator.py --module kernel_sysio
	python3 ../soma/generate-allocator.py --module kernel_policy
	python3 ../soma/generate-allocator.py --module kernel_syscall
	python3 ../soma/generate-allocator.py --module kernel_syscall_dispatch
	python3 ../soma/generate-allocator.py --module kernel_syscall_support
	python3 ../soma/generate-allocator.py --module kernel_syscall_providers
	python3 ../soma/generate-allocator.py --module kernel_shared_maps
	python3 ../soma/generate-allocator.py --module kernel_process_live
	python3 ../soma/generate-allocator.py --module kernel_event_providers
	python3 ../soma/generate-allocator.py --module kernel_file_providers
	python3 ../soma/generate-allocator.py --module kernel_abi
	python3 ../soma/generate-allocator.py --module kernel_abi_runtime
	python3 ../soma/generate-allocator.py --module kernel_signal
	python3 ../soma/generate-allocator.py --module kernel_signal_provider
	python3 ../soma/generate-allocator.py --module kernel_socket
	python3 ../soma/generate-allocator.py --module kernel_socket_runtime
	python3 ../soma/generate-allocator.py --module kernel_io
	python3 ../soma/generate-allocator.py --module kernel_transport
	python3 ../soma/generate-allocator.py --module kernel_vector
	python3 ../soma/generate-allocator.py --module kernel_mapping
	python3 ../soma/generate-allocator.py --module kernel_mapping_provider
	python3 ../soma/generate-allocator.py --module kernel_space
	python3 ../soma/generate-allocator.py --module kernel_memory
	python3 ../soma/generate-allocator.py --module kernel_memory_provider
	python3 ../soma/generate-allocator.py --module kernel_image
	python3 ../soma/generate-allocator.py --module kernel_image_provider
	python3 ../soma/generate-allocator.py --module kernel_process
	python3 ../soma/generate-allocator.py --module kernel_process_access
	python3 ../soma/generate-allocator.py --module kernel_descriptor
	python3 ../soma/generate-allocator.py --module kernel_descriptor_native
	python3 ../soma/generate-allocator.py --module kernel_lifecycle
	python3 ../soma/generate-allocator.py --module kernel_clone
	python3 ../soma/generate-allocator.py --module kernel_clone_provider
	python3 ../soma/generate-allocator.py --module kernel_exec
	python3 ../soma/generate-allocator.py --module kernel_exec_provider
	python3 ../soma/generate-allocator.py --module kernel_exec_elf
	python3 ../soma/generate-allocator.py --module kernel_filesystem
	python3 ../soma/generate-allocator.py --module kernel_network
	python3 ../soma/generate-allocator.py --module kernel_network_storage
	python3 ../soma/generate-allocator.py --module kernel_network_provider
	python3 ../soma/generate-allocator.py --module kernel_events
	python3 ../soma/generate-allocator.py --module kernel_program
	python3 ../soma/generate-allocator.py --module kernel_program_storage
	python3 ../soma/generate-allocator.py --module kernel_runtime
	python3 ../soma/generate-allocator.py --module kernel_runtime_provider
	python3 ../soma/generate-allocator.py --module kernel_guest_services
	python3 ../soma/generate-allocator.py --module kernel_wait_root
	python3 ../soma/generate-allocator.py --module kernel_image_logging
	python3 ../soma/generate-allocator.py --module kernel_runtime_logging
	python3 ../soma/generate-allocator.py --module kernel_system
	python3 ../soma/generate-allocator.py --module blk_policy
	python3 ../soma/generate-allocator.py --module blk_public_types
	python3 ../soma/generate-allocator.py --module blk_public
	python3 ../soma/generate-allocator.py --module guest_memory
	python3 ../soma/generate-allocator.py --module guest_public_runtime
	python3 ../soma/generate-allocator.py --module guest_public_facade
	python3 ../soma/generate-allocator.py --module kernel_wait
	python3 ../soma/generate-allocator.py --module kernel_signal_calls
	python3 ../soma/generate-allocator.py --module elf_segments
	python3 ../soma/generate-allocator.py --module elf_stack
	python3 ../soma/generate-allocator.py --module elf_header
	python3 ../soma/generate-allocator.py --module elf_load
	python3 ../soma/generate-allocator.py --module elf_layout
	python3 ../soma/generate-allocator.py --module elf_root_runtime
	python3 ../soma/generate-allocator.py --module kernel_io_effect_provider
	python3 ../soma/generate-allocator.py --module kernel_network_effects
	python3 ../soma/generate-allocator.py --module kernel_service_provider

config.ml: soma.toml
	@set -e; tmp=$$(mktemp "$@.XXXXXXXX"); trap 'rm -f "$$tmp"' EXIT HUP INT TERM; \
	  "$(SOMA)" mirage-config . > "$$tmp"; mv "$$tmp" "$@"

dune.build: config.ml
	python3 ../soma/generate-allocator.py --prepare-build
	$(OPAM_EXEC) mirage configure -t hvt

lx/allocator_policy.ml: ../soma/allocator.soma ../soma/allocator.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py

lx/allocator_policy.mli lx/uint63.ml: lx/allocator_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py

lx/shell_parser.ml: ../soma/shell_parser.soma ../soma/shell_parser.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_parser

lx/shell_parser.mli lx/soma_nat.ml: lx/shell_parser.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_parser

lx/shell_words.ml: ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_words

lx/shell_words.mli: lx/shell_words.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_words

lx/shell_scan.ml: ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_scan

lx/shell_scan.mli: lx/shell_scan.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_scan

lx/shell_glob.ml: ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_glob

lx/shell_glob.mli: lx/shell_glob.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_glob

lx/shell_encode.ml: ../soma/shell_encode.soma ../soma/shell_encode.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_encode

lx/shell_encode.mli: lx/shell_encode.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_encode

lx/shell_lexer.ml: ../soma/shell_lexer.soma ../soma/shell_lexer.exp ../soma/shell_encode.soma ../soma/shell_encode.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_lexer

lx/shell_lexer.mli: lx/shell_lexer.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_lexer

lx/shell_arith.ml: ../soma/shell_arith.soma ../soma/shell_arith.exp ../soma/shell_lexer.soma ../soma/shell_lexer.exp ../soma/shell_encode.soma ../soma/shell_encode.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/shell_arith_primitives.definition
	python3 ../soma/generate-allocator.py --module shell_arith

lx/shell_arith.mli: lx/shell_arith.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_arith

lx/shell_expand.ml: ../soma/shell_expand.soma ../soma/shell_expand.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/shell_expand_execution.definition
	python3 ../soma/generate-allocator.py --module shell_expand

lx/shell_expand.mli: lx/shell_expand.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_expand

lx/shell_fields.ml: ../soma/shell_fields.soma ../soma/shell_fields.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_fields

lx/shell_fields.mli: lx/shell_fields.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_fields

lx/shell_fields_native.ml: ../soma/shell_fields_native.soma ../soma/shell_fields_native.exp ../soma/shell_fields_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_fields_native

lx/shell_fields_native.mli: lx/shell_fields_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_fields_native

lx/shell_output.ml: ../soma/shell_output.soma ../soma/shell_output.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_output

lx/shell_output.mli: lx/shell_output.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_output

lx/shell_output_native.ml: ../soma/shell_output_native.soma ../soma/shell_output_native.exp ../soma/shell_output.soma ../soma/shell_output.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_output_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_output_native

lx/shell_output_native.mli: lx/shell_output_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_output_native

lx/kernel_policy.ml: ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_policy

lx/kernel_policy.mli: lx/kernel_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_policy

lx/kernel_syscall.ml: ../soma/kernel_syscall.soma ../soma/kernel_syscall.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_syscall

lx/kernel_shared_maps.ml: ../soma/kernel_shared_maps.soma ../soma/kernel_shared_maps.exp ../soma/kernel_shared_maps_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_proc_layout_native.definition ../soma/kernel_small.soma ../soma/kernel_small.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/kernel_sysio.soma ../soma/kernel_sysio.exp ../soma/kernel_vector.soma ../soma/kernel_vector.exp ../soma/kernel_process.soma ../soma/kernel_process.exp ../soma/kernel_memory.soma ../soma/kernel_memory.exp ../soma/kernel_space.soma ../soma/kernel_space.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_small.mli lx/kernel_policy.mli lx/kernel_sysio.mli lx/kernel_process.mli lx/kernel_memory.mli
	python3 ../soma/generate-allocator.py --module kernel_shared_maps

lx/kernel_shared_maps.mli: lx/kernel_shared_maps.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_shared_maps

dist/agent.hvt test: lx/kernel_root_base.ml lx/kernel_root_base.mli lx/kernel_shared_maps.ml lx/kernel_shared_maps.mli

lx/kernel_process_live.ml: ../soma/kernel_process_live.soma ../soma/kernel_process_live.exp ../soma/kernel_process_live_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_proc_layout_native.definition ../soma/kernel_runtime_logging_primitives.definition ../soma/kernel_process_calls.soma ../soma/kernel_process_calls.exp ../soma/process_wait_protocol.definition ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/kernel_process.soma ../soma/kernel_process.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_process_calls.mli lx/kernel_process.mli
	python3 ../soma/generate-allocator.py --module kernel_shared_maps
	python3 ../soma/generate-allocator.py --module kernel_process_live

lx/kernel_process_live.mli: lx/kernel_process_live.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_process_live

dist/agent.hvt test: lx/kernel_wait_root.ml lx/kernel_wait_root.mli lx/kernel_process_live.ml lx/kernel_process_live.mli

lx/kernel_event_providers.ml: ../soma/kernel_event_providers.soma ../soma/kernel_event_providers.exp ../soma/kernel_event_providers_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_proc_layout_native.definition ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/kernel_ready.soma ../soma/kernel_ready.exp ../soma/kernel_events.soma ../soma/kernel_events.exp ../soma/process_wait_protocol.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_ready.mli lx/kernel_events.mli
	python3 ../soma/generate-allocator.py --module kernel_shared_maps
	python3 ../soma/generate-allocator.py --module kernel_process_live
	python3 ../soma/generate-allocator.py --module kernel_event_providers

lx/kernel_event_providers.mli: lx/kernel_event_providers.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_event_providers

dist/agent.hvt test: lx/kernel_event_providers.ml lx/kernel_event_providers.mli

lx/kernel_file_providers.ml: ../soma/kernel_file_providers.soma ../soma/kernel_file_providers.exp ../soma/kernel_file_providers_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_proc_layout_native.definition ../soma/kernel_envelope_inspect.definition ../soma/kernel_socket_runtime_native.definition ../soma/kernel_syscall_support_native.definition ../soma/kernel_syscall_providers_native.definition ../soma/vfs_storage_native.definition ../soma/exec_callables.definition ../soma/kernel_filesystem.soma ../soma/kernel_filesystem.exp ../soma/kernel_sysio.soma ../soma/kernel_sysio.exp ../soma/kernel_syscall_providers.soma ../soma/kernel_syscall_providers.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_filesystem.mli lx/kernel_sysio.mli lx/kernel_syscall_providers.mli ../soma/kernel_runtime_logging_primitives.definition ../soma/kernel_file_log_primitives.definition
	python3 ../soma/generate-allocator.py --module kernel_file_providers

lx/kernel_file_providers.mli: lx/kernel_file_providers.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_file_providers

lx/kernel_syscall_providers.ml: ../soma/kernel_syscall_providers.soma ../soma/kernel_syscall_providers.exp ../soma/kernel_syscall_providers_native.definition ../soma/kernel_syscall.soma ../soma/kernel_syscall.exp ../soma/kernel_syscall_dispatch.soma ../soma/kernel_syscall_dispatch.exp ../soma/kernel_syscall_support.soma ../soma/kernel_syscall_support.exp ../soma/kernel_objects_native.definition ../soma/kernel_proc_layout_native.definition ../soma/kernel_envelope_inspect.definition ../soma/kernel_socket_runtime_native.definition ../soma/kernel_syscall_support_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_syscall_dispatch.mli lx/kernel_syscall_support.mli
	python3 ../soma/generate-allocator.py --module kernel_syscall_providers

lx/kernel_syscall_providers.mli: lx/kernel_syscall_providers.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_syscall_providers

lx/kernel_syscall_support.ml: ../soma/kernel_syscall_support.soma ../soma/kernel_syscall_support.exp ../soma/kernel_syscall_support_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_envelope_inspect.definition ../soma/kernel_socket_runtime_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_syscall_support

lx/kernel_syscall_support.mli: lx/kernel_syscall_support.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_syscall_support

lx/kernel_syscall_dispatch.ml: ../soma/kernel_syscall_dispatch.soma ../soma/kernel_syscall_dispatch.exp ../soma/kernel_syscall.soma ../soma/kernel_syscall.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_syscall.mli
	python3 ../soma/generate-allocator.py --module kernel_syscall_dispatch

lx/kernel_syscall_dispatch.mli: lx/kernel_syscall_dispatch.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_syscall_dispatch

lx/kernel_syscall.mli: lx/kernel_syscall.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_syscall

lx/kernel_abi_runtime.ml: ../soma/kernel_abi_runtime.soma ../soma/kernel_abi_runtime.exp ../soma/kernel_abi_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/kernel_abi.ml
	python3 ../soma/generate-allocator.py --module kernel_abi_runtime

lx/kernel_abi_runtime.mli: lx/kernel_abi_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_abi_runtime

lx/kernel_abi.ml: ../soma/kernel_abi.soma ../soma/kernel_abi.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_abi

lx/kernel_abi.mli: lx/kernel_abi.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_abi

lx/kernel_signal.ml: ../soma/kernel_signal_primitives.definition ../soma/kernel_signal.soma ../soma/kernel_signal.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_signal

lx/kernel_signal.mli: lx/kernel_signal.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_signal

lx/kernel_socket_runtime.ml: ../soma/kernel_socket_runtime.soma ../soma/kernel_socket_runtime.exp ../soma/kernel_socket_runtime_native.definition ../soma/kernel_socket_addresses.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/kernel_socket.ml
	python3 ../soma/generate-allocator.py --module kernel_socket_runtime

lx/kernel_socket_runtime.mli: lx/kernel_socket_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_socket_runtime

lx/kernel_socket.ml: ../soma/kernel_socket.soma ../soma/kernel_socket.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_socket

lx/kernel_socket.mli: lx/kernel_socket.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_socket

lx/kernel_io.ml: ../soma/kernel_io_native.definition ../soma/kernel_io.soma ../soma/kernel_io.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_io

lx/kernel_io.mli: lx/kernel_io.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_io

lx/kernel_transport.ml: ../soma/kernel_transport.soma ../soma/kernel_transport.exp ../soma/kernel_transport_native.definition ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_transport

lx/kernel_transport.mli: lx/kernel_transport.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_transport

lx/kernel_vector.ml: ../soma/kernel_vector.soma ../soma/kernel_vector.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_vector

lx/kernel_vector.mli: lx/kernel_vector.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_vector

lx/kernel_mapping.ml: ../soma/kernel_mapping_native.definition ../soma/kernel_mapping.soma ../soma/kernel_mapping.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_mapping

lx/kernel_mapping.mli: lx/kernel_mapping.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_mapping

lx/kernel_space_policy.ml: ../soma/kernel_space.soma ../soma/kernel_space.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_space

lx/kernel_space_policy.mli: lx/kernel_space_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_space

lx/kernel_memory.ml: ../soma/kernel_memory.soma ../soma/kernel_memory.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/kernel_space.soma ../soma/kernel_space.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_memory

lx/kernel_memory.mli: lx/kernel_memory.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_memory

lx/kernel_image.ml: ../soma/kernel_image.soma ../soma/kernel_image.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/kernel_image_native.definition
	python3 ../soma/generate-allocator.py --module kernel_image

lx/kernel_image.mli: lx/kernel_image.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_image

lx/shell_command.ml: ../soma/shell_command.soma ../soma/shell_command.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_command

lx/shell_command.mli: lx/shell_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_command

lx/shell_state.ml: ../soma/shell_state.soma ../soma/shell_state.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_state

lx/shell_state.mli: lx/shell_state.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_state

lx/kernel_process.ml: ../soma/kernel_process.soma ../soma/kernel_process.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_process

lx/kernel_process.mli: lx/kernel_process.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_process

lx/kernel_descriptor.ml: ../soma/kernel_descriptor.soma ../soma/kernel_descriptor.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_descriptor
	python3 ../soma/generate-allocator.py --module kernel_descriptor_native

lx/kernel_descriptor.mli: lx/kernel_descriptor.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_descriptor

lx/kernel_lifecycle.ml: ../soma/kernel_lifecycle.soma ../soma/kernel_lifecycle.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_lifecycle

lx/kernel_lifecycle.mli: lx/kernel_lifecycle.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_lifecycle

lx/kernel_clone.ml: ../soma/kernel_clone.soma ../soma/kernel_clone.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_clone

lx/kernel_clone.mli: lx/kernel_clone.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_clone

lx/sed_policy.ml: ../soma/sed_policy.soma ../soma/sed_policy.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module sed_policy

lx/sed_policy.mli: lx/sed_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module sed_policy

lx/textutil_core.ml: ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_core

lx/textutil_core.mli: lx/textutil_core.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_core

lx/textutil_sort.ml: ../soma/textutil_sort.soma ../soma/textutil_sort.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_sort

lx/textutil_sort.mli: lx/textutil_sort.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_sort

lx/kernel_exec.ml: ../soma/exec_callables.definition ../soma/kernel_exec.soma ../soma/kernel_exec.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_exec

lx/kernel_exec.mli: lx/kernel_exec.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_exec

lx/shell_predicates.ml: ../soma/shell_predicates_faults.definition ../soma/shell_predicates.soma ../soma/shell_predicates.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_predicates

lx/shell_predicates.mli: lx/shell_predicates.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_predicates

lx/shell_predicates_native.ml: ../soma/shell_predicates_native.soma ../soma/shell_predicates_native.exp ../soma/shell_predicates_storage.definition ../soma/shell_predicates_faults.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/shell_predicates.ml lx/regex_parser.ml
	python3 ../soma/generate-allocator.py --module shell_predicates_native

lx/shell_predicates_native.mli: lx/shell_predicates_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_predicates_native

lx/textutil_diff.ml: ../soma/textutil_diff.soma ../soma/textutil_diff.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/diff_execute.definition
	python3 ../soma/generate-allocator.py --module textutil_diff

lx/textutil_diff.mli: lx/textutil_diff.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_diff

lx/shell_execution.ml: ../soma/shell_execution.soma ../soma/shell_execution.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/shell_words.soma ../soma/shell_words.exp
	python3 ../soma/generate-allocator.py --module shell_execution

lx/shell_execution.mli: lx/shell_execution.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_execution

lx/textutil_date.ml: ../soma/textutil_date.soma ../soma/textutil_date.exp ../soma/textutil_date_types.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_date

lx/textutil_date.mli: lx/textutil_date.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_date

lx/textutil_date_native.ml: ../soma/textutil_date_native.soma ../soma/textutil_date_native.exp ../soma/textutil_date_types.definition ../soma/textutil_date_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_date_native

lx/textutil_date_native.mli: lx/textutil_date_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_date_native

lx/search_match.ml: ../soma/search_match.soma ../soma/search_match.exp ../soma/search_match_owned.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_match

lx/search_match.mli: lx/search_match.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_match

lx/search_match_native.ml: ../soma/search_match_native.soma ../soma/search_match_native.exp ../soma/search_match_owned.definition ../soma/search_match_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_match_native

lx/search_match_native.mli: lx/search_match_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_match_native

lx/kernel_filesystem.ml: ../soma/exec_callables.definition ../soma/kernel_filesystem.soma ../soma/kernel_filesystem.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_filesystem

lx/kernel_filesystem.mli: lx/kernel_filesystem.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_filesystem

lx/pinbox_json.ml: ../soma/pinbox_json.soma ../soma/pinbox_json.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module pinbox_json

lx/pinbox_json.mli: lx/pinbox_json.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_json

lx/pinbox_json_native.ml: ../soma/pinbox_json_native.soma ../soma/pinbox_json_native.exp ../soma/pinbox_json_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module pinbox_json_native

lx/pinbox_json_native.mli: lx/pinbox_json_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_json_native

lx/search_output.ml: ../soma/search_output.soma ../soma/search_output.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_output

lx/search_output.mli: lx/search_output.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_output

lx/textutil_seq.ml: ../soma/textutil_seq_primitives.definition ../soma/textutil_seq.soma ../soma/textutil_seq.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_seq

lx/textutil_seq.mli: lx/textutil_seq.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_seq

lx/search_select.ml: ../soma/search_select.soma ../soma/search_select.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_select

lx/search_select.mli: lx/search_select.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_select

lx/pinbox_config.ml: ../soma/pinbox_config.soma ../soma/pinbox_config.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/pinbox_config_native.definition
	python3 ../soma/generate-allocator.py --module pinbox_config

lx/pinbox_config.mli: lx/pinbox_config.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_config

lx/search_select_native.ml: ../soma/search_select_native.soma ../soma/search_select_native.exp ../soma/search_select_primitives.definition ../soma/search_select.soma ../soma/search_select.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_select_native

lx/search_select_native.mli: lx/search_select_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_select_native

dist/agent.hvt: lx/kernel_root_base.ml lx/kernel_root_base.mli dune.build lx/shell_mutual_entry.ml lx/shell_mutual_entry.mli lx/kernel_image_logging.ml lx/kernel_image_logging.mli lx/shell_script_entry.ml lx/shell_script_entry.mli lx/kernel_exec_elf.ml lx/kernel_exec_elf.mli lx/kernel_machine_provider.ml lx/kernel_machine_provider.mli lx/kernel_wait_root.ml lx/kernel_wait_root.mli lx/kernel_shared_maps.ml lx/kernel_shared_maps.mli lx/kernel_descriptor_api.ml lx/kernel_descriptor_api.mli lx/kernel_runtime_slots.ml lx/kernel_runtime_slots.mli lx/shell_text_provider.ml lx/shell_text_provider.mli lx/shell_command_envelope_provider.ml lx/shell_command_envelope_provider.mli lx/kernel_program_provider.ml lx/kernel_program_provider.mli lx/kernel_flow_provider.ml lx/kernel_flow_provider.mli lx/shell_lookup_provider.ml lx/shell_lookup_provider.mli lx/kernel_process_live.ml lx/kernel_process_live.mli lx/shell_public_providers.ml lx/shell_public_providers.mli lx/kernel_network_effects.ml lx/kernel_network_effects.mli lx/kernel_io_effect_provider.ml lx/kernel_io_effect_provider.mli lx/kernel_event_providers.ml lx/kernel_event_providers.mli lx/kernel_transport_provider.ml lx/kernel_transport_provider.mli lx/shell_patch_provider.ml lx/shell_patch_provider.mli lx/kernel_service_provider.ml lx/kernel_service_provider.mli lx/shell_vfs_commands.ml lx/shell_vfs_commands.mli lx/kernel_file_providers.ml lx/kernel_file_providers.mli lx/kernel_descriptor_provider.ml lx/kernel_descriptor_provider.mli lx/kernel_exec_provider.ml lx/kernel_exec_provider.mli lx/kernel_signal_provider.ml lx/kernel_signal_provider.mli lx/kernel_runtime_provider.ml lx/kernel_runtime_provider.mli lx/kernel_mapping_provider.ml lx/kernel_mapping_provider.mli lx/kernel_image_provider.ml lx/kernel_image_provider.mli lx/shell_scanner_provider.ml lx/shell_scanner_provider.mli lx/kernel_program_storage.ml lx/kernel_program_storage.mli lx/shell_inspection_provider.ml lx/shell_inspection_provider.mli lx/shell_launch_provider.ml lx/shell_launch_provider.mli lx/shell_checked_commands.ml lx/shell_checked_commands.mli lx/kernel_runtime_logging.ml lx/kernel_runtime_logging.mli lx/kernel_clone_provider.ml lx/kernel_clone_provider.mli lx/kernel_syscall_providers.ml lx/kernel_syscall_providers.mli lx/kernel_lifecycle_provider.ml lx/kernel_lifecycle_provider.mli lx/shell_script_simple.ml lx/shell_script_simple.mli lx/shell_script_redirection.ml lx/shell_script_redirection.mli lx/shell_script_substitution.ml lx/shell_script_substitution.mli lx/shell_script_fields.ml lx/shell_script_fields.mli lx/shell_script.ml lx/shell_script.mli lx/kernel_syscall_support.ml lx/kernel_syscall_support.mli lx/kernel_syscall_dispatch.ml lx/kernel_syscall_dispatch.mli lx/kernel_creation_provider.ml lx/kernel_creation_provider.mli lx/kernel_object_provider.ml lx/kernel_object_provider.mli lx/shell_mutation_provider.ml lx/shell_mutation_provider.mli lx/kernel_network_provider.ml lx/kernel_network_provider.mli lx/shell_command_tools.ml lx/shell_command_tools.mli lx/shell_state_builtins.ml lx/shell_state_builtins.mli lx/kernel_high_provider.ml lx/kernel_high_provider.mli lx/shell_external_provider.ml lx/shell_external_provider.mli lx/textutil.ml lx/pinbox.ml lx/shell_path_provider.ml lx/shell_path_provider.mli lx/kernel_memory_provider.ml lx/kernel_memory_provider.mli lx/vfs_root_runtime.mli lx/vfs_root_runtime.ml lx/vfs.ml lx/pinbox_transport_runtime.ml lx/pinbox_transport_runtime.mli lx/kernel_network_storage.ml lx/kernel_network_storage.mli lx/search_public_root.mli lx/search_public_root.ml lx/search.ml lx/shell_scope_provider.ml lx/shell_scope_provider.mli lx/search_output_runtime.ml lx/search_output_runtime.mli lx/workspace.ml lx/workspace_root_runtime.ml lx/workspace_root_runtime.mli lx/kernel_process_access.ml lx/kernel_process_access.mli lx/shell_expand_runtime.ml lx/shell_expand_runtime.mli lx/kernel_public_object.ml lx/kernel_public_object.mli lx/boot_layout_runtime.ml lx/boot_layout_runtime.mli lx/textutil_timestamp.ml lx/textutil_timestamp.mli lx/textutil_frontend_catalog.ml lx/textutil_frontend_catalog.mli lx/pinbox_bid_runtime.ml lx/pinbox_bid_runtime.mli lx/shell_runtime_top.ml lx/shell_runtime_top.mli lx/regex.ml lx/regex_root_runtime.mli lx/vfs_path_runtime.ml lx/vfs_path_runtime.mli lx/shell_runtime_scope.ml lx/shell_runtime_scope.mli lx/findx.ml lx/search_root_runtime.ml lx/search_root_runtime.mli lx/kernel_descriptor_native.ml lx/kernel_descriptor_native.mli lx/pinbox_hunks_native.ml lx/pinbox_hunks_native.mli lx/kernel_ready_native.ml lx/kernel_ready_native.mli lx/workspace_public_runtime.ml lx/workspace_public_runtime.mli lx/elf_layout.ml lx/elf_layout.mli lx/textutil_core_native.ml lx/textutil_core_native.mli lx/find_expression_native.ml lx/find_expression_native.mli lx/guest.ml lx/guest_public_runtime.ml lx/guest_public_runtime.mli lx/tar.ml lx/tar.mli lx/search_options_runtime.ml lx/search_options_runtime.mli lx/vfs_projection.ml lx/vfs_projection.mli lx/search_select_native.ml lx/search_select_native.mli lx/cmd.ml lx/cmd_root_runtime.ml lx/cmd_root_runtime.mli lx/shell_channel_native.ml lx/shell_channel_native.mli lx/kernel_initial_state.ml lx/kernel_initial_state.mli lx/guest_layout.ml lx/guest_layout.mli lx/tty.ml lx/tty_root_runtime.ml lx/tty_root_runtime.mli lx/stubs.ml lx/stubs.mli lx/shell_command_envelope_native.ml lx/shell_command_envelope_native.mli lx/tar_fields_native.ml lx/tar_fields_native.mli lx/kernel_proc_layout.ml lx/kernel_proc_layout.mli lx/mem.ml lx/mem.mli lx/kernel_socket_runtime.ml lx/kernel_socket_runtime.mli lx/shell_compat_arguments_native.ml lx/shell_compat_arguments_native.mli lx/shell_io.ml lx/shell_io.mli lx/shell_lexical_native.ml lx/shell_lexical_native.mli lx/stubs_formatting.ml lx/stubs_formatting.mli lx/glob.ml lx/glob.mli lx/kernel_objects.ml lx/kernel_objects.mli lx/net.ml lx/net.mli lx/kernel_abi_runtime.ml lx/kernel_abi_runtime.mli lx/blk.ml lx/blk.mli lx/vfs_storage.ml lx/vfs_storage.mli lx/shell_fields_native.ml lx/shell_fields_native.mli lx/allocator_policy.ml lx/allocator_policy.mli lx/uint63.ml lx/shell_parser.ml lx/shell_parser.mli lx/shell_words.ml lx/shell_words.mli lx/shell_scan.ml lx/shell_scan.mli lx/shell_glob.ml lx/shell_glob.mli lx/shell_encode.ml lx/shell_encode.mli lx/shell_lexer.ml lx/shell_lexer.mli lx/shell_arith.ml lx/shell_arith.mli lx/shell_expand.ml lx/shell_expand.mli lx/shell_fields.ml lx/shell_fields.mli lx/shell_output.ml lx/shell_output.mli lx/shell_output_native.ml lx/shell_output_native.mli lx/shell_command.ml lx/shell_command.mli lx/shell_state.ml lx/shell_state.mli lx/kernel_policy.ml lx/kernel_policy.mli lx/kernel_syscall.ml lx/kernel_syscall.mli lx/kernel_abi.ml lx/kernel_abi.mli lx/kernel_signal.ml lx/kernel_signal.mli lx/kernel_socket.ml lx/kernel_socket.mli lx/kernel_io.ml lx/kernel_io.mli lx/kernel_transport.ml lx/kernel_transport.mli lx/kernel_vector.ml lx/kernel_vector.mli lx/kernel_mapping.ml lx/kernel_mapping.mli lx/kernel_space_policy.ml lx/kernel_space_policy.mli lx/kernel_memory.ml lx/kernel_memory.mli lx/kernel_image.ml lx/kernel_image.mli lx/kernel_process.ml lx/kernel_process.mli lx/kernel_descriptor.ml lx/kernel_descriptor.mli lx/kernel_lifecycle.ml lx/kernel_lifecycle.mli lx/kernel_clone.ml lx/kernel_clone.mli lx/sed_policy.ml lx/sed_policy.mli lx/textutil_core.ml lx/textutil_core.mli lx/textutil_sort.ml lx/textutil_sort.mli lx/textutil_sort_native.ml lx/textutil_sort_native.mli lx/kernel_exec.ml lx/kernel_exec.mli lx/shell_predicates.ml lx/shell_predicates.mli lx/shell_predicates_native.ml lx/shell_predicates_native.mli lx/textutil_diff.ml lx/textutil_diff.mli lx/textutil_diff_format.ml lx/textutil_diff_format.mli lx/shell_execution.ml lx/shell_execution.mli lx/textutil_date.ml lx/textutil_date.mli lx/textutil_date_native.ml lx/textutil_date_native.mli lx/search_match.ml lx/search_match.mli lx/search_match_native.ml lx/search_match_native.mli lx/kernel_filesystem.ml lx/kernel_filesystem.mli lx/pinbox_json.ml lx/pinbox_json.mli lx/pinbox_json_native.ml lx/pinbox_json_native.mli lx/search_output.ml lx/search_output.mli lx/textutil_seq.ml lx/textutil_seq.mli lx/search_select.ml lx/search_select.mli lx/pinbox_config.ml lx/pinbox_config.mli lx/soma_nat.ml $(wildcard *.ml lx/*.ml lx/*.c) lx/textutil_mktemp.ml lx/textutil_mktemp.mli lx/textutil_checksum.ml lx/textutil_checksum.mli lx/search_options.ml lx/search_options.mli lx/find_format.ml lx/find_format.mli lx/find_format_native.ml lx/find_format_native.mli lx/search_walk.ml lx/search_walk.mli lx/find_expression.ml lx/find_expression.mli lx/tty_screen.ml lx/tty_screen.mli lx/pinbox_protocol.ml lx/pinbox_protocol.mli lx/kernel_network.ml lx/kernel_network.mli lx/regex_parser.ml lx/regex_parser.mli lx/regex_parser_group.ml lx/regex_parser_group.mli lx/pinbox_archive.ml lx/pinbox_archive.mli lx/find_predicate.ml lx/find_predicate.mli lx/find_predicate_factory.ml lx/find_predicate_factory.mli lx/tty_stream.ml lx/tty_stream.mli lx/tty_stream_native.ml lx/tty_stream_native.mli lx/pinbox_bid.ml lx/pinbox_bid.mli lx/textutil_diff_command.ml lx/textutil_diff_command.mli lx/shell_redirection.ml lx/shell_redirection.mli lx/tty_policy.ml lx/tty_policy.mli lx/find_traversal.ml lx/find_traversal.mli lx/find_traversal_factory.ml lx/find_traversal_factory.mli lx/boot_policy.ml lx/boot_policy.mli lx/pinbox_command.ml lx/pinbox_command.mli lx/textutil_sort_command.ml lx/textutil_sort_command.mli lx/textutil_sort_command_native.ml lx/textutil_sort_command_native.mli lx/pinbox_wait.ml lx/pinbox_wait.mli lx/boot_setup.ml lx/boot_setup.mli lx/boot_run.ml lx/boot_run.mli lx/pinbox_hunks.ml lx/pinbox_hunks.mli lx/textutil_stream_command.ml lx/textutil_stream_command.mli lx/textutil_stream_command_native.ml lx/textutil_stream_command_native.mli lx/sed_runtime.ml lx/sed_runtime.mli lx/sed_native.ml lx/sed_native.mli lx/pinbox_walk.ml lx/pinbox_walk.mli lx/find_xargs.ml lx/find_xargs.mli lx/find_action.ml lx/find_action.mli lx/find_action_native.ml lx/find_action_native.mli lx/kernel_events.ml lx/kernel_events.mli lx/boot_network.ml lx/boot_network.mli lx/search_command.ml lx/search_command.mli lx/search_command_native.ml lx/search_command_native.mli lx/find_command.ml lx/find_command.mli lx/find_command_native.ml lx/find_command_native.mli lx/textutil_transform_command.ml lx/textutil_transform_command.mli lx/cmd_getopt.ml lx/cmd_getopt.mli lx/cmd_getopt_native.ml lx/cmd_getopt_native.mli lx/kernel_program.ml lx/kernel_program.mli lx/shell_patch.ml lx/shell_patch.mli lx/shell_simple.ml lx/shell_simple.mli lx/shell_launch.ml lx/shell_launch.mli lx/shell_launch_native.ml lx/shell_launch_native.mli lx/boot_layout.ml lx/boot_layout.mli lx/boot_jj.ml lx/boot_jj.mli lx/boot_screen.ml lx/boot_screen.mli lx/boot_screen_native.ml lx/boot_screen_native.mli lx/vfs_path.ml lx/vfs_path.mli lx/vfs_content.ml lx/vfs_content.mli lx/stubs_policy.ml lx/stubs_policy.mli lx/stubs_policy_native.ml lx/stubs_policy_native.mli lx/cmd_path.ml lx/cmd_path.mli lx/cmd_path_factory.ml lx/cmd_path_factory.mli lx/cmd_helpers.ml lx/cmd_helpers.mli lx/workspace_protocol.ml lx/workspace_protocol.mli lx/workspace_apply.ml lx/workspace_apply.mli lx/kernel_runtime.ml lx/kernel_runtime.mli lx/shell_transfer.ml lx/shell_transfer.mli lx/elf_segments.ml lx/elf_segments.mli lx/elf_stack.ml lx/elf_stack.mli lx/elf_header.ml lx/elf_header.mli lx/elf_load.ml lx/elf_load.mli lx/tar_fields.ml lx/tar_fields.mli lx/tar_load.ml lx/tar_load.mli lx/guest_memory.ml lx/guest_memory.mli lx/guest_abi.ml lx/guest_abi.mli lx/guest_abi_bindings.ml lx/guest_abi_bindings.mli lx/kernel_wait.ml lx/kernel_wait.mli lx/kernel_signal_calls.ml lx/kernel_signal_calls.mli lx/shell_read.ml lx/shell_read.mli lx/shell_read_native.ml lx/shell_read_native.mli lx/workspace_snapshot.ml lx/workspace_snapshot.mli lx/kernel_system.ml lx/kernel_system.mli lx/blk_policy.ml lx/blk_policy.mli lx/pinbox_persistence.ml lx/pinbox_persistence.mli lx/mem_runtime.ml lx/mem_runtime.mli lx/workspace_exchange.ml lx/workspace_exchange.mli lx/workspace_control.ml lx/workspace_control.mli lx/kernel_process_calls.ml lx/kernel_process_calls.mli lx/kernel_ready.ml lx/kernel_ready.mli lx/kernel_high_init.ml lx/kernel_high_init.mli lx/pinbox_frontend.ml lx/pinbox_frontend.mli lx/kernel_sysio.ml lx/kernel_sysio.mli lx/shell_paths.ml lx/shell_paths.mli lx/textutil_options.ml lx/textutil_options.mli lx/regex_api.ml lx/regex_api.mli lx/glob_api.ml lx/glob_api.mli lx/shell_stat.ml lx/shell_stat.mli lx/shell_compgen.ml lx/shell_compgen.mli lx/shell_links.ml lx/shell_links.mli lx/shell_mutation.ml lx/shell_mutation.mli lx/shell_file.ml lx/shell_file.mli lx/shell_runtime.ml lx/shell_runtime.mli lx/shell_ls.ml lx/shell_ls.mli lx/shell_chmod.ml lx/shell_chmod.mli lx/shell_utilities.ml lx/shell_utilities.mli lx/shell_git.ml lx/shell_git.mli lx/shell_heredoc.ml lx/shell_heredoc.mli lx/kernel_envelope.ml lx/kernel_envelope.mli lx/shell_permissions.ml lx/shell_permissions.mli lx/shell_channel.ml lx/shell_channel.mli lx/shell_lookup.ml lx/shell_lookup.mli lx/shell_path_io.ml lx/shell_path_io.mli lx/shell_clock.ml lx/shell_clock.mli lx/shell_checks.ml lx/shell_checks.mli lx/shell_scanner_api.ml lx/shell_scanner_api.mli lx/shell_lexical.ml lx/shell_lexical.mli lx/kernel_creation.ml lx/kernel_creation.mli lx/kernel_flow.ml lx/kernel_flow.mli lx/kernel_flow_runtime.ml lx/kernel_flow_runtime.mli lx/kernel_object_io.ml lx/kernel_object_io.mli lx/shell_scope.ml lx/shell_scope.mli lx/shell_lines.ml lx/shell_lines.mli lx/vfs_creation.ml lx/vfs_creation.mli lx/shell_command_envelope.ml lx/shell_command_envelope.mli lx/boot_arguments.ml lx/boot_arguments.mli lx/shell_api.ml lx/shell_api.mli lx/textutil_frontend.ml lx/textutil_frontend.mli lx/kernel_small.ml lx/kernel_small.mli lx/shell_interpreter.ml lx/shell_interpreter.mli lx/shell_catalog.ml lx/shell_catalog.mli lx/shell_compat_arguments.ml lx/shell_compat_arguments.mli | soma-allocator soma-shell soma-kernel lx/search_walk_runtime.ml lx/search_walk_runtime.mli
	python3 ../soma/generate-allocator.py --prepare-build
	$(OPAM_EXEC) dune build --root . --profile release ./dist/agent.hvt
	test -f dist/agent.hvt

# the dummy shell's cases (lx/test/*.sh), run on the host
test: lx/shell_mutual_entry.ml lx/shell_mutual_entry.mli lx/kernel_image_logging.ml lx/kernel_image_logging.mli lx/shell_script_entry.ml lx/shell_script_entry.mli lx/kernel_exec_elf.ml lx/kernel_exec_elf.mli lx/kernel_machine_provider.ml lx/kernel_machine_provider.mli lx/kernel_wait_root.ml lx/kernel_wait_root.mli lx/kernel_shared_maps.ml lx/kernel_shared_maps.mli lx/kernel_descriptor_api.ml lx/kernel_descriptor_api.mli lx/kernel_runtime_slots.ml lx/kernel_runtime_slots.mli lx/shell_text_provider.ml lx/shell_text_provider.mli lx/shell_command_envelope_provider.ml lx/shell_command_envelope_provider.mli lx/kernel_program_provider.ml lx/kernel_program_provider.mli lx/kernel_flow_provider.ml lx/kernel_flow_provider.mli lx/shell_lookup_provider.ml lx/shell_lookup_provider.mli lx/kernel_process_live.ml lx/kernel_process_live.mli lx/shell_public_providers.ml lx/shell_public_providers.mli lx/kernel_network_effects.ml lx/kernel_network_effects.mli lx/kernel_io_effect_provider.ml lx/kernel_io_effect_provider.mli lx/kernel_event_providers.ml lx/kernel_event_providers.mli lx/kernel_transport_provider.ml lx/kernel_transport_provider.mli lx/shell_patch_provider.ml lx/shell_patch_provider.mli lx/kernel_service_provider.ml lx/kernel_service_provider.mli lx/shell_vfs_commands.ml lx/shell_vfs_commands.mli lx/kernel_file_providers.ml lx/kernel_file_providers.mli lx/kernel_descriptor_provider.ml lx/kernel_descriptor_provider.mli lx/kernel_exec_provider.ml lx/kernel_exec_provider.mli lx/kernel_signal_provider.ml lx/kernel_signal_provider.mli lx/kernel_runtime_provider.ml lx/kernel_runtime_provider.mli lx/kernel_mapping_provider.ml lx/kernel_mapping_provider.mli lx/kernel_image_provider.ml lx/kernel_image_provider.mli lx/shell_scanner_provider.ml lx/shell_scanner_provider.mli lx/kernel_program_storage.ml lx/kernel_program_storage.mli lx/shell_inspection_provider.ml lx/shell_inspection_provider.mli lx/shell_launch_provider.ml lx/shell_launch_provider.mli lx/shell_checked_commands.ml lx/shell_checked_commands.mli lx/kernel_runtime_logging.ml lx/kernel_runtime_logging.mli lx/kernel_clone_provider.ml lx/kernel_clone_provider.mli lx/kernel_syscall_providers.ml lx/kernel_syscall_providers.mli lx/kernel_lifecycle_provider.ml lx/kernel_lifecycle_provider.mli lx/shell_script_simple.ml lx/shell_script_simple.mli lx/shell_script_redirection.ml lx/shell_script_redirection.mli lx/shell_script_substitution.ml lx/shell_script_substitution.mli lx/shell_script_fields.ml lx/shell_script_fields.mli lx/shell_script.ml lx/shell_script.mli lx/kernel_syscall_support.ml lx/kernel_syscall_support.mli lx/kernel_syscall_dispatch.ml lx/kernel_syscall_dispatch.mli lx/kernel_creation_provider.ml lx/kernel_creation_provider.mli lx/kernel_object_provider.ml lx/kernel_object_provider.mli lx/shell_mutation_provider.ml lx/shell_mutation_provider.mli lx/kernel_network_provider.ml lx/kernel_network_provider.mli lx/shell_command_tools.ml lx/shell_command_tools.mli lx/shell_state_builtins.ml lx/shell_state_builtins.mli lx/kernel_high_provider.ml lx/kernel_high_provider.mli lx/shell_external_provider.ml lx/shell_external_provider.mli lx/textutil.ml lx/pinbox.ml lx/shell_path_provider.ml lx/shell_path_provider.mli lx/kernel_memory_provider.ml lx/kernel_memory_provider.mli lx/vfs_root_runtime.mli lx/vfs_root_runtime.ml lx/vfs.ml lx/pinbox_transport_runtime.ml lx/pinbox_transport_runtime.mli lx/kernel_network_storage.ml lx/kernel_network_storage.mli lx/search_public_root.mli lx/search_public_root.ml lx/search.ml lx/shell_scope_provider.ml lx/shell_scope_provider.mli lx/search_output_runtime.ml lx/search_output_runtime.mli lx/workspace.ml lx/workspace_root_runtime.ml lx/workspace_root_runtime.mli lx/kernel_process_access.ml lx/kernel_process_access.mli lx/shell_expand_runtime.ml lx/shell_expand_runtime.mli lx/kernel_public_object.ml lx/kernel_public_object.mli lx/boot_layout_runtime.ml lx/boot_layout_runtime.mli lx/textutil_timestamp.ml lx/textutil_timestamp.mli lx/textutil_frontend_catalog.ml lx/textutil_frontend_catalog.mli lx/pinbox_bid_runtime.ml lx/pinbox_bid_runtime.mli lx/shell_runtime_top.ml lx/shell_runtime_top.mli lx/regex.ml lx/regex_root_runtime.mli lx/vfs_path_runtime.ml lx/vfs_path_runtime.mli lx/shell_runtime_scope.ml lx/shell_runtime_scope.mli lx/findx.ml lx/search_root_runtime.ml lx/search_root_runtime.mli lx/kernel_descriptor_native.ml lx/kernel_descriptor_native.mli lx/pinbox_hunks_native.ml lx/pinbox_hunks_native.mli lx/kernel_ready_native.ml lx/kernel_ready_native.mli lx/workspace_public_runtime.ml lx/workspace_public_runtime.mli lx/elf_layout.ml lx/elf_layout.mli lx/textutil_core_native.ml lx/textutil_core_native.mli lx/find_expression_native.ml lx/find_expression_native.mli lx/guest.ml lx/guest_public_runtime.ml lx/guest_public_runtime.mli lx/tar.ml lx/tar.mli lx/search_options_runtime.ml lx/search_options_runtime.mli lx/vfs_projection.ml lx/vfs_projection.mli lx/search_select_native.ml lx/search_select_native.mli lx/cmd.ml lx/cmd_root_runtime.ml lx/cmd_root_runtime.mli lx/shell_channel_native.ml lx/shell_channel_native.mli lx/kernel_initial_state.ml lx/kernel_initial_state.mli lx/guest_layout.ml lx/guest_layout.mli lx/tty.ml lx/tty_root_runtime.ml lx/tty_root_runtime.mli lx/stubs.ml lx/stubs.mli lx/shell_command_envelope_native.ml lx/shell_command_envelope_native.mli lx/tar_fields_native.ml lx/tar_fields_native.mli lx/kernel_proc_layout.ml lx/kernel_proc_layout.mli lx/mem.ml lx/mem.mli lx/kernel_socket_runtime.ml lx/kernel_socket_runtime.mli lx/shell_compat_arguments_native.ml lx/shell_compat_arguments_native.mli lx/shell_io.ml lx/shell_io.mli lx/shell_lexical_native.ml lx/shell_lexical_native.mli lx/stubs_formatting.ml lx/stubs_formatting.mli lx/glob.ml lx/glob.mli lx/kernel_objects.ml lx/kernel_objects.mli lx/net.ml lx/net.mli lx/kernel_abi_runtime.ml lx/kernel_abi_runtime.mli lx/blk.ml lx/blk.mli lx/vfs_storage.ml lx/vfs_storage.mli lx/shell_fields_native.ml lx/shell_fields_native.mli lx/allocator_policy.ml lx/allocator_policy.mli lx/shell_parser.ml lx/shell_parser.mli lx/shell_words.ml lx/shell_words.mli lx/shell_scan.ml lx/shell_scan.mli lx/shell_glob.ml lx/shell_glob.mli lx/shell_encode.ml lx/shell_encode.mli lx/shell_lexer.ml lx/shell_lexer.mli lx/shell_arith.ml lx/shell_arith.mli lx/shell_expand.ml lx/shell_expand.mli lx/shell_fields.ml lx/shell_fields.mli lx/shell_output.ml lx/shell_output.mli lx/shell_output_native.ml lx/shell_output_native.mli lx/shell_command.ml lx/shell_command.mli lx/shell_state.ml lx/shell_state.mli lx/kernel_policy.ml lx/kernel_policy.mli lx/kernel_syscall.ml lx/kernel_syscall.mli lx/kernel_abi.ml lx/kernel_abi.mli lx/kernel_signal.ml lx/kernel_signal.mli lx/kernel_socket.ml lx/kernel_socket.mli lx/kernel_io.ml lx/kernel_io.mli lx/kernel_transport.ml lx/kernel_transport.mli lx/kernel_vector.ml lx/kernel_vector.mli lx/kernel_mapping.ml lx/kernel_mapping.mli lx/kernel_space_policy.ml lx/kernel_space_policy.mli lx/kernel_memory.ml lx/kernel_memory.mli lx/kernel_image.ml lx/kernel_image.mli lx/kernel_process.ml lx/kernel_process.mli lx/kernel_descriptor.ml lx/kernel_descriptor.mli lx/kernel_lifecycle.ml lx/kernel_lifecycle.mli lx/kernel_clone.ml lx/kernel_clone.mli lx/sed_policy.ml lx/sed_policy.mli lx/textutil_core.ml lx/textutil_core.mli lx/textutil_sort.ml lx/textutil_sort.mli lx/textutil_sort_native.ml lx/textutil_sort_native.mli lx/kernel_exec.ml lx/kernel_exec.mli lx/shell_predicates.ml lx/shell_predicates.mli lx/shell_predicates_native.ml lx/shell_predicates_native.mli lx/textutil_diff.ml lx/textutil_diff.mli lx/textutil_diff_format.ml lx/textutil_diff_format.mli lx/shell_execution.ml lx/shell_execution.mli lx/textutil_date.ml lx/textutil_date.mli lx/textutil_date_native.ml lx/textutil_date_native.mli lx/search_match.ml lx/search_match.mli lx/search_match_native.ml lx/search_match_native.mli lx/kernel_filesystem.ml lx/kernel_filesystem.mli lx/pinbox_json.ml lx/pinbox_json.mli lx/pinbox_json_native.ml lx/pinbox_json_native.mli lx/search_output.ml lx/search_output.mli lx/textutil_seq.ml lx/textutil_seq.mli lx/search_select.ml lx/search_select.mli lx/pinbox_config.ml lx/pinbox_config.mli lx/soma_nat.ml lx/uint63.ml lx/textutil_mktemp.ml lx/textutil_mktemp.mli lx/textutil_checksum.ml lx/textutil_checksum.mli lx/search_options.ml lx/search_options.mli lx/find_format.ml lx/find_format.mli lx/find_format_native.ml lx/find_format_native.mli lx/search_walk.ml lx/search_walk.mli lx/find_expression.ml lx/find_expression.mli lx/tty_screen.ml lx/tty_screen.mli lx/pinbox_protocol.ml lx/pinbox_protocol.mli lx/kernel_network.ml lx/kernel_network.mli lx/regex_parser.ml lx/regex_parser.mli lx/regex_parser_group.ml lx/regex_parser_group.mli lx/pinbox_archive.ml lx/pinbox_archive.mli lx/find_predicate.ml lx/find_predicate.mli lx/find_predicate_factory.ml lx/find_predicate_factory.mli lx/tty_stream.ml lx/tty_stream.mli lx/tty_stream_native.ml lx/tty_stream_native.mli lx/pinbox_bid.ml lx/pinbox_bid.mli lx/textutil_diff_command.ml lx/textutil_diff_command.mli lx/shell_redirection.ml lx/shell_redirection.mli lx/tty_policy.ml lx/tty_policy.mli lx/find_traversal.ml lx/find_traversal.mli lx/find_traversal_factory.ml lx/find_traversal_factory.mli lx/boot_policy.ml lx/boot_policy.mli lx/pinbox_command.ml lx/pinbox_command.mli lx/textutil_sort_command.ml lx/textutil_sort_command.mli lx/textutil_sort_command_native.ml lx/textutil_sort_command_native.mli lx/pinbox_wait.ml lx/pinbox_wait.mli lx/boot_setup.ml lx/boot_setup.mli lx/boot_run.ml lx/boot_run.mli lx/pinbox_hunks.ml lx/pinbox_hunks.mli lx/textutil_stream_command.ml lx/textutil_stream_command.mli lx/textutil_stream_command_native.ml lx/textutil_stream_command_native.mli lx/sed_runtime.ml lx/sed_runtime.mli lx/sed_native.ml lx/sed_native.mli lx/pinbox_walk.ml lx/pinbox_walk.mli lx/find_xargs.ml lx/find_xargs.mli lx/find_action.ml lx/find_action.mli lx/find_action_native.ml lx/find_action_native.mli lx/kernel_events.ml lx/kernel_events.mli lx/boot_network.ml lx/boot_network.mli lx/search_command.ml lx/search_command.mli lx/search_command_native.ml lx/search_command_native.mli lx/find_command.ml lx/find_command.mli lx/find_command_native.ml lx/find_command_native.mli lx/textutil_transform_command.ml lx/textutil_transform_command.mli lx/cmd_getopt.ml lx/cmd_getopt.mli lx/cmd_getopt_native.ml lx/cmd_getopt_native.mli lx/kernel_program.ml lx/kernel_program.mli lx/shell_patch.ml lx/shell_patch.mli lx/shell_simple.ml lx/shell_simple.mli lx/shell_launch.ml lx/shell_launch.mli lx/shell_launch_native.ml lx/shell_launch_native.mli lx/boot_layout.ml lx/boot_layout.mli lx/boot_jj.ml lx/boot_jj.mli lx/boot_screen.ml lx/boot_screen.mli lx/boot_screen_native.ml lx/boot_screen_native.mli lx/vfs_path.ml lx/vfs_path.mli lx/vfs_content.ml lx/vfs_content.mli lx/stubs_policy.ml lx/stubs_policy.mli lx/stubs_policy_native.ml lx/stubs_policy_native.mli lx/cmd_path.ml lx/cmd_path.mli lx/cmd_path_factory.ml lx/cmd_path_factory.mli lx/cmd_helpers.ml lx/cmd_helpers.mli lx/workspace_protocol.ml lx/workspace_protocol.mli lx/workspace_apply.ml lx/workspace_apply.mli lx/kernel_runtime.ml lx/kernel_runtime.mli lx/shell_transfer.ml lx/shell_transfer.mli lx/elf_segments.ml lx/elf_segments.mli lx/elf_stack.ml lx/elf_stack.mli lx/elf_header.ml lx/elf_header.mli lx/elf_load.ml lx/elf_load.mli lx/tar_fields.ml lx/tar_fields.mli lx/tar_load.ml lx/tar_load.mli lx/guest_memory.ml lx/guest_memory.mli lx/guest_abi.ml lx/guest_abi.mli lx/guest_abi_bindings.ml lx/guest_abi_bindings.mli lx/kernel_wait.ml lx/kernel_wait.mli lx/kernel_signal_calls.ml lx/kernel_signal_calls.mli lx/shell_read.ml lx/shell_read.mli lx/shell_read_native.ml lx/shell_read_native.mli lx/workspace_snapshot.ml lx/workspace_snapshot.mli lx/kernel_system.ml lx/kernel_system.mli lx/blk_policy.ml lx/blk_policy.mli lx/pinbox_persistence.ml lx/pinbox_persistence.mli lx/mem_runtime.ml lx/mem_runtime.mli lx/workspace_exchange.ml lx/workspace_exchange.mli lx/workspace_control.ml lx/workspace_control.mli lx/kernel_process_calls.ml lx/kernel_process_calls.mli lx/kernel_ready.ml lx/kernel_ready.mli lx/kernel_high_init.ml lx/kernel_high_init.mli lx/pinbox_frontend.ml lx/pinbox_frontend.mli lx/kernel_sysio.ml lx/kernel_sysio.mli lx/shell_paths.ml lx/shell_paths.mli lx/textutil_options.ml lx/textutil_options.mli lx/regex_api.ml lx/regex_api.mli lx/glob_api.ml lx/glob_api.mli lx/shell_stat.ml lx/shell_stat.mli lx/shell_compgen.ml lx/shell_compgen.mli lx/shell_links.ml lx/shell_links.mli lx/shell_mutation.ml lx/shell_mutation.mli lx/shell_file.ml lx/shell_file.mli lx/shell_runtime.ml lx/shell_runtime.mli lx/shell_ls.ml lx/shell_ls.mli lx/shell_chmod.ml lx/shell_chmod.mli lx/shell_utilities.ml lx/shell_utilities.mli lx/shell_git.ml lx/shell_git.mli lx/shell_heredoc.ml lx/shell_heredoc.mli lx/kernel_envelope.ml lx/kernel_envelope.mli lx/shell_permissions.ml lx/shell_permissions.mli lx/shell_channel.ml lx/shell_channel.mli lx/shell_lookup.ml lx/shell_lookup.mli lx/shell_path_io.ml lx/shell_path_io.mli lx/shell_clock.ml lx/shell_clock.mli lx/shell_checks.ml lx/shell_checks.mli lx/shell_scanner_api.ml lx/shell_scanner_api.mli lx/shell_lexical.ml lx/shell_lexical.mli lx/kernel_creation.ml lx/kernel_creation.mli lx/kernel_flow.ml lx/kernel_flow.mli lx/kernel_flow_runtime.ml lx/kernel_flow_runtime.mli lx/kernel_object_io.ml lx/kernel_object_io.mli lx/shell_scope.ml lx/shell_scope.mli lx/shell_lines.ml lx/shell_lines.mli lx/vfs_creation.ml lx/vfs_creation.mli lx/shell_command_envelope.ml lx/shell_command_envelope.mli lx/boot_arguments.ml lx/boot_arguments.mli lx/shell_api.ml lx/shell_api.mli lx/textutil_frontend.ml lx/textutil_frontend.mli lx/kernel_small.ml lx/kernel_small.mli lx/shell_interpreter.ml lx/shell_interpreter.mli lx/shell_catalog.ml lx/shell_catalog.mli lx/shell_compat_arguments.ml lx/shell_compat_arguments.mli lx/search_walk_runtime.ml lx/search_walk_runtime.mli
	python3 ../soma/generate-allocator.py --module shell_compat_arguments
	python3 ../soma/generate-allocator.py --module kernel_small
	python3 ../soma/generate-allocator.py --module shell_interpreter
	python3 ../soma/generate-allocator.py --module textutil_frontend
	python3 ../soma/generate-allocator.py --module textutil_frontend_catalog
	python3 ../soma/generate-allocator.py --module shell_api
	python3 ../soma/generate-allocator.py --module boot_arguments
	python3 ../soma/generate-allocator.py --module shell_command_envelope
	python3 ../soma/generate-allocator.py --module vfs_creation
	python3 ../soma/generate-allocator.py --module shell_scope
	python3 ../soma/generate-allocator.py --module shell_lines
	python3 ../soma/generate-allocator.py --module kernel_object_io
	python3 ../soma/generate-allocator.py --module kernel_creation
	python3 ../soma/generate-allocator.py --module kernel_flow
	python3 ../soma/generate-allocator.py --module kernel_flow_runtime
	python3 ../soma/generate-allocator.py --module shell_lexical
	python3 ../soma/generate-allocator.py --module shell_lexical_native
	python3 ../soma/generate-allocator.py --module shell_scanner_api
	python3 ../soma/generate-allocator.py --module shell_checks
	python3 ../soma/generate-allocator.py --module shell_clock
	python3 ../soma/generate-allocator.py --module shell_permissions
	python3 ../soma/generate-allocator.py --module shell_channel
	python3 ../soma/generate-allocator.py --module shell_lookup
	python3 ../soma/generate-allocator.py --module shell_path_io
	python3 ../soma/generate-allocator.py --module shell_heredoc
	python3 ../soma/generate-allocator.py --module kernel_envelope
	python3 ../soma/generate-allocator.py --module shell_utilities
	python3 ../soma/generate-allocator.py --module shell_git
	python3 ../soma/generate-allocator.py --module shell_file
	python3 ../soma/generate-allocator.py --module shell_runtime
	python3 ../soma/generate-allocator.py --module shell_runtime_scope
	python3 ../soma/generate-allocator.py --module shell_ls
	python3 ../soma/generate-allocator.py --module shell_chmod
	python3 ../soma/generate-allocator.py --module shell_mutation
	python3 ../soma/generate-allocator.py --module shell_links
	python3 ../soma/generate-allocator.py --module regex_api
	python3 ../soma/generate-allocator.py --module glob_api
	python3 ../soma/generate-allocator.py --module shell_stat
	python3 ../soma/generate-allocator.py --module shell_compgen
	python3 ../soma/generate-allocator.py
	python3 ../soma/generate-allocator.py --module mem_runtime
	python3 ../soma/generate-allocator.py --module mem_public_types
	python3 ../soma/generate-allocator.py --module mem_public
	python3 ../soma/generate-allocator.py --module workspace_exchange
	python3 ../soma/generate-allocator.py --module workspace_control
	python3 ../soma/generate-allocator.py --module workspace_public_runtime
	python3 ../soma/generate-allocator.py --module kernel_process_calls
	python3 ../soma/generate-allocator.py --module kernel_ready
	python3 ../soma/generate-allocator.py --module kernel_high_init
	python3 ../soma/generate-allocator.py --module pinbox_frontend
	python3 ../soma/generate-allocator.py --module kernel_sysio
	python3 ../soma/generate-allocator.py --module shell_paths
	python3 ../soma/generate-allocator.py --module textutil_options
	python3 ../soma/generate-allocator.py --module shell_parser
	python3 ../soma/generate-allocator.py --module shell_words
	python3 ../soma/generate-allocator.py --module shell_scan
	python3 ../soma/generate-allocator.py --module shell_glob
	python3 ../soma/generate-allocator.py --module shell_encode
	python3 ../soma/generate-allocator.py --module shell_lexer
	python3 ../soma/generate-allocator.py --module shell_arith
	python3 ../soma/generate-allocator.py --module shell_expand
	python3 ../soma/generate-allocator.py --module shell_fields
	python3 ../soma/generate-allocator.py --module shell_fields_native
	python3 ../soma/generate-allocator.py --module shell_output
	python3 ../soma/generate-allocator.py --module shell_command
	python3 ../soma/generate-allocator.py --module shell_state
	python3 ../soma/generate-allocator.py --module shell_execution
	python3 ../soma/generate-allocator.py --module textutil_date
	python3 ../soma/generate-allocator.py --module textutil_date_native
	python3 ../soma/generate-allocator.py --module search_match
	python3 ../soma/generate-allocator.py --module search_match_native
	python3 ../soma/generate-allocator.py --module search_output
	python3 ../soma/generate-allocator.py --module pinbox_json
	python3 ../soma/generate-allocator.py --module pinbox_json_native
	python3 ../soma/generate-allocator.py --module textutil_seq
	python3 ../soma/generate-allocator.py --module textutil_mktemp
	python3 ../soma/generate-allocator.py --module textutil_checksum
	python3 ../soma/generate-allocator.py --module search_options
	python3 ../soma/generate-allocator.py --module find_format
	python3 ../soma/generate-allocator.py --module find_format_native
	python3 ../soma/generate-allocator.py --module search_walk
	python3 ../soma/generate-allocator.py --module search_walk_runtime
	python3 ../soma/generate-allocator.py --module find_expression
	python3 ../soma/generate-allocator.py --module find_expression_native
	python3 ../soma/generate-allocator.py --module tty_screen
	python3 ../soma/generate-allocator.py --module pinbox_protocol
	python3 ../soma/generate-allocator.py --module pinbox_transport_runtime
	python3 ../soma/generate-allocator.py --module regex_parser
	python3 ../soma/generate-allocator.py --module regex_root_runtime
	python3 ../soma/generate-allocator.py --module regex_public_facade
	python3 ../soma/generate-allocator.py --module boot_policy
	python3 ../soma/generate-allocator.py --module pinbox_command
	python3 ../soma/generate-allocator.py --module textutil_sort_command
	python3 ../soma/generate-allocator.py --module textutil_sort_command_native
	python3 ../soma/generate-allocator.py --module pinbox_wait
	python3 ../soma/generate-allocator.py --module pinbox_archive
	python3 ../soma/generate-allocator.py --module find_predicate
	python3 ../soma/generate-allocator.py --module find_predicate_factory
	python3 ../soma/generate-allocator.py --module tty_stream
	python3 ../soma/generate-allocator.py --module tty_stream_native
	python3 ../soma/generate-allocator.py --module shell_redirection
	python3 ../soma/generate-allocator.py --module kernel_system
	python3 ../soma/generate-allocator.py --module blk_policy
	python3 ../soma/generate-allocator.py --module blk_public_types
	python3 ../soma/generate-allocator.py --module blk_public
	python3 ../soma/generate-allocator.py --module pinbox_persistence
	python3 ../soma/generate-allocator.py --module guest_memory
	python3 ../soma/generate-allocator.py --module kernel_wait
	python3 ../soma/generate-allocator.py --module kernel_signal_calls
	python3 ../soma/generate-allocator.py --module shell_read
	python3 ../soma/generate-allocator.py --module shell_read_native
	python3 ../soma/generate-allocator.py --module workspace_snapshot
	python3 ../soma/generate-allocator.py --module boot_layout
	python3 ../soma/generate-allocator.py --module boot_layout_runtime
	python3 ../soma/generate-allocator.py --module boot_jj
	python3 ../soma/generate-allocator.py --module boot_screen
	python3 ../soma/generate-allocator.py --module vfs_path
	python3 ../soma/generate-allocator.py --module vfs_path_runtime
	python3 ../soma/generate-allocator.py --module vfs_content
	python3 ../soma/generate-allocator.py --module vfs_root_runtime
	python3 ../soma/generate-allocator.py --module vfs_public_facade
	python3 ../soma/generate-allocator.py --module stubs_policy
	python3 ../soma/generate-allocator.py --module stubs_policy_native
	python3 ../soma/generate-allocator.py --module stubs_public_types
	python3 ../soma/generate-allocator.py --module stubs_public
	python3 ../soma/generate-allocator.py --module cmd_path
	python3 ../soma/generate-allocator.py --module cmd_path_factory
	python3 ../soma/generate-allocator.py --module cmd_helpers
	python3 ../soma/generate-allocator.py --module workspace_protocol
	python3 ../soma/generate-allocator.py --module workspace_apply
	python3 ../soma/generate-allocator.py --module workspace_root_runtime
	python3 ../soma/generate-allocator.py --module workspace_public_facade
	python3 ../soma/generate-allocator.py --module kernel_runtime
	python3 ../soma/generate-allocator.py --module elf_segments
	python3 ../soma/generate-allocator.py --module elf_stack
	python3 ../soma/generate-allocator.py --module elf_header
	python3 ../soma/generate-allocator.py --module elf_load
	python3 ../soma/generate-allocator.py --module shell_transfer
	python3 ../soma/generate-allocator.py --module tar_fields
	python3 ../soma/generate-allocator.py --module tar_load
	python3 ../soma/generate-allocator.py --module shell_patch
	python3 ../soma/generate-allocator.py --module shell_simple
	python3 ../soma/generate-allocator.py --module shell_launch
	python3 ../soma/generate-allocator.py --module shell_launch_native
	python3 ../soma/generate-allocator.py --module tty_policy
	python3 ../soma/generate-allocator.py --module tty_root_runtime
	python3 ../soma/generate-allocator.py --module tty_public_facade
	python3 ../soma/generate-allocator.py --module find_traversal
	python3 ../soma/generate-allocator.py --module pinbox_bid
	python3 ../soma/generate-allocator.py --module pinbox_bid_runtime
	python3 ../soma/generate-allocator.py --module textutil_diff_command
	python3 ../soma/generate-allocator.py --module search_select
	python3 ../soma/generate-allocator.py --module search_select_native
	python3 ../soma/generate-allocator.py --module pinbox_config
	python3 ../soma/generate-allocator.py --module shell_predicates
	python3 ../soma/generate-allocator.py --module shell_predicates_native
	python3 ../soma/generate-allocator.py --module sed_policy
	python3 ../soma/generate-allocator.py --module textutil_core
	python3 ../soma/generate-allocator.py --module textutil_sort
	python3 ../soma/generate-allocator.py --module textutil_sort_native
	python3 ../soma/generate-allocator.py --module textutil_diff
	python3 ../soma/generate-allocator.py --module textutil_diff_format
	python3 ../soma/generate-allocator.py --module textutil_timestamp
	python3 ../soma/generate-allocator.py --module textutil_public_types
	python3 ../soma/generate-allocator.py --module textutil_root_runtime
	python3 ../soma/generate-allocator.py --module kernel_policy
	python3 ../soma/generate-allocator.py --module kernel_syscall
	python3 ../soma/generate-allocator.py --module kernel_syscall_dispatch
	python3 ../soma/generate-allocator.py --module kernel_syscall_support
	python3 ../soma/generate-allocator.py --module kernel_syscall_providers
	python3 ../soma/generate-allocator.py --module kernel_shared_maps
	python3 ../soma/generate-allocator.py --module kernel_process_live
	python3 ../soma/generate-allocator.py --module kernel_event_providers
	python3 ../soma/generate-allocator.py --module kernel_file_providers
	python3 ../soma/generate-allocator.py --module kernel_abi
	python3 ../soma/generate-allocator.py --module kernel_abi_runtime
	python3 ../soma/generate-allocator.py --module kernel_signal
	python3 ../soma/generate-allocator.py --module kernel_socket
	python3 ../soma/generate-allocator.py --module kernel_socket_runtime
	python3 ../soma/generate-allocator.py --module kernel_io
	python3 ../soma/generate-allocator.py --module kernel_transport
	python3 ../soma/generate-allocator.py --module kernel_vector
	python3 ../soma/generate-allocator.py --module kernel_mapping
	python3 ../soma/generate-allocator.py --module kernel_space
	python3 ../soma/generate-allocator.py --module kernel_memory
	python3 ../soma/generate-allocator.py --module kernel_image
	python3 ../soma/generate-allocator.py --module kernel_process
	python3 ../soma/generate-allocator.py --module kernel_descriptor
	python3 ../soma/generate-allocator.py --module kernel_lifecycle
	python3 ../soma/generate-allocator.py --module kernel_clone
	python3 ../soma/generate-allocator.py --module kernel_exec
	python3 ../soma/generate-allocator.py --module kernel_filesystem
	python3 ../soma/generate-allocator.py --module kernel_network
	python3 ../soma/generate-allocator.py --module boot_setup
	python3 ../soma/generate-allocator.py --module boot_run
	python3 ../soma/generate-allocator.py --module pinbox_hunks
	python3 ../soma/generate-allocator.py --module textutil_stream_command
	python3 ../soma/generate-allocator.py --module textutil_stream_command_native
	python3 ../soma/generate-allocator.py --module sed_runtime
	python3 ../soma/generate-allocator.py --module sed_public_types
	python3 ../soma/generate-allocator.py --module sed_root_runtime
	python3 ../soma/generate-allocator.py --module pinbox_walk
	python3 ../soma/generate-allocator.py --module pinbox_public_types
	python3 ../soma/generate-allocator.py --module pinbox_root_runtime
	python3 ../soma/generate-allocator.py --module find_xargs
	python3 ../soma/generate-allocator.py --module find_action
	python3 ../soma/generate-allocator.py --module find_action_native
	python3 ../soma/generate-allocator.py --module kernel_events
	python3 ../soma/generate-allocator.py --module boot_network
	python3 ../soma/generate-allocator.py --module search_command
	python3 ../soma/generate-allocator.py --module search_command_native
	python3 ../soma/generate-allocator.py --module search_root_runtime
	python3 ../soma/generate-allocator.py --module search_output_runtime
	python3 ../soma/generate-allocator.py --module find_command
	python3 ../soma/generate-allocator.py --module find_command_native
	python3 ../soma/generate-allocator.py --module findx_public_types
	python3 ../soma/generate-allocator.py --module findx_root_runtime
	python3 ../soma/generate-allocator.py --module textutil_transform_command
	python3 ../soma/generate-allocator.py --module cmd_getopt
	python3 ../soma/generate-allocator.py --module cmd_getopt_native
	python3 ../soma/generate-allocator.py --module cmd_root_runtime
	python3 ../soma/generate-allocator.py --module cmd_public_facade
	python3 ../soma/generate-allocator.py --module kernel_program
	python3 ../soma/generate-allocator.py --prepare-build
	$(OPAM_EXEC) dune build --root . --profile release @lx/test/runtest

test-soma:
	python3 ../soma/test-allocator.py
	python3 ../soma/test-required-invariants.py

clean:
	rm -rf _build dist/agent.hvt dune.build mirage

.PHONY: all clean test test-soma soma-allocator soma-shell soma-kernel

lx/textutil_mktemp.ml: ../soma/textutil_mktemp.soma ../soma/textutil_mktemp.exp ../soma/textutil_mktemp_primitives.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_mktemp

lx/textutil_mktemp.mli: lx/textutil_mktemp.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_mktemp

lx/textutil_checksum.ml: ../soma/textutil_checksum_primitives.definition ../soma/textutil_checksum.soma ../soma/textutil_checksum.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_checksum

lx/textutil_checksum.mli: lx/textutil_checksum.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_checksum

lx/search_options.ml: ../soma/search_options.soma ../soma/search_options.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_options

lx/search_options.mli: lx/search_options.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_options

lx/find_format.ml: ../soma/find_format.soma ../soma/find_format.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/find_entry.definition
	python3 ../soma/generate-allocator.py --module find_format

lx/find_format.mli: lx/find_format.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_format

lx/find_format_native.ml: ../soma/find_format_native.soma ../soma/find_format_native.exp ../soma/find_entry.definition ../soma/find_format_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/find_format.ml
	python3 ../soma/generate-allocator.py --module find_format_native

lx/find_format_native.mli: lx/find_format_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_format_native

lx/search_walk_runtime.ml: ../soma/search_walk_runtime.soma ../soma/search_walk_runtime.exp ../soma/search_walk_runtime_native.definition ../soma/search_owned.definition ../soma/search_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/search_walk.ml lx/search_command.ml
	python3 ../soma/generate-allocator.py --module search_walk_runtime

lx/search_walk_runtime.mli: lx/search_walk_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_walk_runtime

lx/search_walk.ml: ../soma/search_walk.soma ../soma/search_walk.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_walk

lx/search_walk.mli: lx/search_walk.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_walk

lx/find_expression.ml: ../soma/find_expression.soma ../soma/find_expression.exp ../soma/find_expression_types.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_expression

lx/find_expression.mli: lx/find_expression.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_expression

lx/find_expression_native.ml: ../soma/find_expression_native.soma ../soma/find_expression_native.exp ../soma/find_expression_runtime.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_expression_native

lx/find_expression_native.mli: lx/find_expression_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_expression_native

lx/findx_public_types.rendered: ../soma/findx_tail_publication.definition ../soma/findx_public_types.soma ../soma/findx_public_types.exp ../soma/findx_public_types_primitives.definition ../soma/find_expression.soma ../soma/find_expression.exp ../soma/find_expression_types.definition ../soma/find_entry.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module findx_public_types

lx/findx_public_tail.rendered: lx/findx_public_types.rendered
	@test -f $@ || python3 ../soma/generate-allocator.py --module findx_public_types

lx/findx.ml: ../soma/findx_publication.definition ../soma/findx_public_types_primitives.definition lx/findx_public_types.rendered lx/findx_public_tail.rendered ../soma/findx_root_runtime.soma ../soma/findx_root_runtime.exp ../soma/find_entry.definition ../soma/findx_root_native.definition ../soma/find_expression.soma ../soma/find_expression.exp ../soma/find_expression_types.definition ../soma/shell_words.soma ../soma/shell_words.exp lx/find_expression.mli lx/find_action_native.ml ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module findx_root_runtime

lx/tty_screen.ml: ../soma/tty_screen.soma ../soma/tty_screen.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/tty_screen_storage.definition
	python3 ../soma/generate-allocator.py --module tty_screen

lx/tty_screen.mli: lx/tty_screen.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tty_screen

lx/pinbox_protocol.ml: ../soma/pinbox_protocol.soma ../soma/pinbox_protocol.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/pinbox_protocol_native.definition
	python3 ../soma/generate-allocator.py --module pinbox_protocol

lx/pinbox_protocol.mli: lx/pinbox_protocol.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_protocol

lx/kernel_network.ml: ../soma/network_protocol.definition ../soma/kernel_network.soma ../soma/kernel_network.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_network

lx/kernel_network.mli: lx/kernel_network.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_network

lx/regex_parser_group.ml: ../soma/regex_parser_group.soma ../soma/regex_parser_group.exp ../soma/regex_parser_group_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module regex_parser_group

lx/regex_parser_group.mli: lx/regex_parser_group.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module regex_parser_group

lx/regex_parser.ml: lx/regex_parser_group.ml ../soma/regex_parser.soma ../soma/regex_parser.exp ../soma/regex_parser_native.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module regex_parser

lx/regex_parser.mli: lx/regex_parser.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module regex_parser

lx/pinbox_archive.ml: ../soma/pinbox_archive.soma ../soma/pinbox_archive.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/pinbox_archive_primitives.definition
	python3 ../soma/generate-allocator.py --module pinbox_archive

lx/pinbox_archive.mli: lx/pinbox_archive.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_archive

lx/find_predicate.ml: ../soma/find_predicate_types.definition ../soma/find_predicate.soma ../soma/find_predicate.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/find_format.soma ../soma/find_format.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/find_entry.definition
	python3 ../soma/generate-allocator.py --module find_predicate

lx/find_predicate.mli: lx/find_predicate.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_predicate

lx/find_predicate_factory.ml: ../soma/find_predicate_factory.soma ../soma/find_predicate_factory.exp ../soma/find_entry.definition ../soma/find_predicate_types.definition ../soma/find_predicate_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/find_predicate.ml lx/regex_parser.ml
	python3 ../soma/generate-allocator.py --module find_predicate_factory

lx/find_predicate_factory.mli: lx/find_predicate_factory.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_predicate_factory

lx/tty_stream.ml: ../soma/tty_stream.soma ../soma/tty_stream.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module tty_stream

lx/tty_stream.mli: lx/tty_stream.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tty_stream

lx/tty_stream_native.ml: ../soma/tty_stream_native.soma ../soma/tty_stream_native.exp ../soma/tty_stream_storage.definition ../soma/tty_screen_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/tty_stream.ml lx/tty_screen.ml
	python3 ../soma/generate-allocator.py --module tty_stream_native

lx/tty_stream_native.mli: lx/tty_stream_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tty_stream_native

lx/pinbox_bid.ml: ../soma/pinbox_bid.soma ../soma/pinbox_bid.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/pinbox_config.soma ../soma/pinbox_config.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/pinbox_config_native.definition
	python3 ../soma/generate-allocator.py --module pinbox_bid

lx/pinbox_bid.mli: lx/pinbox_bid.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_bid

lx/textutil_diff_command.ml: ../soma/textutil_diff_command.soma ../soma/textutil_diff_command.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/textutil_diff.soma ../soma/textutil_diff.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/diff_execute.definition ../soma/diff_file.definition ../soma/diff_native.definition | lx/textutil_diff.ml lx/textutil_diff_format.ml
	python3 ../soma/generate-allocator.py --module textutil_diff_command

lx/textutil_diff_command.mli: lx/textutil_diff_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_diff_command

lx/shell_redirection.ml: ../soma/shell_redirection.soma ../soma/shell_redirection.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_redirection

lx/shell_redirection.mli: lx/shell_redirection.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_redirection

lx/tty_root_runtime.ml: ../soma/tty_root_runtime.soma ../soma/tty_root_runtime.exp ../soma/tty_root_native.definition ../soma/tty_screen_storage.definition ../soma/tty_stream_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/tty_stream.mli | lx/tty_screen.ml lx/tty_stream_native.ml lx/tty_policy.ml
	python3 ../soma/generate-allocator.py --module tty_root_runtime

lx/tty_root_runtime.mli: lx/tty_root_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tty_root_runtime

lx/tty.ml: ../soma/tty_public_facade.soma ../soma/tty_public_facade.exp ../soma/tty_publication.definition ../soma/tty_screen_storage.definition ../soma/tty_stream_storage.definition ../soma/tty_policy_storage.definition ../soma/tty_stream.soma ../soma/tty_stream.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/tty_root_runtime.mli lx/tty_policy.mli lx/tty_screen.mli lx/tty_stream.mli lx/tty_stream_native.mli
	python3 ../soma/generate-allocator.py --module tty_public_facade

lx/tty_policy.ml: ../soma/tty_policy_storage.definition ../soma/tty_screen_storage.definition ../soma/tty_stream_storage.definition ../soma/tty_policy.soma ../soma/tty_policy.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/tty_screen.ml lx/tty_stream.ml
	python3 ../soma/generate-allocator.py --module tty_policy

lx/tty_policy.mli: lx/tty_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tty_policy

lx/find_traversal.ml: ../soma/find_traversal.soma ../soma/find_traversal.exp ../soma/find_entry.definition ../soma/find_traversal_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_traversal

lx/find_traversal.mli: lx/find_traversal.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_traversal

lx/find_traversal_factory.ml: lx/find_traversal.ml ../soma/find_traversal_factory.soma ../soma/find_traversal_factory.exp ../soma/find_entry.definition ../soma/find_traversal_factory_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_traversal_factory

lx/find_traversal_factory.mli: lx/find_traversal_factory.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_traversal_factory

lx/boot_policy.ml: ../soma/boot_policy.soma ../soma/boot_policy.exp ../soma/boot_policy_primitives.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_policy

lx/boot_policy.mli: lx/boot_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_policy

lx/pinbox_command.ml: ../soma/pinbox_command_native.definition ../soma/pinbox_command.soma ../soma/pinbox_command.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/pinbox_config.soma ../soma/pinbox_config.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/pinbox_config_native.definition
	python3 ../soma/generate-allocator.py --module pinbox_command

lx/pinbox_command.mli: lx/pinbox_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_command

lx/textutil_sort_command.ml: ../soma/textutil_sort_types.definition ../soma/textutil_sort_command.soma ../soma/textutil_sort_command.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/textutil_sort.soma ../soma/textutil_sort.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_sort_command

lx/textutil_sort_command.mli: lx/textutil_sort_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_sort_command

lx/textutil_sort_native.ml: ../soma/textutil_sort_types.definition ../soma/textutil_sort_adapter_primitives.definition ../soma/textutil_sort_native.soma ../soma/textutil_sort_native.exp ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/textutil_sort.ml lx/textutil_sort_command.ml
	python3 ../soma/generate-allocator.py --module textutil_sort_native

lx/textutil_sort_native.mli: lx/textutil_sort_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_sort_native

lx/textutil_sort_command_native.ml: ../soma/textutil_sort_types.definition ../soma/textutil_sort_command_native.soma ../soma/textutil_sort_command_native.exp ../soma/textutil_sort_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/textutil_sort_command.ml
	python3 ../soma/generate-allocator.py --module textutil_sort_command_native

lx/textutil_sort_command_native.mli: lx/textutil_sort_command_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_sort_command_native

lx/pinbox_wait.ml: ../soma/pinbox_wait.soma ../soma/pinbox_wait.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module pinbox_wait

lx/pinbox_wait.mli: lx/pinbox_wait.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_wait

lx/boot_setup.ml: ../soma/boot_setup_native.definition ../soma/boot_setup.soma ../soma/boot_setup.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_setup

lx/boot_setup.mli: lx/boot_setup.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_setup

lx/boot_run.ml: ../soma/boot_run.soma ../soma/boot_run.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/boot_run_native.definition
	python3 ../soma/generate-allocator.py --module boot_run

lx/boot_run.mli: lx/boot_run.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_run

lx/pinbox_hunks.ml: ../soma/pinbox_hunks.soma ../soma/pinbox_hunks.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module pinbox_hunks

lx/pinbox_hunks.mli: lx/pinbox_hunks.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_hunks

lx/textutil_stream_command.ml: ../soma/textutil_stream_loop.definition ../soma/textutil_stream_command.soma ../soma/textutil_stream_command.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/textutil_sort_command.ml
	python3 ../soma/generate-allocator.py --module textutil_stream_command

lx/textutil_stream_command.mli: lx/textutil_stream_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_stream_command

lx/textutil_stream_command_native.ml: ../soma/textutil_stream_command_native.soma ../soma/textutil_stream_command_native.exp ../soma/textutil_stream_loop.definition ../soma/textutil_stream_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/textutil_stream_command.ml
	python3 ../soma/generate-allocator.py --module textutil_stream_command_native

lx/textutil_stream_command_native.mli: lx/textutil_stream_command_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_stream_command_native

dist/agent.hvt test: lx/sed.ml

lx/sed_public_types.rendered: ../soma/sed_case_publication.definition ../soma/sed_public_types.soma ../soma/sed_public_types.exp ../soma/sed_public_types_primitives.definition ../soma/sed_public_result_primitives.definition ../soma/sed_root_native.definition ../soma/sed_native_abi.definition ../soma/sed_policy.soma ../soma/sed_policy.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module sed_public_types

lx/sed_public_result_types.rendered: lx/sed_public_types.rendered
	@test -f $@ || python3 ../soma/generate-allocator.py --module sed_public_types

lx/sed.ml: ../soma/sed_publication.definition ../soma/sed_public_types_primitives.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/sed_policy.soma ../soma/sed_policy.exp lx/sed_public_types.rendered lx/sed_public_result_types.rendered ../soma/sed_root_runtime.soma ../soma/sed_root_runtime.exp ../soma/sed_root_native.definition ../soma/sed_native_abi.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/sed_native.mli lx/sed_runtime.mli lx/sed_policy.mli
	python3 ../soma/generate-allocator.py --module sed_root_runtime

lx/sed_native.ml: ../soma/sed_native.soma ../soma/sed_native.exp ../soma/sed_native_abi.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module sed_native

lx/sed_native.mli: lx/sed_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module sed_native

lx/sed_runtime.ml: ../soma/sed_runtime.soma ../soma/sed_runtime.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/sed_policy.soma ../soma/sed_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module sed_runtime

lx/sed_runtime.mli: lx/sed_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module sed_runtime

lx/pinbox_walk.ml: ../soma/pinbox_walk_primitives.definition ../soma/pinbox_walk.soma ../soma/pinbox_walk.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module pinbox_walk

lx/pinbox_walk.mli: lx/pinbox_walk.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_walk

lx/find_xargs.ml: ../soma/find_xargs_primitives.definition ../soma/command_lines.soma ../soma/command_lines.exp ../soma/find_xargs.soma ../soma/find_xargs.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_xargs

lx/find_xargs.mli: lx/find_xargs.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_xargs

lx/find_action.ml: ../soma/find_action.soma ../soma/find_action.exp ../soma/find_entry.definition ../soma/find_action_loop.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_action

lx/find_action.mli: lx/find_action.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_action

lx/find_action_native.ml: ../soma/find_action_native.soma ../soma/find_action_native.exp ../soma/find_action_storage.definition ../soma/find_entry.definition ../soma/find_format_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/find_action.ml lx/find_format_native.ml
	python3 ../soma/generate-allocator.py --module find_action_native

lx/find_action_native.mli: lx/find_action_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_action_native

lx/kernel_events.ml: ../soma/kernel_events.soma ../soma/kernel_events.exp ../soma/process_wait_protocol.definition ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_events

lx/kernel_events.mli: lx/kernel_events.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_events

lx/boot_network.ml: ../soma/boot_network.soma ../soma/boot_network.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/boot_network_native.definition
	python3 ../soma/generate-allocator.py --module boot_network

lx/boot_network.mli: lx/boot_network.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_network

lx/search_command.ml: ../soma/search_command.soma ../soma/search_command.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/search_options.soma ../soma/search_options.exp ../soma/search_select.soma ../soma/search_select.exp ../soma/search_walk.soma ../soma/search_walk.exp ../soma/search_output.soma ../soma/search_output.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/search_owned.definition
	python3 ../soma/generate-allocator.py --module search_command

lx/search_command.mli: lx/search_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_command

lx/search_command_native.ml: ../soma/search_command_native.soma ../soma/search_command_native.exp ../soma/search_owned.definition ../soma/search_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/search_command.ml
	python3 ../soma/generate-allocator.py --module search_command_native

lx/search_command_native.mli: lx/search_command_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_command_native

lx/find_command.ml: ../soma/find_command.soma ../soma/find_command.exp ../soma/find_entry.definition ../soma/find_command_types.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_command

lx/find_command.mli: lx/find_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_command

lx/find_command_native.ml: ../soma/find_command_native.soma ../soma/find_command_native.exp ../soma/find_entry.definition ../soma/find_command_types.definition ../soma/find_command_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module find_command_native

lx/find_command_native.mli: lx/find_command_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module find_command_native

lx/textutil_transform_command.ml: ../soma/textutil_transform_primitives.definition ../soma/textutil_transform_command.soma ../soma/textutil_transform_command.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_transform_command

lx/textutil_transform_command.mli: lx/textutil_transform_command.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_transform_command

lx/cmd_getopt.ml: ../soma/cmd_getopt.soma ../soma/cmd_getopt.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module cmd_getopt

lx/cmd_getopt.mli: lx/cmd_getopt.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module cmd_getopt

lx/cmd_getopt_native.ml: ../soma/cmd_getopt_native.soma ../soma/cmd_getopt_native.exp ../soma/cmd_getopt_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module cmd_getopt_native

lx/cmd_getopt_native.mli: lx/cmd_getopt_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module cmd_getopt_native

lx/kernel_program.ml: ../soma/kernel_program.soma ../soma/kernel_program.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_program

lx/kernel_program.mli: lx/kernel_program.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_program

lx/shell_patch.ml: ../soma/shell_patch_primitives.definition ../soma/shell_patch.soma ../soma/shell_patch.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_patch

lx/shell_patch.mli: lx/shell_patch.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_patch

lx/shell_simple.ml: ../soma/shell_simple.soma ../soma/shell_simple.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/simple_native.definition
	python3 ../soma/generate-allocator.py --module shell_simple

lx/shell_simple.mli: lx/shell_simple.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_simple

lx/shell_launch.ml: ../soma/shell_launch.soma ../soma/shell_launch.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_launch

lx/shell_launch.mli: lx/shell_launch.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_launch

lx/shell_launch_native.ml: ../soma/shell_launch_native.soma ../soma/shell_launch_native.exp ../soma/shell_launch_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/shell_launch.ml
	python3 ../soma/generate-allocator.py --module shell_launch_native

lx/shell_launch_native.mli: lx/shell_launch_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_launch_native

lx/boot_layout.ml: ../soma/boot_layout.soma ../soma/boot_layout.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_layout

lx/boot_layout.mli: lx/boot_layout.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_layout

lx/boot_jj.ml: ../soma/boot_jj_primitives.definition ../soma/boot_jj.soma ../soma/boot_jj.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_jj

lx/boot_jj.mli: lx/boot_jj.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_jj

lx/boot_screen.ml: ../soma/boot_screen.soma ../soma/boot_screen.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_screen

lx/boot_screen.mli: lx/boot_screen.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_screen

lx/boot_screen_native.ml: ../soma/boot_screen_native.soma ../soma/boot_screen_native.exp ../soma/boot_screen.soma ../soma/boot_screen.exp ../soma/boot_screen_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_screen_native

lx/boot_screen_native.mli: lx/boot_screen_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_screen_native

lx/vfs_path.ml: ../soma/vfs_path.soma ../soma/vfs_path.exp ../soma/vfs_path_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module vfs_path

lx/vfs_path.mli: lx/vfs_path.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module vfs_path

lx/vfs_content.ml: ../soma/vfs_content.soma ../soma/vfs_content.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/vfs_content_native.definition
	python3 ../soma/generate-allocator.py --module vfs_content

lx/vfs_content.mli: lx/vfs_content.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module vfs_content

lx/stubs_policy.ml: ../soma/stubs_policy.soma ../soma/stubs_policy.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/stubs_types.definition
	python3 ../soma/generate-allocator.py --module stubs_policy

lx/stubs_policy.mli: lx/stubs_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module stubs_policy

lx/cmd_path.ml: ../soma/cmd_path_native.definition ../soma/cmd_path.soma ../soma/cmd_path.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module cmd_path

lx/cmd_path.mli: lx/cmd_path.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module cmd_path

lx/cmd_path_factory.ml: ../soma/cmd_path_factory.soma ../soma/cmd_path_factory.exp ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/cmd_path.ml
	python3 ../soma/generate-allocator.py --module cmd_path_factory

lx/cmd_path_factory.mli: lx/cmd_path_factory.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module cmd_path_factory

lx/cmd_root_runtime.ml: ../soma/cmd_root_runtime.soma ../soma/cmd_root_runtime.exp ../soma/cmd_root_native.definition ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/cmd_getopt.mli | lx/cmd_helpers.ml lx/cmd_path.ml lx/cmd_path_factory.ml lx/cmd_getopt_native.ml
	python3 ../soma/generate-allocator.py --module cmd_root_runtime

lx/cmd_root_runtime.mli: lx/cmd_root_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module cmd_root_runtime

lx/cmd.ml: ../soma/cmd_public_facade.soma ../soma/cmd_public_facade.exp ../soma/cmd_publication.definition ../soma/cmd_root_native.definition ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/cmd_getopt_primitives.definition ../soma/cmd_getopt.soma ../soma/cmd_getopt.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/cmd_root_runtime.mli lx/cmd_getopt_native.mli lx/cmd_getopt.mli
	python3 ../soma/generate-allocator.py --module cmd_public_facade

lx/cmd_helpers.ml: ../soma/cmd_helpers_primitives.definition ../soma/cmd_helpers.soma ../soma/cmd_helpers.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/command_lines.soma ../soma/command_lines.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module cmd_helpers

lx/cmd_helpers.mli: lx/cmd_helpers.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module cmd_helpers

lx/workspace_protocol.ml: ../soma/workspace_protocol_primitives.definition ../soma/workspace_protocol.soma ../soma/workspace_protocol.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module workspace_protocol

lx/workspace_protocol.mli: lx/workspace_protocol.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module workspace_protocol

lx/workspace_apply.ml: ../soma/workspace_apply.soma ../soma/workspace_apply.exp ../soma/workspace_apply_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module workspace_apply

lx/workspace_apply.mli: lx/workspace_apply.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module workspace_apply

lx/kernel_runtime.ml: ../soma/kernel_runtime.soma ../soma/kernel_runtime.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_runtime

lx/kernel_runtime.mli: lx/kernel_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_runtime

lx/shell_transfer.ml: ../soma/shell_transfer_native.definition ../soma/shell_transfer.soma ../soma/shell_transfer.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_output.soma ../soma/shell_output.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_transfer

lx/shell_transfer.mli: lx/shell_transfer.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_transfer

lx/elf_segments.ml: ../soma/elf_segments_native.definition ../soma/elf_segments.soma ../soma/elf_segments.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module elf_segments

lx/elf_segments.mli: lx/elf_segments.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module elf_segments

lx/elf_stack.ml: ../soma/elf_stack.soma ../soma/elf_stack.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module elf_stack

lx/elf_stack.mli: lx/elf_stack.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module elf_stack

lx/elf_header.ml: ../soma/elf_header.soma ../soma/elf_header.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module elf_header

lx/elf_header.mli: lx/elf_header.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module elf_header

lx/elf_load.ml: ../soma/elf_load.soma ../soma/elf_load.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module elf_load

lx/elf_load.mli: lx/elf_load.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module elf_load

lx/tar_fields.ml: ../soma/tar_fields.soma ../soma/tar_fields.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module tar_fields

lx/tar_fields.mli: lx/tar_fields.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tar_fields

lx/tar_load.ml: ../soma/tar_load.soma ../soma/tar_load.exp ../soma/tar_fields.soma ../soma/tar_fields.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module tar_load

lx/tar_load.mli: lx/tar_load.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tar_load

lx/guest_abi.ml: ../soma/guest_abi.soma ../soma/guest_abi.exp ../soma/guest_abi_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module guest_abi

lx/guest_abi.mli lx/guest_abi_bindings.ml lx/guest_abi_bindings.mli: lx/guest_abi.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module guest_abi

lx/guest_memory.ml: ../soma/guest_memory.soma ../soma/guest_memory.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module guest_memory

lx/guest_memory.mli: lx/guest_memory.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module guest_memory

lx/kernel_wait.ml: ../soma/kernel_wait.soma ../soma/kernel_wait.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/kernel_wait_native.definition ../soma/process_wait_protocol.definition
	python3 ../soma/generate-allocator.py --module kernel_wait

lx/kernel_wait.mli: lx/kernel_wait.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_wait

lx/kernel_signal_calls.ml: ../soma/process_wait_protocol.definition ../soma/kernel_signal_calls.soma ../soma/kernel_signal_calls.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_signal_calls

lx/kernel_signal_calls.mli: lx/kernel_signal_calls.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_signal_calls

lx/shell_read.ml: ../soma/shell_read_references.definition ../soma/shell_read.soma ../soma/shell_read.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_read

lx/shell_read.mli: lx/shell_read.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_read

lx/shell_read_native.ml: ../soma/shell_read_native.soma ../soma/shell_read_native.exp ../soma/shell_read_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/shell_read.ml
	python3 ../soma/generate-allocator.py --module shell_read_native

lx/shell_read_native.mli: lx/shell_read_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_read_native

lx/workspace_snapshot.ml: ../soma/workspace_snapshot_primitives.definition ../soma/workspace_snapshot.soma ../soma/workspace_snapshot.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module workspace_snapshot

lx/workspace_snapshot.mli: lx/workspace_snapshot.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module workspace_snapshot

lx/kernel_system.ml: ../soma/kernel_system.soma ../soma/kernel_system.exp ../soma/process_wait_protocol.definition ../soma/kernel_system_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_system

lx/kernel_system.mli: lx/kernel_system.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_system

lx/blk_policy.ml: ../soma/blk_policy.soma ../soma/blk_policy.exp ../soma/blk_policy_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module blk_policy

lx/blk_policy.mli: lx/blk_policy.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module blk_policy

lx/pinbox_persistence.ml: ../soma/pinbox_command_native.definition ../soma/pinbox_persistence.soma ../soma/pinbox_persistence.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/pinbox_config.soma ../soma/pinbox_config.exp ../soma/pinbox_command.soma ../soma/pinbox_command.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/pinbox_config_native.definition
	python3 ../soma/generate-allocator.py --module pinbox_persistence

lx/pinbox_persistence.mli: lx/pinbox_persistence.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_persistence

lx/mem_runtime.ml: ../soma/mem_runtime.soma ../soma/mem_runtime.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module mem_runtime

lx/mem_runtime.mli: lx/mem_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module mem_runtime

lx/workspace_exchange.ml: ../soma/workspace_exchange_native.definition ../soma/workspace_exchange.soma ../soma/workspace_exchange.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module workspace_exchange

lx/workspace_exchange.mli: lx/workspace_exchange.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module workspace_exchange

lx/workspace_control.ml: ../soma/workspace_control_primitives.definition ../soma/workspace_control.soma ../soma/workspace_control.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module workspace_control

lx/workspace_control.mli: lx/workspace_control.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module workspace_control

lx/kernel_process_calls.ml: ../soma/process_wait_protocol.definition ../soma/kernel_process_calls.soma ../soma/kernel_process_calls.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_process_calls

lx/kernel_process_calls.mli: lx/kernel_process_calls.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_process_calls

lx/kernel_ready.ml: ../soma/kernel_ready.soma ../soma/kernel_ready.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_ready

lx/kernel_ready.mli: lx/kernel_ready.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_ready

lx/kernel_high_init.ml: ../soma/kernel_high_init.soma ../soma/kernel_high_init.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_high_init

lx/kernel_high_init.mli: lx/kernel_high_init.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_high_init

lx/pinbox_frontend.ml: ../soma/pinbox_frontend_primitives.definition ../soma/pinbox_command_native.definition ../soma/pinbox_frontend.soma ../soma/pinbox_frontend.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/pinbox_config.soma ../soma/pinbox_config.exp ../soma/pinbox_command.soma ../soma/pinbox_command.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/pinbox_config_native.definition
	python3 ../soma/generate-allocator.py --module pinbox_frontend

lx/pinbox_frontend.mli: lx/pinbox_frontend.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_frontend

lx/kernel_sysio.ml: ../soma/kernel_sysio.soma ../soma/kernel_sysio.exp ../soma/kernel_policy.soma ../soma/kernel_policy.exp ../soma/kernel_vector.soma ../soma/kernel_vector.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_sysio

lx/kernel_sysio.mli: lx/kernel_sysio.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_sysio

lx/shell_paths.ml: ../soma/shell_paths_primitives.definition ../soma/shell_paths.soma ../soma/shell_paths.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_output.soma ../soma/shell_output.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_paths

lx/shell_paths.mli: lx/shell_paths.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_paths

lx/textutil_options.ml: ../soma/textutil_option_arities.definition ../soma/textutil_options.soma ../soma/textutil_options.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_options

lx/textutil_options.mli: lx/textutil_options.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_options

lx/regex_root_runtime.ml: ../soma/regex_root_runtime.soma ../soma/regex_root_runtime.exp ../soma/regex_root_native.definition ../soma/regex_parser.soma ../soma/regex_parser.exp ../soma/regex_parser_native.definition ../soma/regex_api.soma ../soma/regex_api.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/regex_parser.mli lx/regex_api.mli
	python3 ../soma/generate-allocator.py --module regex_root_runtime

lx/regex_root_runtime.mli: lx/regex_root_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module regex_root_runtime

lx/regex.ml: ../soma/shell_words.soma ../soma/shell_words.exp ../soma/regex_public_facade.soma ../soma/regex_public_facade.exp ../soma/regex_publication.definition ../soma/regex_root_native.definition ../soma/regex_parser_native.definition ../soma/regex_parser.soma ../soma/regex_parser.exp ../soma/regex_api.soma ../soma/regex_api.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/regex_root_runtime.mli lx/regex_parser.mli lx/regex_api.mli
	python3 ../soma/generate-allocator.py --module regex_public_facade

lx/regex_api.ml: ../soma/regex_api.soma ../soma/regex_api.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module regex_api

lx/regex_api.mli: lx/regex_api.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module regex_api

lx/glob_api.ml: ../soma/glob_api.soma ../soma/glob_api.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module glob_api

lx/glob_api.mli: lx/glob_api.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module glob_api

lx/shell_stat.ml: ../soma/shell_stat.soma ../soma/shell_stat.exp ../soma/shell_stat_native.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_stat

lx/shell_stat.mli: lx/shell_stat.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_stat

lx/shell_compgen.ml: ../soma/shell_compgen.soma ../soma/shell_compgen.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_compgen

lx/shell_compgen.mli: lx/shell_compgen.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_compgen

lx/shell_links.ml: ../soma/shell_links.soma ../soma/shell_links.exp ../soma/shell_links_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_links

lx/shell_links.mli: lx/shell_links.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_links

lx/shell_mutation.ml: ../soma/shell_mutation.soma ../soma/shell_mutation.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_output.soma ../soma/shell_output.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_mutation

lx/shell_mutation.mli: lx/shell_mutation.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_mutation

lx/shell_file.ml: ../soma/shell_file_primitives.definition ../soma/shell_file.soma ../soma/shell_file.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_file

lx/shell_file.mli: lx/shell_file.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_file

lx/shell_runtime.ml: ../soma/shell_runtime.soma ../soma/shell_runtime.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_runtime

lx/shell_runtime.mli: lx/shell_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_runtime

lx/shell_ls.ml: ../soma/shell_ls_storage.definition ../soma/shell_ls.soma ../soma/shell_ls.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_output.soma ../soma/shell_output.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_ls

lx/shell_ls.mli: lx/shell_ls.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_ls

lx/shell_chmod.ml: ../soma/shell_chmod_primitives.definition ../soma/shell_chmod.soma ../soma/shell_chmod.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_chmod

lx/shell_chmod.mli: lx/shell_chmod.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_chmod

lx/shell_utilities.ml: ../soma/shell_utilities.soma ../soma/shell_utilities.exp ../soma/shell_utilities_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_utilities

lx/shell_utilities.mli: lx/shell_utilities.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_utilities

lx/shell_git.ml: ../soma/shell_git.soma ../soma/shell_git.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_git

lx/shell_git.mli: lx/shell_git.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_git

lx/shell_heredoc.ml: ../soma/shell_heredoc_primitives.definition ../soma/shell_heredoc.soma ../soma/shell_heredoc.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_heredoc

lx/shell_heredoc.mli: lx/shell_heredoc.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_heredoc

lx/kernel_envelope.ml: ../soma/kernel_envelope.soma ../soma/kernel_envelope.exp ../soma/kernel_envelope_inspect.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_envelope

lx/kernel_envelope.mli: lx/kernel_envelope.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_envelope

lx/shell_permissions.ml: ../soma/shell_permissions.soma ../soma/shell_permissions.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_permissions

lx/shell_permissions.mli: lx/shell_permissions.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_permissions

lx/shell_channel.ml: ../soma/shell_channel.soma ../soma/shell_channel.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_channel

lx/shell_channel.mli: lx/shell_channel.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_channel

lx/shell_lookup.ml: ../soma/shell_lookup.soma ../soma/shell_lookup.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_lookup

lx/shell_lookup.mli: lx/shell_lookup.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_lookup

lx/shell_path_io.ml: ../soma/shell_path_io_native.definition ../soma/shell_path_io.soma ../soma/shell_path_io.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_path_io

lx/shell_path_io.mli: lx/shell_path_io.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_path_io

lx/shell_clock.ml: ../soma/shell_clock.soma ../soma/shell_clock.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_output.soma ../soma/shell_output.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_clock

lx/shell_clock.mli: lx/shell_clock.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_clock

lx/shell_checks.ml: ../soma/shell_checks.soma ../soma/shell_checks.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_checks

lx/shell_checks.mli: lx/shell_checks.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_checks

lx/shell_scanner_api.ml: ../soma/shell_scanner_api_primitives.definition ../soma/shell_scanner_api.soma ../soma/shell_scanner_api.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_scanner_api

lx/shell_scanner_api.mli: lx/shell_scanner_api.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_scanner_api

lx/shell_lexical_native.ml: ../soma/shell_lexical_native.soma ../soma/shell_lexical_native.exp ../soma/shell_lexical_native_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/shell_lexical.ml lx/shell_lexer.ml lx/shell_parser.ml
	python3 ../soma/generate-allocator.py --module shell_lexical_native

lx/shell_lexical_native.mli: lx/shell_lexical_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_lexical_native

lx/shell_lexical.ml: ../soma/shell_lexical.soma ../soma/shell_lexical.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_lexical

lx/shell_lexical.mli: lx/shell_lexical.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_lexical

lx/kernel_creation.ml: ../soma/kernel_creation_primitives.definition ../soma/kernel_creation.soma ../soma/kernel_creation.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_creation

lx/kernel_creation.mli: lx/kernel_creation.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_creation

lx/kernel_flow.ml: ../soma/kernel_flow.soma ../soma/kernel_flow.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_flow

lx/kernel_flow.mli: lx/kernel_flow.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_flow

lx/kernel_flow_runtime.ml: ../soma/kernel_flow_runtime.soma ../soma/kernel_flow_runtime.exp ../soma/kernel_flow_primitives.definition ../soma/kernel_flow.soma ../soma/kernel_flow.exp ../soma/generate-allocator.py ../soma/artifact_origin.py | lx/kernel_flow.ml
	python3 ../soma/generate-allocator.py --module kernel_flow_runtime

lx/kernel_flow_runtime.mli: lx/kernel_flow_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_flow_runtime

lx/kernel_object_io.ml: ../soma/kernel_object_io.soma ../soma/kernel_object_io.exp ../soma/kernel_object_io_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_object_io

lx/kernel_object_io.mli: lx/kernel_object_io.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_object_io

lx/shell_scope.ml: ../soma/shell_scope.soma ../soma/shell_scope.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_scope

lx/shell_scope.mli: lx/shell_scope.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_scope

lx/shell_lines.ml: ../soma/shell_lines_primitives.definition ../soma/shell_lines.soma ../soma/shell_lines.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_lines

lx/shell_lines.mli: lx/shell_lines.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_lines

lx/vfs_creation.ml: ../soma/vfs_creation.soma ../soma/vfs_creation.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module vfs_creation

lx/vfs_creation.mli: lx/vfs_creation.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module vfs_creation

lx/shell_command_envelope.ml: ../soma/shell_command_envelope.soma ../soma/shell_command_envelope.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_command_envelope

lx/shell_command_envelope.mli: lx/shell_command_envelope.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_command_envelope

lx/boot_arguments.ml: ../soma/boot_arguments_primitives.definition ../soma/boot_arguments.soma ../soma/boot_arguments.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_arguments

lx/boot_arguments.mli: lx/boot_arguments.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_arguments

lx/shell_api.ml: ../soma/shell_api.soma ../soma/shell_api.exp ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_state.soma ../soma/shell_state.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_api

lx/shell_api.mli: lx/shell_api.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_api

lx/textutil_frontend.ml: ../soma/textutil_frontend.soma ../soma/textutil_frontend.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_frontend

lx/textutil_frontend.mli: lx/textutil_frontend.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_frontend

lx/kernel_small.ml: ../soma/kernel_small.soma ../soma/kernel_small.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_small

lx/kernel_small.mli: lx/kernel_small.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_small

lx/shell_interpreter.ml: ../soma/shell_interpreter.soma ../soma/shell_interpreter.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_interpreter

lx/shell_interpreter.mli: lx/shell_interpreter.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_interpreter

lx/shell_catalog.ml: ../soma/shell_catalog.soma ../soma/shell_catalog.exp ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/render-shell-catalog.py ../soma/test-shell-catalog-render.py | soma-shell-catalog
	@test -f $@
lx/shell_catalog.mli: lx/shell_catalog.ml | soma-shell-catalog
	@test -f $@

# Render checked constants in the original compilation unit to preserve
# Shell's static list cells and backend-specific literal pools.
soma-shell-catalog:
	python3 ../soma/generate-allocator.py --module shell_catalog
	python3 ../soma/render-shell-catalog.py --write
	python3 ../soma/test-shell-catalog-render.py

soma-shell dist/agent.hvt test: soma-shell-catalog

.PHONY: soma-shell-catalog

# Shared library execution support is generated with the Source scope module.
lx/soma_effect.ml lx/soma_handles.ml: lx/shell_scope.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_scope

dist/agent.hvt test: lx/soma_effect.ml lx/soma_handles.ml

lx/shell_compat_arguments.ml: ../soma/shell_compat_arguments.soma ../soma/shell_compat_arguments.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_compat_arguments

lx/shell_compat_arguments.mli: lx/shell_compat_arguments.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_compat_arguments

lx/stubs_policy_native.ml: ../soma/stubs_policy_native.soma ../soma/stubs_policy_native.exp ../soma/stubs_bindings.definition ../soma/stubs_types.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module stubs_policy_native

lx/stubs_policy_native.mli: lx/stubs_policy_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module stubs_policy_native

lx/textutil_diff_format.ml: ../soma/textutil_diff_format.soma ../soma/textutil_diff_format.exp ../soma/diff_file.definition ../soma/diff_format.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_diff_format

lx/textutil_diff_format.mli: lx/textutil_diff_format.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_diff_format


lx/vfs_storage.ml: ../soma/vfs_storage.soma ../soma/vfs_storage.exp ../soma/vfs_storage_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module vfs_storage

lx/vfs_storage.mli: lx/vfs_storage.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module vfs_storage

lx/blk_public_types.rendered: lx/blk_policy.ml lx/blk_policy.mli ../soma/blk_public_types.soma ../soma/blk_public_types.exp ../soma/blk_public_types_primitives.definition ../soma/blk_policy_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module blk_public_types

lx/blk.ml: lx/blk_public_types.rendered lx/blk_policy.ml lx/blk_policy.mli ../soma/blk_public.soma ../soma/blk_public.exp ../soma/blk_public_native.definition ../soma/blk_public_types.soma ../soma/blk_public_types.exp ../soma/blk_public_types_primitives.definition ../soma/blk_policy_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module blk_public

lx/blk.mli: lx/blk.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module blk_public

lx/net.ml: ../soma/net_state.soma ../soma/net_state.exp ../soma/net_state_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module net_state

lx/net.mli: lx/net.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module net_state

lx/kernel_objects.ml: ../soma/kernel_objects.soma ../soma/kernel_objects.exp ../soma/kernel_objects_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_objects

lx/kernel_objects.mli: lx/kernel_objects.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_objects

lx/glob_public_types.rendered: ../soma/glob_public_types.soma ../soma/glob_public_types.exp ../soma/glob_public_aliases.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module glob_public_types

lx/glob.ml: ../soma/glob_public.soma ../soma/glob_public.exp ../soma/glob_public_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/glob_public_types.rendered ../soma/glob_public_types.soma ../soma/glob_public_types.exp ../soma/glob_public_aliases.definition
	python3 ../soma/generate-allocator.py --module glob_public

lx/glob.mli: lx/glob.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module glob_public

lx/stubs_formatting.ml: ../soma/stubs_formatting.soma ../soma/stubs_formatting.exp ../soma/stubs_formatting_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module stubs_formatting

lx/stubs_formatting.mli: lx/stubs_formatting.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module stubs_formatting

lx/shell_io.ml: ../soma/shell_io.soma ../soma/shell_io.exp ../soma/shell_io_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_io

lx/shell_io.mli: lx/shell_io.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_io

lx/shell_compat_arguments_native.ml: ../soma/shell_compat_arguments_native.soma ../soma/shell_compat_arguments_native.exp ../soma/shell_compat_arguments_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_compat_arguments_native

lx/shell_compat_arguments_native.mli: lx/shell_compat_arguments_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_compat_arguments_native

lx/mem_public_types.rendered: lx/allocator_policy.ml lx/allocator_policy.mli ../soma/allocator.soma ../soma/allocator.exp ../soma/mem_public_types.soma ../soma/mem_public_types.exp ../soma/mem_public_aliases.definition ../soma/mem_public_view.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module mem_public_types

lx/mem.ml: lx/allocator_policy.ml lx/allocator_policy.mli ../soma/mem_public.soma ../soma/mem_public.exp ../soma/mem_public_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/mem_public_types.rendered ../soma/allocator.soma ../soma/allocator.exp ../soma/mem_public_types.soma ../soma/mem_public_types.exp ../soma/mem_public_aliases.definition ../soma/mem_public_view.definition
	python3 ../soma/generate-allocator.py --module mem_public

lx/mem.mli: lx/mem.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module mem_public

lx/kernel_proc_layout.ml: ../soma/kernel_proc_layout.soma ../soma/kernel_proc_layout.exp ../soma/kernel_proc_layout_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_proc_layout

lx/kernel_proc_layout.mli: lx/kernel_proc_layout.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_proc_layout

lx/tar_fields_native.ml: ../soma/tar_fields_native.soma ../soma/tar_fields_native.exp ../soma/tar_fields_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module tar_fields_native

lx/tar_fields_native.mli: lx/tar_fields_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tar_fields_native

lx/shell_command_envelope_native.ml: ../soma/shell_command_envelope_native.soma ../soma/shell_command_envelope_native.exp ../soma/shell_command_envelope_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_command_envelope_native

lx/shell_command_envelope_native.mli: lx/shell_command_envelope_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_command_envelope_native

lx/stubs_public_types.rendered: lx/stubs_policy.ml lx/stubs_policy.mli ../soma/shell_words.soma ../soma/shell_words.exp ../soma/stubs_policy.soma ../soma/stubs_policy.exp ../soma/stubs_public_types.soma ../soma/stubs_public_types.exp ../soma/stubs_public_aliases.definition ../soma/stubs_public_view.definition ../soma/stubs_types.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module stubs_public_types

lx/stubs.ml: ../soma/stubs_public.soma ../soma/stubs_public.exp ../soma/stubs_public_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/stubs_policy.mli lx/stubs_policy_native.mli lx/stubs_formatting.mli lx/stubs_public_types.rendered lx/stubs_policy.ml ../soma/shell_words.soma ../soma/shell_words.exp ../soma/stubs_policy.soma ../soma/stubs_policy.exp ../soma/stubs_public_types.soma ../soma/stubs_public_types.exp ../soma/stubs_public_aliases.definition ../soma/stubs_public_view.definition ../soma/stubs_types.definition
	python3 ../soma/generate-allocator.py --module stubs_public

lx/stubs.mli: lx/stubs.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module stubs_public

lx/guest_layout.ml: ../soma/guest_layout.soma ../soma/guest_layout.exp ../soma/guest_layout_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module guest_layout

lx/guest_layout.mli: lx/guest_layout.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module guest_layout

lx/kernel_initial_state.ml: ../soma/kernel_initial_state.soma ../soma/kernel_initial_state.exp ../soma/kernel_initial_state_native.definition ../soma/kernel_proc_layout_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_initial_state

lx/kernel_initial_state.mli: lx/kernel_initial_state.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_initial_state

lx/shell_channel_native.ml: ../soma/shell_channel_native.soma ../soma/shell_channel_native.exp ../soma/shell_io_native.definition ../soma/shell_channel_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_channel_native

lx/shell_channel_native.mli: lx/shell_channel_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_channel_native

lx/vfs_projection.ml: ../soma/vfs_projection.soma ../soma/vfs_projection.exp ../soma/vfs_storage_native.definition ../soma/vfs_projection_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module vfs_projection

lx/vfs_projection.mli: lx/vfs_projection.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module vfs_projection

lx/search_options_runtime.ml: ../soma/search_options_runtime.soma ../soma/search_options_runtime.exp ../soma/search_options_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_options_runtime

lx/search_options_runtime.mli: lx/search_options_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_options_runtime

lx/tar.ml: ../soma/tar_public.soma ../soma/tar_public.exp ../soma/tar_public_primitives.definition ../soma/vfs_storage_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module tar_public

lx/tar.mli: lx/tar.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module tar_public

lx/guest_public_runtime.ml: ../soma/guest_public_runtime.soma ../soma/guest_public_runtime.exp ../soma/guest_public_primitives.definition ../soma/guest_layout_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/guest_memory.mli lx/guest_layout.mli lx/guest_abi_bindings.mli
	python3 ../soma/generate-allocator.py --module guest_public_runtime

lx/guest_public_runtime.mli lx/guest_public_runtime_bindings.ml lx/guest_public_runtime_bindings.mli: lx/guest_public_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module guest_public_runtime

lx/guest.ml: ../soma/guest_public_facade.soma ../soma/guest_public_facade.exp ../soma/guest_publication.definition ../soma/guest_public_primitives.definition ../soma/guest_layout_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/guest_public_runtime.mli lx/guest_layout.mli lx/guest_memory.mli lx/guest_abi_bindings.mli
	python3 ../soma/generate-allocator.py --module guest_public_facade

lx/textutil_core_native.ml: ../soma/textutil_core_native.soma ../soma/textutil_core_native.exp ../soma/textutil_core_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_core_native

lx/textutil_core_native.mli: lx/textutil_core_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_core_native

dist/agent.hvt test: lx/elf.ml lx/kernel_file_providers.mli lx/kernel_syscall_providers.mli lx/kernel_syscall_dispatch.mli lx/kernel_syscall_support.ml lx/kernel_syscall_support.mli

lx/elf.ml: ../soma/elf_claim_publication.definition ../soma/elf_header_publication.definition ../soma/elf_publication.definition ../soma/elf_segments.soma ../soma/elf_segments.exp ../soma/elf_segments_native.definition ../soma/elf_root_runtime.soma ../soma/elf_root_runtime.exp ../soma/elf_root_native.definition ../soma/vfs_storage_native.definition ../soma/elf_layout_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/elf_layout.mli lx/elf_segments.mli
	python3 ../soma/generate-allocator.py --module elf_root_runtime

lx/elf_layout.ml: ../soma/elf_layout.soma ../soma/elf_layout.exp ../soma/elf_layout_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/elf_load.mli
	python3 ../soma/generate-allocator.py --module elf_layout

lx/elf_layout.mli: lx/elf_layout.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module elf_layout

lx/workspace_root_runtime.ml: ../soma/workspace_protocol_primitives.definition ../soma/workspace_snapshot_primitives.definition ../soma/workspace_apply_native.definition ../soma/workspace_control_primitives.definition ../soma/workspace_root_runtime.soma ../soma/workspace_root_runtime.exp ../soma/workspace_root_native.definition ../soma/vfs_storage_native.definition ../soma/workspace_public_primitives.definition ../soma/workspace_exchange_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/workspace_protocol.mli lx/workspace_public_runtime.mli lx/workspace_snapshot.mli lx/workspace_apply.mli lx/workspace_exchange.mli lx/workspace_control.mli
	python3 ../soma/generate-allocator.py --module workspace_root_runtime

lx/workspace_root_runtime.mli: lx/workspace_root_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module workspace_root_runtime

lx/workspace.ml: ../soma/workspace_public_facade.soma ../soma/workspace_public_facade.exp ../soma/workspace_publication.definition ../soma/workspace_public_primitives.definition ../soma/workspace_root_native.definition ../soma/workspace_protocol.soma ../soma/workspace_protocol.exp ../soma/workspace_protocol_primitives.definition ../soma/workspace_exchange_native.definition ../soma/vfs_storage_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/workspace_root_runtime.mli lx/workspace_public_runtime.mli lx/workspace_protocol.mli
	python3 ../soma/generate-allocator.py --module workspace_public_facade

lx/workspace_public_runtime.ml: ../soma/workspace_public_runtime.soma ../soma/workspace_public_runtime.exp ../soma/workspace_public_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/workspace_control.mli
	python3 ../soma/generate-allocator.py --module workspace_public_runtime

lx/workspace_public_runtime.mli: lx/workspace_public_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module workspace_public_runtime

lx/kernel_ready_native.ml: ../soma/kernel_ready_native.soma ../soma/kernel_ready_native.exp ../soma/kernel_ready_primitives.definition ../soma/kernel_objects_native.definition ../soma/tty_screen_storage.definition ../soma/tty_stream_storage.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_ready_native

lx/kernel_ready_native.mli: lx/kernel_ready_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_ready_native

lx/pinbox_hunks_native.ml: ../soma/pinbox_hunks_native.soma ../soma/pinbox_hunks_native.exp ../soma/pinbox_hunks_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/textutil_diff_command.mli
	python3 ../soma/generate-allocator.py --module pinbox_hunks_native

lx/pinbox_hunks_native.mli: lx/pinbox_hunks_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_hunks_native

lx/kernel_descriptor_native.ml: ../soma/kernel_descriptor_native.soma ../soma/kernel_descriptor_native.exp ../soma/kernel_descriptor_primitives.definition ../soma/kernel_objects_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_descriptor.mli
	python3 ../soma/generate-allocator.py --module kernel_descriptor_native

lx/kernel_descriptor_native.mli: lx/kernel_descriptor_native.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_descriptor_native

lx/search_root_runtime.ml: ../soma/search_root_runtime.soma ../soma/search_root_runtime.exp ../soma/search_root_primitives.definition ../soma/search_owned.definition ../soma/search_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/search_command_native.mli lx/search_output.mli
	python3 ../soma/generate-allocator.py --module search_root_runtime

lx/search_root_runtime.mli: lx/search_root_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_root_runtime

lx/shell_runtime_scope.ml: ../soma/shell_runtime_scope.soma ../soma/shell_runtime_scope.exp ../soma/shell_runtime_scope_primitives.definition ../soma/shell_io_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/shell_runtime.mli lx/shell_io.mli
	python3 ../soma/generate-allocator.py --module shell_runtime_scope

lx/shell_runtime_scope.mli: lx/shell_runtime_scope.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_runtime_scope

lx/vfs_root_runtime.ml: ../soma/vfs_projection_primitives.definition ../soma/vfs_content_native.definition ../soma/vfs_path_native.definition ../soma/vfs_path_primitives.definition ../soma/vfs_root_runtime.soma ../soma/vfs_root_runtime.exp ../soma/vfs_root_native.definition ../soma/vfs_storage_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/vfs_creation.mli lx/vfs_storage.mli lx/vfs_projection.mli lx/vfs_content.mli lx/vfs_path.mli lx/vfs_path_runtime.mli
	python3 ../soma/generate-allocator.py --module vfs_root_runtime

lx/vfs_root_runtime.mli: lx/vfs_root_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module vfs_root_runtime

lx/vfs_path_runtime.ml: ../soma/vfs_path_runtime.soma ../soma/vfs_path_runtime.exp ../soma/vfs_storage_native.definition ../soma/vfs_path_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/vfs_path.mli lx/vfs_storage.mli
	python3 ../soma/generate-allocator.py --module vfs_path_runtime

lx/vfs_path_runtime.mli: lx/vfs_path_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module vfs_path_runtime

lx/shell_runtime_top.ml: ../soma/shell_runtime_top.soma ../soma/shell_runtime_top.exp ../soma/shell_io_native.definition ../soma/shell_runtime_top_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/shell_state.mli lx/shell_runtime.mli
	python3 ../soma/generate-allocator.py --module shell_runtime_top

lx/shell_runtime_top.mli: lx/shell_runtime_top.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_runtime_top

lx/pinbox_bid_runtime.ml: ../soma/pinbox_bid_runtime.soma ../soma/pinbox_bid_runtime.exp ../soma/pinbox_bid_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/pinbox_archive.mli lx/pinbox_bid.mli
	python3 ../soma/generate-allocator.py --module pinbox_bid_runtime

lx/pinbox_bid_runtime.mli: lx/pinbox_bid_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_bid_runtime

lx/textutil_frontend_catalog.ml: ../soma/textutil_frontend_catalog.soma ../soma/textutil_frontend_catalog.exp ../soma/textutil_frontend_catalog_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/textutil_options.mli lx/textutil_frontend.mli
	python3 ../soma/generate-allocator.py --module textutil_frontend_catalog

lx/textutil_frontend_catalog.mli: lx/textutil_frontend_catalog.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_frontend_catalog

lx/textutil_timestamp.ml: ../soma/textutil_timestamp.soma ../soma/textutil_timestamp.exp ../soma/textutil_timestamp_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_timestamp

lx/textutil_timestamp.mli: lx/textutil_timestamp.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module textutil_timestamp

lx/boot_layout_runtime.ml: ../soma/boot_layout_runtime.soma ../soma/boot_layout_runtime.exp ../soma/vfs_storage_native.definition ../soma/boot_layout_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/boot_layout.mli
	python3 ../soma/generate-allocator.py --module boot_layout_runtime

lx/boot_layout_runtime.mli: lx/boot_layout_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_layout_runtime

lx/kernel_public_object.ml: ../soma/kernel_public_object.soma ../soma/kernel_public_object.exp ../soma/kernel_objects_native.definition ../soma/kernel_public_object_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_objects.mli
	python3 ../soma/generate-allocator.py --module kernel_public_object

lx/kernel_public_object.mli: lx/kernel_public_object.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_public_object

lx/shell_expand_runtime.ml: ../soma/shell_expand_runtime.soma ../soma/shell_expand_runtime.exp ../soma/shell_expand_public.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/shell_expand.mli
	python3 ../soma/generate-allocator.py --module shell_expand_runtime

lx/shell_expand_runtime.mli: lx/shell_expand_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_expand_runtime

lx/kernel_process_access.ml: ../soma/kernel_process_access.soma ../soma/kernel_process_access.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_process_access_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_process.mli
	python3 ../soma/generate-allocator.py --module kernel_process_access

lx/kernel_process_access.mli: lx/kernel_process_access.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_process_access

lx/search_output_runtime.ml: ../soma/search_output_runtime.soma ../soma/search_output_runtime.exp ../soma/search_owned.definition ../soma/search_match_owned.definition ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/cmd_root_native.definition ../soma/search_output_runtime_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/search_output.mli lx/search_root_runtime.mli
	python3 ../soma/generate-allocator.py --module search_output_runtime

lx/search_output_runtime.mli: lx/search_output_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_output_runtime

lx/shell_scope_provider.ml: ../soma/shell_scope_provider.soma ../soma/shell_scope_provider.exp ../soma/shell_io_native.definition ../soma/shell_scope_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/shell_scope.mli lx/shell_state.mli
	python3 ../soma/generate-allocator.py --module shell_scope_provider

lx/shell_scope_provider.mli: lx/shell_scope_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_scope_provider

lx/search_public_root.ml: ../soma/search_public_root.soma ../soma/search_public_root.exp ../soma/search_owned.definition ../soma/search_native.definition ../soma/search_match_owned.definition ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/cmd_root_native.definition ../soma/search_public_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/search_output_runtime.mli lx/search_select.mli lx/search_root_runtime.mli
	python3 ../soma/generate-allocator.py --module search_public_root
	python3 ../soma/generate-allocator.py --module search_public_facade

lx/search_public_root.mli: lx/search_public_root.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module search_public_root

lx/kernel_network_storage.ml: ../soma/kernel_network_storage.soma ../soma/kernel_network_storage.exp ../soma/kernel_objects_native.definition ../soma/kernel_network_storage_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_network.mli lx/kernel_objects.mli
	python3 ../soma/generate-allocator.py --module kernel_network_storage

lx/kernel_network_storage.mli: lx/kernel_network_storage.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_network_storage

lx/pinbox_public_types.rendered: ../soma/pinbox_public_types.soma ../soma/pinbox_public_types.exp ../soma/pinbox_public_types_primitives.definition ../soma/pinbox_json.soma ../soma/pinbox_json.exp ../soma/pinbox_config.soma ../soma/pinbox_config.exp ../soma/pinbox_archive.soma ../soma/pinbox_archive.exp ../soma/pinbox_json_primitives.definition ../soma/pinbox_config_native.definition ../soma/pinbox_archive_primitives.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module pinbox_public_types

lx/pinbox.ml: ../soma/shell_words.soma ../soma/shell_words.exp ../soma/pinbox_public_types_primitives.definition ../soma/pinbox_failf_publication.definition ../soma/pinbox_publication.definition ../soma/pinbox_public_recipe.soma ../soma/pinbox_public_recipe.exp lx/pinbox_public_types.rendered ../soma/pinbox_archive_primitives.definition ../soma/pinbox_config_native.definition ../soma/pinbox_protocol_native.definition ../soma/pinbox_command_native.definition ../soma/pinbox_frontend_primitives.definition ../soma/pinbox_bid_primitives.definition ../soma/pinbox_root_runtime.soma ../soma/pinbox_root_runtime.exp ../soma/pinbox_root_native.definition ../soma/pinbox_json_primitives.definition ../soma/pinbox_transport_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/pinbox_json.mli lx/pinbox_json_native.mli lx/pinbox_config.mli lx/pinbox_archive.mli lx/pinbox_protocol.mli lx/pinbox_command.mli lx/pinbox_wait.mli lx/pinbox_frontend.mli lx/pinbox_persistence.mli lx/pinbox_transport_runtime.mli lx/pinbox_bid_runtime.mli ../soma/pinbox_public_bindings.definition
	python3 ../soma/generate-allocator.py --module pinbox_root_runtime

lx/pinbox_transport_runtime.ml: ../soma/pinbox_transport_runtime.soma ../soma/pinbox_transport_runtime.exp ../soma/pinbox_transport_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/pinbox_config.mli lx/pinbox_protocol.mli
	python3 ../soma/generate-allocator.py --module pinbox_transport_runtime

lx/pinbox_transport_runtime.mli: lx/pinbox_transport_runtime.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module pinbox_transport_runtime

lx/kernel_memory_provider.ml: ../soma/kernel_memory_provider.soma ../soma/kernel_memory_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_memory_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_memory.mli lx/kernel_policy.mli
	python3 ../soma/generate-allocator.py --module kernel_memory_provider

lx/kernel_memory_provider.mli: lx/kernel_memory_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_memory_provider

lx/shell_path_provider.ml: ../soma/shell_path_provider.soma ../soma/shell_path_provider.exp ../soma/shell_io_native.definition ../soma/vfs_storage_native.definition ../soma/shell_path_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/shell_path_io.mli
	python3 ../soma/generate-allocator.py --module shell_path_provider

lx/shell_path_provider.mli: lx/shell_path_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_path_provider


dist/agent.hvt test: lx/boot_outer_flow.ml lx/boot_outer_flow.mli

lx/boot_outer_flow.ml: ../soma/boot_outer_flow.soma ../soma/boot_outer_flow.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_flow

lx/boot_outer_flow.mli: lx/boot_outer_flow.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module boot_outer_flow


dist/agent.hvt test: boot_outer_net.ml

boot_outer_net.ml: lx/boot_outer_net.rendered
	cp $< $@

lx/boot_outer_net.rendered: ../soma/boot_outer_net.soma ../soma/boot_outer_net.exp ../soma/boot_outer_net_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_net


dist/agent.hvt test: boot_outer_arguments.ml

boot_outer_arguments.ml: lx/boot_outer_arguments.rendered
	cp $< $@

lx/boot_outer_arguments.rendered: ../soma/boot_console_recipe.soma ../soma/boot_console_recipe.exp ../soma/boot_outer_arguments.soma ../soma/boot_outer_arguments.exp ../soma/boot_outer_arguments_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_arguments


dist/agent.hvt test: boot_outer_setup.ml

boot_outer_setup.ml: lx/boot_outer_setup.rendered
	cp $< $@

lx/boot_outer_setup.rendered: ../soma/boot_outer_setup.soma ../soma/boot_outer_setup.exp ../soma/boot_outer_setup_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_setup


dist/agent.hvt test: boot_outer_services.ml

boot_outer_services.ml: lx/boot_outer_services.rendered
	cp $< $@

lx/boot_outer_services.rendered: ../soma/boot_outer_services.soma ../soma/boot_outer_services.exp ../soma/boot_outer_services_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_services


dist/agent.hvt test: boot_outer_execution.ml boot_outer_logging.ml

boot_outer_execution.ml: lx/boot_outer_execution.rendered
	cp $< $@

boot_outer_logging.ml: lx/boot_outer_logging.rendered
	cp $< $@

lx/boot_outer_execution.rendered: ../soma/boot_outer_execution.soma ../soma/boot_outer_execution.exp ../soma/boot_outer_execution_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_execution

lx/boot_outer_logging.rendered: ../soma/boot_outer_logging.soma ../soma/boot_outer_logging.exp ../soma/boot_outer_logging_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_logging


dist/agent.hvt test: unikernel.ml

unikernel.ml: lx/boot_outer_coordinator.rendered
	cp $< $@

lx/boot_outer_coordinator.rendered: ../soma/boot_outer_unit.soma ../soma/boot_outer_unit.exp ../soma/boot_outer_publication.definition ../soma/boot_outer_coordinator.soma ../soma/boot_outer_coordinator.exp ../soma/boot_outer_coordinator_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module boot_outer_coordinator

lx/textutil_public_types.rendered: ../soma/textutil_publication.definition ../soma/textutil_public_types.soma ../soma/textutil_public_types.exp ../soma/textutil_public_types_primitives.definition ../soma/diff_file.definition ../soma/diff_execute.definition ../soma/textutil_sort_types.definition ../soma/textutil_sort_adapter_primitives.definition ../soma/shell_words.soma ../soma/shell_words.exp ../soma/shell_scan.soma ../soma/shell_scan.exp ../soma/shell_glob.soma ../soma/shell_glob.exp ../soma/textutil_core.soma ../soma/textutil_core.exp ../soma/textutil_diff.soma ../soma/textutil_diff.exp ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module textutil_public_types

lx/textutil.ml: lx/textutil_public_types.rendered ../soma/textutil_root_runtime.soma ../soma/textutil_root_runtime.exp ../soma/textutil_root_native.definition ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/cmd_root_native.definition ../soma/vfs_storage_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/textutil_frontend.mli lx/textutil_frontend_catalog.mli lx/textutil_options.mli lx/textutil_sort_native.mli lx/textutil_diff_format.mli lx/textutil_diff.mli
	python3 ../soma/generate-allocator.py --module textutil_root_runtime

lx/shell_external_provider.ml: ../soma/shell_external_provider.soma ../soma/shell_external_provider.exp ../soma/shell_io_native.definition ../soma/shell_external_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/shell_runtime.mli
	python3 ../soma/generate-allocator.py --module shell_external_provider

lx/shell_external_provider.mli: lx/shell_external_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_external_provider

lx/kernel_high_provider.ml: ../soma/kernel_high_provider.soma ../soma/kernel_high_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/guest_layout_native.definition ../soma/kernel_high_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_high_init.mli lx/kernel_process.mli lx/kernel_memory.mli
	python3 ../soma/generate-allocator.py --module kernel_high_provider

lx/kernel_high_provider.mli: lx/kernel_high_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_high_provider

lx/shell_state_builtins.ml: ../soma/shell_state_builtins.soma ../soma/shell_state_builtins.exp ../soma/shell_io_native.definition ../soma/shell_state_builtins_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_state_builtins

lx/shell_state_builtins.mli: lx/shell_state_builtins.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_state_builtins

lx/shell_command_tools.ml: ../soma/shell_command_tools.soma ../soma/shell_command_tools.exp ../soma/shell_io_native.definition ../soma/shell_command_tools_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_command_tools

lx/shell_command_tools.mli: lx/shell_command_tools.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_command_tools

lx/kernel_network_provider.ml: ../soma/kernel_network_provider.soma ../soma/kernel_network_provider.exp ../soma/kernel_objects_native.definition ../soma/kernel_network_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_network_provider

lx/kernel_network_provider.mli: lx/kernel_network_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_network_provider

lx/shell_mutation_provider.ml: ../soma/shell_mutation_provider.soma ../soma/shell_mutation_provider.exp ../soma/shell_io_native.definition ../soma/vfs_storage_native.definition ../soma/shell_mutation_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_mutation_provider

lx/shell_mutation_provider.mli: lx/shell_mutation_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_mutation_provider

lx/kernel_object_provider.ml: ../soma/kernel_object_provider.soma ../soma/kernel_object_provider.exp ../soma/kernel_objects_native.definition ../soma/kernel_object_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_object_provider

lx/kernel_object_provider.mli: lx/kernel_object_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_object_provider

lx/kernel_creation_provider.ml: ../soma/kernel_creation_provider.soma ../soma/kernel_creation_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_creation_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_creation_provider

lx/kernel_creation_provider.mli: lx/kernel_creation_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_creation_provider

lx/shell_script.ml: ../soma/shell_script.soma ../soma/shell_script.exp ../soma/shell_script_native.definition ../soma/shell_io_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_script

lx/shell_script.mli: lx/shell_script.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_script

lx/shell_script_fields.ml: ../soma/shell_script_fields.soma ../soma/shell_script_fields.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_fields_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_script_fields

lx/shell_script_fields.mli: lx/shell_script_fields.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_script_fields

lx/shell_script_substitution.ml: ../soma/shell_script_substitution.soma ../soma/shell_script_substitution.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_substitution_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_script_substitution

lx/shell_script_substitution.mli: lx/shell_script_substitution.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_script_substitution

lx/shell_script_redirection.ml: ../soma/shell_script_redirection.soma ../soma/shell_script_redirection.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_fields_native.definition ../soma/shell_script_redirection_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_script_redirection

lx/shell_script_redirection.mli: lx/shell_script_redirection.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_script_redirection

lx/shell_script_simple.ml: ../soma/shell_script_simple.soma ../soma/shell_script_simple.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_fields_native.definition ../soma/shell_script_redirection_native.definition ../soma/shell_script_simple_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_script_simple

lx/shell_script_simple.mli: lx/shell_script_simple.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_script_simple

lx/kernel_lifecycle_provider.ml: ../soma/kernel_lifecycle_provider.soma ../soma/kernel_lifecycle_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_lifecycle_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_lifecycle_provider

lx/kernel_lifecycle_provider.mli: lx/kernel_lifecycle_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_lifecycle_provider


dist/agent.hvt test: lx/shell_read_completion.ml lx/shell_read_completion.mli

lx/shell_read_completion.ml: ../soma/shell_read_completion.soma ../soma/shell_read_completion.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_fields_native.definition ../soma/shell_read_completion_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_read_completion

lx/shell_read_completion.mli: lx/shell_read_completion.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_read_completion

lx/kernel_clone_provider.ml: ../soma/kernel_clone_provider.soma ../soma/kernel_clone_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/guest_layout_native.definition ../soma/kernel_clone_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_clone_provider

lx/kernel_clone_provider.mli: lx/kernel_clone_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_clone_provider

lx/kernel_image_logging.ml: ../soma/kernel_image_logging.soma ../soma/kernel_image_logging.exp ../soma/kernel_image_logging_native.definition ../soma/kernel_runtime_logging_primitives.definition ../soma/kernel_proc_layout_native.definition ../soma/kernel_process.soma ../soma/kernel_process.exp ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_process.mli
	python3 ../soma/generate-allocator.py --module kernel_image_logging

lx/kernel_image_logging.mli: lx/kernel_image_logging.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_image_logging

dist/agent.hvt test: lx/kernel_image_logging.ml lx/kernel_image_logging.mli

lx/kernel_runtime_logging.ml: ../soma/kernel_runtime_logging.soma ../soma/kernel_runtime_logging.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_runtime_logging_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/kernel_deferred_logging_primitives.definition
	python3 ../soma/generate-allocator.py --module kernel_runtime_logging

lx/kernel_runtime_logging.mli: lx/kernel_runtime_logging.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_runtime_logging

lx/shell_checked_commands.ml: ../soma/shell_checked_commands.soma ../soma/shell_checked_commands.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_fields_native.definition ../soma/vfs_storage_native.definition ../soma/shell_checked_commands_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_checked_commands

lx/shell_checked_commands.mli: lx/shell_checked_commands.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_checked_commands

lx/shell_launch_provider.ml: ../soma/shell_launch_provider.soma ../soma/shell_launch_provider.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_fields_native.definition ../soma/shell_launch_provider_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_launch_provider

lx/shell_launch_provider.mli: lx/shell_launch_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_launch_provider

lx/shell_inspection_provider.ml: ../soma/shell_inspection_provider.soma ../soma/shell_inspection_provider.exp ../soma/shell_io_native.definition ../soma/vfs_storage_native.definition ../soma/shell_inspection_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_inspection_provider

lx/shell_inspection_provider.mli: lx/shell_inspection_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_inspection_provider

lx/kernel_program_storage.ml: ../soma/kernel_program_storage.soma ../soma/kernel_program_storage.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_objects_native.definition ../soma/vfs_storage_native.definition ../soma/kernel_program_storage_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_program_storage

lx/kernel_program_storage.mli: lx/kernel_program_storage.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_program_storage

lx/shell_scanner_provider.ml: ../soma/shell_scanner_provider.soma ../soma/shell_scanner_provider.exp ../soma/shell_scanner_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_scanner_provider

lx/shell_scanner_provider.mli: lx/shell_scanner_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_scanner_provider

lx/kernel_image_provider.ml: ../soma/kernel_image_provider.soma ../soma/kernel_image_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/guest_layout_native.definition ../soma/kernel_image_storage_native.definition ../soma/kernel_image_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_image_provider

lx/kernel_image_provider.mli: lx/kernel_image_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_image_provider

lx/kernel_mapping_provider.ml: ../soma/kernel_mapping_provider.soma ../soma/kernel_mapping_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_objects_native.definition ../soma/vfs_storage_native.definition ../soma/kernel_mapping_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_mapping_provider

lx/kernel_mapping_provider.mli: lx/kernel_mapping_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_mapping_provider

lx/kernel_runtime_provider.ml: ../soma/kernel_runtime_provider.soma ../soma/kernel_runtime_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/guest_layout_native.definition ../soma/kernel_runtime_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_runtime_provider

lx/kernel_runtime_provider.mli: lx/kernel_runtime_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_runtime_provider

lx/kernel_signal_provider.ml: ../soma/kernel_signal_provider.soma ../soma/kernel_signal_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/process_wait_protocol.definition ../soma/kernel_signal_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_signal_provider

lx/kernel_signal_provider.mli: lx/kernel_signal_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_signal_provider

lx/kernel_exec_elf.ml: ../soma/kernel_exec_elf.soma ../soma/kernel_exec_elf.exp ../soma/kernel_exec_elf_native.definition ../soma/kernel_proc_layout_native.definition ../soma/elf_root_runtime.soma ../soma/elf_root_runtime.exp ../soma/vfs_storage_native.definition ../soma/elf_layout_native.definition ../soma/elf_root_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/elf.ml
	python3 ../soma/generate-allocator.py --module kernel_exec_elf

lx/kernel_exec_elf.mli: lx/kernel_exec_elf.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_exec_elf

dist/agent.hvt test: lx/kernel_exec_elf.ml lx/kernel_exec_elf.mli

lx/kernel_exec_provider.ml: ../soma/kernel_exec_provider.soma ../soma/kernel_exec_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/vfs_storage_native.definition ../soma/elf_layout_native.definition ../soma/exec_callables.definition ../soma/kernel_exec_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_exec_provider

lx/kernel_exec_provider.mli: lx/kernel_exec_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_exec_provider

lx/kernel_descriptor_provider.ml: ../soma/kernel_descriptor_provider.soma ../soma/kernel_descriptor_provider.exp ../soma/kernel_objects_native.definition ../soma/tty_screen_storage.definition ../soma/tty_stream_storage.definition ../soma/kernel_descriptor_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_descriptor_provider

lx/kernel_descriptor_provider.mli: lx/kernel_descriptor_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_descriptor_provider

lx/shell_vfs_commands.ml: ../soma/shell_vfs_commands.soma ../soma/shell_vfs_commands.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_script_fields_native.definition ../soma/vfs_storage_native.definition ../soma/shell_vfs_commands_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_vfs_commands

lx/shell_vfs_commands.mli: lx/shell_vfs_commands.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_vfs_commands

lx/kernel_service_provider.ml: ../soma/kernel_service_provider.soma ../soma/kernel_service_provider.exp ../soma/process_wait_protocol.definition ../soma/kernel_service_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_service_provider

lx/kernel_service_provider.mli: lx/kernel_service_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_service_provider

lx/shell_patch_provider.ml: ../soma/shell_patch_provider.soma ../soma/shell_patch_provider.exp ../soma/shell_io_native.definition ../soma/vfs_storage_native.definition ../soma/shell_patch_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_patch_provider

lx/shell_patch_provider.mli: lx/shell_patch_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_patch_provider

lx/kernel_transport_provider.ml: ../soma/kernel_transport_provider.soma ../soma/kernel_transport_provider.exp ../soma/net_state_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_transport_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_transport_provider

lx/kernel_transport_provider.mli: lx/kernel_transport_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_transport_provider

lx/kernel_io_effect_provider.ml: ../soma/kernel_io_effect_provider.soma ../soma/kernel_io_effect_provider.exp ../soma/kernel_objects_native.definition ../soma/vfs_storage_native.definition ../soma/process_wait_protocol.definition ../soma/kernel_io_effect_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_io_effect_provider

lx/kernel_io_effect_provider.mli: lx/kernel_io_effect_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_io_effect_provider

lx/kernel_network_effects.ml: ../soma/kernel_network_effects.soma ../soma/kernel_network_effects.exp ../soma/kernel_objects_native.definition ../soma/kernel_proc_layout_native.definition ../soma/network_protocol.definition ../soma/net_state_native.definition ../soma/kernel_network_effects_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/kernel_network_root_labels.definition
	python3 ../soma/generate-allocator.py --module kernel_network_effects

lx/kernel_network_effects.mli: lx/kernel_network_effects.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_network_effects

lx/shell_public_providers.ml: ../soma/shell_public_providers.soma ../soma/shell_public_providers.exp ../soma/shell_io_native.definition ../soma/shell_script_native.definition ../soma/shell_arith_primitives.definition ../soma/shell_expand_public.definition ../soma/vfs_storage_native.definition ../soma/shell_public_providers_native.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_public_providers

lx/shell_public_providers.mli: lx/shell_public_providers.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_public_providers

lx/shell_lookup_provider.ml: ../soma/shell_lookup_provider.soma ../soma/shell_lookup_provider.exp ../soma/shell_io_native.definition ../soma/shell_lookup_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_lookup_provider

lx/shell_lookup_provider.mli: lx/shell_lookup_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_lookup_provider

lx/kernel_flow_provider.ml: ../soma/kernel_flow_provider.soma ../soma/kernel_flow_provider.exp ../soma/net_state_native.definition ../soma/kernel_objects_native.definition ../soma/kernel_flow_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_flow_provider

lx/kernel_flow_provider.mli: lx/kernel_flow_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_flow_provider

lx/kernel_program_provider.ml: ../soma/kernel_program_provider.soma ../soma/kernel_program_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_objects_native.definition ../soma/vfs_storage_native.definition ../soma/kernel_program_storage_primitives.definition ../soma/shell_io_native.definition ../soma/kernel_program_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py ../soma/kernel_program_labels.definition
	python3 ../soma/generate-allocator.py --module kernel_program_provider

lx/kernel_program_provider.mli: lx/kernel_program_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_program_provider

lx/shell_command_envelope_provider.ml: ../soma/shell_command_envelope_provider.soma ../soma/shell_command_envelope_provider.exp ../soma/shell_io_native.definition ../soma/vfs_storage_native.definition ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/cmd_root_native.definition ../soma/shell_command_envelope_primitives.definition ../soma/shell_command_envelope_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_command_envelope_provider

lx/shell_command_envelope_provider.mli: lx/shell_command_envelope_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_command_envelope_provider

lx/shell_text_provider.ml: ../soma/shell_text_provider.soma ../soma/shell_text_provider.exp ../soma/shell_text_provider_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_text_provider

lx/shell_text_provider.mli: lx/shell_text_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_text_provider

lx/kernel_runtime_slots.ml: ../soma/kernel_runtime_slots.soma ../soma/kernel_runtime_slots.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_image_storage_native.definition ../soma/kernel_runtime_slots_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_runtime_slots

lx/kernel_runtime_slots.mli: lx/kernel_runtime_slots.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_runtime_slots

lx/kernel_descriptor_api.ml: ../soma/kernel_descriptor_api.soma ../soma/kernel_descriptor_api.exp ../soma/kernel_objects_native.definition ../soma/kernel_proc_layout_native.definition ../soma/tty_screen_storage.definition ../soma/tty_stream_storage.definition ../soma/kernel_descriptor_provider_primitives.definition ../soma/kernel_descriptor_api_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_descriptor_api

lx/kernel_descriptor_api.mli: lx/kernel_descriptor_api.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_descriptor_api

lx/kernel_guest_services.ml: ../soma/kernel_guest_services.soma ../soma/kernel_guest_services.exp ../soma/kernel_guest_services_native.definition ../soma/kernel_proc_layout_native.definition ../soma/kernel_service_provider.exp ../soma/kernel_service_provider.soma ../soma/kernel_service_provider_primitives.definition ../soma/kernel_wait_root.exp ../soma/kernel_wait_root.soma ../soma/kernel_wait_root_primitives.definition ../soma/process_wait_protocol.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_wait_root.mli lx/kernel_service_provider.mli
	python3 ../soma/generate-allocator.py --module kernel_guest_services

lx/kernel_guest_services.mli: lx/kernel_guest_services.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_guest_services

dist/agent.hvt test: lx/kernel_guest_services.ml lx/kernel_guest_services.mli

lx/kernel_wait_root.ml: ../soma/kernel_wait_root.soma ../soma/kernel_wait_root.exp ../soma/kernel_proc_layout_native.definition ../soma/process_wait_protocol.definition ../soma/kernel_wait_root_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_wait_root

lx/kernel_wait_root.mli: lx/kernel_wait_root.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_wait_root

lx/kernel_machine_provider.ml: ../soma/kernel_machine_provider.soma ../soma/kernel_machine_provider.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_machine_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_machine_provider

lx/kernel_machine_provider.mli: lx/kernel_machine_provider.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_machine_provider

lx/shell_script_entry.ml: ../soma/shell_script_entry.soma ../soma/shell_script_entry.exp ../soma/shell_io_native.definition ../soma/shell_script_entry_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_script_entry

lx/shell_script_entry.mli: lx/shell_script_entry.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_script_entry

lx/shell_mutual_entry.ml: ../soma/shell_mutual_entry.soma ../soma/shell_mutual_entry.exp ../soma/shell_io_native.definition ../soma/shell_mutual_entry_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_mutual_entry

lx/shell_mutual_entry.mli: lx/shell_mutual_entry.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_mutual_entry

lx/kernel_root_base.ml: ../soma/kernel_root_base.soma ../soma/kernel_root_base.exp ../soma/kernel_proc_layout_native.definition ../soma/kernel_root_base_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module kernel_root_base

lx/kernel_root_base.mli: lx/kernel_root_base.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_root_base


lx/shell_script_runners.ml: ../soma/shell_script_runners.soma ../soma/shell_script_runners.exp ../soma/shell_script_runners_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module shell_script_runners

lx/shell_script_runners.mli: lx/shell_script_runners.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module shell_script_runners

dist/agent.hvt test: lx/shell_script_runners.ml lx/shell_script_runners.mli


lx/kernel_memory_root.ml: ../soma/kernel_memory_root.soma ../soma/kernel_memory_root.exp ../soma/kernel_proc_layout_native.definition ../soma/guest_layout_native.definition ../soma/kernel_memory_provider_primitives.definition ../soma/kernel_high_provider_primitives.definition ../soma/kernel_memory_root_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py lx/kernel_memory.mli
	python3 ../soma/generate-allocator.py --module kernel_memory_root

lx/kernel_memory_root.mli: lx/kernel_memory_root.ml
	@test -f $@ || python3 ../soma/generate-allocator.py --module kernel_memory_root

dist/agent.hvt test: lx/kernel_memory_root.ml lx/kernel_memory_root.mli

# Public VFS declarations are one whole compiler publication, separate from its engine.
lx/vfs.ml: lx/vfs_root_runtime.ml lx/vfs_root_runtime.mli ../soma/vfs_storage.soma ../soma/vfs_storage.exp ../soma/vfs_creation.soma ../soma/vfs_creation.exp ../soma/vfs_projection.soma ../soma/vfs_projection.exp ../soma/vfs_content.soma ../soma/vfs_content.exp ../soma/vfs_path.soma ../soma/vfs_path.exp ../soma/vfs_path_runtime.soma ../soma/vfs_path_runtime.exp ../soma/vfs_root_runtime.soma ../soma/vfs_root_runtime.exp ../soma/vfs_public_facade.soma ../soma/vfs_public_facade.exp ../soma/vfs_publication.definition ../soma/vfs_storage_native.definition ../soma/vfs_root_native.definition ../soma/vfs_projection_primitives.definition ../soma/vfs_content_native.definition ../soma/vfs_path_native.definition ../soma/vfs_path_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module vfs_public_facade

lx/search.ml: lx/search_public_root.ml lx/search_public_root.mli lx/search_select.mli ../soma/shell_words.soma ../soma/shell_words.exp ../soma/search_select.soma ../soma/search_select.exp ../soma/search_public_root.soma ../soma/search_public_root.exp ../soma/search_public_facade.soma ../soma/search_public_facade.exp ../soma/search_publication.definition ../soma/search_select_primitives.definition ../soma/search_owned.definition ../soma/search_native.definition ../soma/search_match_owned.definition ../soma/cmd_path_native.definition ../soma/cmd_path_primitives.definition ../soma/cmd_root_native.definition ../soma/search_public_primitives.definition ../soma/generate-allocator.py ../soma/artifact_origin.py
	python3 ../soma/generate-allocator.py --module search_public_facade
