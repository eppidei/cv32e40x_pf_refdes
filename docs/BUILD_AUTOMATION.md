# Build Automation & Git Workflow

[Back to Main ReadMe](../ReadMe.md)

---

## 1. Turnkey CLI Build Commands

`build.bat` (Windows) and `build.sh` (Linux) auto-detect **Libero SoC** (matching `project.version_tested` in the selected `BuildCfg`) and **SoftConsole**, sync `ext_repos/` if missing, execute the Libero FPGA flow, and compile SoftConsole firmware headlessly:

```powershell
# Full FPGA + SoftConsole build using default src/BuildCfg.tcl (MPF300 Splash Kit, 108 MHz)
.\build.bat

# Build using a specific board / M-extension BuildCfg file in src/
.\build.bat cfg:BuildCfg_mpf300_splash_orig
.\build.bat cfg:BuildCfg_mpf300_video
.\build.bat cfg:BuildCfg_mpf300_video_orig
.\build.bat cfg:BuildCfg_mpfs250_video
.\build.bat cfg:BuildCfg_mpfs250_video_orig

# Create Libero project (with board *_OPTIMIZED & *_ORIG CPU_SYS* SmartDesigns loaded) + build SoftConsole only
.\build.bat SKIP_BUILD SKIP_PROG

# Headless SoftConsole firmware rebuild only
.\build.bat ONLY_SC
```

> **Optional environment overrides:** Set `LIBERO_EXE` (or `LIBERO_BIN`) and `SC_INSTALL_DIR` if your tools are installed in custom directories.

---

## 2. CLI Arguments & Partial-Flow Flags

| Argument / Flag | Description |
| :--- | :--- |
| `cfg:<BuildCfgName>` | Selects an alternate `BuildCfg` file in `src/` (with or without `.tcl`; aliases `config:` and `buildcfg:`). Defaults to `src/BuildCfg.tcl`. |
| `top:<ModuleName>` | Overrides `project.top_level` for the active run (e.g. `top:CPU_SYS_SPLASH_ORIG`). |
| `SKIP_PRJ` | Skips `new_project` and hierarchy creation—runs synthesis/P&R/prog on the existing `build/*.prjx`. |
| `SKIP_BUILD` | Skips `SYNTHESIZE`, `PLACEROUTE`, and `VERIFYTIMING`. |
| `SKIP_PROG` | Skips `GENERATEPROGRAMMINGDATA` and `GENERATEPROGRAMMINGFILE`. |
| `ONLY_SC` | Skips all Libero FPGA project/build/prog stages and runs headless SoftConsole compilation only. |
| `SKIP_SC` | Runs the Libero FPGA flow without running headless SoftConsole compilation. |
| `SKIP_EXT_REPOS` | Skips `ext_repos` git check/sync (useful for offline runs once `ext_repos/` is populated). |
| `UPDATE_EXT_REPOS` | Syncs `ext_repos/` submodules to the `commit` / `ref` configured in `BuildCfg`. |

---

## 3. Inspecting & Switching `CPU_SYS*` SmartDesigns in Libero GUI

Because Libero SoC locks the target FPGA die/package per `.prjx` project, `project.recursive_tops` in each `src/BuildCfg*.tcl` loads **only the two `*_OPTIMIZED` and `*_ORIG` SmartDesign variants belonging to the selected board** while deduplicating shared RTL and IP cores:
- **MPF300 Splash Kit** (`BuildCfg.tcl`, `BuildCfg_mpf300_splash*.tcl`): `CPU_SYS_SPLASH_OPTIMIZED` (`108 MHz`) & `CPU_SYS_SPLASH_ORIG` (`78 MHz`)
- **MPF300 Video Kit** (`BuildCfg_mpf300_video*.tcl`): `CPU_SYS_VIDEO_OPTIMIZED` (`108 MHz`) & `CPU_SYS_VIDEO_ORIG` (`78 MHz`)
- **MPFS250 SoC Video Kit** (`BuildCfg_mpfs250_video*.tcl`): `CPU_SYS_OPTIMIZED` (`108 MHz`) & `CPU_SYS_ORIG` (`78 MHz`)

