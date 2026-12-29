// PolarFire / PolarFire SoC synthesis implementation of cv32e40x_clock_gate.
// Replaces bhv/cv32e40x_sim_clock_gate.sv (which uses a simulation-only latch).
//
// By default (FPGA_CLOCK_GATE = 0), clk_o passes clk_i through directly so the
// entire CPU, sleep_unit, Debug Module, OBI-to-AXI4 bridges, AXI interconnect,
// and SRAM share a single zero-skew global clock (OUT0_FABCLK_0) from PF_CCC
// without triggering PolarFire's CMPPF_126 (GB -> GCLKINT cascade) rule.
// CV32E40X's controller FSM still enforces fetch_enable_i boot-hold and WFI
// sleep/wake states synchronously.

module cv32e40x_clock_gate #(
  parameter int LIB             = 0,
  parameter bit FPGA_CLOCK_GATE = 1'b0
) (
  input  logic clk_i,
  input  logic en_i,
  input  logic scan_cg_en_i,
  output logic clk_o
);

  generate
    if (FPGA_CLOCK_GATE) begin : gen_pf_gclkint
      // Use only when clk_i is an unbuffered source (not already driven by CLKINT)
      logic clk_en;
      assign clk_en = en_i | scan_cg_en_i;

      GCLKINT u_gclkint (
        .A  ( clk_i  ),
        .EN ( clk_en ),
        .Y  ( clk_o  )
      );
    end else begin : gen_fpga_passthrough
      assign clk_o = clk_i;
      wire _unused_cg = &{1'b0, en_i, scan_cg_en_i};
    end
  endgenerate

endmodule : cv32e40x_clock_gate
