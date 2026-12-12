# Vector_CPU PCB tester on PYNQ-Z2

The FPGA is the tester; the external Group 25 PCB is the device under test.
Only `rtl/vector_pcb_tester.sv` goes into the FPGA. `Vector_CPU/chip_top.sv`
is the simulation model, not instantiated in the overlay. This flow targets
the current Vector_CPU defaults: 32 instruction words and 64 data-memory
bytes. Confirm those match the fabricated chip when interpreting results.

## Electrical interface

The layout in `Group_25_v3.zip` contains a 1 kΩ series resistor and a 1 kΩ
resistor to ground on each of the 14 chip inputs:

```text
PYNQ 3.3 V output -- 1 kΩ --+-- chip input (ideally 1.65 V high)
                           |
                          1 kΩ
                           |
                          GND
```

For example, R21/R22 divide the clock and R19/R20 divide reset. Connect to
the header nets ending in `_3p3V`. These divide signals; they do not regulate
chip power. J9 pins 1/2 are VDD, pins 3/4 ground. Supply VDD from an
appropriate external supply at the chip's specified operating voltage,
sharing ground with the PYNQ. Do not connect the Pmod 3.3 V supply to VDD
unless the chip power specification explicitly permits it.

The eight stream outputs and stream-valid connect directly to headers.
There is no evident up-translator on these nets. If the chip produces only
1.8 V highs, they do not meet the FPGA LVCMOS33 guaranteed 2.0 V high-input
minimum. Use appropriate chip-voltage-to-3.3 V translation on all nine return
signals unless the actual chip I/O specification establishes compatibility.
See [AMD DS187, Table 10](https://docs.amd.com/v/u/en-US/ds187-XC7Z010-XC7Z020-Data-Sheet).
Changing the XDC to LVCMOS18 does not change the board's bank supply.

Confirm actual VDD and chip I/O thresholds; scope the divided input edges
and return levels at the initial slow clock. Digital simulation does not
model divider slew, analog thresholds, or unpowered-chip behavior.

## Proposed cable map

`constraints/vector_pcb_tester.xdc` implements this proposed mapping. Existing
cables must match it. PCB numbers are KiCad pad numbers; locate physical
pin 1 before wiring. Paired PCB pins are tied together: use either member,
not two FPGA drivers. Directions below are from the FPGA's perspective.

All signals use the PYNQ-Z2 Raspberry Pi 40-pin header. Chip inputs run
along the even row (plus rst on odd pin 37), chip outputs along the odd row:
stream_data_out[0..7] on pins 11-33, then stream_valid_out on pin 35.

| Signal | Direction | Pi header pin | Package pin | PCB header |
|---|---|---|---|---|
| instr_byte_in[0] | OUT | 8 | V6 | J20 3/4 |
| instr_byte_in[1] | OUT | 10 | Y6 | J21 1/2 |
| instr_byte_in[2] | OUT | 12 | C20 | J21 3/4 |
| instr_byte_in[3] | OUT | 16 | W6 | J5 1/2 |
| instr_byte_in[4] | OUT | 18 | Y7 | J5 3/4 |
| instr_byte_in[5] | OUT | 22 | F20 | J14 1/2 |
| instr_byte_in[6] | OUT | 24 | F19 | J14 3/4 |
| instr_byte_in[7] | OUT | 26 | U19 | J15 3/4 |
| instr_byte_valid | OUT | 28 | Y17 | J15 1/2 |
| debug_stream_mode | OUT | 32 | B20 | J20 1/2 |
| cpu_en | OUT | 36 | B19 | J19 3/4 |
| load_mode | OUT | 38 | A20 | J19 1/2 |
| clk | OUT | 40 | Y9 | J18 3/4 |
| rst | OUT | 37 | W9 | J18 1/2 |
| stream_valid_out | IN | 35 | Y8 | J23 3/4 |
| stream_data_out[7] | IN | 33 | W8 | J17 1/2 |
| stream_data_out[6] | IN | 31 | U18 | J17 3/4 |
| stream_data_out[5] | IN | 29 | Y19 | J24 1/2 |
| stream_data_out[4] | IN | 23 | W10 | J24 3/4 |
| stream_data_out[3] | IN | 21 | V10 | J22 1/2 |
| stream_data_out[2] | IN | 19 | V8 | J22 3/4 |
| stream_data_out[1] | IN | 15 | U8 | J16 1/2 |
| stream_data_out[0] | IN | 11 | U7 | J16 3/4 |

Route the IN signals through return-path translation if required above.
Connect PYNQ ground to PCB ground; these signal headers' pins 5/6 are ground.
Pi header ground pins are 6, 9, 14, 20, 25, 30, 34, 39. Pins 1/17 are 3.3 V
and pins 2/4 are 5 V supplies: never connect them to the PCB. Pins 3, 5, 7,
13, 27 are unused; pin 13 (GPIO27) is absent from the master XDC. The board pulls up pins 3, 5, 27, 28; pin 28 carries
instr_byte_valid, which is harmless before configuration because load_mode
and clk are pulled low by the PCB dividers. Leave J23 pins
1/2 unused: they are a separate net. Pmod JA shares Pi pins 3, 5, 7, 26, 27,
28, 29, 31; leave JA unconnected.

## Hardware sequence and timing

The PS supplies a 100 MHz fabric clock to AXI GPIO and the controller. The
master XDC's 125 MHz H16 oscillator is not used here (`pcb_test_top` makes its
own 100 MHz from it). One chip cycle lasts `period` fabric cycles, so the chip
clock is 100 MHz / period: 1 = 100 MHz, 2 = 50 MHz, 10 = 10 MHz, 100 = 1 MHz,
100,000,000 = 1 Hz. The default period of 1000 gives 100 kHz. Every output
pin is driven by an ODDR, so `pcb_clk` is drawn in 5 ns halves (50% duty even
at period 1 or an odd period) and all outputs share one fabric-cycle delay; no
FPGA logic uses `pcb_clk` as a clock.

