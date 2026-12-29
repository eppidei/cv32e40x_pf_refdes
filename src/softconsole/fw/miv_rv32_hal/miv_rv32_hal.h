/*******************************************************************************
 * @file miv_rv32_hal.h
 * @brief Compatibility forwarding header for Microchip's ext_repos/platform.
 *
 * Placing -I <repo_root>/src/softconsole/fw BEFORE -I <repo_root>/ext_repos/platform
 * lets ext_repos/platform/hal/hal_irq.c and existing Microchip Mi-V bare-metal
 * examples (#include "miv_rv32_hal/miv_rv32_hal.h") compile seamlessly against
 * cv32e40x_hal without modifying a single file in ext_repos/platform!
 ******************************************************************************/
#ifndef MIV_RV32_HAL_COMPAT_SHIM_H
#define MIV_RV32_HAL_COMPAT_SHIM_H

#include "cv32e40x_hal/cv32e40x_hal.h"

#endif /* MIV_RV32_HAL_COMPAT_SHIM_H */
