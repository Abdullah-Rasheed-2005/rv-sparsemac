# rv-sparsemac - every step of the project as a make target.
# Run all commands from the repository root. `make help` lists the targets.
SHELL := /bin/bash
PY ?= venv/bin/python

.PHONY: help venv train evaluate inspect sweep-both sweep-fc1 finetune export verify export-sparse \
        sim-mac sim-sparse sim-mlp sim-dense sim-zs sim-zs-edge sim-zs-budget sim-zs-worst sim-zs-fashion \
        fw sim-pcpi sim-soc sim-soc-ws sim-soc-budget sim-soc-fashion \
        synth synth-timing sim-gate fpga-mem sim-fpga sim-fpga-full test report clean

help:
	@echo "Software (Python, needs the venv: make venv)"
	@echo "  venv            create the Python environment and install the packages"
	@echo "  train           train the float32 baseline model"
	@echo "  evaluate        measure the baseline accuracy"
	@echo "  inspect         print weight ranges and near-zero statistics"
	@echo "  sweep-both      prune both layers, quantize, measure accuracy"
	@echo "  sweep-fc1       prune only fc1, quantize, measure accuracy"
	@echo "  finetune        prune fc1 and fine-tune (70/80/90 percent)"
	@echo "  export          integer inference + hex files for Verilog (hardware/mem/)"
	@echo "  verify          check the hex files against the golden vectors"
	@echo "  export-sparse   write the sparse (CSR and CSC) weight lists + golden values"
	@echo ""
	@echo "Accelerator simulations (needs iverilog; [torch] = also needs PyTorch and the MNIST download)"
	@echo "  sim-mac         the MAC unit"
	@echo "  sim-sparse      the sparse dot-product engine"
	@echo "  sim-mlp         whole network, skips zero weights (100 golden images)"
	@echo "  sim-dense       the same engine fed every weight (measured dense baseline)"
	@echo "  sim-zs          whole network, skips zero weights and zero activations + stress tests"
	@echo "  sim-zs-edge     sim-zs on an artificial network with ties, saturation, empty columns"
	@echo "  sim-zs-worst    the time bound with an artificial network that has the most work after layer 1"
	@echo "  sim-zs-budget   hard layer-1 cycle budget and constant time (budget-aware model) [torch]"
	@echo "  sim-zs-fashion  the same with the Fashion-MNIST model (same hardware) [torch]"
	@echo ""
	@echo "RISC-V system (needs gcc-riscv64-unknown-elf and the PicoRV32 submodule)"
	@echo "  fw              compile the firmware"
	@echo "  sim-pcpi        the custom-instruction wrapper alone (handshake, foreign instructions, results)"
	@echo "  sim-soc         PicoRV32 + accelerator run the firmware on 100 images"
	@echo "  sim-soc-ws      the same with the weight-skipping-only accelerator (for comparison)"
	@echo "  sim-soc-budget  PicoRV32 sets the budget with SMAC.CFG (budget-aware model) [torch]"
	@echo "  sim-soc-fashion the same with the Fashion-MNIST model [torch]"
	@echo ""
	@echo "FPGA (needs yosys; synth-timing also needs nextpnr-ecp5)"
	@echo "  synth           cell counts for a Lattice ECP5, written to docs/synthesis.md"
	@echo "  synth-timing    place and route for the clock frequency, then update docs/synthesis.md"
	@echo "  sim-gate        the synthesized netlist runs the budget testbench (a few minutes) [torch]"
	@echo "  fpga-mem        firmware + model as memory files for the Nexys A7 build (hardware/fpga/mem) [torch]"
	@echo "  sim-fpga        the board design (hardware/fpga) runs 3 images"
	@echo "  sim-fpga-full   the board design runs the complete firmware (about 15 minutes)"
	@echo ""
	@echo "Collections"
	@echo "  test            the checks that need no PyTorch, about 10 minutes (the same as the CI run)"
	@echo "  report          run every simulation and write the numbers into docs/results.md"
	@echo "  clean           delete build/"

venv:
	python3 -m venv venv
	venv/bin/pip install -r requirements.txt

