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
| **MPF300 Splash Kit** (`MPF300T-1FCG484E`) | `CPU_SYS_SPLASH_OPTIMIZED` / `CPU_SYS_SPLASH_ORIG` | `50 MHz` single-ended (`H7` `REF_CLK_0` -> `CLKINT`) | `PF_INIT_MONITOR_C0` (`BANK_4_VDDI_STATUS`) + `EXT_RST_N` (`N4`) | `108 MHz` (`+1.630 ns` setup slack, $F_{\max} = 133.4\text{ MHz}$) / `78 MHz` |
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
| `0x8000_0000 .. 0x8000_7FFF` | `PF_SRAM_AHBL_AXI_C0` (Target 0) | **32 KB** AXI4 fabric LSRAM (`.text`, `.rodata`, `.data`, `.bss`, stack, self-test & benchmark reports) |
| `0xF000_0000 .. 0xF000_3FFF` | Internal `cv32e40x_debug_module` | RISC-V Debug Spec v0.13.2 Park Loop, Program Buffer, Data0/Data1 & Hart Control |

---

## 5. Bus Bridges & Fabric Verification Peripheral

### OBI-to-AXI4 (`src/hdl/cv32e40x_obi_to_axi4.sv`) & AXI4-to-APB3 (`src/hdl/cv32e40x_axi4_to_apb3.v`)
- **OBI-to-AXI4:** Translates CV32E40X instruction and LSU OBI transactions into single-beat (`AWLEN=0`, `ARLEN=0`, `INCR`) 32-bit AXI4 transactions while preserving CV32E40X's hardware misaligned load/store splitting across word boundaries.
- **Direct AXI4-to-APB3 Bridge:** Lightweight single-clock FSM (`128` 4LUTs, `131` DFFs) supporting full 32-bit byte-addressed `PADDR`, `PREADY` wait-state stretching, `PSLVERR` -> `SLVERR` propagation, safe draining of unexpected multi-beat AXI bursts (`AWLEN/ARLEN > 0`) with `SLVERR`, and a configurable watchdog (`APB_TIMEOUT_CYCLES = 1024`) preventing CPU lockups on hung APB slaves.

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

Measured from a clean post-layout build of **`CPU_SYS_SPLASH_OPTIMIZED`** on **`MPF300T-1FCG484E`** (`1.05V`, `-1` speed grade, `EXT` `0..100 °C`, `108.0 MHz` fabric clock, `50.0 MHz` reference clock, `30.0 MHz` JTAG `TCK`) using **Libero SoC `2025.1`** (`SYNTHESIZE`, `PLACEROUTE`, `VERIFYTIMING`, `VERIFYPOWER`).

### 6.1 Hierarchical Resource Breakdown

| Subsystem / Module | 4LUT *(Fabric + Ifc)* | DFF *(Fabric + Ifc)* | LSRAM (`20K`) | Math (`18×18`) | Description |
| :--- | :---: | :---: | :---: | :---: | :--- |
| **`u_cv32e40x_core`** *(inside `cv32e40x_pf_top`)* | `7,838` *(`7,694 + 144`)* | `2,664` *(`2,520 + 144`)* | `0` | `4` | RV32IMC + `Zicsr`/`Zifencei`/`Zihpm`, 1 debug trigger (`1,287` LUTs), `4× MACC_PA` multiplier & pipelined divider |
| **`u_jtag_dtm` + `u_debug_module`** | `2,262` | `611` | `0` | `0` | IEEE 1149.1 TAP + 4-phase CDC + RISC-V v0.13.2 Execution-Based Debug Module (`progbuf0..7`, `data0..1`) |
| **`u_clint`** | `735` | `227` | `0` | `0` | Memory-mapped 64-bit `MTIME`, `MTIMECMP`, `MTIME_PRESCALER`, and `MSIP` |
| **`u_instr_obi_to_axi4` + `u_data_obi_to_axi4` + glue** | `36` | `92` | `0` | `0` | Registered Instruction & Data OBI v1.5 to 32-bit AXI4 master bridges |
| *Subtotal: `cv32e40x_pf_top_0`* | *`10,871`* | *`3,594`* | *`0`* | *`4`* | *Complete drop-in processor + debug + timer AXI4 HDL+ core* |
| **`COREAXI4INTERCONNECT_C0_0`** | `1,148` | `1,329` | `0` | `0` | `2` Initiators × `2` Targets 32-bit AXI4 crossbar with register slices |
| **`PF_SRAM_AHBL_AXI_C0_0`** | `951` *(`375 + 576`)* | `734` *(`158 + 576`)* | `16` | `0` | `32 KB` main AXI4 fabric LSRAM (`0x8000_0000`) |
| **`cv32e40x_axi4_to_apb3_0` + `COREAPB3_C0_0`** | `130` | `131` | `0` | `0` | Direct registered AXI4-to-APB3 master bridge + 16-slot APB3 decoder |
| **`cv32e40x_fab_irq_lsram_periph_0`** | `1,000` *(`964 + 36`)* | `499` *(`463 + 36`)* | `1` | `0` | 16-Fast-IRQ + `MEIP` generator, periodic timer & `1 KB` Dual-Port `RAM1K20` |
| **Clocking, Reset & JTAG Macros** | `260` | `34` | `0` | `0` | `PF_CCC_SPLASH_FAST` (`1` PLL), `CORERESET_PF`, `PF_INIT_MONITOR` (`1` `INIT`), `COREJTAGDEBUG` (`1` `UJTAG`) |
| **Total `CPU_SYS_SPLASH_OPTIMIZED` (`MPF300T`)** | **`14,360 / 299,544` (`4.79%`)** | **`6,262 / 299,544` (`2.09%`)** | **`17 / 952` (`1.79%`)** | **`4 / 924` (`0.43%`)** | **`15,229` Logic Elements (`5.08%`), `0` uSRAM, `2 / 244` User I/Os (`0.82%`)** |

