/*******************************************************************************
 * @file cv32e40x_benchmark.c
 * @brief Implementation of the 6-Kernel Cross-Family CPU & AXI4 Memory
 *        Performance Benchmark Suite for CV32E40X on PolarFire / PolarFire SoC.
 ******************************************************************************/
#include "cv32e40x_benchmark.h"
#include "cv32e40x_selftest.h"
#include "cv32e40x_hal/cv32e40x_hal.h"

volatile cv32e40x_benchmark_report_t g_benchmark_report;

/* Compile compute/memory benchmark kernels at -O2 even inside Debug builds so
 * cycle & IPC measurements reflect real register-allocated RV32IMC code rather
 * than unoptimized -O0 stack-frame spills.
 */
#ifndef CV32E40X_BENCH_NO_FORCE_O2
#define BENCH_OPT_ATTR  __attribute__((optimize("O2"), noinline))
#else
#define BENCH_OPT_ATTR  __attribute__((noinline))
#endif

/* Static LSRAM buffers for Kernel 3 (FIR) and Kernel 5 (AXI4 Memory Bandwidth)
 * Kept compact (2.5 KB total BSS) so the entire image fits well under 31.5 KB.
 */
#define AXI_BENCH_WORDS     256U
#define AXI_BENCH_BYTES     (AXI_BENCH_WORDS * 4U) /* 1,024 B per buffer */
#define AXI_BENCH_PASSES    64U                    /* 64 KB per sub-test */

static uint32_t __attribute__((aligned(16))) g_axi_src_buf[AXI_BENCH_WORDS];
static uint32_t __attribute__((aligned(16))) g_axi_dst_buf[AXI_BENCH_WORDS];
static int32_t  __attribute__((aligned(16))) g_fir_in_q31[256 + 32];

/* ============================================================================
 * Metric Computation Helper
 * ========================================================================== */
static void __attribute__((noinline))
populate_kernel_metrics(volatile cv32e40x_bench_kernel_t *rec,
                                    uint32_t work_ops,
                                    uint64_t cycles64,
                                    uint64_t instret64,
                                    uint32_t checksum,
                                    uint32_t clk_hz)
{
    uint32_t cyc = (cycles64 > 0ULL) ? (uint32_t)cycles64 : 1U;
    uint32_t ins = (instret64 > 0ULL) ? (uint32_t)instret64 : 1U;
    uint32_t clk_mhz = clk_hz / 1000000UL;
    if (clk_mhz == 0U) {
        clk_mhz = 1U;
    }

    rec->work_ops     = work_ops;
    rec->cycles       = cyc;
    rec->instret      = ins;
    rec->ipc_x1000    = (uint32_t)((instret64 * 1000ULL) / (uint64_t)cyc);
    rec->cpi_x1000    = (uint32_t)((cycles64 * 1000ULL) / (uint64_t)ins);
    rec->elapsed_us   = (uint32_t)((cycles64 * 1000000ULL) / (uint64_t)clk_hz);
    rec->kops_per_sec = (uint32_t)(((uint64_t)work_ops * ((uint64_t)clk_hz / 1000ULL)) /
                                   (uint64_t)cyc);
    rec->ops_per_mhz  = (uint32_t)(((uint64_t)work_ops * 1000000ULL) / (uint64_t)cyc);
    rec->checksum     = checksum;
}

/* ============================================================================
 * Microarchitectural M-Extension Latency Profiler & Hardware Flavour Detector
 * ========================================================================== */
