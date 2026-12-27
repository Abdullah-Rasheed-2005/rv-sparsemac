# FPGA build: Nexys A7-100T

Results of the Vivado build and of the QuestaSim runs, December 2026. The scripts and
the steps to repeat them are in [../hardware/fpga/README.md](../hardware/fpga/README.md).

- Device: Artix-7 XC7A100T, package CSG324, speed grade -1
- Tools: Vivado 2019.2 and QuestaSim 2024.1 on Windows
- Design: PicoRV32, the accelerator with its instructions, 336 KB of RAM, serial port,
  result check, LEDs and display
- Model: 90% pruned, budget-aware, 100 test images in the RAM

The design has not run on a board yet. Everything below comes from the tools. The Vivado
numbers belong to commit 48d1f9c. The accelerator was changed after that build, see
[A change after this build](#a-change-after-this-build).

## Timing

| | |
|---|---|
| System clock | 50 MHz (20 ns), made from the 100 MHz board clock |
| Worst setup slack | +4.178 ns |
| Worst hold slack | +0.014 ns |
| Paths that fail | 0 |
| Clock estimate from the slack | about 63 MHz |

The last row is only 1 / (20 ns - 4.178 ns). A build with a faster clock was not tried.

The ten slowest paths are all inside the accelerator (`sparse_mlp_zs.v`):

| Path | Delay | Logic levels | Wires |
|---|---|---|---|
| row memory of fc1 -> accumulator -> bias -> ReLU, shift, saturate -> write address of the nonzero list | 14.96 ns | 18 | 72% |
| column pointer memory -> column cost -> budget check -> `used` register | 14.64 ns | 16 | 53% |

The first path cannot be active in the running design. It enters the accumulator through
the address of the MAC stage, but the list is written with a hidden value only in the
finish sweep, where the address comes from the neuron counter. The tool does not know
this and counts the path. The second path is the budget check itself: it takes two
pointers from the memory, computes the cost of the column and compares it with the budget in one cycle.

### A change after this build

The accumulators had one read port, shared by the MAC stage and the finish sweep. They
now have two, so the first path in the table no longer exists. Nothing else changes: all
testbenches pass and every cycle count is the same.

The effect was measured for the ECP5, because that flow runs without Vivado. The
co-processor was placed and routed with six different seeds (nextpnr 0.11.1):

| | One read port | Two read ports |
|---|---|---|
| Clock, average of six seeds | 38.0 MHz | 47.0 MHz |
| Clock, lowest and highest seed | 36.4 to 39.5 MHz | 46.0 to 47.9 MHz |
| LUT4 | 2,265 | 2,538 |
| Flip-flops | 709 | 715 |

So the clock is 24% higher for 12% more LUTs. The single run in [synthesis.md](synthesis.md)
uses another nextpnr version and gives 38.08 MHz before and 44.87 MHz after the change (+18%). The longest path is now the budget check.
The Vivado build has not been repeated with this change.

## Resources

| | LUT | FF | Block RAM (36 Kbit) | DSP |
|---|---|---|---|---|
| Accelerator (`sparse_mlp_zs`) | 1,046 | 328 | 6 | 0 |
| Custom instructions and image loader | 114 | 233 | 1 | 0 |
| **Co-processor (`sparsemac_pcpi`)** | **1,160** | **561** | **7** | **0** |
| PicoRV32 with fast multiplier | 1,196 | 635 | 0 | 4 |
| RAM, 336 KB | 24 | 2 | 96 | 0 |
| Result check, serial port, display, bus | 165 | 190 | 2 | 0 |
| **Complete design** | **2,541** | **1,388** | **105** | **4** |
| Part of the device | 4.0% | 1.1% | 77.8% | 1.7% |

The LUT rows add up to slightly more than the total, because modules can share a LUT.
The co-processor is about as large as the CPU it is attached to. Vivado builds the
8 x 8 bit multiplier of the MAC unit from LUTs; the four DSP blocks belong to the CPU.
Most of the block RAM is the program memory with the 100 test images.

## Power estimate

Vivado estimates 0.231 W for the chip: 0.102 W static, 0.106 W for the clock manager and
0.022 W for the system itself, of which 0.013 W is the co-processor. The estimate uses
default switching activity, not activity from a simulation, and the tool gives it a
medium confidence level. It is not a measurement, and no energy per inference is derived
from it.

## Verification

| Check | Tool | Result |
|---|---|---|
| Seven testbenches: MAC, sparse dot product, both accelerators, budget, instructions, board design | QuestaSim | all pass |
| Board design, 3 images | Icarus Verilog, Verilator, QuestaSim | pass, 0.968 ms in all three |
| Board design, complete firmware (5 passes over 100 images) | Icarus Verilog, Verilator | pass, same cycle counts as [results.md](results.md) |
| Netlist after synthesis, 1 image, real serial speed | Vivado simulator | pass |

QuestaSim gives the same cycle counts for the all-255 image as the open-source
simulators: 5,898 without a budget, 1,356 with the budget, 1,801 in constant-time mode.

### Constant time in the waveform

![QuestaSim waveform: one long run without a budget, then seven runs of equal length](images/constant_time_wave.png)

Signal `busy` shows one run per pulse. The long pulse is the all-255 image without a
budget (5,898 cycles). The seven pulses after it are runs in constant-time mode: five test
images, an all-zero image and the all-255 image. The number of nonzero pixels
(`a_cnt` at the start of a run) is 116, 165, 64, 193, 120, 0 and 784, and every run takes
1,801 cycles. The faster an image is done, the longer the accelerator stays in state 3,
the padding state.

The red parts are values read from memory words that were never written. They appear only
while the pipeline is idle.

## A problem that only the FPGA tool showed

The first build met the timing but would have given wrong results. The shift of the hidden
layer is one number, and it was read from a file with `$readmemh` like the weights. Vivado
skipped this with a warning (`Synth 8-2898`) and left the shift at 0. Icarus Verilog and
Yosys read the file, so none of the earlier tests could find it.

The number is now a parameter (`HIDDEN_SHIFT`) that the build script takes from the same
file. The script also stops when Vivado reports a skipped memory file or a net without a
driver, and the simulation of the netlist is part of the checks.
