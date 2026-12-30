# EDIT: Time the same mapped netlist against one Liberty corner per process.
read_liberty $::env(LIB)
read_verilog $::env(NETLIST)
link_design $::env(TOP)
read_sdc CACHE/cache_1/cache_cg_opiso/cache_2way_clock_gated_oi.sdc
if {$::env(TOP) eq "cache_power_top"} {
    read_sdc CACHE/cache_1/cache_cg_opiso/power_controls.sdc
}
puts "Selected [llength $data_inputs] data input bits and [llength $data_outputs] output bits."
if {[llength $data_inputs] != 292 || [llength $data_outputs] != 68} {error "Incomplete I/O selection"}
check_setup -verbose
report_checks -path_delay max -digits 4
report_checks -path_delay min -digits 4
if {$::env(TOP) ne "cache_2way_baseline"} {
    puts "Clock gate enable checks"
    report_checks -to [get_pins */GATE] -path_delay max -digits 4
    report_checks -to [get_pins */GATE] -path_delay min -digits 4
}
exit
