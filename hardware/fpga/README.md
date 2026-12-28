# Nexys A7-100T build

The complete system (PicoRV32, accelerator, RAM, serial port) for the Digilent
Nexys A7-100T board, with scripts for Vivado and QuestaSim. The scripts are
written for Vivado 2019.2 and QuestaSim 2024.1 on Windows.

Status: Vivado 2019.2 builds the design and meets the timing at 50 MHz, and the
synthesized netlist passes in simulation. All testbenches pass in QuestaSim. The
numbers are in [../../docs/fpga.md](../../docs/fpga.md). The design has not run on a
board yet.

## Idea

The board runs the same firmware, with the same memory map and the same bus
timing, as the simulation `make sim-soc-budget`. The cycle counts printed by the
board must therefore be equal to the ones in
[../../docs/results.md](../../docs/results.md). If they are, the simulated numbers
are confirmed by real hardware.

| Simulation (`tb_soc.v`) | Board |
|---|---|
| RAM filled by the testbench | block RAM, its content is part of the bitstream |
| console device | serial port, 115200 baud |
| testbench compares the logits | `result_check.v` compares them in hardware |
| exit code printed | LEDs and "PASS" or "FAIL" on the 7-segment display |

## Files

| Path | Content |
|---|---|
| `rtl/nexys_a7_top.v` | top module: clock, reset, LEDs, display |
| `rtl/board_soc.v` | CPU, accelerator, RAM, bus and devices |
| `rtl/byte_ram.v`, `uart_tx.v`, `result_check.v`, `seven_seg.v`, `clk_gen.v` | the small blocks |
| `xdc/nexys_a7.xdc` | pins and timing constraints |
| `tb/tb_nexys_a7.v` | testbench that uses only the board pins |
| `mem/` | RAM content, weights and golden values (made by `make fpga-mem`) |
| `vivado/build.tcl` | project, synthesis, implementation, reports, bitstream |
| `vivado/sim.tcl` | waveforms in Vivado: RTL, netlist, netlist with delays |
| `run_windows.bat` | the Vivado build and all simulations from the command prompt |
| `questa/run_all.do` | all testbenches in QuestaSim |
| `questa/waves_board.do`, `questa/waves_budget.do` | waveforms in QuestaSim |

`mem/` is kept in the repository, so neither Python nor the RISC-V compiler is
needed on the Windows computer.

## 1. Get the files

In Git Bash, into a short path without spaces and outside OneDrive:

```bash
git clone --recurse-submodules https://github.com/Abdullah-Rasheed-2005/rv-sparsemac.git /c/fpga/rv-sparsemac
```

## 2. QuestaSim

In the transcript window:

```tcl
cd C:/fpga/rv-sparsemac
do hardware/fpga/questa/run_all.do
do hardware/fpga/questa/waves_board.do
do hardware/fpga/questa/waves_budget.do
```

`run_all.do` ends with a table of seven tests, each with a `PASS` line.

## 3. Vivado

In the Tcl Console:

```tcl
cd C:/fpga/rv-sparsemac
source hardware/fpga/vivado/build.tcl
source hardware/fpga/vivado/sim.tcl
```

`build.tcl` stops if a memory was not filled, and prints whether the timing is
met. The reports are in `build/nexys_a7/reports`:

| File | Content |
|---|---|
| `summary.txt` | clock, slack, resources and power on one page |
| `timing_summary.rpt`, `worst_paths.rpt` | timing, and the ten slowest paths |
| `utilization.rpt`, `utilization_hierarchical.rpt` | resources, total and per module |
| `power.rpt` | power estimate without measured activity |
| `drc.rpt`, `methodology.rpt` | design rule checks |

If 50 MHz is not met, build with 25 MHz (`set clk_mhz 25`, then source the script
again). The cycle counts do not depend on the clock.

The simulation can also run on the netlist. Set the mode before the script:

```tcl
set sim_mode synth
source hardware/fpga/vivado/sim.tcl
```

Modes: `rtl` (default), `synth`, `impl`, and `timing` (with real delays).

### Everything from the command prompt

Sections 2 and 3 can also run without opening a window (no waveforms). Close Vivado and
QuestaSim first, then in `cmd`:

```bat
cd /d C:\fpga\rv-sparsemac
hardware\fpga\run_windows.bat
```

It prints a list of results at the end and packs all logs and reports into
`build\vivado_results.zip`. One step alone: add `build`, `rtl`, `questa` or `netlist`.

## 4. On the board

1. Connect the USB cable and open the Hardware Manager: Open Target, Auto Connect.
2. Open a terminal program (for example PuTTY) on the COM port, 115200 baud, 8N1.
3. Program Device with `build/nexys_a7/nexys_a7.runs/impl_1/nexys_a7_top.bit`.
4. The report appears in the terminal. The red CPU RESET button starts it again.

| Sign | Meaning |
|---|---|
| Display, while running | last predicted digit |
| Display, at the end | `PASS` or `FAIL`, and the number of wrong results (hex) |
| LED 0 | blinks while the clock runs |
| LED 1 / LED 2 | finished / PASS |
| LED 3 / LED 4 | the CPU trapped / a result differs from its golden value |
| LED 8 to 15 | images finished (low 8 bits of 500) |

## Expected numbers

From the simulation of this design with the complete firmware:

| | No budget | Budget 1,000 | Budget + constant time |
|---|---|---|---|
| Accelerator cycles, 100 images, `SMAC.RUN` | 131,983 | 127,437 | 180,100 |
| Slowest image | - | 1,532 | 1,801 |
| All-255 image | 5,898 | 1,356 | 1,801 |
| Whole loop, 100 images, `SMAC.RUNM` | - | 270,637 | 323,300 |

The report must end with `software/accelerator mismatches: 0` and `FIRMWARE: OK`.

## Without Vivado and QuestaSim

`make sim-fpga` runs three images on the board design with Icarus Verilog, and
`make sim-fpga-full` the complete firmware. `make fpga-mem` writes `mem/` again after
a change of the firmware or the model.

## Limits

- `clk_gen.v` uses the Xilinx clock manager only in Vivado. The other simulators use
  a plain divider with the same frequency.
- The images are part of the bitstream. Sending new images from the PC is not possible.
