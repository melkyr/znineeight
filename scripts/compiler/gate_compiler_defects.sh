#!/usr/bin/env bash
set -euo pipefail
# scripts/compiler/gate_compiler_defects.sh <path/to/zig1>
#
# Focused, off-corpus gate for the durable compiler-defect repros. Task 0 pins
# each case to the CURRENT (pre-fix) outcome; each fix task flips only its case
# to the fixed contract. This gate does not touch the corpus/stdlib totals.
#
# Modes:
#   run              compile + linux build + run; stdout must equal <expected>
#   build_fail       compile rc=0, linux build fails; output contains <expected>
#   check_fail       --check fails; stderr contains <expected>
#   emit_contains    -osw dump rc=0; some emitted .c/.h contains <expected>
#   emit_not_contains -osw dump rc=0; no emitted .c/.h contains <expected>
#   emit_line_all    -osw dump rc=0; some emitted .c/.h LINE contains both
#                    <fragment1> and <fragment2>, encoded "<f1>;;<f2>"
#   run_emit         compile + linux build + run, plus emit assertion:
#                    "<stdout> | contains \"<text>\"" or
#                    "<stdout> | not_contains \"<text>\""
#
# usage: scripts/compiler/gate_compiler_defects.sh /tmp/cdf_base/zig1_5_clean

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ZIG1="${1:-}"
[ -n "$ZIG1" ] || { echo "usage: scripts/compiler/gate_compiler_defects.sh <path/to/zig1>" >&2; exit 1; }
[ -x "$ZIG1" ] || { echo "error: zig1 '$ZIG1' is not executable" >&2; exit 1; }
ZIG1="$(cd "$(dirname "$ZIG1")" && pwd)/$(basename "$ZIG1")"

cd "$ROOT"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gate_compiler_defects.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

fail=0
ok()  { echo "[defects] OK   $*"; }
bad() { echo "[defects] FAIL $*" >&2; fail=1; }

