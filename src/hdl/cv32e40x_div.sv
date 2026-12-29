// PolarFire-Optimized Drop-In Replacement for CV32E40X Divider (cv32e40x_div)
//
// Drop-in pin- and protocol-compatible replacement for upstream cv32e40x_div.sv
// (keeps ext_repos/cv32e40x 100% untouched).
//
// Architecture selection (easy toggle):
// - PF_FAST_ARCH = 1'b1 (default, unless `CV32E40X_ORIG_MULDIV is defined):
//     1. Registers the two's-complement result negation into a dedicated
//        preserved flip-flop (result_q) in state PF_DIV_NEGATE before asserting
//        valid_o in PF_DIV_FINISH. This drives result_o purely from flip-flops
//        and prevents Synplify from merging div_i's 32-bit negation carry chain
//        with ex_stage's rf_wdata_o forwarding mux.
//     2. Registers alu_clz_result_i into cnt_q in PF_DIV_IDLE and performs the
//        initial divisor barrel-shift in PF_DIV_INIT using alu_shift_amt_o = cnt_q,
//        breaking the combinational CLZ -> barrel-shifter loop through cv32e40x_alu.
// - PF_FAST_ARCH = 1'b0 (or +define+CV32E40X_ORIG_MULDIV):
//     Restores the exact original behavioral implementation.

`ifndef CV32E40X_ORIG_MULDIV
(* syn_hier = "hard" *)
`endif
module cv32e40x_div import cv32e40x_pkg::*;
#(
`ifdef CV32E40X_ORIG_MULDIV
  parameter bit PF_FAST_ARCH = 1'b0
`else
  parameter bit PF_FAST_ARCH = 1'b1
