// OBI v1.5 to AMBA AXI4 Master Bridge for CV32E40X on PolarFire / PolarFire SoC.
//
// Features:
// - Registered AXI4 address/write-data outputs (zero combinational loop between
//   OBI req/gnt and AXI VALID/READY; clean timing into CoreAXI4Interconnect & PF_SRAM).
// - Supports up to 2 outstanding pipelined reads (all with AXI ID = 0 for strict
//   in-order R channel responses, matching CV32E40X IF/LSU OBI semantics).
// - Enforces read/write serialization on the Data master so AXI independent R and B
//   channels can never return out of program order relative to CV32E40X's LSU filter.
// - Accurate narrow & word transfer sizing (AxSIZE / AxADDR / WSTRB) for 8/16/32-bit
//   and split misaligned accesses.

module cv32e40x_obi_to_axi4 #(
  parameter int unsigned AXI_ID_WIDTH   = 4,
  parameter int unsigned AXI_LOCK_WIDTH = 1,
  parameter bit          READ_ONLY      = 1'b0
) (
  input  logic                      clk_i,
  input  logic                      rst_ni,

  // OBI Slave side (from CV32E40X core or DM demux)
  input  logic                      obi_req_i,
  output logic                      obi_gnt_o,
  input  logic [31:0]               obi_addr_i,
  input  logic                      obi_we_i,
  input  logic [ 3:0]               obi_be_i,
  input  logic [31:0]               obi_wdata_i,
  input  logic [ 1:0]               obi_memtype_i, // [1]=cacheable, [0]=bufferable
  input  logic [ 2:0]               obi_prot_i,    // [0]=data/instr(1=instr? OBI: [0]=data(0)/instr? see below), [2:1]=priv
  input  logic [ 5:0]               obi_atop_i,
  output logic                      obi_rvalid_o,
  output logic [31:0]               obi_rdata_o,
  output logic                      obi_err_o,
  output logic                      obi_exokay_o,
  output logic                      busy_o,

  // AMBA AXI4 Master interface
  output logic [AXI_ID_WIDTH-1:0]   m_axi_awid_o,
  output logic [31:0]               m_axi_awaddr_o,
  output logic [ 7:0]               m_axi_awlen_o,
  output logic [ 2:0]               m_axi_awsize_o,
  output logic [ 1:0]               m_axi_awburst_o,
  output logic [AXI_LOCK_WIDTH-1:0] m_axi_awlock_o,
  output logic [ 3:0]               m_axi_awcache_o,
  output logic [ 2:0]               m_axi_awprot_o,
  output logic [ 3:0]               m_axi_awqos_o,
  output logic [ 3:0]               m_axi_awregion_o,
  output logic                      m_axi_awvalid_o,
  input  logic                      m_axi_awready_i,

  output logic [31:0]               m_axi_wdata_o,
  output logic [ 3:0]               m_axi_wstrb_o,
  output logic                      m_axi_wlast_o,
  output logic                      m_axi_wvalid_o,
  input  logic                      m_axi_wready_i,

  input  logic [AXI_ID_WIDTH-1:0]   m_axi_bid_i,
  input  logic [ 1:0]               m_axi_bresp_i,
  input  logic                      m_axi_bvalid_i,
  output logic                      m_axi_bready_o,

  output logic [AXI_ID_WIDTH-1:0]   m_axi_arid_o,
  output logic [31:0]               m_axi_araddr_o,
  output logic [ 7:0]               m_axi_arlen_o,
  output logic [ 2:0]               m_axi_arsize_o,
  output logic [ 1:0]               m_axi_arburst_o,
  output logic [AXI_LOCK_WIDTH-1:0] m_axi_arlock_o,
  output logic [ 3:0]               m_axi_arcache_o,
  output logic [ 2:0]               m_axi_arprot_o,
  output logic [ 3:0]               m_axi_arqos_o,
  output logic [ 3:0]               m_axi_arregion_o,
  output logic                      m_axi_arvalid_o,
  input  logic                      m_axi_arready_i,

  input  logic [AXI_ID_WIDTH-1:0]   m_axi_rid_i,
  input  logic [31:0]               m_axi_rdata_i,
  input  logic [ 1:0]               m_axi_rresp_i,
  input  logic                      m_axi_rlast_i,
  input  logic                      m_axi_rvalid_i,
  output logic                      m_axi_rready_o
);

  // Exclusive access detection (LR/SC encoded in OBI atop[5:0]: 6'b011010=LR, 6'b011101=SC)
  // Note: atop[5] == 0 and atop[4:3] == 2'b11 in OpenHW OBI v1.5 indicates LR/SC exclusive op.
  logic is_excl_req;
  assign is_excl_req = (!READ_ONLY) && (obi_atop_i[5:3] == 3'b011);

  // Derive natural AXI4 size & aligned byte address from OBI byte-enables
  logic [ 2:0] req_axsize;
  logic [31:0] req_axaddr;

  always_comb begin
    if (READ_ONLY) begin
      req_axsize = 3'b010; // 32-bit word instruction fetch
      req_axaddr = {obi_addr_i[31:2], 2'b00};
    end else begin
      unique case (obi_be_i)
        4'b0001: begin req_axsize = 3'b000; req_axaddr = {obi_addr_i[31:2], 2'b00}; end
        4'b0010: begin req_axsize = 3'b000; req_axaddr = {obi_addr_i[31:2], 2'b01}; end
        4'b0100: begin req_axsize = 3'b000; req_axaddr = {obi_addr_i[31:2], 2'b10}; end
        4'b1000: begin req_axsize = 3'b000; req_axaddr = {obi_addr_i[31:2], 2'b11}; end
        4'b0011: begin req_axsize = 3'b001; req_axaddr = {obi_addr_i[31:2], 2'b00}; end
        4'b1100: begin req_axsize = 3'b001; req_axaddr = {obi_addr_i[31:2], 2'b10}; end
        default: begin req_axsize = 3'b010; req_axaddr = {obi_addr_i[31:2], 2'b00}; end
      endcase
    end
  end

  // Map OBI memtype/prot to AXI4 AxCACHE & AxPROT
  // OBI prot[2:1]: privilege (11=M-mode -> privileged=1), prot[0]: 0=instruction, 1=data in OBI;
  // AXI4 AxPROT: [2]=1(instr)/0(data), [1]=non-secure(0), [0]=privileged(1=M-mode)
  logic [3:0] req_axcache;
  logic [2:0] req_axprot;
  assign req_axcache = {2'b00, obi_memtype_i[1], obi_memtype_i[0]};
  assign req_axprot  = {READ_ONLY ? 1'b1 : ~obi_prot_i[0], 1'b0, obi_prot_i[2]};

  // Request channel registers & tracking state
  logic        arvalid_q;
  logic        awvalid_q;
  logic        wvalid_q;
  logic [31:0] addr_q;
  logic [ 2:0] size_q;
  logic [ 3:0] cache_q;
  logic [ 2:0] prot_q;
  logic        lock_q;
  logic [31:0] wdata_q;
  logic [ 3:0] wstrb_q;

  logic [ 1:0] outstanding_cnt_q;
  logic        inflight_write_q;

  logic req_channels_busy;
  logic eff_we;
  logic can_accept_read;
  logic can_accept_write;

  assign eff_we            = READ_ONLY ? 1'b0 : obi_we_i;
  assign req_channels_busy = arvalid_q | awvalid_q | wvalid_q;

  // Read allowed when request buffer free, no write in flight, and < 2 reads outstanding
  assign can_accept_read   = !req_channels_busy && !inflight_write_q && (outstanding_cnt_q < 2'd2);
  // Write allowed when request buffer free and 0 transactions in flight
  assign can_accept_write  = (!READ_ONLY) && !req_channels_busy && (outstanding_cnt_q == 2'd0);

  assign obi_gnt_o = obi_req_i && (eff_we ? can_accept_write : can_accept_read);

  logic accept_req;
  logic r_fire;
  logic b_fire;
  logic resp_fire;

  assign accept_req = obi_req_i && obi_gnt_o;
  assign r_fire     = m_axi_rvalid_i && m_axi_rready_o;
  assign b_fire     = (!READ_ONLY) && m_axi_bvalid_i && m_axi_bready_o;
  assign resp_fire  = r_fire || b_fire;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      arvalid_q         <= 1'b0;
      awvalid_q         <= 1'b0;
      wvalid_q          <= 1'b0;
      addr_q            <= 32'h0;
      size_q            <= 3'b010;
      cache_q           <= 4'h0;
      prot_q            <= 3'h0;
      lock_q            <= 1'b0;
      wdata_q           <= 32'h0;
      wstrb_q           <= 4'h0;
      outstanding_cnt_q <= 2'd0;
      inflight_write_q  <= 1'b0;
    end else begin
      // Clear individual AXI request valid flags on handshake
      if (arvalid_q && m_axi_arready_i) begin
        arvalid_q <= 1'b0;
      end
      if (!READ_ONLY) begin
        if (awvalid_q && m_axi_awready_i) begin
          awvalid_q <= 1'b0;
        end
        if (wvalid_q && m_axi_wready_i) begin
          wvalid_q <= 1'b0;
        end
      end

      // Latch new granted OBI transaction
      if (accept_req) begin
        addr_q  <= req_axaddr;
        size_q  <= req_axsize;
        cache_q <= req_axcache;
        prot_q  <= req_axprot;
        lock_q  <= is_excl_req;
        if (eff_we) begin
          awvalid_q        <= 1'b1;
          wvalid_q         <= 1'b1;
          wdata_q          <= obi_wdata_i;
          wstrb_q          <= obi_be_i;
          inflight_write_q <= 1'b1;
        end else begin
          arvalid_q        <= 1'b1;
        end
      end else if (b_fire) begin
        inflight_write_q <= 1'b0;
      end

      // Update outstanding transaction counter
      unique case ({accept_req, resp_fire})
        2'b10:   outstanding_cnt_q <= outstanding_cnt_q + 2'd1;
        2'b01:   outstanding_cnt_q <= outstanding_cnt_q - 2'd1;
        default: outstanding_cnt_q <= outstanding_cnt_q;
      endcase
    end
  end

  assign busy_o = (outstanding_cnt_q != 2'd0) || req_channels_busy;

  // ---------------------------------------------------------------------------
  // AXI4 Read Channels
  // ---------------------------------------------------------------------------
  assign m_axi_arid_o     = '0;
  assign m_axi_araddr_o   = addr_q;
  assign m_axi_arlen_o    = 8'd0;    // Single-beat transfer
  assign m_axi_arsize_o   = size_q;
  assign m_axi_arburst_o  = 2'b01;   // INCR
  always_comb begin
    m_axi_arlock_o    = '0;
    m_axi_arlock_o[0] = lock_q;
  end
  assign m_axi_arcache_o  = cache_q;
  assign m_axi_arprot_o   = prot_q;
  assign m_axi_arqos_o    = 4'h0;
  assign m_axi_arregion_o = 4'h0;
  assign m_axi_arvalid_o  = arvalid_q;

  assign m_axi_rready_o   = (outstanding_cnt_q != 2'd0) && !inflight_write_q;

  // ---------------------------------------------------------------------------
  // AXI4 Write Channels
  // ---------------------------------------------------------------------------
  generate
    if (READ_ONLY) begin : gen_read_only_tieoff
      assign m_axi_awid_o     = '0;
      assign m_axi_awaddr_o   = 32'h0;
      assign m_axi_awlen_o    = 8'd0;
      assign m_axi_awsize_o   = 3'b010;
      assign m_axi_awburst_o  = 2'b01;
      assign m_axi_awlock_o   = '0;
      assign m_axi_awcache_o  = 4'h0;
      assign m_axi_awprot_o   = 3'h0;
      assign m_axi_awqos_o    = 4'h0;
      assign m_axi_awregion_o = 4'h0;
      assign m_axi_awvalid_o  = 1'b0;

      assign m_axi_wdata_o    = 32'h0;
      assign m_axi_wstrb_o    = 4'h0;
      assign m_axi_wlast_o    = 1'b0;
      assign m_axi_wvalid_o   = 1'b0;

      assign m_axi_bready_o   = 1'b0;
    end else begin : gen_read_write
      assign m_axi_awid_o     = '0;
      assign m_axi_awaddr_o   = addr_q;
      assign m_axi_awlen_o    = 8'd0;    // Single-beat transfer
      assign m_axi_awsize_o   = size_q;
      assign m_axi_awburst_o  = 2'b01;   // INCR
      always_comb begin
        m_axi_awlock_o    = '0;
        m_axi_awlock_o[0] = lock_q;
      end
      assign m_axi_awcache_o  = cache_q;
      assign m_axi_awprot_o   = prot_q;
      assign m_axi_awqos_o    = 4'h0;
      assign m_axi_awregion_o = 4'h0;
      assign m_axi_awvalid_o  = awvalid_q;

      assign m_axi_wdata_o    = wdata_q;
      assign m_axi_wstrb_o    = wstrb_q;
      assign m_axi_wlast_o    = 1'b1;    // Single-beat transfer
      assign m_axi_wvalid_o   = wvalid_q;

      assign m_axi_bready_o   = (outstanding_cnt_q != 2'd0) && inflight_write_q;
    end
  endgenerate

  // ---------------------------------------------------------------------------
  // OBI Response Channel
  // ---------------------------------------------------------------------------
  assign obi_rvalid_o = resp_fire;
  assign obi_rdata_o  = m_axi_rdata_i;
  assign obi_err_o    = b_fire ? m_axi_bresp_i[1] : m_axi_rresp_i[1];
  assign obi_exokay_o = b_fire ? (m_axi_bresp_i == 2'b01) : (m_axi_rresp_i == 2'b01);

  wire _unused_axi = &{1'b0, m_axi_bid_i, m_axi_rid_i, m_axi_rlast_i,
                       obi_prot_i[1], obi_atop_i[2:0]};

endmodule : cv32e40x_obi_to_axi4
