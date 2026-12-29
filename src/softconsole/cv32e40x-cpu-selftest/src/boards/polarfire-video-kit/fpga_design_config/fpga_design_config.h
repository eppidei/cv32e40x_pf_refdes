/*******************************************************************************
 * @file fpga_design_config.h
 * @brief Hardware design configuration for CV32E40X across PolarFire &
 *        PolarFire SoC targets (MPF300 Splash Kit, MPF300 Video Kit, and
 *        MPFS250 PolarFire SoC Video Kit).
 ******************************************************************************/
#ifndef FPGA_DESIGN_CONFIG_H_
#define FPGA_DESIGN_CONFIG_H_

/*
 * System clock driving cv32e40x_pf_top clk_i:
 *   - 108000000UL (108 MHz): Fast 4x MACC_PA flavours (CPU_SYS_SPLASH_OPTIMIZED, CPU_SYS_VIDEO_OPTIMIZED, CPU_SYS_OPTIMIZED)
 *   -  78000000UL ( 78 MHz): Original Behavioral flavours (CPU_SYS_SPLASH_ORIG, CPU_SYS_VIDEO_ORIG, CPU_SYS_ORIG)
 */
#ifndef SYS_CLK_FREQ
#define SYS_CLK_FREQ                    108000000UL
#endif

/* Built-in Mi-V / RISC-V compatible CLINT base (INTERNAL_CLINT = 1) */
#define CV32E40X_CLINT_BASE_ADDR        0x02000000UL

/* Shared AXI4 LSRAM (PF_SRAM_AHBL_AXI_C0: 32 KB @ 0x8000_0000) */
#define PF_LSRAM_BASE_ADDR              0x80000000UL
#define PF_LSRAM_SIZE_BYTES             (32UL * 1024UL)

/* Optional Microchip Soft-IP peripheral slots (CoreAPB3 @ 0x7000_0000..0x7FFF_FFFF) */
#define MIV_ESS_PLIC_BASE_ADDR          0x70000000UL
#define COREUARTAPB0_BASE_ADDR          0x71000000UL
#define MIV_MTIMER_BASE_ADDR            0x72000000UL
#define COREGPIO_IN_BASE_ADDR           0x73000000UL
#define CORETIMER0_BASE_ADDR            0x74000000UL
#define COREGPIO_OUT_BASE_ADDR          0x75000000UL
#define CORESPI_BASE_ADDR               0x76000000UL

/* Pure-Fabric 16-Fast-IRQ + Periodic Timer + Dual-Port LSRAM APB3 Peripheral (Slot 7) */
#define CV32E40X_FAB_PERIPH_BASE_ADDR   0x77000000UL

/* Uncomment once CoreUARTapb is connected in SmartDesign to enable printf() */
/* #define MSCC_STDIO_THRU_CORE_UART_APB */
#define MSCC_STDIO_UART_BASE_ADDR       COREUARTAPB0_BASE_ADDR
#define MSCC_STDIO_BAUD_VALUE           115200UL

#endif /* FPGA_DESIGN_CONFIG_H_ */
