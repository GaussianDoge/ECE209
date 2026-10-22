#!/usr/bin/env python3
"""Run the Vector_CPU PCB tester overlay on PYNQ; save captures and compare."""
import argparse
import json
from pathlib import Path
import time


class Tester:
    def __init__(self, mmio):
        self.mmio = mmio
        self.toggle = (mmio.read(8) >> 31) & 1

    def command(self, opcode, address=0, payload=0, timeout=1.0):
        self.toggle ^= 1
        value = (self.toggle << 31) | (opcode << 28) | (address << 16) | payload
        self.mmio.write(0, value)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            status = self.mmio.read(8)
            if (status >> 31) == self.toggle:
                if status & (1 << 27):
                    raise RuntimeError(f"FPGA rejected command {opcode}, address {address}")
                return status
            time.sleep(0.0001)
        raise TimeoutError("FPGA mailbox did not acknowledge")

    def run(self, case, half_period=500, debug=True, timeout=10.0):
        words = case["program_words"]
        if case["imem_words"] != 32 or len(words) != 32:
            raise ValueError("This overlay targets a 32-word Vector_CPU instruction memory")
        if not 8 <= half_period <= 65535 or not 1 <= case["run_cycles"] <= 65535:
            raise ValueError("Invalid divider or run-cycle count")
        self.command(4)  # Abort/hold reset before updating image/configuration.
        image = b"".join(int(w).to_bytes(4, "little") for w in words)
        for address, byte in enumerate(image):
            self.command(0, address, byte)
        self.command(1, 0, half_period)
        self.command(1, 1, case["run_cycles"])
        self.command(2, payload=int(debug))
        deadline = time.monotonic() + timeout
        while True:
            status = self.mmio.read(8)
            if status & (1 << 29):
                break
            if time.monotonic() >= deadline:
                self.command(4)
                raise TimeoutError("PCB test timed out; tester aborted and chip reset asserted")
            time.sleep(0.001)
        if status & (1 << 28):
            self.command(4)
            raise RuntimeError("FPGA capture buffer overflowed")
        count = (status >> 16) & 0x7FF
        actual = bytes(self.command(3, i) & 0xFF for i in range(count))
        expected = b"".join(int(w).to_bytes(4, "little") for w in case["expected_words"]) if debug else b""
        mismatch = next((i for i, (a, b) in enumerate(zip(actual, expected)) if a != b), None)
        if mismatch is None and len(actual) != len(expected):
            mismatch = min(len(actual), len(expected))
        result = dict(test=case["name"], debug=debug, passed=actual == expected,
                      actual_bytes=list(actual), expected_bytes=list(expected),
                      actual_count=len(actual), expected_count=len(expected),
                      first_mismatch=mismatch, half_period=half_period,
                      chip_clock_hz=100_000_000 / (2 * half_period),
                      run_cycles=case["run_cycles"], source=case.get("source"))
        self.command(4)  # Leave chip reset after results have been retrieved.
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bitstream", help="Matching .bit and .hwh files must be together")
    parser.add_argument("case", type=Path, help="vectors/*.json")
    parser.add_argument("--half-period", type=int, default=500,
                        help="100 MHz ticks per chip half cycle; default gives 100 kHz")
    parser.add_argument("--normal", action="store_true", help="Check stream suppression only")
    parser.add_argument("--repeat", type=int, default=2)
    parser.add_argument("--timeout", type=float, default=10)
    parser.add_argument("--output", type=Path, default=Path("pcb_results.json"))
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("--repeat must be positive")
    from pynq import Overlay
    overlay = Overlay(args.bitstream)
    tester = Tester(overlay.axi_gpio_0.mmio)
    case = json.loads(args.case.read_text())
    results = []
    try:
        for _ in range(args.repeat):
            result = tester.run(case, args.half_period, not args.normal, args.timeout)
            results.append(result)
            print(f"{case['name']}: {'PASS' if result['passed'] else 'FAIL'} "
                  f"({result['actual_count']}/{result['expected_count']} bytes)")
    finally:
        tester.command(4)
        args.output.write_text(json.dumps(results, indent=2) + "\n")
    raise SystemExit(0 if all(r["passed"] for r in results) else 1)


if __name__ == "__main__":
    main()
