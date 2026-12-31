# CV32E40X PolarFire & PolarFire SoC Reference Design

Turnkey FPGA and bare-metal firmware reference design for the [OpenHW Foundation](https://github.com/openhwfoundation) **CV32E40X** RISC-V processor (`RV32IMC` + `Zicsr` + `Zifencei` + `Zihpm`) across **PolarFire** and **PolarFire SoC** evaluation kits, automated end-to-end with **Libero SoC 2025.1** and **SoftConsole v2022.2**.

---

## Quick Start

Run from **PowerShell** or **Command Prompt** in the repository root (no GUI required):

```powershell
# Build default target (MPF300 Splash Kit @ 108 MHz) + SoftConsole Debug & Release firmware
.\build.bat

# Build another board or M-extension flavour
.\build.bat cfg:BuildCfg_mpf300_video
.\build.bat cfg:BuildCfg_mpfs250_video
.\build.bat cfg:BuildCfg_mpf300_splash_orig

# Create Libero project (with board *_OPTIMIZED & *_ORIG CPU_SYS* SmartDesigns loaded) + build firmware, skipping Synth/P&R
.\build.bat SKIP_BUILD SKIP_PROG

# Compile SoftConsole firmware headlessly only (.elf and .hex)
.\build.bat ONLY_SC
```

---

## Supported Boards & Configurations

Every build loads only the **`*_OPTIMIZED`** (`108 MHz`, Fast `4x MACC_PA` M-extension) and **`*_ORIG`** (`78 MHz`, behavioral M-extension) SmartDesign pair for the selected board into `build/*.prjx` (`project.recursive_tops`) and sets the active target root automatically.

| Board | Device (`1.05V`) | Ref Clock | M-Extension Flavour | Active Root | CLI Command |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **MPF300 Splash Kit** *(Default)* | `MPF300T-1FCG484E` | `50 MHz` | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_SPLASH_OPTIMIZED` | `.\build.bat` |
| **MPF300 Splash Kit** | `MPF300T-1FCG484E` | `50 MHz` | Behavioral (`78 MHz`) | `CPU_SYS_SPLASH_ORIG` | `.\build.bat cfg:BuildCfg_mpf300_splash_orig` |
| **MPF300 Video Kit** | `MPF300T-1FCG1152E` | `27 MHz` | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_VIDEO_OPTIMIZED` | `.\build.bat cfg:BuildCfg_mpf300_video` |
| **MPF300 Video Kit** | `MPF300T-1FCG1152E` | `27 MHz` | Behavioral (`78 MHz`) | `CPU_SYS_VIDEO_ORIG` | `.\build.bat cfg:BuildCfg_mpf300_video_orig` |
| **MPFS250 SoC Video Kit** | `MPFS250TS-1FCG1152I` | `148.5 MHz` | **Fast `4x MACC_PA` (`108 MHz`)** | `CPU_SYS_OPTIMIZED` | `.\build.bat cfg:BuildCfg_mpfs250_video` |
| **MPFS250 SoC Video Kit** | `MPFS250TS-1FCG1152I` | `148.5 MHz` | Behavioral (`78 MHz`) | `CPU_SYS_ORIG` | `.\build.bat cfg:BuildCfg_mpfs250_video_orig` |

---

## Resource Utilization & Power Estimation (CPU vs. Reference Design)

Post-layout metrics on **`MPF300T-1FCG484E`** (`CPU_SYS_SPLASH_OPTIMIZED`, `1.05V`, `-1` speed grade, `108 MHz` fabric clock, `30 MHz` JTAG `TCK`, Libero SoC `2025.1` production data), separating the **CV32E40X CPU Core**, the **CPU Subsystem Wrapper** (built-in RISC-V Debug Module, JTAG DTM, 64-bit CLINT & OBI-to-AXI4 bridges inside `cv32e40x_pf_top`), and the **Rest of the Reference Design** (`2×2` AXI4 crossbar, `32 KB` AXI4 LSRAM, AXI4-to-APB3 bridge, `CoreAPB3`, 16-IRQ / Timer / `1 KB` LSRAM peripheral, PLL, Reset & `UJTAG`):

| Metric (`MPF300T`, `1.05V`, `108 MHz`) | CPU Core (`cv32e40x_core`) | CPU Wrapper (`+ DM, CLINT, AXI4`) | Rest of Reference Design *(Bus, 33 KB LSRAM, APB, IRQ, PLL)* | Full Reference Design Total (`% of MPF300T`) |
| :--- | :---: | :---: | :---: | :---: |
| **4LUT** *(Fabric + Interface)* | **`7,760`** (`2.59%`)\* | `3,033` (`1.01%`) | `3,567` (`1.19%`) | **`14,360 / 299,544` (`4.79%`)** |
| **DFF** *(Fabric + Interface)* | **`2,695`** (`0.90%`) | `930` (`0.31%`) | `2,637` (`0.88%`) | **`6,262 / 299,544` (`2.09%`)** |
| **LSRAM (`18K/20K` blocks)** | **`0`** (`0.00%`) | `0` (`0.00%`) | `17` (`1.79%`) | **`17 / 952` (`1.79%`)** |
| **uSRAM (`64×12` blocks)** | **`0`** (`0.00%`) | `0` (`0.00%`) | `0` (`0.00%`) | **`0 / 2,772` (`0.00%`)** |
| **Math (`MACC_PA` `18×18` DSP)** | **`4`** (`0.43%`) | `0` (`0.00%`) | `0` (`0.00%`) | **`4 / 924` (`0.43%`)** |
| **PLL / H-Chip Globals** | **`0`** | `1` Global | `1` PLL, `6` Globals | **`1 / 8` PLL (`12.50%`), `7 / 48` (`14.58%`)** |
| **SmartPower Dynamic (`@ 108 MHz`)** | **`37.64 mW`** (`0.35 mW/MHz`) | `14.03 mW` (`0.13 mW/MHz`) | `34.94 mW` (`0.32 mW/MHz`) | **`86.61 mW`** (`0.80 mW/MHz`, `41.9%`) |
| **SmartPower Static** *(Die-wide)* | — | — | — | **`120.27 mW`** (`58.1%`) |
| **SmartPower Total On-Chip** | — | — | — | **`206.88 mW`** (`100.0%`) |

> \* `cv32e40x_core` includes the optional hardware breakpoint trigger unit (`DBG_NUM_TRIGGERS = 1`: `1,287` 4LUTs, `77` DFFs, `3.03 mW`); without hardware triggers the core alone uses **`6,473` 4LUTs (`2.16%`)** and **`2,618` DFFs (`0.87%`)**. Post-layout multi-corner timing at `108.0 MHz` closes with **`+1.630 ns` setup slack** ($F_{\max} \approx 133.4\text{ MHz}$) and **`+0.066 ns` hold slack** (`0` violations).

See **[Hardware Architecture & Memory Map](docs/ARCHITECTURE.md#6-post-layout-resource-utilization-timing--power-estimation)** for the module-by-module resource, timing, and SmartPower rail breakdown.

---

## PolarFire Processor Family Comparison (`cv32e40x` vs. `cv32a60x` vs. `cv32a65x`)

Measured on the same **`MPF300T-1FCG484E` Splash Kit** over the same 32-bit AXI4/APB3 SoC fabric and 6-kernel benchmark (`0x64D4D6B9`):

| Metric (`MPF300T`, `1.05V`, `-1`) | `cv32e40x` *(4-Stage In-Order)* | `cv32a60x` *(6-Stage Single-Issue)* | `cv32a65x` *(6-Stage Dual-Issue Superscalar)* |
| :--- | :---: | :---: | :---: |
| **ISA & PMP** | **`RV32IMC` (`0` PMP)** | `RV32IMCB` + `Zcb` + `CV-X-IF` (`0` PMP) | `RV32IMCB` + `Zcb` + `CV-X-IF` + `8`-Entry PMP |
| **Clock / Post-Layout $F_{\max}$** | **`108 MHz` / `133.4 MHz`** | `90 MHz` / `104.9 MHz` | `72 MHz` / `80.35 MHz` |
| **CPU Core (`4LUT / DFF / uSRAM / Math`)** | **`7,760` / `2,695` / `0` / `4`** | `14,011` / `4,017` / `12` / `4` | `28,083` / `6,290` / `33` / `4` |
| **CPU Core Dynamic Power** | **`37.64 mW` (`0.35 mW/MHz`)** | `51.09 mW` (`0.57 mW/MHz`) | `80.43 mW` (`1.12 mW/MHz`) |
| **Benchmark `arch_score_per_mhz` *(Rel / Dbg)*** | **`78`** | `77 / 82` | `110 / 112` (`+43%` per MHz) |
| **Benchmark `family_perf_score` *(Wall-Clock)*** | **`842` (`@ 108 MHz`)** | `693 / 738` (`@ 90 MHz`) | `792 / 806` (`@ 72 MHz`) |

See **[CPU Self-Test, Fabric IRQ Suite & Benchmark](docs/SELFTEST_AND_BENCHMARK.md#5-three-core-polarfire-comparison-cv32e40x-vs-cv32a60x-vs-cv32a65x)** for the full per-kernel and microarchitectural comparison.

---

## Documentation

- **[Hardware Architecture & Memory Map](docs/ARCHITECTURE.md)** — `CPU_SYS*` topology, `4x MACC_PA` Fast (`108 MHz`) vs. Behavioral (`78 MHz`) M-extension, clock/reset/JTAG CDC design, AXI4 & APB3 memory map, 16-Fast-IRQ / Timer / `RAM1K20` LSRAM peripheral, and detailed resource/power breakdown.
- **[Firmware, HAL & SoftConsole Guide](docs/FIRMWARE_AND_HAL.md)** — `cv32e40x_hal` reference, 128-byte aligned vectored trap table, zero-modification compatibility with `ext_repos/platform` (`miv_rv32_hal`), and OpenOCD/GDB hardware debugging.
- **[CPU Self-Test, Fabric IRQ Suite & Benchmark](docs/SELFTEST_AND_BENCHMARK.md)** — 12-suite ISA/CSR/hazard/IRQ self-test (`g_selftest_report`), AXI4-to-APB3 & 16-IRQ/LSRAM verification (`g_fabric_test_report`), 6-kernel benchmark (`g_benchmark_report`), Splash Kit live silicon results, and 3-core PolarFire comparison.
- **[Build Automation & Git Workflow](docs/BUILD_AUTOMATION.md)** — `BuildCfg` customization, CLI flags, switching between a board's `*_OPTIMIZED` and `*_ORIG` SmartDesigns in Libero GUI, and pinned Git submodule / `scripts/` subtree management.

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
│   ├── CPU_SYS*_recursive.tcl # Hierarchical SmartDesign builders (board *_OPTIMIZED & *_ORIG loaded per target)
│   ├── components/            # SmartDesign, DirectCore/SgCore, and HDL+ core Tcl scripts
│   ├── hdl/                   # PolarFire CPU subsystem, MACC_PA M-ext, AXI4->APB3 & IRQ/LSRAM RTL
│   ├── constraints/           # Board I/O PDCs & shared 30 MHz JTAG CDC SDC
│   └── softconsole/           # Portable cv32e40x_hal (fw/) & cv32e40x-cpu-selftest CDT project
├── build/                     # Generated Libero .prjx hardware project (git-ignored)
└── sc_workspace/              # Generated SoftConsole workspace, ready to open in GUI (git-ignored)
```
