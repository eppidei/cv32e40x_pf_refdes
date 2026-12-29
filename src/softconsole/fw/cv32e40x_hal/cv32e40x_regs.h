/*******************************************************************************
 * @file cv32e40x_regs.h
 * @brief RISC-V RV32 & OpenHW CV32E40X CSR definitions, trap cause encodings,
 *        and CSR / atomic helper intrinsics (drop-in superset of miv_rv32_regs.h).
 ******************************************************************************/
#ifndef CV32E40X_REGS_H
#define CV32E40X_REGS_H

#ifdef __cplusplus
extern "C" {
#endif

/* mstatus bit masks */
#define MSTATUS_UIE             0x00000001UL
#define MSTATUS_SIE             0x00000002UL
#define MSTATUS_HIE             0x00000004UL
#define MSTATUS_MIE             0x00000008UL
#define MSTATUS_UPIE            0x00000010UL
#define MSTATUS_SPIE            0x00000020UL
#define MSTATUS_HPIE            0x00000040UL
#define MSTATUS_MPIE            0x00000080UL
#define MSTATUS_SPP             0x00000100UL
#define MSTATUS_HPP             0x00000600UL
#define MSTATUS_MPP             0x00001800UL
#define MSTATUS_FS              0x00006000UL
#define MSTATUS_XS              0x00018000UL
#define MSTATUS_MPRV            0x00020000UL
#define MSTATUS_SUM             0x00040000UL
#define MSTATUS_MXR             0x00080000UL
#define MSTATUS_TVM             0x00100000UL
#define MSTATUS_TW              0x00200000UL
#define MSTATUS_TSR             0x00400000UL
#define MSTATUS32_SD            0x80000000UL

/* mcause masks */
#define MCAUSE32_CAUSE          0x7FFFFFFFUL
#define MCAUSE32_INT            0x80000000UL
#define MCAUSE_INT              MCAUSE32_INT
#define MCAUSE_CAUSE            MCAUSE32_CAUSE

/* Standard RISC-V interrupt cause numbers */
#define IRQ_S_SOFT              1U
#define IRQ_H_SOFT              2U
#define IRQ_M_SOFT              3U
#define IRQ_S_TIMER             5U
#define IRQ_H_TIMER             6U
#define IRQ_M_TIMER             7U
#define IRQ_S_EXT               9U
#define IRQ_H_EXT               10U
#define IRQ_M_EXT               11U

/* CV32E40X Fast Interrupt cause numbers (irq_i[31:16]) & NMI vector slot */
#define IRQ_CV32E40X_NMI_SLOT   15U
#define IRQ_CV32E40X_FAST_MIN   16U
#define IRQ_CV32E40X_FAST_MAX   31U

/* Standard RISC-V synchronous exception cause numbers */
#define EXC_INSTR_MISALIGNED    0U
#define EXC_INSTR_ACCESS_FAULT  1U
#define EXC_ILLEGAL_INSTR       2U
#define EXC_BREAKPOINT          3U
#define EXC_LOAD_MISALIGNED     4U
#define EXC_LOAD_ACCESS_FAULT   5U
#define EXC_STORE_MISALIGNED    6U
#define EXC_STORE_ACCESS_FAULT  7U
#define EXC_ECALL_FROM_U        8U
#define EXC_ECALL_FROM_S        9U
#define EXC_ECALL_FROM_M        11U
#define EXC_INSTR_BUS_FAULT     24U /* CV32E40X custom NMI/bus fault codes */

/* mip / mie bit masks */
#define MIP_SSIP                (1UL << IRQ_S_SOFT)
#define MIP_HSIP                (1UL << IRQ_H_SOFT)
#define MIP_MSIP                (1UL << IRQ_M_SOFT)
#define MIP_STIP                (1UL << IRQ_S_TIMER)
#define MIP_HTIP                (1UL << IRQ_H_TIMER)
#define MIP_MTIP                (1UL << IRQ_M_TIMER)
#define MIP_SEIP                (1UL << IRQ_S_EXT)
#define MIP_HEIP                (1UL << IRQ_H_EXT)
#define MIP_MEIP                (1UL << IRQ_M_EXT)

/* CV32E40X mtvec alignment & mode masks:
 * In CV32E40X basic (CLINT) mode, CSR_BASIC_MTVEC_MASK = 0xFFFFFF81:
 *   bits [31:7] : 128-byte aligned trap vector base address
 *   bits [6:1]  : hardwired to 0
 *   bit  [0]    : 0 = Direct mode, 1 = Vectored mode
 */
#define CV32E40X_MTVEC_BASE_MASK    0xFFFFFF80UL
#define CV32E40X_MTVEC_MODE_MASK    0x00000003UL
#define CV32E40X_MTVEC_MODE_DIRECT  0x00000000UL
#define CV32E40X_MTVEC_MODE_VECTOR  0x00000001UL

/* Backwards-compatible Mi-V mask name */
#define MTVEC_BASE_ADDR_MASK        CV32E40X_MTVEC_BASE_MASK

/* CV32E40X mcountinhibit (0x320) bit masks */
#define CV32E40X_MCOUNTINHIBIT_CY   (1UL << 0U)
#define CV32E40X_MCOUNTINHIBIT_IR   (1UL << 2U)
#define CV32E40X_MCOUNTINHIBIT_HPM3 (1UL << 3U)

/* CV32E40X Hardware Performance Monitor (mhpmevent3 @ 0x323) event masks */
#define CV32E40X_HPM_NONE           0x00000000UL
#define CV32E40X_HPM_CYCLES         (1UL << 0U)  /* Raw cycle tick */
#define CV32E40X_HPM_INSTRET        (1UL << 1U)  /* Instructions retired */
#define CV32E40X_HPM_COMPRESSED     (1UL << 2U)  /* Compressed (16-bit RVC) instructions retired */
#define CV32E40X_HPM_JUMP           (1UL << 3U)  /* Unconditional jumps retired */
#define CV32E40X_HPM_BRANCH         (1UL << 4U)  /* Conditional branches retired */
#define CV32E40X_HPM_BRANCH_TAKEN   (1UL << 5U)  /* Taken conditional branches */
#define CV32E40X_HPM_INTR_TAKEN     (1UL << 6U)  /* Interrupts taken (excluding NMI) */
#define CV32E40X_HPM_DATA_READ      (1UL << 7U)  /* Data bus read transactions */
#define CV32E40X_HPM_DATA_WRITE     (1UL << 8U)  /* Data bus write transactions */
#define CV32E40X_HPM_IF_INVALID     (1UL << 9U)  /* IF stage starvation cycles */
#define CV32E40X_HPM_ID_INVALID     (1UL << 10U) /* ID stage invalid cycles */
#define CV32E40X_HPM_EX_INVALID     (1UL << 11U) /* EX stage invalid cycles */
#define CV32E40X_HPM_WB_INVALID     (1UL << 12U) /* WB stage bubble cycles */
#define CV32E40X_HPM_LD_STALL       (1UL << 13U) /* Load-use hazard stall cycles */
#define CV32E40X_HPM_JALR_STALL     (1UL << 14U) /* JALR register hazard stall cycles */
#define CV32E40X_HPM_WB_DATA_STALL  (1UL << 15U) /* WB stage LSU wait stall cycles */

#define PRV_M                       3U
#define DRAM_BASE                   0x80000000UL

#ifndef __ASSEMBLER__

#if defined(__GNUC__) || defined(__clang__)

#define read_csr(reg) ({ unsigned long __tmp; \
  __asm__ volatile ("csrr %0, " #reg : "=r"(__tmp)); \
  __tmp; })

