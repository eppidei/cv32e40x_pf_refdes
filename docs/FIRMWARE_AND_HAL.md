# Firmware, HAL & SoftConsole Guide

[Back to Main ReadMe](../ReadMe.md)

---

## 1. Portable Firmware Layout (`src/softconsole/`)

- **`src/softconsole/fw/` (`cv32e40x_hal` & Mi-V Compatibility Shim):**
  - `boards/cv32e40x_pf/fpga_design_config/fpga_design_config.h` — System clock frequency (`SYS_CLK_FREQ`), internal CLINT base (`0x0200_0000`), and peripheral base addresses.
  - `cv32e40x_hal/cv32e40x_entry.S` — Reset entry (`_start` at `0x8000_0000`), **128-byte aligned 32-slot vectored trap table** (`__vector_table` at `0x8000_0080`, `.option norvc`), full caller/callee trap context save/restore, and `.sdata`/`.data`/`.bss` initialization.
  - `cv32e40x_hal/cv32e40x_hal.h` & `cv32e40x_hal.c` — Native `CV32E40X_*` CSR/CLINT/IRQ APIs plus full source-level `MRV_*` / `MRV32_*` aliases (`MRV_systick_config`, `MRV_read_mtime`, `MRV_raise_soft_irq`, `MRV_enable_local_irq`).
  - `cv32e40x_hal/cv32e40x_stubs.c` — Weak ISR hooks for `Exception_Handler`, `Software_IRQHandler`, `SysTick_Handler`, `External_IRQHandler`, `NMI_IRQHandler`, and `Fast_IRQ0_IRQHandler` .. `Fast_IRQ15_IRQHandler` (`irq_i[16..31]`).
  - `cv32e40x_hal/cv32e40x-ram.ld` & `cv32e40x-execute-in-place.ld` — Linker scripts enforcing CV32E40X's 128-byte `mtvec` alignment requirement.
  - `miv_rv32_hal/miv_rv32_hal.h` — Forwarding header allowing Microchip's untouched `ext_repos/platform/hal` and `ext_repos/platform/drivers/fpga_ip/*` drivers to compile with **zero edits**.
- **`src/softconsole/cv32e40x-cpu-selftest/`:**
  - Portable Eclipse CDT project using `PROJECT_LOC`-relative linked folders (`src/fw` -> `../fw` and `src/platform` -> `../../../ext_repos/platform`).
  - Build configurations:
    - **`cv32e40x-imc-debug`**: `-march=rv32imc -mabi=ilp32 -g3` (benchmark kernels remain `-O2` via pragma so scores stay authentic during debug sessions).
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
2. Click **Resume (F8)**, wait `< 1 second` (~45 ms total runtime), click **Suspend**, and inspect `g_selftest_report`, `g_fabric_test_report`, and `g_benchmark_report` in the **Expressions** view.
