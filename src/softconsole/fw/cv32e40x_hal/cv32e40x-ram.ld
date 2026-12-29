/*******************************************************************************
 * @file cv32e40x-ram.ld
 * @brief Linker script for CV32E40X executing from PolarFire AXI LSRAM
 *        (PF_SRAM_AHBL_AXI_C0 at 0x8000_0000, 32 KB).
 *
 * Guarantees:
 *   - _start         is placed at 0x8000_0000 (boot_addr_i)
 *   - __vector_table is placed at 0x8000_0080 (128-byte aligned, mtvec_addr_i)
 ******************************************************************************/

OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
    /* 32 KB LSRAM (0x8000_0000..0x8000_7FFF):
     *   0x8000_0000..0x8000_7DFF (31.5 KB) : Code, data, heap & stack
     *   0x8000_7E00..0x8000_7EFF ( 256 B ) : Benchmark mailbox (BENCHMARK_MAILBOX_ADDR)
     *   0x8000_7F00..0x8000_7FFF ( 256 B ) : Self-test mailbox (SELFTEST_MAILBOX_ADDR)
     */
    ram (rwx) : ORIGIN = 0x80000000, LENGTH = 0x7E00
}

STACK_SIZE = DEFINED(STACK_SIZE) ? STACK_SIZE : 2K;
HEAP_SIZE  = DEFINED(HEAP_SIZE)  ? HEAP_SIZE  : 1K;

SECTIONS
{
    .entry ORIGIN(ram) : ALIGN(0x10)
    {
        KEEP(*(SORT_NONE(.entry)))
    } > ram

    .vectors : ALIGN(0x80)
    {
        KEEP(*(SORT_NONE(.vectors)))
        ASSERT((__vector_table_end - __vector_table) == 0x80, "CV32E40X __vector_table must be exactly 128 bytes");
        ASSERT((__vector_table & 0x7F) == 0, "CV32E40X __vector_table must be 128-byte aligned");
        . = ALIGN(0x10);
    } > ram

    .text : ALIGN(0x10)
    {
        *(.text .text.* .gnu.linkonce.t.*)
        *(.plt)
        . = ALIGN(0x10);

        KEEP(*crtbegin.o(.ctors))
        KEEP(*(EXCLUDE_FILE(*crtend.o) .ctors))
        KEEP(*(SORT(.ctors.*)))
        KEEP(*crtend.o(.ctors))
        KEEP(*crtbegin.o(.dtors))
        KEEP(*(EXCLUDE_FILE(*crtend.o) .dtors))
        KEEP(*(SORT(.dtors.*)))
        KEEP(*crtend.o(.dtors))

        *(.rodata .rodata.* .gnu.linkonce.r.*)
        *(.gcc_except_table)
        *(.eh_frame_hdr)
        *(.eh_frame)

        KEEP(*(.init))
        KEEP(*(.fini))

        PROVIDE_HIDDEN(__preinit_array_start = .);
        KEEP(*(.preinit_array))
        PROVIDE_HIDDEN(__preinit_array_end = .);
        PROVIDE_HIDDEN(__init_array_start = .);
        KEEP(*(SORT(.init_array.*)))
        KEEP(*(.init_array))
        PROVIDE_HIDDEN(__init_array_end = .);
        PROVIDE_HIDDEN(__fini_array_start = .);
        KEEP(*(.fini_array))
        KEEP(*(SORT(.fini_array.*)))
        PROVIDE_HIDDEN(__fini_array_end = .);
        . = ALIGN(0x10);
    } > ram

    .sdata : ALIGN(0x10)
    {
        __sdata_load = LOADADDR(.sdata);
        __sdata_start = .;
        PROVIDE(__global_pointer$ = . + 0x800);
        *(.srodata.cst16) *(.srodata.cst8) *(.srodata.cst4) *(.srodata.cst2)
        *(.srodata*)
        *(.sdata .sdata.* .gnu.linkonce.s.*)
        . = ALIGN(0x10);
        __sdata_end = .;
    } > ram

    .data : ALIGN(0x10)
    {
        __data_load = LOADADDR(.data);
        __data_start = .;
        *(.got.plt) *(.got)
        *(.shdata)
        *(.data .data.* .gnu.linkonce.d.*)
        . = ALIGN(0x10);
        __data_end = .;
    } > ram

    .sbss (NOLOAD) : ALIGN(0x10)
    {
        __sbss_start = .;
        *(.sbss .sbss.* .gnu.linkonce.sb.*)
        *(.scommon)
        . = ALIGN(0x10);
        __sbss_end = .;
    } > ram

    .bss (NOLOAD) : ALIGN(0x10)
    {
        __bss_start = .;
        *(.shbss)
        *(.bss .bss.* .gnu.linkonce.b.*)
        *(COMMON)
        . = ALIGN(0x10);
        __bss_end = .;
    } > ram

    _end = .;

    .heap (NOLOAD) : ALIGN(0x10)
    {
        __heap_start = .;
        . += HEAP_SIZE;
        __heap_end = .;
        . = ALIGN(0x10);
        _heap_end = __heap_end;
    } > ram

    .stack (NOLOAD) : ALIGN(0x10)
    {
        __stack_bottom = .;
        . += STACK_SIZE;
        . = ALIGN(0x10);
        __stack_top = .;
        ASSERT(__stack_top <= 0x80007E00, "Stack overlaps hardware mailbox region at 0x8000_7E00");
    } > ram
}
