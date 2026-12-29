#This Tcl file sources other Tcl files to build the design(on which recursive export is run) in a bottom-up fashion

#Sourcing the Tcl file in which all the HDL source files used in the design are imported or linked
source hdl_source.tcl
build_design_hierarchy

#Sourcing the Tcl files in which HDL+ core definitions are created for HDL modules
source components/cv32e40x_axi4_to_apb3.tcl 
source components/cv32e40x_fab_irq_lsram_periph.tcl 
source components/cv32e40x_pf_top.tcl 
build_design_hierarchy

#Sourcing the Tcl files for creating individual components under the top level
source components/COREAPB3_C0.tcl 
source components/COREAXI4INTERCONNECT_C0.tcl 
source components/COREJTAGDEBUG_C0.tcl 
source components/CORERESET_PF_C0.tcl 
source components/PFSOC_INIT_MONITOR_C0.tcl 
source components/PF_CCC_MPFS_FAST.tcl 
source components/PF_SRAM_AHBL_AXI_C0.tcl 
source components/PF_XCVR_REF_CLK_C0.tcl 
source components/CPU_SYS_OPTIMIZED.tcl 
build_design_hierarchy
