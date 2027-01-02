# CPU Self-Test, Fabric IRQ Suite & Cross-Core Benchmark

[Back to Main ReadMe](../ReadMe.md)

---

## 1. Summary of In-Memory Verification Reports

When `cv32e40x-cpu-selftest` boots on hardware, `main()` runs all three verification stages back-to-back in `< 200 ms` and publishes structured reports in LSRAM (as DWARF globals and fixed-address mailboxes) for inspection via SoftConsole Expressions or GDB:

| Global Symbol | LSRAM Mailbox | Magic PASS Value | Expected Mask / Status | Purpose |
| :--- | :---: | :---: | :---: | :--- |
| **`g_selftest_report`** | `0x8000_7F00` | `0xC0FFEE00` | `overall_passed == 1`, `passed_mask == 0x0FFF` | 12-suite `RV32IMC` + CSR + hazard + misaligned LSU + CLINT + `WFI` self-test |
| **`g_fabric_test_report`** | — | `0xFAB10000` | `overall_passed == 1`, `passed_mask == 0x3` | Step-by-step AXI4-to-APB3, Dual-Port `RAM1K20` LSRAM & 16-Fast-IRQ + `MEIP` verification |
| **`g_benchmark_report`** | `0x8000_7E00` | `0xBE4C0000` | `benchmark_passed == 1`, `combined_checksum == 0x64D4D6B9` | 6-kernel CPU/DSP/AXI4/IRQ performance benchmark across `108 MHz` & `78 MHz` builds |

> **Tip:** While halted in the idle loop (`g_heartbeat_counter` incrementing), set `g_rerun_apb_suite_req = 1`, `g_rerun_fab_irq_suite_req = 1`, or `g_rerun_benchmark_req = 1` in SoftConsole's **Expressions** view and click **Resume** to re-run any suite live without resetting the target.

---

## 2. 12-Suite CPU Architectural Self-Test (`g_selftest_report`)

| Mask Bit | Suite | Verified CV32E40X Hardware & ISA Features |
| :---: | :--- | :--- |
| `0x0001` | **0. CSRs, Identity & `Zihpm`** | `misa` (`RV32IMC`), `mvendorid == 0x0602`, `marchid == 0x14`, `mhartid == 0`, all 6 CSR ops on `mscratch`, `mcountinhibit`, and `mhpmcounter3` retired compressed & taken-branch counting |
| `0x0002` | **1. RV32I ALU & Barrel Shifts** | `ADD`/`SUB` wraparound, signed/unsigned `SLT*` boundary edges, `LUI`/`AUIPC`, and all `0..31` shift amounts for `SLL`/`SRL`/`SRA` |
| `0x0004` | **2. Control Flow & `JALR`** | Forward/backward taken & not-taken `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU` + `JALR` LSB clearing |
| `0x0008` | **3. Pipeline Hazards & Forwarding** | `EX->EX` / `WB->EX` RAW chains, `LW->ADD` / `LW->MUL` load-use stalls (`CV32E40X_HPM_LD_STALL` / `WB_DATA_STALL`), `LW->JALR`, `MUL->ALU`, `DIV->ALU`, `CSRW->CSRR` |
| `0x0010` | **4. AXI4 LSU & Misaligned Splits** | All 4 `WSTRB` byte/halfword lanes + hardware misaligned `LH`/`LHU`/`LW`/`SH`/`SW` at `+1`, `+2`, `+3` word-straddling offsets (`12` split ops, `0` traps) |
| `0x0020` | **5. `Zifencei` Dynamic Code** | Writes machine code to LSRAM via `M_AXI_DATA`, executes `fence.i`, runs from LSRAM via `M_AXI_INSTR`, patches in-place, and re-verifies |
| `0x0040` | **6. `RV32C` Quadrants & `+2` Fetch** | `C0`/`C1`/`C2` 16-bit compressed instructions interleaved with `+2`-aligned word-straddling 32-bit instructions |
| `0x0080` | **7. `RV32M` Multiplier (`2,048` ops)** | `16×16` 17/18-bit `MACC_PA` sign/carry corners + `256` Xorshift32 pairs across `MUL`/`MULH`/`MULHSU`/`MULHU` vs. `-O0` bit-serial reference |
| `0x0100` | **8. `RV32M` Divider (`2,048` ops)** | `div-by-0`, `INT32_MIN / -1`, all 32 CLZ shift distances (`0..31`), and `224` random pairs across `DIV`/`DIVU`/`REM`/`REMU` + `q*d + r == n` |
| `0x0200` | **9. Synchronous Exceptions** | Vectored `ECALL` (`mcause=11`), 32-bit illegal opcode & CSR (`mcause=2`, `mepc+4`), and 16-bit `c.illegal` (`0x0000`, `mcause=2`, `mepc+2`) |
| `0x0400` | **10. IRQ Priority & 128B `mtvec`** | Periodic `SysTick`, simultaneous `MSIP` + `MTIP` priority (`MSI > MTI`, `0x37`), and runtime switch between Direct (`MODE=0`) & 128B-Vectored (`MODE=1`) `mtvec` |
| `0x0800` | **11. CLINT Prescaler, `time` & `WFI`** | Dynamic `MTIME_PRESCALER` scaling (`10` vs `100`), `timeh:time` CSR vs. `MTIME`, and both `WFI` wakeup modes (`MIE=0` fall-through & `MIE=1` vector-to-ISR) |

