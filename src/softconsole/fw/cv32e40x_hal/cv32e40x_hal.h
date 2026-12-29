/*******************************************************************************
 * @file cv32e40x_hal.h
 * @brief Hardware Abstraction Layer (HAL) for OpenHW CV32E40X on Microchip
 *        PolarFire / PolarFire SoC FPGAs.
 *
 * Provides:
 *   1. Native CV32E40X APIs (128B-aligned vectored/direct mtvec, 16 fast fabric
 *      interrupts irq_i[31:16], NMI, 64-bit CLINT mtime/mtimecmp/prescaler/msip,
 *      and mcycle/minstret/time CSR helpers).
 *   2. Full source-level backwards compatibility with Microchip's miv_rv32_hal
 *      (MRV_* / MRV32_* macros & functions) so ext_repos/platform/hal and
 *      ext_repos/platform/drivers/fpga_ip/* compile with zero edits.
 ******************************************************************************/
#ifndef CV32E40X_HAL_H
#define CV32E40X_HAL_H

#include <stdint.h>
#include "cv32e40x_regs.h"
#include "cv32e40x_assert.h"

#ifndef LEGACY_DIR_STRUCTURE
#include "fpga_design_config/fpga_design_config.h"
#else
#include "hw_platform.h"
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* ============================================================================
 * CLINT Memory-Mapped Register Definitions (Default Base: 0x0200_0000)
 * ========================================================================== */
#ifndef CV32E40X_CLINT_BASE_ADDR
#define CV32E40X_CLINT_BASE_ADDR        0x02000000UL
#endif

/* Backwards compatibility with FreeRTOS RISC-V port macros */
#define PRCI_BASE                       CV32E40X_CLINT_BASE_ADDR

#define CLINT_MSIP_ADDR                 (CV32E40X_CLINT_BASE_ADDR + 0x0000UL)
#define CLINT_MTIMECMP_ADDR             (CV32E40X_CLINT_BASE_ADDR + 0x4000UL)
#define CLINT_MTIMECMPH_ADDR            (CV32E40X_CLINT_BASE_ADDR + 0x4004UL)
#define CLINT_MTIME_PRESCALER_ADDR      (CV32E40X_CLINT_BASE_ADDR + 0x5000UL)
#define CLINT_MTIME_ADDR                (CV32E40X_CLINT_BASE_ADDR + 0xBFF8UL)
#define CLINT_MTIMEH_ADDR               (CV32E40X_CLINT_BASE_ADDR + 0xBFFCUL)

#ifndef CV32E40X_NO_MSIP_REG
#define MSIP                            (*(volatile uint32_t *)CLINT_MSIP_ADDR)
#endif

#ifndef CV32E40X_EXT_TIMECMP
#define MTIMECMP                        (*(volatile uint32_t *)CLINT_MTIMECMP_ADDR)
#define MTIMECMPH                       (*(volatile uint32_t *)CLINT_MTIMECMPH_ADDR)
#endif

#ifndef CV32E40X_EXT_TIMER
#define MTIME_PRESCALER                 (*(volatile uint32_t *)CLINT_MTIME_PRESCALER_ADDR)
#define MTIME                           (*(volatile uint32_t *)CLINT_MTIME_ADDR)
#define MTIMEH                          (*(volatile uint32_t *)CLINT_MTIMEH_ADDR)
#endif

#define MTIME_DELTA                     5ULL
#define MIMPID                          read_csr(mimpid)

#define EXT_IRQ_KEEP_ENABLED            0U
#define EXT_IRQ_DISABLE                 1U

/* ============================================================================
 * Interrupt Enable Bit Masks (MIE / MIP CSR)
 * ========================================================================== */
