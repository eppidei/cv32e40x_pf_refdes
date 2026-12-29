# ==============================================================================
# JTAG / CoreJTAGDebug (UJTAG) Timing & Asynchronous CDC Constraints
# ==============================================================================
# Constrains JTAG TCK at 30 MHz (33.330 ns period) and isolates TCK as an
# asynchronous clock domain relative to all board reference clocks (REF_CLK_0,
# CLK_IN, REF_CLK_PAD_P) and PF_CCC_* PLL output clocks.
# ==============================================================================

create_clock -name {TCK} -period 33.330 [ get_ports { TCK } ]

set_clock_groups -name {clk_grp_jtag_tck} -asynchronous \
    -group [ get_clocks { TCK } ]

set_false_path -from [ get_ports { TRSTB } ]
