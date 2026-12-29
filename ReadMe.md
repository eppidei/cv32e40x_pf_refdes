# CV32E40X PolarFire & PolarFire SoC Reference Design

Turnkey FPGA and bare-metal firmware reference design for the **OpenHW Group CV32E40X** RISC-V processor (`RV32IMC` + `Zicsr` + `Zifencei` + `Zihpm`) across **PolarFire** and **PolarFire SoC** evaluation kits, automated end-to-end with **Libero SoC 2025.1** and **SoftConsole v2022.2**.

---

## Quick Start

Run from **PowerShell** or **Command Prompt** in the repository root (no GUI required):

```powershell
# Build default target (MPF300 Splash Kit @ 108 MHz) + SoftConsole Debug & Release firmware
.\build.bat

# Build another board or M-extension flavour
.\build.bat cfg:BuildCfg_mpf300_video

# Create Libero project (with all 6 CPU_SYS* SmartDesigns loaded) + build firmware, skipping Synth/P&R
.\build.bat SKIP_BUILD SKIP_PROG

# Compile SoftConsole firmware headlessly only (.elf and .hex)
.\build.bat ONLY_SC
```

---

## Supported Boards & Configurations

Every build loads **all 6 `CPU_SYS*` SmartDesigns** into the generated Libero project (`build/*.prjx`) and selects the target root automatically—so you can inspect, compare, or manually edit any implementation in Libero GUI without rebuilding from scratch.

