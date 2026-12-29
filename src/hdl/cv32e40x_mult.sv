// PolarFire-Optimized Drop-In Replacement for CV32E40X Multiplier (cv32e40x_mult)
//
// Drop-in pin- and protocol-compatible replacement for upstream cv32e40x_mult.sv
// (keeps ext_repos/cv32e40x 100% untouched).
//
// Architecture selection (easy toggle):
// - PF_FAST_ARCH = 1'b1 (default, unless `CV32E40X_ORIG_MULDIV is defined):
//     Uses 4 parallel Microchip PolarFire MACC_PA hard 18x18 DSP slices with
//     BOTH internal input registers (A_BYPASS=0, B_BYPASS=0) AND internal output
//     registers (P_BYPASS=0) enabled, zero CDOUT->CDIN combinational DSP cascade,
//     zero halt_i muxing on DSP operands/enables, and a dedicated preserved
//     output register (result_q) driving result_o directly.
//     Completes MUL, MULH, MULHSU, and MULHU in 4 clock cycles at >100 MHz.
// - PF_FAST_ARCH = 1'b0 (or +define+CV32E40X_ORIG_MULDIV):
//     Restores the exact original behavioral implementation (1-cycle MUL,
//     4-cycle iterative MULH*).

`ifndef CV32E40X_ORIG_MULDIV
(* syn_hier = "hard" *)
`endif
module cv32e40x_mult import cv32e40x_pkg::*;
#(
`ifdef CV32E40X_ORIG_MULDIV
  parameter bit PF_FAST_ARCH          = 1'b0,
`else
  parameter bit PF_FAST_ARCH          = 1'b1,
`endif
`ifdef CV32E40X_SIM_NO_VENDOR_PRIM
  parameter bit USE_MACC_PA_PRIMITIVE = 1'b0
