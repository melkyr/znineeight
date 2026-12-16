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