static void BENCH_OPT_ATTR profile_m_ext_latencies(void)
{
    uint32_t a = 0x13579BDFUL;
    uint32_t b = 0x517CC1B7UL;
    uint32_t c0, c1, i0, i1, h0, h1;

    /* Exact EX-stage multi-cycle stall profiler using Zihpm CV32E40X_HPM_ID_INVALID:
     *   In cv32e40x_controller_fsm.sv, id_invalid = (!id_valid && ex_ready).
     *   Every clock cycle partitions into:
     *     (id_valid && ex_ready) [== minstret] + (!id_valid && ex_ready) [== id_invalid] + (!ex_ready).
     *   Therefore (!ex_ready) EX stall cycles == d_mcycle - d_minstret - d_id_invalid,
     *   completely immune to AXI4 LSRAM instruction-fetch latency!
     */
    CV32E40X_write_mhpmcounter3(0ULL);
    CV32E40X_set_mhpmevent3(CV32E40X_HPM_ID_INVALID);

    /* 16 x ADD baseline (1.0 cycle in EX) */
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrr %0, mcycle\n\t"
        "csrr %1, minstret\n\t"
        "csrr %2, mhpmcounter3\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "add %6, %6, %7\n\t" "add %6, %6, %7\n\t"
        "csrr %3, mcycle\n\t"
        "csrr %4, minstret\n\t"
        "csrr %5, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=&r"(c0), "=&r"(i0), "=&r"(h0),
          "=&r"(c1), "=&r"(i1), "=&r"(h1), "+r"(a)
        : "r"(b)
    );
    uint32_t add16_stall = (c1 - c0) - (i1 - i0) - (h1 - h0);

    /* 16 x MUL (Behavioral = 1.0 cyc -> +0 stall; 4x MACC_PA = 4.0 cyc -> +48 stall) */
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrr %0, mcycle\n\t"
        "csrr %1, minstret\n\t"
        "csrr %2, mhpmcounter3\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "mul %6, %6, %7\n\t" "mul %6, %6, %7\n\t"
        "csrr %3, mcycle\n\t"
        "csrr %4, minstret\n\t"
        "csrr %5, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=&r"(c0), "=&r"(i0), "=&r"(h0),
          "=&r"(c1), "=&r"(i1), "=&r"(h1), "+r"(a)
        : "r"(b)
    );
    uint32_t mul16_stall = (c1 - c0) - (i1 - i0) - (h1 - h0);

    /* 16 x MULH (Behavioral = 5.0 cyc -> +64 stall; 4x MACC_PA = 4.0 cyc -> +48 stall) */
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrr %0, mcycle\n\t"
        "csrr %1, minstret\n\t"
        "csrr %2, mhpmcounter3\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "mulh %6, %6, %7\n\t" "mulh %6, %6, %7\n\t"
        "csrr %3, mcycle\n\t"
        "csrr %4, minstret\n\t"
        "csrr %5, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=&r"(c0), "=&r"(i0), "=&r"(h0),
          "=&r"(c1), "=&r"(i1), "=&r"(h1), "+r"(a)
        : "r"(b)
    );
    uint32_t mulh16_stall = (c1 - c0) - (i1 - i0) - (h1 - h0);

    /* 32 x DIVU spanning divisor bit-widths 0..31 */
    uint32_t div_base_stall = 0U;
    uint32_t div_tot_stall  = 0U;
    for (uint32_t sh = 0U; sh < 32U; sh++) {
        uint32_t num = 0xFEDCBA98UL ^ (sh << 12U);
        uint32_t den = (1UL << sh) | 1UL;
        uint32_t q;
        __asm__ volatile (
            "csrr %0, mcycle\n\t"
            "csrr %1, minstret\n\t"
            "csrr %2, mhpmcounter3\n\t"
            "add  %6, %7, %8\n\t"
            "csrr %3, mcycle\n\t"
            "csrr %4, minstret\n\t"
            "csrr %5, mhpmcounter3\n\t"
            : "=&r"(c0), "=&r"(i0), "=&r"(h0),
              "=&r"(c1), "=&r"(i1), "=&r"(h1), "=&r"(q)
            : "r"(num), "r"(den)
        );
        div_base_stall += (c1 - c0) - (i1 - i0) - (h1 - h0);

        __asm__ volatile (
            "csrr %0, mcycle\n\t"
            "csrr %1, minstret\n\t"
            "csrr %2, mhpmcounter3\n\t"
            "divu %6, %7, %8\n\t"
            "csrr %3, mcycle\n\t"
            "csrr %4, minstret\n\t"
            "csrr %5, mhpmcounter3\n\t"
            : "=&r"(c0), "=&r"(i0), "=&r"(h0),
              "=&r"(c1), "=&r"(i1), "=&r"(h1), "=&r"(q)
            : "r"(num), "r"(den)
        );
        div_tot_stall += (c1 - c0) - (i1 - i0) - (h1 - h0);
    }

    CV32E40X_set_mhpmevent3(CV32E40X_HPM_NONE);

    uint32_t extra_mul16  = (mul16_stall  > add16_stall)    ? (mul16_stall  - add16_stall)    : 0U;
    uint32_t extra_mulh16 = (mulh16_stall > add16_stall)    ? (mulh16_stall - add16_stall)    : 0U;
    uint32_t extra_div32  = (div_tot_stall > div_base_stall)? (div_tot_stall - div_base_stall): 0U;

    g_benchmark_report.mul_latency_x10      = 10U + ((extra_mul16  * 10U + 8U)  / 16U);
    g_benchmark_report.mulh_latency_x10     = 10U + ((extra_mulh16 * 10U + 8U)  / 16U);
    g_benchmark_report.divu_avg_latency_x10 = 10U + ((extra_div32  * 10U + 16U) / 32U);

    /* Behavioral 1-cyc MUL: extra_mul16 == 0; PolarFire 4x MACC_PA 4-cyc MUL: extra_mul16 == 48 */
    if (extra_mul16 >= 24U) {
        g_benchmark_report.detected_m_arch = CV32E40X_ARCH_FAST_4X_MACC_PA;
    } else {
        g_benchmark_report.detected_m_arch = CV32E40X_ARCH_ORIG_BEHAVIORAL;
    }

#ifdef CV32E40X_BENCH_FIXED_CLK_HZ
    g_benchmark_report.effective_clk_hz = (uint32_t)CV32E40X_BENCH_FIXED_CLK_HZ;
#else
    g_benchmark_report.effective_clk_hz =
        (g_benchmark_report.detected_m_arch == CV32E40X_ARCH_FAST_4X_MACC_PA)
            ? CV32E40X_FAMILY_FAST_CLK_HZ
            : CV32E40X_FAMILY_ORIG_CLK_HZ;
#endif
    g_benchmark_report.effective_clk_mhz = g_benchmark_report.effective_clk_hz / 1000000UL;
}

/* ============================================================================
 * Kernel 1: Integer ALU, Control-Flow FSM, Linked-List & Insertion Sort
 *           (CoreMark-style pure RV32IC workload — zero MUL/DIV instructions)
 * ========================================================================== */
typedef struct
{
    int16_t next_idx;
    uint16_t key;
    uint32_t payload;
} bench_list_node_t;

