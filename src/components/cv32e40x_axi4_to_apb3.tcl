# Exporting core cv32e40x_axi4_to_apb3 to TCL
# Exporting Create HDL core command for module cv32e40x_axi4_to_apb3
create_hdl_core -file "$::env(SOC_SRC_ROOT)/hdl/cv32e40x_axi4_to_apb3.v" -module {cv32e40x_axi4_to_apb3} -library {work} -package {}
# Exporting BIF information of HDL core command for module cv32e40x_axi4_to_apb3
hdl_core_add_bif -hdl_core_name {cv32e40x_axi4_to_apb3} -bif_definition {AXI4:AMBA:AMBA4:slave} -bif_name {S_AXI} -signal_map {\
"AWID:s_axi_awid" \
"AWADDR:s_axi_awaddr" \
"AWLEN:s_axi_awlen" \
"AWSIZE:s_axi_awsize" \
"AWBURST:s_axi_awburst" \
"AWLOCK:s_axi_awlock" \
"AWCACHE:s_axi_awcache" \
"AWPROT:s_axi_awprot" \
"AWQOS:s_axi_awqos" \
"AWREGION:s_axi_awregion" \
"AWVALID:s_axi_awvalid" \
"AWREADY:s_axi_awready" \
"WDATA:s_axi_wdata" \
"WSTRB:s_axi_wstrb" \
"WLAST:s_axi_wlast" \
"WVALID:s_axi_wvalid" \
"WREADY:s_axi_wready" \
"BID:s_axi_bid" \
"BRESP:s_axi_bresp" \
"BVALID:s_axi_bvalid" \
"BREADY:s_axi_bready" \
"ARID:s_axi_arid" \
"ARADDR:s_axi_araddr" \
"ARLEN:s_axi_arlen" \
"ARSIZE:s_axi_arsize" \
"ARBURST:s_axi_arburst" \
"ARLOCK:s_axi_arlock" \
"ARCACHE:s_axi_arcache" \
"ARPROT:s_axi_arprot" \
"ARQOS:s_axi_arqos" \
"ARREGION:s_axi_arregion" \
"ARVALID:s_axi_arvalid" \
"ARREADY:s_axi_arready" \
"RID:s_axi_rid" \
"RDATA:s_axi_rdata" \
"RRESP:s_axi_rresp" \
"RLAST:s_axi_rlast" \
"RVALID:s_axi_rvalid" \
"RREADY:s_axi_rready" }
hdl_core_add_bif -hdl_core_name {cv32e40x_axi4_to_apb3} -bif_definition {APB:AMBA:AMBA2:master} -bif_name {M_APB} -signal_map {\
"PADDR:m_apb_paddr" \
"PSELx:m_apb_psel" \
"PENABLE:m_apb_penable" \
"PWRITE:m_apb_pwrite" \
"PRDATA:m_apb_prdata" \
"PWDATA:m_apb_pwdata" \
"PREADY:m_apb_pready" \
"PSLVERR:m_apb_pslverr" }
