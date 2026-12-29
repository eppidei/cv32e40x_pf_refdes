// RISC-V & Microchip Mi-V Compatible Core-Local Interruptor / Timer (CLINT)
//
// Memory Map (64 KB window, default base 0x0200_0000, matching MIV_RV32 & RISC-V CLINT):
//   Base + 0x0000 : MSIP            (32-bit R/W, bit[0] -> Machine Software Interrupt irq[3])
//   Base + 0x4000 : MTIMECMP_L      (32-bit R/W, reset 0xFFFF_FFFF)
//   Base + 0x4004 : MTIMECMP_H      (32-bit R/W, reset 0xFFFF_FFFF)
//                   (mtime >= mtimecmp asserts Machine Timer Interrupt irq[7])
//   Base + 0x5000 : MTIME_PRESCALER (32-bit R/W, reset 100 matching MIV_RV32 v3.x;
//                   0 or 1 = increment mtime every clk_i cycle; N >= 2 = every N cycles)
//   Base + 0xBFF8 : MTIME_L         (32-bit R/W, reset 0x0000_0000)
//   Base + 0xBFFC : MTIME_H         (32-bit R/W, reset 0x0000_0000)
//                   (64-bit mtime_o also drives cv32e40x_core.time_i for rdtime/rdtimeh)

