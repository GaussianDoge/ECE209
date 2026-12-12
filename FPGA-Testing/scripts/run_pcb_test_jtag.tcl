# Run the Vector_CPU PCB tester over JTAG with xsdb; no SD card or PYNQ Linux.
# Board: JP1 = JTAG, micro-USB on PROG/UART, power on. From the repo root:
#   xsdb FPGA-Testing/scripts/run_pcb_test_jtag.tcl smoke
#   xsdb FPGA-Testing/scripts/run_pcb_test_jtag.tcl short2_readback -repeat 2
#   xsdb FPGA-Testing/scripts/run_pcb_test_jtag.tcl mix_all -clock-hz 100e6 -sweep
# Options: -clock-hz F (chip clock in Hz: 100 MHz / F must be a whole number
#          of 10 ns fabric cycles, e.g. 1e6, 10e6, 50e6, 100e6, or 1 for 1 Hz;
#          default 100 kHz), -period N (the same, in 10 ns cycles: 1 = 100 MHz,
#          up to 2^32-1), -half-period N (older form: period 2N),
#          -sample-delay N (sample the returned pins N x 5 ns after the chip
#          clock's rising edge, 1..2 x period; default: at its falling edge),
#          -sweep (run once at every sample delay and print which pass: finds
#          the timing window at fast clocks), -repeat N (default 2),
#          -timeout S (default 10), -normal (check stream suppression only),
#          -run-cycles N (override the case's run length, 1..65535),
#          -peek (print live returned pins during the run; needs opcode 5),
#          -raw (capture data pins every chip cycle, ignoring stream_valid_out),
#          -load-words N (send only the first N of 32 words; the rest of the
#          chip's IMEM keeps its old contents, so do one full load after power-up).
# With an overlay built before the 100 MHz tester (version 1), the script uses
# that overlay's older commands: chip clock up to 6.25 MHz, no sample delay.
# Same mailbox protocol as run_pcb_test.py; cases come from vectors/*.mem.

set root [file normalize [file join [file dirname [info script]] ..]]
set gpio_cmd 0x41200000
set gpio_status 0x41200008
set peek 0
set raw 0
set load_words 32
set sample_delay 0
set tester_version 2
# Raw mode captures one byte per chip cycle: 4 reset + 2 pre-load (rst low,
# load_mode low) + 1 enter-load + 5*load_words load (4 bytes + 1 idle each,
# as in Vector_CPU/core_tb_short.sv) + 1 flush cycles, then the run cycles.
proc raw_prefix {} {return [expr {8 + 5 * $::load_words}]}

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

proc run_case {program expected run_cycles period debug timeout_s} {
    if {[llength $program] != 128} {error "Expected a 128-byte (32-word) program image"}
    if {$period < 1 || $period > 0xFFFFFFFF || $run_cycles < 1 || $run_cycles > 65535} {
        error "Invalid clock period or run-cycle count"
    }
    if {$::sample_delay < 0 || $::sample_delay > min(2 * $period, 65535)} {
        error "-sample-delay must be 1..[expr {min(2 * $period, 65535)}] at this clock (0 = default)"
    }
    command 4  ;# Abort/hold reset before updating image/configuration.
    set address 0
    foreach byte $program {
        command 0 $address $byte
        incr address
    }
    if {$::tester_version == 1} {
        # Old overlay: half period >= 8 ticks (chip clock <= 6.25 MHz), sampled
        # a quarter cycle after the rising edge, no sample-delay setting.
        set half [expr {$period / 2}]
        if {$period % 2 || $half < 8 || $::sample_delay} {
            error "The old overlay (version 1) needs an even period >= 16 (chip clock <= 6.25 MHz) and no -sample-delay/-sweep; rebuild the overlay for faster clocks"
        }
        command 1 0 [expr {max($half & 0xFFFF, 8)}]
        if {$half >> 16} {command 1 2 [expr {$half >> 16}]}
    } else {
        command 1 4 [expr {$period & 0xFFFF}]
        if {$period >> 16} {command 1 6 [expr {$period >> 16}]}
        command 1 5 $::sample_delay
    }
    command 1 1 $run_cycles
    # Reprogramming resets this to 32 words, so only send it when shortened.
    if {$::load_words != 32} {command 1 3 $::load_words}
    command 2 0 [expr {$debug | ($::raw << 1)}]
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
    set count [expr {($s >> 16) & 0x7FF}]
    if {$s & (1 << 28)} {
        puts "  WARNING: capture buffer overflowed: stream_valid_out was high on more than"
        puts "  1024 run cycles (a working chip raises it for 4 cycles per register write),"
        puts "  so it is probably stuck high. Showing the first 32 captured bytes."
        set count 32
    }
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
    set ::tester_version [expr {([status] >> 8) & 0xFF}]
    if {$::tester_version ni {1 2}} {error "Tester version register not found; check bitstream"}
    if {$::tester_version == 1} {
        puts "Old overlay (tester version 1): chip clock up to 6.25 MHz, no -sample-delay or -sweep."
        puts "  For 10 to 100 MHz, rebuild it: vivado -mode batch -source FPGA-Testing/vivado/build.tcl"
    }
}

