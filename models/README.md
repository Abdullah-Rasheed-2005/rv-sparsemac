# Models

PyTorch weight files (`.pth`, about 200 KB each) and the input orders used by
the run-time budget. The hardware results and the accuracy tables come from
these files, so nothing has to be retrained to reproduce them. The budget and
Fashion-MNIST studies (`budget_study.py`, `budget_pareto.py`, `fashion_pareto.py`)
also fine-tune further models while they run; those are not kept.

| File | Content | Written by |
|---|---|---|
| `baseline_fp32.pth` | float32 baseline, 96.82% test accuracy | `software/train_baseline.py` |
| `pruned_fc1_70.pth` | fc1 pruned 70%, fine-tuned | `software/finetune_pruned.py` |
| `pruned_fc1_80.pth` | fc1 pruned 80%, fine-tuned; exported to `hardware/mem/` | `software/finetune_pruned.py` |
| `pruned_fc1_90.pth` | fc1 pruned 90%, fine-tuned | `software/finetune_pruned.py` |
| `budget_fc1_80.pth` | 80% pruned, budget-aware fine-tuning | `software/budget_experiment.py` |
| `budget_order.txt` | input order of `budget_fc1_80.pth` (most useful pixel first) | `software/budget_experiment.py` |
| `budget_fc1_90.pth` | 90% pruned, budget-aware; the model of the budget simulations | `software/budget_pareto.py` |
| `budget_order_90.txt` | input order of `budget_fc1_90.pth` | `software/budget_pareto.py` |
| `fashion_fc1_90.pth` | Fashion-MNIST, 90% pruned, budget-aware | `software/fashion_pareto.py` |
| `fashion_order_90.txt` | input order of `fashion_fc1_90.pth` | `software/fashion_pareto.py` |

The budget scripts write their models into `build/`; the files above were
copied into `models/` by hand, so that a new run never overwrites them.

An order file has 784 lines: line `k` is the pixel that the hardware sees as
input `k`. `software/export_budget.py` turns a model and its order into the hex
files of `build/budget_mem/` or `build/fashion_mem/`.