train:
	$(PY) software/train_baseline.py

evaluate:
	$(PY) software/evaluate_baseline.py

inspect:
	$(PY) software/inspect_weights.py

sweep-both:
	$(PY) software/sweep_prune_both_layers.py

sweep-fc1:
	$(PY) software/sweep_prune_fc1.py

finetune:
	$(PY) software/finetune_pruned.py

export:
	$(PY) software/export_int8.py

verify:
	$(PY) software/verify_export.py

export-sparse:
	$(PY) software/export_sparse.py

sim-mac:
	mkdir -p build
	iverilog -o build/sim_mac hardware/tb/tb_mac.v hardware/rtl/mac.v
	vvp build/sim_mac

sim-sparse:
	mkdir -p build
	iverilog -o build/sim_sparse hardware/tb/tb_sparse_dot.v hardware/rtl/sparse_dot.v hardware/rtl/mac.v
	vvp build/sim_sparse

sim-mlp:
	mkdir -p build
	iverilog -o build/sim_mlp hardware/tb/tb_sparse_mlp.v hardware/rtl/sparse_mlp.v hardware/rtl/sparse_dot.v hardware/rtl/mac.v
	vvp build/sim_mlp

# The same engine and testbench fed every weight, zeros included: a measured dense baseline.
sim-dense:
	$(PY) software/export_dense_lists.py
	mkdir -p build
	iverilog -DDENSE_REF -o build/sim_dense hardware/tb/tb_sparse_mlp.v hardware/rtl/sparse_mlp.v hardware/rtl/sparse_dot.v hardware/rtl/mac.v
	vvp build/sim_dense

sim-zs:
	mkdir -p build
	iverilog -o build/sim_zs hardware/tb/tb_sparse_mlp_zs.v hardware/rtl/sparse_mlp_zs.v
	vvp build/sim_zs

sim-zs-edge:
	$(PY) software/make_edge_model.py
	mkdir -p build
	iverilog -DMEMDIR='"build/edge_mem"' -o build/sim_zs_edge hardware/tb/tb_sparse_mlp_zs.v hardware/rtl/sparse_mlp_zs.v
	vvp build/sim_zs_edge

# Bounded run time. Needs models/budget_fc1_<S>.pth and models/budget_order_<S>.txt
# (written by software/budget_pareto.py into build/, then copied into models/).
# docs/budget_pareto.md shows why 90 % pruned with a budget of 1000 cycles is used.
BUDGET ?= 1000
BUDGET_SPARSITY ?= 90
sim-zs-budget:
	$(PY) software/export_budget.py $(BUDGET) $(BUDGET_SPARSITY)
	mkdir -p build
	iverilog -o build/sim_zs_budget hardware/tb/tb_zs_budget.v hardware/rtl/sparse_mlp_zs.v
	vvp build/sim_zs_budget

# The time bound with an artificial network that needs the most time after layer 1, for several budgets.
WORST_BUDGETS ?= 1 5 200 1000 3000 65535
sim-zs-worst:
	mkdir -p build
	iverilog -DMEMDIR='"build/worst_mem"' -o build/sim_zs_worst hardware/tb/tb_zs_budget.v hardware/rtl/sparse_mlp_zs.v
	set -e; for b in $(WORST_BUDGETS); do $(PY) software/make_worst_model.py $$b; vvp build/sim_zs_worst; done

# The same hardware with the Fashion-MNIST model (models/fashion_fc1_<S>.pth, software/fashion_pareto.py).
FASHION_BUDGET ?= 1850
FASHION_SPARSITY ?= 90
sim-zs-fashion:
	$(PY) software/export_budget.py $(FASHION_BUDGET) $(FASHION_SPARSITY) fashion
	mkdir -p build
	iverilog -DMEMDIR='"build/fashion_mem"' -o build/sim_zs_fashion hardware/tb/tb_zs_budget.v hardware/rtl/sparse_mlp_zs.v
	vvp build/sim_zs_fashion

