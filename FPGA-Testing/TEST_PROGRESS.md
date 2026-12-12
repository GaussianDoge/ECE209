# Vector CPU chip test: progress and plan

Course deadline: **[fill in]**. Status as of the last bench session (Nov 2).

## Summary

The FPGA test setup works and is verified in simulation and on hardware. No
packaged chip has yet returned a valid output byte. A raw capture points to a
likely setup fault: the PCB's ground does not appear to be tied to the PYNQ's
ground, and no ground wire has been added yet. The latest capture returns all
zeros. We have not yet determined whether the cause is the ground link, the
chip itself, or the 1.8 V output level.

## Test setup

| Part | Status |
|---|---|
| PYNQ‑Z2 tester bitstream (`overlay/vector_pcb_tester.bit`) | Built, timing met. All 23 signals on the Raspberry Pi header |
| Simulation against the Vector_CPU RTL (`scripts/simulate_xsim.ps1`) | All cases pass: smoke, short1, short2, short2_readback, normal mode, fault injection, overflow, abort |
| Hardware runner over JTAG, no SD card (`scripts/run_pcb_test_jtag.tcl`) | Working: loads a program, runs the chip, compares the streamed bytes |
| Short‑safe test program (`vectors/smoke_safe01`) | Added for a chip with `instr_byte_in[0]`/`[1]` shorted; passes in simulation with the short modelled |
| PCB power | Chip VDD from a separate 1.8 V supply on J9. Input signals pass through 1k/1k dividers (3.3 V → 1.65 V) |

Diagnostic features added to the tester:

| Option | What it does |
|---|---|
| `-peek` | Prints the 9 chip output pins live during a run |
| `-raw` | Records the 8 data pins every chip cycle, whatever `stream_valid_out` does |
| `-clock-hz F` | Chip clock from 100 MHz down to below 1 Hz (1 Hz is slow enough to follow with a multimeter) |
| `-sweep` | At fast clocks, runs once at every sample point (5 ns steps) and reports which pass |
| `-load-words N` | Loads only the first N instructions, for shorter slow runs |
| Pull‑downs | On the 9 return pins, so an undriven output reads 0 instead of noise |

Fixed along the way:
- A block‑design reset bug that hung the AXI bus.
- Path‑with‑spaces failures in `build.tcl`.

## Results so far

| Chip | Condition | Result |
|---|---|---|
| 1 | Run with VDD = 3.3 V (above the 1.8 V rating) | `smoke`: 0/12 bytes |
| 2 | `instr_byte_in[0]` and `[1]` shorted | `smoke_safe01`: 0/12 bytes (two runs) |
| 3 | VDD 1.8 V | `smoke`, `smoke_safe01`: 0/12 bytes, at 100 kHz and at 1 Hz |

**We suspect chip 1 was damaged by the 3.3 V on VDD.**
- The design uses TSMC 180 nm standard cells with 1.8 V transistors, rated
  to about 2.0 V at most, so 3.3 V is roughly 1.8 times the rating.
- That can break down the thin gate oxide and leave the chip shorted or
  partly working.
- This is not yet confirmed. The step 2 bench check (VDD‑to‑GND resistance
  and idle supply current) will show it.

Which chips other than chip 1 were ever powered at 3.3 V is still to be
confirmed.

**Main finding: the PCB's ground is probably not tied to the PYNQ's.**
- A raw capture (chip 3) showed all 9 outputs reading `ff` during loading.
  This happened exactly on the cycles where the byte being sent had three or
  more 1‑bits, whichever bits they were.
- No logic in the design can do that. The likely cause is the input current
  through the dividers lifting the PCB's ground.
- No ground wire has been added yet.

**Later capture:** a raw capture shows `00` on every cycle of reset, loading
and 100 run cycles. Why the `ff` readings stopped is not known. The expected
12 bytes (`4d 00 00 00 fd 00 00 00 01 00 00 00`) never appear.

**What is confirmed:**
- The FPGA drives every input correctly.
- The input wires reach the PCB dividers.
- All 9 return wires reach the FPGA, and a 3.3 V level on them reads as 1.

