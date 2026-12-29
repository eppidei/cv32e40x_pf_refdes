# cv32e40x_pf_refdes

1. Populate `src/` (HDL in `src/hdl/`, constraints in `src/constraints/`, SoftConsole projects in `src/softconsole/`, and `*_recursive.tcl` in `src/`).
2. Edit `src/BuildCfg.tcl` (set `project.name`, `device`, `constraints`, `ext_repos`, and `softconsole`).
3. Build everything headlessly (no GUI required): `build.bat` (Windows) or `./build.sh` (Linux).
4. Or run `scripts/LiberoProject.tcl` inside Libero SoC.
5. Recreate empty folders after clone: `LiberoManifest.bat --tree`
6. Update scripts: `git subtree pull --prefix scripts C:/prj_new/LiberoScript main --squash`
7. Push scripts:   `git subtree push --prefix scripts C:/prj_new/LiberoScript main`
