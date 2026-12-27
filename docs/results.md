# Results

All numbers were measured on the 10,000 MNIST test images unless noted. The
sections up to "Full inference" were written by hand from the script outputs;
the section "Hardware and RISC-V results" at the end is written by
`make report` from the simulation logs.

## Weight statistics (baseline model)

| Layer | Weights | Range | int8 scale (max/127) |
|---|---|---|---|
| fc1 | 50,176 | -0.576 .. 0.688 | 0.00542 |
| fc2 | 640 | -0.910 .. 0.513 | 0.00716 |

## Pruning without retraining (int8 weights)

Pruning both layers by the same fraction (`sweep_prune_both_layers.py`):

| Pruned | Accuracy |
|---|---|
| 0% | 96.83% |
| 30% | 96.69% |
| 50% | 95.02% |
| 70% | 77.24% |
| 90% | 26.07% |

Pruning only fc1 and keeping fc2 dense (`sweep_prune_fc1.py`):

| fc1 pruned | Accuracy |
|---|---|
| 30% | 96.78% |
| 50% | 96.77% |
| 60% | 96.32% |
| 70% | 94.72% |
| 80% | 89.79% |
| 90% | 59.63% |

Lesson: fc2 is small and sensitive. Keep it dense and prune fc1.

## Pruning with fine-tuning (`finetune_pruned.py`)

5 epochs of training after pruning, with the mask applied after every step.

| fc1 pruned | After pruning | After fine-tune | Fine-tune + int8 |
|---|---|---|---|
| 70% | 94.81% | 97.13% | 97.11% |
| 80% | 89.78% | 96.87% | 96.88% |
| 90% | 59.73% | 95.67% | 95.73% |

Note: the 70% model scores higher than the 96.82% baseline. Part of this comes
from the extra 5 epochs of training, not from pruning. With the same
5 extra epochs the dense network reaches 97.25% (integer arithmetic, mean of three
seeds, [dense_baseline.md](dense_baseline.md)), so pruning does not improve the accuracy.

## Integer-only pipeline (80% pruned model)

| Item | Value |
|---|---|
| Float accuracy | 96.87% |
| Pure integer accuracy | 96.89% |
| Hidden shift | 13 |
| fc1 nonzero weights | 10,033 / 50,176 |
| fc2 nonzero weights | 633 / 640 |
| Zero input pixels | 80.7% |
| Zero hidden values | 41.8% |
| Golden logits exact match | 100 / 100 |

## MAC operations per image (100 test images)

| Method | MACs | Reduction |
|---|---|---|
| Dense | 50,816 | 1.0x |
| Skip zero weights | 10,666 | 4.8x |
| Skip zero inputs | 9,347 | 5.4x |
| Skip both | 2,077 | 24.5x |

These are operation counts, not cycle counts. The measured cycles are in the
sections below.

## Sparse dot-product engine (simulation)

`hardware/rtl/sparse_dot.v` skips zero weights; it does not skip zero inputs.
Measured with `make sim-sparse` on the first 10 test images, one MAC per cycle:

| Layer | Cycles per image | Dense (no skipping, calculated) |
|---|---|---|
| fc1 | 10,219 | 50,368 |
| fc2 | 663 | 670 |
| Total | 10,882 | 51,038 |

About 4.7x fewer cycles from skipping zero weights. The dense column is
calculated as (inputs + 3) cycles per neuron for the same engine, not simulated.
These numbers cover only the dot-product engine. Bias, ReLU, shift, memory
loading and the control FSM are not included here; the next section has them.

One fc1 neuron has no nonzero weights left after pruning (count = 0).

## Full inference (simulation)

`hardware/rtl/sparse_mlp.v` runs the whole network (784 -> 64 -> 10) on its own:
fc1 neurons, bias, ReLU, shift, saturate at 127, hidden RAM, fc2 neurons and argmax.
Measured with `make sim-mlp` on the first 100 test images:

- 1000 of 1000 logits match `golden_logits` bit for bit.
- Predictions match, accuracy 98% on these 100 images.
- 11,030 cycles per image (start to done), about 148 cycles more than the
  dot-product engine alone (10,882), so the control FSM overhead is small.

This design skips only zero weights. `sparse_mlp_zs.v` also skips zero pixels
and zero hidden values; its numbers are in the next section.

## Hardware and RISC-V results (simulation)

All numbers in this section were produced by `make report` from the simulation
logs; none is typed by hand. Clock cycles of the RTL simulation, not FPGA timing.

### Accelerator alone (start to done, 100 golden images)

| Design | Cycles per image | Notes |
|---|---|---|
| `sparse_mlp.v` fed every weight (dense reference) | 51,186 | `make sim-dense`, same engine, nothing skipped |
| `sparse_mlp.v`, skips zero weights | 11,030 | `make sim-mlp`, includes bias/ReLU/shift/argmax |
| `sparse_mlp_zs.v`, skips zero weights and zero activations | 2,163 | `make sim-zs`, min 1,034, max 3,627 |

- Useful MACs per image (nonzero pixel x nonzero weight, both layers): 2,077.
  `sparse_mlp_zs.v` needs 86 cycles more than that for pipeline start-up and the two finish sweeps.
