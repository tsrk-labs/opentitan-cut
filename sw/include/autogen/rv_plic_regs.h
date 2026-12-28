/**
 * @file
 * @brief Generated register defines for rv_plic
 */

// Copyright information found in source file:
// Copyright lowRISC contributors (OpenTitan project).

// Licensing information found in source file:
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0

#ifndef _RV_PLIC_REG_DEFS_
#define _RV_PLIC_REG_DEFS_

#ifdef __cplusplus
extern "C" {
#endif
// Number of interrupt sources
#define RV_PLIC_PARAM_NUM_SRC 16

// Number of Targets (Harts)
#define RV_PLIC_PARAM_NUM_TARGET 1

// Width of priority signals
#define RV_PLIC_PARAM_PRIO_WIDTH 2

// Number of alerts
#define RV_PLIC_PARAM_NUM_ALERTS 1

// Register width
#define RV_PLIC_PARAM_REG_WIDTH 32

// Interrupt Source Priority (common parameters)
#define RV_PLIC_PRIO_PRIO_FIELD_WIDTH 2
#define RV_PLIC_PRIO_MULTIREG_COUNT 16

// Interrupt Source Priority
#define RV_PLIC_PRIO_0_REG_OFFSET 0x0
#define RV_PLIC_PRIO_0_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_0_PRIO_0_MASK 0x3u
#define RV_PLIC_PRIO_0_PRIO_0_OFFSET 0
#define RV_PLIC_PRIO_0_PRIO_0_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_0_PRIO_0_MASK, .index = RV_PLIC_PRIO_0_PRIO_0_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_1_REG_OFFSET 0x4
#define RV_PLIC_PRIO_1_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_1_PRIO_1_MASK 0x3u
#define RV_PLIC_PRIO_1_PRIO_1_OFFSET 0
#define RV_PLIC_PRIO_1_PRIO_1_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_1_PRIO_1_MASK, .index = RV_PLIC_PRIO_1_PRIO_1_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_2_REG_OFFSET 0x8
#define RV_PLIC_PRIO_2_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_2_PRIO_2_MASK 0x3u
#define RV_PLIC_PRIO_2_PRIO_2_OFFSET 0
#define RV_PLIC_PRIO_2_PRIO_2_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_2_PRIO_2_MASK, .index = RV_PLIC_PRIO_2_PRIO_2_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_3_REG_OFFSET 0xc
#define RV_PLIC_PRIO_3_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_3_PRIO_3_MASK 0x3u
#define RV_PLIC_PRIO_3_PRIO_3_OFFSET 0
#define RV_PLIC_PRIO_3_PRIO_3_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_3_PRIO_3_MASK, .index = RV_PLIC_PRIO_3_PRIO_3_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_4_REG_OFFSET 0x10
#define RV_PLIC_PRIO_4_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_4_PRIO_4_MASK 0x3u
#define RV_PLIC_PRIO_4_PRIO_4_OFFSET 0
#define RV_PLIC_PRIO_4_PRIO_4_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_4_PRIO_4_MASK, .index = RV_PLIC_PRIO_4_PRIO_4_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_5_REG_OFFSET 0x14
#define RV_PLIC_PRIO_5_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_5_PRIO_5_MASK 0x3u
#define RV_PLIC_PRIO_5_PRIO_5_OFFSET 0
#define RV_PLIC_PRIO_5_PRIO_5_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_5_PRIO_5_MASK, .index = RV_PLIC_PRIO_5_PRIO_5_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_6_REG_OFFSET 0x18
#define RV_PLIC_PRIO_6_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_6_PRIO_6_MASK 0x3u
#define RV_PLIC_PRIO_6_PRIO_6_OFFSET 0
#define RV_PLIC_PRIO_6_PRIO_6_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_6_PRIO_6_MASK, .index = RV_PLIC_PRIO_6_PRIO_6_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_7_REG_OFFSET 0x1c
#define RV_PLIC_PRIO_7_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_7_PRIO_7_MASK 0x3u
#define RV_PLIC_PRIO_7_PRIO_7_OFFSET 0
#define RV_PLIC_PRIO_7_PRIO_7_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_7_PRIO_7_MASK, .index = RV_PLIC_PRIO_7_PRIO_7_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_8_REG_OFFSET 0x20
#define RV_PLIC_PRIO_8_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_8_PRIO_8_MASK 0x3u
#define RV_PLIC_PRIO_8_PRIO_8_OFFSET 0
#define RV_PLIC_PRIO_8_PRIO_8_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_8_PRIO_8_MASK, .index = RV_PLIC_PRIO_8_PRIO_8_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_9_REG_OFFSET 0x24
#define RV_PLIC_PRIO_9_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_9_PRIO_9_MASK 0x3u
#define RV_PLIC_PRIO_9_PRIO_9_OFFSET 0
#define RV_PLIC_PRIO_9_PRIO_9_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_9_PRIO_9_MASK, .index = RV_PLIC_PRIO_9_PRIO_9_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_10_REG_OFFSET 0x28
#define RV_PLIC_PRIO_10_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_10_PRIO_10_MASK 0x3u
#define RV_PLIC_PRIO_10_PRIO_10_OFFSET 0
#define RV_PLIC_PRIO_10_PRIO_10_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_10_PRIO_10_MASK, .index = RV_PLIC_PRIO_10_PRIO_10_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_11_REG_OFFSET 0x2c
#define RV_PLIC_PRIO_11_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_11_PRIO_11_MASK 0x3u
#define RV_PLIC_PRIO_11_PRIO_11_OFFSET 0
#define RV_PLIC_PRIO_11_PRIO_11_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_11_PRIO_11_MASK, .index = RV_PLIC_PRIO_11_PRIO_11_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_12_REG_OFFSET 0x30
#define RV_PLIC_PRIO_12_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_12_PRIO_12_MASK 0x3u
#define RV_PLIC_PRIO_12_PRIO_12_OFFSET 0
#define RV_PLIC_PRIO_12_PRIO_12_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_12_PRIO_12_MASK, .index = RV_PLIC_PRIO_12_PRIO_12_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_13_REG_OFFSET 0x34
#define RV_PLIC_PRIO_13_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_13_PRIO_13_MASK 0x3u
#define RV_PLIC_PRIO_13_PRIO_13_OFFSET 0
#define RV_PLIC_PRIO_13_PRIO_13_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_13_PRIO_13_MASK, .index = RV_PLIC_PRIO_13_PRIO_13_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_14_REG_OFFSET 0x38
#define RV_PLIC_PRIO_14_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_14_PRIO_14_MASK 0x3u
#define RV_PLIC_PRIO_14_PRIO_14_OFFSET 0
#define RV_PLIC_PRIO_14_PRIO_14_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_14_PRIO_14_MASK, .index = RV_PLIC_PRIO_14_PRIO_14_OFFSET })

// Interrupt Source Priority
#define RV_PLIC_PRIO_15_REG_OFFSET 0x3c
#define RV_PLIC_PRIO_15_REG_RESVAL 0x0u
#define RV_PLIC_PRIO_15_PRIO_15_MASK 0x3u
#define RV_PLIC_PRIO_15_PRIO_15_OFFSET 0
#define RV_PLIC_PRIO_15_PRIO_15_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_PRIO_15_PRIO_15_MASK, .index = RV_PLIC_PRIO_15_PRIO_15_OFFSET })

// Interrupt Pending (common parameters)
#define RV_PLIC_IP_P_FIELD_WIDTH 1
#define RV_PLIC_IP_MULTIREG_COUNT 1

// Interrupt Pending
#define RV_PLIC_IP_REG_OFFSET 0x1000
#define RV_PLIC_IP_REG_RESVAL 0x0u
#define RV_PLIC_IP_P_0_BIT 0
#define RV_PLIC_IP_P_1_BIT 1
#define RV_PLIC_IP_P_2_BIT 2
#define RV_PLIC_IP_P_3_BIT 3
#define RV_PLIC_IP_P_4_BIT 4
#define RV_PLIC_IP_P_5_BIT 5
#define RV_PLIC_IP_P_6_BIT 6
#define RV_PLIC_IP_P_7_BIT 7
#define RV_PLIC_IP_P_8_BIT 8
#define RV_PLIC_IP_P_9_BIT 9
#define RV_PLIC_IP_P_10_BIT 10
#define RV_PLIC_IP_P_11_BIT 11
#define RV_PLIC_IP_P_12_BIT 12
#define RV_PLIC_IP_P_13_BIT 13
#define RV_PLIC_IP_P_14_BIT 14
#define RV_PLIC_IP_P_15_BIT 15

// Interrupt Enable for Target 0 (common parameters)
#define RV_PLIC_IE0_E_FIELD_WIDTH 1
#define RV_PLIC_IE0_MULTIREG_COUNT 1

// Interrupt Enable for Target 0
#define RV_PLIC_IE0_REG_OFFSET 0x2000
#define RV_PLIC_IE0_REG_RESVAL 0x0u
#define RV_PLIC_IE0_E_0_BIT 0
#define RV_PLIC_IE0_E_1_BIT 1
#define RV_PLIC_IE0_E_2_BIT 2
#define RV_PLIC_IE0_E_3_BIT 3
#define RV_PLIC_IE0_E_4_BIT 4
#define RV_PLIC_IE0_E_5_BIT 5
#define RV_PLIC_IE0_E_6_BIT 6
#define RV_PLIC_IE0_E_7_BIT 7
#define RV_PLIC_IE0_E_8_BIT 8
#define RV_PLIC_IE0_E_9_BIT 9
#define RV_PLIC_IE0_E_10_BIT 10
#define RV_PLIC_IE0_E_11_BIT 11
#define RV_PLIC_IE0_E_12_BIT 12
#define RV_PLIC_IE0_E_13_BIT 13
#define RV_PLIC_IE0_E_14_BIT 14
#define RV_PLIC_IE0_E_15_BIT 15

// Threshold of priority for Target 0
#define RV_PLIC_THRESHOLD0_REG_OFFSET 0x200000
#define RV_PLIC_THRESHOLD0_REG_RESVAL 0x0u
#define RV_PLIC_THRESHOLD0_THRESHOLD0_MASK 0x3u
#define RV_PLIC_THRESHOLD0_THRESHOLD0_OFFSET 0
#define RV_PLIC_THRESHOLD0_THRESHOLD0_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_THRESHOLD0_THRESHOLD0_MASK, .index = RV_PLIC_THRESHOLD0_THRESHOLD0_OFFSET })

// Claim interrupt by read, complete interrupt by write for Target 0.
#define RV_PLIC_CC0_REG_OFFSET 0x200004
#define RV_PLIC_CC0_REG_RESVAL 0x0u
#define RV_PLIC_CC0_CC0_MASK 0xfu
#define RV_PLIC_CC0_CC0_OFFSET 0
#define RV_PLIC_CC0_CC0_FIELD \
  ((bitfield_field32_t) { .mask = RV_PLIC_CC0_CC0_MASK, .index = RV_PLIC_CC0_CC0_OFFSET })

// msip for Hart 0.
#define RV_PLIC_MSIP0_REG_OFFSET 0x4000000
#define RV_PLIC_MSIP0_REG_RESVAL 0x0u
#define RV_PLIC_MSIP0_MSIP0_BIT 0

// Alert Test Register.
#define RV_PLIC_ALERT_TEST_REG_OFFSET 0x4004000
#define RV_PLIC_ALERT_TEST_REG_RESVAL 0x80000000u
#define RV_PLIC_ALERT_TEST_FATAL_FAULT_BIT 0
#define RV_PLIC_ALERT_TEST_REGWEN_BIT 31

#ifdef __cplusplus
}  // extern "C"
#endif
#endif  // _RV_PLIC_REG_DEFS_
// End generated register defines for rv_plic