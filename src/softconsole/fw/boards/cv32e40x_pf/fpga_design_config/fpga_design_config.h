/*******************************************************************************
 * @file fpga_design_config.h
 * @brief Default FPGA hardware design configuration for CV32E40X on PolarFire.
 *
 * Customize SYS_CLK_FREQ and peripheral base addresses to match your Libero
 * SmartDesign memory map (CPU_SYS*_OPTIMIZED / CPU_SYS*_ORIG).
 ******************************************************************************/
#ifndef FPGA_DESIGN_CONFIG_H_
#define FPGA_DESIGN_CONFIG_H_

/* System / CPU fabric clock frequency in Hz (PF_CCC_* OUT0_FABCLK_0) */
#ifndef SYS_CLK_FREQ
#define SYS_CLK_FREQ                    108000000UL
#endif

/* Internal Mi-V / RISC-V compatible CLINT base address (INTERNAL_CLINT = 1)
 * Override to 0x72000000UL (and define CV32E40X_NO_MSIP_REG) if using MIV_ESS
 * MIV_TIMER instead of the internal CLINT.
 */
#ifndef CV32E40X_CLINT_BASE_ADDR
#define CV32E40X_CLINT_BASE_ADDR        0x02000000UL
#endif

/* Main AXI LSRAM region (PF_SRAM_AHBL_AXI_C0) */
#define PF_LSRAM_BASE_ADDR              0x80000000UL
#define PF_LSRAM_SIZE_BYTES             (32UL * 1024UL)

/* Optional APB3 peripheral base addresses (CoreAPB3 @ 0x7000_0000..0x7FFF_FFFF) */
#define MIV_ESS_PLIC_BASE_ADDR          0x70000000UL
#define COREUARTAPB0_BASE_ADDR          0x71000000UL
#define MIV_MTIMER_BASE_ADDR            0x72000000UL
#define COREGPIO_IN_BASE_ADDR           0x73000000UL
#define CORETIMER0_BASE_ADDR            0x74000000UL
#define COREGPIO_OUT_BASE_ADDR          0x75000000UL
#define CORESPI_BASE_ADDR               0x76000000UL

/* Pure-Fabric 16-Fast-IRQ + Periodic Timer + Dual-Port LSRAM APB3 Peripheral (Slot 7) */
#define CV32E40X_FAB_PERIPH_BASE_ADDR   0x77000000UL

/* Uncomment (or define in compiler flags) once CoreUARTapb is added to CPU_SYS*
 * to route printf() / scanf() automatically through CoreUARTapb:
 */
/* #define MSCC_STDIO_THRU_CORE_UART_APB */
#ifndef MSCC_STDIO_UART_BASE_ADDR
#define MSCC_STDIO_UART_BASE_ADDR       COREUARTAPB0_BASE_ADDR
#endif
#ifndef MSCC_STDIO_BAUD_VALUE
#define MSCC_STDIO_BAUD_VALUE           115200UL
#endif

#endif /* FPGA_DESIGN_CONFIG_H_ */
