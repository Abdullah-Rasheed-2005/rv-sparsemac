#!/usr/bin/env python3
"""
make_fpga_mem.py - Write the memory files of the FPGA build (hardware/fpga/mem)
===============================================================================
On the board nobody fills the RAM before the CPU starts, so the complete RAM
content is part of the bitstream. This script puts the firmware and the data files
at the addresses of firmware/layout.h, exactly as hardware/tb/tb_soc.v does it in
simulation, and splits the result into four files, one for every byte of a word.

Input:
    build/fw/fw.hex      the firmware (make fw)
    build/budget_mem/    the budget-aware model (software/export_budget.py)
Output in hardware/fpga/mem/:
    ram_byte0..3.hex     the RAM, one byte lane per file, 86016 lines each
    expected.hex         golden values for hardware/fpga/rtl/result_check.v
    fc1_*.hex, ...       the weight files of the accelerator (copied)
    test_images.hex, ... what tb_zs_budget.v needs, so that QuestaSim can run it
                         without Python (copied)

Run it with `make fpga-mem`. Needs only the Python standard library.
"""

import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'build' / 'budget_mem'
OUT = ROOT / 'hardware' / 'fpga' / 'mem'
RAM_BYTES = 0x54000                 # 336 KB, the same size as in board_soc.v
NIMG = 100

COPY = ('fc1_weights.hex', 'fc2_weights.hex',
        'fc1_csc_ptr.hex', 'fc1_csc_row.hex', 'fc1_csc_val.hex', 'fc1_bias.hex',
        'fc2_csc_ptr.hex', 'fc2_csc_row.hex', 'fc2_csc_val.hex', 'fc2_bias.hex',
        'hidden_shift.hex', 'order.hex', 'budget.hex', 'test_images.hex',
        'golden_logits.hex', 'golden_logits_b.hex', 'golden_pred_b.txt')


def read_layout():
    """Return the addresses of firmware/layout.h as a dictionary."""
    text = (ROOT / 'firmware' / 'layout.h').read_text()
    return {n: int(v, 16) for n, v in re.findall(r'^#define\s+(\w+)\s+0x([0-9A-Fa-f]+)', text, re.M)}


def read_hex(path):
    return [int(x, 16) for x in path.read_text().split()]


ram = bytearray(RAM_BYTES)
used = []                           # (first, last + 1, name) of every block, to catch overlaps


def put(addr, data, name):
    data = bytes(data)
    if addr + len(data) > RAM_BYTES:
        sys.exit(f'{name} does not fit: it ends at 0x{addr + len(data):x}, the RAM has 0x{RAM_BYTES:x} bytes')
    for first, last, other in used:
        if addr < last and first < addr + len(data):
            sys.exit(f'{name} overlaps {other}')
    used.append((addr, addr + len(data), name))
    ram[addr:addr + len(data)] = data


def words(values, size):
    """Numbers -> little-endian bytes."""
    return b''.join(v.to_bytes(size, 'little') for v in values)


fw = ROOT / 'build' / 'fw' / 'fw.hex'
if not fw.exists() or not SRC.exists():
    sys.exit('missing build/fw/fw.hex or build/budget_mem/ - run `make fpga-mem`')

# the firmware file has "@address" lines followed by bytes
code = {}
addr = 0
for token in fw.read_text().split():
    if token.startswith('@'):
        addr = int(token[1:], 16)
    else:
        code[addr] = int(token, 16)
        addr += 1
end = max(code) + 1
a = read_layout()
if end > a['STACK_TOP']:
    sys.exit('the firmware is larger than its 64 KB')
put(0, bytes(code.get(i, 0) for i in range(end)), 'firmware')

put(a['W1_BASE'], read_hex(SRC / 'fc1_weights.hex'), 'fc1 weights')
put(a['W2_BASE'], read_hex(SRC / 'fc2_weights.hex'), 'fc2 weights')
put(a['B1_BASE'], words(read_hex(SRC / 'fc1_bias.hex'), 4), 'fc1 bias')
put(a['B2_BASE'], words(read_hex(SRC / 'fc2_bias.hex'), 4), 'fc2 bias')
put(a['SHIFT_ADDR'], read_hex(SRC / 'hidden_shift.hex'), 'shift')
put(a['BUDGET_ADDR'], words(read_hex(SRC / 'budget.hex'), 2), 'budget')
put(a['LABELS_BASE'], read_hex(SRC / 'test_labels.txt')[:NIMG], 'labels')
put(a['IMAGES_BASE'], read_hex(SRC / 'test_images.hex')[:NIMG * 784], 'images')
put(a['C1PTR_BASE'], words(read_hex(SRC / 'fc1_csc_ptr.hex'), 2), 'fc1 column pointers')
put(a['C1ROW_BASE'], read_hex(SRC / 'fc1_csc_row.hex'), 'fc1 rows')
put(a['C1VAL_BASE'], read_hex(SRC / 'fc1_csc_val.hex'), 'fc1 values')
put(a['C2PTR_BASE'], words(read_hex(SRC / 'fc2_csc_ptr.hex'), 2), 'fc2 column pointers')
put(a['C2ROW_BASE'], read_hex(SRC / 'fc2_csc_row.hex'), 'fc2 rows')
put(a['C2VAL_BASE'], read_hex(SRC / 'fc2_csc_val.hex'), 'fc2 values')
put(a['RASTER_BASE'], read_hex(SRC / 'test_images_raster.hex')[:NIMG * 784], 'images in pixel order')

OUT.mkdir(parents=True, exist_ok=True)
for lane in range(4):
    (OUT / f'ram_byte{lane}.hex').write_text(''.join(f'{b:02x}\n' for b in ram[lane::4]))

# golden values: 10 logits and the digit of every image, first without and then with the budget
expected = []
for logits, digits in (('golden_logits.hex', 'golden_pred.txt'), ('golden_logits_b.hex', 'golden_pred_b.txt')):
    lg = read_hex(SRC / logits)
    pr = read_hex(SRC / digits)
    for i in range(NIMG):
        expected += lg[10 * i:10 * i + 10] + [pr[i]]
(OUT / 'expected.hex').write_text(''.join(f'{v:08x}\n' for v in expected))

for name in COPY:
    shutil.copyfile(SRC / name, OUT / name)

for first, last, name in sorted(used):
    print(f'0x{first:05x} - 0x{last - 1:05x}  {last - first:7,} bytes  {name}')
print(f'RAM: {max(u[1] for u in used):,} of {RAM_BYTES:,} bytes used')
print(f'written: {OUT.relative_to(ROOT)}')
