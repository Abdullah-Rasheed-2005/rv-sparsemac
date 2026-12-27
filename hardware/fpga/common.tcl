# common.tcl - Shared by the Vivado and the QuestaSim scripts
#
# Finds the repository, checks that every needed file is there and turns
# firmware/layout.h into a Verilog header, so that the hardware and the firmware
# always use the same addresses.

set root [file normalize [file join [file dirname [file normalize [info script]]] .. ..]]

# PicoRV32 is a git submodule. A plain "git clone" leaves its folder empty.
if {![file exists $root/hardware/third_party/picorv32/picorv32.v]} {
    error "PicoRV32 is missing. Run in the repository folder: git submodule update --init"
}

set board_rtl [lsort [glob $root/hardware/fpga/rtl/*.v]]
lappend board_rtl $root/hardware/rtl/sparsemac_pcpi.v
lappend board_rtl $root/hardware/rtl/sparse_mlp_zs.v
lappend board_rtl $root/hardware/third_party/picorv32/picorv32.v

# Writes <dir>/layout.vh: the addresses of firmware/layout.h as Verilog macros, MEMDIR
# with the full path of the memory files, and HIDDEN_SHIFT with the number from
# mem/hidden_shift.hex. With a full path it does not matter in which folder the tool
# is started. The reason for HIDDEN_SHIFT is explained in hardware/rtl/sparse_mlp_zs.v.
proc write_layout {dir} {
    global root
    file mkdir $dir
    set in  [open $root/firmware/layout.h r]
    set out [open $dir/layout.vh w]
    puts $out "// made by hardware/fpga/common.tcl from firmware/layout.h - do not edit"
    while {[gets $in line] >= 0} {
        if {[regexp {^#define\s+(\w+)\s+0x([0-9A-Fa-f]+)} $line -> name value]} {
            puts $out "`define $name 32'h$value"
        }
    }
    puts $out "`ifndef MEMDIR"
    puts $out "  `define MEMDIR \"$root/hardware/fpga/mem\""
    puts $out "`endif"
    set f [open $root/hardware/fpga/mem/hidden_shift.hex r]
    set text [string trim [read $f]]
    close $f
    if {[scan $text %x shift] != 1} { error "hidden_shift.hex does not hold a number: $text" }
    puts $out "`define HIDDEN_SHIFT $shift"
    close $in
    close $out
}
