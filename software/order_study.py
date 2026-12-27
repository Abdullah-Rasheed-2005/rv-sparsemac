"""
order_study.py - What do the input order and the cycle limit bring?
===================================================================
Other designs also limit the work per image, for example by keeping only the
first N nonzero pixels in raster order (docs/related_work.md). This script
compares such rules with the budget of this project, on the same network, at
the same guaranteed worst case W for layer 1:

  order   raster (pixel 0, 1, 2, ...), most useful pixels first (one fixed
          order for all images), or the brightest pixels of each image first
          (this needs a sorter in the hardware)
  limit   clock cycles (the hardware rule)  or  number of nonzero pixels
  model   fine-tuned without the cut  or  with the same cut at random limits

A pixel limit must hold for every image. So N is the largest number of pixels
that still fits into W cycles when they are the N most expensive ones.

All models start from models/pruned_fc1_80.pth and get the same number of
epochs. Accuracy: 10,000 MNIST test images, exact integer arithmetic of the
hardware (budget_lib.py), mean of three random seeds.

Run from the repository root (about 15 minutes on a CPU):
    python3 software/order_study.py
Writes docs/order_study.md.
"""

import numpy as np
import torch
import torch.nn as nn
from torchvision import datasets

import budget_lib as L
from budget_experiment_lib import to_int
from model import SimpleNN
from paths import DATA_DIR, MODELS_DIR, ROOT, pruned_model_path

LIMITS = (1000, 1300, 1700, 2200)
SEEDS = (1, 2, 3)
EPOCHS = 8
TRAIN_LO, TRAIN_HI = 500, 2500      # range of the random limits in training, in cycles
FULL_SHARE = 0.3                    # share of training images that are not cut
NOCAP = 10 ** 9
OUT = ROOT / 'docs' / 'order_study.md'

train = datasets.MNIST(root=str(DATA_DIR), train=True, download=True)
test = datasets.MNIST(root=str(DATA_DIR), train=False, download=True)
Xtr = train.data.view(-1, 784).numpy().astype(np.int64)
Xte = test.data.view(-1, 784).numpy().astype(np.int64)
Yte = test.targets.numpy()
Xf = torch.from_numpy(Xtr.astype(np.float32)) / 255.0
Yt = train.targets

state0 = torch.load(pruned_model_path(80))
mask0 = (state0['fc1.weight'] != 0).float()
cycles = L.column_cycles(to_int(state0, Xtr[:10000])[0])
ONE = np.ones(784, dtype=np.int64)
ORDERS = {'raster': np.arange(784),
          'brightest first, sorted per image': None,
          'most useful first': np.loadtxt(MODELS_DIR / 'budget_order.txt', dtype=np.int64)}
Xte_sorted = np.argsort(-Xte, axis=1, kind='stable')


def pixel_limit(W, cost):
    """Largest N such that any N nonzero pixels fit into W cycles."""
    return int((np.cumsum(np.sort(cost)[::-1]) <= W).sum())


def finetune(seed, cut=False, order=None, cost=None, lo=0, hi=0):
    """Fine-tune the pruned network with its mask kept. With 'cut', every image
    is cut at a random limit between lo and hi (in units of 'cost'). Without an
    order the pixels of every image are visited from the brightest to the darkest."""
    torch.manual_seed(seed)
    model = SimpleNN()
    model.load_state_dict(state0)
    opt = torch.optim.Adam(model.parameters(), lr=5e-4)
    loss_fn = nn.CrossEntropyLoss()
    if cut:
        cost_t = torch.from_numpy(cost.astype(np.float32))
        fixed = None if order is None else torch.from_numpy(order.copy())
    model.train()
    for _ in range(EPOCHS):
        shuffle = torch.randperm(Xf.size(0))
        for i in range(0, Xf.size(0), 128):
            idx = shuffle[i:i + 128]
            xb = Xf[idx]
            if cut:
                if fixed is None:
                    perm = torch.argsort(xb, dim=1, descending=True, stable=True)
                else:
                    perm = fixed.expand(xb.size(0), -1)
                xo = torch.gather(xb, 1, perm)
                used = torch.cumsum((xo > 0).float() * cost_t[perm], dim=1)
                limit = torch.empty(xo.size(0), 1).uniform_(lo, hi)
                limit[torch.rand(xo.size(0), 1) < FULL_SHARE] = float(NOCAP)
                xb = torch.zeros_like(xo).scatter_(1, perm, xo * (used <= limit).float())
            opt.zero_grad()
            loss_fn(model(xb), Yt[idx]).backward()
            opt.step()
            model.fc1.weight.data *= mask0
    return to_int({k: v.detach().clone() for k, v in model.state_dict().items()}, Xtr[:10000])


