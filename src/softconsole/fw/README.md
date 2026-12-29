# CV32E40X HAL & Microchip Platform Integration (`fw/`)

This folder provides a drop-in core HAL (`cv32e40x_hal`) for the OpenHW **CV32E40X** subsystem on PolarFire / PolarFire SoC that works **directly with Microchip's untouched `ext_repos/platform/hal` and `ext_repos/platform/drivers/fpga_ip/*`**.

## Directory Layout

- `boards/cv32e40x_pf/fpga_design_config/fpga_design_config.h`: System clock (`SYS_CLK_FREQ`), internal CLINT base (`0x0200_0000`), and peripheral base addresses.
- `cv32e40x_hal/`:
  - `cv32e40x_entry.S`: Reset startup (`_start` at `0x8000_0000`), **128-byte aligned 32-slot vectored trap table** (`__vector_table` at `0x8000_0080`, `.option norvc`), trap context save/restore, and `.sdata`/`.data`/`.bss` C runtime startup.
  - `cv32e40x_hal.h` / `cv32e40x_hal.c`: Native `CV32E40X_*` APIs **plus** full `MRV_*` / `MRV32_*` Mi-V compatibility aliases (`MRV_systick_config`, `MRV_read_mtime`, `MRV_raise_soft_irq`, `MRV_enable_local_irq`, etc.).
  - `cv32e40x_stubs.c`: Weak ISR hooks for `Exception_Handler`, `Software_IRQHandler`, `SysTick_Handler`, `External_IRQHandler`, `NMI_IRQHandler`, and all 16 fast fabric interrupts `Fast_IRQ0_IRQHandler` .. `Fast_IRQ15_IRQHandler` (`irq_i[16..31]`, with `Fast_IRQ8..15` forwarding to `MSYS_EI0..7` by default for Mi-V examples).
  - `cv32e40x_syscall.c`: Newlib syscalls + optional `printf`/`scanf` over `CoreUARTapb` (`-DMSCC_STDIO_THRU_CORE_UART_APB`).
  - `cv32e40x-ram.ld` & `cv32e40x-execute-in-place.ld`: Linker scripts enforcing 128-byte vector table alignment.
- `miv_rv32_hal/miv_rv32_hal.h`: Forwarding header so `ext_repos/platform/hal/hal_irq.c` and Microchip Mi-V examples compile with **zero edits** to `ext_repos/platform`.

## Required Include Order (SoftConsole / RISC-V GCC)

Place `src/softconsole/fw` **before** `ext_repos/platform` in your compiler include path list (`-I`):

1. `-I<repo_root>/src/softconsole/fw/boards/cv32e40x_pf`
2. `-I<repo_root>/src/softconsole/fw`
3. `-I<repo_root>/ext_repos/platform`
4. `-I<repo_root>/ext_repos/platform/hal`

See `examples/hal_timer_irq_demo/build_demo.ps1` for a complete working build command.
