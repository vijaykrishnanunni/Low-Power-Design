"""Generate independent cache expectations as a sequence of bus cycles."""
import random
from collections import Counter
from pathlib import Path

rng = random.Random(413)
sets = [[] for _ in range(4)]  # Most recent line first, no hardware way numbering.
counts = Counter()
trace = []
memory = {}

def line(base):
    if base not in memory:
        memory[base] = rng.randbytes(32)
    return memory[base]

def cycle(request=None, ready=0, resp=None, *, reset=0, accept=0, result=None, hit=0, fetch=None):
    addr, size = request if request is not None else (rng.getrandbits(32), rng.getrandbits(1))
    data = int.from_bytes(resp, "little") if resp is not None else rng.getrandbits(256)
    expected = (accept << 67 | (result is not None) << 66 | hit << 65 |
                (result or 0) << 33 | (fetch is not None) << 32 | (fetch or 0))
    inputs = (int(not reset), int(request is not None), addr, size, ready, int(resp is not None), data)
    trace.append(' '.join(f'{v:x}' for v in (*inputs, expected)))

def reset():
    for bank in sets:
        bank.clear()
    cycle((0x100, 1), 1, bytes(32), reset=1)
    cycle(accept=1)
    counts['resets'] += 1

def access(addr, size, stall=0, delay=0, pending=None):
    base = addr & ~31
    offset = addr - base
    nbytes = 4 if size else 1
    assert offset % nbytes == 0
    data = line(base)
    value = int.from_bytes(data[offset:offset+nbytes], "little")
    bank = sets[(base // 32) % 4]
    if base in bank:
        cycle((addr, size), accept=1, result=value, hit=1)
        counts['hits'] += 1
        bank.remove(base)
    else:
        cycle((addr, size), accept=1)
        counts['misses'] += 1
        for i in range(stall):
            # A stray pulse before acceptance must not populate the cache.
            cycle(pending, resp=bytes(32) if i==0 else None, fetch=base)
            counts['stalled_cycles'] += 1
        cycle(pending, ready=1, resp=None if delay else data, fetch=base)
        if delay:
            for _ in range(delay-1):
                cycle(pending)
            cycle(pending, resp=data)
        else:
            counts['same_cycle_fills'] += 1
        cycle(pending, result=value)
        if len(bank) == 2:
            bank.pop()
            counts['evictions'] += 1
    bank.insert(0, base)
    counts['words' if size else 'bytes'] += 1

reset()
# Abort a stalled request, a pending response, and an uncommitted fill.
for stage in range(3):
    cycle((0x184,1), accept=1)
    if stage == 0:
        cycle(fetch=0x180)
    else:
        cycle(ready=1, fetch=0x180)
        if stage == 2:
            cycle(resp=line(0x180))
    reset()
# A second CPU request remains stable while the first misses.
access(0x184, 1, 3, 5, pending=(0x19f,0))
access(0x19f,0)
access(0xfffffffc,1)
access(0xffffffff,0)
for i in range(4):
    a = i*32
    for off in range(32):
        access(a+off,0)
    for off in range(0,32,4):
        access(a+off,1)
    for base in (a+128, a, a+256, a, a+128):
        access(base,1,2,1)
for _ in range(16):
    cycle(accept=1)
for i in range(650):
    size = rng.randrange(2)
    a = rng.randrange(640) if i % 7 else rng.getrandbits(32)
    access(a & ~3 if size else a, size, rng.randrange(4), rng.randrange(6))
    if i % 59 == 0:
        cycle(accept=1)
cycle(accept=1)
Path('build').mkdir(exist_ok=True)
Path('build/trace.txt').write_text('\n'.join(trace)+'\n')
print(f"Seed 413, {len(trace)} cycles, {counts['words']+counts['bytes']} completed CPU reads")
print(' '.join(f'{k}={v}' for k,v in sorted(counts.items())))