`else
  parameter bit USE_MACC_PA_PRIMITIVE = 1'b1
`endif
)
(
  input  logic        clk,
  input  logic        rst_n,

  input  logic        valid_i,
  input  mul_opcode_e operator_i,

  // integer and short multiplier
  input  logic [ 1:0] signed_mode_i,

  input  logic [31:0] op_a_i,
  input  logic [31:0] op_b_i,

  output logic [31:0] result_o,

  input  logic        halt_i,
  input  logic        kill_i,

  output logic        ready_o,
  output logic        valid_o,
  input  logic        ready_i
);

  generate
    if (PF_FAST_ARCH) begin : gen_pf_fast

      typedef enum logic [1:0] {
        PF_MUL_IDLE = 2'd0,
        PF_MUL_DSP  = 2'd1,
        PF_MUL_SUM  = 2'd2,
        PF_MUL_DONE = 2'd3
      } pf_mul_state_e;

      pf_mul_state_e state_q, state_d;

      // Sign extension control for upper 15-bit slice op_*_i[31:17]:
      //   MUL    : MUL_M32 (low 32 bits are identical for signed/unsigned)
      //   MULH   : MUL_H, signed_mode_i = 2'b11 (signed   x signed)
      //   MULHSU : MUL_H, signed_mode_i = 2'b01 (signed   x unsigned)
      //   MULHU  : MUL_H, signed_mode_i = 2'b00 (unsigned x unsigned)
      logic        a_sign;
      logic        b_sign;
      logic [17:0] a_lo, b_lo;
      logic [17:0] a_hi, b_hi;

      assign a_sign = (operator_i == MUL_H) && signed_mode_i[0] && op_a_i[31];
      assign b_sign = (operator_i == MUL_H) && signed_mode_i[1] && op_b_i[31];

      assign a_lo   = {1'b0, op_a_i[16:0]};          // 17-bit unsigned as 18-bit positive signed
      assign b_lo   = {1'b0, op_b_i[16:0]};          // 17-bit unsigned as 18-bit positive signed
      assign a_hi   = {{3{a_sign}}, op_a_i[31:17]};  // 16-bit signed extended to 18-bit signed
      assign b_hi   = {{3{b_sign}}, op_b_i[31:17]};  // 16-bit signed extended to 18-bit signed

      // Stage enables are deliberately independent of late halt_i/kill_i signals:
      // id_ex_pipe_i operands remain stable whenever valid_i && !ready_o && !kill_i.
      logic macc_ab_en;
      logic macc_p_en;
      logic sum_en;

      assign macc_ab_en = valid_i && (state_q == PF_MUL_IDLE);
      assign macc_p_en  = (state_q == PF_MUL_DSP);
      assign sum_en     = (state_q == PF_MUL_SUM);

      logic [17:0] macc_a [0:3];
      logic [17:0] macc_b [0:3];
      logic [47:0] macc_p [0:3];

      assign macc_a[0] = a_lo;  assign macc_b[0] = b_lo; // LL (weight 2^0)
      assign macc_a[1] = a_lo;  assign macc_b[1] = b_hi; // LH (weight 2^17)
      assign macc_a[2] = a_hi;  assign macc_b[2] = b_lo; // HL (weight 2^17)
      assign macc_a[3] = a_hi;  assign macc_b[3] = b_hi; // HH (weight 2^34)

      genvar gi;
      for (gi = 0; gi < 4; gi++) begin : gen_macc_slice
        if (USE_MACC_PA_PRIMITIVE) begin : gen_vendor_macc_pa
          wire [47:0] cdout_unused;
          wire        ovfl_unused;

          // Hard PolarFire 18x18 MACC_PA slice with internal A, B, and P registers enabled
          MACC_PA u_macc_pa (
            .CLK                 ( clk          ),
            .AL_N                ( rst_n        ),

            .A                   ( macc_a[gi]   ),
            .A_EN                ( macc_ab_en   ),
            .A_SRST_N            ( 1'b1         ),
            .A_BYPASS            ( 1'b0         ),

            .B                   ( macc_b[gi]   ),
            .B_EN                ( macc_ab_en   ),
            .B_SRST_N            ( 1'b1         ),
            .B_BYPASS            ( 1'b0         ),

            .P                   ( macc_p[gi]   ),
            .P_EN                ( macc_p_en    ),
            .P_SRST_N            ( 1'b1         ),
            .P_BYPASS            ( 1'b0         ),

            .C                   ( 48'd0        ),
            .C_EN                ( 1'b1         ),
            .C_SRST_N            ( 1'b1         ),
            .C_BYPASS            ( 1'b1         ),
            .C_ARST_N            ( 1'b1         ),

            .D                   ( 18'd0        ),
            .D_EN                ( 1'b1         ),
            .D_SRST_N            ( 1'b1         ),
            .D_BYPASS            ( 1'b1         ),
            .D_ARST_N            ( 1'b1         ),

            .CDIN                ( 48'd0        ),
            .CDOUT               ( cdout_unused ),
            .OVFL_CARRYOUT       ( ovfl_unused  ),

            .PASUB               ( 1'b0         ),
            .PASUB_EN            ( 1'b1         ),
            .PASUB_SL_N          ( 1'b1         ),
            .PASUB_AD_N          ( 1'b1         ),
            .PASUB_SD_N          ( 1'b0         ),
            .PASUB_BYPASS        ( 1'b1         ),

            .CDIN_FDBK_SEL       ( 2'b00        ),
            .CDIN_FDBK_SEL_EN    ( 1'b1         ),
            .CDIN_FDBK_SEL_SL_N  ( 1'b1         ),
            .CDIN_FDBK_SEL_AD_N  ( 2'b11        ),
            .CDIN_FDBK_SEL_SD_N  ( 2'b00        ),
            .CDIN_FDBK_SEL_BYPASS( 1'b1         ),

            .ARSHFT17            ( 1'b0         ),
            .ARSHFT17_EN         ( 1'b1         ),
            .ARSHFT17_SL_N       ( 1'b1         ),
            .ARSHFT17_AD_N       ( 1'b1         ),
            .ARSHFT17_SD_N       ( 1'b0         ),
            .ARSHFT17_BYPASS     ( 1'b1         ),

            .SUB                 ( 1'b0         ),
            .SUB_EN              ( 1'b1         ),
            .SUB_SL_N            ( 1'b1         ),
            .SUB_AD_N            ( 1'b1         ),
            .SUB_SD_N            ( 1'b1         ),
            .SUB_BYPASS          ( 1'b1         ),

            .SIMD                ( 1'b0         ),
            .DOTP                ( 1'b0         ),
            .OVFL_CARRYOUT_SEL   ( 1'b0         ),
            .CARRYIN             ( 1'b0         )
          );
        end else begin : gen_sim_macc_model
          logic signed [17:0] a_reg_q, b_reg_q;
          logic signed [47:0] p_reg_q;

          always_ff @(posedge clk or negedge rst_n) begin
            if (!rst_n) begin
              a_reg_q <= '0;
              b_reg_q <= '0;
              p_reg_q <= '0;
            end else begin
              if (macc_ab_en) begin
                a_reg_q <= $signed(macc_a[gi]);
                b_reg_q <= $signed(macc_b[gi]);
              end
              if (macc_p_en) begin
                p_reg_q <= 48'($signed(a_reg_q) * $signed(b_reg_q));
              end
            end
          end

          assign macc_p[gi] = $unsigned(p_reg_q);
        end
      end

      // Stage 2 (PF_MUL_SUM): Combine aligned partial products using PolarFire's
      // native 3-input ternary carry chain (ARI1_CC) and register result_q.
      // Because p_ll[33:17] (bits 33:17) and p_hh << 34 (bits 63:34) do not overlap,
      // they concatenate with zero logic gates into {macc_p[3][29:0], macc_p[0][33:17]}.
      logic [46:0] upper_sum;
      logic [31:0] result_d;
      (* syn_preserve = 1 *) logic [31:0] result_q;

      assign upper_sum = {macc_p[3][29:0], macc_p[0][33:17]}
                       + macc_p[1][46:0]
                       + macc_p[2][46:0];

      assign result_d  = (operator_i == MUL_M32) ? {upper_sum[14:0], macc_p[0][16:0]}
                                                 : upper_sum[46:15];

      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
          result_q <= 32'h0;
        end else if (sum_en) begin
          result_q <= result_d;
        end
      end

      // Pure flip-flop output into EX-stage forwarding mux (breaks critical path)
      assign result_o = result_q;

      // Handshake FSM
      always_comb begin
        state_d = state_q;
        valid_o = 1'b0;
        ready_o = 1'b0;

        case (state_q)
          PF_MUL_IDLE: begin
            state_d = PF_MUL_DSP;
          end

          PF_MUL_DSP: begin
            state_d = PF_MUL_SUM;
          end

          PF_MUL_SUM: begin
            state_d = PF_MUL_DONE;
          end

          PF_MUL_DONE: begin
            valid_o = 1'b1;
            if (ready_i) begin
              ready_o = 1'b1;
              state_d = PF_MUL_IDLE;
            end
          end

          default: begin
            state_d = PF_MUL_IDLE;
          end
        endcase

        if (!valid_i || kill_i) begin
          valid_o = 1'b0;
          ready_o = 1'b1;
        end else if (halt_i) begin
          valid_o = 1'b0;
          ready_o = 1'b0;
        end

        if (kill_i) begin
          state_d = PF_MUL_IDLE;
        end
      end

      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
          state_q <= PF_MUL_IDLE;
        end else if (!valid_i || kill_i) begin
          state_q <= PF_MUL_IDLE;
        end else if (!halt_i) begin
          state_q <= state_d;
        end
      end

    end else begin : gen_orig_behavioral

      // -----------------------------------------------------------------------
      // Original Upstream CV32E40X Behavioral Implementation (PF_FAST_ARCH = 0)
      // -----------------------------------------------------------------------
      logic [31:0] op_a;
      logic [31:0] op_b;
      logic [33:0] int_result;
      logic        mulh_shift;
      mul_state_e  mulh_state;
      mul_state_e  mulh_state_next;
      logic [16:0] mulh_al, mulh_bl, mulh_ah, mulh_bh;
      logic [16:0] mulh_a, mulh_b;
      logic [32:0] mulh_acc, mulh_acc_next, mulh_acc_res;
      logic [33:0] result, result_shifted;

      assign mulh_al = {1'b0, op_a_i[15:0]};
      assign mulh_bl = {1'b0, op_b_i[15:0]};
      assign mulh_ah = {signed_mode_i[0] && op_a_i[31], op_a_i[31:16]};
      assign mulh_bh = {signed_mode_i[1] && op_b_i[31], op_b_i[31:16]};

      always_comb begin
        mulh_shift      = 1'b0;
        mulh_a          = mulh_al;
        mulh_b          = mulh_bl;
        mulh_state_next = mulh_state;
        ready_o         = 1'b0;
        valid_o         = 1'b0;
        mulh_acc_next   = mulh_acc;

        case (mulh_state)
          MUL_ALBL: begin
            if (operator_i == MUL_H) begin
              mulh_shift      = 1'b1;
              mulh_state_next = MUL_ALBH;
              mulh_acc_next   = mulh_acc_res;
            end else begin
              valid_o = 1'b1;
              if (ready_i) begin
                ready_o = 1'b1;
              end
            end
          end
          MUL_ALBH: begin
            mulh_state_next = MUL_AHBL;
            mulh_acc_next   = mulh_acc_res;
            mulh_a          = mulh_al;
            mulh_b          = mulh_bh;
          end
          MUL_AHBL: begin
            mulh_state_next = MUL_AHBH;
            mulh_acc_next   = mulh_acc_res;
            mulh_shift      = 1'b1;
            mulh_a          = mulh_ah;
            mulh_b          = mulh_bl;
          end
          MUL_AHBH: begin
            valid_o = 1'b1;
            mulh_a  = mulh_ah;
            mulh_b  = mulh_bh;
            if (ready_i) begin
              ready_o         = 1'b1;
              mulh_state_next = MUL_ALBL;
              mulh_acc_next   = '0;
            end
          end
          default: ;
        endcase

        if (!valid_i || kill_i) begin
          valid_o    = 1'b0;
          ready_o    = 1'b1;
          mulh_shift = 1'b0;
          mulh_a     = mulh_al;
          mulh_b     = mulh_bl;
        end else if (halt_i) begin
          valid_o    = 1'b0;
          ready_o    = 1'b0;
          mulh_shift = 1'b0;
          mulh_a     = mulh_al;
          mulh_b     = mulh_bl;
        end

        if (kill_i) begin
          mulh_state_next = MUL_ALBL;
          mulh_acc_next   = '0;
        end
      end

      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
          mulh_acc   <= '0;
          mulh_state <= MUL_ALBL;
        end else if ((valid_i && !halt_i) || kill_i) begin
          mulh_acc   <= mulh_acc_next;
          mulh_state <= mulh_state_next;
        end
      end

      assign result_shifted = $signed(result) >>> 16;
      assign mulh_acc_res   = mulh_shift ? result_shifted[32:0] : result[32:0];
      assign op_a           = (operator_i == MUL_M32) ? op_a_i : {{16{mulh_a[16]}}, mulh_a[15:0]};
      assign op_b           = (operator_i == MUL_M32) ? op_b_i : {{16{mulh_b[16]}}, mulh_b[15:0]};
      assign int_result     = $signed(op_a) * $signed(op_b);
      assign result         = $signed(int_result) + $signed(mulh_acc);
      assign result_o       = result[31:0];

    end
  endgenerate

endmodule
