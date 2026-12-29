// RISC-V External Debug Support v0.13.2 JTAG Debug Transport Module (DTM)
//
// Connects directly to Microchip PolarFire CoreJTAGDebug target pins:
//   TGT_TCK_0   -> jtag_tck_i
//   TGT_TMS_0   -> jtag_tms_i
//   TGT_TDI_0   -> jtag_tdi_i
//   TGT_TDO_0   <- jtag_tdo_o
//   TGT_TRSTB_0 -> jtag_trstn_i
//
// Implements IEEE 1149.1 TAP state machine (5-bit IR: BYPASS, IDCODE, DTMCS, DMI)
// and a glitch-free 4-phase toggle CDC bridge between jtag_tck_i and system clk_i.

module cv32e40x_jtag_dtm #(
  parameter logic [31:0] IDCODE_VALUE = 32'h10E3_1913
) (
  // JTAG TAP domain (connect to CoreJTAGDebug TGT_* or fabric JTAG header)
  input  logic        jtag_tck_i,
  input  logic        jtag_tms_i,
  input  logic        jtag_tdi_i,
  output logic        jtag_tdo_o,
  output logic        jtag_tdo_oe_o,
  input  logic        jtag_trstn_i,

  // System clock domain (DMI master to cv32e40x_debug_module)
  input  logic        clk_i,
  input  logic        rst_ni,
  output logic        dmi_req_valid_o,
  output logic [ 6:0] dmi_req_addr_o,
  output logic [31:0] dmi_req_data_o,
  output logic [ 1:0] dmi_req_op_o,    // 1 = Read, 2 = Write
  input  logic [31:0] dmi_resp_data_i,
  input  logic [ 1:0] dmi_resp_stat_i  // 0 = OK, 2 = Failed
);

  localparam int unsigned ABITS     = 7;
  localparam int unsigned DMI_WIDTH = ABITS + 32 + 2; // 41 bits

  // 5-bit JTAG Instruction Register encodings
  localparam logic [4:0] IR_BYPASS0 = 5'h00;
  localparam logic [4:0] IR_IDCODE  = 5'h01;
  localparam logic [4:0] IR_DTMCS   = 5'h10;
  localparam logic [4:0] IR_DMI     = 5'h11;
  localparam logic [4:0] IR_BYPASS1 = 5'h1F;

  // IEEE 1149.1 TAP controller states
  typedef enum logic [3:0] {
    TEST_LOGIC_RESET = 4'h0,
    RUN_TEST_IDLE    = 4'h1,
    SELECT_DR_SCAN   = 4'h2,
    CAPTURE_DR       = 4'h3,
    SHIFT_DR         = 4'h4,
    EXIT1_DR         = 4'h5,
    PAUSE_DR         = 4'h6,
    EXIT2_DR         = 4'h7,
    UPDATE_DR        = 4'h8,
    SELECT_IR_SCAN   = 4'h9,
    CAPTURE_IR       = 4'hA,
    SHIFT_IR         = 4'hB,
    EXIT1_IR         = 4'hC,
    PAUSE_IR         = 4'hD,
    EXIT2_IR         = 4'hE,
    UPDATE_IR        = 4'hF
  } tap_state_e;

  tap_state_e tap_state_q, tap_state_d;

  always_comb begin
    tap_state_d = tap_state_q;
    unique case (tap_state_q)
      TEST_LOGIC_RESET: tap_state_d = jtag_tms_i ? TEST_LOGIC_RESET : RUN_TEST_IDLE;
      RUN_TEST_IDLE:    tap_state_d = jtag_tms_i ? SELECT_DR_SCAN   : RUN_TEST_IDLE;
      SELECT_DR_SCAN:   tap_state_d = jtag_tms_i ? SELECT_IR_SCAN   : CAPTURE_DR;
      CAPTURE_DR:       tap_state_d = jtag_tms_i ? EXIT1_DR         : SHIFT_DR;
      SHIFT_DR:         tap_state_d = jtag_tms_i ? EXIT1_DR         : SHIFT_DR;
      EXIT1_DR:         tap_state_d = jtag_tms_i ? UPDATE_DR        : PAUSE_DR;
      PAUSE_DR:         tap_state_d = jtag_tms_i ? EXIT2_DR         : PAUSE_DR;
      EXIT2_DR:         tap_state_d = jtag_tms_i ? UPDATE_DR        : SHIFT_DR;
      UPDATE_DR:        tap_state_d = jtag_tms_i ? SELECT_DR_SCAN   : RUN_TEST_IDLE;
      SELECT_IR_SCAN:   tap_state_d = jtag_tms_i ? TEST_LOGIC_RESET : CAPTURE_IR;
      CAPTURE_IR:       tap_state_d = jtag_tms_i ? EXIT1_IR         : SHIFT_IR;
      SHIFT_IR:         tap_state_d = jtag_tms_i ? EXIT1_IR         : SHIFT_IR;
      EXIT1_IR:         tap_state_d = jtag_tms_i ? UPDATE_IR        : PAUSE_IR;
      PAUSE_IR:         tap_state_d = jtag_tms_i ? EXIT2_IR         : PAUSE_IR;
      EXIT2_IR:         tap_state_d = jtag_tms_i ? UPDATE_IR        : SHIFT_IR;
      UPDATE_IR:        tap_state_d = jtag_tms_i ? SELECT_DR_SCAN   : RUN_TEST_IDLE;
      default:          tap_state_d = TEST_LOGIC_RESET;
    endcase
  end

  // TAP registers (TCK domain)
  logic [              4:0] ir_shift_q;
  logic [              4:0] ir_reg_q;
  logic [  DMI_WIDTH-1:0]   dr_shift_q;

  // Toggle-based CDC signals (TCK <-> clk_i)
  logic                     req_toggle_tck_q;
  logic [              6:0] req_addr_tck_q;
  logic [             31:0] req_data_tck_q;
  logic [              1:0] req_op_tck_q;

  (* syn_preserve = 1 *) logic [1:0] ack_sync_tck_q;
  logic [             31:0] resp_data_sys_q;
  logic [              1:0] resp_stat_sys_q;
  logic                     ack_toggle_sys_q;

  logic [             31:0] dmi_rdata_latched_tck_q;
  logic [              1:0] dmistat_sticky_tck_q;
  logic                     ack_prev_tck_q;

  logic dmi_in_flight_tck;
  assign dmi_in_flight_tck = (req_toggle_tck_q != ack_sync_tck_q[1]);

  // Forward newly-acknowledged DMI response combinationally on the exact TCK
  // cycle where ack_sync_tck_q[1] toggles so an immediate CAPTURE_DR never
  // observes a 1-cycle-stale dmi_rdata_latched_tck_q value.
  logic ack_edge_tck;
  assign ack_edge_tck = (ack_sync_tck_q[1] != ack_prev_tck_q);

  logic [31:0] dmi_rdata_curr_tck;
  assign dmi_rdata_curr_tck = ack_edge_tck ? resp_data_sys_q : dmi_rdata_latched_tck_q;

  logic [1:0] dmistat_curr_tck;
  assign dmistat_curr_tck = (dmistat_sticky_tck_q != 2'b00) ? dmistat_sticky_tck_q :
                            (ack_edge_tck                   ? resp_stat_sys_q      : 2'b00);

  logic [1:0] effective_dmistat;
  assign effective_dmistat = (dmistat_curr_tck != 2'b00) ? dmistat_curr_tck :
                             (dmi_in_flight_tck          ? 2'b11            : 2'b00);

  logic [31:0] dtmcs_read_val;
  assign dtmcs_read_val = {
    14'd0,
    1'b0,                  // [17] dmihardreset (W)
    1'b0,                  // [16] dmireset (W)
    1'b0,                  // [15] reserved
    3'd4,                  // [14:12] idle hint = 4 RTI cycles (supports 30 MHz TCK vs >=60 MHz clk_i)
    effective_dmistat,     // [11:10] dmistat
    6'd7,                  // [9:4] abits = 7
    4'd1                   // [3:0] version = 1 (Debug Spec v0.13)
  };

  // Synchronize ack_toggle from clk_i into TCK domain
  always_ff @(posedge jtag_tck_i or negedge jtag_trstn_i) begin
    if (!jtag_trstn_i) begin
      ack_sync_tck_q <= 2'b00;
      ack_prev_tck_q <= 1'b0;
    end else begin
      ack_sync_tck_q <= {ack_sync_tck_q[0], ack_toggle_sys_q};
      ack_prev_tck_q <= ack_sync_tck_q[1];
    end
  end

  // Main JTAG TAP state & DR/IR shift/update logic
  always_ff @(posedge jtag_tck_i or negedge jtag_trstn_i) begin
    if (!jtag_trstn_i) begin
      tap_state_q             <= TEST_LOGIC_RESET;
      ir_shift_q              <= IR_IDCODE;
      ir_reg_q                <= IR_IDCODE;
      dr_shift_q              <= '0;
      req_toggle_tck_q        <= 1'b0;
      req_addr_tck_q          <= 7'h0;
      req_data_tck_q          <= 32'h0;
      req_op_tck_q            <= 2'b00;
      dmi_rdata_latched_tck_q <= 32'h0;
      dmistat_sticky_tck_q    <= 2'b00;
    end else begin
      tap_state_q <= tap_state_d;

      // Capture newly completed DMI response when ack edge arrives in TCK domain
      if (ack_sync_tck_q[1] != ack_prev_tck_q) begin
        dmi_rdata_latched_tck_q <= resp_data_sys_q;
        if (dmistat_sticky_tck_q == 2'b00 && resp_stat_sys_q != 2'b00) begin
          dmistat_sticky_tck_q <= resp_stat_sys_q;
        end
      end

      unique case (tap_state_q)
        TEST_LOGIC_RESET: begin
          ir_reg_q             <= IR_IDCODE;
          dmistat_sticky_tck_q <= 2'b00;
        end

        CAPTURE_IR: begin
          ir_shift_q <= 5'b00001; // IEEE 1149.1 mandates LSBs 2'b01 on Capture-IR
        end

        SHIFT_IR: begin
          ir_shift_q <= {jtag_tdi_i, ir_shift_q[4:1]};
        end

        UPDATE_IR: begin
          ir_reg_q <= ir_shift_q;
        end

        CAPTURE_DR: begin
          unique case (ir_reg_q)
            IR_IDCODE: dr_shift_q <= {{(DMI_WIDTH-32){1'b0}}, IDCODE_VALUE[31:1], 1'b1};
            IR_DTMCS:  dr_shift_q <= {{(DMI_WIDTH-32){1'b0}}, dtmcs_read_val};
            IR_DMI: begin
              if (dmi_in_flight_tck) begin
                // Busy overrun: report op=3 (busy) and latch sticky busy per Spec 6.1.4
                dr_shift_q           <= {req_addr_tck_q, dmi_rdata_curr_tck, 2'b11};
                dmistat_sticky_tck_q <= 2'b11;
              end else begin
                dr_shift_q           <= {req_addr_tck_q, dmi_rdata_curr_tck, dmistat_curr_tck};
              end
            end
            default:   dr_shift_q <= '0; // BYPASS (1-bit 0)
          endcase
        end

        SHIFT_DR: begin
          unique case (ir_reg_q)
            IR_IDCODE,
            IR_DTMCS:  dr_shift_q[31:0] <= {jtag_tdi_i, dr_shift_q[31:1]};
            IR_DMI:    dr_shift_q       <= {jtag_tdi_i, dr_shift_q[DMI_WIDTH-1:1]};
            default:   dr_shift_q[0]    <= jtag_tdi_i; // 1-bit BYPASS
          endcase
        end

        UPDATE_DR: begin
          if (ir_reg_q == IR_DTMCS) begin
            if (dr_shift_q[17]) begin
              // dmihardreset: resync request toggle to current ack and clear sticky error
              req_toggle_tck_q     <= ack_sync_tck_q[1];
              dmistat_sticky_tck_q <= 2'b00;
            end else if (dr_shift_q[16]) begin
              // dmireset: clear sticky error status
              dmistat_sticky_tck_q <= 2'b00;
            end
          end else if (ir_reg_q == IR_DMI) begin
            if (dmi_in_flight_tck) begin
              // Previous DMI request still in progress -> sticky busy error
              dmistat_sticky_tck_q <= 2'b11;
            end else if (dmistat_sticky_tck_q == 2'b00) begin
              if (dr_shift_q[1:0] == 2'b01 || dr_shift_q[1:0] == 2'b10) begin
                req_addr_tck_q   <= dr_shift_q[40:34];
                req_data_tck_q   <= dr_shift_q[33: 2];
                req_op_tck_q     <= dr_shift_q[ 1: 0];
                req_toggle_tck_q <= ~req_toggle_tck_q;
              end
            end
          end
        end

        default: ;
      endcase
    end
  end

  // IEEE 1149.1 mandates TDO changes on falling edge of TCK
  always_ff @(negedge jtag_tck_i or negedge jtag_trstn_i) begin
    if (!jtag_trstn_i) begin
      jtag_tdo_o    <= 1'b0;
      jtag_tdo_oe_o <= 1'b0;
    end else begin
      if (tap_state_q == SHIFT_IR) begin
        jtag_tdo_o    <= ir_shift_q[0];
        jtag_tdo_oe_o <= 1'b1;
      end else if (tap_state_q == SHIFT_DR) begin
        jtag_tdo_o    <= dr_shift_q[0];
        jtag_tdo_oe_o <= 1'b1;
      end else begin
        jtag_tdo_o    <= 1'b0;
        jtag_tdo_oe_o <= 1'b0;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // System Clock (clk_i) Domain: DMI Request Execution & Response Latch
  // ---------------------------------------------------------------------------
  (* syn_preserve = 1 *) logic [1:0] req_sync_sys_q;
  logic req_seen_sys_q;
  logic dmi_fire_q;

  assign dmi_req_valid_o = (req_sync_sys_q[1] != req_seen_sys_q) && !dmi_fire_q;
  assign dmi_req_addr_o  = req_addr_tck_q;
  assign dmi_req_data_o  = req_data_tck_q;
  assign dmi_req_op_o    = req_op_tck_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      req_sync_sys_q   <= 2'b00;
      req_seen_sys_q   <= 1'b0;
      dmi_fire_q       <= 1'b0;
      resp_data_sys_q  <= 32'h0;
      resp_stat_sys_q  <= 2'b00;
      ack_toggle_sys_q <= 1'b0;
    end else begin
      req_sync_sys_q <= {req_sync_sys_q[0], req_toggle_tck_q};

      if (dmi_req_valid_o) begin
        // Execute 1-cycle synchronous DMI transaction against Debug Module
        req_seen_sys_q  <= req_sync_sys_q[1];
        resp_data_sys_q <= dmi_resp_data_i;
        resp_stat_sys_q <= dmi_resp_stat_i;
        dmi_fire_q      <= 1'b1;
      end else if (dmi_fire_q) begin
        // Toggle ack one cycle AFTER resp_data_sys_q is stable
        ack_toggle_sys_q <= req_seen_sys_q;
        dmi_fire_q       <= 1'b0;
      end
    end
  end

endmodule : cv32e40x_jtag_dtm