#define write_csr(reg, val) ({ \
  __asm__ volatile ("csrw " #reg ", %0" :: "rK"(val)); })

#define swap_csr(reg, val) ({ unsigned long __tmp; \
  __asm__ volatile ("csrrw %0, " #reg ", %1" : "=r"(__tmp) : "rK"(val)); \
  __tmp; })

#define set_csr(reg, bit) ({ unsigned long __tmp; \
  __asm__ volatile ("csrrs %0, " #reg ", %1" : "=r"(__tmp) : "rK"(bit)); \
  __tmp; })

#define clear_csr(reg, bit) ({ unsigned long __tmp; \
  __asm__ volatile ("csrrc %0, " #reg ", %1" : "=r"(__tmp) : "rK"(bit)); \
  __tmp; })

/* Read 64-bit hardware cycle counter (mcycleh:mcycle) safely on RV32 */
static inline uint64_t CV32E40X_read_mcycle(void)
{
    uint32_t hi0, lo, hi1;
    do {
        hi0 = (uint32_t)read_csr(mcycleh);
        lo  = (uint32_t)read_csr(mcycle);
        hi1 = (uint32_t)read_csr(mcycleh);
    } while (hi0 != hi1);
    return (((uint64_t)hi1) << 32U) | (uint64_t)lo;
}