# ---------------- RISC-V firmware (needs: sudo apt install gcc-riscv64-unknown-elf) ----------------
RVPREFIX ?= riscv64-unknown-elf-
RVFLAGS  ?= -march=rv32im -mabi=ilp32 -O2 -ffreestanding -nostdlib -fno-pic -fno-builtin -Wall -Wextra
FWDEFS   ?=

fw:
	mkdir -p build/fw
	$(RVPREFIX)gcc $(RVFLAGS) $(FWDEFS) -Ifirmware -Wl,-T,firmware/link.ld -Wl,--gc-sections \
		-o build/fw/fw.elf firmware/start.S firmware/main.c
	$(RVPREFIX)objcopy -O verilog --verilog-data-width=1 build/fw/fw.elf build/fw/fw.hex
	$(RVPREFIX)size build/fw/fw.elf

# the testbench reads the same addresses as the firmware (single source: firmware/layout.h)
build/layout.vh: firmware/layout.h
	mkdir -p build
	sed -n 's/^#define \([A-Z0-9_]*\)[ \t]*0x\([0-9A-Fa-f]*\).*/`define \1 32'"'"'h\2/p' $< > $@

SOC_SRC = hardware/tb/tb_soc.v hardware/rtl/sparsemac_pcpi.v hardware/rtl/sparse_mlp_zs.v \
          hardware/rtl/sparse_mlp.v hardware/rtl/sparse_dot.v hardware/rtl/mac.v \
          hardware/third_party/picorv32/picorv32.v

sim-pcpi:
	mkdir -p build
	iverilog -g2005 -o build/sim_pcpi hardware/tb/tb_sparsemac_pcpi.v hardware/rtl/sparsemac_pcpi.v \
		hardware/rtl/sparse_mlp_zs.v hardware/rtl/sparse_mlp.v hardware/rtl/sparse_dot.v hardware/rtl/mac.v
	vvp build/sim_pcpi
	iverilog -g2005 -Ptb_sparsemac_pcpi.ZERO_SKIP=0 -o build/sim_pcpi_ws hardware/tb/tb_sparsemac_pcpi.v hardware/rtl/sparsemac_pcpi.v \
		hardware/rtl/sparse_mlp_zs.v hardware/rtl/sparse_mlp.v hardware/rtl/sparse_dot.v hardware/rtl/mac.v
	vvp build/sim_pcpi_ws

sim-soc: fw build/layout.vh
	iverilog -g2005 -Ibuild -o build/sim_soc $(SOC_SRC)
	vvp build/sim_soc

# same system, but the accelerator skips only zero weights (sparse_mlp.v).
# The software baselines are the same as in sim-soc, so only 2 CSC images are run here (saves time).
sim-soc-ws: FWDEFS += -DNSW_CSC=2
sim-soc-ws: fw build/layout.vh
	iverilog -g2005 -Ibuild -DWEIGHT_SKIP_ONLY -o build/sim_soc_ws $(SOC_SRC)
	vvp build/sim_soc_ws

# PicoRV32 + accelerator with the budget-aware model: no budget, budget, budget + constant time.
# The weights, images and golden values come from build/budget_mem (software/export_budget.py).
sim-soc-budget: FWDEFS += -DBUDGET_RUN -DNSW_CSC=2
sim-soc-budget: fw build/layout.vh
	$(PY) software/export_budget.py $(BUDGET) $(BUDGET_SPARSITY)
	iverilog -g2005 -Ibuild -DBUDGET_RUN -DMEMDIR='"build/budget_mem"' -o build/sim_soc_budget $(SOC_SRC)
	vvp build/sim_soc_budget

sim-soc-fashion: FWDEFS += -DBUDGET_RUN -DNSW_CSC=2
sim-soc-fashion: fw build/layout.vh
	$(PY) software/export_budget.py $(FASHION_BUDGET) $(FASHION_SPARSITY) fashion
	iverilog -g2005 -Ibuild -DBUDGET_RUN -DMEMDIR='"build/fashion_mem"' -o build/sim_soc_fashion $(SOC_SRC)
	vvp build/sim_soc_fashion