The chip inputs follow `Vector_CPU/core_tb_short.sv` (`apply_reset`,
`load_test_program`, `load_instruction`) rising edge for rising edge, with
`cpu_en = !rst && !load_mode` as in that testbench:

1. Hold chip reset high for four rising edges (CPU disabled).
2. Release reset with load mode low for two rising edges (CPU enabled, as in
   the testbench; the core is reset again as soon as load mode rises).
3. Assert load mode (CPU disabled) and allow one loader initialization edge.
4. Send each of the 32 words as 4 bytes, little endian, one per rising edge,
   then one rising edge with byte-valid low.
5. After the last word's idle edge, leave load mode high for one more rising
   edge.
6. Drop load mode, enable CPU, and run for a bounded 4096 chip cycles.
7. Capture every valid byte, including consecutive cycles of valid-high.
   Stop with clock low and CPU disabled. Python reads/compares the complete
   capture, then asserts chip reset.

Outgoing control/data changes on falling chip-clock edges. The return bus
and valid enter IDDRs, which sample every 5 ns (both fabric clock edges),
then two more registers. Each chip cycle is sampled once, a set delay after
its rising edge at the FPGA pins: `sample_delay` x 5 ns, 1..2 x period
(opcode 1, address 5). The default is at the falling edge, half a chip cycle
after the rise (5 µs at 100 kHz, 5 ns at 100 MHz). The entire bus must be
settled at that point, after the outbound clock delay, PCB dividers, chip
clock-to-output, wiring and translation. At 50 and 100 MHz that round trip is
a large part of the cycle and isn't known, so run the JTAG script with
`-sweep`: it runs once at every sample delay and prints which pass. A working
chip passes over a contiguous window; a sample delay may also catch the
previous cycle's output, which is fine, since only the order of the bytes is
checked. Independent bit synchronizers alone do not guarantee bus coherence;
the sampling point is essential.

At 50 and 100 MHz, the 1k/1k input dividers also slow the chip's input
edges: with roughly 10 pF on each chip input (an estimate: pad, trace and
header), the 500 ohm divider gives a time constant of about 5 ns, comparable
to a 100 MHz half cycle. A fast run that fails at every sample delay can be
the PCB rather than the chip.

The XDC supplies all pin and I/O-standard assignments, but is not external
timing signoff. Chip/cable/translator min/max timing must be established before
adding external timing constraints and raising speed. Review unconstrained
paths and CDC reports; a passing internal timing report does not establish
board timing closure. The ASIC design.yml's 10 ns clock and 1 ns I/O budgets
are not measured board delays. The 100 MHz maximum is an RTL bound, not a
validated operating speed.

