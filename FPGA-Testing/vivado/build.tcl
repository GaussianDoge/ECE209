# vivado -mode batch -source FPGA-Testing/vivado/build.tcl
# Requires installed TUL PYNQ-Z2 board files and Zynq-7000 device support.
set root [file normalize [file join [file dirname [info script]] ..]]
set build [file join $root build]
create_project vector_pcb_tester $build -part xc7z020clg400-1 -force
set boards [get_board_parts -quiet *pynq-z2*]
if {[llength $boards] == 0} {
    error "Install the TUL PYNQ-Z2 Vivado board files, then rerun this script."
}
set_property board_part [lindex [lsort $boards] end] [current_project]
add_files [list [file join $root rtl vector_pcb_tester.sv]]
add_files -fileset constrs_1 [list [file join $root constraints vector_pcb_tester.xdc]]
create_bd_design design_1
set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:* processing_system7_0]
apply_bd_automation -rule xilinx.com:bd_rule:processing_system7 \
    -config {make_external "FIXED_IO, DDR" apply_board_preset "1"} $ps
set_property -dict [list CONFIG.PCW_USE_M_AXI_GP0 {1} \
    CONFIG.PCW_EN_CLK0_PORT {1} CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100.000000}] $ps
set gpio [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_gpio:* axi_gpio_0]
set_property -dict [list CONFIG.C_IS_DUAL {1} CONFIG.C_GPIO_WIDTH {32} \
    CONFIG.C_GPIO2_WIDTH {32} CONFIG.C_ALL_OUTPUTS {1} CONFIG.C_ALL_INPUTS_2 {1}] $gpio
set interconnect [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:* axi_smc]
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {1}] $interconnect
connect_bd_intf_net [get_bd_intf_pins processing_system7_0/M_AXI_GP0] [get_bd_intf_pins axi_smc/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_smc/M00_AXI] [get_bd_intf_pins axi_gpio_0/S_AXI]
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:* rst_100m]
set_property CONFIG.C_EXT_RESET_HIGH {0} $rst
set one [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:* const_one]
set_property CONFIG.CONST_VAL {1} $one
set zero [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:* const_zero]
set_property CONFIG.CONST_VAL {0} $zero
# aux_reset_in is active-low here (C_AUX_RESET_HIGH=0): tie high to deassert.
# mb_debug_sys_rst is active-high: tie low.
set_property CONFIG.C_AUX_RESET_HIGH {0} $rst
connect_bd_net [get_bd_pins const_one/dout] [get_bd_pins rst_100m/dcm_locked] [get_bd_pins rst_100m/aux_reset_in]
connect_bd_net [get_bd_pins const_zero/dout] [get_bd_pins rst_100m/mb_debug_sys_rst]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_RESET0_N] [get_bd_pins rst_100m/ext_reset_in]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] \
    [get_bd_pins processing_system7_0/M_AXI_GP0_ACLK] [get_bd_pins axi_smc/aclk] \
    [get_bd_pins axi_gpio_0/s_axi_aclk] [get_bd_pins rst_100m/slowest_sync_clk]
connect_bd_net [get_bd_pins rst_100m/peripheral_aresetn] \
    [get_bd_pins axi_gpio_0/s_axi_aresetn] [get_bd_pins axi_smc/aresetn]
set tester [create_bd_cell -type module -reference vector_pcb_tester tester]
connect_bd_net [get_bd_pins processing_system7_0/FCLK_CLK0] [get_bd_pins tester/clk]
# The GPIO and tester share the same synchronized peripheral reset.
connect_bd_net [get_bd_pins axi_gpio_0/s_axi_aresetn] [get_bd_pins tester/resetn]
connect_bd_net [get_bd_pins axi_gpio_0/gpio_io_o] [get_bd_pins tester/host_cmd]
connect_bd_net [get_bd_pins axi_gpio_0/gpio2_io_i] [get_bd_pins tester/host_status]
foreach name {pcb_clk pcb_rst pcb_load_mode pcb_cpu_en pcb_debug_stream_mode pcb_instr_byte_valid} {
    connect_bd_net [create_bd_port -dir O $name] [get_bd_pins tester/$name]
}
connect_bd_net [create_bd_port -dir O -from 7 -to 0 pcb_instr_byte_in] [get_bd_pins tester/pcb_instr_byte_in]
connect_bd_net [create_bd_port -dir I -from 7 -to 0 pcb_stream_data_out] [get_bd_pins tester/pcb_stream_data_out]
connect_bd_net [create_bd_port -dir I pcb_stream_valid_out] [get_bd_pins tester/pcb_stream_valid_out]
assign_bd_address
validate_bd_design
save_bd_design
set bd [get_files design_1.bd]
generate_target all $bd
add_files [list [make_wrapper -files $bd -top]]
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} {error "Implementation failed; inspect Vivado run logs."}
file mkdir [file join $root overlay]
file copy -force [file join $build vector_pcb_tester.runs impl_1 design_1_wrapper.bit] [file join $root overlay vector_pcb_tester.bit]
set handoffs [concat \
    [glob -nocomplain [file join $build vector_pcb_tester.gen sources_1 bd design_1 hw_handoff design_1.hwh]] \
    [glob -nocomplain [file join $build vector_pcb_tester.srcs sources_1 bd design_1 hw_handoff design_1.hwh]]]
if {[llength $handoffs] == 0} {error "No generated HWH found; inspect the block design output products."}
file copy -force [lindex $handoffs 0] [file join $root overlay vector_pcb_tester.hwh]
# JTAG runner (no SD card) initializes the PS with this script.
set ps7_inits [glob -nocomplain [file join $build vector_pcb_tester.gen sources_1 bd design_1 ip design_1_processing_system7_0_0 ps7_init.tcl]]
if {[llength $ps7_inits] == 0} {error "No generated ps7_init.tcl found; inspect the PS7 output products."}
file copy -force [lindex $ps7_inits 0] [file join $root overlay ps7_init.tcl]
puts "Overlay: [file join $root overlay vector_pcb_tester.bit]"
