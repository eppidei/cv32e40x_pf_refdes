// SystemVerilog Subsystem for CV32E40X on PolarFire / PolarFire SoC.
//
// Integrates:
// 1. cv32e40x_core (with XIF tied off)
// 2. Selectable internal RISC-V v0.13 JTAG DTM + Execution-Based Debug Module
//    (INTERNAL_JTAG_DM = 1 connects to CoreJTAGDebug TGT_* pins and
//     intercepts DM_REGION_START..DM_REGION_END internally; INTERNAL_JTAG_DM = 0
//     bypasses internal DTM/DM and exposes raw hart debug ports directly)
// 3. Selectable internal RISC-V / Mi-V compatible CLINT timer & MSIP
//    (INTERNAL_CLINT = 1 decodes CLINT_REGION_START..CLINT_REGION_END on Data OBI
//     and drives irq[7]=MTIP, irq[3]=MSIP, and time_i[63:0]=MTIME)
// 4. Two independent OBI-to-AXI4 Master bridges (M_AXI_INSTR and M_AXI_DATA)

module cv32e40x_pf_subsys #(
  parameter int          LIB                = 0,
  parameter bit          RV32_E             = 1'b0, // 0: RV32I, 1: RV32E
  parameter int          A_EXT_SEL          = 0,    // 0: A_NONE, 1: ZALRSC, 2: A
  parameter int          B_EXT_SEL          = 0,    // 0: B_NONE, 1: ZBA_ZBB, 2: ZBA_ZBB_ZBS, 3: ZBA_ZBB_ZBC_ZBS
  parameter int          M_EXT_SEL          = 1,    // 0: M_NONE, 1: M, 2: ZMMUL
  parameter bit          DEBUG              = 1'b1,
  parameter bit          INTERNAL_JTAG_DM   = 1'b1, // 1: Built-in JTAG DTM+DM (CoreJTAGDebug), 0: External raw DM
  parameter logic [31:0] JTAG_IDCODE        = 32'h10E3_1913,
  parameter logic [31:0] DM_REGION_START    = 32'hF000_0000,
  parameter logic [31:0] DM_REGION_END      = 32'hF000_3FFF,
  parameter int          DBG_NUM_TRIGGERS   = 1,
  parameter bit          INTERNAL_CLINT     = 1'b1, // 1: Built-in Mi-V/RISC-V CLINT at 0x0200_0000, 0: External timer
  parameter logic [31:0] CLINT_REGION_START = 32'h0200_0000,
  parameter logic [31:0] CLINT_REGION_END   = 32'h0200_FFFF,
  parameter logic [31:0] CLINT_PRESCALER    = 32'd100,
  parameter bit          CLIC               = 1'b0,
  parameter int unsigned CLIC_ID_WIDTH      = 5,
  parameter int unsigned NUM_MHPMCOUNTERS   = 1,
  parameter int unsigned AXI_ID_WIDTH       = 1,
  parameter int unsigned AXI_LOCK_WIDTH     = 1
) (
  // Clock and reset
  input  logic                      clk_i,
  input  logic                      rst_ni,
  input  logic                      scan_cg_en_i,

  // Static configuration
  input  logic [31:0]               boot_addr_i,
  input  logic [31:0]               dm_exception_addr_i,
  input  logic [31:0]               dm_halt_addr_i,
  input  logic [31:0]               mhartid_i,
  input  logic [ 3:0]               mimpid_patch_i,
  input  logic [31:0]               mtvec_addr_i,

  // Instruction AXI4 Master Interface (M_AXI_INSTR)
  output logic [AXI_ID_WIDTH-1:0]   m_axi_instr_awid_o,
  output logic [31:0]               m_axi_instr_awaddr_o,
  output logic [ 7:0]               m_axi_instr_awlen_o,
  output logic [ 2:0]               m_axi_instr_awsize_o,
  output logic [ 1:0]               m_axi_instr_awburst_o,
  output logic [AXI_LOCK_WIDTH-1:0] m_axi_instr_awlock_o,
  output logic [ 3:0]               m_axi_instr_awcache_o,
  output logic [ 2:0]               m_axi_instr_awprot_o,
  output logic [ 3:0]               m_axi_instr_awqos_o,
  output logic [ 3:0]               m_axi_instr_awregion_o,
  output logic                      m_axi_instr_awvalid_o,
  input  logic                      m_axi_instr_awready_i,

  output logic [31:0]               m_axi_instr_wdata_o,
  output logic [ 3:0]               m_axi_instr_wstrb_o,
  output logic                      m_axi_instr_wlast_o,
  output logic                      m_axi_instr_wvalid_o,
  input  logic                      m_axi_instr_wready_i,

  input  logic [AXI_ID_WIDTH-1:0]   m_axi_instr_bid_i,
  input  logic [ 1:0]               m_axi_instr_bresp_i,
  input  logic                      m_axi_instr_bvalid_i,
  output logic                      m_axi_instr_bready_o,

  output logic [AXI_ID_WIDTH-1:0]   m_axi_instr_arid_o,
  output logic [31:0]               m_axi_instr_araddr_o,
  output logic [ 7:0]               m_axi_instr_arlen_o,
  output logic [ 2:0]               m_axi_instr_arsize_o,
  output logic [ 1:0]               m_axi_instr_arburst_o,
  output logic [AXI_LOCK_WIDTH-1:0] m_axi_instr_arlock_o,
  output logic [ 3:0]               m_axi_instr_arcache_o,
  output logic [ 2:0]               m_axi_instr_arprot_o,
  output logic [ 3:0]               m_axi_instr_arqos_o,
  output logic [ 3:0]               m_axi_instr_arregion_o,
  output logic                      m_axi_instr_arvalid_o,
  input  logic                      m_axi_instr_arready_i,

  input  logic [AXI_ID_WIDTH-1:0]   m_axi_instr_rid_i,
  input  logic [31:0]               m_axi_instr_rdata_i,
  input  logic [ 1:0]               m_axi_instr_rresp_i,
  input  logic                      m_axi_instr_rlast_i,
  input  logic                      m_axi_instr_rvalid_i,
  output logic                      m_axi_instr_rready_o,

  // Data AXI4 Master Interface (M_AXI_DATA)
  output logic [AXI_ID_WIDTH-1:0]   m_axi_data_awid_o,
  output logic [31:0]               m_axi_data_awaddr_o,
  output logic [ 7:0]               m_axi_data_awlen_o,
  output logic [ 2:0]               m_axi_data_awsize_o,
  output logic [ 1:0]               m_axi_data_awburst_o,
  output logic [AXI_LOCK_WIDTH-1:0] m_axi_data_awlock_o,
  output logic [ 3:0]               m_axi_data_awcache_o,
  output logic [ 2:0]               m_axi_data_awprot_o,
  output logic [ 3:0]               m_axi_data_awqos_o,
  output logic [ 3:0]               m_axi_data_awregion_o,
  output logic                      m_axi_data_awvalid_o,
  input  logic                      m_axi_data_awready_i,

  output logic [31:0]               m_axi_data_wdata_o,
  output logic [ 3:0]               m_axi_data_wstrb_o,
  output logic                      m_axi_data_wlast_o,
  output logic                      m_axi_data_wvalid_o,
  input  logic                      m_axi_data_wready_i,

  input  logic [AXI_ID_WIDTH-1:0]   m_axi_data_bid_i,
  input  logic [ 1:0]               m_axi_data_bresp_i,
  input  logic                      m_axi_data_bvalid_i,
  output logic                      m_axi_data_bready_o,

  output logic [AXI_ID_WIDTH-1:0]   m_axi_data_arid_o,
  output logic [31:0]               m_axi_data_araddr_o,
  output logic [ 7:0]               m_axi_data_arlen_o,
  output logic [ 2:0]               m_axi_data_arsize_o,
  output logic [ 1:0]               m_axi_data_arburst_o,
  output logic [AXI_LOCK_WIDTH-1:0] m_axi_data_arlock_o,
  output logic [ 3:0]               m_axi_data_arcache_o,
  output logic [ 2:0]               m_axi_data_arprot_o,
  output logic [ 3:0]               m_axi_data_arqos_o,
  output logic [ 3:0]               m_axi_data_arregion_o,
  output logic                      m_axi_data_arvalid_o,
  input  logic                      m_axi_data_arready_i,

  input  logic [AXI_ID_WIDTH-1:0]   m_axi_data_rid_i,
  input  logic [31:0]               m_axi_data_rdata_i,
  input  logic [ 1:0]               m_axi_data_rresp_i,
  input  logic                      m_axi_data_rlast_i,
  input  logic                      m_axi_data_rvalid_i,
  output logic                      m_axi_data_rready_o,

  // Cycle count & timer
  output logic [63:0]               mcycle_o,
  input  logic [63:0]               time_i,

  // Standard CLINT interrupts & wakeup
  input  logic [31:0]               irq_i,
  input  logic                      wu_wfe_i,

  // CLIC interrupt interface
  input  logic                      clic_irq_i,
  input  logic [CLIC_ID_WIDTH-1:0]  clic_irq_id_i,
  input  logic [ 7:0]               clic_irq_level_i,
  input  logic [ 1:0]               clic_irq_priv_i,
  input  logic                      clic_irq_shv_i,

  // Fence.i flush handshake
  output logic                      fencei_flush_req_o,
  input  logic                      fencei_flush_ack_i,

  // Raw CV32E40X Hart Debug Interface (always exposed; direct drive when INTERNAL_JTAG_DM=0)
  input  logic                      debug_req_i,
  output logic                      debug_havereset_o,
  output logic                      debug_running_o,
  output logic                      debug_halted_o,
  output logic                      debug_pc_valid_o,
  output logic [31:0]               debug_pc_o,

  // CoreJTAGDebug Target Interface (active when INTERNAL_JTAG_DM=1)
  input  logic                      jtag_tck_i,
  input  logic                      jtag_tms_i,
  input  logic                      jtag_tdi_i,
  output logic                      jtag_tdo_o,
  output logic                      jtag_tdo_oe_o,
  input  logic                      jtag_trstn_i,
  output logic                      ndmreset_o,

  // CPU control signals
  input  logic                      fetch_enable_i,
  output logic                      core_sleep_o
);

  import cv32e40x_pkg::*;

  localparam rv32_e  RV32_CFG  = RV32_E ? RV32E : RV32I;
  localparam a_ext_e A_EXT_CFG = (A_EXT_SEL == 2) ? A :
                                 (A_EXT_SEL == 1) ? ZALRSC : A_NONE;
  localparam b_ext_e B_EXT_CFG = (B_EXT_SEL == 3) ? ZBA_ZBB_ZBC_ZBS :
                                 (B_EXT_SEL == 2) ? ZBA_ZBB_ZBS :
                                 (B_EXT_SEL == 1) ? ZBA_ZBB : B_NONE;
  localparam m_ext_e M_EXT_CFG = (M_EXT_SEL == 2) ? ZMMUL :
                                 (M_EXT_SEL == 1) ? M : M_NONE;

  // ---------------------------------------------------------------------------
  // Internal Core OBI Signals
  // ---------------------------------------------------------------------------
  logic        core_instr_req;
  logic        core_instr_gnt;
  logic        core_instr_rvalid;
  logic [31:0] core_instr_addr;
  logic [ 1:0] core_instr_memtype;
  logic [ 2:0] core_instr_prot;
  logic        core_instr_dbg;
  logic [31:0] core_instr_rdata;
  logic        core_instr_err;

  logic        core_data_req;
  logic        core_data_gnt;
  logic        core_data_rvalid;
  logic [31:0] core_data_addr;
  logic [ 3:0] core_data_be;
  logic        core_data_we;
  logic [31:0] core_data_wdata;
  logic [ 1:0] core_data_memtype;
  logic [ 2:0] core_data_prot;
  logic        core_data_dbg;
  logic [ 5:0] core_data_atop;
  logic [31:0] core_data_rdata;
  logic        core_data_err;
  logic        core_data_exokay;

  // ---------------------------------------------------------------------------
  // Optional Internal JTAG DTM + Execution-Based Debug Module
  // ---------------------------------------------------------------------------
  logic        int_dm_debug_req;
  logic [31:0] int_dm_halt_addr;
  logic [31:0] int_dm_exception_addr;

  logic        dm_instr_req, dm_instr_gnt, dm_instr_rvalid;
  logic [31:0] dm_instr_rdata;

  logic        dm_data_req, dm_data_gnt, dm_data_rvalid;
  logic [31:0] dm_data_rdata;

  logic        sba_req, sba_gnt, sba_we, sba_rvalid, sba_err;
  logic [31:0] sba_addr, sba_wdata, sba_rdata;
  logic [ 3:0] sba_be;

  logic [31:0] arb_data_addr;
  logic        arb_data_we;
  logic [ 3:0] arb_data_be;
  logic [31:0] arb_data_wdata;
  logic [ 1:0] arb_data_memtype;
  logic [ 2:0] arb_data_prot;
  logic [ 5:0] arb_data_atop;
  logic        arb_data_dbg;

  generate
    if (INTERNAL_JTAG_DM && DEBUG) begin : gen_internal_jtag_dm
      logic        dmi_req_valid;
      logic [ 6:0] dmi_req_addr;
      logic [31:0] dmi_req_data;
      logic [ 1:0] dmi_req_op;
      logic [31:0] dmi_resp_data;
      logic [ 1:0] dmi_resp_stat;

      cv32e40x_jtag_dtm #(
        .IDCODE_VALUE ( JTAG_IDCODE )
      ) u_jtag_dtm (
        .jtag_tck_i      ( jtag_tck_i    ),
        .jtag_tms_i      ( jtag_tms_i    ),
        .jtag_tdi_i      ( jtag_tdi_i    ),
        .jtag_tdo_o      ( jtag_tdo_o    ),
        .jtag_tdo_oe_o   ( jtag_tdo_oe_o ),
        .jtag_trstn_i    ( jtag_trstn_i  ),

        .clk_i           ( clk_i         ),
        .rst_ni          ( rst_ni        ),
        .dmi_req_valid_o ( dmi_req_valid ),
        .dmi_req_addr_o  ( dmi_req_addr  ),
        .dmi_req_data_o  ( dmi_req_data  ),
        .dmi_req_op_o    ( dmi_req_op    ),
        .dmi_resp_data_i ( dmi_resp_data ),
        .dmi_resp_stat_i ( dmi_resp_stat )
      );

      cv32e40x_debug_module #(
        .DM_REGION_START ( DM_REGION_START ),
        .DM_REGION_END   ( DM_REGION_END   )
      ) u_debug_module (
        .clk_i               ( clk_i                 ),
        .rst_ni              ( rst_ni                ),

        .dmi_req_valid_i     ( dmi_req_valid         ),
        .dmi_req_addr_i      ( dmi_req_addr          ),
        .dmi_req_data_i      ( dmi_req_data          ),
        .dmi_req_op_i        ( dmi_req_op            ),
        .dmi_resp_data_o     ( dmi_resp_data         ),
        .dmi_resp_stat_o     ( dmi_resp_stat         ),

        .debug_req_o         ( int_dm_debug_req      ),
        .debug_havereset_i   ( debug_havereset_o     ),
        .debug_running_i     ( debug_running_o       ),
        .debug_halted_i      ( debug_halted_o        ),
        .dm_halt_addr_o      ( int_dm_halt_addr      ),
        .dm_exception_addr_o ( int_dm_exception_addr ),
        .ndmreset_o          ( ndmreset_o            ),

        .dm_instr_req_i      ( dm_instr_req          ),
        .dm_instr_gnt_o      ( dm_instr_gnt          ),
        .dm_instr_addr_i     ( core_instr_addr       ),
        .dm_instr_rvalid_o   ( dm_instr_rvalid       ),
        .dm_instr_rdata_o    ( dm_instr_rdata        ),

        .dm_data_req_i       ( dm_data_req           ),
        .dm_data_gnt_o       ( dm_data_gnt           ),
        .dm_data_addr_i      ( arb_data_addr         ),
        .dm_data_we_i        ( arb_data_we           ),
        .dm_data_be_i        ( arb_data_be           ),
        .dm_data_wdata_i     ( arb_data_wdata        ),
        .dm_data_rvalid_o    ( dm_data_rvalid        ),
        .dm_data_rdata_o     ( dm_data_rdata         ),

        .sba_req_o           ( sba_req               ),
        .sba_gnt_i           ( sba_gnt               ),
        .sba_addr_o          ( sba_addr              ),
        .sba_we_o            ( sba_we                ),
        .sba_be_o            ( sba_be                ),
        .sba_wdata_o         ( sba_wdata             ),
        .sba_rvalid_i        ( sba_rvalid            ),
        .sba_rdata_i         ( sba_rdata             ),
        .sba_err_i           ( sba_err               )
      );
    end else begin : gen_external_raw_dm
      assign int_dm_debug_req      = 1'b0;
      assign int_dm_halt_addr      = dm_halt_addr_i;
      assign int_dm_exception_addr = dm_exception_addr_i;
      assign jtag_tdo_o            = 1'b0;
      assign jtag_tdo_oe_o         = 1'b0;
      assign ndmreset_o            = 1'b0;
      assign dm_instr_gnt          = 1'b0;
      assign dm_instr_rvalid       = 1'b0;
      assign dm_instr_rdata        = 32'h0;
      assign dm_data_gnt           = 1'b0;
      assign dm_data_rvalid        = 1'b0;
      assign dm_data_rdata         = 32'h0;
      assign sba_req               = 1'b0;
      assign sba_addr              = 32'h0;
      assign sba_we                = 1'b0;
      assign sba_be                = 4'h0;
      assign sba_wdata             = 32'h0;
      wire _unused_jtag = &{1'b0, jtag_tck_i, jtag_tms_i, jtag_tdi_i, jtag_trstn_i};
    end
  endgenerate

  logic        eff_debug_req;
  logic [31:0] eff_dm_halt_addr;
  logic [31:0] eff_dm_exception_addr;

  assign eff_debug_req         = (INTERNAL_JTAG_DM && DEBUG) ? (int_dm_debug_req | debug_req_i) : debug_req_i;
  assign eff_dm_halt_addr      = (INTERNAL_JTAG_DM && DEBUG) ? int_dm_halt_addr                 : dm_halt_addr_i;
  assign eff_dm_exception_addr = (INTERNAL_JTAG_DM && DEBUG) ? int_dm_exception_addr            : dm_exception_addr_i;

  // Registered hart & CLINT reset on Debug Module ndmreset_o:
  // Blocks new AXI requests while ndmreset_o is high, waits for any in-flight
  // single-beat AXI transaction to finish cleanly, and then resets core + CLINT
  // so OpenOCD 'reset init' / 'ndmreset' sets debug_havereset_o reliably.
  logic       axi_instr_busy, axi_data_busy;
  logic [1:0] cpu_data_cnt_q;
  logic       sba_pending_q;
  logic       ndm_core_rst_nq;
  logic       core_rst_ni;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      ndm_core_rst_nq <= 1'b1;
    end else if (ndmreset_o) begin
      if (!axi_instr_busy && !axi_data_busy && !dm_instr_rvalid &&
          !dm_data_rvalid && !clint_data_rvalid &&
          (cpu_data_cnt_q == 2'd0) && !sba_pending_q) begin
        ndm_core_rst_nq <= 1'b0;
      end
    end else begin
      ndm_core_rst_nq <= 1'b1;
    end
  end

  assign core_rst_ni = rst_ni && ndm_core_rst_nq;

  // ---------------------------------------------------------------------------
  // Optional Internal Mi-V / RISC-V Compatible CLINT (0x0200_0000..0x0200_FFFF)
  // ---------------------------------------------------------------------------
  logic        clint_data_req, clint_data_gnt, clint_data_rvalid;
  logic [31:0] clint_data_rdata;
  logic        clint_msip, clint_mtip;
  logic [63:0] clint_mtime;

  generate
    if (INTERNAL_CLINT) begin : gen_internal_clint
      cv32e40x_clint #(
        .RESET_PRESCALER ( CLINT_PRESCALER )
      ) u_clint (
        .clk_i          ( clk_i             ),
        .rst_ni         ( core_rst_ni       ),
        .stop_time_i    ( 1'b0              ),

        .clint_req_i    ( clint_data_req    ),
        .clint_gnt_o    ( clint_data_gnt    ),
        .clint_addr_i   ( arb_data_addr     ),
        .clint_we_i     ( arb_data_we       ),
        .clint_be_i     ( arb_data_be       ),
        .clint_wdata_i  ( arb_data_wdata    ),
        .clint_rvalid_o ( clint_data_rvalid ),
        .clint_rdata_o  ( clint_data_rdata  ),

        .msip_o         ( clint_msip        ),
        .mtip_o         ( clint_mtip        ),
        .mtime_o        ( clint_mtime       )
      );
    end else begin : gen_no_internal_clint
      assign clint_data_gnt    = 1'b0;
      assign clint_data_rvalid = 1'b0;
      assign clint_data_rdata  = 32'h0;
      assign clint_msip        = 1'b0;
      assign clint_mtip        = 1'b0;
      assign clint_mtime       = 64'h0;
    end
  endgenerate

  logic [63:0] eff_time;
  logic [31:0] eff_irq;

  assign eff_time = INTERNAL_CLINT ? clint_mtime : time_i;
  assign eff_irq  = INTERNAL_CLINT ? (irq_i | {24'd0, clint_mtip, 3'd0, clint_msip, 3'd0}) : irq_i;

  // ---------------------------------------------------------------------------
  // In-Order OBI Demux (Internal DM_REGION / CLINT_REGION vs External AXI4 Masters)
  // ---------------------------------------------------------------------------
  logic        axi_instr_req, axi_instr_gnt, axi_instr_rvalid, axi_instr_err;
  logic [31:0] axi_instr_rdata;

  logic        axi_data_req, axi_data_gnt, axi_data_rvalid, axi_data_err, axi_data_exokay;
  logic [31:0] axi_data_rdata;

  logic sel_dm_instr;
  logic sel_dm_data;
  logic sel_clint_data;
  logic arb_sel_sba;
  logic arb_can_issue;
  logic arb_data_req;
  logic arb_data_gnt;
  logic arb_data_rvalid;
  logic [31:0] arb_data_rdata;
  logic arb_data_err;
  logic arb_data_exokay;

  assign sel_dm_instr      = (INTERNAL_JTAG_DM && DEBUG) && core_instr_dbg &&
                             (core_instr_addr >= DM_REGION_START) && (core_instr_addr <= DM_REGION_END);

  // Prevent out-of-order response hazards across target switches and drain AXI before ndmreset
  assign dm_instr_req      = core_instr_req &&  sel_dm_instr && !axi_instr_busy && !ndmreset_o;
  assign axi_instr_req     = core_instr_req && !sel_dm_instr && !dm_instr_rvalid && !ndmreset_o;
  assign core_instr_gnt    = !ndmreset_o && (sel_dm_instr ? (dm_instr_gnt && !axi_instr_busy)
                                                          : (axi_instr_gnt && !dm_instr_rvalid));
  assign core_instr_rvalid = dm_instr_rvalid | axi_instr_rvalid;
  assign core_instr_rdata  = dm_instr_rvalid ? dm_instr_rdata : axi_instr_rdata;
  assign core_instr_err    = dm_instr_rvalid ? 1'b0           : axi_instr_err;

  // CPU LSU wins priority over Debug SBA by default so SBA steals zero active CPU cycles;
  // a 16-cycle anti-starvation timer bounds SBA wait latency (< 45 cycles) if the CPU
  // saturates the Data-OBI bus continuously back-to-back.
  logic [3:0]  sba_wait_q;
  logic        sba_starved;
  logic        sba_hold_cpu;

  assign sba_starved       = (sba_wait_q == 4'd15);
  assign sba_hold_cpu      = sba_req && sba_starved && !sba_pending_q && !ndmreset_o;
  assign arb_sel_sba       = sba_req && !sba_pending_q && !ndmreset_o &&
                             (cpu_data_cnt_q == 2'd0) && (sba_starved || !core_data_req);
  assign arb_can_issue     = !ndmreset_o && !sba_pending_q && (arb_sel_sba || !sba_hold_cpu);

  assign arb_data_req      = (arb_sel_sba || (!sba_hold_cpu && core_data_req)) && arb_can_issue;
  assign arb_data_addr     = arb_sel_sba ? sba_addr    : core_data_addr;
  assign arb_data_we       = arb_sel_sba ? sba_we      : core_data_we;
  assign arb_data_be       = arb_sel_sba ? sba_be      : core_data_be;
  assign arb_data_wdata    = arb_sel_sba ? sba_wdata   : core_data_wdata;
  assign arb_data_memtype  = arb_sel_sba ? 2'b00       : core_data_memtype;
  assign arb_data_prot     = arb_sel_sba ? 3'b111      : core_data_prot;
  assign arb_data_atop     = arb_sel_sba ? 6'h0        : core_data_atop;
  assign arb_data_dbg      = arb_sel_sba ? 1'b0        : core_data_dbg;

  assign sel_dm_data       = (INTERNAL_JTAG_DM && DEBUG) && arb_data_dbg &&
                             (arb_data_addr >= DM_REGION_START) && (arb_data_addr <= DM_REGION_END);

  assign sel_clint_data    = INTERNAL_CLINT && !sel_dm_data &&
                             (arb_data_addr >= CLINT_REGION_START) && (arb_data_addr <= CLINT_REGION_END);

  assign dm_data_req       = arb_data_req &&  sel_dm_data    && !axi_data_busy  && !clint_data_rvalid;
  assign clint_data_req    = arb_data_req &&  sel_clint_data && !axi_data_busy  && !dm_data_rvalid;
  assign axi_data_req      = arb_data_req && !sel_dm_data    && !sel_clint_data && !dm_data_rvalid    && !clint_data_rvalid;

  assign arb_data_gnt      = arb_can_issue && (
                             sel_dm_data    ? (dm_data_gnt    && !axi_data_busy && !clint_data_rvalid) :
                             sel_clint_data ? (clint_data_gnt && !axi_data_busy && !dm_data_rvalid)    :
                                              (axi_data_gnt   && !dm_data_rvalid && !clint_data_rvalid));

  assign core_data_gnt     = !arb_sel_sba && core_data_req && arb_data_gnt;
  assign sba_gnt           =  arb_sel_sba && arb_data_gnt;

  assign arb_data_rvalid   = dm_data_rvalid | clint_data_rvalid | axi_data_rvalid;
  assign arb_data_rdata    = dm_data_rvalid    ? dm_data_rdata    :
                             clint_data_rvalid ? clint_data_rdata : axi_data_rdata;
  assign arb_data_err      = (dm_data_rvalid || clint_data_rvalid) ? 1'b0 : axi_data_err;
  assign arb_data_exokay   = (dm_data_rvalid || clint_data_rvalid) ? 1'b0 : axi_data_exokay;

  assign core_data_rvalid  = !sba_pending_q && arb_data_rvalid;
  assign core_data_rdata   = arb_data_rdata;
  assign core_data_err     = arb_data_err;
  assign core_data_exokay  = arb_data_exokay;

  assign sba_rvalid        =  sba_pending_q && arb_data_rvalid;
  assign sba_rdata         = arb_data_rdata;
  assign sba_err           = arb_data_err;

  logic cpu_data_accept;
  logic sba_data_accept;
  assign cpu_data_accept   = core_data_req && core_data_gnt;
  assign sba_data_accept   = sba_req && sba_gnt;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      cpu_data_cnt_q <= 2'd0;
      sba_pending_q  <= 1'b0;
      sba_wait_q     <= 4'd0;
    end else begin
      if (!core_rst_ni) begin
        cpu_data_cnt_q <= 2'd0;
      end else begin
        unique case ({cpu_data_accept, core_data_rvalid})
          2'b10:   cpu_data_cnt_q <= cpu_data_cnt_q + 2'd1;
          2'b01:   cpu_data_cnt_q <= cpu_data_cnt_q - 2'd1;
          default: cpu_data_cnt_q <= cpu_data_cnt_q;
        endcase
      end

      if (sba_data_accept) begin
        sba_pending_q <= 1'b1;
      end else if (sba_rvalid) begin
        sba_pending_q <= 1'b0;
      end

      if (!sba_req || sba_data_accept || sba_pending_q || ndmreset_o) begin
        sba_wait_q <= 4'd0;
      end else if (sba_wait_q != 4'd15) begin
        sba_wait_q <= sba_wait_q + 4'd1;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Instruction & Data OBI-to-AXI4 Master Bridges
  // ---------------------------------------------------------------------------
  logic unused_instr_exokay;

  cv32e40x_obi_to_axi4 #(
    .AXI_ID_WIDTH   ( AXI_ID_WIDTH   ),
    .AXI_LOCK_WIDTH ( AXI_LOCK_WIDTH ),
    .READ_ONLY      ( 1'b1           )
  ) u_instr_obi_to_axi4 (
    .clk_i            ( clk_i                  ),
    .rst_ni           ( rst_ni                 ),

    .obi_req_i        ( axi_instr_req          ),
    .obi_gnt_o        ( axi_instr_gnt          ),
    .obi_addr_i       ( core_instr_addr        ),
    .obi_we_i         ( 1'b0                   ),
    .obi_be_i         ( 4'b1111                ),
    .obi_wdata_i      ( 32'h0                  ),
    .obi_memtype_i    ( core_instr_memtype     ),
    .obi_prot_i       ( core_instr_prot        ),
    .obi_atop_i       ( 6'h0                   ),
    .obi_rvalid_o     ( axi_instr_rvalid       ),
    .obi_rdata_o      ( axi_instr_rdata        ),
    .obi_err_o        ( axi_instr_err          ),
    .obi_exokay_o     ( unused_instr_exokay    ),
    .busy_o           ( axi_instr_busy         ),

    .m_axi_awid_o     ( m_axi_instr_awid_o     ),
    .m_axi_awaddr_o   ( m_axi_instr_awaddr_o   ),
    .m_axi_awlen_o    ( m_axi_instr_awlen_o    ),
    .m_axi_awsize_o   ( m_axi_instr_awsize_o   ),
    .m_axi_awburst_o  ( m_axi_instr_awburst_o  ),
    .m_axi_awlock_o   ( m_axi_instr_awlock_o   ),
    .m_axi_awcache_o  ( m_axi_instr_awcache_o  ),
    .m_axi_awprot_o   ( m_axi_instr_awprot_o   ),
    .m_axi_awqos_o    ( m_axi_instr_awqos_o    ),
    .m_axi_awregion_o ( m_axi_instr_awregion_o ),
    .m_axi_awvalid_o  ( m_axi_instr_awvalid_o  ),
    .m_axi_awready_i  ( m_axi_instr_awready_i  ),

    .m_axi_wdata_o    ( m_axi_instr_wdata_o    ),
    .m_axi_wstrb_o    ( m_axi_instr_wstrb_o    ),
    .m_axi_wlast_o    ( m_axi_instr_wlast_o    ),
    .m_axi_wvalid_o   ( m_axi_instr_wvalid_o   ),
    .m_axi_wready_i   ( m_axi_instr_wready_i   ),

    .m_axi_bid_i      ( m_axi_instr_bid_i      ),
    .m_axi_bresp_i    ( m_axi_instr_bresp_i    ),
    .m_axi_bvalid_i   ( m_axi_instr_bvalid_i   ),
    .m_axi_bready_o   ( m_axi_instr_bready_o   ),

    .m_axi_arid_o     ( m_axi_instr_arid_o     ),
    .m_axi_araddr_o   ( m_axi_instr_araddr_o   ),
    .m_axi_arlen_o    ( m_axi_instr_arlen_o    ),
    .m_axi_arsize_o   ( m_axi_instr_arsize_o   ),
    .m_axi_arburst_o  ( m_axi_instr_arburst_o  ),
    .m_axi_arlock_o   ( m_axi_instr_arlock_o   ),
    .m_axi_arcache_o  ( m_axi_instr_arcache_o  ),
    .m_axi_arprot_o   ( m_axi_instr_arprot_o   ),
    .m_axi_arqos_o    ( m_axi_instr_arqos_o    ),
    .m_axi_arregion_o ( m_axi_instr_arregion_o ),
    .m_axi_arvalid_o  ( m_axi_instr_arvalid_o  ),
    .m_axi_arready_i  ( m_axi_instr_arready_i  ),

    .m_axi_rid_i      ( m_axi_instr_rid_i      ),
    .m_axi_rdata_i    ( m_axi_instr_rdata_i    ),
    .m_axi_rresp_i    ( m_axi_instr_rresp_i    ),
    .m_axi_rlast_i    ( m_axi_instr_rlast_i    ),
    .m_axi_rvalid_i   ( m_axi_instr_rvalid_i   ),
    .m_axi_rready_o   ( m_axi_instr_rready_o   )
  );

  cv32e40x_obi_to_axi4 #(
    .AXI_ID_WIDTH   ( AXI_ID_WIDTH   ),
    .AXI_LOCK_WIDTH ( AXI_LOCK_WIDTH ),
    .READ_ONLY      ( 1'b0           )
  ) u_data_obi_to_axi4 (
    .clk_i            ( clk_i                 ),
    .rst_ni           ( rst_ni                ),

    .obi_req_i        ( axi_data_req          ),
    .obi_gnt_o        ( axi_data_gnt          ),
    .obi_addr_i       ( arb_data_addr         ),
    .obi_we_i         ( arb_data_we           ),
    .obi_be_i         ( arb_data_be           ),
    .obi_wdata_i      ( arb_data_wdata        ),
    .obi_memtype_i    ( arb_data_memtype      ),
    .obi_prot_i       ( arb_data_prot         ),
    .obi_atop_i       ( arb_data_atop         ),
    .obi_rvalid_o     ( axi_data_rvalid       ),
    .obi_rdata_o      ( axi_data_rdata        ),
    .obi_err_o        ( axi_data_err          ),
    .obi_exokay_o     ( axi_data_exokay       ),
    .busy_o           ( axi_data_busy         ),

    .m_axi_awid_o     ( m_axi_data_awid_o     ),
    .m_axi_awaddr_o   ( m_axi_data_awaddr_o   ),
    .m_axi_awlen_o    ( m_axi_data_awlen_o    ),
    .m_axi_awsize_o   ( m_axi_data_awsize_o   ),
    .m_axi_awburst_o  ( m_axi_data_awburst_o  ),
    .m_axi_awlock_o   ( m_axi_data_awlock_o   ),
    .m_axi_awcache_o  ( m_axi_data_awcache_o  ),
    .m_axi_awprot_o   ( m_axi_data_awprot_o   ),
    .m_axi_awqos_o    ( m_axi_data_awqos_o    ),
    .m_axi_awregion_o ( m_axi_data_awregion_o ),
    .m_axi_awvalid_o  ( m_axi_data_awvalid_o  ),
    .m_axi_awready_i  ( m_axi_data_awready_i  ),

    .m_axi_wdata_o    ( m_axi_data_wdata_o    ),
    .m_axi_wstrb_o    ( m_axi_data_wstrb_o    ),
    .m_axi_wlast_o    ( m_axi_data_wlast_o    ),
    .m_axi_wvalid_o   ( m_axi_data_wvalid_o   ),
    .m_axi_wready_i   ( m_axi_data_wready_i   ),

    .m_axi_bid_i      ( m_axi_data_bid_i      ),
    .m_axi_bresp_i    ( m_axi_data_bresp_i    ),
    .m_axi_bvalid_i   ( m_axi_data_bvalid_i   ),
    .m_axi_bready_o   ( m_axi_data_bready_o   ),

    .m_axi_arid_o     ( m_axi_data_arid_o     ),
    .m_axi_araddr_o   ( m_axi_data_araddr_o   ),
    .m_axi_arlen_o    ( m_axi_data_arlen_o    ),
    .m_axi_arsize_o   ( m_axi_data_arsize_o   ),
    .m_axi_arburst_o  ( m_axi_data_arburst_o  ),
    .m_axi_arlock_o   ( m_axi_data_arlock_o   ),
    .m_axi_arcache_o  ( m_axi_data_arcache_o  ),
    .m_axi_arprot_o   ( m_axi_data_arprot_o   ),
    .m_axi_arqos_o    ( m_axi_data_arqos_o    ),
    .m_axi_arregion_o ( m_axi_data_arregion_o ),
    .m_axi_arvalid_o  ( m_axi_data_arvalid_o  ),
    .m_axi_arready_i  ( m_axi_data_arready_i  ),

    .m_axi_rid_i      ( m_axi_data_rid_i      ),
    .m_axi_rdata_i    ( m_axi_data_rdata_i    ),
    .m_axi_rresp_i    ( m_axi_data_rresp_i    ),
    .m_axi_rlast_i    ( m_axi_data_rlast_i    ),
    .m_axi_rvalid_i   ( m_axi_data_rvalid_i   ),
    .m_axi_rready_o   ( m_axi_data_rready_o   )
  );

  // ---------------------------------------------------------------------------
  // CV32E40X Core + XIF Tie-off
  // ---------------------------------------------------------------------------
  cv32e40x_if_xif ext_if ();

  assign ext_if.compressed_ready = 1'b0;
  assign ext_if.compressed_resp  = '0;
  assign ext_if.issue_ready      = 1'b0;
  assign ext_if.issue_resp       = '0;
  assign ext_if.mem_valid        = 1'b0;
  assign ext_if.mem_req          = '0;
  assign ext_if.result_valid     = 1'b0;
  assign ext_if.result           = '0;

  cv32e40x_core #(
    .LIB               ( LIB               ),
    .RV32              ( RV32_CFG          ),
    .A_EXT             ( A_EXT_CFG         ),
    .B_EXT             ( B_EXT_CFG         ),
    .M_EXT             ( M_EXT_CFG         ),
    .DEBUG             ( DEBUG             ),
    .DM_REGION_START   ( DM_REGION_START   ),
    .DM_REGION_END     ( DM_REGION_END     ),
    .DBG_NUM_TRIGGERS  ( DBG_NUM_TRIGGERS  ),
    .CLIC              ( CLIC              ),
    .CLIC_ID_WIDTH     ( CLIC_ID_WIDTH     ),
    .X_EXT             ( 1'b0              ),
    .NUM_MHPMCOUNTERS  ( NUM_MHPMCOUNTERS  )
  ) u_cv32e40x_core (
    .clk_i               ( clk_i                 ),
    .rst_ni              ( core_rst_ni           ),
    .scan_cg_en_i        ( scan_cg_en_i          ),

    .boot_addr_i         ( boot_addr_i           ),
    .dm_exception_addr_i ( eff_dm_exception_addr ),
    .dm_halt_addr_i      ( eff_dm_halt_addr      ),
    .mhartid_i           ( mhartid_i             ),
    .mimpid_patch_i      ( mimpid_patch_i        ),
    .mtvec_addr_i        ( mtvec_addr_i          ),

    .instr_req_o         ( core_instr_req        ),
    .instr_gnt_i         ( core_instr_gnt        ),
    .instr_rvalid_i      ( core_instr_rvalid     ),
    .instr_addr_o        ( core_instr_addr       ),
    .instr_memtype_o     ( core_instr_memtype    ),
    .instr_prot_o        ( core_instr_prot       ),
    .instr_dbg_o         ( core_instr_dbg        ),
    .instr_rdata_i       ( core_instr_rdata      ),
    .instr_err_i         ( core_instr_err        ),

    .data_req_o          ( core_data_req         ),
    .data_gnt_i          ( core_data_gnt         ),
    .data_rvalid_i       ( core_data_rvalid      ),
    .data_addr_o         ( core_data_addr        ),
    .data_be_o           ( core_data_be          ),
    .data_we_o           ( core_data_we          ),
    .data_wdata_o        ( core_data_wdata       ),
    .data_memtype_o      ( core_data_memtype     ),
    .data_prot_o         ( core_data_prot        ),
    .data_dbg_o          ( core_data_dbg         ),
    .data_atop_o         ( core_data_atop        ),
    .data_rdata_i        ( core_data_rdata       ),
    .data_err_i          ( core_data_err         ),
    .data_exokay_i       ( core_data_exokay      ),

    .mcycle_o            ( mcycle_o              ),
    .time_i              ( eff_time              ),

    .xif_compressed_if   ( ext_if.cpu_compressed ),
    .xif_issue_if        ( ext_if.cpu_issue      ),
    .xif_commit_if       ( ext_if.cpu_commit     ),
    .xif_mem_if          ( ext_if.cpu_mem        ),
    .xif_mem_result_if   ( ext_if.cpu_mem_result ),
    .xif_result_if       ( ext_if.cpu_result     ),

    .irq_i               ( eff_irq               ),
    .wu_wfe_i            ( wu_wfe_i              ),

    .clic_irq_i          ( clic_irq_i            ),
    .clic_irq_id_i       ( clic_irq_id_i         ),
    .clic_irq_level_i    ( clic_irq_level_i      ),
    .clic_irq_priv_i     ( clic_irq_priv_i       ),
    .clic_irq_shv_i      ( clic_irq_shv_i        ),

    .fencei_flush_req_o  ( fencei_flush_req_o    ),
    .fencei_flush_ack_i  ( fencei_flush_ack_i    ),

    .debug_req_i         ( eff_debug_req         ),
    .debug_havereset_o   ( debug_havereset_o     ),
    .debug_running_o     ( debug_running_o       ),
    .debug_halted_o      ( debug_halted_o        ),
    .debug_pc_valid_o    ( debug_pc_valid_o      ),
    .debug_pc_o          ( debug_pc_o            ),

    .fetch_enable_i      ( fetch_enable_i        ),
    .core_sleep_o        ( core_sleep_o          )
  );

endmodule : cv32e40x_pf_subsys
