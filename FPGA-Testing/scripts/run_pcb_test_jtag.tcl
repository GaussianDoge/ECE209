# Run the Vector_CPU PCB tester over JTAG with xsdb; no SD card or PYNQ Linux.
# Board: JP1 = JTAG, micro-USB on PROG/UART, power on. From the repo root:
#   xsdb FPGA-Testing/scripts/run_pcb_test_jtag.tcl smoke
#   xsdb FPGA-Testing/scripts/run_pcb_test_jtag.tcl short2_readback -repeat 2
# Options: -half-period N (default 500 = 100 kHz), -repeat N (default 2),
#          -timeout S (default 10), -normal (check stream suppression only),
#          -run-cycles N (override the case's run length, 1..65535),
#          -peek (print live returned pins during the run; needs opcode 5).
# Same mailbox protocol as run_pcb_test.py; cases come from vectors/*.mem.

set root [file normalize [file join [file dirname [info script]] ..]]
set gpio_cmd 0x41200000
set gpio_status 0x41200008
set peek 0

proc read_mem {path} {
    set bytes {}
    set f [open $path r]
    foreach line [split [read $f] "\n"] {
        set line [string trim $line]
        if {$line ne ""} {lappend bytes [scan $line %x]}
    }
    close $f
    return $bytes
}

proc status {} {
    return [expr {[mrd -value $::gpio_status] & 0xFFFFFFFF}]
}

proc command {opcode {address 0} {payload 0} {timeout_ms 1000}} {
    set ::toggle [expr {$::toggle ^ 1}]
    mwr $::gpio_cmd [expr {($::toggle << 31) | ($opcode << 28) | ($address << 16) | $payload}]
    set deadline [expr {[clock milliseconds] + $timeout_ms}]
    while {[clock milliseconds] < $deadline} {
        set s [status]
        if {(($s >> 31) & 1) == $::toggle} {
            if {$s & (1 << 27)} {error "FPGA rejected command $opcode, address $address"}
            return $s
        }
    }
    error "FPGA mailbox did not acknowledge"
}

proc run_case {program expected run_cycles half_period debug timeout_s} {
    if {[llength $program] != 128} {error "Expected a 128-byte (32-word) program image"}
    if {$half_period < 8 || $half_period > 65535 || $run_cycles < 1 || $run_cycles > 65535} {
        error "Invalid divider or run-cycle count"
    }
    command 4  ;# Abort/hold reset before updating image/configuration.
    set address 0
    foreach byte $program {
        command 0 $address $byte
        incr address
    }
    command 1 0 $half_period
    command 1 1 $run_cycles
    command 2 0 $debug
    set start [clock milliseconds]
    set deadline [expr {$start + int($timeout_s * 1000)}]
    set last ""
    set ever_high 0
    set valid_samples 0
    while {1} {
        set s [status]
        if {$s & (1 << 29)} break
        if {[clock milliseconds] >= $deadline} {
            command 4
            error "PCB test timed out; tester aborted and chip reset asserted"
        }
        if {$::peek} {
            set data [expr {[command 5 0] & 0xFF}]
            set ctrl [expr {[command 5 1] & 0xFF}]
            set ever_high [expr {$ever_high | $data}]
            if {$ctrl & 1} {incr valid_samples}
            # Print only changes of the returned pins, not the toggling clock.
            set now [list $data [expr {$ctrl & 0x7F}]]
            if {$now ne $last} {
                puts [format "  %6d ms  data=%08b valid=%d  rst=%d load=%d cpu_en=%d" \
                    [expr {[clock milliseconds] - $start}] $data [expr {$ctrl & 1}] \
                    [expr {($ctrl >> 6) & 1}] [expr {($ctrl >> 5) & 1}] [expr {($ctrl >> 4) & 1}]]
                set last $now
            }
        } else {
            after 1
        }
    }
    if {$::peek} {
        puts [format "  peek summary: data bits ever high = %08b, samples with valid=1: %d" \
            $ever_high $valid_samples]
    }
    if {$s & (1 << 28)} {
        command 4
        error "FPGA capture buffer overflowed"
    }
    set count [expr {($s >> 16) & 0x7FF}]
    set actual {}
    for {set i 0} {$i < $count} {incr i} {
        lappend actual [expr {[command 3 $i] & 0xFF}]
    }
    if {!$debug} {set expected {}}
    set mismatch -1
    set n [expr {min([llength $actual], [llength $expected])}]
    for {set i 0} {$i < $n} {incr i} {
        if {[lindex $actual $i] != [lindex $expected $i]} {set mismatch $i; break}
    }
    if {$mismatch < 0 && [llength $actual] != [llength $expected]} {set mismatch $n}
    command 4  ;# Leave chip reset after results have been retrieved.
    return [list $actual $expected $mismatch]
}

