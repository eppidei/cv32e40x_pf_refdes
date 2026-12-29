/*******************************************************************************
 * @file cv32e40x_hal.c
 * @brief CV32E40X Machine Timer (SysTick), Software IRQ, and Trap Dispatchers.
 ******************************************************************************/
#include "cv32e40x_hal.h"

#ifdef __cplusplus
extern "C" {
#endif

#define HAL_OK      0U
#define HAL_ERR     1U
#define MASK_32BIT  0xFFFFFFFFULL

/* Glitch-free 64-bit MTIMECMP write sequence per RISC-V Privileged Spec */
#ifndef CV32E40X_EXT_TIMECMP
#define WRITE_MTIMECMP(val64) \
    do { \
        MTIMECMPH = 0xFFFFFFFFU; \
        MTIMECMP  = (uint32_t)((val64) & MASK_32BIT); \
        MTIMECMPH = (uint32_t)(((val64) >> 32U) & MASK_32BIT); \
    } while (0)
#else
#define WRITE_MTIMECMP(val64) ((void)(val64))
#endif

static uint64_t g_systick_increment = 0ULL;
static uint64_t g_systick_cmp_value = 0ULL;

static void (* const g_fast_irq_table[16])(void) = {
    Fast_IRQ0_IRQHandler,
    Fast_IRQ1_IRQHandler,
    Fast_IRQ2_IRQHandler,
    Fast_IRQ3_IRQHandler,
    Fast_IRQ4_IRQHandler,
    Fast_IRQ5_IRQHandler,
    Fast_IRQ6_IRQHandler,
    Fast_IRQ7_IRQHandler,
    Fast_IRQ8_IRQHandler,
    Fast_IRQ9_IRQHandler,
    Fast_IRQ10_IRQHandler,
    Fast_IRQ11_IRQHandler,
    Fast_IRQ12_IRQHandler,
    Fast_IRQ13_IRQHandler,
    Fast_IRQ14_IRQHandler,
    Fast_IRQ15_IRQHandler
};

uint32_t CV32E40X_systick_config(uint64_t ticks)
{
#ifndef CV32E40X_EXT_TIMER
    uint32_t prescaler = MTIME_PRESCALER;
    if (prescaler == 0U) {
        prescaler = 1U;
    }
#else
    const uint32_t prescaler = 1U;
#endif

    g_systick_increment = ticks / (uint64_t)prescaler;
    if (g_systick_increment == 0ULL) {
        return HAL_ERR;
    }

    g_systick_cmp_value = CV32E40X_read_mtime() + g_systick_increment;
    WRITE_MTIMECMP(g_systick_cmp_value);
    set_csr(mie, MIP_MTIP);
    CV32E40X_enable_interrupts();
    return HAL_OK;
}

uint32_t MRV_systick_config(uint64_t ticks)
{
    return CV32E40X_systick_config(ticks);
}

void CV32E40X_write_mtimecmp(uint64_t cmp_val)
{
    WRITE_MTIMECMP(cmp_val);
}

void CV32E40X_systick_stop(void)
{
    clear_csr(mie, MIP_MTIP);
    g_systick_increment = 0ULL;
    WRITE_MTIMECMP(0xFFFFFFFFFFFFFFFFULL);
}

void handle_m_timer_interrupt(void)
{
    clear_csr(mie, MIP_MTIP);

    if (g_systick_increment > 0ULL) {
        uint64_t now = CV32E40X_read_mtime();
        do {
            g_systick_cmp_value += g_systick_increment;
        } while (g_systick_cmp_value < (now + MTIME_DELTA));
        WRITE_MTIMECMP(g_systick_cmp_value);
    } else {
        /* One-shot or externally configured MTIMECMP: mask until reprogrammed */
        WRITE_MTIMECMP(0xFFFFFFFFFFFFFFFFULL);
    }

    SysTick_Handler();
    set_csr(mie, MIP_MTIP);
}

void handle_m_soft_interrupt(void)
{
    Software_IRQHandler();
    CV32E40X_clear_soft_irq();
}

/* Invoked for synchronous exceptions in Vectored Mode, and for ALL traps
 * (exceptions + interrupts) when compiled with -DCV32E40X_DIRECT_TRAP_MODE.
 * Returns the mepc value to restore upon mret.
 */
uintptr_t handle_trap(uintptr_t mcause, uintptr_t mepc, uintptr_t mtval)
{
    if ((mcause & MCAUSE_INT) != 0U) {
        uint32_t cause = (uint32_t)(mcause & MCAUSE_CAUSE);
        if ((cause >= IRQ_CV32E40X_FAST_MIN) && (cause <= IRQ_CV32E40X_FAST_MAX)) {
            g_fast_irq_table[cause - IRQ_CV32E40X_FAST_MIN]();
        } else if (cause == IRQ_M_TIMER) {
            handle_m_timer_interrupt();
        } else if (cause == IRQ_M_EXT) {
            External_IRQHandler();
        } else if (cause == IRQ_M_SOFT) {
            handle_m_soft_interrupt();
        } else if (cause == IRQ_CV32E40X_NMI_SLOT) {
            NMI_IRQHandler();
        } else {
            Reserved_IRQHandler();
        }
        return mepc;
    }

    /* Synchronous exception (or CV32E40X NMI with mcause[31]==0 via slot 15 if routed here) */
    return Exception_Handler(mcause, mepc, mtval);
}

#ifdef __cplusplus
}
#endif
