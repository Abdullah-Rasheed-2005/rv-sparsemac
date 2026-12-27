# Fair baseline

Written by `software/dense_baseline.py`. Every model starts from `models/baseline_fp32.pth`
(96.79% in integer arithmetic) and gets the same number of further epochs. Accuracy on
10,000 MNIST test images, exact integer arithmetic of the hardware: mean of three random seeds,
lowest and highest in brackets.

| Model | 5 epochs | 13 epochs | 21 epochs |
|---|---|---|---|
| dense | 97.25% (97.24 to 97.26) | 97.44% (97.35 to 97.53) | 97.48% (97.38 to 97.54) |
| 80 % pruned | 96.77% (96.73 to 96.80) | 97.09% (97.05 to 97.14) | 97.21% (97.19 to 97.25) |
| 90 % pruned | - | 96.84% (96.79 to 96.88) | 97.03% (97.02 to 97.04) |
| 90 % pruned, budget-aware, no budget | - | - | 96.85% (96.83 to 96.87) |
| 90 % pruned, budget-aware, budget 1,000 | - | - | 96.74% (96.70 to 96.78) |

The 90 % models are pruned to 80 % first and to 90 % after 5 epochs, so they have no value
there. The budget is part of the last 8 epochs only.