typedef enum
{
    MIE_0_IRQn  = (1UL << 0U),
    MIE_1_IRQn  = (1UL << 1U),
    MIE_2_IRQn  = (1UL << 2U),
    MIE_3_IRQn  = (1UL << 3U),   /* Machine Software Interrupt (MSIE, +0x0C) */
    MIE_4_IRQn  = (1UL << 4U),
    MIE_5_IRQn  = (1UL << 5U),
    MIE_6_IRQn  = (1UL << 6U),
    MIE_7_IRQn  = (1UL << 7U),   /* Machine Timer Interrupt    (MTIE, +0x1C) */
    MIE_8_IRQn  = (1UL << 8U),
    MIE_9_IRQn  = (1UL << 9U),
    MIE_10_IRQn = (1UL << 10U),
    MIE_11_IRQn = (1UL << 11U),  /* Machine External Interrupt (MEIE, +0x2C) */
    MIE_12_IRQn = (1UL << 12U),
    MIE_13_IRQn = (1UL << 13U),
    MIE_14_IRQn = (1UL << 14U),
    MIE_15_IRQn = (1UL << 15U),
    MIE_16_IRQn = (1UL << 16U),  /* CV32E40X Fast Fabric IRQ 0  (irq_i[16], +0x40) */
    MIE_17_IRQn = (1UL << 17U),  /* CV32E40X Fast Fabric IRQ 1  (irq_i[17], +0x44) */
    MIE_18_IRQn = (1UL << 18U),  /* CV32E40X Fast Fabric IRQ 2  (irq_i[18], +0x48) */
    MIE_19_IRQn = (1UL << 19U),  /* CV32E40X Fast Fabric IRQ 3  (irq_i[19], +0x4C) */
    MIE_20_IRQn = (1UL << 20U),  /* CV32E40X Fast Fabric IRQ 4  (irq_i[20], +0x50) */
    MIE_21_IRQn = (1UL << 21U),  /* CV32E40X Fast Fabric IRQ 5  (irq_i[21], +0x54) */
    MIE_22_IRQn = (1UL << 22U),  /* CV32E40X Fast Fabric IRQ 6  (irq_i[22], +0x58) */
    MIE_23_IRQn = (1UL << 23U),  /* CV32E40X Fast Fabric IRQ 7  (irq_i[23], +0x5C) */
    MIE_24_IRQn = (1UL << 24U),  /* CV32E40X Fast Fabric IRQ 8  (irq_i[24], +0x60) */
    MIE_25_IRQn = (1UL << 25U),  /* CV32E40X Fast Fabric IRQ 9  (irq_i[25], +0x64) */
    MIE_26_IRQn = (1UL << 26U),  /* CV32E40X Fast Fabric IRQ 10 (irq_i[26], +0x68) */
    MIE_27_IRQn = (1UL << 27U),  /* CV32E40X Fast Fabric IRQ 11 (irq_i[27], +0x6C) */
    MIE_28_IRQn = (1UL << 28U),  /* CV32E40X Fast Fabric IRQ 12 (irq_i[28], +0x70) */
    MIE_29_IRQn = (1UL << 29U),  /* CV32E40X Fast Fabric IRQ 13 (irq_i[29], +0x74) */
    MIE_30_IRQn = (1UL << 30U),  /* CV32E40X Fast Fabric IRQ 14 (irq_i[30], +0x78) */
    MIE_31_IRQn = (1UL << 31U)   /* CV32E40X Fast Fabric IRQ 15 (irq_i[31], +0x7C) */
} MRV_LOCAL_IRQn_Type;

/* Native CV32E40X IRQ enable masks */
#define CV32E40X_SOFT_IRQn              MIE_3_IRQn
#define CV32E40X_TIMER_IRQn             MIE_7_IRQn
#define CV32E40X_EXT_IRQn               MIE_11_IRQn
#define CV32E40X_FAST_IRQ0_IRQn         MIE_16_IRQn
#define CV32E40X_FAST_IRQ1_IRQn         MIE_17_IRQn
#define CV32E40X_FAST_IRQ2_IRQn         MIE_18_IRQn
#define CV32E40X_FAST_IRQ3_IRQn         MIE_19_IRQn
#define CV32E40X_FAST_IRQ4_IRQn         MIE_20_IRQn
#define CV32E40X_FAST_IRQ5_IRQn         MIE_21_IRQn
#define CV32E40X_FAST_IRQ6_IRQn         MIE_22_IRQn
#define CV32E40X_FAST_IRQ7_IRQn         MIE_23_IRQn
#define CV32E40X_FAST_IRQ8_IRQn         MIE_24_IRQn
#define CV32E40X_FAST_IRQ9_IRQn         MIE_25_IRQn
#define CV32E40X_FAST_IRQ10_IRQn        MIE_26_IRQn
#define CV32E40X_FAST_IRQ11_IRQn        MIE_27_IRQn
#define CV32E40X_FAST_IRQ12_IRQn        MIE_28_IRQn
#define CV32E40X_FAST_IRQ13_IRQn        MIE_29_IRQn
#define CV32E40X_FAST_IRQ14_IRQn        MIE_30_IRQn
#define CV32E40X_FAST_IRQ15_IRQn        MIE_31_IRQn

