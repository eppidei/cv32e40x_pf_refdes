# `cv32e40x_hal` — Bare-Metal HAL & Platform Compatibility Layer

Portable bare-metal Hardware Abstraction Layer for the [OpenHW Foundation](https://github.com/openhwfoundation) **CV32E40X** processor subsystem (`cv32e40x_pf_top`) on PolarFire and PolarFire SoC FPGAs.

## Contents

- `boards/cv32e40x_pf/fpga_design_config/fpga_design_config.h` — Default `SYS_CLK_FREQ` (`108 MHz`), internal CLINT base (`0x0200_0000`), and APB peripheral slot addresses.
- `cv32e40x_hal/`
  - `cv32e40x-ram.ld` & `cv32e40x-execute-in-place.ld` — Linker scripts targeting the `32 KB` AXI4 LSRAM (`0x8000_0000..0x8000_7FFF`) with **128-byte aligned `.vectors`** (`ALIGN(0x80)`) and reserved `0x8000_7E00` / `0x8000_7F00` mailboxes.
  - `cv32e40x_entry.S` — Reset startup (`_start`), 32-slot `.option norvc` vectored trap table (`__vector_table`), trap context save/restore, and C runtime initialization.
  - `cv32e40x_regs.h`, `cv32e40x_hal.h`, `cv32e40x_hal.c` — CV32E40X CSR helpers, 64-bit CLINT timer/MSIP drivers, `Zihpm` performance counter helpers (`CV32E40X_HPM_*`), 16-line fast interrupt helpers (`irq_i[31:16]`), and `MRV_*` compatibility aliases.
  - `cv32e40x_stubs.c`, `cv32e40x_init.c`, `cv32e40x_syscall.c`, `cv32e40x_assert.h` — Weak interrupt handlers (`Fast_IRQ0..15_IRQHandler`, `External_IRQHandler`, `SysTick_Handler`, `Software_IRQHandler`) and `newlib-nano` syscalls.
- `miv_rv32_hal/miv_rv32_hal.h` — Drop-in forwarding header enabling unmodified `ext_repos/platform` drivers to compile directly against `cv32e40x_hal`.