# Runs every simulation, keeps the logs, then writes docs/results.md from the logs (about an hour).
# 'set -o pipefail' makes a failing simulation stop the report. The scripts in scripts/ need only the
# Python standard library, so they run with the system python3.
report:
	mkdir -p build/logs
	set -o pipefail; $(MAKE) --no-print-directory sim-mlp      2>&1 | tee build/logs/sim-mlp.log
	set -o pipefail; $(MAKE) --no-print-directory sim-zs       2>&1 | tee build/logs/sim-zs.log
	set -o pipefail; $(MAKE) --no-print-directory sim-zs-edge  2>&1 | tee build/logs/sim-zs-edge.log
	set -o pipefail; $(MAKE) --no-print-directory sim-dense    2>&1 | tee build/logs/sim-dense.log
	set -o pipefail; $(MAKE) --no-print-directory sim-pcpi     2>&1 | tee build/logs/sim-pcpi.log
	set -o pipefail; $(MAKE) --no-print-directory sim-soc      2>&1 | tee build/logs/sim-soc.log
	set -o pipefail; $(MAKE) --no-print-directory sim-soc-ws   2>&1 | tee build/logs/sim-soc-ws.log
	set -o pipefail; $(MAKE) --no-print-directory sim-zs-budget  2>&1 | tee build/logs/sim-zs-budget.log
	set -o pipefail; $(MAKE) --no-print-directory sim-soc-budget 2>&1 | tee build/logs/sim-soc-budget.log
	set -o pipefail; $(MAKE) --no-print-directory sim-zs-fashion  2>&1 | tee build/logs/sim-zs-fashion.log
	set -o pipefail; $(MAKE) --no-print-directory sim-soc-fashion 2>&1 | tee build/logs/sim-soc-fashion.log
	python3 scripts/write_results.py

# The checks that need neither PyTorch nor the MNIST download: numpy, iverilog and
# the RISC-V compiler are enough. The GitHub workflow (.github/workflows/ci.yml) runs this.
test:
	$(MAKE) --no-print-directory verify
	$(MAKE) --no-print-directory sim-mac
	$(MAKE) --no-print-directory sim-sparse
	$(MAKE) --no-print-directory sim-mlp
	$(MAKE) --no-print-directory sim-dense
	$(MAKE) --no-print-directory sim-zs
	$(MAKE) --no-print-directory sim-zs-edge
	$(MAKE) --no-print-directory sim-zs-worst
	$(MAKE) --no-print-directory sim-pcpi
	$(MAKE) --no-print-directory sim-soc
	$(MAKE) --no-print-directory sim-fpga

clean:
	rm -rf build

# ---------------- synthesis (needs: sudo apt install yosys) ----------------
# Three designs: the accelerator without / with the run-time budget, and the whole
# co-processor (accelerator + custom instructions + image loader).
ZS_RTL = hardware/rtl/sparse_mlp_zs.v
synth:
	mkdir -p build/synth
	yosys -q -l build/synth/zs_nobudget.log -p "read_verilog hardware/synth/zs_nobudget.v $(ZS_RTL); synth_ecp5 -top zs_nobudget; tee -o build/synth/zs_nobudget.stat stat"
	yosys -q -l build/synth/zs.log -p "read_verilog $(ZS_RTL); synth_ecp5 -top sparse_mlp_zs; tee -o build/synth/zs.stat stat"
	yosys -q -l build/synth/full.log -p "read_verilog hardware/rtl/sparsemac_pcpi.v $(ZS_RTL); synth_ecp5 -top sparsemac_pcpi -json build/synth/full.json; tee -o build/synth/full.stat stat"
	python3 scripts/synth_report.py

# Place and route of the whole co-processor, for the maximum clock frequency.
# Needs: sudo apt install nextpnr-ecp5. The 85F device is used only because its package has enough pins.
synth-timing: synth
	nextpnr-ecp5 --85k --package CABGA756 --speed 6 --json build/synth/full.json --freq 50 --timing-allow-fail 2>&1 | tee build/synth/timing.log
	python3 scripts/synth_report.py

