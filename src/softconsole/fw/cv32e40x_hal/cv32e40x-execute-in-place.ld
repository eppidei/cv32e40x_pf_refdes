/*******************************************************************************
 * @file cv32e40x-execute-in-place.ld
 * @brief Split ROM / RAM Execute-In-Place linker script for CV32E40X.
 ******************************************************************************/

OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
    rom (rx)  : ORIGIN = 0x80000000, LENGTH = 16K
    ram (rwx) : ORIGIN = 0x80004000, LENGTH = 16K
}

STACK_SIZE = DEFINED(STACK_SIZE) ? STACK_SIZE : 1K;
HEAP_SIZE  = DEFINED(HEAP_SIZE)  ? HEAP_SIZE  : 1K;

SECTIONS
{
    .entry ORIGIN(rom) : ALIGN(0x10)
    {
        KEEP(*(SORT_NONE(.entry)))
    } > rom

    .vectors : ALIGN(0x80)
    {
        KEEP(*(SORT_NONE(.vectors)))
        ASSERT((__vector_table_end - __vector_table) == 0x80, "CV32E40X __vector_table must be exactly 128 bytes");
        ASSERT((__vector_table & 0x7F) == 0, "CV32E40X __vector_table must be 128-byte aligned");
        . = ALIGN(0x10);
    } > rom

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
    } > rom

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
    } > ram AT > rom

    .data : ALIGN(0x10)
    {
        __data_load = LOADADDR(.data);
        __data_start = .;
        *(.got.plt) *(.got)
        *(.shdata)
        *(.data .data.* .gnu.linkonce.d.*)
        . = ALIGN(0x10);
        __data_end = .;
    } > ram AT > rom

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
    } > ram
}