---

## 3. AXI4-to-APB3 & 16-Fast-IRQ + Timely-LSRAM Suites (`g_fabric_test_report`)

1. **Suite A — AXI4-to-APB3 Bridge & Dual-Port `RAM1K20` LSRAM (`apb_suite_passed == 1`):**
   - Verifies peripheral `ID_VERSION == 0xFAB14058` at `0x7700_0000` (`CoreAPB3` Slot 7).
   - Executes `68` walking-1/0 and alternating control-register R/W patterns (`SCRATCH0`, `SCRATCH1`, hardware `SCRATCH_XOR`) concurrently with main AXI4 LSRAM (`0x8000_0000`) instruction fetch and stack traffic.
   - Verifies clean non-blocking readback on unpopulated `CoreAPB3` Slot 8 (`0x7800_0000`).
   - Sweeps all `256` 32-bit words (`1 KB`) of the Dual-Port `RAM1K20` LSRAM (`0x7700_0400..0x7700_07FC`) with 1-wait-state `PREADY` handshaking and checks `APB_STATS`.
2. **Suite B — All 16 Fast Fabric IRQs + `MEIP` + Autonomous Timer-to-LSRAM Producer (`irq_lsram_suite_passed == 1`):**
   - Triggers and clears every line individually (`Fast_IRQ0..15` on `irq_i[16..31]` + `MEIP` on `irq_i[11]`), confirming `individual_irq_hit_mask == 0x0001FFFF` and exact `mcause` codes (`mcause_verified_mask == 0x0001FFFF`).
   - Asserts all `17` lines simultaneously while `mstatus.MIE == 0`, checks `CSR mip`, then enables `MIE` and verifies CV32E40X's fixed hardware priority order: **`Fast_IRQ15` (`31`) -> `Fast_IRQ14` (`30`) -> ... -> `Fast_IRQ0` (`16`) -> `MEIP` (`11`)** (`simultaneous_prio_ok == 1`, `prio_first4_order == 0x0F0E0D0C`, `prio_last4_order == 0x02010010`).
   - Runs the hardware periodic timer (`4,000`-cycle period) + autonomous Port-B `RAM1K20` frame producer with 16-IRQ round-robin rotation across `32` consecutive `WFI` wakeups, reading back and validating every 4-word frame (`0xF00D0000 | seq`, exact `4,000`-cycle timestamp delta, LFSR payload, and XOR integrity tag) inside the Fast IRQ ISRs (`timer_frames_verified == 32`, `timer_frame_errors == 0`, `total_fabric_irqs_handled == 66`).