static uint32_t BENCH_OPT_ATTR run_k1_alu_ctrl(uint32_t clk_hz)
{
    static const uint8_t fsm_stream[64] = {
        '1','2','4',',','-','3','9',',','+','8','0','5',',','0','x','1',
        'A',',','7','7',',','-','9','0','1',',','4','2',',','0','x','F',
        'F',',','3','1','4',',','-','1','2',',','9','9',',','0','x','2',
        'C',',','6','5','0',',','-','7',',','8','8',',','1','0','0','!'
    };
    bench_list_node_t nodes[32];
    uint32_t sort_arr[24];
    const uint32_t outer_iters = 96U;
    const uint32_t work_ops    = outer_iters * 120U; /* 11,520 logical ops */

        /* Build deterministic scrambled 32-node circular-free linked list */
    for (uint32_t i = 0U; i < 32U; i++) {
        uint32_t perm = (((i << 3U) - i) + 3U) & 31U;
        uint32_t nxt  = ((((i + 1U) << 3U) - (i + 1U)) + 3U) & 31U;
        nodes[perm].next_idx = (i == 31U) ? -1 : (int16_t)nxt;
        nodes[perm].key      = (uint16_t)((perm ^ 0x15U) + 1U);
        nodes[perm].payload  = 0x10203040UL ^ (perm << 8U);
    }
    int16_t head = 3;

    uint32_t acc_crc      = 0x9E3779B9UL;
    uint32_t last_sum     = 0U;
    uint32_t tokens_seen  = 0U;

    uint64_t c0 = CV32E40X_read_mcycle();
    uint64_t i0 = CV32E40X_read_minstret();

    for (uint32_t iter = 0U; iter < outer_iters; iter++) {
        /* Part A: Pointer-chasing linked-list traversal & bitmix */
        int16_t cur = head;
        uint32_t list_acc = iter;
        while (cur >= 0) {
            uint32_t v = nodes[cur].payload ^ ((uint32_t)nodes[cur].key + iter);
            v = ((v << 7U) | (v >> 25U)) + list_acc;
            nodes[cur].payload = v;
            list_acc ^= v;
            cur = nodes[cur].next_idx;
        }

        /* Part B: Branch-intensive token parser Finite State Machine (no MUL!) */
        uint32_t state = 0U; /* 0=START, 1=DEC, 2=HEX */
        int32_t  sign  = 1;
        uint32_t val   = 0U;
        uint32_t t_cnt = 0U;
        for (uint32_t k = 0U; k < 64U; k++) {
            uint8_t ch = fsm_stream[k];
            if ((ch == ',') || (ch == '!')) {
                uint32_t signed_v = (sign < 0) ? (0U - val) : val;
                list_acc += signed_v ^ (t_cnt << 4U);
                state = 0U;
                sign  = 1;
                val   = 0U;
                t_cnt++;
            } else if (state == 0U) {
                if (ch == '-')      { sign = -1; state = 1U; }
                else if (ch == '+') { sign =  1; state = 1U; }
                else if ((ch == '0') && (k + 1U < 64U) && (fsm_stream[k + 1U] == 'x')) {
                    state = 2U;
                    k++;
                } else if ((ch >= '0') && (ch <= '9')) {
                    val = (uint32_t)(ch - '0');
                    state = 1U;
                }
            } else if (state == 1U) {
                /* Multiply by 10 using pure RV32I shifts: (val << 3) + (val << 1) */
                val = (val << 3U) + (val << 1U) + (uint32_t)(ch - '0');
            } else {
                uint32_t nib = (ch <= '9') ? (uint32_t)(ch - '0') : (uint32_t)(ch - 'A' + 10);
                val = (val << 4U) | nib;
            }
        }
        tokens_seen = t_cnt;

        /* Part C: 24-element insertion sort (data-dependent branches & loads/stores) */
        uint32_t raw_sum = 0U;
        for (uint32_t s = 0U; s < 24U; s++) {
            uint32_t elem = (((s << 4U) + s) ^ (iter + 0x5AU)) & 0xFFFFUL;
            sort_arr[s] = elem;
            raw_sum += elem;
        }
        for (uint32_t s = 1U; s < 24U; s++) {
            uint32_t key = sort_arr[s];
            int32_t j = (int32_t)s - 1;
            while ((j >= 0) && (sort_arr[j] > key)) {
                sort_arr[j + 1] = sort_arr[j];
                j--;
            }
            sort_arr[j + 1] = key;
        }
        last_sum = raw_sum;
        acc_crc = ((acc_crc << 5U) | (acc_crc >> 27U)) ^ list_acc ^ sort_arr[12];
    }

    uint64_t dc = CV32E40X_read_mcycle()   - c0;
    uint64_t di = CV32E40X_read_minstret() - i0;

    /* Self-verification: sorted order invariant + element sum invariant + 16 FSM tokens */
    uint32_t sorted_sum = sort_arr[0];
    for (uint32_t s = 1U; s < 24U; s++) {
        if (sort_arr[s] < sort_arr[s - 1U]) {
            return 0x11UL;
        }
        sorted_sum += sort_arr[s];
    }
    if ((sorted_sum != last_sum) || (tokens_seen != 16U)) {
        return 0x12UL;
    }

    populate_kernel_metrics(&g_benchmark_report.k1_alu_ctrl,
                            work_ops, dc, di, acc_crc, clk_hz);
    return 0U;
}

/* ============================================================================
 * Kernel 2: 8x8 32-Bit Integer Matrix Multiply (RV32M `MUL` Throughput)
 * ========================================================================== */
