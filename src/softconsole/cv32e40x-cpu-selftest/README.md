# CV32E40X PolarFire & PolarFire SoC Comprehensive CPU Self-Test & Benchmark (`cv32e40x-cpu-selftest`)

Microchip **SoftConsole v2022.2** bare-metal verification and cross-family benchmarking suite modeled after `miv-rv32-bare-metal-examples`, designed to validate **OpenHW CV32E40X** and evaluate CPU/DSP/AXI4/IRQ performance across all **3 boards × 2 M-extension flavours** (`108 MHz` PolarFire `4x MACC_PA` Fast M-extension vs. `78 MHz` Original Behavioral M-extension) with **zero external peripherals required** (CPU + 32 KB AXI4 LSRAM + built-in CLINT + CoreJTAGDebug at up to `30 MHz` `TCK`).

---

## 1. Supported Hardware Targets & Flavours

| Target Board | Libero Project | Board Clock Source | Fast `4x MACC_PA` Root (`108 MHz`) | Original Behavioral Root (`78 MHz`) |
| :--- | :--- | :--- | :--- | :--- |
| **MPF300 Splash Kit** (`MPF300T-1FCG484E`, `1.05V`) | `mpf300/cv32e40x_mpf300.prjx` | `50 MHz` (`H7` `REF_CLK_0`) | `CPU_SYS_SPLASH` (`select_mpf_splash_kit.tcl`) | `CPU_SYS_SPLASH_ORIG` (`select_mpf_splash_kit_orig.tcl`) |
| **MPF300 Video Kit** (`MPF300T-1FCG1152E`, `1.05V`) | `mpf300/cv32e40x_mpf300.prjx` | `27 MHz` (`AH24` `CLK_IN`) | `CPU_SYS_VIDEO` (`select_mpf_video_kit.tcl`) | `CPU_SYS_VIDEO_ORIG` (`select_mpf_video_kit_orig.tcl`) |
| **MPFS250 SoC Video Kit** (`MPFS250TS-1FCG1152I`, `1.05V`) | `cv32e40x_pf.prjx` | `148.5 MHz` (`AF29`/`AF30` Diff XCVR) | `CPU_SYS` (`select_mpfs250_video_kit.tcl`) | `CPU_SYS_ORIG` (`select_mpfs250_video_kit_orig.tcl`) |

---

## 2. Importing into a Fresh SoftConsole Workspace (Without Copying Files)

This project uses `PROJECT_LOC`-relative Eclipse linked folders (`src/fw` → `../fw` and `src/platform` → `../../../ext_repos/platform`), so **no HAL or driver files are duplicated**:

1. Launch **Microchip SoftConsole v2022.2** and choose any new or existing Workspace folder (or run `.\build.bat ONLY_SC` from the repository root for a turnkey headless build).
2. Select **File → Import… → General → Existing Projects into Workspace** → **Next**.
3. Set **Select root directory** to `<repo_root>\src\softconsole\cv32e40x-cpu-selftest`.
4. Keep **"Copy projects into workspace" UNCHECKED** and click **Finish**.
5. Click **Project → Build Project** (Hammer icon):
   - **`cv32e40x-imc-debug`** *(default)*: `-march=rv32imc -mabi=ilp32 -O0 -g3` (benchmark kernels in `cv32e40x_benchmark.c` remain compiled with `-O2` so benchmark numbers are always register-allocated and authentic even during Debug sessions!).
   - **`cv32e40x-imc-release`**: `-march=rv32imc -mabi=ilp32 -Os -DNDEBUG`, generates `.elf`, `.hex`, and `.lst`.

---

## 3. Comprehensive 12-Suite CPU Architectural Self-Test (`g_selftest_report` / `0x8000_7F00`)

