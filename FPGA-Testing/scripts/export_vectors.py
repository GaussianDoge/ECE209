#!/usr/bin/env python3
"""Evaluate the existing SV instruction encoders; export pin-visible tests.

Requires Icarus Verilog. No Python copy of the ISA encoders or expected results.
"""
from pathlib import Path
import hashlib
import json
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "FPGA-Testing/vectors"


def extract(name):
    source = ROOT / f"Vector_CPU/{name}.sv"
    text = source.read_text()
    encoders = text[text.index("  localparam logic [6:0] OPC_LUI"):
                    text.index("  function automatic logic [31:0] read_reg")]
    program = re.search(r"task automatic load_test_program\(\);(.*?)endtask",
                        text, re.S).group(1)
    expressions = re.findall(r"load_instruction\((.*?)\);", program)
    expected_task = re.search(r"task automatic setup_expected_debug_stream\(\);(.*?)endtask",
                              text, re.S).group(1)
    expected = [int(x, 16) for x in re.findall(
        r"expect_stream_word\(32'h([0-9a-fA-F_]+)\)", expected_task)]
    if not expressions or not expected:
        raise ValueError(f"No program/expected stream found in {source}")
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        sv = "module export_vectors;\n" + encoders + "\ninitial begin\n"
        sv += "\n".join(f'$display("%08h", {expr});' for expr in expressions)
        sv += "\nend\nendmodule\n"
        (tmp / "export.sv").write_text(sv)
        subprocess.run(["iverilog", "-g2012", "-s", "export_vectors", "-o",
                        str(tmp / "export"), str(tmp / "export.sv")], check=True)
        result = subprocess.check_output(["vvp", str(tmp / "export")], text=True)
    words = [int(line, 16) for line in result.splitlines()]
    return words, expected, {
        "path": str(source.relative_to(ROOT)),
        "sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
    }


def write_case(name, words, expected, source):
    # Actual chip_top default: 32 words. Zero is an illegal terminating opcode.
    if len(words) >= 32:
        raise ValueError("Reserve at least one word for an explicit zero terminator")
    program = b"".join(w.to_bytes(4, "little") for w in words + [0] * (32 - len(words)))
    stream = b"".join(w.to_bytes(4, "little") for w in expected)
    case = dict(name=name, imem_words=32, data_mem_bytes=64,
                program_words=words + [0] * (32 - len(words)),
                expected_words=expected, run_cycles=4096, source=source)
    (OUT / f"{name}.json").write_text(json.dumps(case, indent=2) + "\n")
    (OUT / f"{name}.program.mem").write_text("".join(f"{b:02x}\n" for b in program))
    (OUT / f"{name}.expected.mem").write_text("".join(f"{b:02x}\n" for b in stream))
    print(f"{name}: {len(words)} instructions + zero padding; {len(stream)} expected bytes")


def main():
    OUT.mkdir(exist_ok=True)
    first, expected1, source1 = extract("core_tb_short")
    second, expected2, source2 = extract("core_tb_short2")
    write_case("smoke", second[:3], expected2[:3], source2)
    write_case("short1", first, expected1, source1)
    write_case("short2", second, expected2, source2)
    # Observe VSE32 memory effects through two scalar loads of stored lanes.
    # LW x9,0(x26); LW x10,12(x26), followed by the explicit zero at word 31.
    readback = second + [0x000D2483, 0x00CD2503]
    write_case("short2_readback", readback, expected2 + [9, 9], source2)


if __name__ == "__main__":
    main()