static uint32_t BENCH_OPT_ATTR run_k2_int32_matmul(uint32_t clk_hz)
{
    int32_t mat_a[8][8];
    int32_t mat_b[8][8];
    int32_t mat_c[8][8];
    const uint32_t passes   = 64U;
    const uint32_t work_ops = passes * 512U; /* 32,768 32-bit MACs */

    for (uint32_t r = 0U; r < 8U; r++) {
        for (uint32_t c = 0U; c < 8U; c++) {
            mat_a[r][c] = (int32_t)((r * 13U + c * 7U + 5U) & 0xFFU) - 64;
            mat_b[r][c] = (int32_t)((r * 5U  + c * 19U + 3U) & 0xFFU) - 64;
            mat_c[r][c] = 0;
        }
    }

    uint64_t c0 = CV32E40X_read_mcycle();
    uint64_t i0 = CV32E40X_read_minstret();

    int32_t trace_acc = 0;
    for (uint32_t p = 0U; p < passes; p++) {
        mat_a[p & 7U][(p >> 3U) & 7U] += 1;
        for (uint32_t r = 0U; r < 8U; r++) {
            for (uint32_t c = 0U; c < 8U; c++) {
                int32_t sum = 0;
                for (uint32_t k = 0U; k < 8U; k++) {
                    int32_t prod;
                    __asm__ volatile ("mul %0, %1, %2"
                                      : "=r"(prod)
                                      : "r"(mat_a[r][k]), "r"(mat_b[k][c]));
                    sum += prod;
                }
                mat_c[r][c] = sum;
            }
        }
        trace_acc += mat_c[0][0] ^ mat_c[3][5] ^ mat_c[7][7];
    }

    uint64_t dc = CV32E40X_read_mcycle()   - c0;
    uint64_t di = CV32E40X_read_minstret() - i0;

    /* Algebraic self-verification of final mat_c:
     * sum_{r,c} C[r][c] == sum_k ( (sum_r A[r][k]) * (sum_c B[k][c]) )
     */
    int64_t total_c = 0;
    for (uint32_t r = 0U; r < 8U; r++) {
        for (uint32_t c = 0U; c < 8U; c++) {
            total_c += (int64_t)mat_c[r][c];
        }
    }
    int64_t factored_sum = 0;
    for (uint32_t k = 0U; k < 8U; k++) {
        int64_t col_a = 0;
        int64_t row_b = 0;
        for (uint32_t i = 0U; i < 8U; i++) {
            col_a += (int64_t)mat_a[i][k];
            row_b += (int64_t)mat_b[k][i];
        }
        factored_sum += col_a * row_b;
    }
    if (total_c != factored_sum) {
        return 0x21UL;
    }

    uint32_t csum = (uint32_t)trace_acc ^ (uint32_t)total_c;
    populate_kernel_metrics(&g_benchmark_report.k2_int32_matmul,
                            work_ops, dc, di, csum, clk_hz);
    return 0U;
}

/* ============================================================================
 * Kernel 3: 32-Tap Q1.31 Fixed-Point DSP FIR Filter (RV32M `MULH` Throughput)
 * ========================================================================== */
static const int32_t g_fir_coeffs_q31[32] = {
     -4194304L,  -6291456L,  -8388608L,  -4194304L,
      6291456L,  16777216L,  18874368L,   4194304L,
    -25165824L, -54525952L, -52428800L,   8388608L,
    125829120L, 268435456L, 385875968L, 432013312L,
    432013312L, 385875968L, 268435456L, 125829120L,
      8388608L, -52428800L, -54525952L, -25165824L,
      4194304L,  18874368L,  16777216L,   6291456L,
     -4194304L,  -8388608L,  -6291456L,  -4194304L
};

static uint32_t BENCH_OPT_ATTR run_k3_dsp_q31_fir(uint32_t clk_hz)
{
    const uint32_t n_samples = 256U;
    const uint32_t n_taps    = 32U;
    const uint32_t passes    = 4U;
    const uint32_t work_ops  = passes * n_samples * n_taps; /* 32,768 Q31 DSP MACs */

    /* Initialize deterministic Q1.31 multi-tone waveform */
    for (uint32_t i = 0U; i < (n_samples + n_taps); i++) {
        int32_t tri = (int32_t)((i & 15U) - 8) * 33554432L;
        int32_t saw = (int32_t)((i & 7U)  - 4) * 16777216L;
        g_fir_in_q31[i] = tri + saw;
    }

    int32_t last_y0   = 0;
    int32_t last_y255 = 0;
    uint32_t fir_hash = 0x811C9DC5UL;

    uint64_t c0 = CV32E40X_read_mcycle();
    uint64_t i0 = CV32E40X_read_minstret();

    for (uint32_t p = 0U; p < passes; p++) {
        uint32_t pass_acc = p;
        for (uint32_t n = 0U; n < n_samples; n++) {
            const int32_t *x = &g_fir_in_q31[n];
            int32_t acc = 0;
            for (uint32_t k = 0U; k < n_taps; k++) {
                int32_t hi;
                /* Q1.31 fractional multiply using hardware MULH (upper 32 bits << 1) */
                __asm__ volatile ("mulh %0, %1, %2"
                                  : "=r"(hi)
                                  : "r"(x[k]), "r"(g_fir_coeffs_q31[k]));
                acc += (int32_t)((uint32_t)hi << 1U);
            }
            if (n == 0U)   { last_y0   = acc; }
            if (n == 255U) { last_y255 = acc; }
            pass_acc = ((pass_acc << 3U) | (pass_acc >> 29U)) ^ (uint32_t)acc;
        }
        fir_hash ^= pass_acc;
    }

    uint64_t dc = CV32E40X_read_mcycle()   - c0;
    uint64_t di = CV32E40X_read_minstret() - i0;

    /* Independent 64-bit reference check on output samples y[0] and y[255] */
    int32_t ref_y0 = 0;
    int32_t ref_y255 = 0;
    for (uint32_t k = 0U; k < n_taps; k++) {
        int32_t h0   = (int32_t)(((int64_t)g_fir_in_q31[k] *
                                  (int64_t)g_fir_coeffs_q31[k]) >> 32);
        int32_t h255 = (int32_t)(((int64_t)g_fir_in_q31[255U + k] *
                                  (int64_t)g_fir_coeffs_q31[k]) >> 32);
        ref_y0   += (int32_t)((uint32_t)h0 << 1U);
        ref_y255 += (int32_t)((uint32_t)h255 << 1U);
    }
    if ((last_y0 != ref_y0) || (last_y255 != ref_y255)) {
        return 0x31UL;
    }

    populate_kernel_metrics(&g_benchmark_report.k3_dsp_q31_fir,
                            work_ops, dc, di, fir_hash, clk_hz);
    return 0U;
}

