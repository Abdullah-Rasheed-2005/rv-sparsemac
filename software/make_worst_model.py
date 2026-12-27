"""
make_worst_model.py - An artificial network that needs the most time after layer 1
==================================================================================
The budget limits layer 1. The rest of a run (the two finish sweeps and layer 2)
must fit into the margin of 800 cycles, for every network of this size. The
trained models never come close to that limit, because many of their hidden values
are zero. In this network every hidden value is nonzero for every image and no fc2
weight is zero, so layer 2 always needs its full 640 cycles.

The fc1 columns have 0 to 64 nonzero weights. The short ones (0, 1 or 2 weights,
which still cost 3 cycles) and the full ones are both there on purpose.

The files go to build/worst_mem/, in the same format as hardware/mem/. Then
tb_zs_budget.v checks the results, the time bound and the constant time with them.

Run from the repository root (needs only numpy):
    python3 software/make_worst_model.py [budget]      (default 1000)
Then simulate with `make sim-zs-worst`, which does this for several budgets.
"""

import sys

import numpy as np

from export_budget import write_dir
from paths import ROOT

OUT = ROOT / 'build' / 'worst_mem'
NIMG = 100
SHIFT = 17
budget = int(sys.argv[1]) if len(sys.argv) > 1 else 1000
rng = np.random.default_rng(7)

# ---------------- weights ----------------
length = rng.integers(3, 40, 784)                       # nonzero weights per fc1 column
short = rng.random(784) < 0.33
length[short] = rng.integers(0, 3, short.sum())         # a third of the columns is very short
length[rng.choice(784, 20, replace=False)] = 64         # and 20 columns are full

W1 = np.zeros((64, 784), dtype=np.int64)
for j, n in enumerate(length):
    rows = rng.choice(64, n, replace=False)
    W1[rows, j] = rng.integers(1, 100, n) * rng.choice((-1, 1), n)
W2 = rng.integers(1, 128, (10, 64)) * rng.choice((-1, 1), (10, 64))

# This bias is larger than any negative sum, so a hidden value can never be zero.
B1 = 255 * np.maximum(-W1, 0).sum(axis=1) + (1 << SHIFT) + rng.integers(0, 1 << 20, 64)
B2 = rng.integers(-5000, 5000, 10)

# ---------------- images: 2 % to 100 % nonzero pixels ----------------
density = np.linspace(0.02, 1.0, NIMG)[:, None]
X = np.where(rng.random((NIMG, 784)) < density, rng.integers(1, 256, (NIMG, 784)), 0)

hidden = np.minimum((X @ W1.T + B1) >> SHIFT, 127)
assert hidden.min() > 0 and (W2 != 0).all()

used = write_dir(OUT, (W1, B1, W2, B2, SHIFT), np.arange(784), X, np.zeros(NIMG, dtype=np.int64), budget, 0)
print(f'layer-1 budget {budget}: the images use up to {used.max()} cycles of it')
print(f'Worst-case model written to {OUT}')
