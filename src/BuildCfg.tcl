# ==============================================================================
# Microchip Libero SoC Automation Framework (v2.6)
# Project     : OpenHW CV32E40X PolarFire MPF300 Splash Kit Reference Design
# File        : src/BuildCfg.tcl
#
# SYNTAX RULES:
#   1. Place '#' comments on their own line (do NOT place inline '#' comments
#      at the end of a key/value line).
#   2. Always use forward slashes '/' in paths inside quotes (e.g. "C:/MyPath").
#   3. Leave optional scalar fields as "" and optional list fields as {}.
#   4. Fields marked [MANDATORY] must keep a valid non-empty value.
# ==============================================================================

# ------------------------------------------------------------------------------
# LOGGING & DIAGNOSTICS
# ------------------------------------------------------------------------------
logging {
    debug            0
    logfile          "./BuildLog.txt"
    debug_to_console 0
    trace_procs      1
}

# ------------------------------------------------------------------------------
# PORTABLE OS ENVIRONMENT VARIABLES
# ------------------------------------------------------------------------------
environment {
    persist_os 1
    vars {
        {name "SOC_SRC_ROOT"   value "../src"}
        {name "EXT_REPOS_ROOT" value "../ext_repos"}
    }
}

# ------------------------------------------------------------------------------
# PROJECT IDENTIFICATION & VERSION CHECK
# ------------------------------------------------------------------------------
project {
    name           "cv32e40x_mpf300_splash"
    top_level      "CPU_SYS_SPLASH"
    vault_location ""
    version_tested "2025.1"
}

# ------------------------------------------------------------------------------
# TARGET FPGA / SOC DEVICE SETTINGS (MPF300 Splash Kit @ 1.05V, 108 MHz)
# ------------------------------------------------------------------------------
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

# ------------------------------------------------------------------------------
# DESIGN CONSTRAINTS (LINKED IN-PLACE FROM src/constraints)
# ------------------------------------------------------------------------------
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

# ------------------------------------------------------------------------------
# POLARFIRE SOC (MSS & HSS GIT SUBTREE - NOT USED ON MPF300)
# ------------------------------------------------------------------------------
soc {
    mss_cfg ""
    hss_tag ""
}

# ------------------------------------------------------------------------------
# EXTERNAL GIT REPOSITORIES (FETCHED INTO ../ext_repos/<name>, SUBTREE DEFAULT)
# ------------------------------------------------------------------------------
ext_repos {
    base_dir     "ext_repos"
    default_mode "subtree"
    repos {
        {
            name   "cv32e40x"
            url    "https://github.com/openhwfoundation/cv32e40x.git"
            ref    "master"
            mode   "subtree"
            squash 1
        }
        {
            name   "platform"
            url    "https://github.com/Mi-V-Soft-RISC-V/platform.git"
            ref    "main"
            mode   "subtree"
            squash 1
        }
    }
}

# ------------------------------------------------------------------------------
# HEADLESS SOFTCONSOLE (ECLIPSE CDT) FIRMWARE BUILD
# ------------------------------------------------------------------------------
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

# ------------------------------------------------------------------------------
# EDA TOOL PARAMETER OVERRIDES
# ------------------------------------------------------------------------------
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

# ------------------------------------------------------------------------------
# BUILD FLOW EXECUTION & CUSTOM TCL USER HOOKS
# ------------------------------------------------------------------------------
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
