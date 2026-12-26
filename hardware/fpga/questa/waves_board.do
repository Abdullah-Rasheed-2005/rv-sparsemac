# waves_board.do - QuestaSim: the complete board design with waveforms (3 images)
#
#     cd C:/path/to/rv-sparsemac
#     do hardware/fpga/questa/waves_board.do
#
# What to look for: the CPU sends pixels (custom instructions), 'state' of the
# accelerator goes RUN, FIN, RUN, FIN (layer 1, layer 2), then ten logits come out
# and 'errors' stays 0.

onbreak {resume}
catch { quit -sim }
source hardware/fpga/common.tcl
cd $root
write_layout build/questa/include
set f [open build/questa/waves_board.vh w]
puts $f "`define MEMDIR \"hardware/fpga/mem\"\n`define RTL_SIM 1\n`define GENERIC_CLOCK 1"
close $f

set lib build/questa/waves_board
if {[file exists $lib]} { file delete -force $lib }
vlib $lib
vmap work $lib
eval vlog -quiet -sv -mfcu -timescale 1ns/1ps -work work +incdir+build/questa/include build/questa/waves_board.vh hardware/fpga/tb/tb_nexys_a7.v $board_rtl
vsim -quiet -voptargs=+acc -onfinish stop work.tb_nexys_a7

set S /tb_nexys_a7/dut/soc
set A $S/accel
set N $A/g_zs/u_nn
add wave -divider "pins"
add wave /tb_nexys_a7/resetn /tb_nexys_a7/txd /tb_nexys_a7/led
add wave -divider "CPU memory bus"
add wave /tb_nexys_a7/dut/clk /tb_nexys_a7/dut/rst
add wave $S/mem_valid $S/mem_ready
add wave -radix hexadecimal $S/mem_addr $S/mem_wdata $S/mem_rdata $S/mem_wstrb
add wave -divider "custom instructions (PCPI)"
add wave $S/pcpi_valid $S/pcpi_wait $S/pcpi_ready
add wave -radix hexadecimal $S/pcpi_insn $S/pcpi_rs1 $S/pcpi_rs2 $S/pcpi_rd
add wave -divider "accelerator"
add wave -radix unsigned $A/st $N/state $N/layer $N/a_cnt $N/k $N/neuron $N/t_run
add wave $A/nn_start $A/nn_done $A/out_valid
add wave -radix unsigned $A/out_idx $A/nn_pred $A/cyc_last
add wave -radix decimal $A/out_val
add wave -divider "check against golden values"
add wave $S/check/valid
add wave -radix hexadecimal $S/check/data $S/check/expect_q
add wave -radix unsigned $S/errors $S/images $S/digit

run -all
wave zoom full
