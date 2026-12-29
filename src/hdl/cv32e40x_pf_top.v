// Pure Verilog-2001 SmartDesign HDL+ Core Top Wrapper for CV32E40X on PolarFire.
//
// Using IEEE 1364-2001 ports and parameters on this outer shell guarantees 100%
// compatibility with Microchip Libero SoC's "Create Core from HDL" (HDL+ Core)
// and SmartDesign AXI4 BIF packaging tools.
//
// Bus Interfaces (auto-mapped by import_cv32e40x_libero.tcl):
//   - M_AXI_INSTR : AMBA AXI4 Master (Instruction Fetch)
//   - M_AXI_DATA  : AMBA AXI4 Master (Data Load/Store)
//
// Debug Modes (controlled by parameter INTERNAL_JTAG_DM):
//   - INTERNAL_JTAG_DM = 1 (default): Connects jtag_tck_i / jtag_tms_i /
//     jtag_tdi_i / jtag_tdo_o / jtag_trstn_i directly to Microchip's
//     CoreJTAGDebug IP (TGT_TCK_0, TGT_TMS_0, TGT_TDI_0, TGT_TDO_0, TGT_TRSTB_0)
//     using the built-in RISC-V v0.13 DTM + Debug Module.
//   - INTERNAL_JTAG_DM = 0: Bypasses internal JTAG DTM/DM and uses the raw
//     hart debug ports (debug_req_i, dm_halt_addr_i, dm_exception_addr_i,
//     debug_halted_o, debug_running_o, debug_havereset_o) directly.

