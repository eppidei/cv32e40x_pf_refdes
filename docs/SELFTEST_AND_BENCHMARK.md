# CPU Self-Test, Fabric IRQ Suite & Cross-Family Benchmark

[Back to Main ReadMe](../ReadMe.md)

---

## 1. Summary of In-Memory Verification Reports

When `cv32e40x-cpu-selftest` runs on hardware, `main()` executes all three verification stages back-to-back in `< 50 ms` and publishes structured results in LSRAM for inspection via SoftConsole Expressions or GDB:

| Global Symbol | Magic PASS Value | Expected Mask / Status | Purpose |
| :--- | :---: | :---: | :--- |
| **`g_selftest_report`** | `0xC0FFEE00` | `overall_passed == 1`, `passed_mask == 0x0FFF` | 12-suite RV32IMC + CSR + hazard + CLINT + `WFI` architectural self-test |
| **`g_fabric_test_report`** | `0xFAB10000` | `overall_passed == 1`, `passed_mask == 0x3` | Step-by-step AXI4-to-APB3, Dual-Port `RAM1K20` LSRAM & 16-Fast-IRQ + `MEIP` verification |
| **`g_benchmark_report`** | `0xBE4C0000` | `benchmark_passed == 1`, `combined_checksum == 0x64D4D6B9` | 6-kernel CPU/DSP/AXI4/IRQ performance benchmark across `108 MHz` & `78 MHz` builds |

> **Tip:** While halted in the idle loop, set `g_rerun_benchmark_req = 1` in SoftConsole's **Expressions** view and click **Resume** to re-run the benchmark live without resetting the target.

---

## 2. 12-Suite CPU Architectural Self-Test (`g_selftest_report`)

| Mask Bit | Suite | Verified Hardware & ISA Features |
| :---: | :--- | :--- |
| `0x001` | **CSRs, Identity & `Zihpm`** | `misa` (`RV32IMC`), `marchid == 0x14`, `mhartid == 0`, all 6 CSR ops on `mscratch`, `mcountinhibit`, and `mhpmcounter3` retired compressed & taken-branch counting |
| `0x002` | **RV32I ALU & Barrel Shifts** | `ADD`/`SUB` wraparound, signed/unsigned `SLT*` boundary edges, `LUI`/`AUIPC`, and all `0..31` shift amounts for `SLL`/`SRL`/`SRA` |
| `0x004` | **Control Flow & `JALR`** | Forward/backward taken & not-taken `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU` + `JALR` LSB clearing |
| `0x008` | **Pipeline Hazards & Forwarding** | `EX->EX` / `WB->EX` RAW chains, `LW->ADD` / `LW->MUL` load-use stalls (`CV32E40X_HPM_LD_STALL`), `LW->JALR`, `MUL->ALU`, `DIV->ALU`, `CSRW->CSRR` |
| `0x010` | **AXI4 LSU & Misaligned Splits** | All 4 `WSTRB` byte/halfword lanes + hardware misaligned `LH`/`LHU`/`LW`/`SH`/`SW` at `+1`, `+2`, `+3` word-straddling offsets |
| `0x020` | **`Zifencei` Dynamic Code** | Writes machine code to LSRAM via `M_AXI_DATA`, executes `fence.i`, runs from LSRAM via `M_AXI_INSTR`, patches in-place, and re-verifies |
| `0x040` | **RV32C Quadrants & `+2` Fetch** | `C0`/`C1`/`C2` 16-bit compressed instructions interleaved with `+2`-aligned word-straddling 32-bit instructions |
| `0x080` | **RV32M Multiplier Torture (`2,048` ops)** | `16×16` 17/18-bit `MACC_PA` sign/carry corners + `256` Xorshift32 pairs across `MUL`/`MULH`/`MULHSU`/`MULHU` vs. `-O0` bit-serial reference |
| `0x100` | **RV32M Divider Torture (`2,048` ops)** | `div-by-0`, `INT32_MIN / -1`, all 32 CLZ shift distances (`0..31`), and `224` random pairs across `DIV`/`DIVU`/`REM`/`REMU` + `q*d + r == n` |
| `0x200` | **Synchronous Exceptions** | Vectored `ECALL` (`mcause=11`), 32-bit illegal opcode & CSR (`mcause=2`, `mepc+4`), and 16-bit `c.illegal` (`0x0000`, `mcause=2`, `mepc+2`) |
| `0x400` | **CLINT IRQ Priority & `mtvec` Modes** | Periodic `SysTick`, simultaneous `MSIP` + `MTIP` priority (`MSI > MTI`, `0x37`), and runtime switch between Direct (`MODE=0`) & Vectored (`MODE=1`) `mtvec` |
| `0x800` | **CLINT Prescaler, `time` CSR & `WFI`** | Dynamic `MTIME_PRESCALER` scaling (`10` vs `100`) and both `WFI` wakeup modes (`MIE=0` fall-through & `MIE=1` vector-to-ISR) |

