# EDIT: Time PMU input paths only on cache_power_top. Use the data input budgets.
set pmu_inputs [get_ports {cache_sleep cache_iso cache_save cache_restore}]
set_input_delay -clock clk -max 2.0 $pmu_inputs
set_input_delay -clock clk -min 0.2 $pmu_inputs
set_driving_cell -lib_cell sky130_fd_sc_hd__buf_2 -pin X $pmu_inputs
