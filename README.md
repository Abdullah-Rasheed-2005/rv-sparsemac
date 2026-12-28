# RV-SparseMAC

[![ci](https://github.com/Abdullah-Rasheed-2005/rv-sparsemac/actions/workflows/ci.yml/badge.svg)](https://github.com/Abdullah-Rasheed-2005/rv-sparsemac/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A zero-skipping neural-network accelerator in Verilog, attached to a PicoRV32
RISC-V core through custom instructions, with a hard limit on its run time.

After pruning, most weights of a neural network are zero, and most MNIST pixels
are zero too. An accelerator that skips both kinds of zeros does about 25 times
fewer multiply-accumulates (MACs) than a dense one. The catch is that its run
time then depends on the image, so there is no worst-case guarantee and the run
time leaks information about the input. This project builds the whole chain,
from training to RTL to firmware, and adds a hardware cycle budget and a
constant-time mode: the budget bounds the worst case for about 0.3 points
of accuracy, and the constant-time mode makes the run time the same for every image.

Everything runs in simulation and is checked bit for bit against golden values
from the integer software model. The complete system is placed and routed for a
Nexys A7-100T board (Xilinx Artix-7) and meets its timing at 50 MHz, but it has
not run on the board yet.

## Key results

Cycle counts come from RTL simulation of 100 MNIST test images, accuracies from all 10,000 test
images. The simulation numbers are reproduced by `make report`
([docs/results.md](docs/results.md)), the ECP5 numbers by `make synth` and
`make synth-timing` ([docs/synthesis.md](docs/synthesis.md)), the Artix-7 numbers
by the Vivado script ([docs/fpga.md](docs/fpga.md); built before the last timing
change of the RTL, which is described there). The first three
rows use the 80% pruned model; the budget rows use the 90% pruned, budget-aware
model.

| What | Result |
|---|---|
| Accelerator cycles per image (zero weights and zero activations skipped) | 2,163 |
| Same network, only zero weights skipped / nothing skipped | 11,030 / 51,186 |
| Speed-up over the same algorithm in C on PicoRV32 (whole loop / compute only) | 19.6x / 75.6x |
| Accelerator cycles with every pixel at 255, without / with the layer-1 budget | 5,898 / 1,356 |
| Limit that the hardware guarantees for every image with the budget | 1,800 cycles (slowest of 100 test images: 1,532) |
| Accuracy without / with the budget (90% pruned model) | 96.85% / 96.81% |
| Constant-time mode | 1,801 cycles for every image |
| Fashion-MNIST on the same hardware, without / with a budget | 86.27% / 86.02% |
| ECP5 resources, whole co-processor | 2,538 LUT4, 715 FF, 21 block RAM, 1 multiplier |
| Cost of the budget and constant-time logic | +130 LUT4, +18 FF, no memory |
| ECP5 clock frequency after place and route (one nextpnr run) | 45 MHz |
| Artix-7, whole co-processor (Vivado, placed and routed) | 1,154 LUT, 561 FF, 7 block RAM, no DSP |
| Artix-7, complete system on the Nexys A7-100T | 50 MHz met, 5.66 ns slack |

![Accelerator cycles per image without a budget, with the budget and in constant time](docs/images/run_time.png)

*90% pruned, budget-aware model, RTL simulation. Without a budget an image with every
pixel at 255 takes 5,898 cycles, 4.5 times as long as the average test image.*

The speed-up is quoted against a CPU that also skips zeros. The much larger
figure against a dense CPU loop is in docs/results.md, but it is not a fair
comparison.

## How it works

```
 Python (software/)                      Verilog (hardware/)               C (firmware/)
 ---------------------------------       -------------------------         --------------------------
 train 784-64-10 MLP                     sparse_mlp_zs.v                   main.c
   -> prune fc1, fine-tune                 input-stationary, skips           runs 100 images, checks
   -> int8 weights, integer-only            zero weights and zero            every logit against the
      inference (golden values)            activations, cycle budget         CPU's own result
   -> hex files (CSR / CSC lists)  ---->  sparsemac_pcpi.v           <---  smac.h: SMAC.* custom
                                            PCPI custom instructions,        instructions
                                            image loader (bus master)
                                          PicoRV32 (third_party/)
```

1. **Model.** A 784-64-10 fully connected network is trained on MNIST. The
   smallest 80% (main simulations) or 90% (budget model) of the first-layer
   weights are pruned and the network is fine-tuned with the mask held fixed.
2. **Integers only.** Weights become int8 with one symmetric scale per layer,
   pixels stay 0..255, sums are 32-bit and the hidden layer is scaled by a right
   shift. This is exactly what the hardware computes, so the Python model gives
   golden values for every logit.
3. **Accelerator.** `sparse_mlp_zs.v` keeps a list of the nonzero inputs and
   reads the weights by column, so both loops contain only nonzero values and
   almost every cycle does a useful MAC.
4. **Bounded run time.** The inputs are visited most-useful-first. A cycle
   budget for layer 1 stops the work at a fixed cost, and the model is
   fine-tuned for that cut. A constant-time mode pads every run to the same
   length.
5. **RISC-V system.** PicoRV32 talks to the accelerator through six custom
   instructions (`SMAC.LDW`, `RUN`, `LOGIT`, `CYC`, `CFG`, `RUNM`). With
   `SMAC.RUNM` the accelerator fetches the image from RAM itself.

Details: [docs/architecture.md](docs/architecture.md) (network and integer
pipeline) and [docs/hardware.md](docs/hardware.md) (accelerator, custom
instructions, run-time budget).

## Getting started

### Requirements

- Ubuntu 24.04, native or under WSL (other Linux systems should work with the same packages)
- Icarus Verilog, Yosys and the RISC-V cross compiler:
  ```bash
  sudo apt install iverilog yosys gcc-riscv64-unknown-elf python3-venv
  ```
- Python 3.10 or newer (PyTorch is installed by `make venv`)
- Optional, for `make synth-timing`: `nextpnr-ecp5`

### Clone and check

```bash
git clone --recurse-submodules https://github.com/Abdullah-Rasheed-2005/rv-sparsemac.git
cd rv-sparsemac
make venv && source venv/bin/activate
make test
```

`make test` runs the checks that need neither PyTorch nor the MNIST download:
the hex-file check, the accelerator testbenches (all except the two that use the
trained budget models), the board design with 3 images and the full RISC-V system
simulation (about 10 minutes, most of it `sim-soc`). Each testbench ends with a
`PASS:` line, and a failing one stops `make` with exit code 1. The same checks
run on GitHub for every push.

The trained models are in `models/` and the hex files in `hardware/mem/`, so
nothing has to be trained first.

### Common targets

```bash
make help            # every target with a one-line description

# software (MNIST is downloaded on first use)
make train           # train the float32 baseline
make finetune        # prune fc1 (70/80/90%) and fine-tune
make export          # integer inference and hex files in hardware/mem/
make verify          # check the hex files against the golden values

# accelerator alone
make sim-zs          # zero-skipping accelerator, 100 golden images + stress tests
make sim-zs-budget   # cycle budget and constant time
make sim-zs-worst    # the time limit with an artificial worst-case network
make sim-dense       # the same engine with nothing skipped (dense baseline)

# RISC-V system
make sim-soc         # PicoRV32 + accelerator run the firmware on 100 images
make sim-soc-budget  # the CPU sets the budget with SMAC.CFG

# FPGA
make synth           # ECP5 cell counts, written to docs/synthesis.md
make sim-gate        # the synthesized netlist runs the budget testbench
make sim-fpga        # the Nexys A7-100T board design (Vivado and QuestaSim: hardware/fpga/README.md)

# everything
make report          # run all simulations and rewrite docs/results.md (about an hour)
```

`train_baseline.py` uses no fixed seed, so retraining gives a slightly
different baseline. The hardware results and the accuracy tables come from the
committed models; the budget studies fine-tune further models when they run.
The studies use fixed seeds, but PyTorch does not give the same bits on every
computer. In one repeat on another machine most MNIST numbers were identical (the
largest change was 0.4 points, at a budget of 400 cycles), and the Fashion-MNIST
accuracies moved by up to 0.9 points.
`make synth` alone rewrites docs/synthesis.md without the clock frequency; run
`make synth-timing` (needs nextpnr-ecp5) to measure it again.

## Results in more detail

### Accuracy (10,000 test images)

| Model | Accuracy |
|---|---|
| Float32 baseline | 96.82% |
| fc1 pruned 80%, fine-tuned, float | 96.87% |
| fc1 pruned 80%, fine-tuned, integer pipeline | 96.89% |
| fc1 pruned 90%, fine-tuned, int8 | 95.73% |
| fc1 pruned 90%, budget-aware fine-tuning, no budget | 96.85% |
| fc1 pruned 90%, budget-aware fine-tuning, budget 1,000 cycles | 96.81% |

These models were not all trained for the same number of epochs. With equal training
(21 more epochs from the baseline, integer arithmetic, mean of three seeds,
[docs/dense_baseline.md](docs/dense_baseline.md)):

| Model | Accuracy |
|---|---|
| Dense | 97.48% |
| fc1 pruned 80% | 97.21% |
| fc1 pruned 90% | 97.03% |
| fc1 pruned 90%, budget-aware, budget 1,000 cycles | 96.74% |

So pruning to 90% costs 0.45 points and the budget another 0.29. Only 0.11 of the
0.29 come from the cut itself, the rest from the budget-aware training. With the
budget switched off, that model reaches 96.85%.

### Work per image (100 test images)

| Method | MACs per image | Reduction |
|---|---|---|
| Dense | 50,816 | 1.0x |
| Skip zero weights | 10,666 | 4.8x |
| Skip zero inputs | 9,347 | 5.4x |
| Skip both | 2,077 | 24.5x |

The zero-skipping accelerator needs 2,163 cycles for those 2,077 MACs; the rest
is pipeline start-up and the two finish sweeps.

### Bounded run time (layer 1, 10,000 test images, exact hardware arithmetic)

| Model | Accuracy | Average cycles | Guaranteed worst case |
|---|---|---|---|
| 80% pruned, no budget (plain fine-tuning) | 97.07% | 1,857 | 10,036 |
| 90% pruned, no budget | 96.85% | 923 | 5,483 |
| **90% pruned, budget 1,000** | **96.81%** | **857** | **1,000** |
| Pruning alone until the worst case is 1,000 (605 weights left) | 87.70% | - | 1,000 |

![Test accuracy against the guaranteed worst case for four pruning levels](docs/images/budget_accuracy.png)

*One line per pruning level, one training seed each. The open markers are the same
models without a budget. Budgets of 400 cycles are in
[docs/budget_pareto.md](docs/budget_pareto.md).*

In the table above, the last row is the obvious alternative: prune until even the worst image is
fast enough. In the same experiment a budget with the same worst case keeps
95.37% against 87.70% (docs/budget_study.md, section B). Why the budget works and what it
does not cover is explained in [docs/hardware.md](docs/hardware.md), section 6.

## Documentation

| Document | Contents |
|---|---|
| [docs/architecture.md](docs/architecture.md) | The network, the integer pipeline and the hex export |
| [docs/hardware.md](docs/hardware.md) | The accelerator step by step, custom instructions, memory map, run-time budget, verification |
| [docs/results.md](docs/results.md) | Every measured number (the hardware part is written by `make report`) |
| [docs/budget_study.md](docs/budget_study.md) | Seeds, fixed-worst-case alternatives and the timing leak |
| [docs/order_study.md](docs/order_study.md) | What the input order and counting in cycles bring, at the same worst case |
| [docs/dense_baseline.md](docs/dense_baseline.md) | Dense and pruned models with the same number of epochs |
| [docs/budget_pareto.md](docs/budget_pareto.md) | Pruning and the budget together; how the hardware model was chosen |
| [docs/fashion_pareto.md](docs/fashion_pareto.md) | The same study on Fashion-MNIST |
| [docs/synthesis.md](docs/synthesis.md) | ECP5 resources and clock frequency (written by `make synth`) |
| [docs/fpga.md](docs/fpga.md) | Vivado and QuestaSim results: timing, critical path, resources, power estimate |
| [docs/related_work.md](docs/related_work.md) | Earlier papers, and what this project adds to them |
| [docs/images/](docs/images) | Figures, drawn by `software/plot_results.py` from the tables in docs/, and a QuestaSim screenshot |
| [paper/](paper) | Draft of a paper in the IEEE format |
| [docs/roadmap.md](docs/roadmap.md) | What is done and what is next |
| [hardware/README.md](hardware/README.md) | Index of the RTL, testbenches and memory files |
| [hardware/fpga/README.md](hardware/fpga/README.md) | Nexys A7-100T build with Vivado, waveforms with QuestaSim |

## Repository layout

```
rv-sparsemac/
|-- Makefile              every step as a make target (make help)
|-- requirements.txt      Python packages
|-- docs/                 design notes and measured results
|-- software/             Python: train, prune, quantize, export, budget studies
|   `-- learning/         small exercises on pruning and quantization
|-- models/               trained weights (.pth) and input orders
|-- hardware/
|   |-- rtl/              Verilog design
|   |-- tb/               Verilog testbenches
|   |-- mem/              hex weights and golden values for $readmemh
|   |-- synth/            files used only for synthesis and gate-level simulation
|   |-- fpga/             Nexys A7-100T build: top module, constraints, Vivado and QuestaSim scripts
|   `-- third_party/      PicoRV32 (git submodule)
|-- firmware/             C program and custom-instruction header for PicoRV32
|-- scripts/              write the measured numbers into docs/
|-- paper/                draft of a paper (LaTeX and PDF)
`-- .github/workflows/    continuous integration (make test, make synth)
```

## Limitations

- Not on a board yet. The timing is met for the Nexys A7-100T and the synthesized
  netlist passes in simulation, but no result comes from real hardware.
- Energy is not measured. The power figure in docs/fpga.md is a tool estimate.
- One small network (784-64-10) on two datasets. The budget idea is not shown
  on larger networks or convolutions.
- The hard budget covers layer 1 only. Layer 2 is small and bounded by its own
  size; the constant-time mode covers the whole run.
- The model and the budget were chosen by looking at test-set accuracy of a few
  configurations, which is slightly optimistic (docs/hardware.md, section 6.6).

## Acknowledgements

- [PicoRV32](https://github.com/YosysHQ/picorv32) by Claire Xenia Wolf (ISC license), used unchanged as a git submodule.
- Icarus Verilog, Yosys and nextpnr for simulation and synthesis; Vivado and QuestaSim for the FPGA build.

## License

MIT, see [LICENSE](LICENSE). PicoRV32 keeps its own ISC license.