/* ============================================================================
 * Kernel 4: RV32M Division & Modulo (Euclidean GCD & Base-10 Radix Extraction)
 * ========================================================================== */
static uint32_t BENCH_OPT_ATTR run_k4_div_radix_gcd(uint32_t clk_hz)
{
    const uint32_t items = 256U;
    uint32_t div_ops     = 0U;
    uint32_t hash        = 0xA5A5F00DUL;
    uint32_t fib_gcd     = 0U;
    uint32_t bad_reconst = 0U;

    uint64_t c0 = CV32E40X_read_mcycle();
    uint64_t i0 = CV32E40X_read_minstret();

    for (uint32_t idx = 0U; idx < items; idx++) {
        /* Part A: Unsigned base-10 digit extraction & reconstruction check */
        uint32_t orig = 123456789UL + (idx * 987651UL);
        uint32_t tmp  = orig;
        uint8_t  digits[10];
        uint32_t nd = 0U;
        while (tmp != 0U) {
            uint32_t q, r;
            __asm__ volatile (
                "divu %0, %2, %3\n\t"
                "remu %1, %2, %3\n\t"
                : "=&r"(q), "=&r"(r)
                : "r"(tmp), "r"(10UL)
            );
            digits[nd++] = (uint8_t)r;
            tmp = q;
            div_ops += 2U;
        }
        uint32_t rec = 0U;
        while (nd > 0U) {
            nd--;
            rec = (rec * 10U) + (uint32_t)digits[nd];
        }
        if (rec != orig) {
            bad_reconst++;
        }

        /* Part B: Euclidean GCD using signed REM (includes Fibonacci F24/F23 @ idx==0) */
        int32_t ga = (idx == 0U) ? 46368L : (int32_t)(46368UL + idx * 313UL);
        int32_t gb = (idx == 0U) ? 28657L : (int32_t)(28657UL + idx * 197UL);
        while (gb != 0) {
            int32_t rem_v;
            __asm__ volatile ("rem %0, %1, %2" : "=r"(rem_v) : "r"(ga), "r"(gb));
            ga = gb;
            gb = rem_v;
            div_ops++;
        }
        if (idx == 0U) {
            fib_gcd = (uint32_t)ga;
        }
        hash = ((hash << 7U) | (hash >> 25U)) ^ rec ^ (uint32_t)ga;
    }

    uint64_t dc = CV32E40X_read_mcycle()   - c0;
    uint64_t di = CV32E40X_read_minstret() - i0;

    /* Consecutive Fibonacci numbers F24=46368 and F23=28657 are coprime (GCD == 1) */
    if ((bad_reconst != 0U) || (fib_gcd != 1UL)) {
        return 0x41UL;
    }

    populate_kernel_metrics(&g_benchmark_report.k4_div_radix_gcd,
                            div_ops, dc, di, hash, clk_hz);
    return 0U;
}

/* ============================================================================
 * Kernel 5: AXI4 LSRAM Memory Bandwidth (Read / Write / Copy) & Byte CRC-32
 * ========================================================================== */
