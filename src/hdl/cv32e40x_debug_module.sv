// RISC-V External Debug Support v0.13.2 Execution-Based Debug Module (DM)
//
// Designed for single-hart CV32E40X (OpenOCD & SoftConsole compatible):
// - Supports haltreq, resumereq, hartreset/ndmreset, ackhavereset, single-hart discovery
// - 2 x 32-bit abstract data registers (data0..data1)
// - 8 x 32-bit Program Buffer (progbuf0..progbuf7) + implicit ebreak (impebreak = 1)
// - Hardware-synthesized Access Register abstract commands (32-bit GPRs x0..x31 & CSRs)
//   with postexec, aarpostincrement, and abstractauto (fast GDB bulk memory load/dump)
// - Memory-mapped inside [DM_REGION_START .. DM_REGION_END] with 1-cycle OBI slave
//   responses for Debug ROM, Abstract Micro-ROM, Program Buffer, Doorbells, and data0..1.
//
// Note: DM_REGION_START must be 4KB-aligned (DM_REGION_START[11:0] == 12'h000),
// which holds for the default 32'hF000_0000.

module cv32e40x_debug_module #(
  parameter logic [31:0] DM_REGION_START = 32'hF000_0000,
  parameter logic [31:0] DM_REGION_END   = 32'hF000_3FFF
) (
  input  logic        clk_i,
  input  logic        rst_ni,

  // DMI Slave interface (synchronous to clk_i, from cv32e40x_jtag_dtm)
  input  logic        dmi_req_valid_i,
  input  logic [ 6:0] dmi_req_addr_i,
  input  logic [31:0] dmi_req_data_i,
  input  logic [ 1:0] dmi_req_op_i,    // 1 = Read, 2 = Write
  output logic [31:0] dmi_resp_data_o,
  output logic [ 1:0] dmi_resp_stat_o, // 0 = OK

  // Hart Debug Control / Status interface (to/from cv32e40x_core)
  output logic        debug_req_o,
  input  logic        debug_havereset_i,
  input  logic        debug_running_i,
  input  logic        debug_halted_i,
  output logic [31:0] dm_halt_addr_o,
  output logic [31:0] dm_exception_addr_o,
  output logic        ndmreset_o,

  // OBI Instruction Slave (serves Debug ROM, Abstract Micro-ROM & Program Buffer)
  input  logic        dm_instr_req_i,
  output logic        dm_instr_gnt_o,
  input  logic [31:0] dm_instr_addr_i,
  output logic        dm_instr_rvalid_o,
  output logic [31:0] dm_instr_rdata_o,

  // OBI Data Slave (serves Doorbells, Flags, data0..1, progbuf0..7 & ROM reads)
  input  logic        dm_data_req_i,
  output logic        dm_data_gnt_o,
  input  logic [31:0] dm_data_addr_i,
  input  logic        dm_data_we_i,
  input  logic [ 3:0] dm_data_be_i,
  input  logic [31:0] dm_data_wdata_i,
  output logic        dm_data_rvalid_o,
  output logic [31:0] dm_data_rdata_o,

  // System Bus Access (SBA) OBI Master (zero-halt memory/MMIO read/write)
  output logic        sba_req_o,
  input  logic        sba_gnt_i,
  output logic [31:0] sba_addr_o,
  output logic        sba_we_o,
  output logic [ 3:0] sba_be_o,
  output logic [31:0] sba_wdata_o,
  input  logic        sba_rvalid_i,
  input  logic [31:0] sba_rdata_i,
  input  logic        sba_err_i
);

  // Entry addresses within DM_REGION_START
  assign dm_halt_addr_o      = {DM_REGION_START[31:12], 12'h000};
  assign dm_exception_addr_o = {DM_REGION_START[31:12], 12'h040};

  localparam logic [19:0] DM_UPPER20    = DM_REGION_START[31:12];
  localparam logic [ 4:0] REG_ZERO      = 5'd0;
  localparam logic [ 4:0] REG_T0        = 5'd5;
  localparam logic [ 4:0] REG_S0        = 5'd8;
  localparam logic [11:0] CSR_DSCRATCH0 = 12'h7B2;
  localparam logic [11:0] CSR_DSCRATCH1 = 12'h7B3;

  localparam logic [31:0] RV_NOP        = 32'h0000_0013;
  localparam logic [31:0] RV_EBREAK     = 32'h0010_0073;
  localparam logic [31:0] RV_DRET       = 32'h7B20_0073;

  // DMI Register Addresses (RISC-V Debug Spec v0.13)
  localparam logic [6:0] DMI_DATA0        = 7'h04;
  localparam logic [6:0] DMI_DATA1        = 7'h05;
  localparam logic [6:0] DMI_DMCONTROL    = 7'h10;
  localparam logic [6:0] DMI_DMSTATUS     = 7'h11;
  localparam logic [6:0] DMI_HARTINFO     = 7'h12;
  localparam logic [6:0] DMI_ABSTRACTCS   = 7'h16;
  localparam logic [6:0] DMI_COMMAND      = 7'h17;
  localparam logic [6:0] DMI_ABSTRACTAUTO = 7'h18;
  localparam logic [6:0] DMI_PROGBUF0     = 7'h20;
  localparam logic [6:0] DMI_PROGBUF7     = 7'h27;
  localparam logic [6:0] DMI_SBCS         = 7'h38;
  localparam logic [6:0] DMI_SBADDRESS0   = 7'h39;
  localparam logic [6:0] DMI_SBDATA0      = 7'h3C;
  localparam logic [6:0] DMI_HALTSUM0     = 7'h40;

  // RV32I / Zicsr instruction encoder helper functions
  function automatic logic [31:0] rv_lui(input logic [4:0] rd, input logic [19:0] imm20);
    rv_lui = {imm20, rd, 7'h37};
  endfunction

  function automatic logic [31:0] rv_lw(input logic [4:0] rd, input logic [4:0] rs1, input logic [11:0] imm12);
    rv_lw = {imm12, rs1, 3'b010, rd, 7'h03};
  endfunction

  function automatic logic [31:0] rv_sw(input logic [4:0] rs2, input logic [4:0] rs1, input logic [11:0] imm12);
    rv_sw = {imm12[11:5], rs2, rs1, 3'b010, imm12[4:0], 7'h23};
  endfunction

  function automatic logic [31:0] rv_andi(input logic [4:0] rd, input logic [4:0] rs1, input logic [11:0] imm12);
    rv_andi = {imm12, rs1, 3'b111, rd, 7'h13};
  endfunction

  function automatic logic [31:0] rv_csrw(input logic [11:0] csr, input logic [4:0] rs1);
    rv_csrw = {csr, rs1, 3'b001, 5'd0, 7'h73};
  endfunction

  function automatic logic [31:0] rv_csrr(input logic [4:0] rd, input logic [11:0] csr);
    rv_csrr = {csr, 5'd0, 3'b010, rd, 7'h73};
  endfunction

  function automatic logic [31:0] rv_beq(input logic [4:0] rs1, input logic [4:0] rs2, input logic signed [12:0] off13);
    rv_beq = {off13[12], off13[10:5], rs2, rs1, 3'b000, off13[4:1], off13[11], 7'h63};
  endfunction

  function automatic logic [31:0] rv_bne(input logic [4:0] rs1, input logic [4:0] rs2, input logic signed [12:0] off13);
    rv_bne = {off13[12], off13[10:5], rs2, rs1, 3'b001, off13[4:1], off13[11], 7'h63};
  endfunction

  function automatic logic [31:0] rv_jal(input logic [4:0] rd, input logic signed [20:0] off21);
    rv_jal = {off21[20], off21[10:1], off21[11], off21[19:12], rd, 7'h6F};
  endfunction

  // ---------------------------------------------------------------------------
  // DM State Registers
  // ---------------------------------------------------------------------------
  logic        dmactive_q;
  logic        haltreq_q;
  logic        ndmreset_q;
  logic [ 9:0] hartsel_q;
  logic        havereset_sticky_q;
  logic        resume_req_q;
  logic        resuming_wait_run_q;
  logic        resumeack_q;

  logic [31:0] data_q    [2];
  logic [31:0] progbuf_q [8];

  logic [ 1:0] autoexecdata_q;
  logic [ 7:0] autoexecprogbuf_q;

  logic        cmd_busy_q;
  logic        go_cmd_q;
  logic [ 2:0] cmderr_q;

  // Latched fields of last valid Access Register command (also reused by abstractauto)
  logic [ 2:0] cmd_aarsize_q;
  logic        cmd_aarpostinc_q;
  logic        cmd_postexec_q;
  logic        cmd_transfer_q;
  logic        cmd_write_q;
  logic [15:0] cmd_regno_q;

  // System Bus Access (SBA) state (RISC-V Debug Spec v0.13.2 Section 3.12)
  logic        sbbusyerror_q;
  logic        sbreadonaddr_q;
  logic [ 2:0] sbaccess_q;
  logic        sbautoincrement_q;
  logic        sbreadondata_q;
  logic [ 2:0] sberror_q;
  logic [31:0] sbaddress0_q;
  logic [31:0] sbdata0_q;

  logic        sba_req_q;
  logic        sba_wait_resp_q;
  logic [31:0] sba_addr_q;
  logic        sba_we_q;
  logic [ 3:0] sba_be_q;
  logic [31:0] sba_wdata_q;
  logic [ 2:0] sba_size_q;
  logic        sba_autoinc_q;
  logic        sba_busy;

  assign sba_busy    = sba_req_q || sba_wait_resp_q;
  assign sba_req_o   = sba_req_q;
  assign sba_addr_o  = sba_addr_q;
  assign sba_we_o    = sba_we_q;
  assign sba_be_o    = sba_be_q;
  assign sba_wdata_o = sba_wdata_q;

  function automatic logic [2:0] sba_check_err(input logic [2:0] acc, input logic [31:0] addr);
    if (acc > 3'd2) begin
      sba_check_err = 3'd4; // Unsupported size
    end else if (((acc == 3'd1) && addr[0]) || ((acc == 3'd2) && (addr[1:0] != 2'b00))) begin
      sba_check_err = 3'd3; // Alignment error
    end else if ((addr >= DM_REGION_START) && (addr <= DM_REGION_END)) begin
      sba_check_err = 3'd2; // Private DM execution region
    end else begin
      sba_check_err = 3'd0;
    end
  endfunction

  function automatic logic [3:0] sba_calc_be(input logic [2:0] acc, input logic [1:0] byte_off);
    unique case (acc)
      3'd0:    sba_calc_be = (4'b0001 << byte_off);
      3'd1:    sba_calc_be = byte_off[1] ? 4'b1100 : 4'b0011;
      default: sba_calc_be = 4'b1111;
    endcase
  endfunction

  function automatic logic [31:0] sba_calc_wdata(input logic [2:0] acc, input logic [31:0] raw);
    unique case (acc)
      3'd0:    sba_calc_wdata = {4{raw[7:0]}};
      3'd1:    sba_calc_wdata = {2{raw[15:0]}};
      default: sba_calc_wdata = raw;
    endcase
  endfunction

  function automatic logic [31:0] sba_extract_rdata(
    input logic [ 2:0] acc,
    input logic [ 1:0] byte_off,
    input logic [31:0] bus_rdata
  );
    unique case (acc)
      3'd0: begin
        unique case (byte_off)
          2'd0:    sba_extract_rdata = {24'h0, bus_rdata[ 7: 0]};
          2'd1:    sba_extract_rdata = {24'h0, bus_rdata[15: 8]};
          2'd2:    sba_extract_rdata = {24'h0, bus_rdata[23:16]};
          default: sba_extract_rdata = {24'h0, bus_rdata[31:24]};
        endcase
      end
      3'd1:    sba_extract_rdata = byte_off[1] ? {16'h0, bus_rdata[31:16]} : {16'h0, bus_rdata[15:0]};
      default: sba_extract_rdata = bus_rdata;
    endcase
  endfunction

  function automatic logic [31:0] sba_step_bytes(input logic [2:0] acc);
    unique case (acc)
      3'd0:    sba_step_bytes = 32'd1;
      3'd1:    sba_step_bytes = 32'd2;
      default: sba_step_bytes = 32'd4;
    endcase
  endfunction

  assign debug_req_o = dmactive_q && haltreq_q;
  assign ndmreset_o  = dmactive_q && ndmreset_q;

  // ---------------------------------------------------------------------------
  // Dynamic Abstract Command Micro-ROM (5 transfer slots)
  // ---------------------------------------------------------------------------
  logic [31:0] acmd_inst [5];
  logic        cmd_is_gpr;
  logic        cmd_is_csr;
  logic [ 4:0] cmd_gpr;
  logic [11:0] cmd_csr;

  assign cmd_is_gpr = (cmd_regno_q[15:5]  == 11'b0001_0000_000);
  assign cmd_is_csr = (cmd_regno_q[15:12] == 4'h0);
  assign cmd_gpr    = cmd_regno_q[4:0];
  assign cmd_csr    = cmd_regno_q[11:0];

  always_comb begin
    for (int i = 0; i < 5; i++) begin
      acmd_inst[i] = RV_NOP;
    end

    if (cmd_transfer_q) begin
      if (cmd_is_gpr) begin
        if (cmd_write_q) begin
          // Write GPR <= data0 (+0x380)
          if (cmd_gpr == REG_ZERO) begin
            // x0 write is a no-op
          end else if (cmd_gpr == REG_S0) begin
            acmd_inst[0] = rv_lui (REG_S0, DM_UPPER20);
            acmd_inst[1] = rv_lw  (REG_S0, REG_S0, 12'h380);
            acmd_inst[2] = rv_csrw(CSR_DSCRATCH0, REG_S0);
          end else begin
            acmd_inst[0] = rv_lui (REG_S0,  DM_UPPER20);
            acmd_inst[1] = rv_lw  (cmd_gpr, REG_S0, 12'h380);
          end
        end else begin
          // Read data0 (+0x380) <= GPR
          if (cmd_gpr == REG_S0) begin
            acmd_inst[0] = rv_csrw(CSR_DSCRATCH1, REG_T0);
            acmd_inst[1] = rv_csrr(REG_S0, CSR_DSCRATCH0);
            acmd_inst[2] = rv_lui (REG_T0, DM_UPPER20);
            acmd_inst[3] = rv_sw  (REG_S0, REG_T0, 12'h380);
            acmd_inst[4] = rv_csrr(REG_T0, CSR_DSCRATCH1);
          end else begin
            acmd_inst[0] = rv_lui (REG_S0,  DM_UPPER20);
            acmd_inst[1] = rv_sw  (cmd_gpr, REG_S0, 12'h380);
          end
        end
      end else if (cmd_is_csr) begin
        if (cmd_write_q) begin
          // Write CSR <= data0 (+0x380)
          acmd_inst[0] = rv_lui (REG_S0, DM_UPPER20);
          acmd_inst[1] = rv_lw  (REG_S0, REG_S0, 12'h380);
          acmd_inst[2] = rv_csrw(cmd_csr, REG_S0);
        end else begin
          // Read data0 (+0x380) <= CSR
          acmd_inst[0] = rv_csrr(REG_S0, cmd_csr);
          acmd_inst[1] = rv_csrw(CSR_DSCRATCH1, REG_T0);
          acmd_inst[2] = rv_lui (REG_T0, DM_UPPER20);
          acmd_inst[3] = rv_sw  (REG_S0, REG_T0, 12'h380);
          acmd_inst[4] = rv_csrr(REG_T0, CSR_DSCRATCH1);
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Unified Memory-Mapped Read Lookup (offset[11:0] inside DM_REGION_START)
  // ---------------------------------------------------------------------------
  function automatic logic [31:0] dm_mem_read(input logic [11:0] off);
    unique case (off[11:2])
      // Halt Entry & Park/Poll Loop (0x000 .. 0x03C)
      10'h000: dm_mem_read = rv_csrw(CSR_DSCRATCH0, REG_S0);
      10'h001: dm_mem_read = rv_lui (REG_S0, DM_UPPER20);
      10'h002: dm_mem_read = rv_sw  (REG_ZERO, REG_S0, 12'h300);        // HALTED doorbell
      10'h003: dm_mem_read = rv_lui (REG_S0, DM_UPPER20);               // poll (+0x00C)
      10'h004: dm_mem_read = rv_lw  (REG_S0, REG_S0, 12'h310);          // FLAGS (+0x310)
      10'h005: dm_mem_read = rv_andi(REG_S0, REG_S0, 12'h001);          // bit 0: go_cmd
      10'h006: dm_mem_read = rv_bne (REG_S0, REG_ZERO, 13'sd232);       // +0x018 + 232 = +0x100
      10'h007: dm_mem_read = rv_lui (REG_S0, DM_UPPER20);
      10'h008: dm_mem_read = rv_lw  (REG_S0, REG_S0, 12'h310);
      10'h009: dm_mem_read = rv_andi(REG_S0, REG_S0, 12'h002);          // bit 1: resume_req
      10'h00A: dm_mem_read = rv_beq (REG_S0, REG_ZERO, -13'sd28);       // +0x028 - 28  = +0x00C
      10'h00B: dm_mem_read = rv_lui (REG_S0, DM_UPPER20);               // resume (+0x02C)
      10'h00C: dm_mem_read = rv_sw  (REG_ZERO, REG_S0, 12'h304);        // RESUMING doorbell
      10'h00D: dm_mem_read = rv_csrr(REG_S0, CSR_DSCRATCH0);
      10'h00E: dm_mem_read = RV_DRET;
      10'h00F: dm_mem_read = RV_NOP;

      // Exception Handler (0x040 .. 0x050)
      10'h010: dm_mem_read = rv_csrw(CSR_DSCRATCH0, REG_S0);
      10'h011: dm_mem_read = rv_lui (REG_S0, DM_UPPER20);
      10'h012: dm_mem_read = rv_sw  (REG_ZERO, REG_S0, 12'h308);        // EXCEPTION doorbell
      10'h013: dm_mem_read = rv_csrr(REG_S0, CSR_DSCRATCH0);
      10'h014: dm_mem_read = RV_EBREAK;

      // Dynamic Abstract Command Micro-ROM (0x100 .. 0x120)
      10'h040: dm_mem_read = rv_lui (REG_S0, DM_UPPER20);
      10'h041: dm_mem_read = rv_sw  (REG_ZERO, REG_S0, 12'h30C);        // GOING doorbell
      10'h042: dm_mem_read = acmd_inst[0];
      10'h043: dm_mem_read = acmd_inst[1];
      10'h044: dm_mem_read = acmd_inst[2];
      10'h045: dm_mem_read = acmd_inst[3];
      10'h046: dm_mem_read = acmd_inst[4];
      10'h047: dm_mem_read = rv_csrr(REG_S0, CSR_DSCRATCH0);
      10'h048: dm_mem_read = cmd_postexec_q ? rv_jal(REG_ZERO, 21'sd224) : RV_EBREAK; // +0x120 + 224 = +0x200

      // Program Buffer (0x200 .. 0x21C) + Implicit EBREAK (0x220)
      10'h080: dm_mem_read = progbuf_q[0];
      10'h081: dm_mem_read = progbuf_q[1];
      10'h082: dm_mem_read = progbuf_q[2];
      10'h083: dm_mem_read = progbuf_q[3];
      10'h084: dm_mem_read = progbuf_q[4];
      10'h085: dm_mem_read = progbuf_q[5];
      10'h086: dm_mem_read = progbuf_q[6];
      10'h087: dm_mem_read = progbuf_q[7];
      10'h088: dm_mem_read = RV_EBREAK;

      // Status Flags (+0x310) & Abstract Data Registers (+0x380 .. +0x384)
      10'h0C4: dm_mem_read = {30'd0, resume_req_q, go_cmd_q};
      10'h0E0: dm_mem_read = data_q[0];
      10'h0E1: dm_mem_read = data_q[1];

      default: dm_mem_read = RV_NOP;
    endcase
  endfunction

  // ---------------------------------------------------------------------------
  // DMI Read Multiplexer
  // ---------------------------------------------------------------------------
  logic hart_nonexistent;
  logic hart_unavail;
  assign hart_nonexistent = (hartsel_q != 10'd0);
  assign hart_unavail     = !hart_nonexistent && !debug_halted_i && !debug_running_i;

  logic [31:0] dmstatus_val;
  assign dmstatus_val = {
    9'd0,
    1'b1,                                             // [22] impebreak = 1
    2'b00,
    !hart_nonexistent && havereset_sticky_q,          // [19] allhavereset
    !hart_nonexistent && havereset_sticky_q,          // [18] anyhavereset
    !hart_nonexistent && resumeack_q,                 // [17] allresumeack
    !hart_nonexistent && resumeack_q,                 // [16] anyresumeack
    hart_nonexistent,                                 // [15] allnonexistent
    hart_nonexistent,                                 // [14] anynonexistent
    hart_unavail,                                     // [13] allunavail
    hart_unavail,                                     // [12] anyunavail
    !hart_nonexistent && debug_running_i,             // [11] allrunning
    !hart_nonexistent && debug_running_i,             // [10] anyrunning
    !hart_nonexistent && debug_halted_i,              // [9]  allhalted
    !hart_nonexistent && debug_halted_i,              // [8]  anyhalted
    1'b1,                                             // [7]  authenticated = 1
    1'b0,                                             // [6]  authbusy
    1'b0,                                             // [5]  hasresethaltreq
    1'b0,                                             // [4]  confstrptrvalid
    4'd2                                              // [3:0] version = 2 (v0.13)
  };

  logic [31:0] dmcontrol_val;
  assign dmcontrol_val = {
    1'b0,          // [31] haltreq (W)
    1'b0,          // [30] resumereq (W)
    1'b0,          // [29] hartreset
    1'b0,          // [28] ackhavereset (W)
    1'b0,          // [27] reserved
    1'b0,          // [26] hasel = 0 (single hart)
    hartsel_q,     // [25:16] hartsello
    14'd0,
    ndmreset_q,    // [1] ndmreset
    dmactive_q     // [0] dmactive
  };

  logic [31:0] abstractcs_val;
  assign abstractcs_val = {
    3'd0,
    5'd8,          // [28:24] progbufsize = 8
    11'd0,
    cmd_busy_q,    // [12] busy
    1'b0,
    cmderr_q,      // [10:8] cmderr
    4'd0,
    4'd2           // [3:0] datacount = 2
  };

  logic [31:0] sbcs_val;
  assign sbcs_val = {
    3'd1,              // [31:29] sbversion = 1 (v0.13.2)
    6'd0,              // [28:23] reserved
    sbbusyerror_q,     // [22]    sbbusyerror (R/W1C)
    sba_busy,          // [21]    sbbusy (RO)
    sbreadonaddr_q,    // [20]    sbreadonaddr (R/W)
    sbaccess_q,        // [19:17] sbaccess (R/W)
    sbautoincrement_q, // [16]    sbautoincrement (R/W)
    sbreadondata_q,    // [15]    sbreadondata (R/W)
    sberror_q,         // [14:12] sberror (R/W1C)
    7'd32,             // [11:5]  sbasize = 32
    5'b00111           // [4:0]   sbaccess128=0, 64=0, 32=1, 16=1, 8=1
  };

  always_comb begin
    dmi_resp_stat_o = 2'b00;
    unique case (dmi_req_addr_i)
      DMI_DATA0:        dmi_resp_data_o = data_q[0];
      DMI_DATA1:        dmi_resp_data_o = data_q[1];
      DMI_DMCONTROL:    dmi_resp_data_o = dmcontrol_val;
      DMI_DMSTATUS:     dmi_resp_data_o = dmstatus_val;
      DMI_HARTINFO:     dmi_resp_data_o = {8'h00, 4'd2, 3'b000, 1'b0, 4'd0, 12'h000}; // nscratch = 2
      DMI_ABSTRACTCS:   dmi_resp_data_o = abstractcs_val;
      DMI_COMMAND:      dmi_resp_data_o = 32'h0;
      DMI_ABSTRACTAUTO: dmi_resp_data_o = {8'h00, autoexecprogbuf_q, 14'd0, autoexecdata_q};
      DMI_SBCS:         dmi_resp_data_o = sbcs_val;
      DMI_SBADDRESS0:   dmi_resp_data_o = sbaddress0_q;
      DMI_SBDATA0:      dmi_resp_data_o = sbdata0_q;
      DMI_HALTSUM0:     dmi_resp_data_o = {31'd0, debug_halted_i};
      default: begin
        if (dmi_req_addr_i >= DMI_PROGBUF0 && dmi_req_addr_i <= DMI_PROGBUF7) begin
          dmi_resp_data_o = progbuf_q[dmi_req_addr_i[2:0]];
        end else begin
          dmi_resp_data_o = 32'h0;
        end
      end
    endcase
  end

  // Helper to check if an Access Register command is supported
  function automatic logic is_cmd_supported(
    input logic [ 7:0] cmdtype,
    input logic [ 2:0] aarsize,
    input logic        transfer,
    input logic [15:0] regno
  );
    logic is_gpr;
    logic is_csr;
    is_gpr = (regno[15:5] == 11'b0001_0000_000);
    is_csr = (regno[15:12] == 4'h0) && (regno[11:0] != CSR_DSCRATCH0) && (regno[11:0] != CSR_DSCRATCH1);
    if (cmdtype != 8'h00) begin
      is_cmd_supported = 1'b0; // Only Access Register (cmdtype = 0)
    end else if (!transfer) begin
      is_cmd_supported = 1'b1; // Pure postexec without register transfer
    end else begin
      is_cmd_supported = (aarsize == 3'd2) && (is_gpr || is_csr);
    end
  endfunction

  // ---------------------------------------------------------------------------
  // OBI Grant & Registered 1-Cycle Response Channels + DMI/Hart State Machine
  // ---------------------------------------------------------------------------
  assign dm_instr_gnt_o = dm_instr_req_i;
  assign dm_data_gnt_o  = dm_data_req_i;

  logic dmi_read;
  logic dmi_write;
  assign dmi_read  = dmi_req_valid_i && (dmi_req_op_i == 2'b01);
  assign dmi_write = dmi_req_valid_i && (dmi_req_op_i == 2'b10);

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      dmactive_q          <= 1'b0;
      haltreq_q           <= 1'b0;
      ndmreset_q          <= 1'b0;
      hartsel_q           <= 10'd0;
      havereset_sticky_q  <= 1'b1;
      resume_req_q        <= 1'b0;
      resuming_wait_run_q <= 1'b0;
      resumeack_q         <= 1'b0;
      data_q[0]           <= 32'h0;
      data_q[1]           <= 32'h0;
      for (int i = 0; i < 8; i++) begin
        progbuf_q[i]      <= RV_NOP;
      end
      autoexecdata_q      <= 2'b00;
      autoexecprogbuf_q   <= 8'h00;
      cmd_busy_q          <= 1'b0;
      go_cmd_q            <= 1'b0;
      cmderr_q            <= 3'd0;
      cmd_aarsize_q       <= 3'd2;
      cmd_aarpostinc_q    <= 1'b0;
      cmd_postexec_q      <= 1'b0;
      cmd_transfer_q      <= 1'b0;
      cmd_write_q         <= 1'b0;
      cmd_regno_q         <= 16'h1000;
      sbbusyerror_q       <= 1'b0;
      sbreadonaddr_q      <= 1'b0;
      sbaccess_q          <= 3'd2;
      sbautoincrement_q   <= 1'b0;
      sbreadondata_q      <= 1'b0;
      sberror_q           <= 3'd0;
      sbaddress0_q        <= 32'h0;
      sbdata0_q           <= 32'h0;
      sba_req_q           <= 1'b0;
      sba_wait_resp_q     <= 1'b0;
      sba_addr_q          <= 32'h0;
      sba_we_q            <= 1'b0;
      sba_be_q            <= 4'hF;
      sba_wdata_q         <= 32'h0;
      sba_size_q          <= 3'd2;
      sba_autoinc_q       <= 1'b0;
      dm_instr_rvalid_o   <= 1'b0;
      dm_instr_rdata_o    <= RV_NOP;
      dm_data_rvalid_o    <= 1'b0;
      dm_data_rdata_o     <= 32'h0;
    end else begin
      // 1-cycle OBI Instruction Fetch response
      dm_instr_rvalid_o <= dm_instr_req_i;
      if (dm_instr_req_i) begin
        dm_instr_rdata_o <= dm_mem_read(dm_instr_addr_i[11:0]);
      end

      // 1-cycle OBI Data Read/Write response
      dm_data_rvalid_o <= dm_data_req_i;
      if (dm_data_req_i && !dm_data_we_i) begin
        dm_data_rdata_o <= dm_mem_read(dm_data_addr_i[11:0]);
      end

      // Sticky havereset tracking
      if (debug_havereset_i) begin
        havereset_sticky_q <= 1'b1;
      end

      // Complete resumeack once core actually leaves debug mode after RESUMING doorbell
      if (resuming_wait_run_q && !debug_halted_i) begin
        resuming_wait_run_q <= 1'b0;
        resumeack_q         <= 1'b1;
      end

      // System Bus Access (SBA) OBI Master Handshake & Completion
      if (sba_req_q) begin
        if (sba_gnt_i) begin
          sba_req_q       <= 1'b0;
          sba_wait_resp_q <= 1'b1;
        end else if (ndmreset_o) begin
          sba_req_q <= 1'b0;
        end
      end
      if (sba_wait_resp_q && sba_rvalid_i) begin
        sba_wait_resp_q <= 1'b0;
        if (sba_err_i) begin
          if (sberror_q == 3'd0) begin
            sberror_q <= 3'd2;
          end
        end else begin
          if (!sba_we_q) begin
            sbdata0_q <= sba_extract_rdata(sba_size_q, sba_addr_q[1:0], sba_rdata_i);
          end
          if (sba_autoinc_q) begin
            sbaddress0_q <= sbaddress0_q + sba_step_bytes(sba_size_q);
          end
        end
      end

      // Hart Data Bus writes (Doorbells, data0..1, progbuf0..7)
      if (dm_data_req_i && dm_data_we_i) begin
        unique case (dm_data_addr_i[11:2])
          10'h0C0: begin // +0x300 HALTED doorbell
            if (cmd_busy_q) begin
              cmd_busy_q <= 1'b0;
              if (cmd_aarpostinc_q && cmd_transfer_q) begin
                cmd_regno_q <= cmd_regno_q + 16'd1;
              end
            end
          end
          10'h0C1: begin // +0x304 RESUMING doorbell
            resume_req_q        <= 1'b0;
            resuming_wait_run_q <= 1'b1;
          end
          10'h0C2: begin // +0x308 EXCEPTION doorbell
            cmd_busy_q <= 1'b0;
            go_cmd_q   <= 1'b0;
            if (cmderr_q == 3'd0) begin
              cmderr_q <= 3'd3; // Exception during command/progbuf execution
            end
          end
          10'h0C3: begin // +0x30C GOING doorbell
            go_cmd_q <= 1'b0;
          end
          10'h0E0: begin // +0x380 data0
            if (dm_data_be_i[0]) data_q[0][ 7: 0] <= dm_data_wdata_i[ 7: 0];
            if (dm_data_be_i[1]) data_q[0][15: 8] <= dm_data_wdata_i[15: 8];
            if (dm_data_be_i[2]) data_q[0][23:16] <= dm_data_wdata_i[23:16];
            if (dm_data_be_i[3]) data_q[0][31:24] <= dm_data_wdata_i[31:24];
          end
          10'h0E1: begin // +0x384 data1
            if (dm_data_be_i[0]) data_q[1][ 7: 0] <= dm_data_wdata_i[ 7: 0];
            if (dm_data_be_i[1]) data_q[1][15: 8] <= dm_data_wdata_i[15: 8];
            if (dm_data_be_i[2]) data_q[1][23:16] <= dm_data_wdata_i[23:16];
            if (dm_data_be_i[3]) data_q[1][31:24] <= dm_data_wdata_i[31:24];
          end
          default: begin
            if (dm_data_addr_i[11:5] == 7'b0010_000) begin // +0x200..+0x21C progbuf0..7
              if (dm_data_be_i[0]) progbuf_q[dm_data_addr_i[4:2]][ 7: 0] <= dm_data_wdata_i[ 7: 0];
              if (dm_data_be_i[1]) progbuf_q[dm_data_addr_i[4:2]][15: 8] <= dm_data_wdata_i[15: 8];
              if (dm_data_be_i[2]) progbuf_q[dm_data_addr_i[4:2]][23:16] <= dm_data_wdata_i[23:16];
              if (dm_data_be_i[3]) progbuf_q[dm_data_addr_i[4:2]][31:24] <= dm_data_wdata_i[31:24];
            end
          end
        endcase
      end

      // DMI Read/Write Handling
      if (dmi_write && (dmi_req_addr_i == DMI_DMCONTROL)) begin
        if (!dmi_req_data_i[0]) begin
          // dmactive = 0 resets Debug Module state
          dmactive_q          <= 1'b0;
          haltreq_q           <= 1'b0;
          ndmreset_q          <= 1'b0;
          hartsel_q           <= 10'd0;
          resume_req_q        <= 1'b0;
          resuming_wait_run_q <= 1'b0;
          resumeack_q         <= 1'b0;
          autoexecdata_q      <= 2'b00;
          autoexecprogbuf_q   <= 8'h00;
          cmd_busy_q          <= 1'b0;
          go_cmd_q            <= 1'b0;
          cmderr_q            <= 3'd0;
          sbbusyerror_q       <= 1'b0;
          sbreadonaddr_q      <= 1'b0;
          sbaccess_q          <= 3'd2;
          sbautoincrement_q   <= 1'b0;
          sbreadondata_q      <= 1'b0;
          sberror_q           <= 3'd0;
          sbaddress0_q        <= 32'h0;
          sbdata0_q           <= 32'h0;
          if (sba_req_q && !sba_gnt_i) begin
            sba_req_q <= 1'b0;
          end
        end else begin
          dmactive_q <= 1'b1;
          haltreq_q  <= dmi_req_data_i[31];
          ndmreset_q <= dmi_req_data_i[1] | dmi_req_data_i[29];
          hartsel_q  <= dmi_req_data_i[25:16];

          if (dmi_req_data_i[28] && (dmi_req_data_i[25:16] == 10'd0)) begin
            havereset_sticky_q <= 1'b0; // ackhavereset
          end

          if (dmi_req_data_i[30] && !dmi_req_data_i[31] && (dmi_req_data_i[25:16] == 10'd0)) begin
            // resumereq (ignored if haltreq is simultaneously asserted)
            resumeack_q         <= 1'b0;
            resuming_wait_run_q <= 1'b0;
            if (debug_halted_i && !cmd_busy_q) begin
              resume_req_q <= 1'b1;
            end
          end
        end
      end else if (dmactive_q) begin
        // Accesses when dmactive == 1
        if (dmi_write) begin
          unique case (dmi_req_addr_i)
            DMI_DATA0,
            DMI_DATA1: begin
              if (cmd_busy_q) begin
                if (cmderr_q == 3'd0) cmderr_q <= 3'd1; // Busy
              end else begin
                data_q[dmi_req_addr_i[0]] <= dmi_req_data_i;
                if (autoexecdata_q[dmi_req_addr_i[0]] && (cmderr_q == 3'd0)) begin
                  if (!debug_halted_i) begin
                    cmderr_q <= 3'd4;
                  end else begin
                    cmd_busy_q <= 1'b1;
                    go_cmd_q   <= 1'b1;
                  end
                end
              end
            end

            DMI_ABSTRACTCS: begin
              if (cmd_busy_q) begin
                if (cmderr_q == 3'd0) cmderr_q <= 3'd1;
              end else begin
                cmderr_q <= cmderr_q & ~dmi_req_data_i[10:8]; // W1C
              end
            end

            DMI_ABSTRACTAUTO: begin
              if (cmd_busy_q) begin
                if (cmderr_q == 3'd0) cmderr_q <= 3'd1;
              end else begin
                autoexecdata_q    <= dmi_req_data_i[1:0];
                autoexecprogbuf_q <= dmi_req_data_i[23:16];
              end
            end

            DMI_SBCS: begin
              if (dmi_req_data_i[22]) begin
                sbbusyerror_q <= 1'b0;
              end
              sbreadonaddr_q    <= dmi_req_data_i[20];
              sbaccess_q        <= dmi_req_data_i[19:17];
              sbautoincrement_q <= dmi_req_data_i[16];
              sbreadondata_q    <= dmi_req_data_i[15];
              sberror_q         <= sberror_q & ~dmi_req_data_i[14:12];
            end

            DMI_SBADDRESS0: begin
              if (sba_busy) begin
                sbbusyerror_q <= 1'b1;
              end else begin
                sbaddress0_q <= dmi_req_data_i;
                if (!sbbusyerror_q && (sberror_q == 3'd0) && sbreadonaddr_q && !ndmreset_q) begin
                  if (sba_check_err(sbaccess_q, dmi_req_data_i) != 3'd0) begin
                    sberror_q <= sba_check_err(sbaccess_q, dmi_req_data_i);
                  end else begin
                    sba_req_q     <= 1'b1;
                    sba_we_q      <= 1'b0;
                    sba_addr_q    <= dmi_req_data_i;
                    sba_be_q      <= sba_calc_be(sbaccess_q, dmi_req_data_i[1:0]);
                    sba_wdata_q   <= 32'h0;
                    sba_size_q    <= sbaccess_q;
                    sba_autoinc_q <= sbautoincrement_q;
                  end
                end
              end
            end

            DMI_SBDATA0: begin
              if (sba_busy) begin
                sbbusyerror_q <= 1'b1;
              end else if (!sbbusyerror_q && (sberror_q == 3'd0) && !ndmreset_q) begin
                sbdata0_q <= dmi_req_data_i;
                if (sba_check_err(sbaccess_q, sbaddress0_q) != 3'd0) begin
                  sberror_q <= sba_check_err(sbaccess_q, sbaddress0_q);
                end else begin
                  sba_req_q     <= 1'b1;
                  sba_we_q      <= 1'b1;
                  sba_addr_q    <= sbaddress0_q;
                  sba_be_q      <= sba_calc_be(sbaccess_q, sbaddress0_q[1:0]);
                  sba_wdata_q   <= sba_calc_wdata(sbaccess_q, dmi_req_data_i);
                  sba_size_q    <= sbaccess_q;
                  sba_autoinc_q <= sbautoincrement_q;
                end
              end
            end

            DMI_COMMAND: begin
              if (cmd_busy_q) begin
                if (cmderr_q == 3'd0) cmderr_q <= 3'd1; // Busy
              end else if (cmderr_q == 3'd0) begin
                if (!debug_halted_i || (hartsel_q != 10'd0)) begin
                  cmderr_q <= 3'd4; // Halt/resume error: hart not halted
                end else if (!is_cmd_supported(
                               dmi_req_data_i[31:24],
                               dmi_req_data_i[22:20],
                               dmi_req_data_i[17],
                               dmi_req_data_i[15:0])) begin
                  cmderr_q <= 3'd2; // Not supported
                end else begin
                  cmd_aarsize_q    <= dmi_req_data_i[22:20];
                  cmd_aarpostinc_q <= dmi_req_data_i[19];
                  cmd_postexec_q   <= dmi_req_data_i[18];
                  cmd_transfer_q   <= dmi_req_data_i[17];
                  cmd_write_q      <= dmi_req_data_i[16];
                  cmd_regno_q      <= dmi_req_data_i[15:0];
                  if (dmi_req_data_i[17] || dmi_req_data_i[18]) begin
                    cmd_busy_q <= 1'b1;
                    go_cmd_q   <= 1'b1;
                  end
                end
              end
            end

            default: begin
              if (dmi_req_addr_i >= DMI_PROGBUF0 && dmi_req_addr_i <= DMI_PROGBUF7) begin
                if (cmd_busy_q) begin
                  if (cmderr_q == 3'd0) cmderr_q <= 3'd1;
                end else begin
                  progbuf_q[dmi_req_addr_i[2:0]] <= dmi_req_data_i;
                  if (autoexecprogbuf_q[dmi_req_addr_i[2:0]] && (cmderr_q == 3'd0)) begin
                    if (!debug_halted_i) begin
                      cmderr_q <= 3'd4;
                    end else begin
                      cmd_busy_q <= 1'b1;
                      go_cmd_q   <= 1'b1;
                    end
                  end
                end
              end
            end
          endcase
        end else if (dmi_read) begin
          // DMI Reads can also trigger abstractauto when reading data0..1 or progbuf0..7
          if (dmi_req_addr_i == DMI_DATA0 || dmi_req_addr_i == DMI_DATA1) begin
            if (cmd_busy_q) begin
              if (cmderr_q == 3'd0) cmderr_q <= 3'd1;
            end else if (autoexecdata_q[dmi_req_addr_i[0]] && (cmderr_q == 3'd0)) begin
              if (!debug_halted_i) begin
                cmderr_q <= 3'd4;
              end else begin
                cmd_busy_q <= 1'b1;
                go_cmd_q   <= 1'b1;
              end
            end
          end else if (dmi_req_addr_i == DMI_SBDATA0) begin
            if (sba_busy) begin
              sbbusyerror_q <= 1'b1;
            end else if (!sbbusyerror_q && (sberror_q == 3'd0) && sbreadondata_q && !ndmreset_q) begin
              if (sba_check_err(sbaccess_q, sbaddress0_q) != 3'd0) begin
                sberror_q <= sba_check_err(sbaccess_q, sbaddress0_q);
              end else begin
                sba_req_q     <= 1'b1;
                sba_we_q      <= 1'b0;
                sba_addr_q    <= sbaddress0_q;
                sba_be_q      <= sba_calc_be(sbaccess_q, sbaddress0_q[1:0]);
                sba_wdata_q   <= 32'h0;
                sba_size_q    <= sbaccess_q;
                sba_autoinc_q <= sbautoincrement_q;
              end
            end
          end else if (dmi_req_addr_i >= DMI_PROGBUF0 && dmi_req_addr_i <= DMI_PROGBUF7) begin
            if (cmd_busy_q) begin
              if (cmderr_q == 3'd0) cmderr_q <= 3'd1;
            end else if (autoexecprogbuf_q[dmi_req_addr_i[2:0]] && (cmderr_q == 3'd0)) begin
              if (!debug_halted_i) begin
                cmderr_q <= 3'd4;
              end else begin
                cmd_busy_q <= 1'b1;
                go_cmd_q   <= 1'b1;
              end
            end
          end
        end
      end
    end
  end

endmodule : cv32e40x_debug_module
