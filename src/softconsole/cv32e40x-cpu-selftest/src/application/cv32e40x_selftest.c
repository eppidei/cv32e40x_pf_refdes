/*******************************************************************************
 * @file cv32e40x_selftest.c
 * @brief Implementation of the Comprehensive 12-Suite CV32E40X CPU Self-Test
 *        for PolarFire & PolarFire SoC FPGAs.
 *
 * Validates both PolarFire 4x MACC_PA Fast M-Extension builds (108 MHz) and
 * Original Behavioral M-Extension builds (78 MHz) across MPF300 & MPFS250.
 ******************************************************************************/
#pragma GCC optimize ("Og")

#include "cv32e40x_selftest.h"
#include "hal/hal.h"
#include "cv32e40x_hal/cv32e40x_hal.h"

volatile cv32e40x_selftest_report_t g_selftest_report;

/* Shared low-overhead ISR latency timestamp variables for cv32e40x_benchmark.c */
volatile uint32_t g_bench_irq_probe_active = 0U;
volatile uint32_t g_bench_irq_hits         = 0U;
volatile uint32_t g_bench_isr_entry_cy     = 0U;
volatile uint32_t g_bench_isr_exit_cy      = 0U;

/* Trap & ISR verification state */
static volatile uint32_t g_expect_ecall       = 0U;
static volatile uint32_t g_expect_illegal     = 0U;
static volatile uint32_t g_ecall_count        = 0U;
static volatile uint32_t g_illegal_count      = 0U;
static volatile uint32_t g_last_exc_cause     = 0U;
static volatile uint32_t g_last_illegal_len   = 0U;
static volatile uint32_t g_soft_irq_hits      = 0U;
static volatile uint32_t g_systick_irq_hits   = 0U;
static volatile uint32_t g_record_irq_order   = 0U;
static volatile uint32_t g_irq_order_log      = 0U;

/* Aligned LSRAM buffers for AXI4 LSU misaligned tests and Zifencei dynamic code */
static volatile uint8_t  __attribute__((aligned(16))) g_lsu_buf[48];
static volatile uint32_t __attribute__((aligned(16))) g_jit_buf[4];

/* ============================================================================
 * Trap & Interrupt Handlers Overriding Weak Stubs in cv32e40x_stubs.c
 * ========================================================================== */
uintptr_t Exception_Handler(uintptr_t mcause, uintptr_t mepc, uintptr_t mtval)
{
    (void)mtval;

    if ((g_expect_ecall != 0U) && (mcause == EXC_ECALL_FROM_M)) {
        g_last_exc_cause = (uint32_t)mcause;
        g_ecall_count++;
        /* Advance mepc past 32-bit `ecall` instruction (4 bytes) */
        return mepc + 4U;
    }

    if ((g_expect_illegal != 0U) && (mcause == EXC_ILLEGAL_INSTR)) {
        /* Determine RISC-V instruction length from low 16-bit parcel at mepc:
         * mepc is always 2-byte aligned on RV32C; bits [1:0] != 2'b11 => 16-bit (2B),
         * bits [1:0] == 2'b11 => 32-bit (4B).
         */
        uint16_t parcel0 = *(const volatile uint16_t *)mepc;
        uint32_t insn_len = ((parcel0 & 0x0003U) == 0x0003U) ? 4U : 2U;
        g_last_exc_cause   = (uint32_t)mcause;
        g_last_illegal_len = insn_len;
        g_illegal_count++;
        return mepc + (uintptr_t)insn_len;
    }

    /* Unexpected synchronous exception: record failure and halt for debugger.
     * Guard mcause == 3 (EBREAK when dcsr.ebreakm == 0) against recursive trap loops.
     */
    g_selftest_report.first_failure_code = 0xEE00UL | ((uint32_t)mcause & 0xFFUL);
    g_selftest_report.magic_status = SELFTEST_MAGIC_FAIL_BASE | 0xFFUL;
    if (mcause == 3UL) {
        while (1) {}
    }
    __asm__ volatile ("ebreak");
    while (1) {}
    return mepc;
}

void Software_IRQHandler(void)
{
    uint32_t entry_cy = (uint32_t)read_csr(mcycle);
    if (g_bench_irq_probe_active != 0U) {
        g_bench_isr_entry_cy = entry_cy;
        g_bench_irq_hits++;
        g_bench_isr_exit_cy  = (uint32_t)read_csr(mcycle);
        return;
    }

    g_soft_irq_hits++;
    if (g_record_irq_order != 0U) {
        g_irq_order_log = (g_irq_order_log << 4U) | 0x3UL;
    }
}

void SysTick_Handler(void)
{
    g_systick_irq_hits++;
    if (g_record_irq_order != 0U) {
        g_irq_order_log = (g_irq_order_log << 4U) | 0x7UL;
    }
}

/* ============================================================================
 * Pure RV32I Software Reference Models (Zero M-Extension Instructions Used!)
 * Locked to -O0 + asm barrier so GCC can NEVER emit hardware mul/div/rem here.
 * ========================================================================== */
static uint64_t __attribute__((optimize("O0"), noinline))
sw_umul32x32(uint32_t a, uint32_t b)
{
    uint64_t acc  = 0ULL;
    uint64_t mcnd = (uint64_t)a;
    uint32_t mplr = b;

    for (uint32_t i = 0U; i < 32U; i++) {
        __asm__ volatile ("" : "+r"(mplr));
        if ((mplr & 1U) != 0U) {
            acc += mcnd;
        }
        mcnd <<= 1U;
        mplr >>= 1U;
    }
    return acc;
}

static uint32_t sw_ref_mul(uint32_t a, uint32_t b)
{
    return (uint32_t)(sw_umul32x32(a, b) & 0xFFFFFFFFULL);
}

static uint32_t sw_ref_mulhu(uint32_t a, uint32_t b)
{
    return (uint32_t)(sw_umul32x32(a, b) >> 32U);
}

static uint32_t sw_ref_mulh(uint32_t a, uint32_t b)
{
    int neg_a = ((a & 0x80000000UL) != 0UL);
    int neg_b = ((b & 0x80000000UL) != 0UL);
    uint32_t abs_a = neg_a ? (0U - a) : a;
    uint32_t abs_b = neg_b ? (0U - b) : b;
    uint64_t mag   = sw_umul32x32(abs_a, abs_b);
    if (neg_a ^ neg_b) {
        mag = 0ULL - mag;
    }
    return (uint32_t)(mag >> 32U);
}

static uint32_t sw_ref_mulhsu(uint32_t a, uint32_t b)
{
    int neg_a = ((a & 0x80000000UL) != 0UL);
    uint32_t abs_a = neg_a ? (0U - a) : a;
    uint64_t mag   = sw_umul32x32(abs_a, b);
    if (neg_a) {
        mag = 0ULL - mag;
    }
    return (uint32_t)(mag >> 32U);
}

static void __attribute__((optimize("O0"), noinline))
sw_udivrem32(uint32_t n, uint32_t d, uint32_t *q_out, uint32_t *r_out)
{
    if (d == 0U) {
        *q_out = 0xFFFFFFFFUL;
        *r_out = n;
        return;
    }
    uint32_t q = 0U;
    uint64_t r = 0ULL;
    for (int i = 31; i >= 0; i--) {
        __asm__ volatile ("" : "+r"(q));
        r = (r << 1U) | ((uint64_t)((n >> (uint32_t)i) & 1U));
        if (r >= (uint64_t)d) {
            r -= (uint64_t)d;
            q |= (1UL << (uint32_t)i);
        }
    }
    *q_out = q;
    *r_out = (uint32_t)r;
}

static void sw_sdivrem32(uint32_t n, uint32_t d, uint32_t *q_out, uint32_t *r_out)
{
    if (d == 0U) {
        *q_out = 0xFFFFFFFFUL;
        *r_out = n;
        return;
    }
    if ((n == 0x80000000UL) && (d == 0xFFFFFFFFUL)) {
        *q_out = 0x80000000UL;
        *r_out = 0U;
        return;
    }
    int neg_n = ((n & 0x80000000UL) != 0UL);
    int neg_d = ((d & 0x80000000UL) != 0UL);
    uint32_t abs_n = neg_n ? (0U - n) : n;
    uint32_t abs_d = neg_d ? (0U - d) : d;
    uint32_t uq = 0U, ur = 0U;
    sw_udivrem32(abs_n, abs_d, &uq, &ur);
    *q_out = (neg_n ^ neg_d) ? (0U - uq) : uq;
    *r_out = neg_n ? (0U - ur) : ur;
}

/* Deterministic Xorshift32 PRNG (pure RV32I shifts & XORs) */
static inline uint32_t prng_next(uint32_t *state)
{
    uint32_t x = *state;
    x ^= (x << 13U);
    x ^= (x >> 17U);
    x ^= (x << 5U);
    *state = x;
    return x;
}