static uint32_t BENCH_OPT_ATTR run_k5_axi_mem_and_crc32(uint32_t clk_hz)
{
    for (uint32_t i = 0U; i < AXI_BENCH_WORDS; i++) {
        g_axi_src_buf[i] = 0x3C6EF372UL ^ (i * 0x01010105UL);
        g_axi_dst_buf[i] = 0UL;
    }

    const uint32_t total_words_sub = AXI_BENCH_WORDS * AXI_BENCH_PASSES; /* 16,384 words */
    const uint32_t total_bytes_sub = total_words_sub * 4U;               /* 65,536 B */

    uint64_t k5_c0 = CV32E40X_read_mcycle();
    uint64_t k5_i0 = CV32E40X_read_minstret();

    /* 5A. Sequential 32-bit AXI4 LSRAM Read Throughput (8x unrolled LW) */
    uint32_t rd_sum = 0U;
    uint64_t r_c0 = CV32E40X_read_mcycle();
    for (uint32_t p = 0U; p < AXI_BENCH_PASSES; p++) {
        const volatile uint32_t *s = g_axi_src_buf;
        for (uint32_t i = 0U; i < AXI_BENCH_WORDS; i += 8U) {
            uint32_t w0 = s[i + 0U];
            uint32_t w1 = s[i + 1U];
            uint32_t w2 = s[i + 2U];
            uint32_t w3 = s[i + 3U];
            uint32_t w4 = s[i + 4U];
            uint32_t w5 = s[i + 5U];
            uint32_t w6 = s[i + 6U];
            uint32_t w7 = s[i + 7U];
            rd_sum ^= (w0 + w1 + w2 + w3) ^ (w4 + w5 + w6 + w7);
        }
    }
    uint64_t rd_cycles = CV32E40X_read_mcycle() - r_c0;

    /* 5B. Sequential 32-bit AXI4 LSRAM Write Throughput (8x unrolled SW) */
    uint64_t w_c0 = CV32E40X_read_mcycle();
    for (uint32_t p = 0U; p < AXI_BENCH_PASSES; p++) {
        volatile uint32_t *d = g_axi_dst_buf;
        uint32_t pat = 0xA55A0000UL | p;
        for (uint32_t i = 0U; i < AXI_BENCH_WORDS; i += 8U) {
            d[i + 0U] = pat;
            d[i + 1U] = pat;
            d[i + 2U] = pat;
            d[i + 3U] = pat;
            d[i + 4U] = pat;
            d[i + 5U] = pat;
            d[i + 6U] = pat;
            d[i + 7U] = pat;
        }
    }
    uint64_t wr_cycles = CV32E40X_read_mcycle() - w_c0;

    /* 5C. Sequential 32-bit AXI4 LSRAM Block Copy (4x unrolled LW+SW) */
    uint64_t cp_c0 = CV32E40X_read_mcycle();
    for (uint32_t p = 0U; p < AXI_BENCH_PASSES; p++) {
        const volatile uint32_t *s = g_axi_src_buf;
        volatile uint32_t       *d = g_axi_dst_buf;
        for (uint32_t i = 0U; i < AXI_BENCH_WORDS; i += 4U) {
            uint32_t t0 = s[i + 0U];
            uint32_t t1 = s[i + 1U];
            uint32_t t2 = s[i + 2U];
            uint32_t t3 = s[i + 3U];
            d[i + 0U] = t0;
            d[i + 1U] = t1;
            d[i + 2U] = t2;
            d[i + 3U] = t3;
        }
    }
    uint64_t cp_cycles = CV32E40X_read_mcycle() - cp_c0;

    /* 5D. Narrow Byte Load (`LBU`) IEEE 802.3 CRC-32 over copied 1 KB buffer */
    const uint8_t *bptr = (const uint8_t *)g_axi_dst_buf;
    uint32_t crc = 0xFFFFFFFFUL;
    for (uint32_t b = 0U; b < AXI_BENCH_BYTES; b++) {
        crc ^= (uint32_t)bptr[b];
        for (uint32_t bit = 0U; bit < 8U; bit++) {
            uint32_t mask = 0U - (crc & 1UL);
            crc = (crc >> 1U) ^ (0xEDB88320UL & mask);
        }
    }
    crc ^= 0xFFFFFFFFUL;

    uint64_t k5_dc = CV32E40X_read_mcycle()   - k5_c0;
    uint64_t k5_di = CV32E40X_read_minstret() - k5_i0;

    /* Verify copied destination buffer matches source buffer word-for-word */
    for (uint32_t i = 0U; i < AXI_BENCH_WORDS; i++) {
        if (g_axi_dst_buf[i] != g_axi_src_buf[i]) {
            return 0x51UL;
        }
    }

    if (rd_cycles == 0ULL) { rd_cycles = 1ULL; }
    if (wr_cycles == 0ULL) { wr_cycles = 1ULL; }
    if (cp_cycles == 0ULL) { cp_cycles = 1ULL; }

    g_benchmark_report.axi_read_cyc_per_word_x100 =
        (uint32_t)((rd_cycles * 100ULL) / (uint64_t)total_words_sub);
    g_benchmark_report.axi_write_cyc_per_word_x100 =
        (uint32_t)((wr_cycles * 100ULL) / (uint64_t)total_words_sub);

    /* Bandwidth in decimal MB/s (10^6 bytes/sec): bytes * (clk_hz / 10^6) / cycles */
    uint64_t clk_mhz64 = (uint64_t)(clk_hz / 1000000UL);
    g_benchmark_report.axi_read_mbps =
        (uint32_t)(((uint64_t)total_bytes_sub * clk_mhz64) / rd_cycles);
    g_benchmark_report.axi_write_mbps =
        (uint32_t)(((uint64_t)total_bytes_sub * clk_mhz64) / wr_cycles);
    /* Copy moves 1 read byte + 1 write byte = 2 bytes of AXI traffic per copied byte */
    g_benchmark_report.axi_copy_mbps =
        (uint32_t)(((uint64_t)total_bytes_sub * 2ULL * clk_mhz64) / cp_cycles);

    /* work_ops = total 32-bit words transferred across Read + Write + 2*Copy + CRC */
    const uint32_t work_ops = (total_words_sub * 4U) + AXI_BENCH_BYTES;
    populate_kernel_metrics(&g_benchmark_report.k5_axi_mem_crc,
                            work_ops, k5_dc, k5_di, crc ^ rd_sum, clk_hz);
    return 0U;
}

/* ============================================================================
 * Kernel 6: Vectored CLINT Interrupt Entry, Exit & Round-Trip Latency Benchmark
 * ========================================================================== */