/* Read 64-bit hardware retired-instruction counter (minstreth:minstret) */
static inline uint64_t CV32E40X_read_minstret(void)
{
    uint32_t hi0, lo, hi1;
    do {
        hi0 = (uint32_t)read_csr(minstreth);
        lo  = (uint32_t)read_csr(minstret);
        hi1 = (uint32_t)read_csr(minstreth);
    } while (hi0 != hi1);
    return (((uint64_t)hi1) << 32U) | (uint64_t)lo;
}

/* Read 64-bit unprivileged time CSR (timeh:time, driven by time_i[63:0]) */
static inline uint64_t CV32E40X_read_time_csr(void)
{
    uint32_t hi0, lo, hi1;
    do {
        hi0 = (uint32_t)read_csr(timeh);
        lo  = (uint32_t)read_csr(time);
        hi1 = (uint32_t)read_csr(timeh);
    } while (hi0 != hi1);
    return (((uint64_t)hi1) << 32U) | (uint64_t)lo;
}

/* Read 64-bit programmable HPM counter 3 (mhpmcounter3h:mhpmcounter3) */
static inline uint64_t CV32E40X_read_mhpmcounter3(void)
{
    uint32_t hi0, lo, hi1;
    do {
        hi0 = (uint32_t)read_csr(mhpmcounter3h);
        lo  = (uint32_t)read_csr(mhpmcounter3);
        hi1 = (uint32_t)read_csr(mhpmcounter3h);
    } while (hi0 != hi1);
    return (((uint64_t)hi1) << 32U) | (uint64_t)lo;
}

/* Write 64-bit programmable HPM counter 3 safely */
static inline void CV32E40X_write_mhpmcounter3(uint64_t val)
{
    write_csr(mhpmcounter3, 0UL);
    write_csr(mhpmcounter3h, (uint32_t)(val >> 32U));
    write_csr(mhpmcounter3, (uint32_t)(val & 0xFFFFFFFFULL));
}

/* Configure event mask for programmable HPM counter 3 (mhpmevent3 @ 0x323) */
static inline void CV32E40X_set_mhpmevent3(uint32_t event_mask)
{
    write_csr(mhpmevent3, event_mask);
}

/* Read/Write mcountinhibit (CSR 0x320; numeric address for GNU as compatibility) */
static inline uint32_t CV32E40X_read_mcountinhibit(void)
{
    uint32_t val;
    __asm__ volatile ("csrr %0, 0x320" : "=r"(val));
    return val;
}

static inline void CV32E40X_write_mcountinhibit(uint32_t mask)
{
    __asm__ volatile ("csrw 0x320, %0" :: "rK"(mask));
}

#endif /* __GNUC__ || __clang__ */

#endif /* !__ASSEMBLER__ */

#ifdef __cplusplus
}
#endif

#endif /* CV32E40X_REGS_H */
