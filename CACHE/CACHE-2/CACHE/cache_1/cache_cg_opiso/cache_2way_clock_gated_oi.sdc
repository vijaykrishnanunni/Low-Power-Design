# EDIT: Use one timing target for all builds. The original Genus run used 10 ns.
create_clock -name clk -period 10.0 [get_ports clk]
set_clock_uncertainty -setup 0.20 [get_clocks clk]
set_clock_uncertainty -hold  0.10 [get_clocks clk]
set_clock_transition 0.05 [get_clocks clk]

# EDIT: Select every bit of each bus explicitly. Include reset release timing.
set data_inputs [get_ports {req_valid req_addr[*] req_size mem_req_ready mem_resp_valid mem_resp_data[*]}]
set data_outputs [get_ports {req_ready resp_valid hit rd_data[*] mem_req_valid mem_req_addr[*]}]
set_input_delay -clock clk -max 2.00 $data_inputs
set_input_delay -clock clk -min 0.20 $data_inputs
set_input_delay -clock clk -max 2.00 [get_ports rst_n]
# EDIT: Upstream reset must release 1 to 2 ns after a rising edge. Keep recovery and removal checks.
set_input_delay -clock clk -min 1.00 [get_ports rst_n]
set_output_delay -clock clk -max 2.00 $data_outputs
set_output_delay -clock clk -min -0.10 $data_outputs

# EDIT: Replace INVX1 with a buffer and pin present at all three SKY130 corners.
set_driving_cell -lib_cell sky130_fd_sc_hd__buf_2 -pin X $data_inputs
set_input_transition 0.10 [get_ports rst_n]
set_load 0.05 $data_outputs