/* Microchip Mi-V RV32 compatibility aliases */
#define MRV32_SOFT_IRQn                 MIE_3_IRQn
#define MRV32_TIMER_IRQn                MIE_7_IRQn
#define MRV32_EXT_IRQn                  MIE_11_IRQn
#define MRV32_MSYS_EIE0_IRQn            MIE_24_IRQn
#define MRV32_MSYS_EIE1_IRQn            MIE_25_IRQn
#define MRV32_MSYS_EIE2_IRQn            MIE_26_IRQn
#define MRV32_MSYS_EIE3_IRQn            MIE_27_IRQn
#define MRV32_MSYS_EIE4_IRQn            MIE_28_IRQn
#define MRV32_MSYS_EIE5_IRQn            MIE_29_IRQn
#define MRV32_MSYS_EIE6_IRQn            MIE_30_IRQn
#define MRV32_MSYS_EIE7_IRQn            MIE_31_IRQn

/* ============================================================================
 * Core Interrupt & Trap Control APIs
 * ========================================================================== */
static inline void CV32E40X_enable_interrupts(void)
{
    set_csr(mstatus, MSTATUS_MIE);
}

static inline void CV32E40X_disable_interrupts(void)
{
    clear_csr(mstatus, MSTATUS_MIE);
}

static inline void CV32E40X_enable_local_irq(uint32_t mask)
{
    set_csr(mie, mask);
}

static inline void CV32E40X_disable_local_irq(uint32_t mask)
{
    clear_csr(mie, mask);
}

static inline uint32_t CV32E40X_read_mtvec_base(void)
{
    return ((uint32_t)read_csr(mtvec)) & CV32E40X_MTVEC_BASE_MASK;
}

/* Note: mtvec_base MUST be 128-byte aligned on CV32E40X ((mtvec_base & 0x7F) == 0) */
static inline void CV32E40X_set_mtvec(uint32_t mtvec_base, uint32_t mode)
{
    ASSERT((mtvec_base & ~CV32E40X_MTVEC_BASE_MASK) == 0U);
    write_csr(mtvec, (mtvec_base & CV32E40X_MTVEC_BASE_MASK) | (mode & 0x1UL));
}

/* Mi-V compatible aliases (preserves current direct/vectored mode bit) */
static inline void MRV_enable_interrupts(void)          { CV32E40X_enable_interrupts(); }
static inline void MRV_disable_interrupts(void)         { CV32E40X_disable_interrupts(); }
static inline void MRV_enable_local_irq(uint32_t mask)  { CV32E40X_enable_local_irq(mask); }
static inline void MRV_disable_local_irq(uint32_t mask) { CV32E40X_disable_local_irq(mask); }
static inline uint32_t MRV_read_mtvec_base(void)        { return CV32E40X_read_mtvec_base(); }

static inline void MRV_set_mtvec_base(uint32_t mtvec_base)
{
    uint32_t cur_mode = ((uint32_t)read_csr(mtvec)) & 0x1UL;
    CV32E40X_set_mtvec(mtvec_base, cur_mode);
}

/* ============================================================================
 * CLINT Machine Timer (MTIME / MTIMECMP) & Software Interrupt (MSIP) APIs
 * ========================================================================== */
static inline uint64_t CV32E40X_read_mtime(void)
{
#ifndef CV32E40X_EXT_TIMER
    uint32_t hi0, lo, hi1;
    do {
        hi0 = MTIMEH;
        lo  = MTIME;
        hi1 = MTIMEH;
    } while (hi0 != hi1);
    return (((uint64_t)hi1) << 32U) | (uint64_t)lo;
#else
    return CV32E40X_read_time_csr();
#endif
}

