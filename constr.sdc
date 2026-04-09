###########################################################################
# SDC for 8-bit 2-way SIMD ALU
#
# Assumed ports:
#   Inputs :
#       A[15:0]      -> 16-bit input operand A
#       B[15:0]      -> 16-bit input operand B
#       opcode[1:0]  -> 2-bit control selecting ALU function
#       shift_dir    -> 1-bit control for shift direction
#                       0 = shift left, 1 = shift right
#
#   Outputs:
#       Y[15:0]      -> 16-bit ALU result
#
# Total assumed inputs = 16 + 16 + 2 + 1 = 35 bits
#
# This SDC assumes the ALU block is COMBINATIONAL and does not have
# an actual clock input pin, so we use a VIRTUAL CLOCK for timing analysis.
###########################################################################


# =========================================================================
# UNIT DEFINITIONS
# =========================================================================

# set_units tells the tool what engineering units to use in this file.
# -time ns           => all time values are interpreted in nanoseconds
# -capacitance pF    => capacitance values are in picofarads
# -resistance ohm    => resistance values are in ohms
# -voltage V         => voltage values are in volts
# -current mA        => current values are in milliamps
set_units -time ns -capacitance pF -resistance ohm -voltage V -current mA


# =========================================================================
# CLOCK DEFINITION
# =========================================================================

# create_clock creates a timing reference clock.
#
# -name VCLK
#   "VCLK" is the clock name. Since this block is combinational and may not
#   have a real clock port, we use a virtual clock called VCLK.
#
# -period 10.000
#   Clock period = 10 ns
#   Frequency = 1 / 10 ns = 100 MHz
#
# If your target frequency is different:
#   20 ns  ->  50 MHz
#   10 ns  -> 100 MHz
#    5 ns  -> 200 MHz
#    2 ns  -> 500 MHz
create_clock -name VCLK -period 10.000


# set_clock_uncertainty models timing margin for clock variation.
#
# 0.20 means 0.20 ns of uncertainty is reserved.
# This accounts for things like:
# - jitter
# - skew
# - modeling margin
#
# [get_clocks VCLK] means "apply this to the clock named VCLK"
set_clock_uncertainty 0.20 [get_clocks VCLK]


# set_clock_transition models the rise/fall transition time of the clock.
#
# 0.10 means the tool assumes the clock edge transition is 0.10 ns.
# This can affect timing calculations.
#
# Again, it is applied to VCLK.
set_clock_transition 0.10 [get_clocks VCLK]


# =========================================================================
# INPUT DELAYS
# =========================================================================

# set_input_delay tells the tool when each input arrives relative to the clock.
#
# General form:
#   set_input_delay <delay_value> -clock <clock_name> <ports>
#
# Here:
#   1.00      -> input arrives 1.00 ns after the active clock edge
#   -clock VCLK -> this delay is referenced to virtual clock VCLK
#   [get_ports {A[*]}] -> apply to all bits of A bus, such as A[0]..A[15]
#
# This means the ALU does not receive its inputs instantly at time 0;
# instead, upstream logic uses 1 ns before data arrives.
set_input_delay 1.00 -clock VCLK [get_ports {A[*]}]

# Same meaning as above, but for all bits of input B.
set_input_delay 1.00 -clock VCLK [get_ports {B[*]}]

# Same meaning as above, but for the 2-bit opcode bus.
set_input_delay 1.00 -clock VCLK [get_ports {opcode[*]}]

# Same meaning as above, but for shift direction control.
set_input_delay 1.00 -clock VCLK [get_ports shift_dir]


# =========================================================================
# INPUT TRANSITION
# =========================================================================

# set_input_transition tells the tool the assumed slew (edge speed)
# of the arriving input signals.
#
# 0.10 means each input is assumed to transition in 0.10 ns.
#
# Slower input transition can worsen timing and increase delay.
# Faster transition is usually better.
set_input_transition 0.10 [get_ports {A[*]}]

# Same for B bus.
set_input_transition 0.10 [get_ports {B[*]}]

# Same for opcode bus.
set_input_transition 0.10 [get_ports {opcode[*]}]

# Same for shift_dir.
set_input_transition 0.10 [get_ports shift_dir]


# =========================================================================
# OUTPUT DELAYS
# =========================================================================

# set_output_delay tells the tool how much time is allowed after the clock
# edge before the output must be valid for downstream logic.
#
# General form:
#   set_output_delay <delay_value> -clock <clock_name> <ports>
#
# Here:
#   1.00      -> downstream logic reserves 1 ns outside this block
#   -clock VCLK -> referenced to VCLK
#   [get_ports {Y[*]}] -> apply to every bit of result bus Y
#
# This effectively gives the block a timing budget between input arrival
# and output required time.
set_output_delay 1.00 -clock VCLK [get_ports {Y[*]}]


# =========================================================================
# OUTPUT LOADS
# =========================================================================

# set_load tells the tool how much capacitance is connected to the outputs.
#
# General form:
#   set_load <capacitance_value> <ports>
#
# Here:
#   0.01 means 0.01 pF load on each output bit
#
# Larger load usually increases output delay and can affect buffering/sizing.
set_load 0.01 [get_ports {Y[*]}]


# =========================================================================
# INPUT DRIVE MODEL
# =========================================================================

# set_drive gives a simple model of how strongly the input is driven.
#
# General form:
#   set_drive <resistance_or_drive_strength> <ports>
#
# Here:
#   1 means a generic drive strength assumption.
#
# In many academic flows this is enough.
# In a more realistic ASIC flow, you may instead use set_driving_cell
# with an actual standard-cell library gate.
set_drive 1 [get_ports {A[*]}]
set_drive 1 [get_ports {B[*]}]
set_drive 1 [get_ports {opcode[*]}]
set_drive 1 [get_ports shift_dir]

# More realistic alternative:
# set_driving_cell -lib_cell INVX1 [get_ports {A[*]}]
#
# Meaning of parameters:
#   -lib_cell INVX1
#       assume the port is driven by a library inverter cell named INVX1
#   [get_ports ...]
#       the port(s) receiving that assumed driver
#
# Uncomment and adapt only if your library has that cell.


# =========================================================================
# DESIGN RULE CONSTRAINTS
# =========================================================================

# set_max_transition limits the maximum allowed slew on any net/pin in design.
#
# 0.20 means no signal transition should exceed 0.20 ns.
# [current_design] means apply to the entire design.
set_max_transition 0.20 [current_design]

# set_max_fanout limits how many loads one output/net can drive.
#
# 8 means a net should not fan out to more than 8 equivalent loads.
# Synthesis/place-and-route may buffer if fanout gets too high.
set_max_fanout 8 [current_design]

# set_max_capacitance limits the maximum capacitance seen by nets/pins.
#
# 0.05 means 0.05 pF maximum capacitance.
# This helps control loading and signal quality.
set_max_capacitance 0.05 [current_design]


# =========================================================================
# OPTIONAL: FALSE PATHS / MULTICYCLE PATHS
# =========================================================================

# None are added here.
#
# You would only use these if some paths should not be timed normally.
#
# Examples:
#
# set_false_path -from [get_ports test_mode]
#   -> ignore timing paths starting from test_mode
#
# set_multicycle_path 2 -setup -from [...] -to [...]
#   -> allow 2 clock cycles for a setup path
#
# For a simple ALU block, usually you do NOT need these.


###########################################################################
# END OF FILE
###########################################################################