| Board | Device (`1.05V`) | Ref Clock | M-Extension Flavour | Active Root | CLI Command |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **MPF300 Splash Kit** *(Default)* | `MPF300T-1FCG484E` | `50 MHz` | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_SPLASH_OPTIMIZED` | `.\build.bat` |
| **MPF300 Splash Kit** | `MPF300T-1FCG484E` | `50 MHz` | Behavioral (`78 MHz`) | `CPU_SYS_SPLASH_ORIG` | `.\build.bat cfg:BuildCfg_mpf300_splash_orig` |
| **MPF300 Video Kit** | `MPF300T-1FCG1152E` | `27 MHz` | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_VIDEO_OPTIMIZED` | `.\build.bat cfg:BuildCfg_mpf300_video` |
| **MPF300 Video Kit** | `MPF300T-1FCG1152E` | `27 MHz` | Behavioral (`78 MHz`) | `CPU_SYS_VIDEO_ORIG` | `.\build.bat cfg:BuildCfg_mpf300_video_orig` |
| **MPFS250 SoC Video Kit** | `MPFS250TS-1FCG1152I` | `148.5 MHz` | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_OPTIMIZED` | `.\build.bat cfg:BuildCfg_mpfs250_video` |
| **MPFS250 SoC Video Kit** | `MPFS250TS-1FCG1152I` | `148.5 MHz` | Behavioral (`78 MHz`) | `CPU_SYS_ORIG` | `.\build.bat cfg:BuildCfg_mpfs250_video_orig` |

---

## Resource Utilization & Power Estimation

Post-layout results for the complete **`CPU_SYS_SPLASH_OPTIMIZED`** reference SoC on **`MPF300T-1FCG484E`** (`1.05V`, `-1` speed grade, `108 MHz` fabric clock, `30 MHz` JTAG `TCK`, Libero SoC `2025.1` production data)—including `cv32e40x_core`, RISC-V Debug Module + JTAG DTM, 64-bit CLINT, `2×2` AXI4 interconnect, `32 KB` AXI4 LSRAM, AXI4-to-APB3 bridge, `CoreAPB3`, and the 16-IRQ / Timer / `1 KB` Dual-Port LSRAM fabric peripheral:

| FPGA Resource (`MPF300T`) | Full `CPU_SYS_SPLASH_OPTIMIZED` SoC | Utilization | Standalone `cv32e40x_core` |
| :--- | :---: | :---: | :---: |
| **4LUT** *(Fabric + Interface)* | `14,360 / 299,544` | **`4.79%`** | `7,838` (`2.62%`) |
| **DFF** *(Fabric + Interface)* | `6,262 / 299,544` | **`2.09%`** | `2,664` (`0.89%`) |
| **Logic Elements** | `15,229 / 299,544` | **`5.08%`** | — |
| **LSRAM (`18K/20K` blocks)** | `17 / 952` *(`33 KB` total)* | **`1.79%`** | `0` (`0.00%`) |
| **uSRAM (`64×12` blocks)** | `0 / 2,772` | **`0.00%`** | `0` (`0.00%`) |
| **Math (`MACC_PA` `18×18` DSP)** | `4 / 924` | **`0.43%`** | `4` (`0.43%`) |
| **PLL / H-Chip Globals** | `1 / 8` PLL, `7 / 48` Globals | **`12.50%` / `14.58%`** | — |
| **Multi-Corner Timing (`108 MHz`)** | `+1.630 ns` setup / `+0.066 ns` hold | **$F_{\max} \approx 133.4\text{ MHz}$** | `0` violations |

| SmartPower (`VERIFYPOWER`, Typical / Active, `1.05V`, `108 MHz`) | Power (`mW`) | Share | Notes |
| :--- | :---: | :---: | :--- |
| **Total On-Chip Power** | **`206.88 mW`** | `100.0%` | `186.16 mW` on `1.05V VDD` (`177.29 mA`), `19.91 mW` on `2.5V VDD25` (PLL) |
| **Static Power** | **`120.27 mW`** | `58.1%` | `119.82 mW` core static + `0.45 mW` auxiliary rails |
| **Dynamic Power** | **`86.61 mW`** | `41.9%` | `48.01 mW` nets, `31.62 mW` gates, `4.23 mW` LSRAM, `2.37 mW` DSP, `0.38 mW` I/O |

See **[Hardware Architecture & Memory Map](docs/ARCHITECTURE.md#6-post-layout-resource-utilization-timing--power-estimation)** for the per-module hierarchical breakdown and per-rail SmartPower details.

---

## Documentation

- **[Hardware Architecture & Memory Map](docs/ARCHITECTURE.md)** — `CPU_SYS*` topology, `4x MACC_PA` Fast (`108 MHz`) vs. Behavioral (`78 MHz`) M-extension, clock/reset/JTAG CDC design, AXI4 & APB3 memory map, 16-Fast-IRQ / Timer / `RAM1K20` LSRAM peripheral, and detailed resource/power breakdown.
- **[Firmware, HAL & SoftConsole Guide](docs/FIRMWARE_AND_HAL.md)** — `cv32e40x_hal` reference, 128-byte aligned vectored trap table, zero-modification compatibility with `ext_repos/platform` (`miv_rv32_hal`), and OpenOCD/GDB hardware debugging.
- **[CPU Self-Test, Fabric IRQ Suite & Benchmark](docs/SELFTEST_AND_BENCHMARK.md)** — 12-suite ISA/CSR/hazard/IRQ self-test (`g_selftest_report`), AXI4-to-APB3 & 16-IRQ/LSRAM verification (`g_fabric_test_report`), 6-kernel benchmark (`g_benchmark_report`), and Splash Kit silicon results.
- **[Build Automation & Git Workflow](docs/BUILD_AUTOMATION.md)** — `BuildCfg` customization, CLI flags, manually switching or editing loaded `CPU_SYS*` SmartDesigns in Libero GUI, and pinned Git submodule / `scripts/` subtree management.

---

## Repository Layout

```text
cv32e40x_pf_refdes/
├── build.bat / build.sh       # Turnkey headless CLI launchers (Libero + SoftConsole)
├── docs/                      # Architecture, HAL, self-test/benchmark, and build guides
├── scripts/                   # LiberoScript automation framework (git subtree)
├── ext_repos/                 # Pinned upstream Git submodules (cv32e40x & platform)
├── src/
│   ├── BuildCfg*.tcl          # Default Splash Kit config + per-board/flavour BuildCfg files
│   ├── CPU_SYS*_recursive.tcl # Hierarchical SmartDesign builders (all 6 loaded into project)
│   ├── components/            # SmartDesign, DirectCore/SgCore, and HDL+ core Tcl scripts
│   ├── hdl/                   # PolarFire CPU subsystem, MACC_PA M-ext, AXI4->APB3 & IRQ/LSRAM RTL
│   ├── constraints/           # Board I/O PDCs & shared 30 MHz JTAG CDC SDC
│   └── softconsole/           # Portable cv32e40x_hal (fw/) & cv32e40x-cpu-selftest CDT project
├── build/                     # Generated Libero .prjx hardware project (git-ignored)
└── sc_workspace/              # Generated SoftConsole workspace, ready to open in GUI (git-ignored)
```
