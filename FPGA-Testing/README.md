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
master XDC's 125 MHz H16 oscillator is not used here. `pcb_clk` is a counter-
driven registered output; no FPGA logic uses it as a fabric clock. The default
half-period of 500 fabric ticks produces a 100 kHz chip clock.

1. Hold chip reset high for four chip cycles with CPU disabled.
2. Release reset, assert load mode, and allow one loader initialization edge.
3. Send all 128 instruction bytes, little endian, one per rising edge.
4. Drop byte-valid, leaving load mode high for one further rising edge to
   commit the last registered instruction-memory write.
5. Drop load mode, enable CPU, and run for a bounded 4096 chip cycles.
6. Capture every valid byte, including consecutive cycles of valid-high.
   Stop with clock low and CPU disabled. Python reads/compares the complete
   capture, then asserts chip reset.

Outgoing control/data changes on falling chip-clock edges. The return bus
and valid use matched two-stage pipelines, sampled halfway through the high
phase (2.5 µs after launch at the default 100 kHz). The entire bus must settle
before that aperture, including outbound clock delay, chip clock-to-output,
wiring, translation, and pipeline delay. Independent bit synchronizers alone
do not guarantee bus coherence; the scheduled settling interval is essential.

The XDC supplies all pin and I/O-standard assignments, but is not external
timing signoff. Chip/cable/translator min/max timing must be established before
adding external timing constraints and raising speed. Review unconstrained
paths and CDC reports; a passing internal timing report does not establish
board timing closure. The ASIC design.yml's 10 ns clock and 1 ns I/O budgets
are not measured board delays. The minimum programmable divider is an RTL
bound, not a validated operating speed.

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
```

Options: `-half-period N`, `-repeat N`, `-timeout S`, `-normal`. Close the
Vivado Hardware Manager first; only one tool should own the JTAG cable. The
script logic is checked against a mailbox model; it has not yet been run on
a board.

## Mailbox protocol

AXI GPIO channel 1 is fixed 32-bit output (MMIO offset 0); channel 2 is fixed
32-bit input (offset 8), sharing the controller clock. Python accesses the
GPIO's MMIO object, avoiding a fixed AXI base address. See [PYNQ MMIO](https://pynq.readthedocs.io/en/latest/pynq_libraries/mmio.html).

Command bits: `[31] request toggle, [30:28] opcode, [27:16] address,
[15:0] payload`. Toggle bit 31 per command, hold until acknowledgement, and
use one host client. Status: `[31] ack toggle, [30] busy, [29] done,
[28] overflow, [27] command error, [26:16] captured byte count,
[15:8] version (1), [7:0] read byte`. Error clears on the next command.

| Opcode | Operation |
|---|---|
| 0 | Write program byte at address 0..127, payload low byte |
| 1, address 0 | Set half-period, 8..65535 fabric ticks |
| 1, address 1 | Set run length, 1..65535 chip cycles |
| 2 | Start, payload bit 0 enables debug |
| 3 | Read captured byte; only captured addresses accepted |
| 4 | Abort/hold chip reset, accepted even while busy |
| 5 | Peek live pins, accepted even while busy: address 0 returns `stream_data_out[7:0]`; address 1 returns `{clk, rst, load_mode, cpu_en, debug, instr_byte_valid, 0, stream_valid_out}` |

Other commands are rejected while busy. Start requires a complete image
written since fabric reset. Abort retains the image/config/capture. The
runner uploads a complete image each run. Overflow clears on start.

## Master XDC source

`PYNQ-Z2_Master.xdc` remains unmodified, from
https://dpoauwgwqsy2x.cloudfront.net/Download/pynq-z2_v1.0.xdc.zip,
linked by the [AMD/Xilinx tutorial](https://github.com/Xilinx/xup_digital_design_tutorial#supported-boards-material).
Use only the project XDC for this overlay; leave the master commented out.