static inline uint64_t MRV_read_mtime(void)
{
    return CV32E40X_read_mtime();
}

static inline void CV32E40X_set_mtime_prescaler(uint32_t prescaler)
{
#ifndef CV32E40X_EXT_TIMER
    MTIME_PRESCALER = (prescaler == 0U) ? 1U : prescaler;
#else
    (void)prescaler;
#endif
}

static inline void CV32E40X_raise_soft_irq(void)
{
    set_csr(mie, MIP_MSIP);
#ifndef CV32E40X_NO_MSIP_REG
    MSIP = 1U;
#endif
}

static inline void CV32E40X_clear_soft_irq(void)
{
#ifndef CV32E40X_NO_MSIP_REG
    MSIP = 0U;
#endif
}

static inline void MRV_raise_soft_irq(void) { CV32E40X_raise_soft_irq(); }
static inline void MRV_clear_soft_irq(void) { CV32E40X_clear_soft_irq(); }

/* Exact cycle busy-wait delay using CV32E40X 64-bit mcycle CSR */
static inline void CV32E40X_delay_cycles(uint64_t cycles)
{
    uint64_t start = CV32E40X_read_mcycle();
    while ((CV32E40X_read_mcycle() - start) < cycles) {
        __asm__ volatile ("nop");
    }
}

/* Configure periodic Machine Timer (SysTick) interrupt every `ticks` SYS_CLK_FREQ cycles.
 * Returns 0 on success, 1 on error.
 */
uint32_t CV32E40X_systick_config(uint64_t ticks);
uint32_t MRV_systick_config(uint64_t ticks);

/* Stop periodic SysTick and de-assert CLINT MTIP (sets MTIMECMP = UINT64_MAX). */
void CV32E40X_systick_stop(void);
static inline void MRV_systick_stop(void) { CV32E40X_systick_stop(); }

/* Glitch-free 64-bit CLINT MTIMECMP write for one-shot timer / WFI wakeups. */
void CV32E40X_write_mtimecmp(uint64_t cmp_val);

/* ============================================================================
 * Weakly-Linked Trap & Interrupt Handler Prototypes
 * Override any of these in your application code to handle the event.
 * ========================================================================== */
uintptr_t Exception_Handler(uintptr_t mcause, uintptr_t mepc, uintptr_t mtval);
void Software_IRQHandler(void);
void SysTick_Handler(void);
void External_IRQHandler(void);
void NMI_IRQHandler(void);
void Reserved_IRQHandler(void);

/* Native CV32E40X Fast Fabric Interrupts (irq_i[16..31]) */
void Fast_IRQ0_IRQHandler(void);
void Fast_IRQ1_IRQHandler(void);
void Fast_IRQ2_IRQHandler(void);
void Fast_IRQ3_IRQHandler(void);
void Fast_IRQ4_IRQHandler(void);
void Fast_IRQ5_IRQHandler(void);
void Fast_IRQ6_IRQHandler(void);
void Fast_IRQ7_IRQHandler(void);
void Fast_IRQ8_IRQHandler(void);
void Fast_IRQ9_IRQHandler(void);
void Fast_IRQ10_IRQHandler(void);
void Fast_IRQ11_IRQHandler(void);
void Fast_IRQ12_IRQHandler(void);
void Fast_IRQ13_IRQHandler(void);
void Fast_IRQ14_IRQHandler(void);
void Fast_IRQ15_IRQHandler(void);

/* Microchip Mi-V compatibility handler hooks (automatically invoked by
 * Fast_IRQ8..15_IRQHandler unless Fast_IRQ8..15_IRQHandler is overridden)
 */
void MSYS_EI0_IRQHandler(void);
void MSYS_EI1_IRQHandler(void);
void MSYS_EI2_IRQHandler(void);
void MSYS_EI3_IRQHandler(void);
void MSYS_EI4_IRQHandler(void);
void MSYS_EI5_IRQHandler(void);
void MSYS_EI6_IRQHandler(void);
void MSYS_EI7_IRQHandler(void);

#ifdef __cplusplus
}
#endif

#endif /* CV32E40X_HAL_H */