| Bit | Suite | Hardware & ISA Features Verified |
| :-: | :--- | :--- |
| `0x001` | **CSRs, Identity & `Zihpm`** | `misa` (`RV32IMC`), `marchid == 0x14`, `mhartid == 0`, `mtvec`, all 6 CSR ops (`csrrw`/`s`/`c`/`wi`/`si`/`ci`) on `mscratch`, `mcountinhibit` counter freeze/unfreeze, and `mhpmevent3`/`mhpmcounter3` counting retired compressed instructions (`8`) & taken branches (`6`) |
| `0x002` | **RV32I ALU & 0..31 Barrel Shifts** | `ADD`/`SUB` wraparound, signed/unsigned `SLT`/`SLTU`/`SLTI`/`SLTIU` across `INT32_MIN`/`INT32_MAX`/`-1`/`0`, `LUI`/`AUIPC`, and all 32 shift amounts (`0..31` + `shamt & 0x1F` masking) for `SLL`, `SRL`, and `SRA` |
| `0x004` | **Control Flow, 6 Branches & `JALR`** | Forward & backward taken/not-taken `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU` across sign boundaries + `JALR` odd-target LSB masking (`(target \| 1) & ~1`) |
| `0x008` | **Pipeline Hazards & Forwarding** | Back-to-back `EX->EX` & `WB->EX` RAW chains, `LW->ADD`/`LW->MUL` load-use stalls (verified via `CV32E40X_HPM_LD_STALL >= 3`), `LW->JALR` register stall, `MUL->ALU`, `DIV->ALU`, and `CSRW->CSRR` hazards |
| `0x010` | **AXI4 LSU & Misaligned Splits** | All 4 `WSTRB` byte/halfword lanes + **hardware misaligned `LH`/`LHU`/`LW`/`SH`/`SW`** at `+1`, `+2`, `+3` word-straddling offsets in `PF_SRAM_AHBL_AXI_C0` (`12` unaligned ops, zero alignment traps) |
| `0x020` | **`Zifencei` Dynamic Code & `FENCE.I`** | Emits RV32I machine instructions to LSRAM via `M_AXI_DATA`, synchronizes via `fence.i`, executes from LSRAM via `M_AXI_INSTR`, patches code in-place, `fence.i` again, and verifies updated execution |
| `0x040` | **RV32C All Quadrants & `+2` Fetch** | Exercises `C0`/`C1`/`C2` compressed instructions (`c.lw`, `c.sw`, `c.li`, `c.lui`, `c.addi`, `c.slli`, `c.srli`, `c.srai` sign-fill, `c.andi`, `c.sub`, `c.xor`, `c.or`, `c.and`, `c.mv`, `c.add`, `c.j`, `c.beqz`, `c.bnez`, `c.jr`, `c.jalr`) mixed with `+2`-aligned word-straddling 32-bit fetches |
| `0x080` | **RV32M Multiplier Torture (`2,048` ops)** | `16×16` 17/18-bit `MACC_PA` boundary matrix + `256` Xorshift32 pseudo-random pairs across `MUL`, `MULH`, `MULHSU`, `MULHU` vs. `-O0`-locked RV32I bit-serial reference + auto-detects `MACC_PA` vs. Behavioral hardware |
| `0x100` | **RV32M Divider Torture (`2,048` ops)** | `16×16` corner matrix (`div-by-0`, `INT32_MIN / -1`), all 32 CLZ leading-zero shift distances (`0..31`), and `224` pseudo-random pairs across `DIV`, `DIVU`, `REM`, `REMU` vs. `-O0`-locked RV32I reference + `q*d + r == n` |
| `0x200` | **Exceptions (`ECALL` + 16b/32b `ILLEGAL`)** | Vectored slot-0 `ECALL` (`mcause=11` + register context check), 32-bit unimplemented `custom-0` (`0x0000000B`, `mcause=2`, `mepc+4`), 32-bit unimplemented CSR `0xFFF` (`mcause=2`, `mepc+4`), and 16-bit compressed `c.illegal` (`0x0000`, `mcause=2`, `mepc+2`) |
| `0x400` | **IRQ Priority (`MSI>MTI`) & `mtvec` Modes** | `HAL_disable_interrupts`/`HAL_restore_interrupts`, periodic CLINT `SysTick`, simultaneous pending `MSIP` + `MTIP` priority verification (`irq_priority_order == 0x37`: slot-3 `MSI` serviced before slot-7 `MTI`), and runtime switch to **Direct Mode (`mtvec.MODE=0`)** & back to **Vectored Mode (`mtvec.MODE=1`)** |
| `0x800` | **CLINT Prescaler, `time` CSR & `WFI` Sleep** | Dynamic `MTIME_PRESCALER` scaling (`10` vs `100`), `timeh:time` CSR vs `MTIME`, and **both `WFI` sleep/wakeup modes** (`mstatus.MIE=0` resume-at-PC+4 and `mstatus.MIE=1` wake-into-`SysTick_Handler`) |

