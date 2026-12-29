/*******************************************************************************
 * @file cv32e40x_entry.S
 * @brief CV32E40X Reset Entry, 128-Byte Aligned 32-Slot Vector Table,
 *        Trap Context Save/Restore, and C Runtime (.sdata/.data/.bss) Startup.
 *
 * Memory map when linked at 0x8000_0000:
 *   0x8000_0000 .. 0x8000_007F : .entry (_start & early reset setup, < 128 B)
 *   0x8000_0080 .. 0x8000_00FF : .vectors (__vector_table, 32 x 4B, 128B aligned)
 *   0x8000_0100 ..             : .text (trap trampolines, C runtime init, app)
 *
 * Define CV32E40X_DIRECT_TRAP_MODE in compiler/assembler flags if you prefer
 * single-entry direct trap mode (mtvec.MODE = 0) instead of vectored mode (1).
 ******************************************************************************/
#ifndef CV32E40X_ENTRY_S
#define CV32E40X_ENTRY_S

#define REGBYTES          4
#define TRAP_FRAME_WORDS  32
#define TRAP_FRAME_BYTES  (TRAP_FRAME_WORDS * REGBYTES)

#ifdef CV32E40X_DIRECT_TRAP_MODE
#define MTVEC_INIT_MODE   0
#else
#define MTVEC_INIT_MODE   1
#endif

/* Save integer registers x1, x3..x31 plus mepc & mstatus (128B = 16B aligned) */
.macro STORE_CONTEXT
    addi sp, sp, -TRAP_FRAME_BYTES
    sw   x1,   0 * REGBYTES(sp)
    sw   x3,   1 * REGBYTES(sp)
    sw   x4,   2 * REGBYTES(sp)
    sw   x5,   3 * REGBYTES(sp)
    sw   x6,   4 * REGBYTES(sp)
    sw   x7,   5 * REGBYTES(sp)
    sw   x8,   6 * REGBYTES(sp)
    sw   x9,   7 * REGBYTES(sp)
    sw   x10,  8 * REGBYTES(sp)
    sw   x11,  9 * REGBYTES(sp)
    sw   x12, 10 * REGBYTES(sp)
    sw   x13, 11 * REGBYTES(sp)
    sw   x14, 12 * REGBYTES(sp)
    sw   x15, 13 * REGBYTES(sp)
    sw   x16, 14 * REGBYTES(sp)
    sw   x17, 15 * REGBYTES(sp)
    sw   x18, 16 * REGBYTES(sp)
    sw   x19, 17 * REGBYTES(sp)
    sw   x20, 18 * REGBYTES(sp)
    sw   x21, 19 * REGBYTES(sp)
    sw   x22, 20 * REGBYTES(sp)
    sw   x23, 21 * REGBYTES(sp)
    sw   x24, 22 * REGBYTES(sp)
    sw   x25, 23 * REGBYTES(sp)
    sw   x26, 24 * REGBYTES(sp)
    sw   x27, 25 * REGBYTES(sp)
    sw   x28, 26 * REGBYTES(sp)
    sw   x29, 27 * REGBYTES(sp)
    sw   x30, 28 * REGBYTES(sp)
    sw   x31, 29 * REGBYTES(sp)
    csrr t0,  mepc
    csrr t1,  mstatus
    sw   t0,  30 * REGBYTES(sp)
    sw   t1,  31 * REGBYTES(sp)
.endm

.macro RESTORE_CONTEXT
    lw   t0,  30 * REGBYTES(sp)
    lw   t1,  31 * REGBYTES(sp)
    csrw mepc,    t0
    csrw mstatus, t1
    lw   x1,   0 * REGBYTES(sp)
    lw   x3,   1 * REGBYTES(sp)
    lw   x4,   2 * REGBYTES(sp)
    lw   x5,   3 * REGBYTES(sp)
    lw   x6,   4 * REGBYTES(sp)
    lw   x7,   5 * REGBYTES(sp)
    lw   x8,   6 * REGBYTES(sp)
    lw   x9,   7 * REGBYTES(sp)
    lw   x10,  8 * REGBYTES(sp)
    lw   x11,  9 * REGBYTES(sp)
    lw   x12, 10 * REGBYTES(sp)
    lw   x13, 11 * REGBYTES(sp)
    lw   x14, 12 * REGBYTES(sp)
    lw   x15, 13 * REGBYTES(sp)
    lw   x16, 14 * REGBYTES(sp)
    lw   x17, 15 * REGBYTES(sp)
    lw   x18, 16 * REGBYTES(sp)
    lw   x19, 17 * REGBYTES(sp)
    lw   x20, 18 * REGBYTES(sp)
    lw   x21, 19 * REGBYTES(sp)
    lw   x22, 20 * REGBYTES(sp)
    lw   x23, 21 * REGBYTES(sp)
    lw   x24, 22 * REGBYTES(sp)
    lw   x25, 23 * REGBYTES(sp)
    lw   x26, 24 * REGBYTES(sp)
    lw   x27, 25 * REGBYTES(sp)
    lw   x28, 26 * REGBYTES(sp)
    lw   x29, 27 * REGBYTES(sp)
    lw   x30, 28 * REGBYTES(sp)
    lw   x31, 29 * REGBYTES(sp)
    addi sp, sp, TRAP_FRAME_BYTES
    mret