**What is not confirmed:**
- Whether the PCB ground is tied to the PYNQ ground.
- Whether the chip receives its inputs through its bond wires.
- Whether the chip drives its outputs.
- Whether the FPGA can read a 1.8 V high level.

## Open questions

1. **Can the FPGA read 1.8 V?** Its LVCMOS33 inputs guarantee a 1 only
   above 2.0 V, and a 1.8 V chip cannot reach that.
2. **Does the chip drive its outputs at all?** This needs a multimeter
   reading on the PCB during a slow run.
3. **Is each chip physically intact?** We need to check for supply shorts,
   open or touching bond wires, and damage from the 3.3 V exposure. The pad
   ring has a single VDD and a single VSS pad, so one bad ground bond
   affects the whole chip.

## Plan

Each step decides the next one. Steps 1 to 3 need only a wire and a
multimeter and can be done in one session.

**Step 1: Tie the grounds together.** Wire PCB GND (J9 pin 3) to a PYNQ GND
pin (Pi header pin 6, 9, 14, 20, 25, 30, 34 or 39), and check about 0 Ω
between them with power off. Then repeat the raw capture. If the `ff`
readings were caused by the ground, they should not return.

**Step 2: Bench check every chip.** About 10 minutes per chip, with power off
and the jumpers unplugged.
- VDD to GND resistance: about 0 Ω means a short.
- Idle supply current at 1.8 V, and temperature: high current or a warm
  package means damage.
- Diode test from each of the 23 signal pins to GND and to VDD: about 0.5 V
  is good, OL means an open bond.
- Resistance between neighbouring pads, following the `design.yml` order:
  about 0 Ω means bond wires are touching.

Outcome: each chip is marked good, damaged, or has a specific list of bad
pins. Further testing uses the best chip. A low VDD‑to‑GND resistance or a
high idle current on chip 1 would confirm the 3.3 V damage.

**Step 3: Test the FPGA input with 1.8 V.** Run `monitor.tcl`, then touch the
loose `stream_valid` jumper to 1.8 V and then to 3.3 V.
- If 1.8 V reads as 0, add a 1.8 V → 3.3 V level shifter on the 9 return
  lines, for example two SN74LVC8T245.
  - If a TXS0108E‑type auto‑direction shifter is used instead, remove the
    FPGA pull‑downs.
  - Allow time to order the parts, or borrow them from the lab.

**Step 4: Confirm the chip produces output.** On the best chip from step 2,
run:

    run_pcb_test_jtag.tcl smoke_safe01 -raw -peek -clock-hz 0.5 -load-words 5 -run-cycles 30

Measure `stream_valid_out` (J23 pin 3) against PCB GND.
- Expected: three 1.8 V pulses, 8 s long each.
- If they appear, the chip works and step 3 decides whether a level shifter
  is needed.
- If they do not, check that debug, cpu_en, rst and clk reach the chip pads
  at the right levels.

**Step 5: Full functional test.** Once any valid byte comes back:
- Run `smoke`, `short1`, `short2` and `short2_readback` at 100 kHz, with
  `-repeat 2`.
- Run normal mode (`-normal`): the chip should stream nothing.
- Sweep the clock upward to find the highest frequency that still passes.

**Step 6: Write up.**
- Commit the tester changes. None of this session's work has been committed
  yet.
- Record per‑chip results and the ground‑link findings.
- Report the maximum working frequency, or the failure analysis if no chip
  passes.

**If no chip passes by the deadline:** report the verified test setup,
the simulation results, the ground‑link evidence, and the per‑chip bench
measurements from step 2. Together these show where each chip fails.

## How to run

From the repo root in PowerShell, with
`subst P: "<repo path>"` mapped (the Vivado tools need a short path):

    pwsh FPGA-Testing/scripts/simulate_xsim.ps1
    D:\2026.1\Vivado\bin\xsdb.bat FPGA-Testing/scripts/run_pcb_test_jtag.tcl smoke_safe01 -repeat 1

Power order: switch on the PYNQ first, then chip VDD. Switch off chip VDD
first. Keep PCB GND wired to a PYNQ GND pin at all times.