---

## 4. 6-Kernel Cross-Core Benchmark (`g_benchmark_report`)

Auto-detects **`108 MHz` Fast `4x MACC_PA` (`CPU_SYS_*_OPTIMIZED`)** vs. **`78 MHz` Behavioral (`CPU_SYS_*_ORIG`)** hardware from `MUL` pipeline cycle latency + `MTIME` 1:1 cycle calibration, executing the exact same 6 workload kernels and deterministic checksum (`0x64D4D6B9`) as the `CV32A60X` and `CV32A65X` reference designs:

| Kernel | Workload | Live MPF300 Splash Kit (`108 MHz` Fast / `78 MHz` Orig) | Hardware Subsystem Exercised |
| :--- | :--- | :--- | :--- |
| `k1_alu_ctrl` | Linked-list search, FSM parser & insertion sort (`11,520` ops) | `428 / 309 kops/s` (`3,969 ops/MHz`, `0.080 IPC`) | Pure RV32IC 4-stage integer pipeline & static branch predictor (`0` `MUL`/`DIV`) |
| `k2_int32_matmul` | `8×8` 32-bit integer matrix multiply (`32,768` MACs) | `1,031 / 821 kMAC/s` (`9,550 / 10,531 MAC/MHz`, `0.076 / 0.084 IPC`) | `MUL` throughput (`4`-cycle `4x MACC_PA` @ `108 MHz` vs. `1`-cycle Behavioral @ `78 MHz`) |
| `k3_dsp_q31_fir` | `32`-tap Q1.31 fractional DSP FIR filter (`32,768` MACs) | `1,062 / 863 kMAC/s` (`9,836 / 11,072 MAC/MHz`, `0.083 / 0.093 IPC`) | `MULH` upper-word DSP throughput (`4`-cycle `4x MACC_PA` vs. `5`-cycle Behavioral) |
| `k4_div_radix_gcd` | Euclidean GCD & base-10 radix conversion (`7,595` ops) | `1,051 / 798 kops/s` (`9,735 / 10,240 ops/MHz`, `0.072 / 0.076 IPC`) | Pipelined `DIVU`/`REMU`/`REM` (`26.7` cyc avg) + ALU CLZ/barrel-shifter loop |
| `k5_axi_mem_crc` | Sequential 32-bit LSRAM Read, Write, Copy & CRC-32 (`66,560` ops) | `3,322 / 2,449 kops/s` (`30,760 / 31,404 ops/MHz`, `16/25/21 MB/s` @ `108 MHz`) | `OBI -> AXI4 -> CoreAXI4Interconnect -> PF_SRAM_AHBL_AXI` MB/s bandwidth |
| `k6_irq_latency` | `64` vectored CLINT `MSIP` traps | `59.4 / 43.5 kIRQ/s` (`1,661 / 1,650` cyc round-trip = `15.38 / 21.15 us`) | End-to-end 128B-vectored interrupt entry (`647` cyc), context save/restore & `mret` (`806` cyc) |

### Verified MPF300 Splash Kit Hardware Baseline (`CPU_SYS_SPLASH_OPTIMIZED` @ `108.0 MHz`)
- **`g_selftest_report` (`0x8000_7F00`):** **`0xC0FFEE00`** (`12/12` passed, `passed_mask = 0x0FFF`, `failed_mask = 0`, `hw_fast_macc_detected = 1`)
- **`g_fabric_test_report` (`0x7700_0000`):** **`0xFAB10000`** (`2/2` passed, `ID = 0xFAB14058`, `66` fabric IRQs served, `Fast_IRQ15->0->MEIP` simultaneous priority verified, `32/32` timely `RAM1K20` frames, `0` errors)
- **`g_benchmark_report` (`0x8000_7E00`):** **`0xBE4C0000`** (`combined_checksum = 0x64D4D6B9`):
  - **Fast `4x MACC_PA` (`CPU_SYS_SPLASH_OPTIMIZED` @ `108 MHz`):** **`family_perf_score = 842`**, `arch_score_per_mhz = 78`, `overall_ipc = 0.078` (`12,724,277` cycles, `1,003,400` instructions, `117,817 us`)
  - **Behavioral M-Extension (`CPU_SYS_SPLASH_ORIG` @ `78 MHz`):** `family_perf_score = 647`, `arch_score_per_mhz = 83`, `overall_ipc = 0.083` (`11,948,712` cycles, `1,003,400` instructions, `153,188 us`) — demonstrating a **`+30.1%` net wall-clock speedup** from the pipelined `4x MACC_PA` DSP architecture despite the `+3`-cycle `MUL` pipeline latency.

