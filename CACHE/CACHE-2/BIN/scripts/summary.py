"""Collect timing and sim results after make all."""
import re, csv
from pathlib import Path
from designs import DESIGNS, LIB

b = Path('build')
n = len((b/'trace.txt').read_text().splitlines())
for check in ('cmp','oi_proof','equivalence'):
    assert "Equivalence successfully proven!" in (b/(check+'.log')).read_text()
for test in ('icg_beh','icg_cell','pmu_beh','pmu_cells','pmu_netlist','intent','genus_tcl'):
    assert "PASS " in (b/(test+'.log')).read_text()
with (b/'summary.csv').open('w', newline='') as f:
    writer = csv.writer(f)
    writer.writerow(['variant','top','rtl_cycles_passed','mapped_cycles_passed','cells','dffs','icgs',
                     'iso_cells','cell_area','corner','setup_ns','hold_ns','recovery_ns','removal_ns',
                     'gate_setup_ns','gate_hold_ns'])
    for name,(top,_) in DESIGNS.items():
        d=b/name
        for mode in ('gate','rtl'):
            assert f'PASS {n} cycles' in (d/(mode+'.log')).read_text()
        net=(d/'mapped.v').read_text()
        total=len(re.findall(r'^  sky130_fd_sc_hd__',net,re.M))
        dffs=net.count('sky130_fd_sc_hd__df')
        gates=net.count('sky130_fd_sc_hd__dlclkp_')
        clamps=net.count('sky130_fd_sc_hd__lpflow_inputiso0p_')
        assert dffs==2552
        area=re.search(r"Chip area for module .*?: ([.0-9]+)",(d/'map.log').read_text())[1]
        for corner in LIB:
            rpt=(d/(corner+'.rpt')).read_text()
            values=re.findall(r"(-?\d+\.\d+)\s+slack \(",rpt)
            assert len(values)==(6 if gates else 4)
            assert 'VIOLATED' not in rpt and 'Error:' not in rpt
            rec,setup,rem,hold,*gate_checks=values
            writer.writerow([name,top,n,n,total,dffs,gates,clamps,area,corner,setup,hold,rec,rem,
                             *(gate_checks or ["",""])])
print("PASS six designs, three corners, RTL and mapped replays. See build/summary.csv.")