static uint32_t BENCH_OPT_ATTR run_k6_irq_latency(uint32_t clk_hz)
{
    const uint32_t n_irqs = 64U;
    uint32_t sum_entry = 0U;
    uint32_t sum_exit  = 0U;
    uint32_t sum_rt    = 0U;

    CV32E40X_systick_stop();
    CV32E40X_clear_soft_irq();
    CV32E40X_disable_interrupts();

    g_bench_irq_hits         = 0U;
    g_bench_irq_probe_active = 1U;

    /* Count actual hardware interrupts taken using Zihpm mhpmcounter3 */
    CV32E40X_write_mhpmcounter3(0ULL);
    CV32E40X_set_mhpmevent3(CV32E40X_HPM_INTR_TAKEN);

    CV32E40X_enable_local_irq(CV32E40X_SOFT_IRQn);
    CV32E40X_enable_interrupts();

    volatile uint32_t * const msip_ptr = &MSIP;
    const uint32_t one = 1U;

    uint64_t c0 = CV32E40X_read_mcycle();
    uint64_t i0 = CV32E40X_read_minstret();

    for (uint32_t k = 0U; k < n_irqs; k++) {
        uint32_t expected = k + 1U;
        uint32_t t_trig, t_done;

        /* Read mcycle right before storing MSIP=1; ISR fires synchronously inside
         * the pipeline within ~3-6 cycles of the AXI CLINT store completing.
         */
        __asm__ volatile (
            "csrr %0, mcycle\n\t"
            "sw   %2, 0(%3)\n\t"
            "nop\n\t"
            "nop\n\t"
            : "=&r"(t_trig)
            : "0"(0U), "r"(one), "r"(msip_ptr)
            : "memory"
        );

        while (g_bench_irq_hits < expected) {
            /* Spin only if ISR hasn't retired yet */
        }
        t_done = (uint32_t)read_csr(mcycle);

        uint32_t d_entry = g_bench_isr_entry_cy - t_trig;
        uint32_t d_exit  = t_done - g_bench_isr_exit_cy;
        uint32_t d_rt    = t_done - t_trig;

        sum_entry += d_entry;
        sum_exit  += d_exit;
        sum_rt    += d_rt;
    }

    uint64_t dc = CV32E40X_read_mcycle()   - c0;
    uint64_t di = CV32E40X_read_minstret() - i0;

    CV32E40X_set_mhpmevent3(CV32E40X_HPM_NONE);
    uint32_t hpm_irqs = (uint32_t)CV32E40X_read_mhpmcounter3();

    CV32E40X_disable_interrupts();
    g_bench_irq_probe_active = 0U;

    if ((g_bench_irq_hits != n_irqs) || (hpm_irqs != n_irqs)) {
        return 0x61UL;
    }

    uint32_t avg_entry = sum_entry / n_irqs;
    uint32_t avg_exit  = sum_exit  / n_irqs;
    uint32_t avg_rt    = sum_rt    / n_irqs;
    uint32_t clk_mhz   = clk_hz / 1000000UL;

    g_benchmark_report.irq_entry_cycles     = avg_entry;
    g_benchmark_report.irq_exit_cycles      = avg_exit;
    g_benchmark_report.irq_roundtrip_cycles = avg_rt;
    g_benchmark_report.irq_roundtrip_ns     = (clk_mhz > 0U)
                                                ? ((avg_rt * 1000U) / clk_mhz)
                                                : 0U;
    g_benchmark_report.hpm_intr_taken_cnt   = hpm_irqs;

    populate_kernel_metrics(&g_benchmark_report.k6_irq_latency,
                            n_irqs, dc, di, (hpm_irqs << 16U) | n_irqs, clk_hz);
    return 0U;
}

/* ============================================================================
 * Top-Level Cross-Family Benchmark Runner
 * ========================================================================== */
