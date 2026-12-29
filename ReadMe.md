# OpenHW CV32E40X PolarFire & PolarFire SoC Reference Design (`cv32e40x_pf_refdes`)

Multi-board **OpenHW Group CV32E40X** (`RV32IMC` + `Zicsr` + `Zifencei` + `Zihpm`) reference design family for **Microchip PolarFire** and **PolarFire SoC** evaluation kits (**3 boards × 2 M-extension flavours = 6 configurations**), automated end-to-end with **LiberoScript** and **SoftConsole v2022.2** headless CLI compilation.

---

## 1. Supported Boards, SmartDesigns & `BuildCfg` Targets

All 6 SmartDesigns share the exact same memory map, CPU subsystem, AXI4/APB3 bridges, and 16-Fast-IRQ/Timer/LSRAM verification peripheral, differing only in board reference clock / Init Monitor and M-extension implementation (**`108 MHz` PolarFire `4x MACC_PA` Fast M-Ext** vs. **`78 MHz` Original Behavioral M-Ext** via `CV32E40X_ORIG_MULDIV`):

| Target Board | Device (`1.05V`, `-1`) | Ref Clock | Flavour | Top SmartDesign | Config File (`src/`) | CLI Command |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **MPF300 Splash Kit** *(Default)* | `MPF300T-1FCG484E` | `50 MHz` (`H7`) | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_SPLASH` | `BuildCfg.tcl` / `BuildCfg_mpf300_splash.tcl` | `.\build.bat` |
| **MPF300 Splash Kit** | `MPF300T-1FCG484E` | `50 MHz` (`H7`) | Original Behavioral (`78 MHz`) | `CPU_SYS_SPLASH_ORIG` | `BuildCfg_mpf300_splash_orig.tcl` | `.\build.bat cfg:BuildCfg_mpf300_splash_orig` |
| **MPF300 Video Kit** | `MPF300T-1FCG1152E` | `27 MHz` (`AH24`) | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_VIDEO` | `BuildCfg_mpf300_video.tcl` | `.\build.bat cfg:BuildCfg_mpf300_video` |
| **MPF300 Video Kit** | `MPF300T-1FCG1152E` | `27 MHz` (`AH24`) | Original Behavioral (`78 MHz`) | `CPU_SYS_VIDEO_ORIG` | `BuildCfg_mpf300_video_orig.tcl` | `.\build.bat cfg:BuildCfg_mpf300_video_orig` |
| **MPFS250 SoC Video Kit** \* | `MPFS250TS-1FCG1152I` | `148.5 MHz` (`AF29`/`AF30`) | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS` | `BuildCfg_mpfs250_video.tcl` | `.\build.bat cfg:BuildCfg_mpfs250_video` |
| **MPFS250 SoC Video Kit** \* | `MPFS250TS-1FCG1152I` | `148.5 MHz` (`AF29`/`AF30`) | Original Behavioral (`78 MHz`) | `CPU_SYS_ORIG` | `BuildCfg_mpfs250_video_orig.tcl` | `.\build.bat cfg:BuildCfg_mpfs250_video_orig` |

> \* *Note:* `MPFS250TS` requires a Libero Gold/Platinum license; all four `MPF300T` configurations build under the free Libero Silver (`ACTEL_BASESOC`) license.

---

## 2. System Architecture & Memory Map

- **Processor Subsystem (`cv32e40x_pf_top`):**
  - OpenHW **CV32E40X** core with selectable **`4x MACC_PA` Fast Multiplier & Pipelined Divider** (`108 MHz`) or **Original Upstream Behavioral Multiplier & Divider** (`78 MHz`, `+define+CV32E40X_ORIG_MULDIV`), plus `ICB_CLKINT` clock gate (`cv32e40x_clock_gate.sv`).
  - Dual `OBI -> AXI4` master bridges (`M_AXI_INSTR` & `M_AXI_DATA`, `cv32e40x_obi_to_axi4.sv`).
  - Internal **RISC-V Debug Specification v0.13.2** JTAG DTM & Program-Buffer Debug Module (`0xF000_0000`) connected to `COREJTAGDEBUG_C0` (`UJTAG`, constrained up to `30 MHz` `TCK` via `cv32e40x_jtag_cdc.sdc`).
  - Internal **64-bit CLINT** (`0x0200_0000`, `MSIP`, `MTIMECMP`, `MTIME`, runtime `MTIME_PRESCALER`).
- **AXI4 & APB3 Memory Map:**
  - `0x8000_0000 .. 0x8000_7FFF`: `PF_SRAM_AHBL_AXI_C0` (**32 KB** zero-wait-state AXI4 LSRAM).
  - `0x7000_0000 .. 0x7FFF_FFFF`: `cv32e40x_axi4_to_apb3` direct AXI4-to-APB3 bridge -> `COREAPB3_C0` (`28`-bit window, `16 MB` slots).
  - `0x7700_0000 .. 0x77FF_FFFF` (`CoreAPB3` Slot 7): `cv32e40x_fab_irq_lsram_periph` (**16 Fast Fabric Interrupts `irq_i[31:16]` + `MEIP` `irq_i[11]` + Periodic Timer + Autonomous Dual-Port `RAM1K20` 1 KB LSRAM Frame Producer**).

---

## 3. Pinned External Repositories (`ext_repos/`)

For deterministic, bit-reproducible builds, `ext_repos` entries in every `BuildCfg*.tcl` are pinned to the exact hardware-verified upstream commit SHAs (pulled as Git subtrees by default):

- `ext_repos/cv32e40x`: `https://github.com/openhwfoundation/cv32e40x.git` @ **`d952cd63bc1b4eb58cd893c28ef8283c781e345e`**
- `ext_repos/platform`: `https://github.com/Mi-V-Soft-RISC-V/platform.git` @ **`4f72a3df85bd8456cab07cbcb6e6eed63f4950e9`**

