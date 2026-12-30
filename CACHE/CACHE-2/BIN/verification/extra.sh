#!/bin/sh
set -eu
mkdir -p build
lp=CACHE/cache_1/cache_cg_opiso
run_test() {
    test_name=$1
    test_top=$2
    shift 2
    iverilog -g2012 -o "build/$test_name.vvp" -s "$test_top" "verification/$test_top.sv" "$@"
    vvp "build/$test_name.vvp" > "build/$test_name.log"
    cat "build/$test_name.log"
    grep -q '^PASS ' "build/$test_name.log"
}
run_test icg_beh icg_tb CACHE/cache_1/cache_cg/cache_icg_rtl.sv
run_test icg_cell icg_tb -DSKY130_ICG CACHE/cache_1/cache_cg/cache_icg_rtl.sv verification/dlclkp_model.v
run_test pmu_beh power_tb "$lp/cache_2way_clock_gated_oi.sv" "$lp/cache_power_top.sv"
run_test pmu_cells power_tb -DSKY130_ISO "$lp/cache_2way_clock_gated_oi.sv" "$lp/cache_power_top.sv" build/cells.v
run_test pmu_netlist power_tb -DFLAT build/power/mapped.v build/cells.v verification/dlclkp_model.v
