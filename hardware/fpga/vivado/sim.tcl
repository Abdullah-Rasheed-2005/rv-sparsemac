# sim.tcl - Vivado: simulate the board design and show the waveforms
#
# Needs the project, so run build.tcl first and keep it open. In the Tcl Console:
#     source hardware/fpga/vivado/sim.tcl                              the RTL, 3 images
#     set sim_mode synth ; source hardware/fpga/vivado/sim.tcl         netlist after synthesis, 1 image
#     set sim_mode impl  ; source hardware/fpga/vivado/sim.tcl         placed and routed netlist, 1 image
#     set sim_mode timing; source hardware/fpga/vivado/sim.tcl         the same with real delays, 1 image
#
# Without the window, for example from the Windows command prompt (no waveforms):
#     vivado -mode batch -notrace -source hardware/fpga/vivado/sim.tcl -tclargs synth
#
# The Tcl Console must show a line that starts with PASS. The netlist runs are slow
# (many minutes): the serial port has its real speed there.

# In batch mode there is no open project and no waveform window.
set gui [expr {![info exists rdi::mode] || $rdi::mode eq "gui"}]
if {!$gui} {
    if {$argc > 0} { set sim_mode [lindex $argv 0] }
    if {[catch {current_project}]} {
        set repo [file normalize [file join [file dirname [file normalize [info script]]] .. .. ..]]
        open_project $repo/build/nexys_a7/nexys_a7.xpr
    }
}
if {![info exists sim_mode]} { set sim_mode rtl }
if {[catch {current_project} name] || $name ne "nexys_a7"} {
    error "Open the project first: build/nexys_a7/nexys_a7.xpr (made by build.tcl)"
}
catch { close_sim -quiet }

set fs [get_filesets sim_1]
# The run time is a little longer than the test needs (0.968 ms and 2.561 ms). The
# testbench does not call $finish here, because the Vivado window hangs on it.
if {$sim_mode eq "rtl"} {
    set_property verilog_define {RTL_SIM=1 STOP_IMAGES=3 NO_FINISH=1} $fs
    set sim_time 1000us
} else {
    set_property verilog_define {STOP_IMAGES=1 NO_FINISH=1} $fs
    set sim_time 2700us
}
# stop at time 0, so that the waves are added before anything happens
set_property -name {xsim.simulate.runtime} -value {0ns} -objects $fs

switch -- $sim_mode {
    rtl     { launch_simulation -mode behavioral }
    synth   { launch_simulation -mode post-synthesis -type functional }
    impl    { launch_simulation -mode post-implementation -type functional }
    timing  { launch_simulation -mode post-implementation -type timing }
    default { error "sim_mode must be rtl, synth, impl or timing" }
}

# The pins are shown automatically. Inside signals exist with these names only in the RTL.
if {$gui && $sim_mode eq "rtl"} {
    set soc /tb_nexys_a7/dut/soc
    foreach {title signals} [list \
        "clock and reset"         "/tb_nexys_a7/dut/clk /tb_nexys_a7/dut/rst" \
        "CPU memory bus"          "$soc/mem_valid $soc/mem_ready $soc/mem_addr $soc/mem_wstrb $soc/mem_wdata $soc/mem_rdata" \
        "custom instructions"     "$soc/pcpi_valid $soc/pcpi_insn $soc/pcpi_rs1 $soc/pcpi_rs2 $soc/pcpi_wait $soc/pcpi_ready $soc/pcpi_rd" \
        "accelerator"             "$soc/accel/st $soc/accel/img_we $soc/accel/img_waddr $soc/accel/img_wdata $soc/accel/nn_start $soc/accel/nn_busy $soc/accel/nn_done $soc/accel/out_valid $soc/accel/out_idx $soc/accel/out_val $soc/accel/nn_pred $soc/accel/cyc_last" \
        "check against golden"    "$soc/check/valid $soc/check/data $soc/check/expect_q $soc/errors $soc/images $soc/digit" ] {
        add_wave_divider $title
        foreach sig $signals {
            if {[catch { add_wave $sig } msg]} { puts "wave not added: $sig" }
        }
    }
}
run $sim_time
unset sim_mode