---

## 5. Three-Core PolarFire Comparison (`cv32e40x` vs. `cv32a60x` vs. `cv32a65x`)

All three reference designs were synthesized, placed, routed, SmartPower-profiled, and verified live on the exact same **`MPF300T-1FCG484E` Splash Kit** (`1.05V`, `-1` speed grade, Libero SoC `2025.1`, SoftConsole `v2022.2`) over the same 32-bit `CoreAXI4Interconnect` + `PF_SRAM_AHBL_AXI` LSRAM + `AXI4-to-APB3` + `CoreAPB3` + `IRQ/Timer/RAM1K20` SoC architecture and identical 6-kernel benchmark (`combined_checksum == 0x64D4D6B9`):

| Category / Metric (`MPF300T-1FCG484E`, `1.05V`, `-1`) | `cv32e40x` (`CPU_SYS_SPLASH_OPTIMIZED`) | `cv32a60x` (`CPU_SYS_SPLASH_OPTIMIZED`) | `cv32a65x` (`CPU_SYS_SPLASH_OPTIMIZED`) |
| :--- | :---: | :---: | :---: |
| **Microarchitecture** | 4-stage in-order (`IF/ID/EX/WB`), static branch prediction | 6-stage single-issue, 4-entry scoreboard, 32-entry BHT + 2-RAS | **6-stage dual-issue superscalar**, 8-entry speculative scoreboard, 32-BHT + 2-RAS |
| **ISA & Hardware Security** | `RV32IMC` + `Zicsr` + `Zifencei` + `Zihpm` (`0` PMP) | `RV32IMCB` (`Zba/b/c/s`) + `Zcb` + `Zicsr` + `Zifencei` + `Zihpm` + `CV-X-IF` (`0` PMP) | `RV32IMCB` (`Zba/b/c/s`) + `Zcb` + `Zicsr` + `Zifencei` + `Zihpm` + `CV-X-IF` + **`8`-Entry PMP** |
| **OBI Instruction Fetch Bus** | `32-bit` single-beat AXI4 | `32-bit` single-beat AXI4 | **`64-bit` (`2 × 32-bit` AXI4 `INCR` burst)** |
| **Verified Fabric Clock / Post-Layout $F_{\max}$** | **`108.0 MHz`** / **`127.8 MHz`** (`+1.299 ns` slack) | **`90.0 MHz`** / **`103.5 MHz`** (`+1.318 ns` slack) | **`72.0 MHz`** / **`79.2 MHz`** (`+1.124 ns` slack) |
| **Secondary (`*_ORIG`) Flavour Clock** | `78.0 MHz` *(Behavioral M-ext)* | `45.0 MHz` *(`cvxif_example_coprocessor`)* | `45.0 MHz` *(`cvxif_example_coprocessor`)* |
| **CPU Core 4LUTs** *(`% of MPF300T`)* | **`7,880` (`2.63%`)** *(`6,593` w/o trigger)* | **`14,051` (`4.69%`)** *(`12,766` w/o `Zihpm`)* | **`28,020` (`9.35%`)** *(`26,709` w/o `Zihpm`)* |
| **CPU Core DFFs** *(`% of MPF300T`)* | **`2,695` (`0.90%`)** | **`4,017` (`1.34%`)** | **`6,290` (`2.10%`)** |
| **CPU Core uSRAM / LSRAM / `MACC_PA` Math** | `0` uSRAM / `0` LSRAM / `4` Math | `12` uSRAM / `0` LSRAM / `4` Math | **`33` uSRAM** / `0` LSRAM / `4` Math |
| **CPU Wrapper (`+ DM/SBA, JTAG, CLINT, AXI4`)** | `3,384` LUT / `1,085` DFF | `3,800` LUT / `1,101` DFF | `3,615` LUT / `1,165` DFF |
| **Full RefDesign Total (`4LUT / DFF / LSRAM`)** | `14,831` (`4.95%`) / `6,417` / `17` *(33 KB)* | `22,213` (`7.42%`) / `8,370` / `33` *(65 KB)* | `35,984` (`12.01%`) / `10,721` / `33` *(65 KB)* |
| **CPU Core Dynamic Power** *(`mW` & `mW/MHz`)* | **`39.02 mW`** (`0.36 mW/MHz`) | **`50.36 mW`** (`0.56 mW/MHz`) | **`81.08 mW`** (`1.13 mW/MHz`) |
| **Full RefDesign Dynamic / Static / Total Power** | `88.01` / `120.27` / **`208.28 mW`** | `101.83` / `120.48` / **`222.32 mW`** | `125.29` / `120.48` / **`245.78 mW`** |
| **Zero-Halt Debug `SBA` (`3 KB` Live Upload Impact)** | `32/16/8b` (`14.6 KiB/s`, **`+0.006%` cyc**) | `32/16/8b` (`15.4 KiB/s`, **`0.000%` cyc**) | `32/16/8b` (`15.4 KiB/s`, **`+0.009%` cyc**) |
| **Self-Test Verification (`g_selftest_report`)** | `12/12` (`0x0FFF`, `0xC0FFEE00`) | `14/14` (`0x3FFF`, `0xC0FFEE00`) | **`15/15` (`0x7FFF`, `0xC0FFEE00`, `+8-PMP`)** |
| **Benchmark `arch_score_per_mhz` *(Release / Debug)*** | `78` | `77 / 82` | **`110 / 112` (`+43%` vs. `cv32a60x`/`40x`)** |
| **Benchmark `family_perf_score` *(Wall-Clock)*** | **`842`** (`@ 108 MHz`) | `693 / 738` (`@ 90 MHz`) | **`792 / 806` (`@ 72 MHz`, `+14%` vs. `60x`)** |
| **`k1` Integer Control (`ops/MHz`, Release)** | `3,969` (`428 kops/s`) | `3,524` (`317 kops/s`) | **`5,110` (`367 kops/s`, `+45%` vs. `60x`)** |
| **`k2` `INT32` MatMul (`MAC/MHz`, Release)** | `9,550` (`1,031 kMAC/s`) | `9,086` (`817 kMAC/s`) | **`13,908` (`1,001 kMAC/s`, `+53%` vs. `60x`)** |
| **`k3` `Q1.31` DSP FIR (`MAC/MHz`, Release)** | `9,836` (`1,062 kMAC/s`) | `11,159` (`1,004 kMAC/s`) | **`15,285` (`1,100 kMAC/s`, `+37%` vs. `60x`)** |
| **`k4` Divider / Radix / GCD (`ops/MHz`, Release)** | `9,735` (`1,051 kops/s`) | `10,358` (`932 kops/s`) | **`14,467` (`1,041 kops/s`, `+40%` vs. `60x`)** |
| **`k5` AXI4 Memory + CRC-32 (`ops/MHz`, Release)** | `30,760` (`3,322 kops/s`) | `28,833` (`2,595 kops/s`) | **`40,261` (`2,898 kops/s`, `+40%` vs. `60x`)** |
| **`k6` Vectored CLINT `MSIP` Round-Trip (`cycles`)** | `1,661` cyc (`15.38 us @ 108 MHz`; +`16` fast IRQs) | `1,360` cyc (`15.11 us @ 90 MHz`) | **`1,325` cyc (`18.40 us @ 72 MHz`)** |