---

## 3b. Step-by-Step AXI4-to-APB3 Bridge & 16-Fast-IRQ + Timely-LSRAM Suites (`g_fabric_test_report`)

Mapped at **`0x7700_0000`** (`CoreAPB3` Slot 7 via `COREAXI4INTERCONNECT_C0` Target 1 `0x7000_0000..0x7FFF_FFFF` → `cv32e40x_axi4_to_apb3` → `COREAPB3_C0` → `cv32e40x_fab_irq_lsram_periph`):

- **Step-by-Step Suite A (`CV32E40X_run_apb_bridge_suite`, `apb_suite_passed == 1`):**
  - Verifies `ID_VERSION == 0xFAB14058` over `AXI4 → APB3 → CoreAPB3 Slot 7`.
  - Runs `68` walking-1/0 and alternating control-register R/W patterns across `SCRATCH0`, `SCRATCH1`, and hardware `SCRATCH_XOR = (~SCRATCH0) ^ SCRATCH1` while concurrently reading/writing stack variables and fetching code from main AXI4 LSRAM (`0x8000_0000`).
  - Exercises unpopulated `CoreAPB3` Slot 8 (`0x7800_0000`) to confirm clean non-blocking `0x00000000` tie-off completion.
  - Performs a full `1 KB` (`256 × 32-bit`) write + 1-wait-state `PREADY` readback sweep across the peripheral's Dual-Port PolarFire `RAM1K20` fabric LSRAM (`0x7700_0400..0x7700_07FC`) and checks hardware `APB_STATS` transaction counters.
- **Step-by-Step Suite B (`CV32E40X_run_fabric_16irq_lsram_suite`, `irq_lsram_suite_passed == 1`):**
  - Stimulates **all 16 CV32E40X Fast Fabric Interrupts (`irq_i[16..31]` → `Fast_IRQ0..15_IRQHandler`) + `External_IRQHandler` (`irq_i[11]`)** individually (`individual_irq_hit_mask == 0x0001FFFF`), clearing each pending bit over APB3 (`IRQ_CLEAR`).
  - Asserts all 17 fabric interrupts simultaneously (`0x0001FFFF`) while `mstatus.MIE == 0`, verifies all 17 bits appear in `CSR mip`, then enables `mstatus.MIE` and verifies CV32E40X services them in exact hardware priority order: **`Fast_IRQ15` (`irq[31]`) → `Fast_IRQ14` → … → `Fast_IRQ0` (`irq[16]`) → `External_IRQ` (`irq[11]`)** (`prio_first4_order == 0x0F0E0D0C`, `prio_last4_order == 0x02010010`).
  - Enables the **hardware periodic timer + autonomous `RAM1K20` frame producer** with 16-IRQ round-robin rotation (`rotate_irq_en = 1`) across **32 consecutive timer interrupts** (`wfi` wakeup on each tick), reading back and validating every 4-word frame (`0xF00D0000 | seq`, monotonic `PCLK` cycle timestamp, Galois LFSR payload, and hardware XOR tag) inside the Fast IRQ ISRs (`timer_frames_verified == 32`, `timer_rotating_irq_mask == 0x0000FFFF`, `timer_frame_errors == 0`).

---

## 4. Cross-Family CPU & AXI4 Memory Benchmark (`g_benchmark_report` / `0x8000_7E00`)

