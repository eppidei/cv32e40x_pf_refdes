# Creating SmartDesign "CPU_SYS_ORIG"
set sd_name {CPU_SYS_ORIG}
create_smartdesign -sd_name ${sd_name}

# Disable auto promotion of pins of type 'pad'
auto_promote_pad_pins -promote_all 0

# Create top level Scalar Ports
sd_create_scalar_port -sd_name ${sd_name} -port_name {REF_CLK_PAD_N} -port_direction {IN} -port_is_pad {1}
sd_create_scalar_port -sd_name ${sd_name} -port_name {REF_CLK_PAD_P} -port_direction {IN} -port_is_pad {1}
sd_create_scalar_port -sd_name ${sd_name} -port_name {TCK} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {TDI} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {TMS} -port_direction {IN}
sd_create_scalar_port -sd_name ${sd_name} -port_name {TRSTB} -port_direction {IN}

sd_create_scalar_port -sd_name ${sd_name} -port_name {TDO} -port_direction {OUT}



# Add COREAPB3_C0_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {COREAPB3_C0} -instance_name {COREAPB3_C0_0}



# Add COREAXI4INTERCONNECT_C0_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {COREAXI4INTERCONNECT_C0} -instance_name {COREAXI4INTERCONNECT_C0_0}



# Add COREJTAGDEBUG_C0_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {COREJTAGDEBUG_C0} -instance_name {COREJTAGDEBUG_C0_0}



# Add CORERESET_PF_C0_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {CORERESET_PF_C0} -instance_name {CORERESET_PF_C0_0}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {CORERESET_PF_C0_0:EXT_RST_N} -value {VCC}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {CORERESET_PF_C0_0:BANK_x_VDDI_STATUS} -value {VCC}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {CORERESET_PF_C0_0:BANK_y_VDDI_STATUS} -value {VCC}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {CORERESET_PF_C0_0:SS_BUSY} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {CORERESET_PF_C0_0:FF_US_RESTORE} -value {GND}



# Add cv32e40x_axi4_to_apb3_0 instance
sd_instantiate_hdl_core -sd_name ${sd_name} -hdl_core_name {cv32e40x_axi4_to_apb3} -instance_name {cv32e40x_axi4_to_apb3_0}
# Exporting Parameters of instance cv32e40x_axi4_to_apb3_0
sd_configure_core_instance -sd_name ${sd_name} -instance_name {cv32e40x_axi4_to_apb3_0} -params {\
"APB_TIMEOUT_CYCLES:1024" \
"AXI_ADDR_WIDTH:32" \
"AXI_DATA_WIDTH:32" \
"AXI_ID_WIDTH:4" \
"AXI_LOCK_WIDTH:1" }\
-validate_rules 0
sd_save_core_instance_config -sd_name ${sd_name} -instance_name {cv32e40x_axi4_to_apb3_0}
sd_update_instance -sd_name ${sd_name} -instance_name {cv32e40x_axi4_to_apb3_0}



# Add cv32e40x_fab_irq_lsram_periph_0 instance
sd_instantiate_hdl_core -sd_name ${sd_name} -hdl_core_name {cv32e40x_fab_irq_lsram_periph} -instance_name {cv32e40x_fab_irq_lsram_periph_0}



# Add cv32e40x_pf_top_0 instance
sd_instantiate_hdl_core -sd_name ${sd_name} -hdl_core_name {cv32e40x_pf_top} -instance_name {cv32e40x_pf_top_0}
# Exporting Parameters of instance cv32e40x_pf_top_0
sd_configure_core_instance -sd_name ${sd_name} -instance_name {cv32e40x_pf_top_0} -params {\
"A_EXT_SEL:0" \
"AXI_ID_WIDTH:3" \
"AXI_LOCK_WIDTH:1" \
"B_EXT_SEL:0" \
"CLIC:0" \
"CLIC_ID_WIDTH:5" \
"CLINT_PRESCALER:100" \
"CLINT_REGION_END:33619967" \
"CLINT_REGION_START:33554432" \
"DBG_NUM_TRIGGERS:1" \
"DEBUG:1" \
"DM_REGION_END:-268419073" \
"DM_REGION_START:-268435456" \
"INTERNAL_CLINT:1" \
"INTERNAL_JTAG_DM:1" \
"JTAG_IDCODE:283318547" \
"LIB:0" \
"M_EXT_SEL:1" \
"NUM_MHPMCOUNTERS:1" \
"RV32_E:0" }\
-validate_rules 0
sd_save_core_instance_config -sd_name ${sd_name} -instance_name {cv32e40x_pf_top_0}
sd_update_instance -sd_name ${sd_name} -instance_name {cv32e40x_pf_top_0}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:scan_cg_en_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:boot_addr_i} -value {10000000000000000000000000000000}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:mtvec_addr_i} -value {10000000000000000000000010000000}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:dm_halt_addr_i} -value {11110000000000000000000000000000}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:dm_exception_addr_i} -value {11110000000000000000000001000000}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:mhartid_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:mimpid_patch_i} -value {GND}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:mcycle_o}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:time_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:wu_wfe_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:clic_irq_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:clic_irq_id_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:clic_irq_level_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:clic_irq_priv_i} -value {GND}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:clic_irq_shv_i} -value {GND}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:fencei_flush_req_o}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:fencei_flush_ack_i} -value {VCC}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:debug_req_i} -value {GND}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:debug_havereset_o}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:debug_running_o}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:debug_halted_o}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:debug_pc_valid_o}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:debug_pc_o}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:jtag_tdo_oe_o}
sd_connect_pins_to_constant -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:fetch_enable_i} -value {VCC}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {cv32e40x_pf_top_0:core_sleep_o}



