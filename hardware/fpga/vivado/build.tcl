# build.tcl - Vivado: create the project, synthesis, implementation, reports, bitstream
#
# In the Tcl Console of Vivado (written for version 2019.2):
#     cd C:/path/to/rv-sparsemac
#     source hardware/fpga/vivado/build.tcl
#
# The system clock is 50 MHz. If the timing fails, build it with 25 MHz:
#     set clk_mhz 25
#     source hardware/fpga/vivado/build.tcl
#
# The project is written to build/nexys_a7 and the reports to build/nexys_a7/reports.
# An older project in that folder is replaced.

source [file join [file dirname [file normalize [info script]]] .. common.tcl]

if {![info exists clk_mhz]} { set clk_mhz 50 }
switch -- $clk_mhz {
    50      { set clk_divide 20; set clks_per_bit 434 }
    25      { set clk_divide 40; set clks_per_bit 217 }
    default { error "clk_mhz must be 50 or 25" }
}

set part xc7a100tcsg324-1
if {[llength [get_parts -quiet $part]] == 0} {
    error "Part $part is not installed. Add the Artix-7 devices with the Vivado installer."
}

# ---------------- project ----------------
set dir $root/build/nexys_a7
set rpt $dir/reports
catch { close_sim -quiet }
catch { close_project -quiet }
create_project -force nexys_a7 $dir -part $part
file mkdir $rpt
write_layout $dir/include

add_files -norecurse $board_rtl
add_files -norecurse $dir/include/layout.vh
add_files -fileset constrs_1 -norecurse $root/hardware/fpga/xdc/nexys_a7.xdc
add_files -fileset sim_1 -norecurse $root/hardware/fpga/tb/tb_nexys_a7.v
set_property file_type SystemVerilog [get_files tb_nexys_a7.v]

set_property include_dirs $dir/include [get_filesets sources_1]
set_property include_dirs $dir/include [get_filesets sim_1]
set_property top nexys_a7_top [get_filesets sources_1]
set_property top tb_nexys_a7  [get_filesets sim_1]
set_property generic "CLK_DIVIDE=$clk_divide CLKS_PER_BIT=$clks_per_bit" [get_filesets sources_1]

# sparse_mlp_zs.v has a separate $readmemh block for synthesis tools
set_property -name {STEPS.SYNTH_DESIGN.ARGS.MORE OPTIONS} -value {-verilog_define SYNTHESIS=1} -objects [get_runs synth_1]
update_compile_order -fileset sources_1

# ---------------- synthesis ----------------
puts "==== synthesis, $clk_mhz MHz ===="
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    error "Synthesis failed. Look at the Messages tab, or at $dir/nexys_a7.runs/synth_1/runme.log"
}

# A memory file that is not found is only a warning for Vivado, but the design would
# then run with empty memories. So stop here in that case.
set f [open $dir/nexys_a7.runs/synth_1/runme.log r]
set log [read $f]
close $f
foreach line [split $log "\n"] {
    if {[regexp -nocase {(could not|cannot|can't|unable to|failed to) (open|find|read).*\.hex} $line]} {
        error "A memory file was not read: $line"
    }
    # the same problem in another form: the file exists, but the tool skipped the $readmemh
    if {[regexp {ignoring malformed \$readmem|does not have driver} $line]} {
        error "A memory or a net has no value in the netlist: $line"
    }
}

# ---------------- implementation and bitstream ----------------
puts "==== implementation ===="
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {
    error "Implementation failed. Look at the Messages tab, or at $dir/nexys_a7.runs/impl_1/runme.log"
}

# ---------------- reports ----------------
open_run impl_1
report_timing_summary -max_paths 10 -file $rpt/timing_summary.rpt
report_timing -max_paths 10 -nworst 1 -path_type full -file $rpt/worst_paths.rpt
report_utilization -file $rpt/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 5 -file $rpt/utilization_hierarchical.rpt
report_power -file $rpt/power.rpt
report_drc -file $rpt/drc.rpt
report_methodology -file $rpt/methodology.rpt

# one number out of the utilization report; "?" if the line looks different in this version
proc used {text name} {
    if {[regexp "\\|\\s*$name\\s*\\|\\s*(\[0-9.\]+)" $text -> n]} { return $n }
    return "?"
}
set f [open $rpt/utilization.rpt r]
set u [read $f]
close $f

set period [expr {1000.0 / $clk_mhz}]
set wns [get_property STATS.WNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
set bit [glob -nocomplain $dir/nexys_a7.runs/impl_1/*.bit]

set s {}
lappend s "Nexys A7-100T build summary"
lappend s "tool:            [version -short]"
lappend s "part:            $part"
lappend s "system clock:    $clk_mhz MHz (period $period ns)"
lappend s "setup slack WNS: $wns ns"
lappend s "hold slack WHS:  $whs ns"
if {[string is double -strict $wns]} {
    lappend s "highest clock:   about [format %.1f [expr {1000.0 / ($period - $wns)}]] MHz (from period and WNS)"
}
lappend s "slice LUTs:      [used $u {Slice LUTs\*?}]"
lappend s "slice registers: [used $u {Slice Registers}]"
lappend s "block RAM tiles: [used $u {Block RAM Tile}] of 135"
lappend s "DSP blocks:      [used $u {DSPs}]"
if {![catch { get_property STATS.TOTAL_POWER [get_runs impl_1] } power]} {
    lappend s "total power:     $power W (estimate, no measured activity)"
}
lappend s "bitstream:       $bit"
set f [open $rpt/summary.txt w]
puts $f [join $s "\n"]
close $f

puts "\n================================================================"
puts [join $s "\n"]
puts "================================================================"
if {![string is double -strict $wns] || $wns < 0 || $whs < 0} {
    puts "TIMING NOT MET at $clk_mhz MHz. Do not load this bitstream."
    puts "Look at $rpt/worst_paths.rpt, or build with: set clk_mhz 25"
} else {
    puts "TIMING MET at $clk_mhz MHz"
}
puts "reports: $rpt"
