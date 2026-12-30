"""Design-specific power intent checks. Does not implement the IEEE 1801 standard."""
import json, re, subprocess, tkinter
from pathlib import Path
from designs import DESIGNS, LIB, OI

top, rtl = DESIGNS["power"]
Path("build").mkdir(exist_ok=True)
run = f"read_verilog -sv -DUPF_NATIVE {' '.join(rtl)}; hierarchy -check -top {top}; proc; check -assert; write_json build/hierarchy.json"
with open("build/hierarchy.log","w") as log:
    subprocess.run(["yosys","-p",run],check=True,stdout=log,stderr=log)
modules = json.loads(Path('build/hierarchy.json').read_text())['modules']
wrapper = modules[top]
child = wrapper["cells"]["u_cache"]
assert child["type"] == DESIGNS['oi'][0]
core_ports = modules[child["type"]]["ports"]
assert sum(len(p["bits"]) for p in core_ports.values() if p["direction"]=="output")==68
for c in ("cache_sleep","cache_iso","cache_save","cache_restore"):
    assert wrapper["ports"][c]["direction"]=="input" and len(wrapper["ports"][c]["bits"])==1

iso_cell = "sky130_fd_sc_hd__lpflow_inputiso0p_1"
lines = ["Project checks only. Actual power transitions and physical mapping need a power-aware tool."]
for corner,path in LIB.items():
    lib = Path(path).read_text()
    blocks = dict(re.findall(r'^    cell \("([^"]+)"\) \{(.*?)^    \}',lib,re.M|re.S))
    assert 'function : "(!SLEEP&A)"' in blocks[iso_cell]
    assert 'is_isolation_cell : "true"' in blocks[iso_cell]
    assert 'clock_gating_integrated_cell : "latch_posedge"' in blocks['sky130_fd_sc_hd__dlclkp_1']
    assert 'pin ("X")' in blocks["sky130_fd_sc_hd__buf_2"]
    assert 'function : "(!A)"' in blocks["sky130_fd_sc_hd__inv_1"]
    assert 'sky130_fd_sc_hd__nand2_1' in blocks
    assert len(re.findall('default_operating_conditions\\s*:',lib)) == 1
    assert not re.search(r"^\s*(retention_cell|is_retention_cell|switch_cell_type|is_power_switch)\s*[:(]",lib,re.M)
    lines.append(f"PASS {corner} ICG, active-high clamp-0 function, I/O buffer, inverter, NAND and PVT metadata")
assert Path(OI+"/genus/con.sdc").read_bytes()==Path(OI+"/cache_2way_clock_gated_oi.sdc").read_bytes()

for retained in (True, False):
    path = Path(OI)/("cache_power.upf" if retained else "cache_external.upf")
    t = tkinter.Tcl()
    t.call("interp","create","-safe","upf")
    t.call("interp","eval","upf","set calls {}\nproc unknown {cmd args} {global calls; lappend calls [linsert $args 0 $cmd]}")
    t.call("interp","eval","upf",path.read_text())
    commands = {}
    for cmd, name, *args in t.call("interp","eval","upf","set calls"):
        assert (cmd,name) not in commands
        commands[cmd,name] = tuple(map(str,args))
    def require(cmd, name, *args):
        got = commands.pop((cmd,name))
        assert got==args, (path,cmd,name,got,args)
    require('upf_version','3.1')
    require('set_design_top',top)
    nets = ['VDD_AON','VDD_CACHE']+(['VDD_RET'] if retained else [])+['VSS']
    for net in nets:
        require('create_supply_net',net)
        if net!='VDD_CACHE' or not retained:
            require('create_supply_port',net,'-direction','in')
            require('connect_supply_net',net,'-ports',net)
        if net!='VSS':
            require('create_supply_set',net.replace('VDD','SS'),'-function','power '+net,'-function','ground VSS')
    require('create_power_domain','PD_AON','-include_scope','-supply','primary SS_AON')
    require('create_power_domain','PD_CACHE','-elements','u_cache','-supply','primary SS_CACHE')
    require('set_isolation','ISO_CACHE_OUT','-domain','PD_CACHE','-applies_to','outputs','-clamp_value','0',
            '-isolation_supply','SS_AON','-isolation_signal','cache_iso','-isolation_sense','high','-location','parent')
    require('use_interface_cell','CACHE_CLAMP','-strategy','ISO_CACHE_OUT','-domain','PD_CACHE','-lib_cells',iso_cell)
    if retained:
        require('create_power_switch','PS_CACHE','-domain','PD_AON','-input_supply_port','vin VDD_AON',
                '-output_supply_port','vout VDD_CACHE','-control_port','sleep cache_sleep',
                '-on_state','ON vin {!sleep}','-off_state','OFF {sleep}')
        require('set_retention','RET_CACHE','-domain','PD_CACHE','-retention_supply','SS_RET',
                '-save_signal','cache_save high','-restore_signal','cache_restore high')
        require('add_port_state','VDD_RET','-state','RET_ON 1.8')
        nets[1] = 'PS_CACHE/vout'
    require('add_port_state','VDD_AON','-state','AON_ON 1.8')
    require('add_port_state',nets[1],'-state','CACHE_ON 1.8','-state','CACHE_OFF off')
    require('add_port_state','VSS','-state','GND 0.0')
    require('create_pst','CACHE_PST','-supplies',' '.join(nets))
    for mode,rail in [('NORMAL','ON'),('SLEEP','OFF')]:
        state = 'AON_ON CACHE_'+rail+(' RET_ON' if retained else '')+' GND'
        require('add_pst_state','CACHE_'+mode,'-pst','CACHE_PST','-state',state)
    assert not commands, commands
    lines.append(f"PASS {path.name} Tcl parsing, wrapper, supplies, domain, controls, isolation, two PST rows")
    try:
        from openlec.engine.upf_parser import UPFParser
    except ImportError:
        lines.append("OpenLEC optional subset check unavailable")
    else:
        intent = UPFParser(path).parse()
        assert intent.design_top==top and len(intent.power_domains)==2
        assert intent.power_domains[1].elements==['u_cache']
        assert len(intent.retention_strategies)==int(retained)
        assert intent.isolation_strategies[0].isolation_signal=='cache_iso'
        lines.append("PASS OpenLEC subset. Commands outside its parser: "+", ".join(intent.unsupported_commands))
Path('build/intent.log').write_text('\n'.join(lines)+'\n')
print('\n'.join(lines))
