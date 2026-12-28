# FPGA build: Nexys A7-100T

Results of the Vivado build and of the QuestaSim runs, December 2026. The scripts and
the steps to repeat them are in [../hardware/fpga/README.md](../hardware/fpga/README.md).

- Device: Artix-7 XC7A100T, package CSG324, speed grade -1
- Tools: Vivado 2019.2 and QuestaSim 2024.1 on Windows
- Design: PicoRV32, the accelerator with its instructions, 336 KB of RAM, serial port,
  result check, LEDs and display
- Model: 90% pruned, budget-aware, 100 test images in the RAM

The design has not run on a board yet. Everything below comes from the tools. The numbers
belong to the RTL of commit 7b1ab31, built on 28 December 2026 with
`hardware/fpga/run_windows.bat`.

## Timing

| | |
|---|---|
| System clock | 50 MHz (20 ns), made from the 100 MHz board clock |
| Worst setup slack | +5.655 ns |
| Worst hold slack | +0.033 ns |
| Paths that fail | 0 |
| Clock estimate from the slack | about 70 MHz |

The last row is only 1 / (20 ns - 5.655 ns). A build with a faster clock was not tried.

The ten slowest paths are all the same one, inside the accelerator (`sparse_mlp_zs.v`):

| Path | Delay | Logic levels | Wires |
|---|---|---|---|
| neuron counter -> accumulator -> bias -> ReLU, shift, saturate -> write address of the nonzero list | 13.91 ns | 18 | 70% |

This is the finish sweep of layer 1, which does all of this in one cycle per neuron. The
write address is in the path because the hidden value decides which of two addresses is
used. When the value is zero nothing is written, so the choice could also come from the
state alone.

### The second read port of the accumulators

In the first build (commit 48d1f9c) the accumulators had one read port, shared by the MAC
stage and the finish sweep. The slowest path went from the weight memory through the MAC
stage into the finish logic. It could never be active in the running design, but the tools
do not know this. Now there are two read ports and this path does not exist. Nothing else
changes: all testbenches pass and every cycle count is the same.

| Artix-7, one Vivado build each | One read port | Two read ports |
|---|---|---|
| Worst setup slack at 50 MHz | 4.178 ns | 5.655 ns |
| Clock estimate from the slack | 63 MHz | 70 MHz |
| LUTs, complete design | 2,541 | 2,529 |
| Flip-flops, complete design | 1,388 | 1,388 |

A single build says little about small differences, because placement also depends on
chance. For the ECP5 the co-processor was therefore placed and routed with six different
seeds (nextpnr 0.11.1):

| ECP5, co-processor | One read port | Two read ports |
|---|---|---|
| Clock, average of six seeds | 38.0 MHz | 47.0 MHz |
| Clock, lowest and highest seed | 36.4 to 39.5 MHz | 46.0 to 47.9 MHz |
| LUT4 | 2,265 | 2,538 |
| Flip-flops | 709 | 715 |

There the clock is 24% higher for 12% more LUTs, and the longest path is now the budget
check. The single run in [synthesis.md](synthesis.md) uses another nextpnr version and
gives 38.08 MHz before and 44.87 MHz after the change (+18%).

## Resources

| | LUT | FF | Block RAM (36 Kbit) | DSP |
|---|---|---|---|---|
| Accelerator (`sparse_mlp_zs`) | 1,039 | 328 | 6 | 0 |
| Custom instructions and image loader | 115 | 233 | 1 | 0 |
| **Co-processor (`sparsemac_pcpi`)** | **1,154** | **561** | **7** | **0** |
| PicoRV32 with fast multiplier | 1,191 | 635 | 0 | 4 |
| RAM, 336 KB | 24 | 2 | 96 | 0 |
| Result check, serial port, display, bus | 164 | 190 | 2 | 0 |
| **Complete design** | **2,529** | **1,388** | **105** | **4** |
| Part of the device | 4.0% | 1.1% | 77.8% | 1.7% |

The LUT rows add up to slightly more than the total, because modules can share a LUT.
The co-processor is about as large as the CPU it is attached to. Vivado builds the
8 x 8 bit multiplier of the MAC unit from LUTs; the four DSP blocks belong to the CPU.
Most of the block RAM is the program memory with the 100 test images.

## Power estimate

Vivado estimates 0.231 W for the chip: 0.102 W static, 0.106 W for the clock manager and
0.023 W for the system itself, of which 0.013 W is the co-processor. The estimate uses
default switching activity, not activity from a simulation, and the tool gives it a
medium confidence level. It is not a measurement, and no energy per inference is derived
from it.

## Verification

| Check | Tool | Result |
|---|---|---|
| Seven testbenches: MAC, sparse dot product, both accelerators, budget, instructions, board design | QuestaSim | all pass |
| Board design, 3 images | Icarus Verilog, Verilator, QuestaSim, Vivado simulator | pass, 0.968 ms in all four |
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
