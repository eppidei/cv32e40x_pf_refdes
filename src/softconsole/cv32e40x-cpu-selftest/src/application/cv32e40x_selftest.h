/*******************************************************************************
 * @file cv32e40x_selftest.h
 * @brief Comprehensive 12-Suite Bare-Metal Architectural Self-Test for
 *        OpenHW CV32E40X on Microchip PolarFire & PolarFire SoC FPGAs.
 *
 * Exercises:
 *   0. CSRs, Hart Identity, mcountinhibit & Zihpm Hardware Event Counters
 *   1. Full RV32I ALU, Signed/Unsigned Compares, LUI/AUIPC & 0..31 Barrel Shifts
 *   2. Control Flow: All 6 Conditional Branches (Fwd/Bwd) & JAL/JALR LSB Masking
 *   3. Pipeline Hazards: EX->EX, WB->EX, Load-Use, JALR, MUL/DIV & CSR Hazards
 *   4. AXI4 LSU: Narrow 8/16/32b Lanes + Hardware Misaligned Split Loads/Stores
 *   5. Zifencei: Runtime Code Generation in LSRAM & FENCE.I Instruction Sync
 *   6. RV32C: All Compressed ISA Quadrants + +2 Word-Straddling 32-Bit Fetches
 *   7. RV32M Multiplier Torture: 2,048 MUL/MULH/MULHSU/MULHU Ops vs RV32I Ref
 *   8. RV32M Divider Torture: 2,048 DIV/DIVU/REM/REMU Ops (CLZ/Div0/Ovf) vs Ref
 *   9. Synchronous Exceptions: ECALL + 32-Bit & 16-Bit ILLEGAL_INSTR Recovery
 *  10. Interrupt Controller: HAL Critical Sections, Simultaneous MSI>MTI
 *      Priority Arbitration, and Runtime Direct <-> Vectored mtvec Switching
 *  11. CLINT Dynamic Prescaler, time CSR & WFI Sleep / Wakeup Modes
 *
 * Inspect `g_selftest_report` in SoftConsole's Expressions view or read the
 * fixed LSRAM mailbox at 0x8000_7F00.
 ******************************************************************************/
#ifndef CV32E40X_SELFTEST_H
#define CV32E40X_SELFTEST_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Magic status signatures written to g_selftest_report.magic_status & 0x80007F00 */
#define SELFTEST_MAGIC_RUNNING      0x11110001UL
#define SELFTEST_MAGIC_PASS         0xC0FFEE00UL
#define SELFTEST_MAGIC_FAIL_BASE    0xDEAD0000UL

/* 12 Architectural Self-Test Suite Bits (SELFTEST_ALL_MASK == 0x00000FFF) */
#define SELFTEST_BIT_CSR_HPM        (1UL << 0U)  /* 0x001: CSRs, ID, mcountinhibit, Zihpm */
#define SELFTEST_BIT_RV32I_ALU      (1UL << 1U)  /* 0x002: RV32I ALU, SLT/SLTU, 0..31 shifts */
#define SELFTEST_BIT_BRANCH_JUMP    (1UL << 2U)  /* 0x004: All 6 branch ops + JAL/JALR LSB */
#define SELFTEST_BIT_PIPELINE_HZ    (1UL << 3U)  /* 0x008: Forwarding & load-use/JALR stalls */
#define SELFTEST_BIT_AXI_LSU        (1UL << 4U)  /* 0x010: AXI4 byte lanes + misaligned split */
#define SELFTEST_BIT_ZIFENCEI       (1UL << 5U)  /* 0x020: Dynamic LSRAM code & fence.i sync */
#define SELFTEST_BIT_RV32C_ISA      (1UL << 6U)  /* 0x040: Full RVC quadrants + +2 32b fetch */
#define SELFTEST_BIT_RV32M_MULT     (1UL << 7U)  /* 0x080: 2,048 MUL/MULH/MULHSU/MULHU torture */
#define SELFTEST_BIT_RV32M_DIV      (1UL << 8U)  /* 0x100: 2,048 DIV/DIVU/REM/REMU torture */
#define SELFTEST_BIT_EXCEPTIONS     (1UL << 9U)  /* 0x200: ECALL + 16b/32b/CSR ILLEGAL_INSTR */
#define SELFTEST_BIT_IRQ_CTRL       (1UL << 10U) /* 0x400: Priority (MSI>MTI) + Direct/Vector */
#define SELFTEST_BIT_CLINT_WFI      (1UL << 11U) /* 0x800: Prescaler, time CSR & WFI wakeup */