# Chip clock in readable units.
proc hz_text {hz} {
    foreach {scale unit} {1e6 MHz 1e3 kHz 1 Hz} {
        if {$hz >= $scale} {return "[format %.6g [expr {$hz / $scale}]] $unit"}
    }
    return "[format %.3g $hz] Hz"
}
proc ns_text {ns} {
    foreach {scale unit} {1e6 ms 1e3 us} {
        if {$ns >= 10 * $scale} {return "[format %.6g [expr {$ns / $scale}]] $unit"}
    }
    return "$ns ns"
}

proc main {argv} {
    set case ""
    set period 1000
    set sweep 0
    set repeat 2
    set timeout_s 10
    set debug 1
    set run_cycles_override ""
    for {set i 0} {$i < [llength $argv]} {incr i} {
        set arg [lindex $argv $i]
        switch -- $arg {
            -half-period {set period [expr {2 * [lindex $argv [incr i]]}]}
            -period {set period [lindex $argv [incr i]]}
            -clock-hz {
                set hz [expr {double([lindex $argv [incr i]])}]
                set period [expr {round(100e6 / $hz)}]
                if {$period < 1} {error "-clock-hz: at most 100 MHz (100e6)"}
                if {abs($period * $hz - 100e6) > 1e-6 * 100e6} {
                    puts "Note: $hz Hz is not 100 MHz / a whole number; using [hz_text [expr {100e6 / $period}]] (period $period)"
                }
            }
            -sample-delay {set ::sample_delay [lindex $argv [incr i]]}
            -sweep {set sweep 1}
            -run-cycles {set run_cycles_override [lindex $argv [incr i]]}
            -repeat {set repeat [lindex $argv [incr i]]}
            -timeout {set timeout_s [lindex $argv [incr i]]}
            -normal {set debug 0}
            -peek {set ::peek 1}
            -raw {set ::raw 1}
            -load-words {set ::load_words [lindex $argv [incr i]]}
            default {set case $arg}
        }
    }
    if {$case eq "" || $repeat < 1} {
        error "usage: xsdb run_pcb_test_jtag.tcl <case> ?-clock-hz F? ?-sample-delay N? ?-sweep? ?-repeat N? ?-timeout S? ?-normal?"
    }
    if {$sweep && ($::raw || $period > 32)} {
        error "-sweep is for fast clocks (period <= 32, >= 3.125 MHz) without -raw"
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
    if {$::load_words < 1 || $::load_words > 32} {error "-load-words must be 1..32"}
    if {$::raw && $run_cycles > 1024 - [raw_prefix]} {
        set run_cycles [expr {1024 - [raw_prefix]}]
        puts "Raw mode: run limited to $run_cycles cycles (1024-byte capture buffer)"
    }

    connect_board [file join $::root overlay vector_pcb_tester.bit] \
                  [file join $::root overlay ps7_init.tcl]
    set delay [expr {$::sample_delay ? $::sample_delay : ($::tester_version == 1 ? $period / 2 : $period)}]
    puts "Chip clock [hz_text [expr {100e6 / $period}]] (period $period x 10 ns),\
          returned pins sampled [ns_text [expr {$delay * 5}]] after its rising edge"
    if {$sweep} {
        # One run per sample point; a working chip passes over a window of
        # them, set by the round trip out to the chip and back.
        set passing {}
        try {
            for {set d 1} {$d <= 2 * $period} {incr d} {
                set ::sample_delay $d
                lassign [run_case $program $expected $run_cycles $period $debug $timeout_s] \
                    actual exp mismatch
                set ok [expr {$mismatch < 0}]
                if {$ok} {lappend passing $d}
                puts [format "  sample +%3d ns: %s (%d/%d bytes)%s" [expr {$d * 5}] \
                    [expr {$ok ? "PASS" : "FAIL"}] [llength $actual] [llength $exp] \
                    [expr {$ok ? "" : ", first mismatch at byte $mismatch"}]]
            }
        } finally {
            catch {command 4}
        }
        if {[llength $passing]} {
            puts "$case: PASS at sample delays [join [lmap d $passing {expr {$d * 5}}] {, }] ns"
        } else {
            puts "$case: FAIL at every sample delay"
        }
        return [expr {[llength $passing] > 0}]
    }
    set all_passed 1
    try {
        for {set r 0} {$r < $repeat} {incr r} {
            lassign [run_case $program $expected $run_cycles $period $debug $timeout_s] \
                actual exp mismatch
            if {$::raw} {
                # Every cycle's data pins, valid ignored; no pass/fail.
                puts "$case raw capture ([llength $actual] cycles):"
                puts "  reset+load: [hex_bytes [lrange $actual 0 [expr {[raw_prefix] - 1}]]]"
                puts "  run:        [hex_bytes [lrange $actual [raw_prefix] end]]"
                puts "  expected stream bytes (in order, during run): [hex_bytes $exp]"
                continue
            }
            set passed [expr {$mismatch < 0}]
            if {!$passed} {set all_passed 0}
            puts "$case: [expr {$passed ? "PASS" : "FAIL"}] ([llength $actual]/[llength $exp] bytes)"
            if {!$passed} {puts "  first mismatch at byte $mismatch"}
            puts "  expected: [hex_bytes $exp]"
            puts "  actual:   [hex_bytes $actual]"
        }
    } finally {
        catch {command 4}
    }
    return $all_passed
}

if {![info exists ::jtag_runner_no_main]} {
    exit [expr {[main $argv] ? 0 : 1}]
}
