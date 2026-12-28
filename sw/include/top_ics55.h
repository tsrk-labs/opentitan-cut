// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// top_ics55 memory map and the registers of the ics55-specific blocks
// (doc/chip_overview.md). Upstream blocks: sw/include/autogen/*_regs.h.

#ifndef TOP_ICS55_H_
#define TOP_ICS55_H_

// ---- memory map -------------------------------------------------------------
#define TOP_RV_DM_MEM_BASE_ADDR         0x00010000u
#define TOP_ROM_BASE_ADDR               0x00040000u
#define TOP_ROM_SIZE_BYTES              0x2000u
#define TOP_SRAM_MAIN_BASE_ADDR         0x10000000u
#define TOP_SRAM_MAIN_SIZE_BYTES        0x8000u
#define TOP_PSRAM_BASE_ADDR             0x10008000u   // window start
#define TOP_PSRAM_END_ADDR              0x10800000u   // window end (exclusive)
#define TOP_TAGGED_BASE_ADDR            0x10000000u   // CHERIoT tagged window
#define TOP_TAGGED_END_ADDR             0x100FF000u
#define TOP_REVBM_BASE_ADDR             0x11000000u   // revocation bitmap window
#define TOP_REVBM_SIZE_BYTES            16320u
#define TOP_UART0_BASE_ADDR             0x40000000u
#define TOP_SPI_HOST0_BASE_ADDR         0x40300000u
#define TOP_SYSCTRL_BASE_ADDR           0x40460000u
#define TOP_PSRAM_CFG_BASE_ADDR         0x40470000u
#define TOP_TRNG_BASE_ADDR              0x40480000u
#define TOP_OTBN_BASE_ADDR              0x41130000u
#define TOP_CHERIOT_MEM_SYS_BASE_ADDR   0x411B0000u
#define TOP_RV_CORE_IBEX_CFG_BASE_ADDR  0x411F0000u
#define TOP_RV_DM_REGS_BASE_ADDR        0x41200000u
#define TOP_CLINT_BASE_ADDR             0x42000000u
#define TOP_RV_PLIC_BASE_ADDR           0x48000000u

// System clock assumed by the ROM (UART baud, delays). Overridable for the FPGA
// build (sw/Makefile FPGA_CLK_HZ).
#ifndef TOP_CLK_HZ
#define TOP_CLK_HZ                      50000000u
#endif

// Flash offset of the boot image header. 0 on silicon; the FPGA ROM uses 8 MiB
// (the Arty's configuration flash holds the bitstream at 0).
#ifndef TOP_FLASH_BOOT_OFFSET
#define TOP_FLASH_BOOT_OFFSET           0x0u
#endif

// ---- PLIC interrupt IDs ----------------------------------------------------------
#define TOP_IRQ_UART0_TX_WATERMARK      1
#define TOP_IRQ_UART0_TX_EMPTY          2
#define TOP_IRQ_UART0_RX_WATERMARK      3
#define TOP_IRQ_UART0_TX_DONE           4
#define TOP_IRQ_UART0_RX_OVERFLOW       5
#define TOP_IRQ_UART0_RX_FRAME_ERR      6
#define TOP_IRQ_UART0_RX_BREAK_ERR      7
#define TOP_IRQ_UART0_RX_TIMEOUT        8
#define TOP_IRQ_UART0_RX_PARITY_ERR     9
#define TOP_IRQ_SPI_HOST0_ERROR         10
#define TOP_IRQ_SPI_HOST0_SPI_EVENT     11
#define TOP_IRQ_OTBN_DONE               12
#define TOP_IRQ_CHERIOT_TBRE_DONE       13
#define TOP_IRQ_TRNG                    14

// ---- sysctrl (hw/ip_ics55/sysctrl) ------------------------------------------------
#define SYSCTRL_CHIP_ID_REG_OFFSET      0x00
#define SYSCTRL_SCRATCH_REG_OFFSET      0x04
#define SYSCTRL_BOOT_MODE_REG_OFFSET    0x08
#define SYSCTRL_ALERT_STATUS_REG_OFFSET 0x0c
#define SYSCTRL_ALERT_INTEG_REG_OFFSET  0x10
#define SYSCTRL_RESET_INFO_REG_OFFSET   0x14
#define SYSCTRL_CHIP_ID_VALUE           0x1C550001u

// ---- trng_edn (hw/ip_ics55/trng_edn) ----------------------------------------------
#define TRNG_STATUS_REG_OFFSET          0x00
#define TRNG_STATUS_DATA_VALID_BIT      0
#define TRNG_STATUS_HEALTH_FAIL_BIT     1
#define TRNG_STATUS_FIPS_BIT            2
#define TRNG_DATA_REG_OFFSET            0x04
#define TRNG_CTRL_REG_OFFSET            0x08

// ---- CLINT (hw/ip_ics55/clint_tlul) ---------------------------------------------
#define CLINT_MSIP_REG_OFFSET           0x0000
#define CLINT_MTIMECMP_LO_REG_OFFSET    0x4000
#define CLINT_MTIMECMP_HI_REG_OFFSET    0x4004
#define CLINT_MTIME_LO_REG_OFFSET       0xBFF8
#define CLINT_MTIME_HI_REG_OFFSET       0xBFFC

// ---- PSRAM controller (hw/vendor/ecos_psram, via psram_tlul cfg port) ------------
#define PSRAM_CTRL_REG_OFFSET           0x00
#define PSRAM_CMD_REG_OFFSET            0x04
#define PSRAM_CCMD_REG_OFFSET           0x08
#define PSRAM_WAIT_REG_OFFSET           0x0c
#define PSRAM_ADDR_REG_OFFSET           0x10
#define PSRAM_DATA_REG_OFFSET           0x14
#define PSRAM_RDAT_REG_OFFSET           0x18
#define PSRAM_STAT_REG_OFFSET           0x1c
#define PSRAM_CTRL_EN                   (1u << 0)
#define PSRAM_CTRL_CFLG                 (1u << 1)
#define PSRAM_CTRL_PSCR(div)            ((uint32_t)(div) << 2)    // 0:/4 1:/8 2:/16 3:/32
#define PSRAM_CTRL_RECY(n)              ((uint32_t)(n) << 4)
#define PSRAM_CTRL_TCSP(n)              ((uint32_t)(n) << 12)
#define PSRAM_CTRL_TCHD(n)              ((uint32_t)(n) << 14)
#define PSRAM_CTRL_DQSPN(div)           ((uint32_t)(div) << 16)
#define PSRAM_STAT_DONE                 (1u << 2)
// Defaults (simulation-verified against sim/models/psram_opi_model.sv; the
// write-latency origin of the real APS6408L-3OBM is to be confirmed, so the
// flash header can override all of them, see sw/include/boot_image.h).
#define PSRAM_DEFAULT_CTRL  (PSRAM_CTRL_EN | PSRAM_CTRL_PSCR(1) | PSRAM_CTRL_RECY(4) | \
                             PSRAM_CTRL_TCSP(1) | PSRAM_CTRL_TCHD(1) | PSRAM_CTRL_DQSPN(1))
#define PSRAM_DEFAULT_CMD   ((0x20u << 8) | 0xA0u)      // linear burst read / write
#define PSRAM_DEFAULT_WAIT  ((1u << 8) | 2u)            // RLC 1, WLC 2 (= WL 3 - 1)
#define PSRAM_DEFAULT_MR0   0x01u                       // variable latency, LC 3, half drive
#define PSRAM_DEFAULT_MR4   0x00u                       // WL 3
#define PSRAM_TPU_US        150u                        // power-up time before 1st command

#endif  // TOP_ICS55_H_
