# Exporting core cv32e40x_fab_irq_lsram_periph to TCL
# Exporting Create HDL core command for module cv32e40x_fab_irq_lsram_periph
create_hdl_core -file "$::env(SOC_SRC_ROOT)/hdl/cv32e40x_fab_irq_lsram_periph.v" -module {cv32e40x_fab_irq_lsram_periph} -library {work} -package {}
# Exporting BIF information of HDL core command for module cv32e40x_fab_irq_lsram_periph
hdl_core_add_bif -hdl_core_name {cv32e40x_fab_irq_lsram_periph} -bif_definition {APB:AMBA:AMBA2:slave} -bif_name {S_APB} -signal_map {\
"PADDR:s_apb_paddr" \
"PSELx:s_apb_psel" \
"PENABLE:s_apb_penable" \
"PWRITE:s_apb_pwrite" \
"PRDATA:s_apb_prdata" \
"PWDATA:s_apb_pwdata" \
"PREADY:s_apb_pready" \
"PSLVERR:s_apb_pslverr" }
