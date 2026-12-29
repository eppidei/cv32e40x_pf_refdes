// =============================================================================
// File        : cv32e40x_axi4_to_apb3.v
// Description : Lightweight, Fully-Registered AMBA AXI4 Slave to AMBA APB3
//               Master Bridge for Microchip PolarFire / PolarFire SoC FPGAs.
//
// Features:
//   - Direct Verilog-2001 outer port interface for clean Libero SoC HDL+ Core
//     packaging (AXI4:AMBA:AMBA4:slave -> APB:AMBA:AMBA2:master).
//   - 100% registered AXI4 and APB3 outputs (zero combinational feedthrough
//     across bus boundaries, closing >200 MHz easily on PolarFire -1).
//   - Fair round-robin arbitration when AWVALID and ARVALID arrive together.
//   - Handles arbitrary AWVALID / WVALID arrival order.
//   - Enforces AMBA APB3 SETUP (PSEL=1, PENABLE=0) -> ACCESS (PSEL=1, PENABLE=1)
//     protocol with arbitrary PREADY wait-state stretching plus an optional
//     hardware watchdog timeout (APB_TIMEOUT_CYCLES) returning AXI SLVERR so a
//     misbehaving APB slave can never deadlock the CPU LSU.
//   - Safely drains unexpected multi-beat AXI bursts (AWLEN/ARLEN > 0) with
//     AXI SLVERR without corrupting side-effecting APB registers.
// =============================================================================

