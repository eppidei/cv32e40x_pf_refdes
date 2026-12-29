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
| **MPF300 Splash Kit** (`MPF300T-1FCG484E`) | `CPU_SYS_SPLASH_OPTIMIZED` / `CPU_SYS_SPLASH_ORIG` | `50 MHz` single-ended (`H7` `REF_CLK_0` -> `CLKINT`) | `PF_INIT_MONITOR_C0` (`BANK_4_VDDI_STATUS`) + `EXT_RST_N` (`E13`) | `108 MHz` (`+1.630 ns` setup slack, $F_{\max} = 133.4\text{ MHz}$) / `78 MHz` |
| **MPF300 Video Kit** (`MPF300T-1FCG1152E`) | `CPU_SYS_VIDEO_OPTIMIZED` / `CPU_SYS_VIDEO_ORIG` | `27 MHz` single-ended (`AH24` `CLK_IN` -> `CLKINT`) | `PF_INIT_MONITOR_C0` (`BANK_1_VDDI_STATUS`) + `EXT_RST_N` (`AL27`) | `108 MHz` / `78 MHz` |
| **MPFS250 SoC Video Kit** (`MPFS250TS-1FCG1152I`) | `CPU_SYS_OPTIMIZED` / `CPU_SYS_ORIG` | `148.5 MHz` differential XCVR (`AF29`/`AF30` -> `PF_XCVR_REF_CLK_C0`) | `PFSOC_INIT_MONITOR_C0` + board `DEVRST_N` / JTAG `ndmreset` | `108 MHz` / `78 MHz` |

- **Sleep Clock Gating (`src/hdl/cv32e40x_clock_gate.sv`):** Maps CV32E40X's `core_sleep_o` clock gate directly onto PolarFire's glitch-free hard global clock buffer (`ICB_CLKINT`).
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
| `0x0200_0000 .. 0x0200_FFFF` | Internal `cv32e40x_clint` | `MSIP` (`+0x0000`), `MTIMECMP` (`+0x4000`), `MTIME` (`+0xBFF8`), `MTIME_PRESCALER` (`+0xC000`) |
| `0x7000_0000 .. 0x7FFF_FFFF` | `cv32e40x_axi4_to_apb3` -> `COREAPB3_C0` | 256 MB APB3 fabric peripheral window (`16 × 16 MB` slots, `0x7000_0000` .. `0x7F00_0000`) |
| `0x7700_0000 .. 0x77FF_FFFF` | `cv32e40x_fab_irq_lsram_periph` (Slot 7) | 16-Fast-IRQ + `MEIP` generator, periodic timer, scratch registers & 1 KB Dual-Port `RAM1K20` LSRAM |
| `0x8000_0000 .. 0x8000_7FFF` | `PF_SRAM_AHBL_AXI_C0` (Target 0) | **32 KB** AXI4 fabric LSRAM (`.text`, `.rodata`, `.data`, `.bss`, stack, self-test & benchmark reports) |
| `0xF000_0000 .. 0xF000_3FFF` | Internal `cv32e40x_debug_module` | RISC-V Debug Spec v0.13.2 Park Loop, Program Buffer, Data0/Data1 & Hart Control |

---

## 5. Bus Bridges & Fabric Verification Peripheral

### OBI-to-AXI4 (`src/hdl/cv32e40x_obi_to_axi4.sv`) & AXI4-to-APB3 (`src/hdl/cv32e40x_axi4_to_apb3.v`)
- **OBI-to-AXI4:** Translates CV32E40X instruction and LSU OBI transactions into single-beat (`AWLEN=0`, `ARLEN=0`, `INCR`) 32-bit AXI4 transactions while preserving CV32E40X's hardware misaligned load/store splitting across word boundaries.
- **Direct AXI4-to-APB3 Bridge:** Lightweight single-clock FSM (`128` 4LUTs, `131` DFFs) supporting full 32-bit byte-addressed `PADDR`, `PREADY` wait-state stretching, `PSLVERR` -> `SLVERR` propagation, multi-beat `INCR` burst decomposition, and a configurable watchdog (`APB_TIMEOUT_CYCLES = 1024`) preventing CPU lockups on hung APB slaves.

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
| `0x018` | `IRQ_FORCE` | WO | Write-1-to-Set (`W1S`) any subset of the 17 interrupt lines simultaneously |
| `0x01C` | `IRQ_CLEAR` | WO | Write-1-to-Clear (`W1C`) pending interrupt lines from ISRs |
| `0x020` | `TIMER_CTRL` | R/W | `[0]` `enable`, `[1]` `auto_lsram_en`, `[2]` `rotate_irq_en`, `[3]` `clr_seq`, `[8:4]` `fixed_line` |
| `0x024` | `TIMER_PERIOD` | R/W | `PCLK` cycles per timer tick / autonomous LSRAM frame write |
| `0x028` | `PRODUCER_STATUS` | RO | Latest autonomous frame index & sequence counter written to `RAM1K20` |
| `0x02C` | `APB_STATS` | RO | Hardware APB write/read transaction counter |
| `0x400..0x7FC` | `LSRAM_WINDOW` | R/W | **1 KB (`256 × 32-bit`) Dual-Port `RAM1K20`** (Port A: 1-wait-state APB3 R/W; Port B: autonomous timer frame producer) |