`endif
)
(
  // Clock and reset
  input  logic               clk,
  input  logic               rst_n,

  // Control signals
  input  div_opcode_e        operator_i,
  input  logic               data_ind_timing_i,

  // Input operands
  input  logic [31:0]        op_a_i,
  input  logic [31:0]        op_b_i,

  // CLZ interface towards ALU
  output logic               alu_clz_en_o,
  output logic [31:0]        alu_clz_data_rev_o,
  input  logic [5:0]         alu_clz_result_i,

  // Shifter interface towards ALU
  output logic               alu_shift_en_o,
  output logic [5:0]         alu_shift_amt_o,
  input  logic [31:0]        alu_op_b_shifted_i,

  // Controller inputs
  input  logic               halt_i,
  input  logic               kill_i,

  // Input handshake
  input  logic               valid_i,
  output logic               ready_o,

  // Output handshake and result
  input  logic               ready_i,
  output logic               valid_o,
  output logic [31:0]        result_o
);

  logic        div_signed;
  logic        div_rem;
  logic        op_b_is_neg;
  logic        op_b_is_zero;
  logic [32:0] op_b_alt;
  logic [31:0] alu_clz_data;

  assign div_signed   = (operator_i == DIV_DIV) || (operator_i == DIV_REM);
  assign div_rem      = (operator_i == DIV_REM) || (operator_i == DIV_REMU);
  assign op_b_is_neg  = op_b_i[31] & div_signed;
  assign op_b_is_zero = !(|op_b_i);
  assign op_b_alt     = {~op_b_i, 1'b0};

  always_comb begin
    alu_clz_data = op_b_i;
    case (operator_i)
      DIV_DIVU,
      DIV_REMU: alu_clz_data = op_b_i;
      DIV_DIV,
      DIV_REM:  alu_clz_data = op_b_is_neg ? {op_b_alt[31:1], 1'b1} : op_b_i;
      default:  ;
    endcase
  end

  genvar l;
  generate
    for (l = 0; l < 32; l++) begin : gen_div_clz_data_rev
      assign alu_clz_data_rev_o[l] = alu_clz_data[31-l];
    end
  endgenerate

  generate
    if (PF_FAST_ARCH) begin : gen_pf_fast

      typedef enum logic [2:0] {
        PF_DIV_IDLE   = 3'd0,
        PF_DIV_INIT   = 3'd1,
        PF_DIV_DIVIDE = 3'd2,
        PF_DIV_DUMMY  = 3'd3,
        PF_DIV_NEGATE = 3'd4,
        PF_DIV_FINISH = 3'd5
      } pf_div_state_e;

      pf_div_state_e state_q, next_state;

      logic [31:0] quotient_q,  quotient_d;
      logic [31:0] remainder_q, remainder_d;
      logic [31:0] divisor_q,   divisor_d;

      logic        div_rem_q,   div_rem_d;
      logic        comp_inv_q,  comp_inv_d;
      logic        res_inv_q,   res_inv_d;

      logic [5:0]  cnt_q,       cnt_d;
      logic [5:0]  init_shift_q;
      logic [5:0]  cnt_d_dummy;
      logic        cnt_q_is_zero;

      logic        init_clz_en;
      logic        init_shift_en;
      logic        init_dummy_cnt;
      logic        cnt_dec_en;
      logic        remainder_en;
      logic        divisor_en;
      logic        quotient_en;
      logic        comp_out;
      logic        init_remainder_pos;

      logic [31:0] add_a_mux;
      logic [31:0] add_b_mux;
      logic [31:0] add_out;
      logic [31:0] divisor_mux;
      logic [31:0] res_mux;
      (* syn_preserve = 1 *) logic [31:0] result_q;

      // Sever the CLZ -> Barrel-Shifter combinational loop through cv32e40x_alu:
      // CLZ runs in PF_DIV_IDLE; Barrel Shifter runs in PF_DIV_INIT from registered cnt_q.
      assign alu_clz_en_o    = valid_i && (state_q == PF_DIV_IDLE);
      assign alu_shift_en_o  = valid_i && (state_q == PF_DIV_INIT);
      assign alu_shift_amt_o = cnt_q;

      assign init_remainder_pos = init_clz_en && !(div_signed && (op_a_i[31] ^ op_b_is_neg));
      assign divisor_mux        = init_shift_en ? alu_op_b_shifted_i : {comp_inv_q, divisor_q[31:1]};

      assign comp_out = ((remainder_q == divisor_q) || ((remainder_q > divisor_q) ^ comp_inv_q)) &&
                        ((|remainder_q) || op_b_is_zero);

      assign add_b_mux = init_clz_en ? 32'h0  : remainder_q;
      assign add_a_mux = init_clz_en ? op_a_i : divisor_q;

      always_comb begin
        if (init_remainder_pos) begin
          add_out = add_b_mux + add_a_mux;
        end else begin
          add_out = add_b_mux - $signed(add_a_mux);
        end
      end

      // Registered final negation breaks carry-chain merging into ex_stage.rf_wdata_o
      assign res_mux = div_rem_q ? remainder_q : quotient_q;

      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
          result_q <= 32'h0;
        end else if (state_q == PF_DIV_NEGATE) begin
          result_q <= res_inv_q ? -$signed(res_mux) : res_mux;
        end
      end

      assign result_o = result_q;

      // Iteration counter
      assign cnt_d_dummy   = 6'd32 - init_shift_q;
      assign cnt_q_is_zero = !(|cnt_q);
      assign cnt_dec_en    = (state_q == PF_DIV_DIVIDE) || (state_q == PF_DIV_DUMMY);

      always_comb begin
        cnt_d = cnt_q;
        if (init_clz_en) begin
          cnt_d = alu_clz_result_i;
        end else if (init_dummy_cnt) begin
          cnt_d = cnt_d_dummy - 6'd1;
        end else if (cnt_dec_en && !cnt_q_is_zero) begin
          cnt_d = cnt_q - 6'd1;
        end
      end

      // FSM
      always_comb begin : p_fsm
        next_state     = state_q;
        valid_o        = 1'b0;
        ready_o        = 1'b0;

        init_clz_en    = 1'b0;
        init_shift_en  = 1'b0;
        init_dummy_cnt = 1'b0;

        remainder_en   = 1'b0;
        divisor_en     = 1'b0;
        quotient_en    = 1'b0;

        case (state_q)
          PF_DIV_IDLE: begin
            init_clz_en  = 1'b1;
            remainder_en = 1'b1;
            next_state   = PF_DIV_INIT;
          end

          PF_DIV_INIT: begin
            init_shift_en = 1'b1;
            divisor_en    = 1'b1;
            next_state    = PF_DIV_DIVIDE;
          end

          PF_DIV_DIVIDE: begin
            remainder_en = comp_out;
            divisor_en   = 1'b1;
            quotient_en  = 1'b1;

            if (cnt_q_is_zero) begin
              if (data_ind_timing_i && (|cnt_d_dummy)) begin
                init_dummy_cnt = 1'b1;
                next_state     = PF_DIV_DUMMY;
              end else begin
                next_state     = PF_DIV_NEGATE;
              end
            end
          end

          PF_DIV_DUMMY: begin
            if (cnt_q_is_zero) begin
              next_state = PF_DIV_NEGATE;
            end
          end

          PF_DIV_NEGATE: begin
            next_state = PF_DIV_FINISH;
          end

          PF_DIV_FINISH: begin
            valid_o = 1'b1;
            if (ready_i) begin
              ready_o    = 1'b1;
              next_state = PF_DIV_IDLE;
            end
          end

          default: begin
            next_state = PF_DIV_IDLE;
          end
        endcase

        if (!valid_i || kill_i) begin
          ready_o = 1'b1;
          valid_o = 1'b0;
        end else if (halt_i) begin
          ready_o = 1'b0;
          valid_o = 1'b0;
        end

        if (kill_i) begin
          next_state     = PF_DIV_IDLE;
          init_clz_en    = 1'b0;
          init_shift_en  = 1'b0;
          init_dummy_cnt = 1'b0;
          remainder_en   = 1'b0;
          divisor_en     = 1'b0;
          quotient_en    = 1'b0;
        end
      end

      assign div_rem_d   = init_clz_en ? div_rem     : div_rem_q;
      assign comp_inv_d  = init_clz_en ? op_b_is_neg : comp_inv_q;
      assign res_inv_d   = init_clz_en ? ((!op_b_is_zero || div_rem) && div_signed && (op_a_i[31] ^ op_b_is_neg))
                                       : res_inv_q;

      assign remainder_d = remainder_en ? add_out     : remainder_q;
      assign divisor_d   = divisor_en   ? divisor_mux : divisor_q;
      assign quotient_d  = init_clz_en  ? 32'h0       :
                           quotient_en  ? {quotient_q[30:0], comp_out} :
                                          quotient_q;

      always_ff @(posedge clk or negedge rst_n) begin : p_regs
        if (!rst_n) begin
          state_q      <= PF_DIV_IDLE;
          remainder_q  <= '0;
          divisor_q    <= '0;
          quotient_q   <= '0;
          cnt_q        <= '0;
          init_shift_q <= '0;
          div_rem_q    <= 1'b0;
          comp_inv_q   <= 1'b0;
          res_inv_q    <= 1'b0;
        end else begin
          if (!valid_i || kill_i) begin
            state_q <= PF_DIV_IDLE;
          end else if (!halt_i) begin
            state_q <= next_state;
          end

          if ((valid_i && !halt_i) || kill_i) begin
            remainder_q <= remainder_d;
            divisor_q   <= divisor_d;
            quotient_q  <= quotient_d;
            cnt_q       <= cnt_d;
            div_rem_q   <= div_rem_d;
            comp_inv_q  <= comp_inv_d;
            res_inv_q   <= res_inv_d;
            if (init_clz_en) begin
              init_shift_q <= alu_clz_result_i;
            end
          end
        end
      end

    end else begin : gen_orig_behavioral

      // -----------------------------------------------------------------------
      // Original Upstream CV32E40X Behavioral Implementation (PF_FAST_ARCH = 0)
      // -----------------------------------------------------------------------
      logic [31:0] quotient_q, quotient_d;
      logic [31:0] remainder_q, remainder_d;
      logic [31:0] divisor_q, divisor_d;
      logic        div_rem_d, div_rem_q;
      logic        comp_inv_d, comp_inv_q;
      logic        res_inv_d, res_inv_q;
      logic [31:0] add_a_mux, add_out, add_b_mux, divisor_mux, res_mux;
      logic [5:0]  cnt_q, cnt_d, cnt_d_dummy;
      logic        cnt_q_is_zero, init_dummy_cnt;
      logic        remainder_en, divisor_en, quotient_en, comp_out, init_remainder_pos, init_en;
      div_state_e  next_state, state;

      assign alu_clz_en_o    = valid_i;
      assign alu_shift_amt_o = alu_clz_result_i;
      assign alu_shift_en_o  = valid_i;

      assign init_remainder_pos = init_en && !(div_signed && (op_a_i[31] ^ op_b_is_neg));
      assign divisor_mux        = init_en ? alu_op_b_shifted_i : {comp_inv_q, divisor_q[31:1]};
      assign comp_out           = ((remainder_q == divisor_q) || ((remainder_q > divisor_q) ^ comp_inv_q)) &&
                                  ((|remainder_q) || op_b_is_zero);
      assign add_b_mux          = init_en ? 32'h0  : remainder_q;
      assign add_a_mux          = init_en ? op_a_i : divisor_q;

      always_comb begin
        if (init_remainder_pos) begin
          add_out = add_b_mux + add_a_mux;
        end else begin
          add_out = add_b_mux - $signed(add_a_mux);
        end
      end

      assign res_mux      = div_rem_q ? remainder_q : quotient_q;
      assign result_o     = res_inv_q ? -$signed(res_mux) : res_mux;
      assign cnt_d_dummy  = 6'd32 - alu_shift_amt_o;
      assign cnt_q_is_zero = !(|cnt_q);

      always_comb begin
        cnt_d = cnt_q;
        if (init_en) begin
          cnt_d = alu_shift_amt_o;
        end else if (init_dummy_cnt) begin
          cnt_d = cnt_d_dummy - 6'd1;
        end else if (!cnt_q_is_zero) begin
          cnt_d = cnt_q - 6'd1;
        end
      end

      always_comb begin : p_fsm
        next_state     = state;
        valid_o        = 1'b0;
        ready_o        = 1'b0;
        init_en        = 1'b0;
        init_dummy_cnt = 1'b0;
        remainder_en   = 1'b0;
        divisor_en     = 1'b0;
        quotient_en    = 1'b0;

        case (state)
          DIV_IDLE: begin
            remainder_en = 1'b1;
            divisor_en   = 1'b1;
            init_en      = 1'b1;
            next_state   = DIV_DIVIDE;
          end
          DIV_DIVIDE: begin
            remainder_en = comp_out;
            divisor_en   = 1'b1;
            quotient_en  = 1'b1;
            if (cnt_q_is_zero) begin
              if (data_ind_timing_i && (|cnt_d_dummy)) begin
                init_dummy_cnt = 1'b1;
                next_state     = DIV_DUMMY;
              end else begin
                next_state     = DIV_FINISH;
              end
            end
          end
          DIV_DUMMY: begin
            if (cnt_q_is_zero) begin
              next_state = DIV_FINISH;
            end
          end
          DIV_FINISH: begin
            valid_o = 1'b1;
            if (ready_i) begin
              ready_o    = 1'b1;
              next_state = DIV_IDLE;
            end
          end
          default: ;
        endcase

        if (!valid_i || kill_i) begin
          ready_o = 1'b1;
          valid_o = 1'b0;
        end else if (halt_i) begin
          ready_o = 1'b0;
          valid_o = 1'b0;
        end

        if (kill_i) begin
          next_state     = DIV_IDLE;
          init_en        = 1'b0;
          init_dummy_cnt = 1'b0;
          remainder_en   = 1'b0;
          divisor_en     = 1'b0;
          quotient_en    = 1'b0;
        end
      end

      assign div_rem_d   = init_en     ? div_rem     : div_rem_q;
      assign comp_inv_d  = init_en     ? op_b_is_neg : comp_inv_q;
      assign res_inv_d   = init_en     ? ((!op_b_is_zero || div_rem) && div_signed && (op_a_i[31] ^ op_b_is_neg))
                                       : res_inv_q;
      assign remainder_d = remainder_en ? add_out     : remainder_q;
      assign divisor_d   = divisor_en   ? divisor_mux : divisor_q;
      assign quotient_d  = init_en      ? 32'h0       :
                           quotient_en  ? {quotient_q[30:0], comp_out} :
                                          quotient_q;

      always_ff @(posedge clk or negedge rst_n) begin : p_regs
        if (!rst_n) begin
          state       <= DIV_IDLE;
          remainder_q <= '0;
          divisor_q   <= '0;
          quotient_q  <= '0;
          cnt_q       <= '0;
          div_rem_q   <= 1'b0;
          comp_inv_q  <= 1'b0;
          res_inv_q   <= 1'b0;
        end else if ((valid_i && !halt_i) || kill_i) begin
          state       <= next_state;
          remainder_q <= remainder_d;
          divisor_q   <= divisor_d;
          quotient_q  <= quotient_d;
          cnt_q       <= cnt_d;
          div_rem_q   <= div_rem_d;
          comp_inv_q  <= comp_inv_d;
          res_inv_q   <= res_inv_d;
        end
      end

    end
  endgenerate

endmodule
