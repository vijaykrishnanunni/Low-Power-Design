import sys, subprocess
from pathlib import Path
from designs import DESIGNS
name, mode = sys.argv[1:]
top, files = DESIGNS[name]
folder = Path('build') / name
folder.mkdir(exist_ok=True, parents=True)
args = ['iverilog','-g2012','-s','cache_tb','-DDUT='+top]
if name=='power':
    args += ['-DPOWER']
if mode=='rtl' and name in ('oi','oi_v'):
    args += ['-DCHECK_OI']
if mode=='gate':
    files = [folder/'mapped.v', 'build/cells.v', 'verification/dlclkp_model.v']
binary = folder / (mode+'.vvp')
subprocess.run(args+['-o',binary,'verification/cache_tb.sv']+files, check=True)
with (folder/(mode+'.log')).open('w') as log:
    r = subprocess.run(['vvp',binary],stdout=log,stderr=subprocess.STDOUT, timeout=600)
data = (folder/(mode+'.log')).read_text()
print(name,mode,data.strip(),flush=True)
if r.returncode or 'PASS' not in data:
    sys.exit(1)