# case|entry|mode|expected
TABLE=$(cat <<'TABLE_EOF'
D17|repro/compiler_defects/D17_optional_array_return/main.zig|run|left right
D18|repro/compiler_defects/D18_nested_array_field_store/main.zig|run|0 0
D18_addr|repro/compiler_defects/D18_nested_array_field_store/address_of.zig|run|0 0
D18_idx|repro/compiler_defects/D18_nested_array_field_store/indexed_base_address_of.zig|run|11
D73_chain|repro/mi_matrix/known_excluded/nested_agg_write_ok/sibling_nested_chain.zig|run|5 6
D73_chain_nonzero|repro/mi_matrix/known_excluded/nested_agg_write_ok/sibling_nested_chain_nonzero.zig|run|7 9
D22|repro/compiler_defects/D22_owc_bare_fnptr/main.zig|run|5
D22_cdecl_signature|repro/compiler_defects/D22_owc_bare_fnptr/main.zig|emit_line_all|typedef int (Z98_CDECL *;;_FP_int_int_int)(int, int);
D23|repro/compiler_defects/D23_mingw_fnptr_cast/main.zig|emit_contains|)CreateFileA)
D23_header|repro/compiler_defects/D23_mingw_fnptr_cast/header_covered.zig|emit_contains|= CreateFileA(zT_
D23_header_cast_absent|repro/compiler_defects/D23_mingw_fnptr_cast/header_covered.zig|emit_not_contains|)CreateFileA)
D23_unrelated|repro/compiler_defects/D23_mingw_fnptr_cast/unrelated_include.zig|emit_contains|)CreateFileA)
D23_unrelated_no_direct|repro/compiler_defects/D23_mingw_fnptr_cast/unrelated_include.zig|emit_not_contains|= CreateFileA(zT_
I8_net_os_accept_cast|repro/compiler_defects/I8_net_os_provider/main.zig|emit_contains|)accept_os)
I8_net_os_connect_cast|repro/compiler_defects/I8_net_os_provider/main.zig|emit_contains|)connect_os)
I8_net_os_send_cast|repro/compiler_defects/I8_net_os_provider/main.zig|emit_contains|)send_os)
I8_net_os_recv_cast|repro/compiler_defects/I8_net_os_provider/main.zig|emit_contains|)recv_os)
I8_net_os_select_cast|repro/compiler_defects/I8_net_os_provider/main.zig|emit_contains|)select_os)
I8_net_os_accept_no_direct|repro/compiler_defects/I8_net_os_provider/main.zig|emit_not_contains| = accept_os(
I8_net_os_connect_no_direct|repro/compiler_defects/I8_net_os_provider/main.zig|emit_not_contains| = connect_os(
I8_net_os_send_no_direct|repro/compiler_defects/I8_net_os_provider/main.zig|emit_not_contains| = send_os(
I8_net_os_recv_no_direct|repro/compiler_defects/I8_net_os_provider/main.zig|emit_not_contains| = recv_os(
I8_net_os_select_no_direct|repro/compiler_defects/I8_net_os_provider/main.zig|emit_not_contains| = select_os(
D24|repro/compiler_defects/D24_untyped_nested_array_literal/main.zig|run|3
D25|repro/compiler_defects/D25_fixed_array_return/main.zig|run|2 6
F2_collision|repro/compiler_defects/F2_array_transport/array_result_name_collision.zig|run|5 6 7
F2_exported|repro/compiler_defects/F2_array_transport/exported_array_return.zig|build_fail|declared as function returning an array
F2_extern|repro/compiler_defects/F2_array_transport/extern_array_return.zig|build_fail|declared as function returning an array
D29|repro/mi_matrix/d29_hidden_name_exported_xmod/main.zig|run_emit|7 2 8 | contains "int zT_array_result;"
D29_hidden_signature|repro/mi_matrix/d29_hidden_name_exported_xmod/main.zig|run_emit|7 2 8 | contains " *Z98_array_result"
D29_hidden_ret|repro/mi_matrix/d29_hidden_name_exported_xmod/main.zig|run_emit|7 2 8 | contains "(*Z98_array_result)"
D29_tail_forward|repro/compiler_defects/I9_array_sources/nested_tail_parameter.zig|run_emit| | contains "pass(Z98_array_result, "
D29_no_old_hidden_name|repro/compiler_defects/D25_fixed_array_return/main.zig|run_emit|2 6 | not_contains "zT_array_result"
D29_accepted_export_abi|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/accepted_export_zT_array_result.zig|run_emit|7 2 8 | contains "int zT_array_result;"
D29_accepted_local_param|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/accepted_user_local_param.zig|run_emit|5 6 7 41 42 43 | contains "z_Z98_array_result"
D29_reserved_export_var_module|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_export_var_module.zig|reject_3000|1;;exported symbol name 'Z98_export_var_module' uses compiler-reserved 'Z98_' prefix
D29_reserved_export_const_module|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_export_const_module.zig|reject_3000|1;;exported symbol name 'Z98_export_const_module' uses compiler-reserved 'Z98_' prefix
D29_reserved_export_fn_module|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_export_fn_module.zig|reject_3000|1;;exported symbol name 'Z98_export_fn_module' uses compiler-reserved 'Z98_' prefix
D29_reserved_extern_var_module|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_extern_var_module.zig|reject_3000|1;;extern symbol name 'Z98_extern_var_module' uses compiler-reserved 'Z98_' prefix
D29_reserved_extern_fn_module|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_extern_fn_module.zig|reject_3000|1;;extern symbol name 'Z98_extern_fn_module' uses compiler-reserved 'Z98_' prefix
D29_reserved_export_var_block|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_export_var_block.zig|reject_3000|1;;exported symbol name 'Z98_export_var_block' uses compiler-reserved 'Z98_' prefix
D29_reserved_export_const_block|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_export_const_block.zig|reject_3000|1;;exported symbol name 'Z98_export_const_block' uses compiler-reserved 'Z98_' prefix
D29_reserved_export_fn_block|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_export_fn_block.zig|reject_3000|1;;exported symbol name 'Z98_export_fn_block' uses compiler-reserved 'Z98_' prefix
D29_reserved_extern_var_block|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_extern_var_block.zig|reject_3000|1;;extern symbol name 'Z98_extern_var_block' uses compiler-reserved 'Z98_' prefix
D29_reserved_extern_fn_block|repro/mi_matrix/d29_hidden_name_exported_xmod/regress/reserved_extern_fn_block.zig|reject_3000|1;;extern symbol name 'Z98_extern_fn_block' uses compiler-reserved 'Z98_' prefix
I9_deref_return|repro/compiler_defects/I9_array_sources/deref_return.zig|run|
I9_nested_parameter_return|repro/compiler_defects/I9_array_sources/nested_parameter_return.zig|run|
I9_nested_parameter_local|repro/compiler_defects/I9_array_sources/nested_parameter_local.zig|run|
I9_optional_nested_parameter_return|repro/compiler_defects/I9_array_sources/optional_nested_parameter_return.zig|run|
I9_nested_tail_parameter|repro/compiler_defects/I9_array_sources/nested_tail_parameter.zig|run|
I9_parameter_return|repro/compiler_defects/I9_array_sources/parameter_return.zig|run|
I9_mutable_array_parameter_copy|repro/compiler_defects/I9_array_sources/mutable_array_parameter_copy.zig|run|
I9_zero_length_parameter|repro/compiler_defects/I9_array_sources/zero_length_parameter.zig|run|
I9_tail_field_parameter|repro/compiler_defects/I9_array_sources/tail_field_parameter.zig|run|
I9_field_return|repro/compiler_defects/I9_array_sources/field_return.zig|run|
I9_optional_field_deref_return|repro/compiler_defects/I9_array_sources/optional_field_deref_return.zig|run|
I9_aggregate_variants|repro/compiler_defects/I9_array_sources/aggregate_variants.zig|run|
I9_d18_lvalue_return|repro/compiler_defects/I9_array_sources/d18_lvalue_return.zig|run|
I9_zero_length|repro/compiler_defects/I9_array_sources/zero_length.zig|run|
I9_nested_field_local|repro/compiler_defects/I9_array_sources/nested_field_local.zig|run|
I9_nested_field_call_argument|repro/compiler_defects/I9_array_sources/nested_field_call_argument.zig|run|
I9_indirect_field_return|repro/compiler_defects/I9_array_sources/indirect_field_return.zig|run|
I9_field_local_no_warn|repro/compiler_defects/I9_array_sources/field_local.zig|run_no_warn|source: pointer
I9_async_nested_parameter|repro/compiler_defects/I9_array_sources/async_nested_parameter.zig|run|
D26|repro/compiler_defects/D26_cross_module_fn_alias/main.zig|run|
F4b|repro/compiler_defects/F4b_same_module_extern_alias/main.zig|run|42
H1|repro/compiler_defects/H1_header_declared_extern_alias/main.zig|run|42
D28|repro/mi_matrix/zero_len_array_init_xmod/main.zig|run_emit|0 | not_contains "{  }"
D31_array_param_to_field|repro/mi_matrix/d31_array_param_to_field_xmod/main.zig|run_ok|
D31_nested_array_param_to_field|repro/mi_matrix/d31_nested_array_param_to_field_xmod/main.zig|run_ok|
D31_array_param_to_row|repro/mi_matrix/d31_array_param_to_row_xmod/main.zig|run_ok|
D31_nested_array_param_to_row|repro/mi_matrix/d31_nested_array_param_to_row_xmod/main.zig|run_ok|
D31_array_param_to_ptr_field|repro/mi_matrix/d31_array_param_to_ptr_field_xmod/main.zig|run_ok|
D31_nested_array_param_to_global|repro/mi_matrix/d31_nested_array_param_to_global_xmod/main.zig|run_ok|
D31_array_param_row_copy|repro/mi_matrix/d31_array_param_row_copy_xmod/main.zig|run_ok|
D31_array_param_union_payload|repro/mi_matrix/d31_array_param_union_payload_xmod/main.zig|run_ok|
D31_array_param_to_local|repro/mi_matrix/d31_array_param_to_local_xmod/main.zig|run_ok|
D31_array_param_to_global|repro/mi_matrix/d31_array_param_to_global_xmod/main.zig|run_ok|
D31_array_param_for_value|repro/mi_matrix/d31_array_param_for_value_xmod/main.zig|run_ok|
D31_array_param_optional_field|repro/mi_matrix/d31_array_param_optional_field_xmod/main.zig|run_ok|
D31_stored_source_row_copy|repro/mi_matrix/d31_stored_source_row_copy_xmod/main.zig|run_ok|
D31_stored_source_union_payload|repro/mi_matrix/d31_stored_source_union_payload_xmod/main.zig|run_ok|
D31_stored_source_nested_ptr_field|repro/mi_matrix/d31_stored_source_nested_ptr_field_xmod/main.zig|run_ok|
D31_stored_source_optional_field|repro/mi_matrix/d31_stored_source_optional_field_xmod/main.zig|run_ok|
D31_stored_source_controls|repro/mi_matrix/d31_stored_source_controls_xmod/main.zig|run_ok|
D31_row_sources|repro/mi_matrix/d31_row_sources_xmod/main.zig|run_ok|
D31_value_union_stores|repro/mi_matrix/d31_value_union_stores_xmod/main.zig|run_ok|
D31_ptr_array_destinations|repro/mi_matrix/d31_ptr_array_destinations_xmod/main.zig|run_ok|
D31_ptr_array_tuple_source|repro/mi_matrix/d31_ptr_array_destinations_xmod/tuple_source.zig|dump_fail|internal: array field source is not an array value
D31_async_row_source|repro/compiler_defects/D31_array_copy_sinks/async_row_source.zig|run_ok|
D16_mixed_stmt_switch|repro/mi_matrix/d16_assignment_switch_parity_xmod/mixed_stmt_switch.zig|reject_3000|1;;type mismatch in switch expression -- prong type may not be compatible with the switch expression type
D16_mixed_assign_value|repro/mi_matrix/d16_assignment_switch_parity_xmod/regress/mixed_assign_value.zig|reject_3000|1;;type mismatch in switch expression -- prong type may not be compatible with the switch expression type
D16_mixed_int_bool|repro/mi_matrix/d16_assignment_switch_parity_xmod/regress/mixed_int_bool.zig|reject_3000|1;;type mismatch in switch expression -- prong type may not be compatible with the switch expression type
D16_typed_value_assign|repro/mi_matrix/d16_assignment_switch_parity_xmod/regress/typed_value_assign.zig|reject_3000|1;;type mismatch in switch expression -- prong type may not be compatible with the switch expression type
D16_nested_stmt_i32|repro/mi_matrix/d16_assignment_switch_parity_xmod/regress/nested_stmt_i32.zig|run_ok|
D16_nested_stmt_f32|repro/mi_matrix/d16_assignment_switch_parity_xmod/regress/nested_stmt_f32.zig|run_ok|
D16_nested_stmt_undetermined|repro/mi_matrix/d16_assignment_switch_parity_xmod/regress/nested_stmt_undetermined.zig|run_ok|
D16_assign_block_retained|repro/mi_matrix/d16_assignment_switch_parity_xmod/main.zig|run_ok|
D16_typed_assign_block_retained|repro/mi_matrix/d16_assignment_switch_parity_xmod/typed_assign_block.zig|run_ok|
D16_voiddecl_switchexpr_retained|repro/mi_matrix/voiddecl_switchexpr_xmod/main.zig|run_ok|0
D16_comptime_selector_retained|repro/mi_matrix/d16_assignment_switch_parity_xmod/comptime_selector.zig|reject_3000|1;;type mismatch in switch expression -- prong type may not be compatible with the switch expression type
D16_anyerror_retained|repro/mi_matrix/d16_assignment_switch_parity_xmod/anyerror_type.zig|check_fail|identifier 'anyerror' is not declared or imported in this module
D19_main|repro/mi_matrix/d19_module_type_values_xmod/main.zig|run_no_warn|warning[3023]
D19_module_value|repro/mi_matrix/d19_module_type_values_xmod/probe_module_value.zig|run_warn|1;;warning[3023]: module used as value expression
D19_module_as_value|repro/mi_matrix/module_as_value/main.zig|run_warn|1;;warning[3023]: module used as value expression
D19_type_value|repro/mi_matrix/d19_module_type_values_xmod/probe_type_value.zig|reject_3000|1;;expected value, found type
D19_address_of_module|repro/mi_matrix/d19_module_type_values_xmod/probe_address_of_module.zig|reject_3000|1;;cannot take the address of a module; expected value, found module
D19_missing_member_check|repro/mi_matrix/d19_module_type_values_xmod/probe_bad_member.zig|check_fail|error[3060]: no field or member function named 'nope' in module
D19_missing_member_dump|repro/mi_matrix/d19_module_type_values_xmod/probe_bad_member.zig|dump_fail|error[3060]: no field or member function named 'nope' in module
D19_var_alias|repro/mi_matrix/d19_module_type_values_xmod/regress/var_module_alias.zig|reject_3000|1;;cannot declare mutable variable of module type; use 'const'
D19_var_direct|repro/mi_matrix/d19_module_type_values_xmod/regress/var_module_direct.zig|reject_3000|1;;cannot declare mutable variable of module type; use 'const'
D19_nondiscard_assign|repro/mi_matrix/d19_module_type_values_xmod/regress/nondiscard_assign_member.zig|dump_fail|error[3042]: non-value base expression in field access
D34_catch_consumed_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/main.zig|d34_reject|catch fallback can continue without a value required by this catch
D34_direct_terminators_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/direct_terminators_ok.zig|run_ok|direct-ok
D34_direct_exit_error|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/direct_exit_error.zig|run_rc|23;;handler
D34_direct_return_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/direct_return_ok.zig|run_ok|void-return s=41
D34_effects_discard_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/effects_discard_ok.zig|run_ok|after:2,1
D34_effects_statement_roots_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/effects_statement_roots_ok.zig|run_ok|effects:1
D34_nested_value_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/nested_value_ok.zig|run_ok|s=9
D34_nested_valueless_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/nested_valueless_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_if_branch_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/if_branch_ok.zig|run_ok|s=9
D34_if_branch_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/if_branch_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_if_branch_nested_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/if_branch_nested_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_switch_branch_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/switch_branch_ok.zig|run_ok|s=9
D34_switch_branch_nested_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/switch_branch_nested_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_local_break_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/local_break_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_local_break_value_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/local_break_value_ok.zig|run_ok|s=9
D34_outward_transfer_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/outward_transfer_ok.zig|run_ok|outward
D34_module_annotated_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_annotated_ok.zig|run_ok|s=7
D34_module_annotated_forced_exit_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_annotated_forced_exit_ok.zig|run_rc|23;;module-exit
D34_module_forward_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_forward_ok.zig|run_ok|s=9
D34_module_inferred_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_inferred_ok.zig|run_ok|s=9
D34_module_fold_pruned_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_fold_pruned_ok.zig|run_ok|s=9
D34_module_fold_live_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_fold_live_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_module_wrapper_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_wrapper_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_module_imported_wrapper_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_imported_wrapper_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_wrong_arity_primary|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/wrong_arity_primary.zig|check_fail|error[3061]: expected 1 argument(s), found 0
D34_wrong_binding_primary|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/wrong_binding_primary.zig|dump_fail|identifier 'nope' is not declared or imported in this module
D34_module_fold_missing_primary|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_fold_missing_primary.zig|check_fail|identifier 'd34_missing_name' is not declared or imported in this module
D34_adjacent_try_orelse_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/adjacent_try_orelse_ok.zig|run_ok|a=2 b=5
D34_nested_right_assoc_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/nested_right_assoc_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_nested_right_assoc_discard_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/nested_right_assoc_discard_ok.zig|run_ok|h=1
D34_id_arg_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/id_arg_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_handler_assign_end_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/handler_assign_end_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_handler_prefix_discard_tail_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/handler_prefix_discard_tail_ok.zig|run_ok|s=9
D34_effects_switch_mixed_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/effects_switch_mixed_ok.zig|run_ok|h=1
D34_effects_empty_handler_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/effects_empty_handler_ok.zig|run_ok|ok
D34_switch_const_valueless_else_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/switch_const_valueless_else_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_switch_missing_else_primary|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/switch_missing_else_primary.zig|check_fail|error[3068]: switch must have an 'else' prong
D34_if_runtime_mixed_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/if_runtime_mixed_ok.zig|run_ok|s=9
D34_if_runtime_noelse_effects_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/if_runtime_noelse_effects_ok.zig|run_ok|h=0
D34_if_runtime_noelse_value_primary|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/if_runtime_noelse_value_primary.zig|check_fail|error[3059]: if expression without 'else' cannot be used as a value
D34_return_operand_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/return_operand_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
D34_mismatch_fallback_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/mismatch_fallback_reject.zig|reject_3000|1;;type mismatch in catch fallback -- fallback type may not be compatible with the catch payload type
D34_module_inferred_order_ok|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_inferred_order_ok.zig|run_ok|s=7
D34_module_imported_reexport_wrapper_reject|repro/mi_matrix/d34_catch_noreturn_indirect_xmod/regress/module_imported_reexport_wrapper_reject.zig|reject_3000|1;;catch fallback can continue without a value required by this catch
F1c_tagged_union_no_tag_only|repro/mi_matrix/c89_zeroinit_semantic_tagged_union_elem_payload_xmod/main.zig|emit_not_contains|[_i].tag = 0;
F1c_tagged_union_byte_zero_cast|repro/mi_matrix/c89_zeroinit_semantic_tagged_union_elem_payload_xmod/main.zig|emit_contains|((unsigned char*)&
F1c_tagged_union_byte_zero_sizeof_line|repro/mi_matrix/c89_zeroinit_semantic_tagged_union_elem_payload_xmod/main.zig|emit_line_all|while (_i < sizeof(;;)) {
TABLE_EOF

)

emit_has() {
    local dir="$1" text="$2"
    grep -R -F -q --include='*.c' --include='*.h' -- "$text" "$dir"
}

emit_line_has_all() {
    local dir="$1" first="$2" second="$3"
    grep -R -F --include='*.c' --include='*.h' -- "$first" "$dir" \
        | grep -F -- "$second" >/dev/null
}

dump_case() {
    local id="$1" entry="$2" target="$3"
    local out="$WORK/$id"
    mkdir -p "$out"
    # shellcheck disable=SC2086
    "$ZIG1" -I "$ROOT/sf/src" $target -ffast --output-dir "$out" "$entry" \
        >"$out/dump.log" 2>&1
}

build_case() {
    local id="$1" entry="$2"
    local out="$WORK/$id"
    dump_case "$id" "$entry" "" || return 1
    sh "$out/build_target.sh" linux "$out/main" >"$out/build.log" 2>&1
}

d34_scan_dir() {
    local dir="$1" allow_scratch="$2" label="$3"
    if [ ! -d "$dir" ] || [ -L "$dir" ]; then
        bad "$label missing or not a directory: $dir"
        return
    fi
    while IFS= read -r -d '' path; do
        local rel="${path#$dir/}"
        if [ -L "$path" ]; then
            bad "$label unexpected symlink: $rel"
            continue
        fi
        if [ -d "$path" ]; then
            bad "$label unexpected directory: $rel"
            continue
        fi
        if [ ! -f "$path" ]; then
            bad "$label unexpected non-regular entry: $rel"
            continue
        fi
        if [ -x "$path" ]; then
            bad "$label executable entry: $rel"
            continue
        fi
        local allowed=0
        if [ "$allow_scratch" = "1" ]; then
            case "$rel" in
                .zig1_ast.tmp|.zig1_side.tmp|.zig1_side_iv.tmp|.zig1_extra_ec.tmp|.zig1_extra_er.tmp|.zig1_res.tmp|.zig1_hash.tmp)
                    allowed=1 ;;
            esac
        fi
        if [ "$allowed" -ne 1 ]; then
            bad "$label unexpected entry: $rel"
        fi
    done < <(find "$dir" -mindepth 1 -print0 2>/dev/null)
}

d34_check_log() {
    local log="$1" label="$2" expected_msg="$3"
    local ecount
    ecount="$(grep -c 'error\[' "$log" 2>/dev/null || true)"
    ecount="${ecount:-0}"
    if [ "$ecount" -ne 1 ]; then
        bad "$label expected exactly 1 error line, got $ecount"
        sed -n '1,10p' "$log" >&2
        return
    fi
    if ! grep -Eq "main\\.zig:7:[0-9]+: error\\[3000\\]: ${expected_msg}" "$log"; then
        bad "$label missing error[3000] at R2 handler tail line 7"
        sed -n '1,10p' "$log" >&2
        return
    fi
    if grep -q 'warning\[' "$log" 2>/dev/null; then
        bad "$label unexpected warning diagnostic"
        sed -n '1,10p' "$log" >&2
        return
    fi
    local bad_notes
    bad_notes="$(grep -F 'note:' "$log" 2>/dev/null | grep -vF -- 'call is not proven to leave the catch' || true)"
    if [ -n "$bad_notes" ]; then
        bad "$label unexpected note diagnostic"
        sed -n '1,10p' "$log" >&2
    fi
}

d34_run_reject_case() {
    local id="$1" entry="$2" expected_msg="$3"
    local abs_entry="$ROOT/$entry"
    for flag in -fsafe -ffast; do
        local tag="${flag#-}"
        local base="$WORK/${id}_${tag}"
        mkdir -p "$base/logs"
        local rc=0
        # --check: fresh isolated CWD, no output flag; scratch may land in CWD.
        local check_cwd="$base/check_cwd"
        mkdir -p "$check_cwd"
        rc=0
        ( cd "$check_cwd" && "$ZIG1" -I "$ROOT/sf/src" "$flag" --check "$abs_entry" >"$base/logs/check.out" 2>"$base/logs/check.err" ) || rc=$?
        if [ "$rc" -ne 2 ]; then
            bad "$id $tag check rc '$rc' != 2"
            sed -n '1,10p' "$base/logs/check.err" >&2
        else
            d34_check_log "$base/logs/check.err" "$id $tag check" "$expected_msg"
            d34_scan_dir "$check_cwd" 1 "$id $tag check cwd"
        fi
        # normal emit (-o DIR): fresh isolated CWD and separate precreated destination.
        local emit_cwd="$base/emit_cwd" emit_out="$base/emit_out"
        mkdir -p "$emit_cwd" "$emit_out"
        local emit_inode
        emit_inode="$(stat -c '%d:%i:%F' "$emit_out")"
        rc=0
        ( cd "$emit_cwd" && "$ZIG1" -I "$ROOT/sf/src" "$flag" -o "$emit_out" "$abs_entry" >"$base/logs/emit.out" 2>"$base/logs/emit.err" ) || rc=$?
        if [ "$rc" -ne 2 ]; then
            bad "$id $tag emit rc '$rc' != 2"
            sed -n '1,10p' "$base/logs/emit.err" >&2
        else
            d34_check_log "$base/logs/emit.err" "$id $tag emit" "$expected_msg"
            d34_scan_dir "$emit_cwd" 0 "$id $tag emit cwd"
            d34_scan_dir "$emit_out" 1 "$id $tag emit dest"
            if [ ! -d "$emit_out" ] || [ -L "$emit_out" ] || [ "$(stat -c '%d:%i:%F' "$emit_out")" != "$emit_inode" ]; then
                bad "$id $tag emit destination replaced or no longer a directory"
            fi
        fi
        # dump-c89 --output-dir DIR: fresh isolated CWD and separate precreated destination.
        local dump_cwd="$base/dump_cwd" dump_out="$base/dump_out"
        mkdir -p "$dump_cwd" "$dump_out"
        local dump_inode
        dump_inode="$(stat -c '%d:%i:%F' "$dump_out")"
        rc=0
        ( cd "$dump_cwd" && "$ZIG1" -I "$ROOT/sf/src" "$flag" --dump-c89 --output-dir "$dump_out" "$abs_entry" >"$base/logs/dump.out" 2>"$base/logs/dump.err" ) || rc=$?
        if [ "$rc" -ne 2 ]; then
            bad "$id $tag dump rc '$rc' != 2"
            sed -n '1,10p' "$base/logs/dump.err" >&2
        else
            d34_check_log "$base/logs/dump.err" "$id $tag dump" "$expected_msg"
            d34_scan_dir "$dump_cwd" 0 "$id $tag dump cwd"
            d34_scan_dir "$dump_out" 1 "$id $tag dump dest"
            if [ ! -d "$dump_out" ] || [ -L "$dump_out" ] || [ "$(stat -c '%d:%i:%F' "$dump_out")" != "$dump_inode" ]; then
                bad "$id $tag dump destination replaced or no longer a directory"
            fi
        fi
    done
    if [ "$fail" -eq 0 ]; then
        ok "$id d34_reject both modes rc 2 / one error[3000] / no artifacts"
    fi
}

while IFS='|' read -r id entry mode expected; do
    [ -n "$id" ] || continue
    case "$id" in \#*) continue ;; esac
    out="$WORK/$id"

    case "$mode" in
        run)
            if ! build_case "$id" "$entry"; then
                bad "$id run build failed"; sed -n '1,20p' "$out/build.log" >&2; continue
            fi
            actual="$("$out/main")"
            if [ "$actual" = "$expected" ]; then
                ok "$id run stdout '$actual'"
            else
                bad "$id run stdout '$actual' != '$expected'"
            fi
            ;;
        run_ok)
            if ! build_case "$id" "$entry"; then
                bad "$id run_ok build failed"; sed -n '1,20p' "$out/build.log" >&2; continue
            fi
            rrc=0
            actual="$("$out/main" 2>"$out/run.err")" || rrc=$?
            if [ "$rrc" -ne 0 ]; then
                bad "$id run_ok runtime rc '$rrc' != 0"
            elif [ "$actual" != "$expected" ]; then
                bad "$id run_ok stdout '$actual' != '$expected'"
            else
                ok "$id run_ok rc 0 stdout '$actual'"
            fi
            ;;
        run_no_warn)
            if ! build_case "$id" "$entry"; then
                bad "$id run_no_warn build failed"; sed -n '1,20p' "$out/build.log" >&2; continue
            fi
            actual="$("$out/main")"
            if [ "$actual" != "" ]; then
                bad "$id run_no_warn stdout '$actual' != ''"
            elif grep -F -q -- "$expected" "$out/dump.log"; then
                bad "$id run_no_warn found warning '$expected'"
                grep -F -- "$expected" "$out/dump.log" >&2
            else
                ok "$id run_no_warn stdout '' and no '$expected'"
            fi

            ;;
        run_warn)
            if ! build_case "$id" "$entry"; then
                bad "$id run_warn build failed"; sed -n '1,20p' "$out/build.log" >&2; continue
            fi
            actual="$("$out/main")"
            warn_count="${expected%%;;*}"
            warn_text="${expected#*;;}"
            if [ "$warn_count" = "$expected" ] || [ "$warn_text" = "$expected" ]; then
                bad "$id run_warn malformed '<count>;;<text>' expected '$expected'"
                continue
            fi
            warn_actual="$(grep -F -c -- "$warn_text" "$out/dump.log" 2>/dev/null || true)"
            warn_actual="${warn_actual:-0}"
            if [ "$actual" != "" ]; then
                bad "$id run_warn stdout '$actual' != ''"
            elif grep -F -q -- 'error[' "$out/dump.log"; then
                bad "$id run_warn found error diagnostic"
                sed -n '1,20p' "$out/dump.log" >&2
            elif [ "$warn_actual" -ne "$warn_count" ]; then
                bad "$id run_warn found $warn_actual '$warn_text' want $warn_count"
            else
                ok "$id run_warn stdout '' and $warn_count '$warn_text'"
            fi
            ;;
        build_fail)
            mkdir -p "$out"
            if ! dump_case "$id" "$entry" ""; then
                bad "$id dump rc != 0 (expected a build failure, not a dump failure)"
                sed -n '1,20p' "$out/dump.log" >&2
                continue
            fi
            if sh "$out/build_target.sh" linux "$out/main" >"$out/build.log" 2>&1; then
                bad "$id build unexpectedly succeeded"
                continue
            fi
            if grep -F -q -- "$expected" "$out/build.log"; then
                ok "$id build_fail contains '$expected'"
            else
                bad "$id build_fail missing '$expected'"
                sed -n '1,30p' "$out/build.log" >&2
            fi
            ;;
        check_fail)
            if "$ZIG1" -I "$ROOT/sf/src" --check -ffast "$entry" >"$out.check.log" 2>&1; then
                bad "$id check unexpectedly succeeded"
                continue
            fi
            if grep -F -q -- "$expected" "$out.check.log"; then
                ok "$id check_fail contains '$expected'"
            else
                bad "$id check_fail missing '$expected'"
                sed -n '1,30p' "$out.check.log" >&2
            fi
            ;;
        dump_fail)
            mkdir -p "$out"
            if dump_case "$id" "$entry" ""; then
                bad "$id dump unexpectedly succeeded"
                continue
            fi
            if grep -F -q -- "$expected" "$out/dump.log"; then
                ok "$id dump_fail contains '$expected'"
            else
                bad "$id dump_fail missing '$expected'"
                sed -n '1,30p' "$out/dump.log" >&2
            fi
            ;;
        reject_3000)
            mkdir -p "$out"
            reject_count="${expected%%;;*}"
            reject_msg="${expected#*;;}"
            if [ "$reject_count" = "$expected" ] || [ "$reject_msg" = "$expected" ]; then
                bad "$id reject_3000 malformed '<count>;;<message>' expected '$expected'"
                continue
            fi
            for reject_flag in -ffast -fsafe; do
                reject_tag="${reject_flag#-}"
                reject_dir="$out/$reject_tag"
                mkdir -p "$reject_dir/out"
                if "$ZIG1" -I "$ROOT/sf/src" "$reject_flag" --check "$entry" >"$reject_dir/check.log" 2>&1; then
                    check_rc=0
                else
                    check_rc=$?
                fi
                if "$ZIG1" -I "$ROOT/sf/src" "$reject_flag" --dump-c89 --output-dir "$reject_dir/out" "$entry" >"$reject_dir/dump.log" 2>&1; then
                    dump_rc=0
                else
                    dump_rc=$?
                fi
                reject_c_count="$(find "$reject_dir/out" -maxdepth 1 -type f -name '*.c' 2>/dev/null | wc -l | tr -d ' ')"
                check_e_count="$(grep -c 'error\[3000\]' "$reject_dir/check.log" 2>/dev/null || true)"
                dump_e_count="$(grep -c 'error\[3000\]' "$reject_dir/dump.log" 2>/dev/null || true)"
                if [ "$check_rc" -eq 2 ] && [ "$dump_rc" -eq 2 ] && \
                   [ "$reject_c_count" -eq 0 ] && \
                   [ "$check_e_count" -eq "$reject_count" ] && \
                   [ "$dump_e_count" -eq "$reject_count" ] && \
                   grep -F -q -- "error[3000]: $reject_msg" "$reject_dir/check.log" && \
                   grep -F -q -- "error[3000]: $reject_msg" "$reject_dir/dump.log"; then
                    ok "$id reject_3000 $reject_tag rc 2/0C/$reject_count error[3000]"
                else
                    bad "$id reject_3000 $reject_tag check=$check_rc dump=$dump_rc c=$reject_c_count check_e=$check_e_count dump_e=$dump_e_count"
                    sed -n '1,10p' "$reject_dir/check.log" >&2
                    sed -n '1,10p' "$reject_dir/dump.log" >&2
                fi
            done
            ;;
        emit_contains)
            if ! dump_case "$id" "$entry" "-osw"; then
                bad "$id emit dump failed"; sed -n '1,20p' "$out/dump.log" >&2; continue
            fi
            if emit_has "$out" "$expected"; then
                ok "$id emit_contains '$expected'"
            else
                bad "$id emit_contains missing '$expected'"
            fi
            ;;
        emit_not_contains)
            if ! dump_case "$id" "$entry" "-osw"; then
                bad "$id emit dump failed"; sed -n '1,20p' "$out/dump.log" >&2; continue
            fi
            if emit_has "$out" "$expected"; then
                bad "$id emit_not_contains found '$expected'"
            else
                ok "$id emit_not_contains '$expected'"
            fi
            ;;
        emit_line_all)
            if ! dump_case "$id" "$entry" "-osw"; then
                bad "$id emit dump failed"; sed -n '1,20p' "$out/dump.log" >&2; continue
            fi
            line_first="${expected%%;;*}"
            line_second="${expected#*;;}"
            if [ "$line_first" = "$expected" ] || [ "$line_second" = "$expected" ]; then
                bad "$id emit_line_all malformed '<f1>;;<f2>' expected '$expected'"
            elif emit_line_has_all "$out" "$line_first" "$line_second"; then
                ok "$id emit_line_all '$line_first' + '$line_second'"
            else
                bad "$id emit_line_all missing '$line_first' + '$line_second' on one emitted line"
            fi
            ;;
        run_emit)
            run_expected="${expected%% | *}"
            emit_clause="${expected#* | }"
            emit_kind="${emit_clause%% *}"
            emit_text="${emit_clause#* }"
            emit_text="${emit_text#\"}"
            emit_text="${emit_text%\"}"
            if ! build_case "$id" "$entry"; then
                bad "$id run_emit build failed"; sed -n '1,20p' "$out/build.log" >&2; continue
            fi
            actual="$("$out/main")"
            if [ "$actual" != "$run_expected" ]; then
                bad "$id run_emit stdout '$actual' != '$run_expected'"
            elif [ "$emit_kind" = "contains" ] && ! emit_has "$out" "$emit_text"; then
                bad "$id run_emit emitted C missing '$emit_text'"
            elif [ "$emit_kind" = "not_contains" ] && emit_has "$out" "$emit_text"; then
                bad "$id run_emit emitted C unexpectedly contains '$emit_text'"
            elif [ "$emit_kind" = "contains" ] || [ "$emit_kind" = "not_contains" ]; then
                ok "$id run_emit stdout '$actual' and emit $emit_kind '$emit_text'"
            else
                bad "$id run_emit unknown emit clause '$emit_clause'"
            fi
            ;;
        run_rc)
            rc_expected="${expected%%;;*}"
            out_expected="${expected#*;;}"
            if [ "$rc_expected" = "$expected" ] || [ "$out_expected" = "$expected" ]; then
                bad "$id run_rc malformed '<rc>;;<stdout>' expected '$expected'"
                continue
            fi
            if ! build_case "$id" "$entry"; then
                bad "$id run_rc build failed"; sed -n '1,20p' "$out/build.log" >&2; continue
            fi
            rrc=0
            actual="$("$out/main" 2>"$out/run.err")" || rrc=$?
            if [ "$rrc" -ne "$rc_expected" ]; then
                bad "$id run_rc rc '$rrc' != '$rc_expected'"
            elif [ "$actual" != "$out_expected" ]; then
                bad "$id run_rc stdout '$actual' != '$out_expected'"
            else
                ok "$id run_rc rc $rrc stdout '$actual'"
            fi
            ;;
        d34_reject)
            d34_run_reject_case "$id" "$entry" "$expected"
            ;;
        *)
            bad "$id unknown mode '$mode'"
            ;;
    esac
done <<< "$TABLE"

if [ "$fail" -ne 0 ]; then
    echo "DEFECT GATE FAILED" >&2
    exit 1
fi
echo "DEFECT GATE OK"
exit 0