module cv32e40x_pf_top #(
  parameter integer      LIB               = 0,
  parameter integer      RV32_E            = 0,            // 0: RV32I, 1: RV32E
  parameter integer      A_EXT_SEL         = 0,            // 0: A_NONE, 1: ZALRSC, 2: A
  parameter integer      B_EXT_SEL         = 0,            // 0: B_NONE, 1: ZBA_ZBB, 2: ZBA_ZBB_ZBS, 3: ZBA_ZBB_ZBC_ZBS
  parameter integer      M_EXT_SEL         = 1,            // 0: M_NONE, 1: M, 2: ZMMUL
  parameter integer      DEBUG             = 1,            // 1: Enable Debug support
  parameter integer      INTERNAL_JTAG_DM  = 1,            // 1: Built-in JTAG DTM+DM for CoreJTAGDebug, 0: Raw DM pins
  parameter [31:0]       JTAG_IDCODE       = 32'h10E31913, // JTAG IDCODE when INTERNAL_JTAG_DM = 1
  parameter [31:0]       DM_REGION_START    = 32'hF0000000, // Must be 4KB-aligned when INTERNAL_JTAG_DM = 1
  parameter [31:0]       DM_REGION_END      = 32'hF0003FFF,
  parameter integer      DBG_NUM_TRIGGERS   = 1,
  parameter integer      INTERNAL_CLINT     = 1,            // 1: Built-in Mi-V/RISC-V CLINT at 0x02000000, 0: External timer
  parameter [31:0]       CLINT_REGION_START = 32'h02000000,
  parameter [31:0]       CLINT_REGION_END   = 32'h0200FFFF,
  parameter [31:0]       CLINT_PRESCALER    = 32'd100,
  parameter integer      CLIC               = 0,
  parameter integer      CLIC_ID_WIDTH     = 5,
  parameter integer      NUM_MHPMCOUNTERS  = 1,
  parameter integer      AXI_ID_WIDTH      = 1,
  parameter integer      AXI_LOCK_WIDTH    = 1
) (
  // Clock and Reset (shared with M_AXI_INSTR and M_AXI_DATA)
  input  wire                      clk_i,
  input  wire                      rst_ni,
  input  wire                      scan_cg_en_i,

  // Static Configuration
  input  wire [31:0]               boot_addr_i,
  input  wire [31:0]               mtvec_addr_i,
  input  wire [31:0]               dm_halt_addr_i,
  input  wire [31:0]               dm_exception_addr_i,
  input  wire [31:0]               mhartid_i,
  input  wire [ 3:0]               mimpid_patch_i,

  // ===========================================================================
  // M_AXI_INSTR : AMBA AXI4 Master Interface (Instruction Fetch)
  // ===========================================================================
  output wire [AXI_ID_WIDTH-1:0]   m_axi_instr_awid,
  output wire [31:0]               m_axi_instr_awaddr,
  output wire [ 7:0]               m_axi_instr_awlen,
  output wire [ 2:0]               m_axi_instr_awsize,
  output wire [ 1:0]               m_axi_instr_awburst,
  output wire [AXI_LOCK_WIDTH-1:0] m_axi_instr_awlock,
  output wire [ 3:0]               m_axi_instr_awcache,
  output wire [ 2:0]               m_axi_instr_awprot,
  output wire [ 3:0]               m_axi_instr_awqos,
  output wire [ 3:0]               m_axi_instr_awregion,
  output wire                      m_axi_instr_awvalid,
  input  wire                      m_axi_instr_awready,

  output wire [31:0]               m_axi_instr_wdata,
  output wire [ 3:0]               m_axi_instr_wstrb,
  output wire                      m_axi_instr_wlast,
  output wire                      m_axi_instr_wvalid,
  input  wire                      m_axi_instr_wready,

  input  wire [AXI_ID_WIDTH-1:0]   m_axi_instr_bid,
  input  wire [ 1:0]               m_axi_instr_bresp,
  input  wire                      m_axi_instr_bvalid,
  output wire                      m_axi_instr_bready,

  output wire [AXI_ID_WIDTH-1:0]   m_axi_instr_arid,
  output wire [31:0]               m_axi_instr_araddr,
  output wire [ 7:0]               m_axi_instr_arlen,
  output wire [ 2:0]               m_axi_instr_arsize,
  output wire [ 1:0]               m_axi_instr_arburst,
  output wire [AXI_LOCK_WIDTH-1:0] m_axi_instr_arlock,
  output wire [ 3:0]               m_axi_instr_arcache,
  output wire [ 2:0]               m_axi_instr_arprot,
  output wire [ 3:0]               m_axi_instr_arqos,
  output wire [ 3:0]               m_axi_instr_arregion,
  output wire                      m_axi_instr_arvalid,
  input  wire                      m_axi_instr_arready,

  input  wire [AXI_ID_WIDTH-1:0]   m_axi_instr_rid,
  input  wire [31:0]               m_axi_instr_rdata,
  input  wire [ 1:0]               m_axi_instr_rresp,
  input  wire                      m_axi_instr_rlast,
  input  wire                      m_axi_instr_rvalid,
  output wire                      m_axi_instr_rready,

  // ===========================================================================
  // M_AXI_DATA : AMBA AXI4 Master Interface (Data Load / Store)
  // ===========================================================================
  output wire [AXI_ID_WIDTH-1:0]   m_axi_data_awid,
  output wire [31:0]               m_axi_data_awaddr,
  output wire [ 7:0]               m_axi_data_awlen,
  output wire [ 2:0]               m_axi_data_awsize,
  output wire [ 1:0]               m_axi_data_awburst,
  output wire [AXI_LOCK_WIDTH-1:0] m_axi_data_awlock,
  output wire [ 3:0]               m_axi_data_awcache,
  output wire [ 2:0]               m_axi_data_awprot,
  output wire [ 3:0]               m_axi_data_awqos,
  output wire [ 3:0]               m_axi_data_awregion,
  output wire                      m_axi_data_awvalid,
  input  wire                      m_axi_data_awready,

  output wire [31:0]               m_axi_data_wdata,
  output wire [ 3:0]               m_axi_data_wstrb,
  output wire                      m_axi_data_wlast,
  output wire                      m_axi_data_wvalid,
  input  wire                      m_axi_data_wready,

  input  wire [AXI_ID_WIDTH-1:0]   m_axi_data_bid,
  input  wire [ 1:0]               m_axi_data_bresp,
  input  wire                      m_axi_data_bvalid,
  output wire                      m_axi_data_bready,

  output wire [AXI_ID_WIDTH-1:0]   m_axi_data_arid,
  output wire [31:0]               m_axi_data_araddr,
  output wire [ 7:0]               m_axi_data_arlen,
  output wire [ 2:0]               m_axi_data_arsize,
  output wire [ 1:0]               m_axi_data_arburst,
  output wire [AXI_LOCK_WIDTH-1:0] m_axi_data_arlock,
  output wire [ 3:0]               m_axi_data_arcache,
  output wire [ 2:0]               m_axi_data_arprot,
  output wire [ 3:0]               m_axi_data_arqos,
  output wire [ 3:0]               m_axi_data_arregion,
  output wire                      m_axi_data_arvalid,
  input  wire                      m_axi_data_arready,

  input  wire [AXI_ID_WIDTH-1:0]   m_axi_data_rid,
  input  wire [31:0]               m_axi_data_rdata,
  input  wire [ 1:0]               m_axi_data_rresp,
  input  wire                      m_axi_data_rlast,
  input  wire                      m_axi_data_rvalid,
  output wire                      m_axi_data_rready,

  // Cycle Count & Timer
  output wire [63:0]               mcycle_o,
  input  wire [63:0]               time_i,

  // Interrupts & Event Wakeup
  input  wire [31:0]               irq_i,
  input  wire                      wu_wfe_i,

  // CLIC Interrupt Interface
  input  wire                      clic_irq_i,
  input  wire [CLIC_ID_WIDTH-1:0]  clic_irq_id_i,
  input  wire [ 7:0]               clic_irq_level_i,
  input  wire [ 1:0]               clic_irq_priv_i,
  input  wire                      clic_irq_shv_i,

  // Fence.i Flush Handshake (tie fencei_flush_ack_i = 1'b1 if no external I-cache)
  output wire                      fencei_flush_req_o,
  input  wire                      fencei_flush_ack_i,

  // Raw Hart Debug Ports (exposed as-is; direct control when INTERNAL_JTAG_DM = 0)
  input  wire                      debug_req_i,
  output wire                      debug_havereset_o,
  output wire                      debug_running_o,
  output wire                      debug_halted_o,
  output wire                      debug_pc_valid_o,
  output wire [31:0]               debug_pc_o,

  // Microchip CoreJTAGDebug Target Pins (connect to TGT_TCK_0/TMS_0/TDI_0/TDO_0/TRSTB_0)
  input  wire                      jtag_tck_i,
  input  wire                      jtag_tms_i,
  input  wire                      jtag_tdi_i,
  output wire                      jtag_tdo_o,
  output wire                      jtag_tdo_oe_o,
  input  wire                      jtag_trstn_i,
  output wire                      ndmreset_o,

  // CPU Control
  input  wire                      fetch_enable_i,
  output wire                      core_sleep_o
);

  cv32e40x_pf_subsys #(
    .LIB               ( LIB                        ),
    .RV32_E            ( RV32_E ? 1'b1 : 1'b0       ),
    .A_EXT_SEL         ( A_EXT_SEL                  ),
    .B_EXT_SEL         ( B_EXT_SEL                  ),
    .M_EXT_SEL         ( M_EXT_SEL                  ),
    .DEBUG             ( DEBUG ? 1'b1 : 1'b0        ),
    .INTERNAL_JTAG_DM  ( INTERNAL_JTAG_DM ? 1'b1 : 1'b0 ),
    .JTAG_IDCODE       ( JTAG_IDCODE                ),
    .DM_REGION_START    ( DM_REGION_START                ),
    .DM_REGION_END      ( DM_REGION_END                  ),
    .DBG_NUM_TRIGGERS   ( DBG_NUM_TRIGGERS               ),
    .INTERNAL_CLINT     ( INTERNAL_CLINT ? 1'b1 : 1'b0   ),
    .CLINT_REGION_START ( CLINT_REGION_START             ),
    .CLINT_REGION_END   ( CLINT_REGION_END               ),
    .CLINT_PRESCALER    ( CLINT_PRESCALER                ),
    .CLIC               ( CLIC ? 1'b1 : 1'b0             ),
    .CLIC_ID_WIDTH     ( CLIC_ID_WIDTH              ),
    .NUM_MHPMCOUNTERS  ( NUM_MHPMCOUNTERS           ),
    .AXI_ID_WIDTH      ( AXI_ID_WIDTH               ),
    .AXI_LOCK_WIDTH    ( AXI_LOCK_WIDTH             )
  ) u_subsys (
    .clk_i                  ( clk_i                ),
    .rst_ni                 ( rst_ni               ),
    .scan_cg_en_i           ( scan_cg_en_i         ),

    .boot_addr_i            ( boot_addr_i          ),
    .dm_exception_addr_i    ( dm_exception_addr_i  ),
    .dm_halt_addr_i         ( dm_halt_addr_i       ),
    .mhartid_i              ( mhartid_i            ),
    .mimpid_patch_i         ( mimpid_patch_i       ),
    .mtvec_addr_i           ( mtvec_addr_i         ),

    .m_axi_instr_awid_o     ( m_axi_instr_awid     ),
    .m_axi_instr_awaddr_o   ( m_axi_instr_awaddr   ),
    .m_axi_instr_awlen_o    ( m_axi_instr_awlen    ),
    .m_axi_instr_awsize_o   ( m_axi_instr_awsize   ),
    .m_axi_instr_awburst_o  ( m_axi_instr_awburst  ),
    .m_axi_instr_awlock_o   ( m_axi_instr_awlock   ),
    .m_axi_instr_awcache_o  ( m_axi_instr_awcache  ),
    .m_axi_instr_awprot_o   ( m_axi_instr_awprot   ),
    .m_axi_instr_awqos_o    ( m_axi_instr_awqos    ),
    .m_axi_instr_awregion_o ( m_axi_instr_awregion ),
    .m_axi_instr_awvalid_o  ( m_axi_instr_awvalid  ),
    .m_axi_instr_awready_i  ( m_axi_instr_awready  ),

    .m_axi_instr_wdata_o    ( m_axi_instr_wdata    ),
    .m_axi_instr_wstrb_o    ( m_axi_instr_wstrb    ),
    .m_axi_instr_wlast_o    ( m_axi_instr_wlast    ),
    .m_axi_instr_wvalid_o   ( m_axi_instr_wvalid   ),
    .m_axi_instr_wready_i   ( m_axi_instr_wready   ),

    .m_axi_instr_bid_i      ( m_axi_instr_bid      ),
    .m_axi_instr_bresp_i    ( m_axi_instr_bresp    ),
    .m_axi_instr_bvalid_i   ( m_axi_instr_bvalid   ),
    .m_axi_instr_bready_o   ( m_axi_instr_bready   ),

    .m_axi_instr_arid_o     ( m_axi_instr_arid     ),
    .m_axi_instr_araddr_o   ( m_axi_instr_araddr   ),
    .m_axi_instr_arlen_o    ( m_axi_instr_arlen    ),
    .m_axi_instr_arsize_o   ( m_axi_instr_arsize   ),
    .m_axi_instr_arburst_o  ( m_axi_instr_arburst  ),
    .m_axi_instr_arlock_o   ( m_axi_instr_arlock   ),
    .m_axi_instr_arcache_o  ( m_axi_instr_arcache  ),
    .m_axi_instr_arprot_o   ( m_axi_instr_arprot   ),
    .m_axi_instr_arqos_o    ( m_axi_instr_arqos    ),
    .m_axi_instr_arregion_o ( m_axi_instr_arregion ),
    .m_axi_instr_arvalid_o  ( m_axi_instr_arvalid  ),
    .m_axi_instr_arready_i  ( m_axi_instr_arready  ),

    .m_axi_instr_rid_i      ( m_axi_instr_rid      ),
    .m_axi_instr_rdata_i    ( m_axi_instr_rdata    ),
    .m_axi_instr_rresp_i    ( m_axi_instr_rresp    ),
    .m_axi_instr_rlast_i    ( m_axi_instr_rlast    ),
    .m_axi_instr_rvalid_i   ( m_axi_instr_rvalid   ),
    .m_axi_instr_rready_o   ( m_axi_instr_rready   ),

    .m_axi_data_awid_o      ( m_axi_data_awid      ),
    .m_axi_data_awaddr_o    ( m_axi_data_awaddr    ),
    .m_axi_data_awlen_o     ( m_axi_data_awlen     ),
    .m_axi_data_awsize_o    ( m_axi_data_awsize    ),
    .m_axi_data_awburst_o   ( m_axi_data_awburst   ),
    .m_axi_data_awlock_o    ( m_axi_data_awlock    ),
    .m_axi_data_awcache_o   ( m_axi_data_awcache   ),
    .m_axi_data_awprot_o    ( m_axi_data_awprot    ),
    .m_axi_data_awqos_o     ( m_axi_data_awqos     ),
    .m_axi_data_awregion_o  ( m_axi_data_awregion  ),
    .m_axi_data_awvalid_o   ( m_axi_data_awvalid   ),
    .m_axi_data_awready_i   ( m_axi_data_awready   ),

    .m_axi_data_wdata_o     ( m_axi_data_wdata     ),
    .m_axi_data_wstrb_o     ( m_axi_data_wstrb     ),
    .m_axi_data_wlast_o     ( m_axi_data_wlast     ),
    .m_axi_data_wvalid_o    ( m_axi_data_wvalid    ),
    .m_axi_data_wready_i    ( m_axi_data_wready    ),

    .m_axi_data_bid_i       ( m_axi_data_bid       ),
    .m_axi_data_bresp_i     ( m_axi_data_bresp     ),
    .m_axi_data_bvalid_i    ( m_axi_data_bvalid    ),
    .m_axi_data_bready_o    ( m_axi_data_bready    ),

    .m_axi_data_arid_o      ( m_axi_data_arid      ),
    .m_axi_data_araddr_o    ( m_axi_data_araddr    ),
    .m_axi_data_arlen_o     ( m_axi_data_arlen     ),
    .m_axi_data_arsize_o    ( m_axi_data_arsize    ),
    .m_axi_data_arburst_o   ( m_axi_data_arburst   ),
    .m_axi_data_arlock_o    ( m_axi_data_arlock    ),
    .m_axi_data_arcache_o   ( m_axi_data_arcache   ),
    .m_axi_data_arprot_o    ( m_axi_data_arprot    ),
    .m_axi_data_arqos_o     ( m_axi_data_arqos     ),
    .m_axi_data_arregion_o  ( m_axi_data_arregion  ),
    .m_axi_data_arvalid_o   ( m_axi_data_arvalid   ),
    .m_axi_data_arready_i   ( m_axi_data_arready   ),

    .m_axi_data_rid_i       ( m_axi_data_rid       ),
    .m_axi_data_rdata_i     ( m_axi_data_rdata     ),
    .m_axi_data_rresp_i     ( m_axi_data_rresp     ),
    .m_axi_data_rlast_i     ( m_axi_data_rlast     ),
    .m_axi_data_rvalid_i    ( m_axi_data_rvalid    ),
    .m_axi_data_rready_o    ( m_axi_data_rready    ),

    .mcycle_o               ( mcycle_o             ),
    .time_i                 ( time_i               ),

    .irq_i                  ( irq_i                ),
    .wu_wfe_i               ( wu_wfe_i             ),

    .clic_irq_i             ( clic_irq_i           ),
    .clic_irq_id_i          ( clic_irq_id_i        ),
    .clic_irq_level_i       ( clic_irq_level_i     ),
    .clic_irq_priv_i        ( clic_irq_priv_i      ),
    .clic_irq_shv_i         ( clic_irq_shv_i       ),

    .fencei_flush_req_o     ( fencei_flush_req_o   ),
    .fencei_flush_ack_i     ( fencei_flush_ack_i   ),

    .debug_req_i            ( debug_req_i          ),
    .debug_havereset_o      ( debug_havereset_o    ),
    .debug_running_o        ( debug_running_o      ),
    .debug_halted_o         ( debug_halted_o       ),
    .debug_pc_valid_o       ( debug_pc_valid_o     ),
    .debug_pc_o             ( debug_pc_o           ),

    .jtag_tck_i             ( jtag_tck_i           ),
    .jtag_tms_i             ( jtag_tms_i           ),
    .jtag_tdi_i             ( jtag_tdi_i           ),
    .jtag_tdo_o             ( jtag_tdo_o           ),
    .jtag_tdo_oe_o          ( jtag_tdo_oe_o        ),
    .jtag_trstn_i           ( jtag_trstn_i         ),
    .ndmreset_o             ( ndmreset_o           ),

    .fetch_enable_i         ( fetch_enable_i       ),
    .core_sleep_o           ( core_sleep_o         )
  );

endmodule
