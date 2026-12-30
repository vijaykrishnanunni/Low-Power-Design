from designs import DESIGNS, OI
from pathlib import Path
from subprocess import run
Path("build").mkdir(exist_ok=True)
with open("build/lint.log","w") as log:
    files = set()
    for name,(top,rtl) in DESIGNS.items():
        files.update(rtl)
        cmd = ['verilator','--lint-only','-Wall','-Wno-DECLFILENAME','--top-module',top]
        run(cmd+rtl,check=True,stdout=log,stderr=log)
        if name == 'power':
            run(cmd+['-DUPF_NATIVE']+rtl,check=True,stdout=log,stderr=log)
        log.write(f"PASS {name} ({top})\n")
        log.flush()
    run(['iverilog','-g2005','-tnull',OI+'/cache_lp.v'],check=True)
    run(['iverilog','-g2012','-tnull',*sorted(files)],check=True)
    log.write("PASS Verilog-2005 compatibility and combined RTL elaboration\n")
print("PASS Verilator lint and joint Icarus elaboration")
