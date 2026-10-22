# Proposed cable assignment for Group_25_v3.zip; see README wiring table.
# These are FPGA directions: instruction/control = OUT, stream = IN.
# Verify chip output voltage / external up-translation before connection.

# Pmod JA[0:7], physical pins 1,2,3,4,7,8,9,10: instruction byte bits 0..7.
set_property -dict {PACKAGE_PIN Y18 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[0]}]
set_property -dict {PACKAGE_PIN Y19 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[1]}]
set_property -dict {PACKAGE_PIN Y16 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[2]}]
set_property -dict {PACKAGE_PIN Y17 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[3]}]
set_property -dict {PACKAGE_PIN U18 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[4]}]
set_property -dict {PACKAGE_PIN U19 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[5]}]
set_property -dict {PACKAGE_PIN W18 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[6]}]
set_property -dict {PACKAGE_PIN W19 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[7]}]

# Pmod JB[0:7], same physical pin order: returned stream bits 0..7.
set_property -dict {PACKAGE_PIN W14 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[0]}]
set_property -dict {PACKAGE_PIN Y14 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[1]}]
set_property -dict {PACKAGE_PIN T11 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[2]}]
set_property -dict {PACKAGE_PIN T10 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[3]}]
set_property -dict {PACKAGE_PIN V16 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[4]}]
set_property -dict {PACKAGE_PIN W16 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[5]}]
set_property -dict {PACKAGE_PIN V12 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[6]}]
set_property -dict {PACKAGE_PIN W13 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[7]}]

# Arduino D0..D6.
set_property -dict {PACKAGE_PIN T14 IOSTANDARD LVCMOS33} [get_ports pcb_instr_byte_valid]
set_property -dict {PACKAGE_PIN U12 IOSTANDARD LVCMOS33} [get_ports pcb_rst]
set_property -dict {PACKAGE_PIN U13 IOSTANDARD LVCMOS33} [get_ports pcb_clk]
set_property -dict {PACKAGE_PIN V13 IOSTANDARD LVCMOS33} [get_ports pcb_load_mode]
set_property -dict {PACKAGE_PIN V15 IOSTANDARD LVCMOS33} [get_ports pcb_cpu_en]
set_property -dict {PACKAGE_PIN T15 IOSTANDARD LVCMOS33} [get_ports pcb_debug_stream_mode]
set_property -dict {PACKAGE_PIN R16 IOSTANDARD LVCMOS33} [get_ports pcb_stream_valid_out]

# Moderate drive, slow edges for initial cable bring-up.
set_property DRIVE 8 [get_ports {pcb_instr_byte_in[*] pcb_instr_byte_valid pcb_rst pcb_clk pcb_load_mode pcb_cpu_en pcb_debug_stream_mode}]
set_property SLEW SLOW [get_ports {pcb_instr_byte_in[*] pcb_instr_byte_valid pcb_rst pcb_clk pcb_load_mode pcb_cpu_en pcb_debug_stream_mode}]

# The processing system supplies the 100 MHz fabric clock; its IP supplies
# the clock constraints. pcb_clk is a registered output, never a fabric clock.
# External timing is NOT signoff-constrained here: chip I/O specs, cable delay,
# divider slew, and any return-path translator delay must first be established.
# The tester samples the synchronized return bus at a scheduled aperture.
# Do not claim board timing closure from an internally passing timing report.