- Speedup of `sparse_mlp_zs.v` over `sparse_mlp.v`: 5.10x. Over the dense reference: 23.7x.
- Speedup of `sparse_mlp.v` over the dense reference: 4.64x.
- Data dependent: an all-zero image takes 280 cycles, an all-255 image 10,722 cycles (nothing to skip in the pixels).
- Accuracy on these 100 images: 98%.
- Correctness: 100 golden images bit-exact, plus 24 stress images against a dense
  reference model, plus an artificial network with saturation, ties and empty
  columns (`make sim-zs-edge`, 2,233 cycles per image there).

### PicoRV32 + accelerator (`make sim-soc`, `make sim-soc-ws`)

Per image, measured by the firmware with `rdcycle`. The CPU memory has one wait
state per access. Software figures are averages over 1 (dense), 2 (skip zero pixels)
and 100 (CSC) images.

| System | Cycles per image | Relative to dense software |
|---|---|---|
| CPU only, plain dense C | 2,187,920 | 1.0x |
| CPU only, C that skips zero pixels | 462,416 | 4.7x |
| CPU only, C with the accelerator's algorithm (CSC: skips zero weights and activations) | 163,694 | 13.4x |
| CPU + `sparse_mlp.v` (zero weights), whole loop | 17,232 | 127x |
| CPU + `sparse_mlp_zs.v` (zero weights and activations), whole loop | 8,366 | 262x |
| CPU + `sparse_mlp_zs.v`, image fetched by the accelerator (`SMAC.RUNM`), whole loop | 3,592 | 609x |

The accelerator rows include loading the image, running, and reading the ten
logits. Split for `sparse_mlp_zs.v` with `SMAC.LDW`:

| Part | Cycles per image |
|---|---|
| Load pixels (196 x `SMAC.LDW`) | 5,836 |
| `SMAC.RUN` (waiting for the accelerator) | 2,174 |
| Read 10 logits (`SMAC.LOGIT`) | 356 |
| Accelerator compute only (`SMAC.CYC`) | 2,164 |

- Fair comparison (same algorithm and weight format in C on the CPU): the whole
  accelerated loop is 19.6x faster than the CSC software, the compute alone 75.6x.
- The larger ratios against the dense and skip-zero-pixels programs mostly measure a
  better algorithm, not the hardware: the CSC software alone is already 13.4x faster than dense C.
- Loading the image costs 70% of the accelerated loop with `SMAC.LDW`.
- With `SMAC.RUNM` the accelerator reads the image from RAM itself: 3,592 cycles for the whole loop,
  2.3x faster than with `SMAC.LDW` and 45.6x faster than the CSC software. The instruction
  itself takes 3,344 cycles, of which 1,180 are fetching and ordering the pixels.
- Accuracy on 100 images through the CPU: 98/100. Software and accelerator logits
  were compared by the firmware: 0 mismatches. The testbench also compared all 1000 logits with `golden_logits`.
- Handshake tests of the custom instructions without a CPU: `make sim-pcpi` passes
  (including instructions that must be ignored).

### Bounded run time (`make sim-zs-budget`, `make sim-soc-budget`)

Model: the 90 % pruned network after budget-aware fine-tuning (`models/budget_fc1_90.pth`),
inputs stored most-useful-first. Layer-1 budget: 1,000 cycles. Why this model and this
budget: [budget_pareto.md](budget_pareto.md) and [budget_study.md](budget_study.md).
The accuracy lines are computed by `software/export_budget.py` on all 10,000 test images with
the same rule as the hardware; the cycle counts are RTL simulation of 100 test images.

| | No budget | Budget 1,000 | Budget 1,000 + constant time |
|---|---|---|---|
| Accuracy, 10,000 images | 96.85% | 96.81% | 96.81% |
| Accelerator cycles per image, average | 1,319 | 1,274 | 1,801 |
| Accelerator cycles, slowest of the 100 test images | 2,041 | 1,532 | 1,801 |
| Accelerator cycles, all-255 image (most work in layer 1) | 5,898 | 1,356 | 1,801 |
| Guaranteed limit for every image (budget + 800) | none | 1,800 | 1,801 |
| Whole loop on PicoRV32, pixels sent with `SMAC.LDW` | 7,522 | 6,581 | 7,108 |
| Whole loop on PicoRV32, image fetched by the accelerator (`SMAC.RUNM`) | - | 2,706 | 3,233 |

- Switching the budget on costs this model 0.04 points of accuracy. It cuts the all-255 image from
  5,898 to 1,356 cycles (4.3x) and the average from 1,319 to 1,274 cycles.
  The guarantee is the limit of 1,800 cycles, and the testbench checks it in every run. With the budget the
  all-255 image is not the slowest one: it fills the budget too, but other images have more work in layer 2.
- Layer 1 alone, on all 10,000 images (no simulation): average 923 cycles and maximum 1,893 without a
  budget, 5,483 for the all-255 image; average 857 and maximum 1,000 with the budget.
- The budget changes the logits of 26 of the 100 test images. All logits match the golden values of
  `software/budget_lib.py` bit for bit, so the accuracy claim and the hardware use the same rule.