proc hex_bytes {bytes} {
    return [join [lmap b $bytes {format %02x $b}] " "]
}

proc connect_board {bitstream ps7_init} {
    connect
    targets -set -nocase -filter {name =~ "APU*"}
    rst -system
    after 3000
    targets -set -nocase -filter {name =~ "xc7z020*"}
    fpga -file $bitstream
    targets -set -nocase -filter {name =~ "APU*"}
    configparams force-mem-access 1
    # ps7_init.tcl sets globals that its procs read via `variable`.
    uplevel #0 [list source $ps7_init]
    ps7_init
    ps7_post_config
    # Halt core 0: memory accesses through a running core can stall.
    targets -set -nocase -filter {name =~ "*A9*#0"}
    catch {stop}
    set ::toggle [expr {([status] >> 31) & 1}]
    if {(([status] >> 8) & 0xFF) != 1} {error "Tester version register not found; check bitstream"}
}

proc main {argv} {
    set case ""
    set half_period 500
    set repeat 2
    set timeout_s 10
    set debug 1
    set run_cycles_override ""
    for {set i 0} {$i < [llength $argv]} {incr i} {
        set arg [lindex $argv $i]
        switch -- $arg {
            -half-period {set half_period [lindex $argv [incr i]]}
            -run-cycles {set run_cycles_override [lindex $argv [incr i]]}
            -repeat {set repeat [lindex $argv [incr i]]}
            -timeout {set timeout_s [lindex $argv [incr i]]}
            -normal {set debug 0}
            -peek {set ::peek 1}
            default {set case $arg}
        }
    }
    if {$case eq "" || $repeat < 1} {
        error "usage: xsdb run_pcb_test_jtag.tcl <case> ?-half-period N? ?-repeat N? ?-timeout S? ?-normal?"
    }
    set vectors [file join $::root vectors]
    set program [read_mem [file join $vectors $case.program.mem]]
    set expected [read_mem [file join $vectors $case.expected.mem]]
    set run_cycles 4096
    set json [file join $vectors $case.json]
    if {[file exists $json]} {
        set f [open $json r]; set text [read $f]; close $f
        regexp {"run_cycles":\s*(\d+)} $text -> run_cycles
    }
    if {$run_cycles_override ne ""} {set run_cycles $run_cycles_override}

    connect_board [file join $::root overlay vector_pcb_tester.bit] \
                  [file join $::root overlay ps7_init.tcl]
    set all_passed 1
    try {
        for {set r 0} {$r < $repeat} {incr r} {
            lassign [run_case $program $expected $run_cycles $half_period $debug $timeout_s] \
                actual exp mismatch
            set passed [expr {$mismatch < 0}]
            if {!$passed} {set all_passed 0}
            puts "$case: [expr {$passed ? "PASS" : "FAIL"}] ([llength $actual]/[llength $exp] bytes)"
            if {!$passed} {
                puts "  first mismatch at byte $mismatch"
                puts "  expected: [hex_bytes $exp]"
                puts "  actual:   [hex_bytes $actual]"
            }
        }
    } finally {
        catch {command 4}
    }
    return $all_passed
}

if {![info exists ::jtag_runner_no_main]} {
    exit [expr {[main $argv] ? 0 : 1}]
}
