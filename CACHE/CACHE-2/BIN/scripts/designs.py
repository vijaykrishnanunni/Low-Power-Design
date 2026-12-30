from pathlib import Path

CG = "CACHE/cache_1/cache_cg"
OI = "CACHE/cache_1/cache_cg_opiso"
CORE = OI + "/cache_2way_clock_gated_oi.sv"
DESIGNS = {
    "baseline": ("cache_2way_baseline", ["CACHE/cache_0/cache0.sv"]),
    "cg": ("cache_2way_clock_gated", [CG + "/cache_1_genus_cg.sv"]),
    "icg": ("cache_2way_clock_gated_icg", [CG + "/cache_icg_rtl.sv"]),
    "oi": ("cache_2way_clock_gated_oi", [CORE]),
    "oi_v": ("cache_2way_clock_gated_oi_v", [OI + "/cache_lp.v"]),
    "power": ("cache_power_top", [CORE, OI + "/cache_power_top.sv"])
}
LIB = {k: str(next(Path('CACHE/lib/dot_lib').glob('*__' + k + '_*.lib')))
       for k in ['tt', 'ss', 'ff']}
