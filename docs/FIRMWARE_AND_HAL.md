# Firmware, HAL & SoftConsole Guide

[Back to Main ReadMe](../ReadMe.md)

---

## 1. Portable Firmware Layout (`src/softconsole/`)

- **`src/softconsole/fw/` (`cv32e40x_hal` & Platform Compatibility Shim):**
  - `boards/cv32e40x_pf/fpga_design_config/fpga_design_config.h` — Default system clock (`SYS_CLK_FREQ = 108000000UL`), internal CLINT base (`0x0200_0000`), and APB peripheral base addresses (`0x7000_0000..0x7F00_0000`).
  - `cv32e40x_hal/cv32e40x_entry.S` — Reset entry (`_start` at `0x8000_0000`), **128-byte aligned 32-slot vectored trap table** (`__vector_table` at `0x8000_0080`, `.option norvc`), full caller/callee trap context save/restore, and `.sdata`/`.data`/`.bss` initialization.
  - `cv32e40x_hal/cv32e40x_regs.h` — CV32E40X CSR definitions, identification constants (`mvendorid = 0x0602`, `marchid = 0x14`), `Zihpm` event selectors (`CV32E40X_HPM_*`), and atomic 64-bit `mcycle` / `minstret` / `mhpmcounter3` readers.
  - `cv32e40x_hal/cv32e40x_hal.h` & `cv32e40x_hal.c` — Native `CV32E40X_*` CSR/CLINT/IRQ APIs plus full source-level `MRV_*` / `MRV32_*` aliases (`MRV_systick_config`, `MRV_read_mtime`, `MRV_raise_soft_irq`, `MRV_enable_local_irq`).
  - `cv32e40x_hal/cv32e40x_stubs.c` — Weak ISR hooks for `Exception_Handler`, `Software_IRQHandler`, `SysTick_Handler`, `External_IRQHandler`, `NMI_IRQHandler`, and `Fast_IRQ0_IRQHandler` .. `Fast_IRQ15_IRQHandler` (`irq_i[16..31]`).
  - `cv32e40x_hal/cv32e40x-ram.ld` & `cv32e40x-execute-in-place.ld` — Linker scripts targeting the `32 KB` AXI4 LSRAM (`0x8000_0000..0x8000_7FFF`), enforcing CV32E40X's 128-byte vectored `mtvec` alignment, and reserving the top `512 B` for benchmark (`0x8000_7E00`) and self-test (`0x8000_7F00`) JTAG mailboxes.
  - `miv_rv32_hal/miv_rv32_hal.h` — Forwarding header allowing untouched `ext_repos/platform/hal` and `ext_repos/platform/drivers/fpga_ip/*` drivers to compile with **zero edits**.
- **`src/softconsole/cv32e40x-cpu-selftest/`:**
  - Portable Eclipse CDT project using `PROJECT_LOC`-relative linked folders (`src/fw` -> `../fw` and `src/platform` -> `../../../ext_repos/platform`).
  - Build configurations:
    - **`cv32e40x-imc-debug`**: `-march=rv32imc -mabi=ilp32 -O0 -g3` (benchmark kernels remain `-O2` via function attribute so performance telemetry stays representative during debug sessions).
    - **`cv32e40x-imc-release`**: `-march=rv32imc -mabi=ilp32 -Os -DNDEBUG`.

---

## 2. Headless CLI Compilation

Compile both Debug and Release `.elf` and `.hex` binaries without opening the SoftConsole GUI:

```powershell
.\build.bat ONLY_SC
```

Outputs are generated in:
- `src/softconsole/cv32e40x-cpu-selftest/cv32e40x-imc-debug/cv32e40x-cpu-selftest.{elf,hex}`
- `src/softconsole/cv32e40x-cpu-selftest/cv32e40x-imc-release/cv32e40x-cpu-selftest.{elf,hex}`

---

## 3. Opening & Debugging in SoftConsole v2022.2 GUI

- **Fastest (Ready-Made Workspace):** After running `.\build.bat` or `.\build.bat ONLY_SC`, launch **SoftConsole v2022.2** and point the workspace launcher directly to **`<repo_root>\sc_workspace`**. `cv32e40x-cpu-selftest` is already imported, indexed, and compiled—and your GUI breakpoints, window layout, and **Expressions** view are preserved across subsequent CLI builds.
- **Alternative (Import into Your Own Custom Workspace):**
  1. Open **SoftConsole v2022.2** with any workspace directory.
  2. Choose **File -> Import... -> General -> Existing Projects into Workspace** -> **Next**.
  3. Browse to `<repo_root>\src\softconsole\cv32e40x-cpu-selftest`, leave **"Copy projects into workspace" UNCHECKED**, and click **Finish**.

### Running on Hardware
1. Connect your programmed board via Embedded FlashPro / JTAG and launch **Run -> Debug Configurations... -> GDB OpenOCD Debugging -> `cv32e40x-cpu-selftest hw debug`**.
2. Click **Resume (F8)**, wait `< 1 second` (`< 200 ms` total runtime), click **Suspend**, and inspect `g_selftest_report`, `g_fabric_test_report`, and `g_benchmark_report` in the **Expressions** view (or inspect the fixed mailboxes at `0x8000_7F00` and `0x8000_7E00`).
3. **Zero-Halt Live Memory & MMIO Access (`SBA`):** Because `cv32e40x_debug_module` implements RISC-V Debug Spec v0.13.2 System Bus Access (`DMI 0x38..0x3C`, `SBCS = 0x2004_0407`), OpenOCD (`riscv set_prefer_sba on`) and live debug GUIs can read/write LSRAM (`0x8000_0000`), APB3 peripherals (`0x7700_0000`), and CLINT (`0x0200_0000`) via `mdw/mww/mdh/mwh/mdb/mwb phys` or burst `array2mem ... phys` **while the CPU remains running (`allrunning = 1`)** with `0` halts and `< 0.01%` CPU cycle overhead.