## Shared test vectors

`scripts/export_vectors.py` evaluates the existing SV encoder expressions
and extracts expected stream words from the short Vector_CPU testbenches.
Each JSON records the source SHA256. Rerun it when those testbenches change.

| Case | Origin | Expected debug bytes |
|---|---|---|
| smoke | First three scalar instructions of core_tb_short2 | 12 |
| short1 | core_tb_short | 148 |
| short2 | core_tb_short2 | 148 |
| short2_readback | short2 + scalar LW of first/last stored vector lanes | 156 |

Images explicitly fill all 32 words, including zero/illegal termination.
The original short benches leave the tail unloaded, but instruction RAM is
not reset. Hardware image generation fixes that assumption without modifying
the CPU RTL, ASIC configuration, or original simulation benches.

Hardware cannot observe the internal PC/register/memory hierarchy. The
original hierarchical checks remain available in simulation; physical tests
compare the public byte stream. The readback case observes VSE32 memory effects
through two scalar loads. `--normal` checks stream suppression only; silence
does not establish correct normal-mode computation.

## Local verification

Requires Python 3, Icarus Verilog, Verilator, and a C++ toolchain. From repo root:

```sh
python3 FPGA-Testing/scripts/simulate.py
```

This regenerates vectors and simulates the actual Vector_CPU RTL with the
hardware tester, including a 35 ns return delay. Checks cover all four cases,
reset/repeat, normal stream suppression, corruption detection, missing-stream
behavior, overflow, invalid commands, incomplete-image rejection, busy write
rejection, and abort. Simulator build products use a temporary directory.
The command also runs host-side tests for exact comparison, missing/extra
bytes, normal mode, overflow, timeout/abort, and invalid clock configuration.

## Build and run on PYNQ

Requires Vivado, Zynq-7000 device support, and installed TUL PYNQ-Z2 board
files. The Tcl creates PS7 + AXI SmartConnect + dual-channel AXI GPIO + tester,
using the board preset for DDR/fixed I/O.

```sh
vivado -mode batch -source FPGA-Testing/vivado/build.tcl
```

Copy the matching `overlay/vector_pcb_tester.bit` and `.hwh`, the Python runner,
and desired vector JSON files to PYNQ. After establishing the electrical
interface and following the cable map, run in its Python environment:

```sh
python3 run_pcb_test.py vector_pcb_tester.bit smoke.json --repeat 2
python3 run_pcb_test.py vector_pcb_tester.bit short2_readback.json --repeat 2
python3 run_pcb_test.py vector_pcb_tester.bit short2.json --normal
```

`--output filename.json` saves captured/expected bytes, counts, first mismatch,
divider, and source hash. Extra/missing/unequal bytes fail the comparison.
Overflow or host timeout raises an error; timeout aborts and asserts reset.
The FPGA autonomously buffers up to 1024 bytes; Python scheduling does not
control individual chip edges. Increase `--timeout` if slowing the clock or
increasing run length. Runs repeat twice by default, each with reset/reload.

Vivado is unavailable in this development environment. The Tcl integration,
synthesis, implementation, and physical hardware have not been validated
here. Passing digital simulation does not prove electrical compatibility.

## Run over JTAG without an SD card

`scripts/run_pcb_test_jtag.tcl` runs the same test from the PC with xsdb
(installed with Vivado), without PYNQ Linux. It programs the bitstream,
initializes the PS with `overlay/ps7_init.tcl` (copied there by the build;
this starts the 100 MHz fabric clock), and drives the AXI GPIO mailbox at
0x41200000 over JTAG. Cases come from `vectors/<case>.program.mem` and
`.expected.mem`.

Set JP1 to JTAG, connect micro-USB to PROG/UART, power on, then from repo root:

```sh
D:\2026.1\Vivado\bin\xsdb.bat FPGA-Testing/scripts/run_pcb_test_jtag.tcl smoke
D:\2026.1\Vivado\bin\xsdb.bat FPGA-Testing/scripts/run_pcb_test_jtag.tcl short2_readback -repeat 2
D:\2026.1\Vivado\bin\xsdb.bat FPGA-Testing/scripts/run_pcb_test_jtag.tcl mix_all -clock-hz 10e6 -repeat 1
D:\2026.1\Vivado\bin\xsdb.bat FPGA-Testing/scripts/run_pcb_test_jtag.tcl mix_all -clock-hz 100e6 -sweep
```

