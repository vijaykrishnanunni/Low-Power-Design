# EDIT: Resolve the project relative to this file so the launch directory is independent.
set here [file dirname [file normalize [info script]]]
set oi_dir [file dirname $here]
set cache_root [file normalize [file join $oi_dir .. ..]]
set lib_dir [file join $cache_root lib dot_lib]
set cg_dir [file join $cache_root cache_1 cache_cg]
set mode oi
if {[info exists ::env(CACHE_MODE)]} { set mode $::env(CACHE_MODE) }
if {[info exists cache_mode]} { set mode $cache_mode }
set corner tt
if {[info exists ::env(CACHE_CORNER)]} { set corner $::env(CACHE_CORNER) }

# EDIT: A flat library set holds exactly one PVT corner, avoiding duplicate cell names.
switch -- $corner {
    tt {set lib_name sky130_fd_sc_hd__tt_025C_1v80.lib}
    ss {set lib_name sky130_fd_sc_hd__ss_100C_1v60.lib}
    ff {set lib_name sky130_fd_sc_hd__ff_100C_1v65.lib}
    default {error "Select tt, ss or ff for CACHE_CORNER"}
}
set libs [list [file join $lib_dir $lib_name]]
set infer_gates true
set upf_file ""
set defines {}
set core [file join $oi_dir cache_2way_clock_gated_oi.sv]
switch -- $mode {
    baseline {
        set top cache_2way_baseline
        set rtl [list [file join $cache_root cache_0 cache0.sv]]
        set infer_gates false
    }
    cg {
        set top cache_2way_clock_gated
        set rtl [list [file join $cg_dir cache_1_genus_cg.sv]]
    }
    icg {
        set top cache_2way_clock_gated_icg
        set rtl [list [file join $cg_dir cache_icg_rtl.sv]]
        set defines [list -define SKY130_ICG=1]
        set infer_gates false
    }
    oi {
        set top cache_2way_clock_gated_oi
        set rtl [list $core]
    }
    oi_v {
        set top cache_2way_clock_gated_oi_v
        set rtl [list [file join $oi_dir cache_lp.v]]
    }
    external - full - intent {
        # EDIT: Use a parent domain and leave isolation insertion to the UPF tool.
        set top cache_power_top
        set rtl [list $core [file join $oi_dir cache_power_top.sv]]
        set defines [list -define UPF_NATIVE=1]
        set upf_file [file join $oi_dir cache_power.upf]
        if {$mode eq "external"} { set upf_file [file join $oi_dir cache_external.upf] }
        if {[info exists ::env(CACHE_LP_LIB)]} { lappend libs $::env(CACHE_LP_LIB) }
        if {$corner ne "tt"} { puts "Check nominal UPF voltages against the selected PVT view." }
    }
    default {error "Unknown CACHE_MODE $mode"}
}
set output [file join $here output ${mode}_${corner}]
file mkdir $output
foreach path [concat $libs $rtl [list [file join $here con.sdc]]] {
    if {![file isfile $path]} { error "Missing $path" }
}
set_db init_lib_search_path [list $lib_dir]
set_db library $libs
# EDIT: Set clock-gate insertion before reading and elaborating RTL.
set_db lp_insert_clock_gating $infer_gates
read_hdl -sv {*}$defines $rtl
elaborate $top
if {$infer_gates} { set_db design:$top .lp_clock_gating_min_flops 2 }
check_design -unresolved

# EDIT: Reading intent alone does not apply it. Commit before power-aware synthesis.
if {$upf_file ne ""} {
    read_power_intent -1801 $upf_file -module $top
    apply_power_intent -design $top -module $top -summary
}
read_sdc [file join $here con.sdc]
if {$upf_file ne ""} { read_sdc [file join $oi_dir power_controls.sdc] }
if {[info exists ::dc::sdc_failed_commands] && [llength $::dc::sdc_failed_commands]} {
    error "Failed SDC commands $::dc::sdc_failed_commands"
}
if {$mode eq "intent"} {
    puts "Intent inspection finished before physical cell implementation."
} else {
    if {$upf_file ne ""} { commit_power_intent -design $top }
    syn_generic
    syn_map
    syn_opt
    report_area > [file join $output area.rpt]
    report_timing > [file join $output timing.rpt]
    report_power > [file join $output power_vectorless.rpt]
    if {$infer_gates} {report_clock_gating > [file join $output clock_gating.rpt]}
    write_hdl > [file join $output mapped.v]
    write_sdc > [file join $output mapped.sdc]
    if {$upf_file ne ""} {
        write_power_intent -1801 -base_name [file join $output mapped]
    }
}
