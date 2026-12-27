# Hardware

The Verilog design, its testbenches and the memory files they read. How the
design works is explained in [../docs/hardware.md](../docs/hardware.md).

## Folders

| Folder | Content |
|---|---|
| `rtl/` | Verilog design files |
| `tb/` | testbenches named `tb_<module>.v`, plus `tb_zs_budget.v` (run-time budget) and `tb_soc.v` (whole system) |
| `mem/` | hex weights and golden values of the 80% pruned model ([mem/README.md](mem/README.md)) |
| `synth/` | files used only for synthesis and the gate-level simulation |
| `fpga/` | the complete system for the Nexys A7-100T board, with Vivado and QuestaSim scripts ([fpga/README.md](fpga/README.md)) |
| `third_party/` | PicoRV32 as a git submodule |

## Design files

| File | Content |
|---|---|
| `rtl/mac.v` | multiply-accumulate unit: unsigned 8-bit activation x signed 8-bit weight, 32-bit sum |
| `rtl/sparse_dot.v` | dot product of one neuron over its nonzero weights only |
| `rtl/sparse_mlp.v` | whole network, output by output; skips zero weights only (reference design) |
| `rtl/sparse_mlp_zs.v` | the accelerator: input by input, skips zero weights and zero activations; optional cycle budget and constant time |
| `rtl/sparsemac_pcpi.v` | PCPI wrapper for PicoRV32: the custom instructions `SMAC.LDW/RUN/LOGIT/CYC/CFG/RUNM` and the image loader (second bus master) |
| `synth/zs_nobudget.v` | the accelerator with the budget tied off, to measure what the budget costs (`make synth`) |
| `synth/dp16kd_sim.v` | simulation model of the ECP5 block RAM for `make sim-gate` (Yosys ships none) |

## Testbenches

Run every command from the repository root, inside the Python environment of `make venv`
(or add `PY=python3` to use the Python of the system, which then needs numpy). Each testbench prints a `PASS:`
line at the end; a failure prints `FAILED:` and ends the simulation with exit
code 1, so `make` stops.

| Command | Testbench | Checks |
|---|---|---|
| `make sim-mac` | `tb_mac.v` | the MAC unit against a model in the testbench |
| `make sim-sparse` | `tb_sparse_dot.v` | every neuron of 10 images against the golden dot products |
| `make sim-mlp` | `tb_sparse_mlp.v` | 100 images: every logit, every prediction, hidden values |
| `make sim-dense` | `tb_sparse_mlp.v` with `-DDENSE_REF` | the same engine fed every weight (measured dense baseline) |
| `make sim-zs` | `tb_sparse_mlp_zs.v` | 100 golden images and 24 stress images against a reference model |
| `make sim-zs-edge` | `tb_sparse_mlp_zs.v` | an artificial network with ties, saturation, an empty neuron and empty columns |
| `make sim-zs-budget` | `tb_zs_budget.v` | cycle budget bit-exact against `software/budget_lib.py`, time bound, constant time |
| `make sim-zs-worst` | `tb_zs_budget.v` | the time bound with an artificial network that has the most work after layer 1, for six budgets |
| `make sim-zs-fashion` | `tb_zs_budget.v` | the same with the Fashion-MNIST model |
| `make sim-gate` | `tb_zs_budget.v` with `-DGATE` | the same checks on the synthesized ECP5 netlist |
| `make sim-pcpi` | `tb_sparsemac_pcpi.v` | the PCPI handshake, foreign instructions, every custom instruction, without a CPU |
| `make sim-soc` | `tb_soc.v` | PicoRV32 runs `firmware/main.c` on 100 images; the CPU checks every logit |
| `make sim-soc-ws` | `tb_soc.v` | the same with the weight-skipping-only design (for the comparison) |
| `make sim-soc-budget` | `tb_soc.v` | the CPU sets the budget and constant time with `SMAC.CFG` |
| `make sim-soc-fashion` | `tb_soc.v` | the same with the Fashion-MNIST model |
| `make sim-fpga` | `fpga/tb/tb_nexys_a7.v` | the board design runs 3 images, checked through the board pins |
| `make sim-fpga-full` | `fpga/tb/tb_nexys_a7.v` | the board design runs the complete firmware |

`make test` runs the ones that need no PyTorch (all except `sim-zs-budget`,
`sim-soc-budget`, the Fashion testbenches, `sim-gate`, `sim-soc-ws` and `sim-fpga-full`). Each run ends with a PASS line, for example:

```
PASS: all MAC tests passed (acc=...)
PASS: sparse_mlp_zs matched golden logits and the reference model (100 + 24 images)
PASS: CPU + accelerator matched golden logits and predictions (100 images, 1000 logits)
```

## Tools

```bash
sudo apt install iverilog yosys gcc-riscv64-unknown-elf
git submodule update --init      # PicoRV32, once
```

## Naming rules

- The design file `foo.v` contains the module `foo`.
- Its testbench is `tb/tb_foo.v` with the module `tb_foo`. The two system-level
  testbenches (`tb_zs_budget.v`, `tb_soc.v`) are named after what they test.
- Files in `synth/` are never part of a normal simulation.
