# Exercise paths and command ordering with Tcl stubs. This is not Cadence execution.
set root [file normalize CACHE/cache_1]
set script [file join $root cache_cg_opiso genus run.tcl]
set count 0
foreach corner {tt ss ff} {
    foreach build {baseline cg icg oi oi_v external full intent shortcut} {
        set child [interp create]
        $child eval [list set ::env(CACHE_MODE) $build]
        $child eval [list set ::env(CACHE_CORNER) $corner]
        $child eval {
            unset -nocomplain ::env(CACHE_LP_LIB)
            set steps {}
            proc must_exist {paths} {
                foreach path $paths {
                    if {![file isfile $path]} {error "Missing file $path"}
                }
            }
            proc record {cmd args} {
                global steps
                lappend steps $cmd
                if {$cmd eq "read_hdl"} {must_exist [lindex $args end]}
                if {$cmd eq "read_power_intent"} {must_exist [lindex $args 1]}
                if {$cmd eq "read_sdc"} {must_exist [lindex $args 0]}
                if {$cmd eq "set_db" && [lindex $args 0] eq "lp_insert_clock_gating"} {
                    lappend steps set_gating
                }
            }
            foreach cmd {set_db read_hdl elaborate check_design read_power_intent apply_power_intent
                         read_sdc commit_power_intent syn_generic syn_map syn_opt report_area
                         report_timing report_power report_clock_gating write_hdl write_sdc write_power_intent} {
                interp alias {} $cmd {} record $cmd
            }
        }
        set file_to_check $script
        if {$build eq "shortcut"} {set file_to_check [file join $root cache_cg cache_cg.tcl]}
        $child eval [list source $file_to_check]
        set steps [$child eval {set steps}]
        set seq {set_gating read_hdl elaborate check_design}
        if {$build in {full external intent}} {lappend seq read_power_intent apply_power_intent}
        lappend seq read_sdc
        if {$build in {full external}} {lappend seq commit_power_intent}
        if {$build ne "intent"} {lappend seq syn_generic syn_map syn_opt write_hdl}
        set last -1
        foreach op $seq {
            set idx [lsearch -exact $steps $op]
            if {$idx <= $last} {error "$build at $op in $steps"}
            set last $idx
        }
        if {$build eq "shortcut" && [$child eval {set mode}] ne "cg"} {error "Incorrect shortcut"}
        interp delete $child
        incr count
    }
}
set f [open build/genus_tcl.log w]
set result "PASS $count Tcl branch and path checks with stand-in commands. Genus was not run."
puts $f $result
close $f
puts $result