1. Open `build/<project_name>.prjx` in **Libero SoC 2025.1**.
2. In **Design Hierarchy**, double-click either `CPU_SYS*_OPTIMIZED` or `CPU_SYS*_ORIG` to inspect or compare its `PF_CCC_*` PLL clocking, reset/Init Monitor wiring, CPU parameters, or AXI4/APB3 peripherals, and edit canvases in-place.
3. To switch between `*_OPTIMIZED` (`108 MHz` Fast `4x MACC_PA`) and `*_ORIG` (`78 MHz` behavioral M-extension) inside the open GUI project:
   - Right-click the desired `CPU_SYS*` SmartDesign -> **Set As Root**, then run **Manage Constraints -> Derive Constraints**.
   - For `*_ORIG` behavioral M-extension tops, add `set_option -hdl_define -set CV32E40X_ORIG_MULDIV` under **Synthesize -> Configure Options -> Additional options for Synplify Pro** (clear it for `*_OPTIMIZED` tops).
4. To target a different evaluation board (different FPGA die/package), run `.\build.bat cfg:BuildCfg_<board>` from the CLI. Because HDL sources and constraints are **linked** (`create_links` and `constraints.mode "link"`), any edits to `src/hdl/*` or `src/constraints/*` are immediately reflected in `git diff`; if you modify a SmartDesign canvas or IP core, export its Tcl description into `src/components/`.

---

## 4. Pinned External Submodules (`ext_repos/`) & `scripts/` Subtree Maintenance

External third-party dependencies are managed as **Git submodules** (`mode "submodule"`) pinned to exact hardware-verified 40-character commit SHAs in `src/BuildCfg*.tcl`:

- **OpenHW CV32E40X (`ext_repos/cv32e40x`):** `https://github.com/openhwfoundation/cv32e40x.git` @ `d952cd63bc1b4eb58cd893c28ef8283c781e345e`
- **Platform HAL/Drivers (`ext_repos/platform`):** `https://github.com/Mi-V-Soft-RISC-V/platform.git` @ `4f72a3df85bd8456cab07cbcb6e6eed63f4950e9`

### Automatic Clone & Version Updating
- **Fresh Clone:** Even if you clone without `--recurse-submodules`, running `.\build.bat` automatically initializes and checks out both submodules at their exact verified commits.
- **Switching to Another Specific Commit or Tag:** Update the `commit` SHA (or tag) in `src/BuildCfg*.tcl` and run `.\build.bat`. `SyncExtRepos` automatically detects that `ext_repos/<name>` differs from `BuildCfg`, fetches, checks out the new commit, and stages the updated submodule gitlink (`git add ext_repos/<name>`) ready to commit.
- **Advancing to Latest Upstream Branch Tip:** Set `commit ""` (leaving `ref "master"` / `"main"`) in `src/BuildCfg*.tcl` and run:
  ```powershell
  .\build.bat UPDATE_EXT_REPOS SKIP_BUILD SKIP_PROG
  ```
  `SyncExtRepos` will pull the latest upstream commit on `ref`, stage the updated submodule pointer, and print the new 40-character SHA in the build log so you can re-pin `commit "<new_sha>"` after verification.

### `scripts/` (`LiberoScript`) Subtree Maintenance

```powershell
# Recreate empty git-ignored workspace folders after a fresh clone
C:\prj_new\LiberoManifest\LiberoManifest.bat --tree

# Pull latest LiberoScript updates into scripts/
git subtree pull --prefix scripts C:/prj_new/LiberoScript main --squash

# Push local scripts/ improvements back to LiberoScript
git subtree push --prefix scripts C:/prj_new/LiberoScript main
```
