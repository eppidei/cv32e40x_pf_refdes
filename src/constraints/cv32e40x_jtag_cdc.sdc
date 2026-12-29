# ==============================================================================
# JTAG / CoreJTAGDebug (UJTAG) Timing & Asynchronous CDC Constraints
# ==============================================================================
# Constrains JTAG TCK up to 30 MHz (33.330 ns period), matching PolarFire /
# PolarFire SoC UJTAG silicon max rating, Embedded FlashPro5 max TCK (30 MHz),
# and Microchip reference timing_user_constraints.sdc (AN5270 / AN4723).
#
# Using a single-group asynchronous set_clock_groups cleanly isolates TCK from
# every board reference clock (REF_CLK_0, CLK_IN, REF_CLK_PAD_P) and every
# flavour-specific PF_CCC_* PLL output clock automatically.
# ==============================================================================

create_clock -name {TCK} -period 33.330 [ get_ports { TCK } ]

set_clock_groups -name {clk_grp_jtag_tck} -asynchronous \
    -group [ get_clocks { TCK } ]

set_false_path -from [ get_ports { TRSTB } ]
