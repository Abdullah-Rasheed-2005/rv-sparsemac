# Memory files

The weights and golden values of the 80% pruned model (`models/pruned_fc1_80.pth`),
read by the testbenches with `$readmemh`. Written by `make export`
(`software/export_int8.py`, dense files) and `make export-sparse`
(`software/export_sparse.py`, sparse files). Do not edit by hand.

The budget and Fashion-MNIST simulations use other models; their files are
written into `build/budget_mem/` and `build/fashion_mem/` by
`software/export_budget.py` and are not kept in the repository.

| File | Content | Format |
|---|---|---|
| `fc1_weights.hex` | fc1 weights, 64 x 784, one neuron after another | 2 hex digits per line (int8) |
| `fc1_bias.hex` | fc1 bias, 64 values | 8 hex digits per line (int32) |
| `fc2_weights.hex` | fc2 weights, 10 x 64 | 2 hex digits per line (int8) |
| `fc2_bias.hex` | fc2 bias, 10 values | 8 hex digits per line (int32) |
| `test_images.hex` | first 100 test images, 784 pixels each | 2 hex digits per line (uint8) |
| `test_labels.txt` | true digit of each image | one number per line |
| `golden_logits.txt` | expected fc2 outputs (10 numbers per image) | text |
| `golden_pred.txt` | expected predicted digit | one number per line |
| `params.txt` | sparsity, hidden shift, scales | `key=value` |

Sparse files, written by `export_sparse.py` (only nonzero weights are kept):

| File | Content | Format |
|---|---|---|
| `fc1_nz_idx.hex`, `fc2_nz_idx.hex` | input index of each nonzero weight | 4 hex digits per line |
| `fc1_nz_val.hex`, `fc2_nz_val.hex` | the nonzero weight (int8) | 2 hex digits per line |
| `fc1_nz_ptr.hex`, `fc2_nz_ptr.hex` | neuron n owns list entries `ptr[n]` .. `ptr[n+1]-1` | 4 hex digits per line (65 / 11 lines) |
| `golden_fc1_acc.hex` | raw fc1 dot products, first 10 images, no bias | 8 hex digits per line (int32) |
| `fc1_csc_ptr.hex`, `fc2_csc_ptr.hex` | the same weights stored by COLUMN: input `j` owns entries `ptr[j]` .. `ptr[j+1]-1` | 4 hex digits per line (785 / 65 lines) |
| `fc1_csc_row.hex`, `fc2_csc_row.hex` | output neuron of each column entry | 2 hex digits per line |
| `fc1_csc_val.hex`, `fc2_csc_val.hex` | the nonzero weight (int8) of each column entry | 2 hex digits per line |
| `golden_hidden.hex` | hidden values of the first 10 images | 2 hex digits per line |
| `golden_fc2_acc.hex` | raw fc2 dot products, first 10 images, no bias | 8 hex digits per line (int32) |
| `hidden_shift.hex` | hidden right-shift (from `params.txt`) | 2 hex digits, one line |
| `order.hex` | input order for the image loader (`SMAC.RUNM`): input k = pixel `order[k]`; 0, 1, 2, ... for this model | 4 hex digits per line |
| `golden_logits.hex` | golden logits of all 100 images, 10 per image | 8 hex digits per line (int32) |

Negative numbers are stored in two's complement (`software/hexio.py` reads and
writes them).