Options: `-clock-hz F` (100 MHz / F should be a whole number: 1e6, 10e6,
50e6 and 100e6 are exact; 1 is 1 Hz), `-period N` (the same in 10 ns fabric
cycles), `-half-period N` (older form, period 2N), `-sample-delay N` (N x 5 ns
after the rising edge), `-sweep`, `-repeat N`, `-timeout S`, `-normal`,
`-run-cycles N`, `-load-words N`, `-raw`, `-peek`. The script needs an overlay
built from the current RTL (version 2) and says so if it finds the old one.
Close the Vivado Hardware Manager first; only one tool should own the JTAG
cable.

| Case | Program | Stream bytes |
|---|---|---|
| addi01 | `addi x1,x0,77` | 4 |
| alu5 | 5 ALU instructions, safe with an `instr_byte_in[0]`/`[1]` short | 20 |
| scalar_all | Every scalar instruction | 64 |
| vector_all | Every vector instruction, minimal scalar setup | 144 |
| mix_all | All 20 instructions, scalar and vector interleaved with data passed between them; `bne` and `jalr` skip vector instructions | 172 |

The per-instruction listings are in `rtl/chip_programs.sv`, shared with
`pcb_test_top`.

## Mailbox protocol

AXI GPIO channel 1 is fixed 32-bit output (MMIO offset 0); channel 2 is fixed
32-bit input (offset 8), sharing the controller clock. Python accesses the
GPIO's MMIO object, avoiding a fixed AXI base address. See [PYNQ MMIO](https://pynq.readthedocs.io/en/latest/pynq_libraries/mmio.html).

Command bits: `[31] request toggle, [30:28] opcode, [27:16] address,
[15:0] payload`. Toggle bit 31 per command, hold until acknowledgement, and
use one host client. Status: `[31] ack toggle, [30] busy, [29] done,
[28] overflow, [27] command error, [26:16] captured byte count,
[15:8] version (2), [7:0] read byte`. Error clears on the next command.

| Opcode | Operation |
|---|---|
| 0 | Write program byte at address 0..127, payload low byte |
| 1, address 4 | Set the chip clock period in fabric cycles, bits 15:0 (clears 31:16); chip clock = 100 MHz / period, period >= 1 |
| 1, address 6 | Set period bits 31:16, after address 4 |
| 1, address 5 | Set the sample point: half fabric cycles (5 ns) after the chip clock's rising edge, 1..2 x period; 0 = default, at its falling edge |
| 1, address 0 | Older form: set a half period, 1..65535 (period = 2 x half period; clears the high bits) |
| 1, address 1 | Set run length, 1..65535 chip cycles |
| 2 | Start, payload bit 0 enables debug; bit 1 captures the data pins every chip cycle from reset, ignoring `stream_valid_out` (diagnostic) |
| 3 | Read captured byte; only captured addresses accepted |
| 4 | Abort/hold chip reset, accepted even while busy |
| 1 (address 2) | Older form: set half-period bits 31:16 after address 0 (payload below 0x8000) |
| 1 (address 3) | Load only the first N (1..32) words; unloaded chip IMEM words keep old contents |
| 6 | Drive output pins directly (idle only, for port tests): address 0 sets `instr_byte_in` to the payload low byte; address 1 sets `{debug, cpu_en, load_mode, rst, clk, instr_byte_valid}` from payload bits 5:0 |
| 5 | Peek live pins, accepted even while busy: address 0 returns `stream_data_out[7:0]`; address 1 returns `{clk, rst, load_mode, cpu_en, debug, instr_byte_valid, 0, stream_valid_out}` |

Other commands are rejected while busy. Start requires a complete image
written since fabric reset, a period of at least 1 and a sample point within
1..2 x period. Abort retains the image/config/capture. The
runner uploads a complete image each run. Overflow clears on start.

## Master XDC source

`PYNQ-Z2_Master.xdc` remains unmodified, from
https://dpoauwgwqsy2x.cloudfront.net/Download/pynq-z2_v1.0.xdc.zip,
linked by the [AMD/Xilinx tutorial](https://github.com/Xilinx/xup_digital_design_tutorial#supported-boards-material).
Use only the project XDC for this overlay; leave the master commented out.
