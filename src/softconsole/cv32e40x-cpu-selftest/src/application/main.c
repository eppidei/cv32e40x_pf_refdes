/*******************************************************************************
 * @file main.c
 * @brief SoftConsole Bare-Metal CPU Self-Test & Cross-Family Benchmark Entry
 *        Point for OpenHW CV32E40X on PolarFire & PolarFire SoC FPGAs.
 *
 * How to inspect results in SoftConsole Debugger:
 *   1. Launch "cv32e40x-cpu-selftest hw debug.launch" (stops at main()).
 *   2. Click Resume (F8), wait < 1 second, and click Suspend (Pause).
 *   3. Open the "Expressions" view (pre-populated with `g_selftest_report`,
 *      `g_fabric_test_report`, and `g_benchmark_report`):
 *        - g_selftest_report.magic_status        == 0xC0FFEE00 (PASS, 12/12)
 *        - g_fabric_test_report.magic_status     == 0xFAB10000 (PASS, Suite A & B)
 *        - g_fabric_test_report.apb_suite_passed       == 1 (AXI4->APB3 + RAM1K20)
 *        - g_fabric_test_report.irq_lsram_suite_passed == 1 (16 Fast IRQs + Timer LSRAM)
 *        - g_benchmark_report.magic_status       == 0xBE4C0000 (PASS)
 *   4. Optional step-by-step re-run triggers in Expressions (set to 1 & Resume):
 *        - `g_rerun_apb_suite_req = 1`     (re-runs APB3 Control & LSRAM Suite A)
 *        - `g_rerun_fab_irq_suite_req = 1` (re-runs 16-Fast-IRQ & Timer LSRAM Suite B)
 *        - `g_rerun_benchmark_req = 1`     (re-runs 6-kernel benchmark)
 ******************************************************************************/
#include <stdint.h>
#include "cv32e40x_hal/cv32e40x_hal.h"
#include "cv32e40x_selftest.h"
#include "cv32e40x_fabric_periph_test.h"
#include "cv32e40x_benchmark.h"

#ifdef MSCC_STDIO_THRU_CORE_UART_APB
#include <stdio.h>
#endif

volatile uint32_t g_heartbeat_counter     = 0U;
volatile uint32_t g_rerun_apb_suite_req   = 0U;
volatile uint32_t g_rerun_fab_irq_suite_req = 0U;
volatile uint32_t g_rerun_benchmark_req   = 0U;

int main(void)
{
    uint32_t st_err  = CV32E40X_run_full_selftest();
    uint32_t fab_err = CV32E40X_run_fabric_periph_tests();
    uint32_t bm_err  = CV32E40X_run_benchmark();

#ifdef MSCC_STDIO_THRU_CORE_UART_APB
    printf("\r\n=== CV32E40X PolarFire 12-Suite CPU Self-Test ===\r\n");
    printf("Status      : %s (0x%08lx), Mask: 0x%03lx / 0xFFF\r\n",
           (st_err == 0U) ? "PASS" : "FAIL",
           (unsigned long)g_selftest_report.magic_status,
           (unsigned long)g_selftest_report.passed_mask);
    printf("RV32M Ops   : %lu MUL* + %lu DIV*/REM* verified\r\n",
           (unsigned long)g_selftest_report.mult_vectors_checked,
           (unsigned long)g_selftest_report.div_vectors_checked);
    printf("Traps/IRQs  : %lu ECALL, %lu Illegal, %lu MSIP, %lu SysTick, %lu WFI, Prio=0x%02lx\r\n",
           (unsigned long)g_selftest_report.ecall_trap_count,
           (unsigned long)g_selftest_report.illegal_trap_count,
           (unsigned long)g_selftest_report.soft_irq_count,
           (unsigned long)g_selftest_report.systick_irq_count,
           (unsigned long)g_selftest_report.wfi_wakeup_count,
           (unsigned long)g_selftest_report.irq_priority_order);

    printf("\r\n=== CV32E40X Cross-Family Performance Benchmark ===\r\n");
    printf("HW Flavour  : %s @ %lu MHz (%s)\r\n",
           (g_benchmark_report.detected_m_arch == CV32E40X_ARCH_FAST_4X_MACC_PA)
               ? "Fast 4x MACC_PA" : "Original Behavioral",
           (unsigned long)g_benchmark_report.effective_clk_mhz,
           (bm_err == 0U) ? "CHECKSUM PASS" : "CHECKSUM FAIL");
    printf("Family Score: %lu (Arch Score/MHz: %lu, IPC: 0.%03lu, Time: %lu us)\r\n",
           (unsigned long)g_benchmark_report.family_perf_score,
           (unsigned long)g_benchmark_report.arch_score_per_mhz,
           (unsigned long)g_benchmark_report.overall_ipc_x1000,
           (unsigned long)g_benchmark_report.total_elapsed_us);
    printf("K1 ALU/Ctrl : %lu cyc, %lu kops/s\r\n",
           (unsigned long)g_benchmark_report.k1_alu_ctrl.cycles,
           (unsigned long)g_benchmark_report.k1_alu_ctrl.kops_per_sec);
    printf("K2 MatMul32 : %lu cyc, %lu kMAC/s\r\n",
           (unsigned long)g_benchmark_report.k2_int32_matmul.cycles,
           (unsigned long)g_benchmark_report.k2_int32_matmul.kops_per_sec);
    printf("K3 Q31 FIR  : %lu cyc, %lu kMAC/s\r\n",
           (unsigned long)g_benchmark_report.k3_dsp_q31_fir.cycles,
           (unsigned long)g_benchmark_report.k3_dsp_q31_fir.kops_per_sec);
    printf("K4 DIV/GCD  : %lu cyc, %lu kdiv/s\r\n",
           (unsigned long)g_benchmark_report.k4_div_radix_gcd.cycles,
           (unsigned long)g_benchmark_report.k4_div_radix_gcd.kops_per_sec);
    printf("K5 AXI Mem  : Rd %lu MB/s, Wr %lu MB/s, Copy %lu MB/s\r\n",
           (unsigned long)g_benchmark_report.axi_read_mbps,
           (unsigned long)g_benchmark_report.axi_write_mbps,
           (unsigned long)g_benchmark_report.axi_copy_mbps);
    printf("K6 IRQ Lat  : Entry %lu cyc, Exit %lu cyc, Round-trip %lu cyc (%lu ns)\r\n",
           (unsigned long)g_benchmark_report.irq_entry_cycles,
           (unsigned long)g_benchmark_report.irq_exit_cycles,
           (unsigned long)g_benchmark_report.irq_roundtrip_cycles,
           (unsigned long)g_benchmark_report.irq_roundtrip_ns);
#else
    (void)st_err;
    (void)fab_err;
    (void)bm_err;
#endif

    /* Idle heartbeat loop for live SoftConsole pause / step-by-step re-runs */
    while (1) {
        if (g_rerun_apb_suite_req != 0U) {
            g_rerun_apb_suite_req = 0U;
            (void)CV32E40X_run_apb_bridge_suite();
        }
        if (g_rerun_fab_irq_suite_req != 0U) {
            g_rerun_fab_irq_suite_req = 0U;
            (void)CV32E40X_run_fabric_16irq_lsram_suite();
        }
        if (g_rerun_benchmark_req != 0U) {
            g_rerun_benchmark_req = 0U;
            (void)CV32E40X_run_benchmark();
        }
        g_heartbeat_counter++;
        CV32E40X_delay_cycles(50000ULL);
    }
}
