# Test the FPGA's 14 output and 9 input ports over JTAG. From the repo root:
#   xsdb FPGA-Testing/scripts/port_test.tcl              # walk outputs, 0.2 s each
#   xsdb FPGA-Testing/scripts/port_test.tcl -hold 5      # 5 s per output, for a multimeter
#   xsdb FPGA-Testing/scripts/port_test.tcl -watch 60    # print input changes for 60 s
# Walk drives one output high at a time (the rest low) and lists the inputs
# that read 1. For a loopback test, unplug the PCB and jumper an output pin to
# an input pin; unconnected inputs read 0 through the FPGA pull-downs. With the
# PCB attached, keep chip VDD on so its inputs are not driven while unpowered.
# Needs a bitstream with opcode 6 (port drive) and opcode 5 (peek).

set ::jtag_runner_no_main 1
source [file join [file dirname [info script]] run_pcb_test_jtag.tcl]

# Outputs: name, opcode-6 address, bit, Pi header pin, FPGA pin.
set outputs {
    {instr_byte_in[0]  0 0  8 V6}
    {instr_byte_in[1]  0 1 10 Y6}
    {instr_byte_in[2]  0 2 12 C20}
    {instr_byte_in[3]  0 3 16 W6}
    {instr_byte_in[4]  0 4 18 Y7}
    {instr_byte_in[5]  0 5 22 F20}
    {instr_byte_in[6]  0 6 24 F19}
    {instr_byte_in[7]  0 7 26 U19}
    {instr_byte_valid  1 0 28 Y17}
    {clk               1 1 40 Y9}
    {rst               1 2 37 W9}
    {load_mode         1 3 38 A20}
    {cpu_en            1 4 36 B19}
    {debug_stream_mode 1 5 32 B20}
}
# Inputs, in read_inputs bit order: name, Pi header pin, FPGA pin.
set inputs {
    {stream_data_out[0] 11 U7}
    {stream_data_out[1] 15 U8}
    {stream_data_out[2] 19 V8}
    {stream_data_out[3] 21 V10}
    {stream_data_out[4] 23 W10}
    {stream_data_out[5] 29 Y19}
    {stream_data_out[6] 31 U18}
    {stream_data_out[7] 33 W8}
    {stream_valid_out   35 Y8}
}

proc port_drive {address value} {command 6 $address $value}

proc all_low {} {
    port_drive 0 0
    port_drive 1 0
}

# Bits 7..0 = stream_data_out, bit 8 = stream_valid_out.
proc read_inputs {} {
    set data [expr {[command 5 0] & 0xFF}]
    set valid [expr {[command 5 1] & 1}]
    return [expr {($valid << 8) | $data}]
}

proc high_names {bits} {
    set names {}
    for {set i 0} {$i < [llength $::inputs]} {incr i} {
        if {($bits >> $i) & 1} {
            lassign [lindex $::inputs $i] name pi
            lappend names "$name (Pi $pi)"
        }
    }
    return [expr {[llength $names] ? [join $names ", "] : "none"}]
}

proc walk_outputs {hold_ms} {
    all_low
    after 50
    set base [read_inputs]
    puts "All outputs low:  inputs high = [high_names $base]"
    set seen $base
    foreach out $::outputs {
        lassign $out name address bit pi pin
        all_low
        port_drive $address [expr {1 << $bit}]
        puts -nonewline [format "  %-18s Pi %2d (%-3s) high -> " $name $pi $pin]
        flush stdout
        after $hold_ms
        set now [read_inputs]
        set seen [expr {$seen | $now}]
        puts "inputs high = [high_names $now]"
    }
    all_low
    puts "Inputs that read high at any point: [high_names $seen]"
}

proc watch_inputs {duration_ms} {
    all_low
    puts "All outputs low; printing input changes for [expr {$duration_ms / 1000}] s..."
    flush stdout
    set start [clock milliseconds]
    set last -1
    while {[clock milliseconds] - $start < $duration_ms} {
        set now [read_inputs]
        if {$now != $last} {
            puts [format "  %6d ms  inputs high = %s" \
                [expr {[clock milliseconds] - $start}] [high_names $now]]
            flush stdout
            set last $now
        }
    }
}

proc port_main {argv} {
    set hold 0.2
    set watch_s 0
    for {set i 0} {$i < [llength $argv]} {incr i} {
        switch -- [lindex $argv $i] {
            -hold {set hold [lindex $argv [incr i]]}
            -watch {set watch_s [lindex $argv [incr i]]}
            default {error "usage: xsdb port_test.tcl ?-hold S? ?-watch S?"}
        }
    }
    connect_board [file join $::root overlay vector_pcb_tester.bit] \
                  [file join $::root overlay ps7_init.tcl]
    if {[catch {all_low}]} {
        error "Bitstream has no port-drive command (opcode 6); rebuild with vivado/build.tcl"
    }
    try {
        if {$watch_s > 0} {
            watch_inputs [expr {int($watch_s * 1000)}]
        } else {
            walk_outputs [expr {int($hold * 1000)}]
        }
    } finally {
        # Leave every output low except rst, which holds the chip in reset.
        catch {all_low; command 4}
    }
}

if {![info exists ::port_test_no_main]} {
    port_main $argv
    exit 0
}
