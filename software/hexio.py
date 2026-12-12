"""
hexio.py - Read and write the hex files used by the Verilog testbenches
=======================================================================
Every .hex file in hardware/mem/ (and in the build/*_mem/ folders) holds one
number per line, written as hex digits. Negative numbers are stored in two's
complement, so 0xff in an 8-bit file means -1. Verilog reads these files with
$readmemh; the Python scripts read and write them with the helpers below.

Needs only numpy.
"""

import numpy as np


def load_hex(path, bits, signed=True):
    """Read a hex file and return its numbers as an int64 array.
    bits is the width of one number (8, 16 or 32). With signed=True a value
    with the top bit set is turned back into a negative number."""
    vals = []
    with open(path) as f:
        for line in f:
            s = line.strip()
            if not s:
                continue
            v = int(s, 16)
            if signed and v >= (1 << (bits - 1)):
                v -= (1 << bits)
            vals.append(v)
    return np.array(vals, dtype=np.int64)


def write_hex(path, values, digits):
    """Write one value per line with 'digits' hex digits (two's complement)."""
    mask = (1 << (4 * digits)) - 1
    with open(path, 'w') as f:
        for v in values:
            f.write(f'{int(v) & mask:0{digits}x}\n')


def read_params(path):
    """Read params.txt (lines of key=value) into a dictionary of strings."""
    params = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line:
                key, value = line.split('=', 1)
                params[key] = value
    return params
