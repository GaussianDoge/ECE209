###########################################################################
# SDC for 16-bit SIMD ALU (2-way 8-bit lanes)
#
# RTL ports:
#   Inputs :
#       a[15:0]       -> 16-bit packed input operand a
#                        lane 0 = a[7:0], lane 1 = a[15:8]
#       b[15:0]       -> 16-bit packed input operand b
#                        lane 0 = b[7:0], lane 1 = b[15:8]
#       alu_sel[1:0]  -> 2-bit ALU operation select shared by both lanes
#
#   Outputs:
#       result[15:0]  -> 16-bit packed SIMD ALU result
#                        lane 0 = result[7:0], lane 1 = result[15:8]
#
# Notes:
#   - Each 8-bit lane performs the same ALU operation in parallel
#   - ADD   : result = a + b      (per 8-bit lane)
#   - AND   : result = a & b      (per 8-bit lane)
#   - OR    : result = a | b      (per 8-bit lane)
#   - SHIFT : result = a >> b[2:0] (per 8-bit lane)
#
# This SDC assumes the SIMD ALU block is combinational and does not have
# a real clock input pin, so a virtual clock is used for timing analysis.
###########################################################################


# =========================================================================
# UNIT DEFINITIONS
# =========================================================================

# set_units tells the tool what engineering units to use in this file.
# -time ns           => time values are in nanoseconds
# -capacitance pF    => capacitance values are in picofarads
# -resistance ohm    => resistance values are in ohms
# -voltage V         => voltage values are in volts
# -current mA        => current values are in milliamps
set_units -time ns -capacitance pF -resistance ohm -voltage V -current mA


# =========================================================================
# CLOCK DEFINITION
# =========================================================================

# create_clock creates a virtual timing reference clock.
#
# -name VCLK
#   Name of the virtual clock
#
# -period 10.000
#   Clock period = 10 ns = 100 MHz
create_clock -name VCLK -period 10.000


# set_clock_uncertainty adds timing margin for non-ideal clock behavior
# such as skew, jitter, and modeling margin.
#
# 0.20 means reserve 0.20 ns of uncertainty on VCLK.
set_clock_uncertainty 0.20 [get_clocks VCLK]


# set_clock_transition defines the assumed rise/fall time of the clock.
#
# 0.10 means the virtual clock transition is 0.10 ns.
set_clock_transition 0.10 [get_clocks VCLK]


# =========================================================================
# INPUT DELAYS
# =========================================================================

# set_input_delay tells the tool when each primary input arrives relative
# to the reference clock.
#
# 1.00 means inputs are assumed to arrive 1.00 ns after the active edge
# of VCLK.

# Apply to all bits of a[15:0]
set_input_delay 1.00 -clock VCLK [get_ports {a[*]}]

# Apply to all bits of b[15:0]
set_input_delay 1.00 -clock VCLK [get_ports {b[*]}]

# Apply to both bits of alu_sel[1:0]
set_input_delay 1.00 -clock VCLK [get_ports {alu_sel[*]}]


# =========================================================================
# INPUT TRANSITION
# =========================================================================

# set_input_transition tells the tool the assumed slew of incoming signals.
#
# 0.10 means each input transition is assumed to take 0.10 ns.
set_input_transition 0.10 [get_ports {a[*]}]
set_input_transition 0.10 [get_ports {b[*]}]
set_input_transition 0.10 [get_ports {alu_sel[*]}]


# =========================================================================
# OUTPUT DELAYS
# =========================================================================

# set_output_delay tells the tool how much time is reserved outside this
# block for downstream logic.
#
# 1.00 means the output must be ready with 1.00 ns reserved relative to VCLK.
set_output_delay 1.00 -clock VCLK [get_ports {result[*]}]


# =========================================================================
# OUTPUT LOADS
# =========================================================================

# set_load defines the capacitance driven by each output bit.
#
# 0.01 means each output bit is assumed to drive 0.01 pF.
set_load 0.01 [get_ports {result[*]}]


# =========================================================================
# INPUT DRIVE MODEL
# =========================================================================

# set_drive gives a simple generic model for how strongly each input is driven.
#
# 1 is a simple default drive assumption often used in academic flows.
set_drive 1 [get_ports {a[*]}]
set_drive 1 [get_ports {b[*]}]
set_drive 1 [get_ports {alu_sel[*]}]


# =========================================================================
# DESIGN RULE CONSTRAINTS
# =========================================================================

# set_max_transition limits maximum signal slew in the design.
#
# 0.20 means no signal transition should exceed 0.20 ns.
set_max_transition 0.20 [current_design]

# set_max_fanout limits the number of loads driven by a net.
#
# 8 means maximum fanout of 8.
set_max_fanout 8 [current_design]

# set_max_capacitance limits the maximum capacitance on nets/pins.
#
# 0.05 means maximum capacitance of 0.05 pF.
set_max_capacitance 0.05 [current_design]


# =========================================================================
# OPTIONAL PATH EXCEPTIONS
# =========================================================================

# None are added here.
# For this simple combinational SIMD ALU, false paths and multicycle paths
# are typically not needed.

###########################################################################
# END OF FILE
###########################################################################