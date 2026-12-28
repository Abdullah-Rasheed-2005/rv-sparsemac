# Roadmap

## Phase 1 - Software pipeline (done)

- [x] Train the float32 baseline (96.82%)
- [x] Measure weight ranges and near-zero statistics
- [x] Prune and quantize without retraining (find the limits)
- [x] Prune fc1 and fine-tune with a mask (80%: 96.87%)
- [x] Integer-only inference (96.89%)
- [x] Export hex files and golden vectors
- [x] Verify the export (100/100 exact match)

## Phase 2 - Accelerator (done)

- [x] MAC unit: unsigned x signed, 32-bit accumulator (`mac.v`)
- [x] Sparse dot-product engine: only the nonzero weights of one neuron
- [x] Control FSM: load, compute, ReLU + shift, store
- [x] Full fc1 + fc2 inference in simulation, matching the golden logits
- [x] Zero skipping on the activation side too (`sparse_mlp_zs.v`, weights by column)
- [x] Dense reference in simulation (`make sim-dense`: the same engine fed every weight)

## Phase 3 - RISC-V integration (done)

- [x] PicoRV32 as a git submodule in `hardware/third_party/`
- [x] The accelerator as a PCPI co-processor (`SMAC.LDW`, `SMAC.RUN`, `SMAC.LOGIT`, `SMAC.CYC`)
- [x] C firmware that runs MNIST inference on the core and checks the accelerator (`firmware/main.c`)
- [x] Cycle comparison: software loops on the CPU vs both accelerators (`make report`)
- [x] The accelerator reads the image from RAM itself (second bus master, `SMAC.RUNM`)

## Phase 4 - Bounded run time (done)

- [x] Software study: hard layer-1 budget, fixed input order, budget-aware fine-tuning
- [x] Budget and constant-time mode in `sparse_mlp_zs.v`, bit-exact against the software rule
- [x] `SMAC.CFG` instruction; SoC simulation with the budget set by the CPU
- [x] The loader applies the input order, so the bound and the constant time cover the whole instruction
- [x] Three random seeds and two other ways to guarantee the same worst case (`docs/budget_study.md`)
- [x] Timing leak in software: digit guessed from the cycle count, with and without the budget (`docs/budget_study.md`)
- [x] Pruning and the budget together; hardware model = 90% pruned, budget 1,000 (`docs/budget_pareto.md`)
- [x] Second dataset, Fashion-MNIST: software study and the same RTL (`make sim-zs-fashion`, `make sim-soc-fashion`)

## Phase 5 - FPGA (in progress)

- [x] Synthesis for a Lattice ECP5 (`make synth`, `docs/synthesis.md`); memories map to block RAM
- [x] Place and route for a first clock estimate (`make synth-timing`)
- [x] Gate-level simulation of the synthesized accelerator (`make sim-gate`)
- [x] Continuous integration: `make test` and `make synth` on every push
- [x] Board design for the Nexys A7-100T with Vivado and QuestaSim scripts, simulated with the complete firmware (`hardware/fpga/`)
- [x] Synthesis, implementation and timing with Vivado: 50 MHz met (`docs/fpga.md`)
- [x] Synthesized netlist simulated in Vivado, all testbenches in QuestaSim
- [x] Remove the false critical path of the finish sweep: ECP5 clock from 38 to 47 MHz (average of six seeds), same cycle counts (`docs/fpga.md`)
- [x] Repeat the Vivado build with this change: slack at 50 MHz from 4.18 to 5.66 ns
- [ ] Shorten the longest paths: the finish sweep on the Artix-7, the budget check on the ECP5
- [ ] Run the system on an FPGA board, results over UART, cycle counts compared with simulation
- [ ] Measure power and energy per inference

## Phase 6 - Write-up

- [x] Plots of cycles and accuracy against sparsity and budget (`software/plot_results.py`)
- [x] Fair baseline: the dense model with the same number of epochs (`docs/dense_baseline.md`)
- [x] Comparison with related work (`docs/related_work.md`)
- [x] Input order and kind of limit compared at the same worst case (`docs/order_study.md`)
- [x] First draft of a paper (`paper/`)
- [ ] Final write-up with the results from the board
