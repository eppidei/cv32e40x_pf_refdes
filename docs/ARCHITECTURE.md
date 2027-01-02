# Hardware Architecture & Memory Map

[Back to Main ReadMe](../ReadMe.md)

---

## 1. System Topology (`CPU_SYS*`)

All six SmartDesign top levels (`CPU_SYS_SPLASH_OPTIMIZED`, `CPU_SYS_SPLASH_ORIG`, `CPU_SYS_VIDEO_OPTIMIZED`, `CPU_SYS_VIDEO_ORIG`, `CPU_SYS_OPTIMIZED`, and `CPU_SYS_ORIG`) implement the same processor, interconnect, memory, debug, and fabric verification subsystem:

```mermaid
flowchart LR
    CLK["Board Ref Clock<br/>50 / 27 / 148.5 MHz"] --> CCC["PF_CCC_* PLL<br/>108 MHz (Fast) or 78 MHz (Orig)"]
    MON["PF_INIT_MONITOR /<br/>PFSOC_INIT_MONITOR"] --> RST["CORERESET_PF_C0"]
    CCC --> RST
    JTAG["COREJTAGDEBUG_C0<br/>(UJTAG <= 30 MHz TCK)"] <--> CPU["cv32e40x_pf_top<br/>CV32E40X + JTAG DTM + DM + CLINT"]
    CPU -- "M_AXI_INSTR (32b)" --> AXI["COREAXI4INTERCONNECT_C0<br/>(2 Initiators x 2 Targets)"]
    CPU -- "M_AXI_DATA (32b)" --> AXI
    AXI -- "Target 0: 0x8000_0000" --> SRAM["PF_SRAM_AHBL_AXI_C0<br/>(32 KB AXI4 LSRAM)"]
    AXI -- "Target 1: 0x7000_0000" --> A2P["cv32e40x_axi4_to_apb3<br/>(Direct AXI4-to-APB3 Bridge)"]
    A2P --> APB["COREAPB3_C0<br/>(16 x 16 MB Slots)"]
    APB -- "Slot 7: 0x7700_0000" --> FAB["cv32e40x_fab_irq_lsram_periph<br/>16 Fast IRQs + MEIP + Timer + 1 KB RAM1K20"]
    FAB -- "irq_i[31:0]" --> CPU
    CPU -- "ndmreset_o" --> FAB
```

---

## 2. Board Clocking, Reset & JTAG CDC

| Board | SmartDesign Roots | Reference Clock Input | Init Monitor & Reset | Fabric Clock (`GL0`) |
| :--- | :--- | :--- | :--- | :--- |
| **MPF300 Splash Kit** (`MPF300T-1FCG484E`) | `CPU_SYS_SPLASH_OPTIMIZED` / `CPU_SYS_SPLASH_ORIG` | `50 MHz` single-ended (`H7` `REF_CLK_0` -> `CLKINT`) | `PF_INIT_MONITOR_C0` (`BANK_4_VDDI_STATUS`) + `EXT_RST_N` (`N4`) | `108 MHz` (`+1.299 ns` setup slack, $F_{\max} = 127.8\text{ MHz}$) / `78 MHz` |
| **MPF300 Video Kit** (`MPF300T-1FCG1152E`) | `CPU_SYS_VIDEO_OPTIMIZED` / `CPU_SYS_VIDEO_ORIG` | `27 MHz` single-ended (`AH24` `CLK_IN` -> `CLKINT`) | `PF_INIT_MONITOR_C0` (`BANK_1_VDDI_STATUS`) + `EXT_RST_N` (`AL27`) | `108 MHz` / `78 MHz` |
| **MPFS250 SoC Video Kit** (`MPFS250TS-1FCG1152I`) | `CPU_SYS_OPTIMIZED` / `CPU_SYS_ORIG` | `148.5 MHz` differential XCVR (`AF29`/`AF30` -> `PF_XCVR_REF_CLK_C0`) | `PFSOC_INIT_MONITOR_C0` + board `DEVRST_N` / JTAG `ndmreset` | `108 MHz` / `78 MHz` |

