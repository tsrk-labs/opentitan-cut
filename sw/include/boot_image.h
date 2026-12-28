// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Boot image format read by the top_ics55 boot ROM from SPI NOR offset 0 (or
// received over UART in boot_mode 1). Built by sw/tools/mkimage.py.
// All fields little-endian. Payload starts at flash offset BOOT_IMAGE_PAYLOAD_OFFSET.

#ifndef BOOT_IMAGE_H_
#define BOOT_IMAGE_H_

#include <stdint.h>

#define BOOT_IMAGE_MAGIC            0x35534349u   // "ICS5"
#define BOOT_IMAGE_VERSION          1u
#define BOOT_IMAGE_PAYLOAD_OFFSET   0x100u

#define BOOT_FLAG_PSRAM_INIT        (1u << 0)     // initialise the PSRAM before loading
#define BOOT_FLAG_PSRAM_CFG_VALID   (1u << 1)     // use psram_* fields instead of ROM defaults

typedef struct boot_image_header {
  uint32_t magic;          // 0x00
  uint32_t version;        // 0x04
  uint32_t load_addr;      // 0x08 where the payload is copied
  uint32_t length;         // 0x0c payload bytes
  uint32_t entry;          // 0x10 jump address (RV32 mode; the image switches to CHERIoT itself)
  uint32_t payload_crc32;  // 0x14 CRC-32 (IEEE) of the payload
  uint32_t flags;          // 0x18 BOOT_FLAG_*
  uint32_t psram_ctrl;     // 0x1c PSRAM controller CTRL (EN, PSCR, RECY, TCSP, TCHD, DQSPN)
  uint32_t psram_cmd;      // 0x20 CMD: RCMD << 8 | WCMD
  uint32_t psram_wait;     // 0x24 WAIT: RLC << 8 | WLC
  uint32_t psram_mr;       // 0x28 MR0 | MR4 << 8 | MR8 << 16
  uint32_t reserved[4];    // 0x2c
  uint32_t header_crc32;   // 0x3c CRC-32 of bytes 0x00..0x3b
} boot_image_header_t;

_Static_assert(sizeof(boot_image_header_t) == 64, "boot image header must be 64 bytes");

#endif  // BOOT_IMAGE_H_