uint32_t CV32E40X_run_benchmark(void)
{
    volatile uint32_t *mailbox = (volatile uint32_t *)BENCHMARK_MAILBOX_ADDR;

    g_benchmark_report.magic_status     = BENCH_MAGIC_RUNNING;
    g_benchmark_report.benchmark_passed = 0U;
    g_benchmark_report.failure_code     = 0U;
    mailbox[0] = BENCH_MAGIC_RUNNING;

    /* Ensure clean, deterministic interrupt-free state before profiling */
    CV32E40X_disable_interrupts();
    CV32E40X_systick_stop();
    CV32E40X_clear_soft_irq();
    CV32E40X_write_mcountinhibit(0UL);

    /* Auto-detect Fast 4x MACC_PA (108 MHz) vs. Original Behavioral (78 MHz) */
    profile_m_ext_latencies();
    uint32_t clk_hz = g_benchmark_report.effective_clk_hz;

    /* Set CLINT MTIME_PRESCALER = 1 during benchmark so external CLINT MTIME
     * provides an independent 1:1 cycle cross-check against internal mcycle!
     */
    CV32E40X_set_mtime_prescaler(1U);
    uint64_t mtime_start = CV32E40X_read_mtime();

    uint32_t err = 0U;
    if (err == 0U) { err = run_k1_alu_ctrl(clk_hz); }
    if (err == 0U) { err = run_k2_int32_matmul(clk_hz); }
    if (err == 0U) { err = run_k3_dsp_q31_fir(clk_hz); }
    if (err == 0U) { err = run_k4_div_radix_gcd(clk_hz); }
    if (err == 0U) { err = run_k5_axi_mem_and_crc32(clk_hz); }
    if (err == 0U) { err = run_k6_irq_latency(clk_hz); }

    uint64_t mtime_elapsed = CV32E40X_read_mtime() - mtime_start;
    /* Restore standard Mi-V / RISC-V prescaler = 100 */
    CV32E40X_set_mtime_prescaler(100U);

    uint64_t tot_cyc = (uint64_t)g_benchmark_report.k1_alu_ctrl.cycles +
                       (uint64_t)g_benchmark_report.k2_int32_matmul.cycles +
                       (uint64_t)g_benchmark_report.k3_dsp_q31_fir.cycles +
                       (uint64_t)g_benchmark_report.k4_div_radix_gcd.cycles +
                       (uint64_t)g_benchmark_report.k5_axi_mem_crc.cycles +
                       (uint64_t)g_benchmark_report.k6_irq_latency.cycles;

    uint64_t tot_ins = (uint64_t)g_benchmark_report.k1_alu_ctrl.instret +
                       (uint64_t)g_benchmark_report.k2_int32_matmul.instret +
                       (uint64_t)g_benchmark_report.k3_dsp_q31_fir.instret +
                       (uint64_t)g_benchmark_report.k4_div_radix_gcd.instret +
                       (uint64_t)g_benchmark_report.k5_axi_mem_crc.instret +
                       (uint64_t)g_benchmark_report.k6_irq_latency.instret;

    g_benchmark_report.total_cycles      = tot_cyc;
    g_benchmark_report.total_instret     = tot_ins;
    g_benchmark_report.clint_1to1_cycles = mtime_elapsed;

    if (tot_cyc > 0ULL && tot_ins > 0ULL) {
        g_benchmark_report.overall_ipc_x1000 = (uint32_t)((tot_ins * 1000ULL) / tot_cyc);
        g_benchmark_report.overall_cpi_x1000 = (uint32_t)((tot_cyc * 1000ULL) / tot_ins);
        g_benchmark_report.total_elapsed_us  = (uint32_t)((tot_cyc * 1000000ULL) / (uint64_t)clk_hz);

        /* Normalized workload reference = 1,000,000 benchmark units across the 6 kernels:
         *   - arch_score_per_mhz : 1,000,000,000 / tot_cyc (higher = fewer cycles / better IPC)
         *   - family_perf_score  : (arch_score_per_mhz * clk_mhz) / 10 (combines IPC x MHz!)
         */
        uint32_t score_per_mhz = (uint32_t)(1000000000ULL / tot_cyc);
        g_benchmark_report.arch_score_per_mhz = score_per_mhz;
        g_benchmark_report.family_perf_score  =
            (score_per_mhz * g_benchmark_report.effective_clk_mhz) / 10U;
    }

    /* Fold deterministic kernel checksums (note: k6 checksum is fixed 0x00400040,
     * and k1..k5 checksums are 100% cycle-independent and identical across ALL
     * 6 FPGA bitstreams in the PolarFire / PolarFire SoC family!)
     */
    uint32_t fold = g_benchmark_report.k1_alu_ctrl.checksum;
    fold = ((fold << 5U) | (fold >> 27U)) ^ g_benchmark_report.k2_int32_matmul.checksum;
    fold = ((fold << 5U) | (fold >> 27U)) ^ g_benchmark_report.k3_dsp_q31_fir.checksum;
    fold = ((fold << 5U) | (fold >> 27U)) ^ g_benchmark_report.k4_div_radix_gcd.checksum;
    fold = ((fold << 5U) | (fold >> 27U)) ^ g_benchmark_report.k5_axi_mem_crc.checksum;
    fold = ((fold << 5U) | (fold >> 27U)) ^ g_benchmark_report.k6_irq_latency.checksum;
    g_benchmark_report.combined_checksum = fold;

    /* Verify external CLINT 1:1 timer advanced in lockstep with CPU mcycle */
    if ((err == 0U) && (mtime_elapsed < tot_cyc)) {
        err = 0x71UL;
    }

    if (err == 0U) {
        g_benchmark_report.benchmark_passed = 1U;
        g_benchmark_report.failure_code     = 0U;
        g_benchmark_report.magic_status     = BENCH_MAGIC_PASS;
    } else {
        g_benchmark_report.benchmark_passed = 0U;
        g_benchmark_report.failure_code     = err;
        g_benchmark_report.magic_status     = BENCH_MAGIC_FAIL_BASE | (err & 0xFFFFUL);
    }

    /* Mirror key cross-family benchmark summary words into LSRAM @ 0x8000_7E00 */
    mailbox[0]  = g_benchmark_report.magic_status;
    mailbox[1]  = g_benchmark_report.detected_m_arch;
    mailbox[2]  = g_benchmark_report.effective_clk_mhz;
    mailbox[3]  = g_benchmark_report.family_perf_score;
    mailbox[4]  = g_benchmark_report.arch_score_per_mhz;
    mailbox[5]  = g_benchmark_report.overall_ipc_x1000;
    mailbox[6]  = g_benchmark_report.total_elapsed_us;
    mailbox[7]  = (uint32_t)g_benchmark_report.total_cycles;
    mailbox[8]  = g_benchmark_report.k1_alu_ctrl.kops_per_sec;
    mailbox[9]  = g_benchmark_report.k2_int32_matmul.kops_per_sec;
    mailbox[10] = g_benchmark_report.k3_dsp_q31_fir.kops_per_sec;
    mailbox[11] = g_benchmark_report.k4_div_radix_gcd.kops_per_sec;
    mailbox[12] = g_benchmark_report.axi_copy_mbps;
    mailbox[13] = g_benchmark_report.irq_roundtrip_cycles;
    mailbox[14] = g_benchmark_report.irq_roundtrip_ns;
    mailbox[15] = g_benchmark_report.combined_checksum;

    return err;
}