.endm

/* ============================================================================
 * 1. Reset Entry Section (.entry @ 0x8000_0000, fits well inside 128 bytes)
 * ========================================================================== */
    .section .entry, "ax"
    .globl _start
    .type  _start, @function
_start:
    .option push
    .option norelax
    /* Mask interrupts during early startup */
    csrwi mstatus, 0
    csrwi mie, 0

    /* Initialize global pointer and stack pointer */
    la    gp, __global_pointer$
    la    sp, __stack_top

    /* Program 128-byte aligned vector table base + mode into mtvec */
    la    t0, __vector_table
    ori   t0, t0, MTVEC_INIT_MODE
    csrw  mtvec, t0
    .option pop

    j     _crt0_init

/* ============================================================================
 * 2. 128-Byte Aligned 32-Entry CV32E40X Trap Vector Table (.vectors @ +0x80)
 *    Enforced .option norvc so every slot is strictly 4 bytes (128 bytes total)
 * ========================================================================== */
    .section .vectors, "ax"
    .balign 128
    .globl __vector_table
    .type  __vector_table, @function
__vector_table:
    .option push
    .option norvc
    .option norelax
    j generic_trap_entry        /* 00 (+0x00): Synchronous Exceptions / Direct Mode */
    j vector_reserved_entry     /* 01 (+0x04): Reserved */
    j vector_reserved_entry     /* 02 (+0x08): Reserved */
    j vector_sw_trap_entry      /* 03 (+0x0C): Machine Software Interrupt (irq_i[3]) */
    j vector_reserved_entry     /* 04 (+0x10): Reserved */
    j vector_reserved_entry     /* 05 (+0x14): Reserved */
    j vector_reserved_entry     /* 06 (+0x18): Reserved */
    j vector_tmr_trap_entry     /* 07 (+0x1C): Machine Timer Interrupt    (irq_i[7]) */
    j vector_reserved_entry     /* 08 (+0x20): Reserved */
    j vector_reserved_entry     /* 09 (+0x24): Reserved */
    j vector_reserved_entry     /* 10 (+0x28): Reserved */
    j vector_ext_trap_entry     /* 11 (+0x2C): Machine External Interrupt (irq_i[11]) */
    j vector_reserved_entry     /* 12 (+0x30): Reserved */
    j vector_reserved_entry     /* 13 (+0x34): Reserved */
    j vector_reserved_entry     /* 14 (+0x38): Reserved */
    j vector_nmi_trap_entry     /* 15 (+0x3C): CV32E40X Non-Maskable Interrupt (NMI) */
    j vector_fast0_trap_entry   /* 16 (+0x40): Fast Fabric Interrupt 0    (irq_i[16]) */
    j vector_fast1_trap_entry   /* 17 (+0x44): Fast Fabric Interrupt 1    (irq_i[17]) */
    j vector_fast2_trap_entry   /* 18 (+0x48): Fast Fabric Interrupt 2    (irq_i[18]) */
    j vector_fast3_trap_entry   /* 19 (+0x4C): Fast Fabric Interrupt 3    (irq_i[19]) */
    j vector_fast4_trap_entry   /* 20 (+0x50): Fast Fabric Interrupt 4    (irq_i[20]) */
    j vector_fast5_trap_entry   /* 21 (+0x54): Fast Fabric Interrupt 5    (irq_i[21]) */
    j vector_fast6_trap_entry   /* 22 (+0x58): Fast Fabric Interrupt 6    (irq_i[22]) */
    j vector_fast7_trap_entry   /* 23 (+0x5C): Fast Fabric Interrupt 7    (irq_i[23]) */
    j vector_fast8_trap_entry   /* 24 (+0x60): Fast Fabric Interrupt 8    (irq_i[24] / MSYS_EI0) */
    j vector_fast9_trap_entry   /* 25 (+0x64): Fast Fabric Interrupt 9    (irq_i[25] / MSYS_EI1) */
    j vector_fast10_trap_entry  /* 26 (+0x68): Fast Fabric Interrupt 10   (irq_i[26] / MSYS_EI2) */
    j vector_fast11_trap_entry  /* 27 (+0x6C): Fast Fabric Interrupt 11   (irq_i[27] / MSYS_EI3) */
    j vector_fast12_trap_entry  /* 28 (+0x70): Fast Fabric Interrupt 12   (irq_i[28] / MSYS_EI4) */
    j vector_fast13_trap_entry  /* 29 (+0x74): Fast Fabric Interrupt 13   (irq_i[29] / MSYS_EI5) */
    j vector_fast14_trap_entry  /* 30 (+0x78): Fast Fabric Interrupt 14   (irq_i[30] / MSYS_EI6) */
    j vector_fast15_trap_entry  /* 31 (+0x7C): Fast Fabric Interrupt 15   (irq_i[31] / MSYS_EI7) */
    .option pop
    .globl __vector_table_end