# Gate-level simulation: the netlist that synth_ecp5 makes from the accelerator runs the same
# testbench as sim-zs-budget (all four parts), with GATE_NIMG golden images instead of 100 because it
# is slow. The weights of the budget-aware model are built into the netlist (chparam).
# -nodsp: the multiplier is built from LUTs, because Yosys has no simulation model of the ECP5 DSP.
# Yosys has none of the block RAM (DP16KD) either: hardware/synth/dp16kd_sim.v is used instead.
YOSYS_DAT ?= $(shell yosys-config --datdir 2>/dev/null || echo /usr/share/yosys)
GATE_NIMG ?= 5
GM = build/budget_mem
GATE_PARAMS = -set FC1_PTR \"$(GM)/fc1_csc_ptr.hex\" -set FC1_ROW \"$(GM)/fc1_csc_row.hex\" \
              -set FC1_VAL \"$(GM)/fc1_csc_val.hex\" -set FC1_BIAS \"$(GM)/fc1_bias.hex\" \
              -set FC2_PTR \"$(GM)/fc2_csc_ptr.hex\" -set FC2_ROW \"$(GM)/fc2_csc_row.hex\" \
              -set FC2_VAL \"$(GM)/fc2_csc_val.hex\" -set FC2_BIAS \"$(GM)/fc2_bias.hex\" \
              -set SHIFT_FILE \"$(GM)/hidden_shift.hex\"
sim-gate:
	$(PY) software/export_budget.py $(BUDGET) $(BUDGET_SPARSITY)
	mkdir -p build/gate
	yosys -q -l build/gate/synth.log -p "read_verilog $(ZS_RTL); chparam $(GATE_PARAMS) sparse_mlp_zs; synth_ecp5 -top sparse_mlp_zs -nodsp; tee -o build/gate/zs_gate.stat stat; write_verilog -noattr build/gate/zs_gate.v"
	sed '/^module DP16KD(/,/^endmodule/d' $(YOSYS_DAT)/ecp5/cells_sim.v > build/gate/cells_sim_nobram.v
	iverilog -DGATE -DNIMG=$(GATE_NIMG) -I $(YOSYS_DAT)/ecp5 -o build/gate/sim_gate hardware/tb/tb_zs_budget.v build/gate/zs_gate.v build/gate/cells_sim_nobram.v hardware/synth/dp16kd_sim.v
	vvp -n build/gate/sim_gate

# ---------------- Nexys A7-100T board (hardware/fpga/README.md) ----------------
# The files in hardware/fpga/mem are in the repository, so Vivado and QuestaSim can be used on a
# computer without Python and without the RISC-V compiler. Run fpga-mem only after a change of the
# firmware or of the model. The firmware is the one of sim-soc-budget with all 100 CSC images.
fpga-mem: FWDEFS += -DBUDGET_RUN
fpga-mem: fw
	$(PY) software/export_budget.py $(BUDGET) $(BUDGET_SPARSITY)
	python3 scripts/make_fpga_mem.py

FPGA_RTL = $(wildcard hardware/fpga/rtl/*.v) hardware/rtl/sparsemac_pcpi.v hardware/rtl/sparse_mlp_zs.v \
           hardware/third_party/picorv32/picorv32.v
FPGA_DEF = -DGENERIC_CLOCK -DRTL_SIM -DMEMDIR='"hardware/fpga/mem"' \
           -DHIDDEN_SHIFT=$$((0x$$(cat hardware/fpga/mem/hidden_shift.hex)))
sim-fpga: build/layout.vh
	iverilog -g2012 -Ibuild $(FPGA_DEF) -s tb_nexys_a7 -o build/sim_fpga hardware/fpga/tb/tb_nexys_a7.v $(FPGA_RTL)
	vvp build/sim_fpga

sim-fpga-full: build/layout.vh
	iverilog -g2012 -Ibuild $(FPGA_DEF) -DFULL_RUN -s tb_nexys_a7 -o build/sim_fpga_full hardware/fpga/tb/tb_nexys_a7.v $(FPGA_RTL)
	vvp build/sim_fpga_full
