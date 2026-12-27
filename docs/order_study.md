# Order and limit study

Written by `software/order_study.py`. Accuracy on 10,000 MNIST test images, exact integer
arithmetic of the hardware, mean of three random seeds. Every model starts from
`models/pruned_fc1_80.pth` and is fine-tuned for 8 more epochs. Every rule in one column
guarantees the same worst case for layer 1.

| Limit counted in | Input order | Fine-tuned with the cut | 1,000 cycles | 1,300 cycles | 1,700 cycles | 2,200 cycles | largest spread |
|---|---|---|---|---|---|---|---|
| nonzero pixels | raster | no | 30.32% | 31.19% | 36.11% | 49.55% | 0.39 |
| nonzero pixels | raster | yes | 61.67% | 66.81% | 74.40% | 84.45% | 0.24 |
| nonzero pixels | most useful first | no | 50.90% | 59.77% | 72.33% | 85.36% | 0.76 |
| nonzero pixels | most useful first | yes | 87.24% | 91.14% | 93.45% | 95.17% | 0.19 |
| cycles | raster | no | 48.02% | 62.13% | 81.08% | 94.09% | 0.52 |
| cycles | raster | yes | 84.83% | 90.10% | 94.55% | 96.07% | 0.36 |
| cycles | most useful first | no | 85.67% | 92.53% | 95.98% | 96.91% | 0.53 |
| cycles | most useful first | yes | 95.37% | 96.05% | 96.69% | 96.90% | 0.11 |

The pixel limits that guarantee these worst cases are 30, 40, 56, 76 nonzero pixels
(model before fine-tuning). They are low because a pixel limit has to assume the most
expensive pixels, while the cycle limit counts what each pixel really costs.

The first row with "yes" is the rule of a fixed number of pixels in raster order, as in
SparsePixels ([related_work.md](related_work.md)), applied to this network. The last row is
the budget of this project. Largest spread: largest difference between two seeds in the row,
in points.