---

## 3. AXI4-to-APB3 & 16-Fast-IRQ + Timely-LSRAM Suites (`g_fabric_test_report`)

1. **Suite A — AXI4-to-APB3 Bridge & Dual-Port `RAM1K20` LSRAM (`apb_suite_passed == 1`):**
   - Verifies peripheral `ID_VERSION == 0xFAB14058` at `0x7700_0000` (`CoreAPB3` Slot 7).
   - Executes `68` walking-1/0 and alternating control-register R/W patterns (`SCRATCH0`, `SCRATCH1`, hardware `SCRATCH_XOR`) concurrently with main AXI4 LSRAM (`0x8000_0000`) instruction fetch and stack traffic.
   - Verifies clean non-blocking readback on unpopulated `CoreAPB3` Slot 8 (`0x7800_0000`).
   - Sweeps all `256` 32-bit words (`1 KB`) of the Dual-Port `RAM1K20` LSRAM (`0x7700_0400..0x7700_07FC`) with 1-wait-state `PREADY` handshaking and checks `APB_STATS`.
2. **Suite B — All 16 Fast Fabric IRQs + `MEIP` + Autonomous Timer-to-LSRAM Producer (`irq_lsram_suite_passed == 1`):**
   - Triggers and clears every line individually (`Fast_IRQ0..15` on `irq_i[16..31]` + `MEIP` on `irq_i[11]`), confirming `individual_irq_hit_mask == 0x0001FFFF` and exact `mcause` codes (`mcause_verified_mask == 0x0001FFFF`).
   - Asserts all 17 lines simultaneously while `mstatus.MIE == 0`, checks `CSR mip`, then enables `MIE` and verifies CV32E40X's fixed hardware priority order: **`Fast_IRQ15` (`31`) -> `Fast_IRQ14` (`30`) -> ... -> `Fast_IRQ0` (`16`) -> `MEIP` (`11`)** (`prio_service_order = {15, 14, ..., 0, 16}`).
   - Runs the hardware periodic timer (`4,000`-cycle period) + autonomous Port-B `RAM1K20` frame producer with 16-IRQ round-robin rotation across `32` consecutive `WFI` wakeups, reading back and validating every 4-word frame (`0xF00D0000 | seq`, exact `4,000`-cycle timestamp delta, LFSR payload, and XOR integrity tag) inside the Fast IRQ ISRs (`timer_frames_verified == 32`, `timer_frame_errors == 0`).

---

## 4. 6-Kernel Cross-Family Benchmark (`g_benchmark_report`)

Auto-detects **`108 MHz` Fast `4x MACC_PA`** vs. **`78 MHz` Behavioral** hardware from `MUL` latency + `MTIME` 1:1 cycle calibration:

| Kernel | Workload | Hardware Subsystem Exercised |
| :--- | :--- | :--- |
| `k1_alu_ctrl` | Linked-list search, FSM parser & insertion sort | Pure RV32IC integer pipeline & branch predictor (`0` `MUL`/`DIV`) |
| `k2_int32_matmul` | `8×8` 32-bit integer matrix multiply (`32,768` MACs) | `MUL` throughput (`4x MACC_PA` @ `108 MHz` vs. 1-cycle Behavioral @ `78 MHz`) |
| `k3_dsp_q31_fir` | `32`-tap Q1.31 fractional DSP FIR filter (`32,768` MACs) | `MULH` upper-word DSP throughput (`4x MACC_PA` vs. 4-cycle iterative Behavioral) |
| `k4_div_radix_gcd` | Euclidean GCD & base-10 radix conversion (`~4,500` ops) | Pipelined `DIVU`/`REMU`/`REM` + ALU CLZ/barrel-shifter loop |
| `k5_axi_mem_crc` | Sequential 32-bit LSRAM Read, Write, Copy & CRC-32 | `OBI -> AXI4 -> CoreAXI4Interconnect -> PF_SRAM_AHBL_AXI` MB/s bandwidth |
| `k6_irq_latency` | `64` vectored CLINT `MSIP` traps | End-to-end interrupt entry, context save/restore & `mret` round-trip latency |

### Verified MPF300 Splash Kit Hardware Baseline (`CPU_SYS_SPLASH_OPTIMIZED` @ `108 MHz`)
- `g_selftest_report`: **`0xC0FFEE00`** (`12/12` passed, `0x0FFF`)
- `g_fabric_test_report`: **`0xFAB10000`** (`2/2` passed, `66` fabric IRQs served, `32/32` timely `RAM1K20` frames, `0` errors)
- `g_benchmark_report`: **`0xBE4C0000`** (`family_perf_score = 842`, `arch_score_per_mhz = 78`, `combined_checksum = 0x64D4D6B9`)