- **Clock Gating Wrapper (`src/hdl/cv32e40x_clock_gate.sv`):** Replaces upstream simulation-only latch clock gating (`cv32e40x_sim_clock_gate.sv`) with a single zero-skew global clock passthrough by default (`FPGA_CLOCK_GATE = 0`, avoiding `GB -> GCLKINT` cascade violations while CV32E40X's FSM handles `WFI` sleep synchronously), or an optional hard `GCLKINT` buffer (`FPGA_CLOCK_GATE = 1`).
- **JTAG Timing & Asynchronous CDC (`src/constraints/cv32e40x_jtag_cdc.sdc`):** Constrains `TCK` at `30 MHz` (`33.330 ns`) and isolates `TCK` via an asynchronous `set_clock_groups` rule from all board reference and PLL clocks.

---

## 3. Dual M-Extension Implementations (`108 MHz` Fast vs. `78 MHz` Behavioral)

Upstream `ext_repos/cv32e40x` remains 100% unmodified. Drop-in replacements `src/hdl/cv32e40x_mult.sv` and `src/hdl/cv32e40x_div.sv` support both architectures via a compile-time macro:

1. **PolarFire Fast Architecture (`PF_FAST_ARCH = 1`, default in `CPU_SYS_SPLASH_OPTIMIZED` / `CPU_SYS_VIDEO_OPTIMIZED` / `CPU_SYS_OPTIMIZED`):**
   - **Multiplier (`4x MACC_PA`):** Decomposes `32×32` signed/unsigned products (`MUL`, `MULH`, `MULHSU`, `MULHU`) across **4 parallel PolarFire `MACC_PA` hard `18×18` DSP blocks** with internal input (`A_BYPASS=0`, `B_BYPASS=0`) and output (`P_BYPASS=0`) pipeline registers enabled, completing every multiply instruction in 4 clock cycles at `>130 MHz` completely transparently to software.
   - **Divider:** Registers operand leading-zero count (`cnt_q`) before barrel-shifting and registers final two's-complement negation (`result_q`) before asserting `valid_o`, breaking the combinational `CLZ -> ALU shifter` and `negation -> WB forwarding` critical paths.
2. **Original Behavioral Architecture (`PF_FAST_ARCH = 0`, enabled via `+define+CV32E40X_ORIG_MULDIV` in `*_ORIG` configs):**
   - Restores the exact upstream behavioral 1-cycle `MUL` / 4-cycle `MULH*` and behavioral divider (`78 MHz` fabric clock) for cycle-level architectural comparison.

---

## 4. System Memory Map

| Address Range | Target Block | Description |
| :--- | :--- | :--- |
| `0x0200_0000 .. 0x0200_FFFF` | Internal `cv32e40x_clint` | `MSIP` (`+0x0000`), `MTIMECMP` (`+0x4000`), `MTIME_PRESCALER` (`+0x5000`), `MTIME` (`+0xBFF8`) |
| `0x7000_0000 .. 0x7FFF_FFFF` | `cv32e40x_axi4_to_apb3` -> `COREAPB3_C0` | 256 MB APB3 fabric peripheral window (`16 × 16 MB` slots, `0x7000_0000` .. `0x7F00_0000`) |
| `0x7700_0000 .. 0x77FF_FFFF` | `cv32e40x_fab_irq_lsram_periph` (Slot 7) | 16-Fast-IRQ + `MEIP` generator, periodic timer, scratch registers & 1 KB Dual-Port `RAM1K20` LSRAM |
| `0x8000_0000 .. 0x8000_7FFF` | `PF_SRAM_AHBL_AXI_C0` (Target 0) | **32 KB** AXI4 fabric LSRAM (`.entry`, 128B-aligned `.vectors`, `.text`, `.data`, `.bss`, stack & `0x8000_7E00`/`0x8000_7F00` mailboxes) |
| `0xF000_0000 .. 0xF000_3FFF` | Internal `cv32e40x_debug_module` | RISC-V Debug Spec v0.13.2 Park Loop, Program Buffer, `data0..1`, Hart Control & zero-halt System Bus Access (`SBA`) |

---

## 5. Bus Bridges & Fabric Verification Peripheral

### Zero-Halt System Bus Access (`SBA`), Data-OBI Arbiter & Bus Bridges
- **RISC-V v0.13.2 System Bus Access (`src/hdl/cv32e40x_debug_module.sv` & `src/hdl/cv32e40x_pf_subsys.sv`):** Implements a full 32-bit `SBA` OBI master (`DMI_SBCS = 0x38` -> `0x2004_0407`, `DMI_SBADDRESS0 = 0x39`, `DMI_SBDATA0 = 0x3C`; `sbversion = 1`, `sbasize = 32`, `32/16/8-bit` byte-lane steering, `sbreadonaddr`, `sbreadondata`, `sbautoincrement`, `sbbusyerror` W1C, and `sberror` alignment/bus/private-DM-region protection) multiplexed into the internal Data-OBI plane (`CLINT` + `M_AXI_DATA`). CPU LSU accesses win priority by default so `SBA` steals zero active CPU cycles, while a 16-cycle anti-starvation timer bounds worst-case `SBA` latency (`< 45` cycles) under continuous back-to-back LSU traffic—allowing live memory chunk uploads and MMIO/CLINT telemetry (`~15–16 KiB/s` at `6 MHz` `TCK`) with `0` CPU halts and `< 0.01%` measured CPU cycle impact.
- **OBI-to-AXI4 (`src/hdl/cv32e40x_obi_to_axi4.sv`):** Translates CV32E40X instruction, LSU, and `SBA` OBI transactions into single-beat (`AWLEN=0`, `ARLEN=0`, `INCR`) 32-bit AXI4 transactions while preserving CV32E40X's hardware misaligned load/store splitting across word boundaries.
- **Direct AXI4-to-APB3 Bridge (`src/hdl/cv32e40x_axi4_to_apb3.v`):** Lightweight single-clock FSM (`128` 4LUTs, `131` DFFs) supporting full 32-bit byte-addressed `PADDR`, `PREADY` wait-state stretching, `PSLVERR` -> `SLVERR` propagation, safe draining of unexpected multi-beat AXI bursts (`AWLEN/ARLEN > 0`) with `SLVERR`, and a configurable watchdog (`APB_TIMEOUT_CYCLES = 1024`) preventing CPU lockups on hung APB slaves.

### Fabric 16-IRQ, Timer & Dual-Port LSRAM Peripheral (`src/hdl/cv32e40x_fab_irq_lsram_periph.v`)
Mapped at `CoreAPB3` Slot 7 (`0x7700_0000`), driving `cv32e40x_pf_top:irq_i[31:0]` (`irq_i[31:16]` = Fast IRQs `15..0`, `irq_i[11]` = `MEIP`) and cleared automatically on `presetn` or JTAG `ndmreset_o`:

| Offset | Register | Access | Function |
| :---: | :--- | :---: | :--- |
| `0x000` | `ID_VERSION` | RO | Fixed magic identifier `0xFAB1_4058` |
| `0x004` | `SCRATCH0` | R/W | 32-bit APB control/data test register 0 |
| `0x008` | `SCRATCH1` | R/W | 32-bit APB control/data test register 1 |
| `0x00C` | `SCRATCH_XOR` | RO | Hardware combinational verification `(~SCRATCH0) ^ SCRATCH1` |
| `0x010` | `IRQ_ENABLE` | R/W | Bit `[15:0]` = `Fast_IRQ0..15`, bit `[16]` = `MEIP` (`irq_i[11]`) |
| `0x014` | `IRQ_PENDING` | RO | Latched pending mask (`0x0001_FFFF` max) |
| `0x018` | `IRQ_FORCE_SET` | W1S | Write-1-to-Set any subset of `[16:0]` simultaneously |
| `0x01C` | `IRQ_CLEAR` | W1C | Write-1-to-Clear pending interrupt lines `[16:0]` from ISRs |
| `0x020` | `TMR_CTRL` | R/W | `[0]` `timer_en`, `[1]` `auto_lsram_en`, `[2]` `rotate_irq_en`, `[3]` `oneshot_en`, `[7:4]` `irq_line_sel`, `[8]` `ext_irq_on_tick`, `[31]` `soft_rst` |
| `0x024` | `TMR_PERIOD` | R/W | Timer reload period in `PCLK` cycles (`min 8`) |
| `0x028` | `TMR_COUNT` | RO | Live 32-bit timer counter |
| `0x02C` | `PRODUCER_SEQ` | RO | Total LSRAM frames produced by the autonomous timer |
| `0x030` | `LAST_FRAME_IDX` | RO | Most recently committed 4-word frame slot (`0..63`) |
| `0x034` | `FREE_CYCLE_LO` | RO | Free-running 32-bit `PCLK` cycle counter |
| `0x038` | `APB_STATS` | RO | `[15:0]` APB write count, `[31:16]` APB read count |
| `0x400..0x7FC` | `FAB_LSRAM` | R/W | **1 KB (`256 × 32-bit`) Dual-Port `RAM1K20`** (Port A: 1-wait-state APB3 R/W; Port B: autonomous timer frame producer) |

---

## 6. Post-Layout Resource Utilization, Timing & Power Estimation

Measured from a clean post-layout build of **`CPU_SYS_SPLASH_OPTIMIZED`** on **`MPF300T-1FCG484E`** (`1.05V`, `-1` speed grade, `EXT` `0..100 °C`, `108.0 MHz` fabric clock, `50.0 MHz` reference clock, `30.0 MHz` JTAG `TCK`) using **Libero SoC `2025.1`** (`SYNTHESIZE`, `PLACEROUTE`, `VERIFYTIMING`, and `VERIFYPOWER` per-instance analysis).

### 6.1 Summary Split: CPU Core vs. Wrapper vs. Rest of Reference Design

| Partition | 4LUT *(`% of MPF300T`)* | DFF *(`% of MPF300T`)* | uSRAM (`64×12`) | LSRAM (`20K`) | Math (`18×18`) | PLL / Globals | Dynamic Power (`@ 108 MHz`) | Share of Dynamic |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **1. CPU Core (`cv32e40x_core`)** | **`7,880` (`2.63%`)** | **`2,695` (`0.90%`)** | **`0`** | **`0`** | **`4` (`0.43%`)** | `0` | **`39.02 mW`** *(`0.36 mW/MHz`)* | **`44.3%`** |
| *— Core without debug trigger (`DBG_NUM_TRIGGERS=0`)* | *`6,593` (`2.20%`)* | *`2,618` (`0.87%`)* | *`0`* | *`0`* | *`4` (`0.43%`)* | *`0`* | *`36.01 mW` (`0.33 mW/MHz`)* | *`40.9%`* |
| **2. CPU Wrapper (`cv32e40x_pf_top` extras: DM/SBA + CLINT + AXI4)** | **`3,384` (`1.13%`)** | **`1,085` (`0.36%`)** | **`0`** | **`0`** | **`0`** | `1` Global | **`15.44 mW`** *(`0.14 mW/MHz`)* | **`17.5%`** |
| *Subtotal: Drop-in `cv32e40x_pf_top` HDL+ Core (`1 + 2`)* | *`11,264` (`3.76%`)* | *`3,780` (`1.26%`)* | *`0`* | *`0`* | *`4` (`0.43%`)* | *`1` Global* | *`54.46 mW` (`0.50 mW/MHz`)* | *`61.9%`* |
| **3. Rest of Reference Design** *(Bus, 33 KB LSRAM, APB, IRQ, PLL)* | **`3,567` (`1.19%`)** | **`2,637` (`0.88%`)** | **`0`** | **`17` (`1.79%`)** | **`0`** | `1` PLL, `6` Globals | **`33.55 mW`** *(`0.31 mW/MHz`)* | **`38.1%`** |
| **Full Reference Design (`1 + 2 + 3`)** | **`14,831` (`4.95%`)** | **`6,417` (`2.14%`)** | **`0`** | **`17` (`1.79%`)** | **`4` (`0.43%`)** | **`1` PLL, `7` Globals** | **`88.01 mW`** *(`0.81 mW/MHz`)* | **`100.0%`** |

### 6.2 Detailed Module-by-Module Breakdown

#### A. Inside the CV32E40X CPU Core (`u_cv32e40x_core`)

| CPU Pipeline Stage / Unit | 4LUT *(Fabric + Ifc)* | DFF *(Fabric + Ifc)* | Math (`18×18`) | Dynamic Power (`mW`) | Role |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`register_file_i`** | `1,445` | `992` | `0` | `5.80 mW` | 32-entry × 32-bit dual-read / single-write GPR file |
| **`if_stage_i`** *(Prefetch, Align Buffer, RVC Decoder, OBI)* | `1,315` | `333` | `0` | `4.70 mW` | Instruction fetch, `+2` word-straddling aligner & 16-bit RV32C expander |
| **`id_stage_i`** *(RV32I/M Decoders & PC Target)* | `715` | `238` | `0` | `2.32 mW` | Instruction decode, operand muxing & branch target adder |
| **`ex_stage_i` + `alu_i`** *(ALU, Barrel Shifter & CLZ)* | `736` | `139` | `0` | `2.15 mW` | 32-bit ALU, single-cycle barrel shifter, `ff_one` CLZ & forwarding |
| **`mul.mult_i`** *(`4× MACC_PA` Fast Multiplier)* | `281` *(`137 + 144`)* | `178` *(`34 + 144`)* | `4` | `3.22 mW` | 4-cycle `108 MHz` `32×32` multiplier (`2.37 mW` in DSP slices + `0.85 mW` sum logic) |
| **`div.div_i`** *(Pipelined Divider)* | `306` | `142` | `0` | `1.15 mW` | Registered-CLZ / registered-negation `DIV`/`DIVU`/`REM`/`REMU` unit |
| **`load_store_unit_i` + `wb_stage_i`** | `448` | `85` | `0` | `0.89 mW` | Data OBI master, hardware misaligned split FSM & writeback stage |
| **`cs_registers_i`** *(Machine/Debug CSRs & `Zihpm`)* | `578` | `471` | `0` | `4.13 mW` | `mstatus`, `mtvec`, `mepc`, `mcause`, `mcycle`, `minstret`, `mhpmcounter3`, `dcsr`/`dpc` |
| **`debug_triggers_i`** *(`DBG_NUM_TRIGGERS = 1`)* | `1,287` | `77` | `0` | `3.01 mW` | Optional hardware address/instruction match trigger (`tdata1`/`tdata2`) |
| **`controller_i` + `int_controller_i` + `sleep_unit_i`** | `769` | `40` | `0` | `1.56 mW` | Pipeline hazard/stall bypass, trap arbitration & `WFI` sleep control |
| **Core Inter-Stage Routing Nets** | — | — | — | `10.09 mW` | Top-of-core operand, writeback & control buses across pipeline stages |
| **Total `cv32e40x_core`** | **`7,880` (`2.63%`)** | **`2,695` (`0.90%`)** | **`4` (`0.43%`)** | **`39.02 mW`** | **Standalone RV32IMC processor core** |

#### B. CPU Wrapper Modules Inside `cv32e40x_pf_top`

| Wrapper Module (`src/hdl/`) | 4LUT | DFF | LSRAM | Dynamic Power (`mW`) | Role |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`u_jtag_dtm` + `u_debug_module` *(with `SBA`)*** | `2,609` *(`186 + 2,423`)* | `759` *(`172 + 587`)* | `0` | `8.06 mW` | IEEE 1149.1 TAP, 4-phase CDC, RISC-V v0.13.2 Execution-Based Debug Module & 32-bit zero-halt `SBA` master |
| **`u_clint`** | `735` | `227` | `0` | `2.72 mW` | Memory-mapped 64-bit `MTIME`, `MTIMECMP`, `MTIME_PRESCALER`, and `MSIP` |
| **`u_instr_obi_to_axi4` + `u_data_obi_to_axi4` + Data-OBI Arbiter** | `40` *(`8 + 29 + 3`)* | `99` *(`24 + 67 + 8`)* | `0` | `4.66 mW` | Instruction & Data OBI v1.5 to 32-bit AXI4 master bridges, 16-cycle anti-starvation `SBA` arbiter & AXI nets |
| **Total CPU Wrapper Extras** | **`3,384` (`1.13%`)** | **`1,085` (`0.36%`)** | **`0`** | **`15.44 mW`** | **Optional built-in debug/`SBA`, timer & AXI4 bridge layer (`INTERNAL_JTAG_DM=1`, `INTERNAL_CLINT=1`)** |

#### C. Rest of the Reference Design SoC

| Reference Design Block | 4LUT *(Fabric + Ifc)* | DFF *(Fabric + Ifc)* | LSRAM (`20K`) | Dynamic Power (`mW`) | Role |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`PF_CCC_SPLASH_FAST_0`** *(PLL + Global Clock Tree)* | `0` | `0` | `0` | `14.63 mW` | `50 MHz -> 108 MHz` PLL (`1` of `8`) & chip-wide `GL0` clock distribution |
| **`PF_SRAM_AHBL_AXI_C0_0`** | `951` *(`375 + 576`)* | `734` *(`158 + 576`)* | `16` | `7.84 mW` | `32 KB` main AXI4 fabric LSRAM (`0x8000_0000`) |
| **`COREAXI4INTERCONNECT_C0_0`** | `1,235` | `1,239` | `0` | `5.52 mW` | `2` Initiators × `2` Targets 32-bit AXI4 crossbar with register slices |
| **`cv32e40x_fab_irq_lsram_periph_0`** | `1,000` *(`964 + 36`)* | `499` *(`463 + 36`)* | `1` | `3.62 mW` | 16-Fast-IRQ + `MEIP` stimulus, periodic timer & `1 KB` Dual-Port `RAM1K20` |
| **`cv32e40x_axi4_to_apb3_0` + `COREAPB3_C0_0`** | `130` | `131` | `0` | `0.81 mW` | Direct registered AXI4-to-APB3 master bridge + 16-slot APB3 decoder |
| **`COREJTAGDEBUG_C0_0` + `CORERESET_PF` + `PF_INIT_MONITOR` + I/O** | `251` | `34` | `0` | `1.13 mW` | `UJTAG` wrapper, power-on reset synchronizer, `50 MHz` `REF_CLK_0` I/O & top nets |
| **Total Rest of Reference Design** | **`3,567` (`1.19%`)** | **`2,637` (`0.88%`)** | **`17` (`1.79%`)** | **`33.55 mW`** | **SoC interconnect, memories, APB test peripheral, clocking & reset** |

### 6.3 Multi-Corner Post-Layout Timing (`SmartTime`, `0..100 °C`, `1.0185..1.0815 V`)

| Clock Domain | Target Frequency | Period | Worst Setup Slack (`slow_lv_ht` / `slow_lv_lt`) | Worst Hold Slack (`fast_hv_lt`) | Post-Layout $F_{\max}$ |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`PF_CCC_SPLASH_FAST_0/.../OUT0`** *(Fabric `GL0`)* | `108.00 MHz` | `9.259 ns` | **`+1.299 ns`** (`slow_lv_ht`) | **`+0.053 ns`** (`fast_hv_lt`) | **`127.8 MHz`** (`7.825 ns`) |
| **`TCK`** *(JTAG `UJTAG`)* | `30.00 MHz` | `33.330 ns` | **`+5.721 ns`** (`slow_lv_lt`) | **`+0.050 ns`** (`fast_hv_lt`) | `> 36.2 MHz` |

### 6.4 Device-Wide SmartPower Summary by Type & Supply Rail (`VERIFYPOWER`, Typical / Active)

#### Breakdown by Functional Type

| Category | Power (`mW`) | Share of Total |
| :--- | :---: | :---: |
| **Core Static (`1.05V VDD` die-wide leakage)** | `119.819 mW` | `57.5%` |
| **Other Rails Static** | `0.450 mW` | `0.2%` |
| *Subtotal: Device Static Power* | *`120.269 mW`* | *`57.7%`* |
| **Net Switching** | `51.064 mW` | `24.5%` |
| **Gate / Register Logic** | `29.962 mW` | `14.4%` |
| **Memory (`17` LSRAM blocks)** | `4.226 mW` | `2.0%` |
| **DSP (`4 × MACC_PA`)** | `2.373 mW` | `1.1%` |
| **I/O** | `0.380 mW` | `0.2%` |
| *Subtotal: Design Dynamic Power (`@ 108 MHz`)* | *`88.006 mW`* | *`42.3%`* |
| **Total On-Chip Power** | **`208.275 mW`** | **`100.0%`** |

#### Breakdown by Supply Rail

| Supply Rail | Nominal Voltage | Current (`mA`) | Power (`mW`) |
| :--- | :---: | :---: | :---: |
| **`VDD`** *(Core Fabric, SRAM & DSP)* | `1.050 V` | `178.617 mA` | `187.548 mW` |
| **`VDD25`** *(PLL / Corner Analog)* | `2.500 V` | `7.965 mA` | `19.912 mW` |
| **`VDD18`** | `1.800 V` | `0.250 mA` | `0.450 mW` |
| **`VDDAUX`** | `2.500 V` | `0.146 mA` | `0.365 mW` |
| **`VDDI 3.3`** *(Bank 4 Clock/Reset Inputs)* | `3.300 V` | `0.000 mA` | `0.000 mW` |
