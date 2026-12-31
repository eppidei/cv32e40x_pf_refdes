# ==============================================================================
# Libero SoC Build Configuration
# Target      : MPF300 Splash Kit — Fast 4x MACC_PA Flavour (DEFAULT BuildCfg)
# Top Module  : CPU_SYS_SPLASH_OPTIMIZED (50 MHz REF_CLK_0 H7 -> 108 MHz Fabric Clock)
# Device      : PolarFire MPF300T-1FCG484E @ 1.05V
# Usage       : .\build.bat
#
# SYNTAX RULES:
#   1. Place '#' comments on their own line (no inline '#' comments).
#   2. Always use forward slashes '/' in paths inside quotes.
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
    name            "cv32e40x_mpf300_splash"
    top_level       "CPU_SYS_SPLASH_OPTIMIZED"
    only_active_top 0
    recursive_tops  {"CPU_SYS_SPLASH_OPTIMIZED" "CPU_SYS_SPLASH_ORIG"}
    vault_location  ""
    version_tested  "2025.1"
}

device {
    family                  "PolarFire"
    die                     "MPF300T"
    package                 "FCG484"
    speed                   "-1"
    part_range              "EXT"
    voltage                 "1.05"
    io_default_std          "LVCMOS 1.8V"
    pll_supply              ""
    vdd_ramp_time           ""
    restrict_location_pins  1
    reserve_migration_pins  1
    restrict_probe_pins     0
    restrict_spi_pins       0
    sys_ctrl_suspend_mode   0
}

constraints {
    mode      "link"
    derive    1
    io        { "io_mpf300_splash_kit.pdc" }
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
        active_implementation      ""
        auto_compile_point         ""
        block_mode                 ""
        cdc_min_regs               ""
        cdc_report                 ""
        clock_async                ""
        clock_data                 ""
        clock_gate_enable          ""
        clock_gate_thresh_global   ""
        clock_gate_thresh_row      ""
        clock_global               ""
        gb_count                   ""
        gb_max_rclkint_insertion   ""
        min_fanout_rclkint         ""
        ram_opt_power              ""
        retiming                   ""
        rom_to_logic               ""
        seq_shift_to_uram          ""
        synplify_options           ""
        synplify_tcl_file          ""
    }

    placeroute {
        timing_driven    "true"
        power_driven     ""
        io_reg_combining ""
        gb_demotion      ""
        replication      ""
        effort_level     ""
        repair_min_delay "true"
    }

    verifytiming {
        constraints_coverage                 ""
        format                               ""
        max_expanded_paths_timing            ""
        max_expanded_paths_violation         ""
        max_parallel_paths_timing            ""
        max_parallel_paths_violation         ""
        max_paths_interactive_report         ""
        max_paths_timing                     ""
        max_paths_violation                  ""
        max_timing_fast_hv_lt                ""
        max_timing_multi_corner              ""
        max_timing_slow_lv_ht                ""
        max_timing_slow_lv_lt                ""
        max_timing_violations_fast_hv_lt     ""
        max_timing_violations_multi_corner   ""
        max_timing_violations_slow_lv_ht     ""
        max_timing_violations_slow_lv_lt     ""
        min_timing_fast_hv_lt                ""
        min_timing_multi_corner              ""
        min_timing_slow_lv_ht                ""
        min_timing_slow_lv_lt                ""
        min_timing_violations_fast_hv_lt     ""
        min_timing_violations_multi_corner   ""
        min_timing_violations_slow_lv_ht     ""
        min_timing_violations_slow_lv_lt     ""
        slack_threshold_violation            ""
        smart_interactive                    ""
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

    hooks {
        pre_synth       ""
        post_synth      ""
        post_placeroute ""
        post_prog_data  ""
        post_prog_file  ""
    }
}