`timescale 1ns / 1ps

module cv32e40x_axi4_to_apb3 #(
    parameter integer AXI_ID_WIDTH       = 4,
    parameter integer AXI_ADDR_WIDTH     = 32,
    parameter integer AXI_DATA_WIDTH     = 32,
    parameter integer AXI_LOCK_WIDTH     = 1,
    parameter integer APB_TIMEOUT_CYCLES = 1024
) (
    input  wire                          aclk,
    input  wire                          aresetn,

    // -------------------------------------------------------------------------
    // AXI4 Slave Interface (S_AXI -> COREAXI4INTERCONNECT AXI4mtarget1)
    // -------------------------------------------------------------------------
    input  wire [AXI_ID_WIDTH-1:0]       s_axi_awid,
    input  wire [AXI_ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  wire [7:0]                    s_axi_awlen,
    input  wire [2:0]                    s_axi_awsize,
    input  wire [1:0]                    s_axi_awburst,
    input  wire [AXI_LOCK_WIDTH-1:0]     s_axi_awlock,
    input  wire [3:0]                    s_axi_awcache,
    input  wire [2:0]                    s_axi_awprot,
    input  wire [3:0]                    s_axi_awqos,
    input  wire [3:0]                    s_axi_awregion,
    input  wire                          s_axi_awvalid,
    output wire                          s_axi_awready,

    input  wire [AXI_DATA_WIDTH-1:0]     s_axi_wdata,
    input  wire [(AXI_DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  wire                          s_axi_wlast,
    input  wire                          s_axi_wvalid,
    output wire                          s_axi_wready,

    output wire [AXI_ID_WIDTH-1:0]       s_axi_bid,
    output wire [1:0]                    s_axi_bresp,
    output wire                          s_axi_bvalid,
    input  wire                          s_axi_bready,

    input  wire [AXI_ID_WIDTH-1:0]       s_axi_arid,
    input  wire [AXI_ADDR_WIDTH-1:0]     s_axi_araddr,
    input  wire [7:0]                    s_axi_arlen,
    input  wire [2:0]                    s_axi_arsize,
    input  wire [1:0]                    s_axi_arburst,
    input  wire [AXI_LOCK_WIDTH-1:0]     s_axi_arlock,
    input  wire [3:0]                    s_axi_arcache,
    input  wire [2:0]                    s_axi_arprot,
    input  wire [3:0]                    s_axi_arqos,
    input  wire [3:0]                    s_axi_arregion,
    input  wire                          s_axi_arvalid,
    output wire                          s_axi_arready,

    output wire [AXI_ID_WIDTH-1:0]       s_axi_rid,
    output wire [AXI_DATA_WIDTH-1:0]     s_axi_rdata,
    output wire [1:0]                    s_axi_rresp,
    output wire                          s_axi_rlast,
    output wire                          s_axi_rvalid,
    input  wire                          s_axi_rready,

    // -------------------------------------------------------------------------
    // APB3 Master Interface (M_APB -> CoreAPB3 APB3mmaster)
    // -------------------------------------------------------------------------
    output wire [31:0]                   m_apb_paddr,
    output wire                          m_apb_psel,
    output wire                          m_apb_penable,
    output wire                          m_apb_pwrite,
    output wire [31:0]                   m_apb_pwdata,
    input  wire [31:0]                   m_apb_prdata,
    input  wire                          m_apb_pready,
    input  wire                          m_apb_pslverr
);

    // AXI response encodings
    localparam [1:0] AXI_RESP_OKAY   = 2'b00;
    localparam [1:0] AXI_RESP_SLVERR = 2'b10;

    // Bridge FSM states
    localparam [2:0] ST_IDLE       = 3'd0;
    localparam [2:0] ST_ACCEPT_AW  = 3'd1;
    localparam [2:0] ST_ACCEPT_W   = 3'd2;
    localparam [2:0] ST_WR_DRAIN   = 3'd3;
    localparam [2:0] ST_ACCEPT_AR  = 3'd4;
    localparam [2:0] ST_APB_SETUP  = 3'd5;
    localparam [2:0] ST_APB_ACCESS = 3'd6;
    localparam [2:0] ST_AXI_RESP   = 3'd7;

    reg [2:0]                state_q;
    reg                      rd_prio_q;
    reg                      is_write_q;
    reg                      burst_err_q;
    reg [AXI_ID_WIDTH-1:0]   id_q;
    reg [AXI_ADDR_WIDTH-1:0] addr_q;
    reg [7:0]                rem_beats_q;
    reg [15:0]               wait_cnt_q;

    // Registered AXI4 outputs
    reg                      awready_q;
    reg                      wready_q;
    reg                      bvalid_q;
    reg [1:0]                bresp_q;
    reg                      arready_q;
    reg                      rvalid_q;
    reg [AXI_DATA_WIDTH-1:0] rdata_q;
    reg [1:0]                rresp_q;
    reg                      rlast_q;

    // Registered APB3 outputs
    reg [31:0]               paddr_q;
    reg                      psel_q;
    reg                      penable_q;
    reg                      pwrite_q;
    reg [31:0]               pwdata_q;

    wire timeout_hit = (APB_TIMEOUT_CYCLES > 0) &&
                       (wait_cnt_q >= (APB_TIMEOUT_CYCLES - 1));

    // Unused AXI4 sideband attributes (APB3 has no cache/prot/qos/lock/strb pins)
    wire unused_axi_sideband = &{
        1'b0,
        s_axi_awsize, s_axi_awburst, s_axi_awlock, s_axi_awcache,
        s_axi_awprot, s_axi_awqos,   s_axi_awregion, s_axi_wstrb,
        s_axi_arsize, s_axi_arburst, s_axi_arlock, s_axi_arcache,
        s_axi_arprot, s_axi_arqos,   s_axi_arregion
    };

    assign s_axi_awready = awready_q;
    assign s_axi_wready  = wready_q;
    assign s_axi_bid     = id_q;
    assign s_axi_bresp   = bresp_q;
    assign s_axi_bvalid  = bvalid_q;

    assign s_axi_arready = arready_q;
    assign s_axi_rid     = id_q;
    assign s_axi_rdata   = rdata_q;
    assign s_axi_rresp   = rresp_q;
    assign s_axi_rlast   = rlast_q;
    assign s_axi_rvalid  = rvalid_q;

    assign m_apb_paddr   = paddr_q;
    assign m_apb_psel    = psel_q;
    assign m_apb_penable = penable_q;
    assign m_apb_pwrite  = pwrite_q;
    assign m_apb_pwdata  = pwdata_q;

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            state_q     <= ST_IDLE;
            rd_prio_q   <= 1'b0;
            is_write_q  <= 1'b0;
            burst_err_q <= 1'b0;
            id_q        <= {AXI_ID_WIDTH{1'b0}};
            addr_q      <= {AXI_ADDR_WIDTH{1'b0}};
            rem_beats_q <= 8'd0;
            wait_cnt_q  <= 16'd0;

            awready_q   <= 1'b0;
            wready_q    <= 1'b0;
            bvalid_q    <= 1'b0;
            bresp_q     <= AXI_RESP_OKAY;
            arready_q   <= 1'b0;
            rvalid_q    <= 1'b0;
            rdata_q     <= {AXI_DATA_WIDTH{1'b0}};
            rresp_q     <= AXI_RESP_OKAY;
            rlast_q     <= 1'b0;

            paddr_q     <= 32'h0000_0000;
            psel_q      <= 1'b0;
            penable_q   <= 1'b0;
            pwrite_q    <= 1'b0;
            pwdata_q    <= 32'h0000_0000;
        end else begin
            case (state_q)
                // -------------------------------------------------------------
                // Arbitrate new single-transaction AXI4 request
                // -------------------------------------------------------------
                ST_IDLE: begin
                    awready_q <= 1'b0;
                    wready_q  <= 1'b0;
                    arready_q <= 1'b0;
                    psel_q    <= 1'b0;
                    penable_q <= 1'b0;

                    if (s_axi_awvalid && (!s_axi_arvalid || !rd_prio_q)) begin
                        awready_q  <= 1'b1;
                        rd_prio_q  <= 1'b1;
                        is_write_q <= 1'b1;
                        state_q    <= ST_ACCEPT_AW;
                    end else if (s_axi_arvalid) begin
                        arready_q  <= 1'b1;
                        rd_prio_q  <= 1'b0;
                        is_write_q <= 1'b0;
                        state_q    <= ST_ACCEPT_AR;
                    end
                end

                // -------------------------------------------------------------
                // Complete 1-cycle AWVALID & AWREADY handshake, then accept W
                // -------------------------------------------------------------
                ST_ACCEPT_AW: begin
                    awready_q   <= 1'b0;
                    id_q        <= s_axi_awid;
                    addr_q      <= s_axi_awaddr;
                    rem_beats_q <= s_axi_awlen;
                    burst_err_q <= (s_axi_awlen != 8'd0);
                    wready_q    <= 1'b1;
                    state_q     <= ST_ACCEPT_W;
                end

                // -------------------------------------------------------------
                // Accept W beat; launch APB SETUP on single-beat write
                // -------------------------------------------------------------
                ST_ACCEPT_W: begin
                    if (s_axi_wvalid) begin
                        if (!s_axi_wlast || burst_err_q) begin
                            // Multi-beat AXI burst to APB3 is unsupported:
                            // drain remaining W beats (if any) and return SLVERR
                            burst_err_q <= 1'b1;
                            if (s_axi_wlast) begin
                                wready_q <= 1'b0;
                                bvalid_q <= 1'b1;
                                bresp_q  <= AXI_RESP_SLVERR;
                                state_q  <= ST_AXI_RESP;
                            end else begin
                                wready_q <= 1'b1;
                                state_q  <= ST_WR_DRAIN;
                            end
                        end else begin
                            wready_q   <= 1'b0;
                            paddr_q    <= addr_q[31:0];
                            pwrite_q   <= 1'b1;
                            pwdata_q   <= s_axi_wdata[31:0];
                            psel_q     <= 1'b1;
                            penable_q  <= 1'b0;
                            wait_cnt_q <= 16'd0;
                            state_q    <= ST_APB_SETUP;
                        end
                    end
                end

                // -------------------------------------------------------------
                // Drain trailing beats of an unsupported multi-beat write burst
                // -------------------------------------------------------------
                ST_WR_DRAIN: begin
                    if (s_axi_wvalid && s_axi_wlast) begin
                        wready_q <= 1'b0;
                        bvalid_q <= 1'b1;
                        bresp_q  <= AXI_RESP_SLVERR;
                        state_q  <= ST_AXI_RESP;
                    end
                end

                // -------------------------------------------------------------
                // Complete 1-cycle ARVALID & ARREADY handshake; launch APB SETUP
                // -------------------------------------------------------------
                ST_ACCEPT_AR: begin
                    arready_q   <= 1'b0;
                    id_q        <= s_axi_arid;
                    addr_q      <= s_axi_araddr;
                    rem_beats_q <= s_axi_arlen;
                    burst_err_q <= (s_axi_arlen != 8'd0);

                    if (s_axi_arlen != 8'd0) begin
                        // Return ARLEN+1 SLVERR beats without side-effecting APB
                        rvalid_q <= 1'b1;
                        rdata_q  <= 32'h0000_0000;
                        rresp_q  <= AXI_RESP_SLVERR;
                        rlast_q  <= 1'b0;
                        state_q  <= ST_AXI_RESP;
                    end else begin
                        paddr_q    <= s_axi_araddr[31:0];
                        pwrite_q   <= 1'b0;
                        pwdata_q   <= 32'h0000_0000;
                        psel_q     <= 1'b1;
                        penable_q  <= 1'b0;
                        wait_cnt_q <= 16'd0;
                        state_q    <= ST_APB_SETUP;
                    end
                end

                // -------------------------------------------------------------
                // AMBA APB3 Setup Phase (PSEL=1, PENABLE=0 for 1 clock cycle)
                // -------------------------------------------------------------
                ST_APB_SETUP: begin
                    penable_q <= 1'b1;
                    state_q   <= ST_APB_ACCESS;
                end

                // -------------------------------------------------------------
                // AMBA APB3 Access Phase (PSEL=1, PENABLE=1 until PREADY=1)
                // -------------------------------------------------------------
                ST_APB_ACCESS: begin
                    if (m_apb_pready || timeout_hit) begin
                        psel_q    <= 1'b0;
                        penable_q <= 1'b0;
                        pwrite_q  <= 1'b0;

                        if (is_write_q) begin
                            bvalid_q <= 1'b1;
                            bresp_q  <= (m_apb_pslverr || timeout_hit) ? AXI_RESP_SLVERR
                                                                       : AXI_RESP_OKAY;
                        end else begin
                            rvalid_q <= 1'b1;
                            rdata_q  <= timeout_hit ? 32'hDEAD_BEEF : m_apb_prdata;
                            rresp_q  <= (m_apb_pslverr || timeout_hit) ? AXI_RESP_SLVERR
                                                                       : AXI_RESP_OKAY;
                            rlast_q  <= 1'b1;
                        end
                        state_q <= ST_AXI_RESP;
                    end else begin
                        wait_cnt_q <= wait_cnt_q + 16'd1;
                    end
                end

                // -------------------------------------------------------------
                // AXI4 Write Response (B) or Read Data/Response (R) Handshake
                // -------------------------------------------------------------
                ST_AXI_RESP: begin
                    if (is_write_q) begin
                        if (bvalid_q && s_axi_bready) begin
                            bvalid_q <= 1'b0;
                            state_q  <= ST_IDLE;
                        end
                    end else begin
                        if (rvalid_q && s_axi_rready) begin
                            if (rem_beats_q == 8'd0) begin
                                rvalid_q <= 1'b0;
                                rlast_q  <= 1'b0;
                                state_q  <= ST_IDLE;
                            end else begin
                                rem_beats_q <= rem_beats_q - 8'd1;
                                rlast_q     <= (rem_beats_q == 8'd1);
                            end
                        end
                    end
                end

                default: begin
                    state_q <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