# Add PF_CCC_MPFS_ORIG_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {PF_CCC_MPFS_ORIG} -instance_name {PF_CCC_MPFS_ORIG_0}



# Add PF_SRAM_AHBL_AXI_C0_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {PF_SRAM_AHBL_AXI_C0} -instance_name {PF_SRAM_AHBL_AXI_C0_0}



# Add PF_XCVR_REF_CLK_C0_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {PF_XCVR_REF_CLK_C0} -instance_name {PF_XCVR_REF_CLK_C0_0}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PF_XCVR_REF_CLK_C0_0:REF_CLK}



# Add PFSOC_INIT_MONITOR_C0_0 instance
sd_instantiate_component -sd_name ${sd_name} -component_name {PFSOC_INIT_MONITOR_C0} -instance_name {PFSOC_INIT_MONITOR_C0_0}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:PCIE_INIT_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:USRAM_INIT_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:SRAM_INIT_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:XCVR_INIT_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:USRAM_INIT_FROM_SNVM_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:USRAM_INIT_FROM_UPROM_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:USRAM_INIT_FROM_SPI_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:SRAM_INIT_FROM_SNVM_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:SRAM_INIT_FROM_UPROM_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:SRAM_INIT_FROM_SPI_DONE}
sd_mark_pins_unused -sd_name ${sd_name} -pin_names {PFSOC_INIT_MONITOR_C0_0:AUTOCALIB_DONE}



# Add scalar net connections
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAXI4INTERCONNECT_C0_0:ACLK" "CORERESET_PF_C0_0:CLK" "PF_CCC_MPFS_ORIG_0:OUT0_FABCLK_0" "PF_SRAM_AHBL_AXI_C0_0:ACLK" "cv32e40x_axi4_to_apb3_0:aclk" "cv32e40x_fab_irq_lsram_periph_0:pclk" "cv32e40x_pf_top_0:clk_i" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAXI4INTERCONNECT_C0_0:ARESETN" "CORERESET_PF_C0_0:FABRIC_RESET_N" "PF_SRAM_AHBL_AXI_C0_0:ARESETN" "cv32e40x_axi4_to_apb3_0:aresetn" "cv32e40x_fab_irq_lsram_periph_0:presetn" "cv32e40x_pf_top_0:rst_ni" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TCK" "TCK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TDI" "TDI" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TDO" "TDO" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TGT_TCK_0" "cv32e40x_pf_top_0:jtag_tck_i" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TGT_TDI_0" "cv32e40x_pf_top_0:jtag_tdi_i" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TGT_TDO_0" "cv32e40x_pf_top_0:jtag_tdo_o" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TGT_TMS_0" "cv32e40x_pf_top_0:jtag_tms_i" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TGT_TRSTN_0" "cv32e40x_pf_top_0:jtag_trstn_i" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TMS" "TMS" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREJTAGDEBUG_C0_0:TRSTB" "TRSTB" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"CORERESET_PF_C0_0:FPGA_POR_N" "PFSOC_INIT_MONITOR_C0_0:FABRIC_POR_N" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"CORERESET_PF_C0_0:INIT_DONE" "PFSOC_INIT_MONITOR_C0_0:DEVICE_INIT_DONE" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"CORERESET_PF_C0_0:PLL_LOCK" "PF_CCC_MPFS_ORIG_0:PLL_LOCK_0" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"CORERESET_PF_C0_0:PLL_POWERDOWN_B" "PF_CCC_MPFS_ORIG_0:PLL_POWERDOWN_N_0" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"PF_CCC_MPFS_ORIG_0:REF_CLK_0" "PF_XCVR_REF_CLK_C0_0:FAB_REF_CLK" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"PF_XCVR_REF_CLK_C0_0:REF_CLK_PAD_N" "REF_CLK_PAD_N" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"PF_XCVR_REF_CLK_C0_0:REF_CLK_PAD_P" "REF_CLK_PAD_P" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"cv32e40x_fab_irq_lsram_periph_0:ndmreset_i" "cv32e40x_pf_top_0:ndmreset_o" }

# Add bus net connections
sd_connect_pins -sd_name ${sd_name} -pin_names {"cv32e40x_fab_irq_lsram_periph_0:cpu_irq_o" "cv32e40x_pf_top_0:irq_i" }

# Add bus interface net connections
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAPB3_C0_0:APB3mmaster" "cv32e40x_axi4_to_apb3_0:M_APB" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAPB3_C0_0:APBmslave7" "cv32e40x_fab_irq_lsram_periph_0:S_APB" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAXI4INTERCONNECT_C0_0:AXI4minitiator0" "cv32e40x_pf_top_0:M_AXI_INSTR" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAXI4INTERCONNECT_C0_0:AXI4minitiator1" "cv32e40x_pf_top_0:M_AXI_DATA" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAXI4INTERCONNECT_C0_0:AXI4mtarget0" "PF_SRAM_AHBL_AXI_C0_0:AXI4_Slave" }
sd_connect_pins -sd_name ${sd_name} -pin_names {"COREAXI4INTERCONNECT_C0_0:AXI4mtarget1" "cv32e40x_axi4_to_apb3_0:S_AXI" }

# Re-enable auto promotion of pins of type 'pad'
auto_promote_pad_pins -promote_all 1
# Save the SmartDesign 
save_smartdesign -sd_name ${sd_name}
# Generate SmartDesign "CPU_SYS_ORIG"
generate_component -component_name ${sd_name}