#define SELFTEST_NUM_SUITES         12U
#define SELFTEST_ALL_MASK           0x00000FFFUL

/* Backwards-compatible suite bit aliases */
#define SELFTEST_BIT_CSR_ID         SELFTEST_BIT_CSR_HPM
#define SELFTEST_BIT_RV32I_MEM      SELFTEST_BIT_AXI_LSU
#define SELFTEST_BIT_RV32C_FETCH    SELFTEST_BIT_RV32C_ISA
#define SELFTEST_BIT_EXCEPTION      SELFTEST_BIT_EXCEPTIONS
#define SELFTEST_BIT_CLINT_IRQ      SELFTEST_BIT_IRQ_CTRL

/* Fixed LSRAM summary mailbox (top 256 bytes of 32 KB LSRAM @ 0x8000_7F00) */
#define SELFTEST_MAILBOX_ADDR       0x80007F00UL

typedef struct
{
    uint32_t magic_status;          /* 0xC0FFEE00 = PASS, 0xDEADxxxx = FAIL */
    uint32_t overall_passed;        /* 1 if all 12 suites passed, 0 otherwise */
    uint32_t passed_mask;           /* Bitmask of suites passed (expect 0x0FFF) */
    uint32_t failed_mask;           /* Bitmask of suites failed (expect 0x0000) */
    uint32_t first_failure_code;    /* Detailed sub-test error code (0 = none) */

    /* Observed CV32E40X identification & configuration CSRs */
    uint32_t misa_val;
    uint32_t mvendorid_val;
    uint32_t marchid_val;
    uint32_t mimpid_val;
    uint32_t mhartid_val;
    uint32_t mtvec_val;
    uint32_t hw_fast_macc_detected; /* 1 = PolarFire 4x MACC_PA, 0 = Behavioral */

    /* Detailed architectural verification counters */
    uint32_t hpm_compressed_cnt;    /* Zihpm mhpmcounter3 RVC count verified */
    uint32_t hpm_branch_taken_cnt;  /* Zihpm mhpmcounter3 taken-branch count */
    uint32_t hpm_ld_stall_cnt;      /* Zihpm mhpmcounter3 load-use hazard count */
    uint32_t misaligned_lsu_ops;    /* Unaligned LH/LHU/LW/SH/SW hardware splits */
    uint32_t zifencei_runs;         /* Dynamic code patches executed via fence.i */
    uint32_t mult_vectors_checked;  /* Hardware MUL/MULH/MULHSU/MULHU ops verified */
    uint32_t div_vectors_checked;   /* Hardware DIV/DIVU/REM/REMU ops verified */
    uint32_t ecall_trap_count;      /* Synchronous ECALL traps handled */
    uint32_t illegal_trap_count;    /* 16-bit, 32-bit & CSR illegal traps handled */
    uint32_t soft_irq_count;        /* MSIP software interrupts handled */
    uint32_t systick_irq_count;     /* MTIP timer interrupts handled */
    uint32_t irq_priority_order;    /* Expect 0x37 (MSI slot 3 before MTI slot 7) */
    uint32_t direct_mode_traps;     /* Traps dispatched in mtvec Direct Mode (0) */
    uint32_t wfi_wakeup_count;      /* WFI sleep->wakeup cycles verified */

    /* Timer & cycle readings */
    uint64_t mtime_end;             /* CLINT 64-bit MTIME reading */
    uint64_t time_csr_end;          /* Unprivileged timeh:time CSR reading */
    uint64_t total_cycles;          /* Total CPU clock cycles for all 12 suites */
    uint64_t total_instret;         /* Total instructions retired for all 12 suites */
} cv32e40x_selftest_report_t;

extern volatile cv32e40x_selftest_report_t g_selftest_report;

/* Fast ISR timestamp probe hooks shared with cv32e40x_benchmark.c */
extern volatile uint32_t g_bench_irq_probe_active;
extern volatile uint32_t g_bench_irq_hits;
extern volatile uint32_t g_bench_isr_entry_cy;
extern volatile uint32_t g_bench_isr_exit_cy;

/* Run all 12 CV32E40X self-test suites. Returns 0 on full pass, non-zero error code on failure. */
uint32_t CV32E40X_run_full_selftest(void);

#ifdef __cplusplus
}
#endif

#endif /* CV32E40X_SELFTEST_H */