__vector_table_end:

/* ============================================================================
 * 3. Trap Trampolines & C Runtime Initialization (.text)
 * ========================================================================== */
    .section .text, "ax"
    .balign 4

generic_trap_entry:
    STORE_CONTEXT
    csrr a0, mcause
    csrr a1, mepc
    csrr a2, mtval
    jal  handle_trap
    /* Allow handle_trap / Exception_Handler to return an updated mepc in a0 */
    sw   a0, 30 * REGBYTES(sp)
    j    trap_common_exit

vector_sw_trap_entry:
    STORE_CONTEXT
    jal  handle_m_soft_interrupt
    j    trap_common_exit

vector_tmr_trap_entry:
    STORE_CONTEXT
    jal  handle_m_timer_interrupt
    j    trap_common_exit

vector_ext_trap_entry:
    STORE_CONTEXT
    jal  External_IRQHandler
    j    trap_common_exit

vector_nmi_trap_entry:
    STORE_CONTEXT
    jal  NMI_IRQHandler
    j    trap_common_exit

vector_reserved_entry:
    STORE_CONTEXT
    jal  Reserved_IRQHandler
    j    trap_common_exit

.macro DEFINE_FAST_IRQ_TRAMPOLINE idx
vector_fast\idx\()_trap_entry:
    STORE_CONTEXT
    jal  Fast_IRQ\idx\()_IRQHandler
    j    trap_common_exit
.endm

    DEFINE_FAST_IRQ_TRAMPOLINE 0
    DEFINE_FAST_IRQ_TRAMPOLINE 1
    DEFINE_FAST_IRQ_TRAMPOLINE 2
    DEFINE_FAST_IRQ_TRAMPOLINE 3
    DEFINE_FAST_IRQ_TRAMPOLINE 4
    DEFINE_FAST_IRQ_TRAMPOLINE 5
    DEFINE_FAST_IRQ_TRAMPOLINE 6
    DEFINE_FAST_IRQ_TRAMPOLINE 7
    DEFINE_FAST_IRQ_TRAMPOLINE 8
    DEFINE_FAST_IRQ_TRAMPOLINE 9
    DEFINE_FAST_IRQ_TRAMPOLINE 10
    DEFINE_FAST_IRQ_TRAMPOLINE 11
    DEFINE_FAST_IRQ_TRAMPOLINE 12
    DEFINE_FAST_IRQ_TRAMPOLINE 13
    DEFINE_FAST_IRQ_TRAMPOLINE 14
    DEFINE_FAST_IRQ_TRAMPOLINE 15

trap_common_exit:
    RESTORE_CONTEXT

/* C Runtime initialization (.sdata, .data, .sbss, .bss, .heap) */
_crt0_init:
    /* Copy .sdata if LMA != VMA (e.g. XIP) */
    la   a4, __sdata_load
    la   a5, __sdata_start
    la   a6, __sdata_end
    beq  a4, a5, 1f
    beq  a5, a6, 1f
    call _crt0_block_copy
1:
    /* Copy .data if LMA != VMA (e.g. XIP) */
    la   a4, __data_load
    la   a5, __data_start
    la   a6, __data_end
    beq  a4, a5, 2f
    beq  a5, a6, 2f
    call _crt0_block_copy
2:
    /* Zero .sbss */
    la   a5, __sbss_start
    la   a6, __sbss_end
    beq  a5, a6, 3f
    call _crt0_zero_block
3:
    /* Zero .bss */
    la   a5, __bss_start
    la   a6, __bss_end
    beq  a5, a6, 4f
    call _crt0_zero_block
4:
    /* Zero .heap */
    la   a5, __heap_start
    la   a6, __heap_end
    beq  a5, a6, 5f
    call _crt0_zero_block
5:
    /* Enable hardware cycle & instret counters (mcountinhibit = 0) */
    csrwi 0x320, 0
    la   ra, _start
    j    _init

_crt0_zero_block:
    bgeu a5, a6, 2f
1:
    sw   x0, 0(a5)
    addi a5, a5, 4
    bltu a5, a6, 1b
2:
    ret

_crt0_block_copy:
    bgeu a5, a6, 2f
1:
    lw   a7, 0(a4)
    sw   a7, 0(a5)
    addi a4, a4, 4
    addi a5, a5, 4
    bltu a5, a6, 1b
2:
    ret

#endif /* CV32E40X_ENTRY_S */