`CV32E40X_run_benchmark()` **auto-detects** whether the running FPGA bitstream is **Fast `4x MACC_PA` (`108 MHz`)** or **Original Behavioral (`78 MHz`)** from hardware `MUL` latency, cross-checks `mcycle` 1:1 against external CLINT `MTIME` (`MTIME_PRESCALER = 1`), verifies every kernel's checksum (`combined_checksum` is bit-identical across all 6 FPGA builds), and reports:

- **Headline Cross-Family Scores:**
  - `family_perf_score`: Wall-clock CPU performance score combining IPC × `Fmax` (`108 MHz` vs `78 MHz`) — **primary metric for comparing hardware builds across the project family**.
  - `arch_score_per_mhz`: Clock-normalized efficiency score (`10^9 / total_cycles`) — isolates pure cycle/IPC differences independent of clock frequency.
  - `overall_ipc_x1000`, `overall_cpi_x1000`, `total_cycles`, `total_instret`, `total_elapsed_us`.
- **6 Individual Kernel Breakdowns (`cycles`, `instret`, `ipc_x1000`, `elapsed_us`, `kops_per_sec`, `ops_per_mhz`, `checksum`):**
  1. `k1_alu_ctrl`: CoreMark-style pure RV32IC integer linked-list traversal, token-parser FSM, and insertion sort (`0` `MUL`/`DIV` ops — highlights pure `+38.5%` `108 MHz` vs `78 MHz` clock scaling).
  2. `k2_int32_matmul`: `8×8` 32-bit integer matrix multiply (`32,768` `MUL` MACs — compares 4-cycle `MACC_PA` @ `108 MHz` vs 1-cycle Behavioral `MUL` @ `78 MHz`).
  3. `k3_dsp_q31_fir`: `32`-tap Q1.31 fractional DSP FIR filter (`32,768` `MULH` MACs — highlights `4x MACC_PA` DSP throughput advantage).
  4. `k4_div_radix_gcd`: Euclidean GCD & base-10 radix conversion (`~4,500` `DIVU`/`REMU`/`REM` ops — compares pipelined `PF_FAST_ARCH` divider @ `108 MHz` vs Behavioral @ `78 MHz`).
  5. `k5_axi_mem_crc`: AXI4 LSRAM sequential 32-bit Read, Write, Block Copy & byte-stream IEEE CRC-32 (`axi_read_mbps`, `axi_write_mbps`, `axi_copy_mbps`, `axi_read_cyc_per_word_x100`, `axi_write_cyc_per_word_x100`).
  6. `k6_irq_latency`: Vectored CLINT `MSIP` interrupt latency (`irq_entry_cycles`, `irq_exit_cycles`, `irq_roundtrip_cycles`, `irq_roundtrip_ns`, verified via `mhpmcounter3 == 64`).

---

## 5. Running & Comparing Builds in SoftConsole

1. Launch **Run → Debug Configurations… → GDB OpenOCD Debugging → `cv32e40x-cpu-selftest hw debug`**.
2. At `main()`, click **Resume (F8)**, wait < 1 second (~40 ms total runtime), and click **Suspend (Pause)**.
3. Inspect **`g_selftest_report`** and **`g_benchmark_report`** in the **Expressions** view:
   - `g_selftest_report.magic_status` == **`0xC0FFEE00`**, `overall_passed` == **`1`**, `passed_mask` == **`0x0FFF`**
   - `g_benchmark_report.magic_status` == **`0xBE4C0000`**, `benchmark_passed` == **`1`**
   - Compare `g_benchmark_report.family_perf_score`, `total_elapsed_us`, `k1..k6.kops_per_sec`, `axi_copy_mbps`, and `irq_roundtrip_ns` directly across `CPU_SYS_SPLASH` / `CPU_SYS_VIDEO` / `CPU_SYS` (`108 MHz`) vs. `*_ORIG` (`78 MHz`)!
   - *Tip:* Set `g_rerun_benchmark_req = 1` in the **Expressions** view and click **Resume** to trigger a fresh benchmark measurement at any time without resetting!
