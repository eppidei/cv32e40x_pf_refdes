/*******************************************************************************
 * @file cv32e40x_stubs.c
 * @brief Weak default trap and interrupt handlers for CV32E40X.
 *
 * Define any of these functions in your application to override the default.
 * Note: Fast_IRQ8..15 (irq_i[24..31]) forward by default to MSYS_EI0..7 so
 * existing Microchip Mi-V bare-metal interrupt examples work unmodified.
 ******************************************************************************/
#include <stdint.h>
#include <unistd.h>
#include "cv32e40x_hal.h"

#ifdef __cplusplus
extern "C" {
#endif

__attribute__((weak)) uintptr_t Exception_Handler(uintptr_t mcause, uintptr_t mepc, uintptr_t mtval)
{
    (void)mcause;
    (void)mepc;
    (void)mtval;
    /* Halt on unhandled synchronous exception so debugger can inspect CSRs */
    __asm__ volatile ("ebreak");
    while (1) {}
    return mepc;
}

__attribute__((weak)) void Software_IRQHandler(void)
{
}

__attribute__((weak)) void SysTick_Handler(void)
{
}

__attribute__((weak)) void External_IRQHandler(void)
{
}

__attribute__((weak)) void NMI_IRQHandler(void)
{
    __asm__ volatile ("ebreak");
    while (1) {}
}

__attribute__((weak)) void Reserved_IRQHandler(void)
{
}

/* Mi-V MSYS_EI0..7 compatibility stubs */
__attribute__((weak)) void MSYS_EI0_IRQHandler(void) {}
__attribute__((weak)) void MSYS_EI1_IRQHandler(void) {}
__attribute__((weak)) void MSYS_EI2_IRQHandler(void) {}
__attribute__((weak)) void MSYS_EI3_IRQHandler(void) {}
__attribute__((weak)) void MSYS_EI4_IRQHandler(void) {}
__attribute__((weak)) void MSYS_EI5_IRQHandler(void) {}
__attribute__((weak)) void MSYS_EI6_IRQHandler(void) {}
__attribute__((weak)) void MSYS_EI7_IRQHandler(void) {}

/* CV32E40X 16 Fast Fabric Interrupts (irq_i[16..31]) */
__attribute__((weak)) void Fast_IRQ0_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ1_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ2_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ3_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ4_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ5_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ6_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ7_IRQHandler(void)  {}
__attribute__((weak)) void Fast_IRQ8_IRQHandler(void)  { MSYS_EI0_IRQHandler(); }
__attribute__((weak)) void Fast_IRQ9_IRQHandler(void)  { MSYS_EI1_IRQHandler(); }
__attribute__((weak)) void Fast_IRQ10_IRQHandler(void) { MSYS_EI2_IRQHandler(); }
__attribute__((weak)) void Fast_IRQ11_IRQHandler(void) { MSYS_EI3_IRQHandler(); }
__attribute__((weak)) void Fast_IRQ12_IRQHandler(void) { MSYS_EI4_IRQHandler(); }
__attribute__((weak)) void Fast_IRQ13_IRQHandler(void) { MSYS_EI5_IRQHandler(); }
__attribute__((weak)) void Fast_IRQ14_IRQHandler(void) { MSYS_EI6_IRQHandler(); }
__attribute__((weak)) void Fast_IRQ15_IRQHandler(void) { MSYS_EI7_IRQHandler(); }

#ifdef __cplusplus
}
#endif
