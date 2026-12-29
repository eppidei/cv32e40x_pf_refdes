/*******************************************************************************
 * @file cv32e40x_benchmark.h
 * @brief Cross-Family CPU, DSP/M-Extension, AXI4 Memory & Interrupt Latency
 *        Benchmark Suite for CV32E40X on PolarFire & PolarFire SoC FPGAs.
 *
 * Designed to evaluate and compare all 6 hardware configurations in the family:
 *   - MPF300 Splash Kit     : CPU_SYS_SPLASH_OPTIMIZED (108 MHz Fast 4x MACC_PA)
 *                             CPU_SYS_SPLASH_ORIG (78 MHz Original Behavioral)
 *   - MPF300 Video Kit      : CPU_SYS_VIDEO_OPTIMIZED (108 MHz Fast 4x MACC_PA)
 *                             CPU_SYS_VIDEO_ORIG (78 MHz Original Behavioral)
 *   - MPFS250 SoC Video Kit : CPU_SYS_OPTIMIZED (108 MHz Fast 4x MACC_PA)
 *                             CPU_SYS_ORIG (78 MHz Original Behavioral)
 *
 * Key Features:
 *   - Auto-detects Fast 4x MACC_PA (108 MHz) vs. Original Behavioral (78 MHz)
 *     directly from hardware MUL/MULH pipeline cycle latency so a single ELF
 *     reports accurate wall-clock & MHz-normalized metrics on every bitstream!
 *     (Define CV32E40X_BENCH_FIXED_CLK_HZ to override the auto-selected clock.)
 *   - Benchmark kernels are compiled at -O2 regardless of Debug/Release build
 *     mode so SoftConsole Debug sessions still measure real register-allocated
 *     CPU throughput rather than -O0 stack-spill overhead.
 *   - Inspect `g_benchmark_report` in SoftConsole's Expressions view or read
 *     the fixed LSRAM benchmark mailbox at 0x8000_7E00.
 ******************************************************************************/
#ifndef CV32E40X_BENCHMARK_H
#define CV32E40X_BENCHMARK_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Magic status signatures written to g_benchmark_report.magic_status & 0x80007E00 */
#define BENCH_MAGIC_RUNNING             0x11110002UL
#define BENCH_MAGIC_PASS                0xBE4C0000UL
#define BENCH_MAGIC_FAIL_BASE           0xBADB0000UL

/* Detected M-Extension hardware implementation flavour */
#define CV32E40X_ARCH_ORIG_BEHAVIORAL   0UL /* 78 MHz: 1-cyc MUL, 5-cyc MULH* */
#define CV32E40X_ARCH_FAST_4X_MACC_PA   1UL /* 108 MHz: 4-cyc MUL & 4-cyc MULH* */

/* Standard family clock frequencies for the two hardware flavours */
#define CV32E40X_FAMILY_FAST_CLK_HZ     108000000UL
#define CV32E40X_FAMILY_ORIG_CLK_HZ      78000000UL

/* Fixed LSRAM benchmark summary mailbox (256 B @ 0x8000_7E00..0x8000_7EFF) */
#define BENCHMARK_MAILBOX_ADDR          0x80007E00UL

/* Per-kernel microarchitectural + wall-clock performance record */
typedef struct
{
    uint32_t work_ops;          /* Logical kernel operations completed */
    uint32_t cycles;            /* Exact CPU clock cycles (mcycle) */
    uint32_t instret;           /* Exact instructions retired (minstret) */
    uint32_t ipc_x1000;         /* Instructions Per Cycle x 1000 (1000 = 1.000 IPC) */
    uint32_t cpi_x1000;         /* Cycles Per Instruction x 1000 (1000 = 1.000 CPI) */
    uint32_t elapsed_us;        /* Wall-clock time in microseconds at effective_clk_hz */
    uint32_t kops_per_sec;      /* Wall-clock throughput (1,000 ops/s at effective_clk_hz) */
    uint32_t ops_per_mhz;       /* Clock-independent efficiency (ops/s per MHz) */
    uint32_t checksum;          /* Deterministic self-verification checksum */
} cv32e40x_bench_kernel_t;

