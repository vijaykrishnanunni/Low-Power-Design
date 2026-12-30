"""Map a single target with Yosys and repeat STA for each supplied corner."""
from designs import DESIGNS, LIB
from pathlib import Path
import os, sys, subprocess, re

name = sys.argv[1]
top, files = DESIGNS[name]
out = Path("build") / name
out.mkdir(exist_ok=True, parents=True)
lib = LIB["ss"]
defines = {"power": "-DSKY130_ISO", "icg": "-DSKY130_ICG"}.get(name, "")
infer = name in ("cg", "oi", "oi_v", "power")
gate = "clockgate -pos sky130_fd_sc_hd__dlclkp_1 GATE:CLK:GCLK -min_net_size 2" if infer else ""
# Mask LP-only cells from ABC's ordinary gates. Avoid slow high-fan-in AND/OR paths.
exclude = " ".join("-dont_use sky130_fd_sc_hd__" + x + "_*" for x in ("or4","or3","and4","and3","lpflow"))
# The extra isolation path needs faster cells and smaller cuts at SS.
abc_script = "scripts/speed.abc"
fast = ""
if name == "power":
    abc_script = "scripts/power.abc"
    masks = ["*_0", "*buf_1", "*inv_1", "*nor4*", "*or4b*", "*and4b*",
             "*nand4b*", "*3b_*", "*nor3*", "*or3b*", "*and3b*"]
    fast = " ".join("-dont_use sky130_fd_sc_hd__" + x for x in masks)
ys = out / "map.ys"
ys.write_text(f"""read_liberty -lib -ignore_miss_func -ignore_miss_dir {lib}
read_verilog -sv {defines} {' '.join(files)}
hierarchy -check -top {top}
synth -top {top} -flatten -noabc
check -assert
{gate}
dfflibmap -dont_use sky130_fd_sc_hd__edf* -liberty {lib}
abc {fast} -script {abc_script} {exclude} -liberty {lib} -constr scripts/abc.constr
clean -purge
delete t:$scopeinfo
splitnets
clean -purge
hilomap -hicell sky130_fd_sc_hd__conb_1 HI -locell sky130_fd_sc_hd__conb_1 LO
check -mapped -assert
stat -liberty {lib}
write_verilog -noattr -noexpr -nodec {out}/mapped.v
""")
def run(cmd, logfile, **extra):
    with logfile.open("w") as log:
        result = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, env=dict(os.environ, **extra))
    data = logfile.read_text()
    if result.returncode or re.search(r'^error\b',data,re.I|re.M):
        raise SystemExit(f"{name} failed, see {logfile}\n{data[-1400:]}")
    return data

log = run(["yosys","-s",str(ys)], out/"map.log")
net = (out/"mapped.v").read_text()
gates = net.count("sky130_fd_sc_hd__dlclkp_1 ")
clamps = net.count("sky130_fd_sc_hd__lpflow_inputiso0p_1 ")
assert clamps == (68 if name == 'power' else 0), (name,clamps)
assert (gates > 0 if infer else gates == (5 if name == 'icg' else 0)), (name,gates)
area = re.search(r"Chip area for module .*?: ([.0-9]+)",log)[1]
print(name, "area",area,"ICG",gates,"ISO",clamps,flush=True)
for corner in LIB:
    sta = run(["sta","-no_init","-exit","scripts/sta.tcl"],out/(corner+".rpt"),
              TOP=top,NETLIST=str(out/"mapped.v"),LIB=LIB[corner])
    slacks = re.findall(r"(-?\d+\.\d+)\s+slack \(", sta)
    assert len(slacks) == (6 if gates else 4), (name, corner, slacks)
    if "unconstrained endpoints" in sta:
        assert "5 unconstrained endpoints" in sta
        assert all(f"  mem_req_addr[{i}]" in sta for i in range(5))
    if min(map(float,slacks)) < 0 or "VIOLATED" in sta:
        raise SystemExit(f"Timing failure in {out}/{corner}.rpt")
    print(name, corner, *slacks,flush=True)