---

## 4. Turnkey CLI Build Examples (No GUI Required)

Run directly from **Command Prompt** or **PowerShell** in the repository root:

```powershell
# Default full build (MPF300 Splash Kit, 108 MHz Fast 4x MACC_PA + SoftConsole ELFs/HEXs)
.\build.bat

# Build another board or M-extension flavour via cfg:<BuildCfgName>
.\build.bat cfg:BuildCfg_mpf300_splash_orig
.\build.bat cfg:BuildCfg_mpf300_video
.\build.bat cfg:BuildCfg_mpf300_video_orig
.\build.bat cfg:BuildCfg_mpfs250_video
.\build.bat cfg:BuildCfg_mpfs250_video_orig

# Fast project & firmware setup only (skips Synth / P&R / Bitstream)
.\build.bat cfg:BuildCfg_mpf300_video SKIP_BUILD SKIP_PROG

# Rebuild SoftConsole firmware headlessly only (Debug & Release .elf/.hex)
.\build.bat ONLY_SC

# Re-sync ext_repos subtrees to their pinned commit SHAs
.\build.bat UPDATE_EXT_REPOS
```

---

## 5. Interactive Libero & SoftConsole GUI Usage

- **Libero SoC 2025.1 GUI:** Open the generated `build/<project_name>.prjx` after running `.\build.bat`, or run `scripts/LiberoProject.tcl` inside Libero via **Project -> Execute Script...** (passing e.g. `cfg:BuildCfg_mpf300_video` in the arguments box to switch target board/flavour).
- **SoftConsole v2022.2 GUI:** Import `src/softconsole/cv32e40x-cpu-selftest` (**File -> Import... -> Existing Projects into Workspace**, leave *"Copy projects into workspace"* **unchecked**) and launch **`cv32e40x-cpu-selftest hw debug`** to inspect `g_selftest_report` (`0xC0FFEE00`), `g_fabric_test_report` (`0xFAB10000`), and `g_benchmark_report` (`0xBE4C0000`).
