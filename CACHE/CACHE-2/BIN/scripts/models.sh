#!/bin/sh
set -eu
mkdir -p build
lib=CACHE/lib/dot_lib/sky130_fd_sc_hd__tt_025C_1v80.lib
yosys -p "read_liberty -ignore_miss_func -ignore_miss_dir -ignore_miss_data_latch $lib; write_verilog -noattr build/cells.v" > build/models.log 2>&1
