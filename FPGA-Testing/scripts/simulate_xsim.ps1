# Simulate the PCB tester against the Vector_CPU RTL with Vivado xsim
# (no Verilator/Icarus needed). From anywhere:
#   pwsh FPGA-Testing/scripts/simulate_xsim.ps1          # run, print results
#   pwsh FPGA-Testing/scripts/simulate_xsim.ps1 -Gui     # open the waveform viewer
# The tester uses Xilinx ODDR/IDDR primitives, so this links the unisim
# library and glbl.v from the Vivado install.
param([switch]$Gui, [string]$Vivado = "D:\2026.1\Vivado\bin")
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
# Build in a temp dir; the bench reads vectors via FPGA-Testing/vectors/...
$work = Join-Path $env:TEMP "vector-pcb-xsim"
New-Item -ItemType Directory -Force $work | Out-Null
if (-not (Test-Path "$work\FPGA-Testing")) {
    cmd /c mklink /J "$work\FPGA-Testing" "$root\FPGA-Testing" | Out-Null
}
$names = "sc_pkg mux2 mux3 imm_gen control alu_control alu regfile instr_mem data_memory " +
         "instr_loader simd_alu_4lane vector_regfile vector_decode vector_control core stream_out chip_top"
$sources = @($names.Split(" ") | ForEach-Object { "$root\Vector_CPU\$_.sv" }) +
           "$root\FPGA-Testing\rtl\vector_pcb_tester.sv", "$root\FPGA-Testing\sim\vector_pcb_tester_tb.sv"
$glbl = Join-Path (Split-Path $Vivado) "data\verilog\src\glbl.v"
Push-Location $work
try {
    & "$Vivado\xvlog.bat" -sv @sources
    if ($LASTEXITCODE) { throw "xvlog failed; see $work\xvlog.log" }
    & "$Vivado\xvlog.bat" $glbl
    if ($LASTEXITCODE) { throw "xvlog failed on glbl.v; see $work\xvlog.log" }
    & "$Vivado\xelab.bat" vector_pcb_tester_tb glbl -L unisims_ver -s tb -timescale 1ns/1ps -debug typical
    if ($LASTEXITCODE) { throw "xelab failed; see $work\xelab.log" }
    if ($Gui) {
        & "$Vivado\xsim.bat" tb -gui
    } else {
        & "$Vivado\xsim.bat" tb -R | Select-String "PASS|FAIL|Fatal|Error|expected"
    }
} finally {
    Pop-Location
}
