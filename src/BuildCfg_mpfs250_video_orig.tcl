# ==============================================================================
# Microchip Libero SoC Automation Framework (v2.6)
# Target      : PolarFire SoC Video Kit — Original Behavioral M-Extension Flavour
# Top Module  : CPU_SYS_ORIG (148.5 MHz Diff XCVR AF29/AF30 -> 78 MHz Fabric Clock)
# Device      : PolarFireSoC MPFS250TS-1FCG1152I @ 1.05V (requires Gold/Platinum license)
# Usage       : .\build.bat cfg:BuildCfg_mpfs250_video_orig
# ==============================================================================

logging {
    debug            0
    logfile          "./BuildLog.txt"
    debug_to_console 0
    trace_procs      1
}

environment {
    persist_os 1
    vars {
        {name "SOC_SRC_ROOT"   value "../src"}
        {name "EXT_REPOS_ROOT" value "../ext_repos"}
    }
}

project {
    name            "cv32e40x_mpfs250_video_orig"
    top_level       "CPU_SYS_ORIG"
    only_active_top 0
    recursive_tops  {}
    vault_location  ""
    version_tested  "2025.1"
}

device {
    family                  "PolarFireSoC"
    die                     "MPFS250TS"
    package                 "FCG1152"
    speed                   "-1"
    part_range              "IND"
    voltage                 "1.05"
    io_default_std          "LVCMOS 1.8V"
    pll_supply              ""
    vdd_ramp_time           ""
    restrict_location_pins  1
    reserve_migration_pins  1
    restrict_probe_pins     1
    restrict_spi_pins       0
    sys_ctrl_suspend_mode   0
}

constraints {
    mode      "link"
    derive    1
    io        { "io_mpfs250_video_kit.pdc" }
    floorplan {}
    fdc       {}
    ndc       {}
    timing    {
        {file "cv32e40x_jtag_cdc.sdc" tools {S P V}}
    }
}

soc {
    mss_cfg ""
    hss_tag ""
}

ext_repos {
    base_dir     "ext_repos"
    default_mode "submodule"
    repos {
        {
            name   "cv32e40x"
            url    "https://github.com/openhwfoundation/cv32e40x.git"
            ref    "master"
            commit "d952cd63bc1b4eb58cd893c28ef8283c781e345e"
            mode   "submodule"
            squash 1
        }
        {
            name   "platform"
            url    "https://github.com/Mi-V-Soft-RISC-V/platform.git"
            ref    "main"
            commit "4f72a3df85bd8456cab07cbcb6e6eed63f4950e9"
            mode   "submodule"
            squash 1
        }
    }
}

softconsole {
    enable      1
    install_dir ""
    run_stage   "post_flow"
    projects {
        {
            path      "cv32e40x-cpu-selftest"
            configs   {"cv32e40x-imc-debug" "cv32e40x-imc-release"}
            clean     1
            artifacts {}
        }
    }
}

tools {
    synthesize {
        synplify_options "set_option -hdl_define -set CV32E40X_ORIG_MULDIV"
    }

    placeroute {
        timing_driven    "true"
        repair_min_delay "true"
    }
}

flow {
    commands {
        SYNTHESIZE
        PLACEROUTE
        VERIFYTIMING
        GENERATEPROGRAMMINGDATA
        GENERATEPROGRAMMINGFILE
    }
}
