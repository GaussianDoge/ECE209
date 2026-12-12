# Proposed cable assignment for Group_25_v3.zip; see README wiring table.
# All signals use the Raspberry Pi 40-pin header; leave Pmod JA unconnected
# (it shares Pi pins 3, 5, 7, 26, 27, 28, 29, 31).
# These are FPGA directions: instruction/control = OUT, stream = IN.
# Verify chip output voltage / external up-translation before connection.

# Pi even row, pins 8,10,12,16,18,22,24,26: instruction byte bits 0..7.
set_property -dict {PACKAGE_PIN V6  IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[0]}]
set_property -dict {PACKAGE_PIN Y6  IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[1]}]
set_property -dict {PACKAGE_PIN C20 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[2]}]
set_property -dict {PACKAGE_PIN W6  IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[3]}]
set_property -dict {PACKAGE_PIN Y7  IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[4]}]
set_property -dict {PACKAGE_PIN F20 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[5]}]
set_property -dict {PACKAGE_PIN F19 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[6]}]
set_property -dict {PACKAGE_PIN U19 IOSTANDARD LVCMOS33} [get_ports {pcb_instr_byte_in[7]}]

# instr_byte_valid follows instr_byte_in[7]; control runs debug_stream_mode,
# cpu_en, load_mode, clk, rst; the return bus runs stream_valid_out, then
# stream_data_out[7..0].
# Pi even row, pin 28: instr_byte_valid (board pull-up; harmless pre-config,
# since load_mode and clk are divider-pulled low).
set_property -dict {PACKAGE_PIN Y17 IOSTANDARD LVCMOS33} [get_ports pcb_instr_byte_valid]

# Pi even row, pins 32,36,38,40, then odd pin 37: control.
set_property -dict {PACKAGE_PIN B20 IOSTANDARD LVCMOS33} [get_ports pcb_debug_stream_mode]
set_property -dict {PACKAGE_PIN B19 IOSTANDARD LVCMOS33} [get_ports pcb_cpu_en]
set_property -dict {PACKAGE_PIN A20 IOSTANDARD LVCMOS33} [get_ports pcb_load_mode]
set_property -dict {PACKAGE_PIN Y9  IOSTANDARD LVCMOS33} [get_ports pcb_clk]
set_property -dict {PACKAGE_PIN W9  IOSTANDARD LVCMOS33} [get_ports pcb_rst]

# Pi odd row, pins 35,33,31,29,23,21,19,15,11: stream valid, then returned
# stream bits 7..0. Pulled-up pins 3, 5, 27 are deliberately not used as
# inputs. Pin 13 (GPIO27) is absent from the master XDC, so it is left unused.
set_property -dict {PACKAGE_PIN Y8  IOSTANDARD LVCMOS33} [get_ports pcb_stream_valid_out]
set_property -dict {PACKAGE_PIN W8  IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[7]}]
set_property -dict {PACKAGE_PIN U18 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[6]}]
set_property -dict {PACKAGE_PIN Y19 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[5]}]
set_property -dict {PACKAGE_PIN W10 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[4]}]
set_property -dict {PACKAGE_PIN V10 IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[3]}]
set_property -dict {PACKAGE_PIN V8  IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[2]}]
set_property -dict {PACKAGE_PIN U8  IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[1]}]
set_property -dict {PACKAGE_PIN U7  IOSTANDARD LVCMOS33} [get_ports {pcb_stream_data_out[0]}]

# Moderate drive, slow edges for initial cable bring-up.
# Weak pull-downs: an undriven (dead/unsoldered) chip output reads 0, not noise.
set_property PULLDOWN TRUE [get_ports {pcb_stream_data_out[*] pcb_stream_valid_out}]
set_property DRIVE 8 [get_ports {pcb_instr_byte_in[*] pcb_instr_byte_valid pcb_rst pcb_clk pcb_load_mode pcb_cpu_en pcb_debug_stream_mode}]
set_property SLEW SLOW [get_ports {pcb_instr_byte_in[*] pcb_instr_byte_valid pcb_rst pcb_clk pcb_load_mode pcb_cpu_en pcb_debug_stream_mode}]

# The processing system supplies the 100 MHz fabric clock; its IP supplies
# the clock constraints. pcb_clk is a registered output, never a fabric clock.
# External timing is NOT signoff-constrained here: chip I/O specs, cable delay,
# divider slew, and any return-path translator delay must first be established.
# The tester samples the synchronized return bus at a scheduled aperture.
# Do not claim board timing closure from an internally passing timing report.