typedef struct
{
    uint32_t magic_status;              /* 0xBE4C0000 = PASS, 0xBADBxxxx = FAIL */
    uint32_t benchmark_passed;          /* 1 if all 6 kernels verified, 0 on error */
    uint32_t failure_code;              /* 0 = none, else failing kernel ID */

    /* Auto-detected hardware architecture & clock profile */
    uint32_t detected_m_arch;           /* 1 = Fast 4x MACC_PA, 0 = Orig Behavioral */
    uint32_t effective_clk_hz;          /* Clock used for wall-clock metrics (Hz) */
    uint32_t effective_clk_mhz;         /* Clock used for wall-clock metrics (MHz) */
    uint32_t mul_latency_x10;           /* Measured dependent MUL cycles x 10 */
    uint32_t mulh_latency_x10;          /* Measured dependent MULH cycles x 10 */
    uint32_t divu_avg_latency_x10;      /* Measured average DIVU cycles x 10 */

    /* Overall cross-family composite benchmark summary */
    uint32_t family_perf_score;         /* Wall-clock composite score (higher = faster HW) */
    uint32_t arch_score_per_mhz;        /* Clock-normalized score/MHz (pure IPC efficiency) */
    uint32_t overall_ipc_x1000;         /* Aggregate Instructions Per Cycle x 1000 */
    uint32_t overall_cpi_x1000;         /* Aggregate Cycles Per Instruction x 1000 */
    uint32_t total_elapsed_us;          /* Total wall-clock benchmark duration (us) */
    uint64_t total_cycles;              /* Total CPU clock cycles across kernels 1..6 */
    uint64_t total_instret;             /* Total instructions retired across kernels 1..6 */
    uint64_t clint_1to1_cycles;         /* External CLINT MTIME (prescaler=1) cycle cross-check */
    uint32_t combined_checksum;         /* XOR/rotate fold of all 6 kernel checksums */

    /* 6 Workload Kernels */
    cv32e40x_bench_kernel_t k1_alu_ctrl;     /* Pure RV32IC: linked-list + FSM + sort */
    cv32e40x_bench_kernel_t k2_int32_matmul; /* MUL-heavy  : 8x8 int32 matrix multiply */
    cv32e40x_bench_kernel_t k3_dsp_q31_fir;  /* MULH-heavy : 32-tap Q1.31 DSP FIR filter */
    cv32e40x_bench_kernel_t k4_div_radix_gcd;/* DIV/REM    : Euclidean GCD + base-10 radix */
    cv32e40x_bench_kernel_t k5_axi_mem_crc;  /* AXI4 LSU   : LSRAM read/write/copy + CRC32 */
    cv32e40x_bench_kernel_t k6_irq_latency;  /* CLINT IRQ  : Vectored MSIP trap round-trip */

    /* Detailed AXI4 LSRAM Memory Subsystem Metrics (from Kernel 5) */
    uint32_t axi_read_cyc_per_word_x100;  /* Cycles per 32-bit LSRAM load x 100 */
    uint32_t axi_write_cyc_per_word_x100; /* Cycles per 32-bit LSRAM store x 100 */
    uint32_t axi_read_mbps;               /* Sequential 32-bit read bandwidth (MB/s) */
    uint32_t axi_write_mbps;              /* Sequential 32-bit write bandwidth (MB/s) */
    uint32_t axi_copy_mbps;               /* Sequential 32-bit memcpy bandwidth (MB/s) */

    /* Detailed Hardware Interrupt Latency Metrics (from Kernel 6) */
    uint32_t irq_entry_cycles;            /* Cycles from MSIP=1 store to ISR first insn */
    uint32_t irq_exit_cycles;             /* Cycles from ISR return through mret */
    uint32_t irq_roundtrip_cycles;        /* Total cycles per vectored IRQ round-trip */
    uint32_t irq_roundtrip_ns;            /* Total IRQ round-trip time in ns @ clk */
    uint32_t hpm_intr_taken_cnt;          /* Zihpm mhpmcounter3 hardware IRQ count */
} cv32e40x_benchmark_report_t;

extern volatile cv32e40x_benchmark_report_t g_benchmark_report;

/* Execute the full 6-kernel CV32E40X cross-family benchmark suite.
 * Returns 0 on full pass, non-zero failure_code if any checksum fails.
 */
uint32_t CV32E40X_run_benchmark(void);

#ifdef __cplusplus
}
#endif

#endif /* CV32E40X_BENCHMARK_H */