*(Note: Total `DFF` count `6,262` reflects post-compile register packing/merging across top-level nets.)*

### 6.2 Multi-Corner Post-Layout Timing (`SmartTime`, `0..100 °C`, `1.0185..1.0815 V`)

| Clock Domain | Target Frequency | Period | Worst Setup Slack (`slow_lv_ht`) | Worst Hold Slack (`fast_hv_lt`) | Post-Layout $F_{\max}$ |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`PF_CCC_SPLASH_FAST_0/.../OUT0`** *(Fabric `GL0`)* | `108.00 MHz` | `9.259 ns` | **`+1.630 ns`** | **`+0.066 ns`** | **`133.4 MHz`** |
| **`TCK`** *(JTAG `UJTAG`)* | `30.00 MHz` | `33.330 ns` | **`+6.177 ns`** | **`+0.002 ns`** | `> 36.8 MHz` |

### 6.3 SmartPower Estimation (`VERIFYPOWER`, Typical Process / Active Mode, Production Data)

#### Breakdown by Functional Type

| Category | Power (`mW`) | Share of Total |
| :--- | :---: | :---: |
| **Core Static (`1.05V VDD`)** | `119.819 mW` | `57.9%` |
| **Other Rails Static** | `0.450 mW` | `0.2%` |
| *Subtotal: Static Power* | *`120.269 mW`* | *`58.1%`* |
| **Net Switching** | `48.012 mW` | `23.2%` |
| **Gate / Register Logic** | `31.622 mW` | `15.3%` |
| **Memory (`17` LSRAM blocks)** | `4.226 mW` | `2.0%` |
| **DSP (`4 × MACC_PA`)** | `2.373 mW` | `1.1%` |
| **I/O** | `0.380 mW` | `0.2%` |
| *Subtotal: Dynamic Power (`@ 108 MHz`)* | *`86.614 mW`* | *`41.9%`* |
| **Total On-Chip Power** | **`206.883 mW`** | **`100.0%`** |

#### Breakdown by Supply Rail

| Supply Rail | Nominal Voltage | Current (`mA`) | Power (`mW`) |
| :--- | :---: | :---: | :---: |
| **`VDD`** *(Core Fabric, SRAM & DSP)* | `1.050 V` | `177.291 mA` | `186.155 mW` |
| **`VDD25`** *(PLL / Corner Analog)* | `2.500 V` | `7.965 mA` | `19.912 mW` |
| **`VDD18`** | `1.800 V` | `0.250 mA` | `0.450 mW` |
| **`VDDAUX`** | `2.500 V` | `0.146 mA` | `0.365 mW` |
| **`VDDI 3.3`** *(Bank 4 Clock/Reset Inputs)* | `3.300 V` | `0.000 mA` | `0.000 mW` |
