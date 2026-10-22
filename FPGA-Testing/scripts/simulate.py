#!/usr/bin/env python3
"""Export test vectors and simulate the FPGA tester against Vector_CPU RTL."""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
subprocess.run([sys.executable, str(ROOT / "FPGA-Testing/scripts/export_vectors.py")], check=True)
subprocess.run([sys.executable, "-B", str(ROOT / "FPGA-Testing/sim/test_runner.py")], check=True)
names = "sc_pkg mux2 mux3 imm_gen control alu_control alu regfile instr_mem data_memory instr_loader simd_alu_4lane vector_regfile vector_decode vector_control core stream_out chip_top".split()
with tempfile.TemporaryDirectory(prefix="vector-pcb-sim-") as tmp:
    args = ["verilator", "--binary", "--timing", "-Wno-fatal", "--top-module",
            "vector_pcb_tester_tb", "--Mdir", tmp, "-j", "4"]
    args += [str(ROOT / f"Vector_CPU/{name}.sv") for name in names]
    args += [str(ROOT / "FPGA-Testing/rtl/vector_pcb_tester.sv"),
             str(ROOT / "FPGA-Testing/sim/vector_pcb_tester_tb.sv")]
    subprocess.run(args, cwd=ROOT, check=True)
    subprocess.run([str(Path(tmp) / "Vvector_pcb_tester_tb")], cwd=ROOT, check=True)
