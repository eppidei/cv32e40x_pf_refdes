# OpenHW CV32E40X PolarFire MPF300 Splash Kit Reference Design (`cv32e40x_pf_refdes`)

Hardware-verified **OpenHW Group CV32E40X** (`RV32IMC` + `Zicsr` + `Zifencei` + `Zihpm`) reference design on the **Microchip PolarFire MPF300 Splash Kit** (`MPF300T-1FCG484E`, `1.05V`, `108 MHz`), built and managed end-to-end with **LiberoScript** and **SoftConsole v2022.2** headless CLI automation.

---

## 1. System Architecture & Memory Map (`CPU_SYS_SPLASH`)

- **Clock & Reset:** `50 MHz` Splash Kit reference oscillator (`H7` `REF_CLK_0`) -> `PF_CCC_SPLASH_FAST` PLL -> **`108 MHz`** fabric clock (`+1.630 ns` multi-corner setup slack / `133.4 MHz` $F_{\max}$), coordinated by `PF_INIT_MONITOR_C0` and `CORERESET_PF_C0` (`EXT_RST_N` push-button `E13`).
- **Processor Subsystem (`cv32e40x_pf_top`):**
  - OpenHW **CV32E40X** core with PolarFire-optimized **`4x MACC_PA` Fast Multiplier** & **Pipelined Divider** (`cv32e40x_mult.sv`, `cv32e40x_div.sv`) and `ICB_CLKINT` clock gate (`cv32e40x_clock_gate.sv`).
  - Dual `OBI -> AXI4` master bridges (`M_AXI_INSTR` & `M_AXI_DATA`, `cv32e40x_obi_to_axi4.sv`).
  - Internal **RISC-V Debug Specification v0.13.2** JTAG DTM & Program-Buffer Debug Module (`0xF000_0000`, `cv32e40x_jtag_dtm.sv`, `cv32e40x_debug_module.sv`) wired to `COREJTAGDEBUG_C0` (`UJTAG`, constrained up to `30 MHz` `TCK`).
  - Internal **64-bit CLINT** (`0x0200_0000`, `MSIP`, `MTIMECMP`, `MTIME`, runtime `MTIME_PRESCALER`).
- **AXI4 & APB3 Interconnects and Peripherals:**
  - `0x8000_0000 .. 0x8000_7FFF`: `PF_SRAM_AHBL_AXI_C0` (**32 KB** zero-wait-state AXI4 LSRAM for code, stack, and self-test/benchmark data).
  - `0x7000_0000 .. 0x7FFF_FFFF`: `cv32e40x_axi4_to_apb3` direct AXI4-to-APB3 bridge -> `COREAPB3_C0` (`28`-bit window, `16 MB` slots).
  - `0x7700_0000 .. 0x77FF_FFFF` (`CoreAPB3` Slot 7): `cv32e40x_fab_irq_lsram_periph` (**16 Fast Fabric Interrupts `irq_i[31:16]` + `MEIP` `irq_i[11]` + Periodic Timer + Autonomous Dual-Port `RAM1K20` 1 KB LSRAM Frame Producer**).

---

## 2. Repository Structure

```text
cv32e40x_pf_refdes/
├── build.bat / build.sh             # Turnkey headless CLI build launchers (no GUI required)
├── scripts/                         # LiberoScript automation subtree (LiberoProject.tcl, LiberoUtils.tcl)
├── ext_repos/                       # External Git subtrees (auto-fetched on first build if missing)
│   ├── cv32e40x/                    # OpenHW Group upstream CV32E40X RTL
│   └── platform/                    # Microchip Mi-V Platform HAL & FPGA IP drivers
├── src/
│   ├── BuildCfg.tcl                 # Declarative Splash Kit FPGA + ext_repos + SoftConsole configuration
│   ├── CPU_SYS_SPLASH_recursive.tcl # Bottom-up Libero SmartDesign hierarchy builder
│   ├── hdl_source.tcl               # Links upstream CV32E40X & PolarFire porting RTL via env vars
│   ├── components/                  # Exported SmartDesign, DirectCore/SgCore, and HDL+ core Tcl scripts
│   ├── hdl/                         # PolarFire CPU wrapper, MACC_PA M-ext, AXI4-to-APB3 & 16-IRQ/LSRAM RTL
│   ├── constraints/                 # Splash Kit I/O PDC & 30 MHz JTAG CDC SDC constraints
│   └── softconsole/
│       ├── fw/                      # Drop-in cv32e40x_hal + Mi-V compatibility shim
│       └── cv32e40x-cpu-selftest/   # 12-suite CPU self-test, APB/16-IRQ/LSRAM test & 6-kernel benchmark
└── build/                           # Generated Libero project & headless SoftConsole workspace (git-ignored)
```

---

## 3. Turnkey CLI Build (No Libero or SoftConsole GUI Required)

Run directly from **Command Prompt** or **PowerShell** in the repository root (do **not** pass the legacy `SPLASHKIT` flag, as `src/BuildCfg.tcl` already configures the Splash Kit at `1.05V` with `io_mpf300_splash_kit.pdc`):

```powershell
# Full turnkey build: syncs ext_repos subtrees -> creates Libero project -> Synth -> P&R -> Timing -> Bitstream -> SoftConsole Debug & Release ELFs/HEXs
.\build.bat

# Fast project & firmware setup only (skips Synth / P&R / Bitstream)
.\build.bat SKIP_BUILD SKIP_PROG

# Rebuild SoftConsole firmware only (skips FPGA project & build stages)
.\build.bat ONLY_SC

# Pull latest upstream commits for ext_repos subtrees during build
.\build.bat UPDATE_EXT_REPOS
```

> **Optional environment overrides:** Set `LIBERO_BIN` (defaults to auto-detecting `C:\Microchip\Libero_SoC_2025.1\Libero_SoC\Designer\bin\libero.exe`) or `SC_INSTALL_DIR` (defaults to auto-detecting `C:\Microchip\SoftConsole-v2022.2-*`) if your tools are installed in a non-standard directory.

---

## 4. Interactive SoftConsole & Libero GUI Usage

- **Libero SoC 2025.1 GUI:** After running `.\build.bat` (or `.\build.bat SKIP_BUILD SKIP_PROG`), open `build/cv32e40x_mpf300_splash.prjx` directly in Libero SoC, or execute `scripts/LiberoProject.tcl` via **Project -> Execute Script...**.
- **SoftConsole v2022.2 GUI:** Open any workspace in SoftConsole, select **File -> Import... -> General -> Existing Projects into Workspace**, browse to `src/softconsole/cv32e40x-cpu-selftest` (leave *"Copy projects into workspace"* **unchecked**), and launch **`cv32e40x-cpu-selftest hw debug`** to run and inspect `g_selftest_report` (`0xC0FFEE00`), `g_fabric_test_report` (`0xFAB10000`), and `g_benchmark_report` (`0xBE4C0000`) on the Splash Kit over Embedded FlashPro.

---

## 5. LiberoScript Subtree Maintenance

```powershell
# Recreate empty git-ignored workspace folders after a fresh clone
C:\prj_new\LiberoManifest\LiberoManifest.bat --tree

# Pull latest LiberoScript updates into scripts/
git subtree pull --prefix scripts C:/prj_new/LiberoScript main --squash

# Push local scripts/ improvements back to LiberoScript
git subtree push --prefix scripts C:/prj_new/LiberoScript main
```
