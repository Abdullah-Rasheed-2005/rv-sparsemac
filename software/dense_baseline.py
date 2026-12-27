"""
dense_baseline.py - What does pruning really cost?
==================================================
The float32 baseline was trained for 5 epochs, the pruned models were then
trained further. So part of their accuracy comes from the extra epochs and not
from pruning. This script gives every model the same number of epochs:

  stage 1    5 epochs   (finetune_pruned.py)
  stage 2    8 epochs   (plain fine-tuning in budget_pareto.py)
  stage 3    8 epochs   (budget-aware fine-tuning in budget_pareto.py)

  dense      nothing pruned
  80 %       fc1 pruned 80 % before stage 1
  90 %       fc1 pruned 80 % before stage 1 and 90 % before stage 2
  90 % + budget   the same, but stage 3 cuts the inputs at random budgets

All start from models/baseline_fp32.pth and use the same optimizer and the same
random seeds. Accuracy: 10,000 MNIST test images, exact integer arithmetic of
the hardware (budget_lib.py). The number of epochs is fixed before the run, no
model is picked by its test accuracy.

Run from the repository root (about 5 minutes on a CPU):
    python3 software/dense_baseline.py
Writes docs/dense_baseline.md.
"""

import numpy as np
import torch
import torch.nn as nn
from torchvision import datasets

import budget_lib as L
from budget_experiment_lib import to_int
from model import SimpleNN
from paths import BASELINE_MODEL, DATA_DIR, ROOT

SEEDS = (1, 2, 3)
STAGES = (5, 8, 8)
BUDGET = 1000               # layer-1 cycles, the budget of the hardware simulations
FULL_SHARE = 0.3            # share of training images that are not cut
NOCAP = 10 ** 9
OUT = ROOT / 'docs' / 'dense_baseline.md'

train = datasets.MNIST(root=str(DATA_DIR), train=True, download=True)
test = datasets.MNIST(root=str(DATA_DIR), train=False, download=True)
Xtr = train.data.view(-1, 784).numpy().astype(np.int64)
Xte = test.data.view(-1, 784).numpy().astype(np.int64)
Yte = test.targets.numpy()
Xf = torch.from_numpy(Xtr.astype(np.float32)) / 255.0
Yt = train.targets
start = torch.load(BASELINE_MODEL)


def make_mask(state, percent):
    """1 for the weights of fc1 that stay, 0 for the smallest 'percent' of them."""
    w = state['fc1.weight'].abs()
    limit = w.flatten().kthvalue(int(w.numel() * percent / 100)).values
    return (w > limit).float()


def finetune(state, mask, epochs, seed, cut=None):
    """Train further with the mask kept. cut = (order, cycles, lo, hi): every
    image is cut at a random budget between lo and hi cycles."""
    torch.manual_seed(seed)
    model = SimpleNN()
    model.load_state_dict(state)
    model.fc1.weight.data *= mask
    opt = torch.optim.Adam(model.parameters(), lr=5e-4)
    loss_fn = nn.CrossEntropyLoss()
    if cut is not None:
        order, cycles, lo, hi = cut
        perm = torch.from_numpy(order.copy())
        cost = torch.from_numpy(cycles[order].astype(np.float32))
    model.train()
    for _ in range(epochs):
        shuffle = torch.randperm(Xf.size(0))
        for i in range(0, Xf.size(0), 128):
            idx = shuffle[i:i + 128]
            xb = Xf[idx]
            if cut is not None:
                xo = xb[:, perm]
                used = torch.cumsum((xo > 0).float() * cost, dim=1)
                limit = torch.empty(xo.size(0), 1).uniform_(lo, hi)
                limit[torch.rand(xo.size(0), 1) < FULL_SHARE] = float(NOCAP)
                xb = torch.zeros_like(xo)
                xb[:, perm] = xo * (used <= limit).float()
            opt.zero_grad()
            loss_fn(model(xb), Yt[idx]).backward()
            opt.step()
            model.fc1.weight.data *= mask
    return {k: v.detach().clone() for k, v in model.state_dict().items()}


def accuracy(state, order=None, budget=NOCAP):
    """Accuracy (%) of the integer network, with an optional layer-1 budget."""
    net = to_int(state, Xtr[:10000])
    if order is None:
        order = np.arange(784)
    Xk, _ = L.truncate(Xte, order, L.column_cycles(net[0]), budget)
    return 100.0 * (L.forward(Xk, *net).argmax(axis=1) == Yte).mean()


ROWS = ('dense', '80 % pruned', '90 % pruned', '90 % pruned, budget-aware, no budget',
        f'90 % pruned, budget-aware, budget {BUDGET:,}')
result = {name: {5: [], 13: [], 21: []} for name in ROWS}
ones = torch.ones_like(start['fc1.weight'])

for seed in SEEDS:
    print(f'... seed {seed}', flush=True)
    dense = finetune(start, ones, STAGES[0], seed)
    m80 = make_mask(start, 80)
    p80 = finetune(start, m80, STAGES[0], seed)
    result['dense'][5].append(accuracy(dense))
    result['80 % pruned'][5].append(accuracy(p80))

    m90 = make_mask(p80, 90)
    p90 = finetune(p80, m90, STAGES[1], seed)
    dense = finetune(dense, ones, STAGES[1], seed)
    p80 = finetune(p80, m80, STAGES[1], seed)
    result['dense'][13].append(accuracy(dense))
    result['80 % pruned'][13].append(accuracy(p80))
    result['90 % pruned'][13].append(accuracy(p90))

    # the order and the range of random budgets are chosen as in budget_pareto.py
    net = to_int(p90, Xtr[:10000])
    order = L.order_l1_per_mac(net[0])
    cycles = L.column_cycles(net[0])
    _, used = L.truncate(Xtr[:10000], order, cycles, NOCAP)
    cut = (order, cycles, 0.3 * used.mean(), 1.4 * used.mean())
    aware = finetune(p90, m90, STAGES[2], seed, cut)
    p90 = finetune(p90, m90, STAGES[2], seed)
    dense = finetune(dense, ones, STAGES[2], seed)
    p80 = finetune(p80, m80, STAGES[2], seed)
    result['dense'][21].append(accuracy(dense))
    result['80 % pruned'][21].append(accuracy(p80))
    result['90 % pruned'][21].append(accuracy(p90))
    result[ROWS[3]][21].append(accuracy(aware))
    result[ROWS[4]][21].append(accuracy(aware, order, BUDGET))

for name in ROWS:
    print(f'{name:45s}', {k: [f'{a:.2f}' for a in v] for k, v in result[name].items() if v})


def cell(values):
    if not values:
        return '-'
    return f'{np.mean(values):.2f}% ({min(values):.2f} to {max(values):.2f})'


lines = [
    '# Fair baseline', '',
    'Written by `software/dense_baseline.py`. Every model starts from `models/baseline_fp32.pth`',
    f'({accuracy(start):.2f}% in integer arithmetic) and gets the same number of further epochs. Accuracy on',
    '10,000 MNIST test images, exact integer arithmetic of the hardware: mean of three random seeds,',
    'lowest and highest in brackets.', '',
    '| Model | 5 epochs | 13 epochs | 21 epochs |', '|---|---|---|---|']
for name in ROWS:
    lines.append(f'| {name} | ' + ' | '.join(cell(result[name][k]) for k in (5, 13, 21)) + ' |')
lines += ['', 'The 90 % models are pruned to 80 % first and to 90 % after 5 epochs, so they have no value',
          'there. The budget is part of the last 8 epochs only.']
OUT.write_text('\n'.join(lines) + '\n')
print(f'\nwritten: {OUT}')