def accuracy(net, order, by_pixels, W):
    """Accuracy (%) when layer 1 may never need more than W cycles."""
    cyc = L.column_cycles(net[0])
    order = Xte_sorted if order is None else order
    if by_pixels:
        Xk, _ = L.truncate(Xte, order, ONE, pixel_limit(W, cyc))
    else:
        Xk, _ = L.truncate(Xte, order, cyc, W)
    return 100.0 * (L.forward(Xk, *net).argmax(axis=1) == Yte).mean()


print('... fine-tuning without a cut', flush=True)
plain = [finetune(s) for s in SEEDS]
rows = []
for by_pixels in (True, False):
    for name, order in ORDERS.items():
        print(f'... {"pixel" if by_pixels else "cycle"} limit, {name}', flush=True)
        if by_pixels:
            args = (True, order, ONE, pixel_limit(TRAIN_LO, cycles), pixel_limit(TRAIN_HI, cycles) + 1)
        else:
            args = (True, order, cycles, TRAIN_LO, TRAIN_HI)
        tuned = [finetune(s, *args) for s in SEEDS]
        for label, nets in (('no', plain), ('yes', tuned)):
            cells, spread = [], 0.0
            for W in LIMITS:
                a = [accuracy(n, order, by_pixels, W) for n in nets]
                cells.append(np.mean(a))
                spread = max(spread, max(a) - min(a))
            rows.append(('nonzero pixels' if by_pixels else 'cycles', name, label, cells, spread))
            print('   ', rows[-1], flush=True)

ns = ', '.join(f'{pixel_limit(W, cycles)}' for W in LIMITS)
lines = [
    '# Order and limit study', '',
    'Written by `software/order_study.py`. Accuracy on 10,000 MNIST test images, exact integer',
    'arithmetic of the hardware, mean of three random seeds. Every model starts from',
    f'`models/pruned_fc1_80.pth` and is fine-tuned for {EPOCHS} more epochs. Every rule in one column',
    'guarantees the same worst case for layer 1.', '',
    '| Limit counted in | Input order | Fine-tuned with the cut | '
    + ' | '.join(f'{W:,} cycles' for W in LIMITS) + ' | largest spread |',
    '|---' * (4 + len(LIMITS)) + '|']
for unit, name, label, cells, spread in rows:
    lines.append(f'| {unit} | {name} | {label} | ' + ' | '.join(f'{c:.2f}%' for c in cells) + f' | {spread:.2f} |')
lines += ['',
          f'The pixel limits that guarantee these worst cases are {ns} nonzero pixels',
          '(model before fine-tuning). They are low because a pixel limit has to assume the most',
          'expensive pixels, while the cycle limit counts what each pixel really costs.', '',
          'A fixed number of pixels in raster order is the rule of SparsePixels, a fixed number of the',
          'largest values of each input is the rule of PeakEngine ([related_work.md](related_work.md)),',
          'both applied to this network. Finding the largest values needs a sorter or a heap in the',
          'hardware, whose cycles are not counted here. The last row is the budget of this project, with',
          'one fixed order. Largest spread: largest difference between two seeds in the row, in points.']
OUT.write_text('\n'.join(lines) + '\n')
print(f'\nwritten: {OUT}')