- Constant time: all images, an all-zero and an all-255 image finish after exactly 1,801 accelerator cycles.
  Seen from the CPU (`SMAC.CYC`, 100 images): minimum 1,801, maximum 1,801;
  with the budget only: minimum 801, maximum 1,532.
  Constant time costs 41% more cycles than the budget alone.
- All-255 image through the CPU (`SMAC.CYC`): 5,898 without a budget, 1,356 with the budget,
  1,801 in constant time. The 5 passes of the SoC simulation were checked against the golden values.
- With `SMAC.LDW` the CPU spends 6,192 cycles per image on sending pixels and reading logits, whatever the
  budget is, and the images in RAM must already be stored most-useful-first.
- With `SMAC.RUNM` the accelerator reads the image from RAM itself (normal pixel order) and applies the
  order: 1,180 cycles for every image, the same for all of them. The whole loop then takes
  2,706 cycles on average (minimum 2,233, maximum 2,964) with the budget.
  In constant time the CPU measures 3,233 to 3,233 cycles for the whole loop over 100 images,
  and the all-255 image takes 2,981 instruction cycles (2,536 with the budget only).
  So the bound and the constant time cover the whole inference, not only the accelerator.
- The loader made 39,592 bus reads and waited 202 cycles in total for the CPU (its one prefetch per instruction).
- Limits: `SMAC.RUNM` spends about as many cycles on fetching and ordering as on computing for this small network.

### Bounded run time on Fashion-MNIST (`make sim-zs-fashion`, `make sim-soc-fashion`)

The same hardware, only the weights, the order table and the images are different. About half of the
pixels are zero here (MNIST: about 81 %), so every image costs more cycles.
Model: the 90 % pruned network after budget-aware fine-tuning (`models/fashion_fc1_90.pth`),
inputs stored most-useful-first. Layer-1 budget: 1,850 cycles. Why this model and this
budget: [fashion_pareto.md](fashion_pareto.md).
The accuracy lines are computed by `software/export_budget.py` on all 10,000 test images with
the same rule as the hardware; the cycle counts are RTL simulation of 100 test images.

| | No budget | Budget 1,850 | Budget 1,850 + constant time |
|---|---|---|---|
| Accuracy, 10,000 images | 86.27% | 86.02% | 86.02% |
| Accelerator cycles per image, average | 2,273 | 1,982 | 2,651 |
| Accelerator cycles, slowest of the 100 test images | 4,033 | 2,370 | 2,651 |
| Accelerator cycles, all-255 image (most work in layer 1) | 6,116 | 2,250 | 2,651 |
| Guaranteed limit for every image (budget + 800) | none | 2,650 | 2,651 |
| Whole loop on PicoRV32, pixels sent with `SMAC.LDW` | 8,476 | 7,289 | 7,958 |
| Whole loop on PicoRV32, image fetched by the accelerator (`SMAC.RUNM`) | - | 3,414 | 4,083 |

- Switching the budget on costs this model 0.25 points of accuracy. It cuts the all-255 image from
  6,116 to 2,250 cycles (2.7x) and the average from 2,273 to 1,982 cycles.
  The guarantee is the limit of 2,650 cycles, and the testbench checks it in every run. With the budget the
  all-255 image is not the slowest one: it fills the budget too, but other images have more work in layer 2.
- Layer 1 alone, on all 10,000 images (no simulation): average 1,837 cycles and maximum 5,048 without a
  budget, 5,755 for the all-255 image; average 1,571 and maximum 1,850 with the budget.
- The budget changes the logits of 26 of the 100 test images. All logits match the golden values of
  `software/budget_lib.py` bit for bit, so the accuracy claim and the hardware use the same rule.
- Constant time: all images, an all-zero and an all-255 image finish after exactly 2,651 accelerator cycles.
  Seen from the CPU (`SMAC.CYC`, 100 images): minimum 2,651, maximum 2,651;
  with the budget only: minimum 981, maximum 2,370.
  Constant time costs 34% more cycles than the budget alone.
- All-255 image through the CPU (`SMAC.CYC`): 6,116 without a budget, 2,250 with the budget,
  2,651 in constant time. The 5 passes of the SoC simulation were checked against the golden values.
- With `SMAC.LDW` the CPU spends 6,192 cycles per image on sending pixels and reading logits, whatever the
  budget is, and the images in RAM must already be stored most-useful-first.
- With `SMAC.RUNM` the accelerator reads the image from RAM itself (normal pixel order) and applies the
  order: 1,180 cycles for every image, the same for all of them. The whole loop then takes
  3,414 cycles on average (minimum 2,413, maximum 3,802) with the budget.
  In constant time the CPU measures 4,083 to 4,083 cycles for the whole loop over 100 images,
  and the all-255 image takes 3,831 instruction cycles (3,430 with the budget only).
  So the bound and the constant time cover the whole inference, not only the accelerator.
- The loader made 39,592 bus reads and waited 202 cycles in total for the CPU (its one prefetch per instruction).
- Limits: `SMAC.RUNM` spends about as many cycles on fetching and ordering as on computing for this small network.
