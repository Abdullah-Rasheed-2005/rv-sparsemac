# waves_budget.do - QuestaSim: the accelerator alone, to study the pipeline and the budget
#
#     cd C:/path/to/rv-sparsemac
#     do hardware/fpga/questa/waves_budget.do
#
# What to look for:
#   front end    f_st counts 0, 1, 2 for every column, that is the 3-cycle minimum
#   budget       'used' grows with every column. When 'misfit' is 1 the column does
#                not fit any more, 'cut' goes to 1 and layer 1 ends
#   const_time   'state' stays in 3 (S_PAD) until t_run reaches t_target
# The simulation has four parts; 'budget' and 'const_time' show which one is running.

onbreak {resume}
catch { quit -sim }
source hardware/fpga/common.tcl
cd $root
file mkdir build/questa
set f [open build/questa/waves_budget.vh w]
puts $f "`define MEMDIR \"hardware/fpga/mem\"\n`define NIMG 5"
close $f

set lib build/questa/waves_budget
if {[file exists $lib]} { file delete -force $lib }
vlib $lib
vmap work $lib
vlog -quiet -sv -mfcu -timescale 1ns/1ps -work work build/questa/waves_budget.vh hardware/tb/tb_zs_budget.v hardware/rtl/sparse_mlp_zs.v
vsim -quiet -voptargs=+acc -onfinish stop work.tb_zs_budget

set N /tb_zs_budget/dut
add wave -divider "control"
add wave $N/clk $N/start $N/busy $N/done
add wave -radix unsigned $N/state $N/layer
add wave -divider "front end (3 cycles per column)"
add wave -radix unsigned $N/k $N/a_cnt $N/f_st
add wave $N/desc_valid
add wave -radix unsigned $N/d_lo $N/d_hi $N/d_a
add wave -divider "run-time budget"
add wave -radix unsigned $N/budget $N/col_len $N/col_cost $N/used
add wave $N/misfit $N/cut
add wave -divider "issue stage"
add wave $N/take $N/issue $N/last_issue
add wave -radix unsigned $N/cur_e $N/cur_hi
add wave -divider "MAC stage"
add wave $N/v1
add wave -radix unsigned $N/mrow $N/a1
add wave -radix decimal $N/w_s $N/prod $N/mold
add wave -divider "finish sweep and output"
add wave -radix unsigned $N/neuron $N/hval
add wave -radix decimal $N/acc_b
add wave $N/out_valid
add wave -radix unsigned $N/out_idx $N/pred
add wave -radix decimal $N/out_val
add wave -divider "constant time"
add wave $N/const_time
add wave -radix unsigned $N/t_run $N/t_target

run -all
wave zoom full