/* Explicit Hardware RV32M Instruction Wrappers */
static inline uint32_t hw_mul(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("mul %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

static inline uint32_t hw_mulh(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("mulh %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

static inline uint32_t hw_mulhsu(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("mulhsu %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

static inline uint32_t hw_mulhu(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("mulhu %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

static inline uint32_t hw_div(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("div %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

static inline uint32_t hw_divu(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("divu %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

static inline uint32_t hw_rem(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("rem %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

static inline uint32_t hw_remu(uint32_t a, uint32_t b)
{
    uint32_t r;
    __asm__ volatile ("remu %0, %1, %2" : "=r"(r) : "r"(a), "r"(b));
    return r;
}

/* 16 Corner Operands spanning MACC_PA 17/18-bit partial-product boundaries,
 * carry propagation across bits 16/17/31, sign boundaries, and alternating bits.
 */
static const uint32_t g_corner_operands[16] = {
    0x00000000UL,
    0x00000001UL,
    0x00000002UL,
    0x0001FFFFUL, /* MACC_PA 17-bit low slice max */
    0x00020000UL, /* MACC_PA bit 17 boundary */
    0x0003FFFFUL, /* 18-bit unsigned max */
    0x55555555UL, /* Alternating 0101... */
    0x7FFF0001UL,
    0x7FFFFFFFUL, /* INT32_MAX */
    0x80000000UL, /* INT32_MIN */
    0x80000001UL,
    0xAAAAAAAAUL, /* Alternating 1010... */
    0xFFFE0000UL, /* Negative bit-17 boundary */
    0xFFFE0001UL,
    0xFFFFFFFFUL, /* -1 / UINT32_MAX */
    0x9ABCDEF1UL
};

/* ============================================================================
 * Suite 0 (0x001): CSRs, Identity, mcountinhibit & Zihpm Hardware Event Counter
 * ========================================================================== */
static uint32_t test_csr_id_and_hpm(void)
{
    uint32_t misa_v      = (uint32_t)read_csr(misa);
    uint32_t mvendorid_v = (uint32_t)read_csr(mvendorid);
    uint32_t marchid_v   = (uint32_t)read_csr(marchid);
    uint32_t mimpid_v    = (uint32_t)read_csr(mimpid);
    uint32_t mhartid_v   = (uint32_t)read_csr(mhartid);
    uint32_t mtvec_v     = (uint32_t)read_csr(mtvec);

    g_selftest_report.misa_val      = misa_v;
    g_selftest_report.mvendorid_val = mvendorid_v;
    g_selftest_report.marchid_val   = marchid_v;
    g_selftest_report.mimpid_val    = mimpid_v;
    g_selftest_report.mhartid_val   = mhartid_v;
    g_selftest_report.mtvec_val     = mtvec_v;

    /* Expect MXL=1 (RV32, bits[31:30]==01) and I + M + C bits set */
    const uint32_t expect_isa = (1UL << 30U) | (1UL << 8U) | (1UL << 12U) | (1UL << 2U);
    if ((misa_v & expect_isa) != expect_isa) {
        return 0x0101UL;
    }
    /* OpenHW CV32E40X marchid == 0x14 (20), mhartid == 0 */
    if ((marchid_v != 0x14UL) || (mhartid_v != 0UL)) {
        return 0x0102UL;
    }
    /* Verify mtvec is 128-byte aligned and in Vectored Mode (bit 0 == 1) */
    if (((mtvec_v & 0x7EUL) != 0UL) || ((mtvec_v & 0x1UL) != 1UL)) {
        return 0x0103UL;
    }

    /* Exercise all 6 CSR instruction encodings on mscratch:
     * csrrw, csrrs, csrrc, csrrwi, csrrsi, csrrci
     */
    write_csr(mscratch, 0xA5A50000UL);
    uint32_t prev = (uint32_t)swap_csr(mscratch, 0x12340000UL);
    if (prev != 0xA5A50000UL) {
        return 0x0104UL;
    }
    (void)set_csr(mscratch, 0x00000F00UL);
    if ((uint32_t)read_csr(mscratch) != 0x12340F00UL) {
        return 0x0105UL;
    }
    (void)clear_csr(mscratch, 0x02040300UL);
    if ((uint32_t)read_csr(mscratch) != 0x10300C00UL) {
        return 0x0106UL;
    }
    __asm__ volatile ("csrrwi x0, mscratch, 0x15"); /* 0x00000015 */
    __asm__ volatile ("csrrsi x0, mscratch, 0x0A"); /* 0x15 | 0x0A = 0x1F */
    __asm__ volatile ("csrrci x0, mscratch, 0x05"); /* 0x1F & ~0x05 = 0x1A */
    if ((uint32_t)read_csr(mscratch) != 0x0000001AUL) {
        return 0x0107UL;
    }
    write_csr(mscratch, 0UL);

    /* Verify mcountinhibit (0x320) freezes mcycle and minstret when set */
    CV32E40X_write_mcountinhibit(CV32E40X_MCOUNTINHIBIT_CY |
                                 CV32E40X_MCOUNTINHIBIT_IR |
                                 CV32E40X_MCOUNTINHIBIT_HPM3);
    uint32_t cy_f0 = (uint32_t)read_csr(mcycle);
    uint32_t ir_f0 = (uint32_t)read_csr(minstret);
    __asm__ volatile ("nop; nop; nop; nop; nop; nop");
    uint32_t cy_f1 = (uint32_t)read_csr(mcycle);
    uint32_t ir_f1 = (uint32_t)read_csr(minstret);
    CV32E40X_write_mcountinhibit(0UL);

    if ((cy_f0 != cy_f1) || (ir_f0 != ir_f1)) {
        return 0x0108UL;
    }

    /* Verify counters advance once un-inhibited */
    uint64_t c0 = CV32E40X_read_mcycle();
    uint64_t i0 = CV32E40X_read_minstret();
    __asm__ volatile ("nop; nop; nop; nop");
    if ((CV32E40X_read_mcycle() <= c0) || (CV32E40X_read_minstret() <= i0)) {
        return 0x0109UL;
    }

    /* Test Zihpm mhpmcounter3 Event A: count retired 16-bit compressed instructions */
    CV32E40X_set_mhpmevent3(CV32E40X_HPM_NONE);
    CV32E40X_write_mhpmcounter3(0ULL);
    uint32_t rvc_cnt = 0U;
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrw mhpmevent3, %1\n\t"
        ".option rvc\n\t"
        "c.nop\n\t"
        "c.nop\n\t"
        "c.nop\n\t"
        "c.nop\n\t"
        "c.nop\n\t"
        "c.nop\n\t"
        "c.nop\n\t"
        "c.nop\n\t"
        ".option norvc\n\t"
        "csrw mhpmevent3, zero\n\t"
        "csrr %0, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=r"(rvc_cnt)
        : "r"(CV32E40X_HPM_COMPRESSED)
    );
    g_selftest_report.hpm_compressed_cnt = rvc_cnt;
    if (rvc_cnt != 8U) {
        return 0x010AUL;
    }

    /* Test Zihpm mhpmcounter3 Event B: count taken conditional branches (expect 6) */
    CV32E40X_write_mhpmcounter3(0ULL);
    uint32_t br_taken_cnt = 0U;
    uint32_t loop_i = 7U; /* bnez taken 6 times (7->6->5->4->3->2->1), not-taken on 1->0 */
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrw mhpmevent3, %2\n\t"
        "1:\n\t"
        "addi %1, %1, -1\n\t"
        "bnez %1, 1b\n\t"
        "csrw mhpmevent3, zero\n\t"
        "csrr %0, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=r"(br_taken_cnt), "+r"(loop_i)
        : "r"(CV32E40X_HPM_BRANCH_TAKEN)
    );
    g_selftest_report.hpm_branch_taken_cnt = br_taken_cnt;
    if (br_taken_cnt != 6U) {
        return 0x010BUL;
    }

    return 0U;
}

/* ============================================================================
 * Suite 1 (0x002): Full RV32I ALU, Compares, LUI/AUIPC & All 0..31 Barrel Shifts
 * ========================================================================== */
static uint32_t __attribute__((noinline))
rv32i_alu_op_helper(uint32_t a, uint32_t b)
{
    uint32_t sum, diff, x_v, o_v, a_v, slt_v, sltu_v;
    __asm__ volatile (
        "add  %0, %7, %8\n\t"
        "sub  %1, %7, %8\n\t"
        "xor  %2, %7, %8\n\t"
        "or   %3, %7, %8\n\t"
        "and  %4, %7, %8\n\t"
        "slt  %5, %7, %8\n\t"
        "sltu %6, %7, %8\n\t"
        : "=&r"(sum), "=&r"(diff), "=&r"(x_v), "=&r"(o_v),
          "=&r"(a_v), "=&r"(slt_v), "=&r"(sltu_v)
        : "r"(a), "r"(b)
    );
    return (((sum ^ diff) + x_v) ^ (o_v + a_v)) ^ ((slt_v << 16U) | sltu_v);
}

static uint32_t test_rv32i_alu_and_shifts(void)
{
    /* ADD/SUB wraparound & signed vs unsigned SLT/SLTU boundary checks */
    uint32_t r1 = rv32i_alu_op_helper(0x80000000UL, 0x7FFFFFFFUL);
    /* sum=0xFFFFFFFF, diff=0x00000001 -> sum^diff=0xFFFFFFFE; x_v=0xFFFFFFFF -> +x_v=0xFFFFFFFD;
     * o_v=0xFFFFFFFF, a_v=0 -> o_v+a_v=0xFFFFFFFF; 0xFFFFFFFD ^ 0xFFFFFFFF = 0x00000002;
     * INT32_MIN < INT32_MAX => slt=1; 0x80000000 < 0x7FFFFFFF => sltu=0 -> ^(0x00010000) = 0x00010002
     */
    if (r1 != 0x00010002UL) {
        return 0x0201UL;
    }

    uint32_t r2 = rv32i_alu_op_helper(0x00000000UL, 0xFFFFFFFFUL);
    /* sum=0xFFFFFFFF, diff=1 -> sum^diff=0xFFFFFFFE; +x_v(0xFFFFFFFF)=0xFFFFFFFD;
     * o_v=0xFFFFFFFF, a_v=0 -> ^0xFFFFFFFF = 2; 0 < -1 signed => slt=0; 0 < UINT_MAX => sltu=1 -> 0x00000003
     */
    if (r2 != 0x00000003UL) {
        return 0x0202UL;
    }

    /* Immediate ALU ops: ADDI (-2048 & +2047), SLTI, SLTIU, XORI, ORI, ANDI, LUI, AUIPC */
    uint32_t imm_check = 0U;
    uint32_t pc_here   = 0U;
    __asm__ volatile (
        "lui   t0, 0x80001\n\t"          /* 0x80001000 */
        "addi  t0, t0, -2048\n\t"        /* 0x80000800 */
        "addi  t0, t0, 2047\n\t"         /* 0x80000FFF */
        "slti  t1, t0, 0\n\t"            /* negative -> 1 */
        "sltiu t2, t0, -1\n\t"           /* 0x80000FFF < 0xFFFFFFFF -> 1 */
        "xori  t0, t0, -1\n\t"           /* ~0x80000FFF = 0x7FFFF000 */
        "ori   t0, t0, 0x05A\n\t"        /* 0x7FFFF05A */
        "andi  t0, t0, 0x0FF\n\t"        /* 0x0000005A */
        "add   t0, t0, t1\n\t"           /* 0x5B */
        "add   %0, t0, t2\n\t"           /* 0x5C */
        "auipc %1, 0\n\t"
        : "=r"(imm_check), "=r"(pc_here)
        :
        : "t0", "t1", "t2"
    );
    if (imm_check != 0x5CUL) {
        return 0x0203UL;
    }
    /* AUIPC must fall within 32 KB PolarFire LSRAM (0x8000_0000 .. 0x8000_7FFF) */
    if ((pc_here < 0x80000000UL) || (pc_here >= 0x80008000UL)) {
        return 0x0204UL;
    }

    /* Exhaustive barrel shifter test across all 32 shift amounts (0..31) + shamt[5] masking */
    const uint32_t neg_pat = 0xA5C38001UL;
    const uint32_t pos_pat = 0x5A3C7FF1UL;

    for (uint32_t sh = 0U; sh < 32U; sh++) {
        uint32_t hw_sll, hw_srl, hw_sra, hw_sra_pos, hw_sll_masked;
        uint32_t sh_plus_32 = sh | 32U; /* RV32I must mask register shift amount with 0x1F */

        __asm__ volatile (
            "sll %0, %5, %7\n\t"
            "srl %1, %5, %7\n\t"
            "sra %2, %5, %7\n\t"
            "sra %3, %6, %7\n\t"
            "sll %4, %5, %8\n\t"
            : "=&r"(hw_sll), "=&r"(hw_srl), "=&r"(hw_sra),
              "=&r"(hw_sra_pos), "=&r"(hw_sll_masked)
            : "r"(neg_pat), "r"(pos_pat), "r"(sh), "r"(sh_plus_32)
        );

        uint32_t exp_sll = (sh == 0U) ? neg_pat : (neg_pat << sh);
        uint32_t exp_srl = (sh == 0U) ? neg_pat : (neg_pat >> sh);
        uint32_t exp_sra = (sh == 0U) ? neg_pat :
                           ((neg_pat >> sh) | (0xFFFFFFFFUL << (32U - sh)));
        uint32_t exp_sra_pos = (sh == 0U) ? pos_pat : (pos_pat >> sh);

        if ((hw_sll != exp_sll) || (hw_sll_masked != exp_sll) ||
            (hw_srl != exp_srl) || (hw_sra != exp_sra) ||
            (hw_sra_pos != exp_sra_pos)) {
            return 0x0210UL + sh;
        }
    }

    return 0U;
}

/* ============================================================================
 * Suite 2 (0x004): All 6 Conditional Branches (Fwd/Bwd) & JAL/JALR LSB Masking
 * ========================================================================== */
static uint32_t test_branches_and_jumps(void)
{
    uint32_t mask = 0U;
    uint32_t neg_min = 0x80000000UL;
    uint32_t pos_max = 0x7FFFFFFFUL;

    /* Test BEQ, BNE, BLT, BGE, BLTU, BGEU in both not-taken and taken directions,
     * plus a backward taken branch and JALR with bit 0 = 1 (RISC-V LSB clearing).
     */
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        /* 1. BEQ: not-taken then taken (bit 0) */
        "beq  %1, %2, 99f\n\t"
        "beq  %1, %1, 1f\n\t"
        "j    99f\n\t"
        "1: ori %0, %0, 0x01\n\t"

        /* 2. BNE: not-taken then taken (bit 1) */
        "bne  %2, %2, 99f\n\t"
        "bne  %1, %2, 2f\n\t"
        "j    99f\n\t"
        "2: ori %0, %0, 0x02\n\t"

        /* 3. BLT signed: pos_max < neg_min (false), neg_min < pos_max (true) (bit 2) */
        "blt  %2, %1, 99f\n\t"
        "blt  %1, %2, 3f\n\t"
        "j    99f\n\t"
        "3: ori %0, %0, 0x04\n\t"

        /* 4. BGE signed: neg_min >= pos_max (false), equal >= equal (true) (bit 3) */
        "bge  %1, %2, 99f\n\t"
        "bge  %1, %1, 4f\n\t"
        "j    99f\n\t"
        "4: ori %0, %0, 0x08\n\t"

        /* 5. BLTU unsigned: 0x80000000 < 0x7FFFFFFF (false), 0x7FFFFFFF < 0x80000000 (true) (bit 4) */
        "bltu %1, %2, 99f\n\t"
        "bltu %2, %1, 5f\n\t"
        "j    99f\n\t"
        "5: ori %0, %0, 0x10\n\t"

        /* 6. BGEU unsigned: 0x7FFFFFFF >= 0x80000000 (false), 0x80000000 >= 0x7FFFFFFF (true) (bit 5) */
        "bgeu %2, %1, 99f\n\t"
        "bgeu %1, %2, 6f\n\t"
        "j    99f\n\t"

        /* Backward branch target (bit 6) */
        "7:\n\t"
        "ori  %0, %0, 0x40\n\t"
        "j    8f\n\t"

        "6:\n\t"
        "ori  %0, %0, 0x20\n\t"
        "bge  %2, %1, 7b\n\t"            /* Backward taken conditional branch! */
        "j    99f\n\t"

        /* 8. JAL + JALR with odd target address (target | 1) must mask bit 0 cleanly (bit 7) */
        "8:\n\t"
        "la   t0, 9f\n\t"
        "ori  t0, t0, 1\n\t"             /* Set LSB = 1 */
        "jalr t1, 0(t0)\n\t"
        "10:\n\t"
        "j    99f\n\t"
        "9:\n\t"
        "la   t2, 10b\n\t"
        "bne  t1, t2, 99f\n\t"           /* Verify JALR link register == exact PC+4 */
        "ori  %0, %0, 0x80\n\t"
        "99:\n\t"
        ".option pop\n\t"
        : "+r"(mask)
        : "r"(neg_min), "r"(pos_max)
        : "t0", "t1", "t2"
    );

    if (mask != 0xFFUL) {
        return 0x0301UL;
    }
    return 0U;
}

/* ============================================================================
 * Suite 3 (0x008): Pipeline RAW Hazards, Forwarding & Load-Use / JALR Stalls
 * ========================================================================== */
static uint32_t test_pipeline_hazards(void)
{
    volatile uint32_t mem_vals[4];
    mem_vals[0] = 0x13572468UL;
    mem_vals[1] = 0x00000007UL;
    mem_vals[2] = 0x00000009UL;
    mem_vals[3] = 0U;

    uint32_t out_res   = 0U;
    uint32_t ld_stalls = 0U;

    /* Count actual hardware load-use stall events in mhpmcounter3 while
     * executing back-to-back EX->EX, WB->EX, Load->Use, Load->JALR,
     * MUL->ALU, DIV->ALU, and CSR-write->CSR-read dependencies!
     */
    CV32E40X_write_mhpmcounter3(0ULL);

    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrw mhpmevent3, %3\n\t"

        /* EX->EX & WB->EX back-to-back RAW chain */
        "li   t0, 0x10\n\t"
        "addi t1, t0, 0x05\n\t"          /* EX->EX: t1 = 0x15 */
        "add  t2, t1, t0\n\t"            /* EX->EX (t1) + WB->EX (t0): t2 = 0x25 */
        "sub  t3, t2, t1\n\t"            /* t3 = 0x10 */
        "slli t3, t3, 2\n\t"             /* t3 = 0x40 */

        /* Same-word 16-bit RVC Load->ALU hazard (both fetched in one 32b AXI beat,
         * guaranteeing consumer is in ID while c.lw is in EX -> id_ld_stall!)
         */
        ".balign 4\n\t"
        ".option rvc\n\t"
        "mv   a3, %2\n\t"
        "c.lw a2, 0(a3)\n\t"             /* 2B @ +0: a2 = 0x13572468 */
        "c.add a2, a2\n\t"               /* 2B @ +2: immediate ID load-use stall! */
        ".option norvc\n\t"

        /* 32-bit Load-use hazard #1: LW immediately consumed by ADD */
        "lw   t4, 0(%2)\n\t"             /* t4 = 0x13572468 */
        "add  t3, t3, t4\n\t"            /* t3 = 0x135724A8 */

        /* Load-use hazard #2: LW immediately consumed by MUL, then MUL->ADD, DIV->SUB */
        "lw   t5, 4(%2)\n\t"             /* t5 = 7 */
        "mul  t5, t5, %4\n\t"            /* t5 = 7 * 11 = 77 (triggers id_ld_stall!) */
        "add  t3, t3, t5\n\t"            /* MUL->ALU hazard: t3 = 0x135724F5 */
        "lw   t6, 8(%2)\n\t"             /* t6 = 9 */
        "divu t5, t5, t6\n\t"            /* Load-use + DIV: 77 / 9 = 8 */
        "sub  t3, t3, t5\n\t"            /* DIV->ALU hazard: t3 = 0x135724ED */

        /* Load->JALR register hazard (triggers id_jalr_stall!) */
        "la   t0, 1f\n\t"
        "sw   t0, 12(%2)\n\t"
        "lw   t1, 12(%2)\n\t"
        "jalr t0, 0(t1)\n\t"
        "addi t3, zero, 0\n\t"           /* Skipped if JALR hazard works properly */
        "1:\n\t"

        /* CSR write -> immediate CSR read hazard (csr_hz_o) */
        "csrw mscratch, t3\n\t"
        "csrr %0, mscratch\n\t"
        "csrw mscratch, zero\n\t"

        "csrw mhpmevent3, zero\n\t"
        "csrr %1, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=&r"(out_res), "=&r"(ld_stalls)
        : "r"(mem_vals),
          "r"(CV32E40X_HPM_LD_STALL | CV32E40X_HPM_WB_DATA_STALL),
          "r"(11UL)
        : "a2", "a3", "t0", "t1", "t2", "t3", "t4", "t5", "t6", "memory"
    );

    g_selftest_report.hpm_ld_stall_cnt = ld_stalls;

    if (out_res != 0x135724EDUL) {
        return 0x0401UL;
    }
    /* At least 3 load-use hazards must have been detected & stalled by ID stage */
    if (ld_stalls < 3U) {
        return 0x0402UL;
    }

    return 0U;
}

/* ============================================================================
 * Suite 4 (0x010): AXI4 LSU Byte Lanes & Hardware Misaligned Split Loads/Stores
 * ========================================================================== */
static uint32_t test_axi_lsu_and_misaligned(void)
{
    volatile uint32_t *wptr = (volatile uint32_t *)g_lsu_buf;
    for (uint32_t i = 0U; i < 12U; i++) {
        wptr[i] = 0UL;
    }

    /* 4a. Aligned byte stores (SB) across all 4 AXI4 WSTRB lanes (0001..1000) */
    g_lsu_buf[0] = 0x81U;
    g_lsu_buf[1] = 0x7EU;
    g_lsu_buf[2] = 0xF0U;
    g_lsu_buf[3] = 0x3CU;
    if (wptr[0] != 0x3CF07E81UL) {
        return 0x0501UL;
    }

    volatile int8_t *sb_ptr = (volatile int8_t *)g_lsu_buf;
    if (((int32_t)sb_ptr[0] != -127L) || ((int32_t)sb_ptr[1] != 126L) ||
        ((int32_t)sb_ptr[2] != -16L)  || ((uint32_t)g_lsu_buf[2] != 0xF0UL)) {
        return 0x0502UL;
    }

    /* 4b. Aligned halfword stores (SH) across WSTRB 0011 and 1100 */
    volatile uint16_t *uh_ptr = (volatile uint16_t *)&g_lsu_buf[4];
    volatile int16_t  *sh_ptr = (volatile int16_t *)&g_lsu_buf[4];
    uh_ptr[0] = 0x8005U;
    uh_ptr[1] = 0x7FFAU;
    if ((wptr[1] != 0x7FFA8005UL) ||
        ((int32_t)sh_ptr[0] != -32763L) || ((int32_t)sh_ptr[1] != 32762L)) {
        return 0x0503UL;
    }

    /* 4c. Hardware Misaligned Halfword & Word Loads/Stores in LSRAM!
     * Uses explicit inline `sh`, `sw`, `lh`, `lhu`, `lw` at byte offsets +1, +2, +3
     * (bypassing compiler -mstrict-align) to directly exercise CV32E40X's LSU
     * hardware two-beat splitter + CoreAXI4SRAM per-byte WSTRB write enables!
     */
    volatile uint8_t *mbuf = &g_lsu_buf[16];
    for (uint32_t i = 0U; i < 16U; i++) {
        mbuf[i] = (uint8_t)(0xA0U + i);
    }

    uint32_t mis_ops = 0U;

    /* Offset +1 halfword store (nonsplit_misaligned_halfword: WSTRB = 4'b0110) */
    uint32_t v_h1 = 0xBEEFUL;
    uint32_t r_uh1 = 0U;
    int32_t  r_sh1 = 0L;
    __asm__ volatile (
        "sh  %2, 1(%3)\n\t"
        "lhu %0, 1(%3)\n\t"
        "lh  %1, 1(%3)\n\t"
        : "=&r"(r_uh1), "=&r"(r_sh1)
        : "r"(v_h1), "r"(mbuf)
        : "memory"
    );
    if ((r_uh1 != 0x0000BEEFUL) || (r_sh1 != (int32_t)0xFFFFBEEFUL) ||
        (mbuf[0] != 0xA0U) || (mbuf[3] != 0xA3U)) {
        return 0x0504UL;
    }
    mis_ops += 3U;

    /* Offset +3 halfword store (straddles word boundary +3..+4 -> 2-beat LSU split!) */
    uint32_t v_h3 = 0x8123UL;
    uint32_t r_uh3 = 0U;
    int32_t  r_sh3 = 0L;
    __asm__ volatile (
        "sh  %2, 3(%3)\n\t"
        "lhu %0, 3(%3)\n\t"
        "lh  %1, 3(%3)\n\t"
        : "=&r"(r_uh3), "=&r"(r_sh3)
        : "r"(v_h3), "r"(mbuf)
        : "memory"
    );
    if ((r_uh3 != 0x00008123UL) || (r_sh3 != (int32_t)0xFFFF8123UL) ||
        (mbuf[2] != 0xBEU) || (mbuf[5] != 0xA5U)) {
        return 0x0505UL;
    }
    mis_ops += 3U;

    /* Misaligned 32-bit SW + LW at offsets +1, +2, and +3 (all 2-beat word-straddling!) */
    static const uint32_t mis_patterns[3] = {
        0x11223344UL, 0xCAFEBABEUL, 0x89ABCDEFUL
    };
    for (uint32_t off = 1U; off <= 3U; off++) {
        /* Reset sentinel bytes around target window */
        for (uint32_t k = 0U; k < 12U; k++) {
            mbuf[k] = (uint8_t)(0x50U + k);
        }
        volatile uint8_t *ua = mbuf + off;
        uint32_t pat = mis_patterns[off - 1U];
        uint32_t rd  = 0U;

        __asm__ volatile (
            "sw %1, 0(%2)\n\t"
            "lw %0, 0(%2)\n\t"
            : "=r"(rd)
            : "r"(pat), "r"(ua)
            : "memory"
        );

        if (rd != pat) {
            return 0x0510UL + off;
        }
        /* Verify sentinel bytes immediately before & after the 4-byte unaligned store */
        if ((mbuf[off - 1U] != (uint8_t)(0x50U + off - 1U)) ||
            (mbuf[off + 4U] != (uint8_t)(0x50U + off + 4U))) {
            return 0x0520UL + off;
        }
        mis_ops += 2U;
    }

    g_selftest_report.misaligned_lsu_ops = mis_ops;
    return 0U;
}

/* ============================================================================
 * Suite 5 (0x020): Zifencei Dynamic Code Store & FENCE.I I-Fetch Sync
 * ========================================================================== */
typedef uint32_t (*jit_fn_t)(uint32_t);

static uint32_t test_zifencei_dynamic_code(void)
{
    jit_fn_t fn;
    uintptr_t fn_addr = (uintptr_t)g_jit_buf;
    __builtin_memcpy(&fn, &fn_addr, sizeof(fn));

    /* Pass 1: Emit RV32I machine code into LSRAM via M_AXI_DATA:
     *   0x01150513 : addi a0, a0, 17
     *   0x00151513 : slli a0, a0, 1
     *   0x00008067 : jalr x0, 0(ra) (ret)
     */
    g_jit_buf[0] = 0x01150513UL;
    g_jit_buf[1] = 0x00151513UL;
    g_jit_buf[2] = 0x00008067UL;
    g_jit_buf[3] = 0x00000013UL;

    __asm__ volatile ("fence" ::: "memory");
    __asm__ volatile ("fence.i" ::: "memory");

    uint32_t res1 = fn(25U); /* (25 + 17) * 2 = 84 */
    if (res1 != 84UL) {
        return 0x0601UL;
    }

    /* Pass 2: Patch instruction 0 in-place in LSRAM and synchronize via fence.i:
     *   0x06350513 : addi a0, a0, 99
     */
    g_jit_buf[0] = 0x06350513UL;
    __asm__ volatile ("fence" ::: "memory");
    __asm__ volatile ("fence.i" ::: "memory");

    uint32_t res2 = fn(25U); /* (25 + 99) * 2 = 248 */
    if (res2 != 248UL) {
        return 0x0602UL;
    }

    g_selftest_report.zifencei_runs = 2U;
    return 0U;
}

/* ============================================================================
 * Suite 6 (0x040): Full RV32C Compressed Quadrants & +2 Word-Straddling Fetch
 * ========================================================================== */
static uint32_t test_rv32c_full_quadrants(void)
{
    volatile uint32_t stack_slot[2] = { 0x00000100UL, 0U };
    uint32_t res = 0U;

    /* Exercises C0 (c.lw, c.sw), C1 (c.li, c.lui, c.addi, c.srli, c.srai,
     * c.andi, c.sub, c.xor, c.or, c.and, c.j, c.beqz, c.bnez), and
     * C2 (c.slli, c.mv, c.add, c.jr, c.jalr) interleaved with +2-aligned
     * 32-bit instructions straddling 32-bit AXI instruction words!
     * Uses compressed-prime registers s0 (x8), s1 (x9), a2..a5 (x12..x15).
     */
    __asm__ volatile (
        ".option push\n\t"
        ".option rvc\n\t"
        ".balign 4\n\t"
        "c.lw    a2, 0(%1)\n\t"          /* 2B @ +0: a2 = 0x100 */
        ".option norvc\n\t"
        "addi    a2, a2, 0x234\n\t"      /* 4B @ +2 (straddles AXI word!): a2 = 0x334 */
        ".option rvc\n\t"
        "c.li    a3, 5\n\t"              /* 2B: a3 = 5 */
        "1:\n\t"
        "c.addi  a2, 3\n\t"              /* 2B: a2 += 3 (x5 -> +15 => 0x343) */
        "c.addi  a3, -1\n\t"             /* 2B: a3-- */
        "c.bnez  a3, 1b\n\t"             /* 2B: taken 4x, not-taken 1x */
        "c.beqz  a3, 2f\n\t"             /* 2B: taken */
        "c.li    a2, 0\n\t"
        "2:\n\t"
        "c.slli  a2, 2\n\t"              /* 2B: 0x343 << 2 = 0xD0C */
        "c.srli  a2, 1\n\t"              /* 2B: 0x686 */
        "c.lui   t0, 1\n\t"              /* 2B: t0 = 0x00001000 */
        "c.add   a2, t0\n\t"             /* 2B: a2 = 0x1686 */
        "c.li    a4, -16\n\t"            /* 2B: a4 = 0xFFFFFFF0 */
        "c.srai  a4, 2\n\t"              /* 2B: a4 = 0xFFFFFFFC (sign-extended!) */
        "c.andi  a4, 0x1F\n\t"           /* 2B: a4 = 0x1C */
        "c.or    a2, a4\n\t"             /* 2B: 0x1686 | 0x1C = 0x169E */
        "c.li    a5, 0x1F\n\t"           /* 2B: a5 = 0x1F */
        "c.xor   a2, a5\n\t"             /* 2B: 0x169E ^ 0x1F = 0x1681 */
        "c.sub   a2, a5\n\t"             /* 2B: 0x1681 - 0x1F = 0x1662 */
        "c.andi  a5, 0x0F\n\t"           /* 2B: a5 = 0x0F */
        "c.and   a5, a2\n\t"             /* 2B: 0x0F & 0x1662 = 0x02 */
        "c.mv    a4, a5\n\t"             /* 2B: a4 = 0x02 */
        "c.add   a2, a4\n\t"             /* 2B: 0x1662 + 0x02 = 0x1664 */
        "c.j     3f\n\t"                 /* 2B: unconditional RVC jump */
        "c.li    a2, 0\n\t"
        "3:\n\t"
        "la      a4, 4f\n\t"
        "c.jalr  a4\n\t"                 /* 2B: RVC jalr (writes ra = PC+2) */
        "c.j     5f\n\t"
        "4:\n\t"
        "c.addi  a2, 0x10\n\t"           /* 2B: 0x1664 + 0x10 = 0x1674 */
        "c.jr    ra\n\t"                 /* 2B: RVC return */
        "5:\n\t"
        "c.sw    a2, 4(%1)\n\t"          /* 2B: store to stack_slot[1] */
        "c.lw    %0, 4(%1)\n\t"          /* 2B: reload from stack_slot[1] */
        ".option pop\n\t"
        : "=r"(res)
        : "r"(stack_slot)
        : "ra", "t0", "a2", "a3", "a4", "a5", "memory"
    );

    if ((res != 0x1674UL) || (stack_slot[1] != 0x1674UL)) {
        return 0x0701UL;
    }
    return 0U;
}

/* ============================================================================
 * Suite 7 (0x080): Exhaustive RV32M Hardware Multiplier Torture (2,048 Ops)
 * ========================================================================== */
static uint32_t test_rv32m_multiplier_torture(void)
{
    uint32_t checked = 0U;

    /* 7a. 16 x 16 Corner-Case Matrix (256 pairs x 4 ops = 1,024 hardware ops) */
    for (uint32_t i = 0U; i < 16U; i++) {
        uint32_t a = g_corner_operands[i];
        for (uint32_t j = 0U; j < 16U; j++) {
            uint32_t b = g_corner_operands[j];

            if (hw_mul(a, b) != sw_ref_mul(a, b))       { return 0x0801UL; }
            if (hw_mulh(a, b) != sw_ref_mulh(a, b))     { return 0x0802UL; }
            if (hw_mulhsu(a, b) != sw_ref_mulhsu(a, b)) { return 0x0803UL; }
            if (hw_mulhu(a, b) != sw_ref_mulhu(a, b))   { return 0x0804UL; }
            checked += 4U;
        }
    }

    /* 7b. 256 Deterministic Xorshift32 Pseudo-Random Pairs (1,024 hardware ops) */
    uint32_t seed = 0xC0DE4058UL;
    for (uint32_t k = 0U; k < 256U; k++) {
        uint32_t a = prng_next(&seed);
        uint32_t b = prng_next(&seed);

        if (hw_mul(a, b) != sw_ref_mul(a, b))       { return 0x0811UL; }
        if (hw_mulh(a, b) != sw_ref_mulh(a, b))     { return 0x0812UL; }
        if (hw_mulhsu(a, b) != sw_ref_mulhsu(a, b)) { return 0x0813UL; }
        if (hw_mulhu(a, b) != sw_ref_mulhu(a, b))   { return 0x0814UL; }
        checked += 4U;
    }

    /* 7c. Auto-detect hardware multiplier architecture via exact boolean cycle
     *     partition using Zihpm CV32E40X_HPM_ID_INVALID (!id_valid && ex_ready):
     *       Every cycle satisfies: (id_valid && ex_ready) + id_invalid + (!ex_ready) == 1.
     *       Therefore (!ex_ready) multi-cycle EX stall cycles == d_cyc - d_ins - d_id_inv,
     *       100% independent of AXI4 instruction-fetch latency!
     *       - Behavioral 1-cyc MUL : 0 extra (!ex_ready) stall cycles over 8 ADDs
     *       - 4x MACC_PA 4-cyc MUL : 8 * 3 = 24 extra (!ex_ready) stall cycles!
     */
    uint32_t acc   = 0x13579BDFUL;
    uint32_t mul_c = 0x00010003UL;
    uint32_t c0, c1, i0, i1, h0, h1;

    CV32E40X_write_mhpmcounter3(0ULL);
    CV32E40X_set_mhpmevent3(CV32E40X_HPM_ID_INVALID);

    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrr %0, mcycle\n\t"
        "csrr %1, minstret\n\t"
        "csrr %2, mhpmcounter3\n\t"
        "add  %6, %6, %7\n\t" "add  %6, %6, %7\n\t"
        "add  %6, %6, %7\n\t" "add  %6, %6, %7\n\t"
        "add  %6, %6, %7\n\t" "add  %6, %6, %7\n\t"
        "add  %6, %6, %7\n\t" "add  %6, %6, %7\n\t"
        "csrr %3, mcycle\n\t"
        "csrr %4, minstret\n\t"
        "csrr %5, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=&r"(c0), "=&r"(i0), "=&r"(h0),
          "=&r"(c1), "=&r"(i1), "=&r"(h1), "+r"(acc)
        : "r"(mul_c)
    );
    uint32_t add_ex_busy = (c1 - c0) - (i1 - i0) - (h1 - h0);

    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "csrr %0, mcycle\n\t"
        "csrr %1, minstret\n\t"
        "csrr %2, mhpmcounter3\n\t"
        "mul  %6, %6, %7\n\t" "mul  %6, %6, %7\n\t"
        "mul  %6, %6, %7\n\t" "mul  %6, %6, %7\n\t"
        "mul  %6, %6, %7\n\t" "mul  %6, %6, %7\n\t"
        "mul  %6, %6, %7\n\t" "mul  %6, %6, %7\n\t"
        "csrr %3, mcycle\n\t"
        "csrr %4, minstret\n\t"
        "csrr %5, mhpmcounter3\n\t"
        ".option pop\n\t"
        : "=&r"(c0), "=&r"(i0), "=&r"(h0),
          "=&r"(c1), "=&r"(i1), "=&r"(h1), "+r"(acc)
        : "r"(mul_c)
    );
    CV32E40X_set_mhpmevent3(CV32E40X_HPM_NONE);
    uint32_t mul_ex_busy = (c1 - c0) - (i1 - i0) - (h1 - h0);

    g_selftest_report.hw_fast_macc_detected =
        (mul_ex_busy >= (add_ex_busy + 12U)) ? 1U : 0U;
    g_selftest_report.mult_vectors_checked  = checked;
    return 0U;
}

/* ============================================================================
 * Suite 8 (0x100): Exhaustive RV32M Hardware Divider Torture (2,048 Ops)
 * ========================================================================== */
static uint32_t verify_div_pair(uint32_t a, uint32_t b, uint32_t err_base)
{
    uint32_t exp_sq = 0U, exp_sr = 0U;
    uint32_t exp_uq = 0U, exp_ur = 0U;

    sw_sdivrem32(a, b, &exp_sq, &exp_sr);
    sw_udivrem32(a, b, &exp_uq, &exp_ur);

    uint32_t got_sq = hw_div(a, b);
    uint32_t got_sr = hw_rem(a, b);
    uint32_t got_uq = hw_divu(a, b);
    uint32_t got_ur = hw_remu(a, b);

    if (got_sq != exp_sq) { return err_base + 1UL; }
    if (got_sr != exp_sr) { return err_base + 2UL; }
    if (got_uq != exp_uq) { return err_base + 3UL; }
    if (got_ur != exp_ur) { return err_base + 4UL; }

    /* Algebraic identity check for non-zero unsigned division: q*b + r == a */
    if (b != 0U) {
        if ((sw_ref_mul(got_uq, b) + got_ur) != a) {
            return err_base + 5UL;
        }
    }
    return 0U;
}

static uint32_t test_rv32m_divider_torture(void)
{
    uint32_t checked = 0U;
    uint32_t err;

    /* 8a. 16 x 16 Corner-Case Matrix (1,024 ops: includes div0 & INT32_MIN/-1) */
    for (uint32_t i = 0U; i < 16U; i++) {
        for (uint32_t j = 0U; j < 16U; j++) {
            err = verify_div_pair(g_corner_operands[i], g_corner_operands[j], 0x0900UL);
            if (err != 0U) { return err; }
            checked += 4U;
        }
    }

    /* 8b. All 32 CLZ Leading-Zero Shift Distances (32 pairs x 4 ops = 128 ops) */
    for (uint32_t sh = 0U; sh < 32U; sh++) {
        uint32_t dividend = 0xFEDCBA98UL ^ (1UL << sh);
        uint32_t divisor  = (1UL << sh) | ((sh > 0U) ? 1UL : 0UL);
        err = verify_div_pair(dividend, divisor, 0x0910UL);
        if (err != 0U) { return err; }
        checked += 4U;
    }

    /* 8c. 224 Deterministic Pseudo-Random Pairs (224 x 4 ops = 896 ops -> 2,048 total) */
    uint32_t seed = 0x4058D17EUL;
    for (uint32_t k = 0U; k < 224U; k++) {
        uint32_t a = prng_next(&seed);
        uint32_t b = prng_next(&seed);
        /* Mix varying divisor magnitudes so every iteration length 1..32 is stressed */
        if ((k & 3U) == 1U) {
            b >>= (k & 31U);
        }
        err = verify_div_pair(a, b, 0x0920UL);
        if (err != 0U) { return err; }
        checked += 4U;
    }

    g_selftest_report.div_vectors_checked = checked;
    return 0U;
}

/* ============================================================================
 * Suite 9 (0x200): Synchronous Exceptions (ECALL + 32b, CSR & 16b ILLEGAL_INSTR)
 * ========================================================================== */
static uint32_t test_synchronous_exceptions(void)
{
    g_ecall_count      = 0U;
    g_illegal_count    = 0U;
    g_last_exc_cause   = 0U;
    g_last_illegal_len = 0U;

    /* 9a. 32-bit ECALL + caller-saved context preservation across STORE/RESTORE_CONTEXT */
    g_expect_ecall = 1U;
    uint32_t sentinel = 0U;
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "li   t3, 0xCAFE1234\n\t"
        "li   t4, 0x55AA9966\n\t"
        "ecall\n\t"
        "xor  %0, t3, t4\n\t"
        ".option pop\n\t"
        : "=r"(sentinel)
        :
        : "t3", "t4", "memory"
    );
    g_expect_ecall = 0U;

    if ((g_ecall_count != 1U) || (g_last_exc_cause != EXC_ECALL_FROM_M) ||
        (sentinel != (0xCAFE1234UL ^ 0x55AA9966UL))) {
        return 0x0A01UL;
    }

    /* 9b. 32-bit unimplemented custom-0 opcode (0x0000000B -> mcause=2, len=4) */
    g_expect_illegal = 1U;
    uint32_t after_ill32 = 0U;
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        ".4byte 0x0000000B\n\t"          /* Unimplemented custom-0 32-bit instruction */
        "li %0, 0x32B0\n\t"
        ".option pop\n\t"
        : "=r"(after_ill32)
        :
        : "memory"
    );
    if ((g_illegal_count != 1U) || (g_last_exc_cause != EXC_ILLEGAL_INSTR) ||
        (g_last_illegal_len != 4U) || (after_ill32 != 0x32B0UL)) {
        g_expect_illegal = 0U;
        return 0x0A02UL;
    }

    /* 9c. 32-bit unimplemented CSR read (csrr x0, 0xFFF -> mcause=2, len=4) */
    uint32_t after_csr_ill = 0U;
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        ".4byte 0xFFF02073\n\t"          /* csrrs x0, 0xFFF, x0 (non-existent CSR) */
        "li %0, 0xC520\n\t"
        ".option pop\n\t"
        : "=r"(after_csr_ill)
        :
        : "memory"
    );
    if ((g_illegal_count != 2U) || (g_last_illegal_len != 4U) ||
        (after_csr_ill != 0xC520UL)) {
        g_expect_illegal = 0U;
        return 0x0A03UL;
    }

    /* 9d. 16-bit compressed c.illegal (0x0000 -> mcause=2, len=2) */
    uint32_t after_ill16 = 0U;
    __asm__ volatile (
        ".option push\n\t"
        ".option rvc\n\t"
        ".balign 4\n\t"
        ".2byte 0x0000\n\t"              /* 16-bit architectural illegal instruction */
        "c.li %0, 19\n\t"                /* 16-bit instruction immediately at mepc + 2! */
        ".option pop\n\t"
        : "=r"(after_ill16)
        :
        : "memory"
    );
    g_expect_illegal = 0U;

    if ((g_illegal_count != 3U) || (g_last_illegal_len != 2U) ||
        (after_ill16 != 19UL)) {
        return 0x0A04UL;
    }

    g_selftest_report.ecall_trap_count   = g_ecall_count;
    g_selftest_report.illegal_trap_count = g_illegal_count;
    return 0U;
}

/* ============================================================================
 * Suite 10 (0x400): IRQ Masking, Simultaneous MSI>MTI Priority & Direct Mode
 * ========================================================================== */
static uint32_t test_irq_controller_priority_and_modes(void)
{
    uint32_t total_soft_irqs    = 0U;
    uint32_t total_systick_irqs = 0U;

    CV32E40X_systick_stop();
    CV32E40X_clear_soft_irq();
    g_record_irq_order = 0U;

    /* 10a. HAL critical section masking + vectored MSIP (slot 3) */
    g_soft_irq_hits = 0U;
    HAL_enable_interrupts();
    psr_t saved_psr = HAL_disable_interrupts();

    MRV_raise_soft_irq();
    CV32E40X_delay_cycles(24ULL);
    /* Verify MIP shows MSIP pending while masked by mstatus.MIE == 0 */
    if (((read_csr(mip) & MIP_MSIP) == 0UL) || (g_soft_irq_hits != 0U)) {
        CV32E40X_clear_soft_irq();
        HAL_restore_interrupts(saved_psr);
        return 0x0B01UL;
    }

    HAL_restore_interrupts(saved_psr);
    CV32E40X_delay_cycles(64ULL);
    if (g_soft_irq_hits != 1U) {
        return 0x0B02UL;
    }
    total_soft_irqs += g_soft_irq_hits;

    /* 10b. Vectored Periodic CLINT SysTick (slot 7): 2,000 cycles/tick x 4 ticks */
    g_systick_irq_hits = 0U;
    if (MRV_systick_config(2000ULL) != 0U) {
        return 0x0B03UL;
    }
    uint64_t wait_start = CV32E40X_read_mcycle();
    while (g_systick_irq_hits < 4U) {
        if ((CV32E40X_read_mcycle() - wait_start) > 150000ULL) {
            CV32E40X_systick_stop();
            return 0x0B04UL;
        }
    }
    CV32E40X_systick_stop();
    total_systick_irqs += g_systick_irq_hits;

    /* 10c. Simultaneous Pending Interrupt Priority Arbitration:
     *      Assert BOTH MTIP (irq[7]) and MSIP (irq[3]) while mstatus.MIE = 0.
     *      Per cv32e40x_int_controller.sv priority encoder:
     *        Custom[31:16] > MEI[11] > MSI[3] > MTI[7].
     *      Enabling mstatus.MIE must service Software_IRQHandler (0x3) FIRST
     *      and SysTick_Handler (0x7) SECOND => g_irq_order_log == 0x37!
     */
    CV32E40X_disable_interrupts();
    CV32E40X_clear_soft_irq();
    CV32E40X_delay_cycles(16ULL);

    g_soft_irq_hits    = 0U;
    g_systick_irq_hits = 0U;
    g_irq_order_log    = 0U;
    g_record_irq_order = 1U;

    CV32E40X_enable_local_irq(CV32E40X_SOFT_IRQn | CV32E40X_TIMER_IRQn);
    CV32E40X_write_mtimecmp(0ULL); /* Immediate MTIP pending (MTIME >= 0) */
    MSIP = 1U;                     /* Immediate MSIP pending */
    CV32E40X_delay_cycles(24ULL);

    uint32_t both_mip = (uint32_t)read_csr(mip);
    if ((both_mip & (MIP_MSIP | MIP_MTIP)) != (MIP_MSIP | MIP_MTIP)) {
        g_record_irq_order = 0U;
        CV32E40X_clear_soft_irq();
        CV32E40X_systick_stop();
        return 0x0B05UL;
    }

    /* Unmask global interrupts: both ISRs must fire back-to-back in 0x3 -> 0x7 order */
    CV32E40X_enable_interrupts();
    CV32E40X_delay_cycles(128ULL);
    CV32E40X_disable_interrupts();

    g_record_irq_order = 0U;
    CV32E40X_systick_stop();

    g_selftest_report.irq_priority_order = g_irq_order_log;
    if ((g_soft_irq_hits != 1U) || (g_systick_irq_hits != 1U) ||
        (g_irq_order_log != 0x37UL)) {
        return 0x0B06UL;
    }
    total_soft_irqs    += 1U;
    total_systick_irqs += 1U;

    /* 10d. Runtime Switch to Direct Trap Mode (mtvec.MODE = 0) & Restore to Vectored (1):
     *      Verifies single-entry generic_trap_entry -> handle_trap() dispatches BOTH
     *      asynchronous interrupts (MSIP) and synchronous exceptions (ECALL)!
     */
    uint32_t vec_base = CV32E40X_read_mtvec_base();
    CV32E40X_set_mtvec(vec_base, CV32E40X_MTVEC_MODE_DIRECT);
    if ((((uint32_t)read_csr(mtvec)) & 0x1UL) != CV32E40X_MTVEC_MODE_DIRECT) {
        CV32E40X_set_mtvec(vec_base, CV32E40X_MTVEC_MODE_VECTOR);
        return 0x0B07UL;
    }

    g_soft_irq_hits = 0U;
    CV32E40X_enable_interrupts();
    MRV_raise_soft_irq();
    CV32E40X_delay_cycles(64ULL);

    uint32_t prev_ecalls = g_ecall_count;
    g_expect_ecall = 1U;
    __asm__ volatile (
        ".option push\n\t"
        ".option norvc\n\t"
        "ecall\n\t"
        ".option pop\n\t"
        ::: "memory"
    );
    g_expect_ecall = 0U;
    CV32E40X_disable_interrupts();

    /* Restore Vectored Mode (mtvec.MODE = 1) */
    CV32E40X_set_mtvec(vec_base, CV32E40X_MTVEC_MODE_VECTOR);
    if ((((uint32_t)read_csr(mtvec)) & 0x1UL) != CV32E40X_MTVEC_MODE_VECTOR) {
        return 0x0B08UL;
    }

    if ((g_soft_irq_hits != 1U) || (g_ecall_count != (prev_ecalls + 1U))) {
        return 0x0B09UL;
    }

    total_soft_irqs += 1U;
    g_selftest_report.direct_mode_traps = 2U;
    g_selftest_report.ecall_trap_count  = g_ecall_count;
    g_selftest_report.soft_irq_count    = total_soft_irqs;
    g_selftest_report.systick_irq_count = total_systick_irqs;
    return 0U;
}

/* ============================================================================
 * Suite 11 (0x800): CLINT Dynamic Prescaler, time CSR & WFI Sleep / Wakeup
 * ========================================================================== */
static uint32_t test_clint_prescaler_and_wfi(void)
{
    CV32E40X_disable_interrupts();
    CV32E40X_systick_stop();

    /* 11a. Dynamic MTIME_PRESCALER scaling (prescaler=10 vs default prescaler=100) */
    CV32E40X_set_mtime_prescaler(10U);
    uint64_t t_fast0 = CV32E40X_read_mtime();
    CV32E40X_delay_cycles(2000ULL);
    uint64_t dt_fast = CV32E40X_read_mtime() - t_fast0;

    /* Restore standard prescaler = 100 immediately */
    CV32E40X_set_mtime_prescaler(100U);
    uint64_t t_norm0 = CV32E40X_read_mtime();
    CV32E40X_delay_cycles(2000ULL);
    uint64_t dt_norm = CV32E40X_read_mtime() - t_norm0;

    /* At prescaler=10, 2,000 cycles -> ~200 ticks; at prescaler=100 -> ~20 ticks */
    if ((dt_norm == 0ULL) || (dt_fast < (dt_norm * 5ULL))) {
        return 0x0C01UL;
    }

    /* Verify CV32E40X unprivileged timeh:time CSR tracks CLINT MTIME */
    uint64_t mmio_t = MRV_read_mtime();
    uint64_t csr_t  = CV32E40X_read_time_csr();
    g_selftest_report.mtime_end    = mmio_t;
    g_selftest_report.time_csr_end = csr_t;
    if ((mmio_t == 0ULL) || (csr_t < mmio_t) || ((csr_t - mmio_t) > 10ULL)) {
        return 0x0C02UL;
    }

    /* 11b. WFI Sleep & Wakeup Mode 1 (mstatus.MIE == 0, mie.MTIE == 1):
     *      Core enters SLEEP (freezing instruction retirement) and wakes to PC+4
     *      as soon as MTIME >= MTIMECMP without vectoring to SysTick_Handler!
     */
    g_systick_irq_hits = 0U;
    uint64_t cmp1 = CV32E40X_read_mtime() + 30ULL; /* ~3,000 cycles sleep */
    CV32E40X_write_mtimecmp(cmp1);
    CV32E40X_enable_local_irq(CV32E40X_TIMER_IRQn);

    uint32_t ir_before = 0U;
    uint32_t ir_after  = 0U;
    __asm__ volatile (
        "csrr %0, minstret\n\t"
        "wfi\n\t"
        "csrr %1, minstret\n\t"
        : "=&r"(ir_before), "=&r"(ir_after)
        :
        : "memory"
    );

    /* Guard against single-step/debugger wakeup treating wfi as nop */
    uint64_t w_guard = CV32E40X_read_mcycle();
    while ((read_csr(mip) & MIP_MTIP) == 0UL) {
        if ((CV32E40X_read_mcycle() - w_guard) > 50000ULL) {
            CV32E40X_systick_stop();
            return 0x0C03UL;
        }
    }

    /* Verify ISR did NOT run while mstatus.MIE == 0, and wfi retired exact 2 insns */
    if ((g_systick_irq_hits != 0U) || ((ir_after - ir_before) > 8U)) {
        CV32E40X_systick_stop();
        return 0x0C04UL;
    }
    CV32E40X_systick_stop();

    /* 11c. WFI Sleep & Wakeup Mode 2 (mstatus.MIE == 1, mie.MTIE == 1):
     *      Core sleeps in WFI, wakes on CLINT MTIP, and vectors straight into
     *      SysTick_Handler before resuming main thread!
     */
    g_systick_irq_hits = 0U;
    uint64_t cmp2 = CV32E40X_read_mtime() + 30ULL;
    CV32E40X_write_mtimecmp(cmp2);
    CV32E40X_enable_local_irq(CV32E40X_TIMER_IRQn);
    CV32E40X_enable_interrupts();

    __asm__ volatile ("wfi" ::: "memory");

    w_guard = CV32E40X_read_mcycle();
    while (g_systick_irq_hits == 0U) {
        if ((CV32E40X_read_mcycle() - w_guard) > 50000ULL) {
            CV32E40X_disable_interrupts();
            CV32E40X_systick_stop();
            return 0x0C05UL;
        }
    }

    CV32E40X_disable_interrupts();
    CV32E40X_systick_stop();
    CV32E40X_clear_soft_irq();

    g_selftest_report.systick_irq_count += g_systick_irq_hits;
    g_selftest_report.wfi_wakeup_count   = 2U;
    g_selftest_report.mtime_end          = MRV_read_mtime();
    g_selftest_report.time_csr_end       = CV32E40X_read_time_csr();
    return 0U;
}

/* ============================================================================
 * Top-Level 12-Suite Self-Test Runner
 * ========================================================================== */
static void run_suite(uint32_t bit, uint32_t (*fn)(void))
{
    uint32_t err = fn();
    if (err == 0U) {
        g_selftest_report.passed_mask |= bit;
    } else {
        g_selftest_report.failed_mask |= bit;
        if (g_selftest_report.first_failure_code == 0U) {
            g_selftest_report.first_failure_code = err;
        }
    }
}

uint32_t CV32E40X_run_full_selftest(void)
{
    volatile uint32_t *mailbox = (volatile uint32_t *)SELFTEST_MAILBOX_ADDR;

    /* Reset report structure */
    g_selftest_report.magic_status          = SELFTEST_MAGIC_RUNNING;
    g_selftest_report.overall_passed        = 0U;
    g_selftest_report.passed_mask           = 0U;
    g_selftest_report.failed_mask           = 0U;
    g_selftest_report.first_failure_code    = 0U;
    g_selftest_report.hw_fast_macc_detected = 0U;
    g_selftest_report.hpm_compressed_cnt    = 0U;
    g_selftest_report.hpm_branch_taken_cnt  = 0U;
    g_selftest_report.hpm_ld_stall_cnt      = 0U;
    g_selftest_report.misaligned_lsu_ops    = 0U;
    g_selftest_report.zifencei_runs         = 0U;
    g_selftest_report.mult_vectors_checked  = 0U;
    g_selftest_report.div_vectors_checked   = 0U;
    g_selftest_report.ecall_trap_count      = 0U;
    g_selftest_report.illegal_trap_count    = 0U;
    g_selftest_report.soft_irq_count        = 0U;
    g_selftest_report.systick_irq_count     = 0U;
    g_selftest_report.irq_priority_order    = 0U;
    g_selftest_report.direct_mode_traps     = 0U;
    g_selftest_report.wfi_wakeup_count      = 0U;

    mailbox[0] = SELFTEST_MAGIC_RUNNING;

    uint64_t start_cycles  = CV32E40X_read_mcycle();
    uint64_t start_instret = CV32E40X_read_minstret();

    /* Execute all 12 architectural verification suites */
    run_suite(SELFTEST_BIT_CSR_HPM,     test_csr_id_and_hpm);
    run_suite(SELFTEST_BIT_RV32I_ALU,   test_rv32i_alu_and_shifts);
    run_suite(SELFTEST_BIT_BRANCH_JUMP, test_branches_and_jumps);
    run_suite(SELFTEST_BIT_PIPELINE_HZ, test_pipeline_hazards);
    run_suite(SELFTEST_BIT_AXI_LSU,     test_axi_lsu_and_misaligned);
    run_suite(SELFTEST_BIT_ZIFENCEI,    test_zifencei_dynamic_code);
    run_suite(SELFTEST_BIT_RV32C_ISA,   test_rv32c_full_quadrants);
    run_suite(SELFTEST_BIT_RV32M_MULT,  test_rv32m_multiplier_torture);
    run_suite(SELFTEST_BIT_RV32M_DIV,   test_rv32m_divider_torture);
    run_suite(SELFTEST_BIT_EXCEPTIONS,  test_synchronous_exceptions);
    run_suite(SELFTEST_BIT_IRQ_CTRL,    test_irq_controller_priority_and_modes);
    run_suite(SELFTEST_BIT_CLINT_WFI,   test_clint_prescaler_and_wfi);

    g_selftest_report.total_cycles  = CV32E40X_read_mcycle()   - start_cycles;
    g_selftest_report.total_instret = CV32E40X_read_minstret() - start_instret;

    if ((g_selftest_report.failed_mask == 0U) &&
        (g_selftest_report.passed_mask == SELFTEST_ALL_MASK)) {
        g_selftest_report.overall_passed = 1U;
        g_selftest_report.magic_status   = SELFTEST_MAGIC_PASS;
    } else {
        g_selftest_report.overall_passed = 0U;
        g_selftest_report.magic_status   = SELFTEST_MAGIC_FAIL_BASE |
                                           (g_selftest_report.first_failure_code & 0xFFFFUL);
    }

    /* Mirror summary words into fixed LSRAM mailbox @ 0x8000_7F00 */
    mailbox[0]  = g_selftest_report.magic_status;
    mailbox[1]  = g_selftest_report.passed_mask;
    mailbox[2]  = g_selftest_report.failed_mask;
    mailbox[3]  = g_selftest_report.first_failure_code;
    mailbox[4]  = g_selftest_report.mult_vectors_checked + g_selftest_report.div_vectors_checked;
    mailbox[5]  = g_selftest_report.systick_irq_count;
    mailbox[6]  = (uint32_t)g_selftest_report.total_cycles;
    mailbox[7]  = (uint32_t)g_selftest_report.total_instret;
    mailbox[8]  = g_selftest_report.hw_fast_macc_detected;
    mailbox[9]  = g_selftest_report.irq_priority_order;
    mailbox[10] = g_selftest_report.ecall_trap_count + g_selftest_report.illegal_trap_count;
    mailbox[11] = g_selftest_report.wfi_wakeup_count;

    return g_selftest_report.first_failure_code;
}
