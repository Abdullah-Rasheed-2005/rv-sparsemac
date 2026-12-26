# run_all.do - QuestaSim: run every testbench that needs no Python and list the results
#
# In the QuestaSim transcript window:
#     cd C:/path/to/rv-sparsemac
#     do hardware/fpga/questa/run_all.do
#
# The full output of every test is kept in build/questa/<test>.log

onerror {resume}
onbreak {resume}
catch { quit -sim }
source hardware/fpga/common.tcl
cd $root
write_layout build/questa/include

set R hardware/rtl
set T hardware/tb
set FM {MEMDIR "hardware/fpga/mem"}

# test name, top module, macros, source files
set tests [list \
    mac        tb_mac            {}         "$T/tb_mac.v $R/mac.v" \
    sparse_dot tb_sparse_dot     {}         "$T/tb_sparse_dot.v $R/sparse_dot.v $R/mac.v" \
    sparse_mlp tb_sparse_mlp     {}         "$T/tb_sparse_mlp.v $R/sparse_mlp.v $R/sparse_dot.v $R/mac.v" \
    zero_skip  tb_sparse_mlp_zs  {}         "$T/tb_sparse_mlp_zs.v $R/sparse_mlp_zs.v" \
    budget     tb_zs_budget      [list $FM] "$T/tb_zs_budget.v $R/sparse_mlp_zs.v" \
    pcpi       tb_sparsemac_pcpi {}         "$T/tb_sparsemac_pcpi.v $R/sparsemac_pcpi.v $R/sparse_mlp_zs.v $R/sparse_mlp.v $R/sparse_dot.v $R/mac.v" \
    board      tb_nexys_a7       [list $FM {RTL_SIM 1} {GENERIC_CLOCK 1}] "hardware/fpga/tb/tb_nexys_a7.v $board_rtl" ]

set report {}
foreach {name top macros files} $tests {
    # the macros go into a small header that is compiled first; quotes on the
    # command line are handled differently on Windows and Linux
    set f [open build/questa/$name.vh w]
    puts $f "// macros of the test '$name', made by run_all.do"
    foreach m $macros { puts $f "`define [lindex $m 0] [string range $m [string length [lindex $m 0]]+1 end]" }
    close $f

    set lib build/questa/$name
    if {[file exists $lib]} { file delete -force $lib }
    transcript file build/questa/$name.log
    vlib $lib
    vmap work $lib
    eval vlog -quiet -sv -mfcu -timescale 1ns/1ps -work work +incdir+build/questa/include build/questa/$name.vh $files
    vsim -quiet -voptargs=+acc -onfinish stop work.$top
    run -all
    quit -sim
    transcript file ""

    set result "NO RESULT, see build/questa/$name.log"
    set f [open build/questa/$name.log r]
    foreach line [split [read $f] "\n"] {
        if {[regexp {(PASS:|FAILED).*} $line text]} { set result $text }
    }
    close $f
    lappend report [format "%-11s %s" $name $result]
}

echo "================ QuestaSim results ================"
foreach line $report { echo $line }
echo "==================================================="
