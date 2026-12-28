// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// Constants for assembly tests (values from sw/include/top_ics55.h and the
// regtool headers in sw/include/autogen/, which are C-only).
#ifndef ICS55_ASM_H_
#define ICS55_ASM_H_
#define MULTIBIT_ASM_BOOL4_TRUE               0x6
#define MULTIBIT_ASM_BOOL4_FALSE              0x9
#define TOP_UART0_BASE_ADDR                   0x40000000
#define TOP_RV_CORE_IBEX_CFG_BASE_ADDR        0x411F0000
#define UART_STATUS_REG_OFFSET                0x14
#define UART_STATUS_TXFULL_BIT                0
#define UART_WDATA_REG_OFFSET                 0x1c
#define RV_CORE_IBEX_CHERIOT_ENA_REG_OFFSET   0x60
#define RV_CORE_IBEX_CHERIOT_LOCK_REG_OFFSET  0x64
#define RV_CORE_IBEX_DV_SIM_WINDOW_REG_OFFSET 0x80
#endif