module cv32e40x_clint #(
  parameter logic [31:0] RESET_PRESCALER = 32'd100
) (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        stop_time_i,

  // 1-Cycle Registered OBI Slave Interface
  input  logic        clint_req_i,
  output logic        clint_gnt_o,
  input  logic [31:0] clint_addr_i,
  input  logic        clint_we_i,
  input  logic [ 3:0] clint_be_i,
  input  logic [31:0] clint_wdata_i,
  output logic        clint_rvalid_o,
  output logic [31:0] clint_rdata_o,

  // Interrupt & Time Outputs to CV32E40X Core
  output logic        msip_o,
  output logic        mtip_o,
  output logic [63:0] mtime_o
);

  localparam logic [15:0] REG_MSIP            = 16'h0000;
  localparam logic [15:0] REG_MTIMECMP_L      = 16'h4000;
  localparam logic [15:0] REG_MTIMECMP_H      = 16'h4004;
  localparam logic [15:0] REG_MTIME_PRESCALER = 16'h5000;
  localparam logic [15:0] REG_MTIME_L         = 16'hBFF8;
  localparam logic [15:0] REG_MTIME_H         = 16'hBFFC;

  function automatic logic [31:0] apply_be32(
    input logic [31:0] old_val,
    input logic [31:0] wr_val,
    input logic [ 3:0] be
  );
    logic [31:0] res;
    res[ 7: 0] = be[0] ? wr_val[ 7: 0] : old_val[ 7: 0];
    res[15: 8] = be[1] ? wr_val[15: 8] : old_val[15: 8];
    res[23:16] = be[2] ? wr_val[23:16] : old_val[23:16];
    res[31:24] = be[3] ? wr_val[31:24] : old_val[31:24];
    return res;
  endfunction

  logic        msip_q, msip_n;
  logic [63:0] mtimecmp_q, mtimecmp_n;
  logic [31:0] prescaler_q, prescaler_n;
  logic [31:0] prescale_cnt_q, prescale_cnt_n;
  logic [63:0] mtime_q, mtime_n;
  logic        mtip_q;

  logic        rvalid_q;
  logic [31:0] rdata_q, rdata_n;

  logic [15:0] word_offset;
  logic        accept_req;
  logic        wr_fire;
  logic        tick_fire;
  logic        mtime_lo_wrap;

  assign clint_gnt_o = clint_req_i;
  assign accept_req  = clint_req_i && clint_gnt_o;
  assign wr_fire     = accept_req && clint_we_i;
  assign word_offset = {clint_addr_i[15:2], 2'b00};

  // Prescaler tick generation:
  // prescaler_q <= 1 -> tick on every clock cycle
  // prescaler_q >= 2 -> tick once every prescaler_q clock cycles
  assign tick_fire     = !stop_time_i && ((prescaler_q <= 32'd1) || (prescale_cnt_q >= (prescaler_q - 32'd1)));
  assign mtime_lo_wrap = (mtime_q[31:0] == 32'hFFFF_FFFF);

  always_comb begin
    msip_n         = msip_q;
    mtimecmp_n     = mtimecmp_q;
    prescaler_n    = prescaler_q;
    prescale_cnt_n = prescale_cnt_q;
    mtime_n        = mtime_q;
    rdata_n        = 32'h0000_0000;

    // Default free-running prescaler + 64-bit mtime increment (split into two 32-bit carry chains)
    if (!stop_time_i) begin
      if (tick_fire) begin
        prescale_cnt_n = 32'd0;
        mtime_n[31:0]  = mtime_q[31:0] + 32'd1;
        if (mtime_lo_wrap) begin
          mtime_n[63:32] = mtime_q[63:32] + 32'd1;
        end
      end else begin
        prescale_cnt_n = prescale_cnt_q + 32'd1;
      end
    end

    // Read mux
    if (accept_req && !clint_we_i) begin
      unique case (word_offset)
        REG_MSIP:            rdata_n = {31'd0, msip_q};
        REG_MTIMECMP_L:      rdata_n = mtimecmp_q[31:0];
        REG_MTIMECMP_H:      rdata_n = mtimecmp_q[63:32];
        REG_MTIME_PRESCALER: rdata_n = prescaler_q;
        REG_MTIME_L:         rdata_n = mtime_q[31:0];
        REG_MTIME_H:         rdata_n = mtime_q[63:32];
        default:             rdata_n = 32'h0000_0000;
      endcase
    end

    // Write decode (overrides counter update if software writes MTIME/PRESCALER)
    if (wr_fire) begin
      unique case (word_offset)
        REG_MSIP: begin
          if (clint_be_i[0]) begin
            msip_n = clint_wdata_i[0];
          end
        end
        REG_MTIMECMP_L: begin
          mtimecmp_n[31:0] = apply_be32(mtimecmp_q[31:0], clint_wdata_i, clint_be_i);
        end
        REG_MTIMECMP_H: begin
          mtimecmp_n[63:32] = apply_be32(mtimecmp_q[63:32], clint_wdata_i, clint_be_i);
        end
        REG_MTIME_PRESCALER: begin
          prescaler_n    = apply_be32(prescaler_q, clint_wdata_i, clint_be_i);
          prescale_cnt_n = 32'd0;
        end
        REG_MTIME_L: begin
          mtime_n[31:0]  = apply_be32(mtime_q[31:0], clint_wdata_i, clint_be_i);
          prescale_cnt_n = 32'd0;
        end
        REG_MTIME_H: begin
          mtime_n[63:32] = apply_be32(mtime_q[63:32], clint_wdata_i, clint_be_i);
        end
        default: ;
      endcase
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      msip_q         <= 1'b0;
      mtimecmp_q     <= 64'hFFFF_FFFF_FFFF_FFFF;
      prescaler_q    <= RESET_PRESCALER;
      prescale_cnt_q <= 32'd0;
      mtime_q        <= 64'd0;
      mtip_q         <= 1'b0;
      rvalid_q       <= 1'b0;
      rdata_q        <= 32'h0000_0000;
    end else begin
      msip_q         <= msip_n;
      mtimecmp_q     <= mtimecmp_n;
      prescaler_q    <= prescaler_n;
      prescale_cnt_q <= prescale_cnt_n;
      mtime_q        <= mtime_n;
      mtip_q         <= (mtime_n >= mtimecmp_n);
      rvalid_q       <= accept_req;
      if (accept_req) begin
        rdata_q <= rdata_n;
      end
    end
  end

  assign clint_rvalid_o = rvalid_q;
  assign clint_rdata_o  = rdata_q;
  assign msip_o         = msip_q;
  assign mtip_o         = mtip_q;
  assign mtime_o        = mtime_q;

  wire _unused_addr = &{1'b0, clint_addr_i[31:16], clint_addr_i[1:0]};

endmodule : cv32e40x_clint
