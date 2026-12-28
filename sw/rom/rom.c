// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// top_ics55 boot ROM (mask ROM, 8 KiB). Plain RV32 (ePMP mode):
//  1. UART banner (115200 8N1 at TOP_CLK_HZ).
//  2. boot_mode pin 0: read the boot image header from SPI NOR offset 0
//     (TOP_FLASH_BOOT_OFFSET; 8 MiB in the FPGA ROM),
//     check it, initialise the PSRAM if requested (settings from the header,
//     else ROM defaults), copy the payload to load_addr, check its CRC.
//     boot_mode pin 1, or any failure: receive header + payload over UART.
//  3. fence.i, jump to entry. The image switches to CHERIoT mode itself
//     (CHERIOT_ENA/CHERIOT_LOCK), as upstream sw/device/tests/cheriot_smoketest.S.
//
// Keep this small and simple: it is fixed at fabrication. JTAG (rv_dm) is the
// recovery path.

#include <stdint.h>

#include "autogen/spi_host_regs.h"
#include "autogen/uart_regs.h"
#include "boot_image.h"
#include "top_ics55.h"

#define REG32(addr) (*(volatile uint32_t *)(uintptr_t)(addr))

// ---- small helpers ------------------------------------------------------------

static inline uint32_t rdcycle(void) {
  uint32_t c;
  __asm__ volatile("csrr %0, mcycle" : "=r"(c));
  return c;
}

// ---- UART ----------------------------------------------------------------------

#define UART(off) REG32(TOP_UART0_BASE_ADDR + (off))

static void uart_init(void) {
  // NCO = 2^20 * baud / f_clk
  uint32_t nco = (uint32_t)(((uint64_t)115200u << 20) / TOP_CLK_HZ);
  UART(UART_CTRL_REG_OFFSET) = (nco << UART_CTRL_NCO_OFFSET) |
                               (1u << UART_CTRL_TX_BIT) | (1u << UART_CTRL_RX_BIT);
}

static void uart_putc(char c) {
  while (UART(UART_STATUS_REG_OFFSET) & (1u << UART_STATUS_TXFULL_BIT)) {
  }
  UART(UART_WDATA_REG_OFFSET) = (uint8_t)c;
}

static void uart_puts(const char *s) {
  while (*s) {
    uart_putc(*s++);
  }
}

static void uart_puthex(uint32_t v) {
  for (int i = 28; i >= 0; i -= 4) {
    uart_putc("0123456789abcdef"[(v >> i) & 0xf]);
  }
}

static uint8_t uart_getc(void) {
  while (UART(UART_STATUS_REG_OFFSET) & (1u << UART_STATUS_RXEMPTY_BIT)) {
  }
  return (uint8_t)UART(UART_RDATA_REG_OFFSET);
}

static void uart_flush(void) {
  while (!(UART(UART_STATUS_REG_OFFSET) & (1u << UART_STATUS_TXIDLE_BIT))) {
  }
}

// ---- CRC-32 (IEEE 802.3, reflected, bitwise: no table in ROM) --------------------

static uint32_t crc32_update(uint32_t crc, const uint8_t *p, uint32_t n) {
  while (n--) {
    crc ^= *p++;
    for (int k = 0; k < 8; k++) {
      crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
    }
  }
  return crc;
}

// ---- SPI NOR (spi_host0, standard SPI, 03h read) -----------------------------------

#define SPI(off) REG32(TOP_SPI_HOST0_BASE_ADDR + (off))

static void spi_wait_ready(void) {
  while (!(SPI(SPI_HOST_STATUS_REG_OFFSET) & (1u << SPI_HOST_STATUS_READY_BIT))) {
  }
}

static void spi_init(void) {
  SPI(SPI_HOST_CONTROL_REG_OFFSET) = (1u << SPI_HOST_CONTROL_SW_RST_BIT);
  while (SPI(SPI_HOST_STATUS_REG_OFFSET) &
         ((1u << SPI_HOST_STATUS_ACTIVE_BIT) |
          (0xffu << SPI_HOST_STATUS_TXQD_OFFSET) | (0xffu << SPI_HOST_STATUS_RXQD_OFFSET))) {
  }
  SPI(SPI_HOST_CONTROL_REG_OFFSET) = 0;
  // SCK = clk / (2 * (CLKDIV + 1)) = 6.25 MHz at 50 MHz; mode 0; 1-cycle CS# timings.
  SPI(SPI_HOST_CONFIGOPTS_REG_OFFSET) = (3u << SPI_HOST_CONFIGOPTS_CLKDIV_OFFSET) |
                                        (1u << SPI_HOST_CONFIGOPTS_CSNIDLE_OFFSET) |
                                        (1u << SPI_HOST_CONFIGOPTS_CSNTRAIL_OFFSET) |
                                        (1u << SPI_HOST_CONFIGOPTS_CSNLEAD_OFFSET);
  SPI(SPI_HOST_CSID_REG_OFFSET) = 0;
  SPI(SPI_HOST_CONTROL_REG_OFFSET) = (1u << SPI_HOST_CONTROL_SPIEN_BIT) |
                                     (1u << SPI_HOST_CONTROL_OUTPUT_EN_BIT);
}

static uint32_t spi_cmd(uint32_t len, uint32_t dir, uint32_t csaat) {
  return ((len - 1u) << SPI_HOST_COMMAND_LEN_OFFSET) |
         (dir << SPI_HOST_COMMAND_DIRECTION_OFFSET) | (csaat << SPI_HOST_COMMAND_CSAAT_BIT);
}

// Read n bytes (n multiple of 4) from flash address addr into dst, updating crc
// if crc_io != 0.
static void spi_flash_read(uint32_t addr, uint8_t *dst, uint32_t n, uint32_t *crc_io) {
  spi_wait_ready();
  // 03h + 24-bit address, MSB first: TXDATA sends the low byte first.
  SPI(SPI_HOST_TXDATA_REG_OFFSET) = 0x03u | ((addr >> 16) & 0xffu) << 8 |
                                    ((addr >> 8) & 0xffu) << 16 | (addr & 0xffu) << 24;
  SPI(SPI_HOST_COMMAND_REG_OFFSET) = spi_cmd(4, 2 /* TX */, 1);
  spi_wait_ready();
  SPI(SPI_HOST_COMMAND_REG_OFFSET) = spi_cmd(n, 1 /* RX */, 0);
  for (uint32_t i = 0; i < n; i += 4) {
    while (SPI(SPI_HOST_STATUS_REG_OFFSET) & (1u << SPI_HOST_STATUS_RXEMPTY_BIT)) {
    }
    uint32_t w = SPI(SPI_HOST_RXDATA_REG_OFFSET);
    *(volatile uint32_t *)(dst + i) = w;
    if (crc_io) {
      *crc_io = crc32_update(*crc_io, (const uint8_t *)&w, 4);
    }
  }
}

// ---- PSRAM (ECOS octal controller) --------------------------------------------------

#define PSRAM(off) REG32(TOP_PSRAM_CFG_BASE_ADDR + (off))

static int psram_wait_done(void) {
  for (uint32_t i = 0; i < 100000u; i++) {
    if (PSRAM(PSRAM_STAT_REG_OFFSET) & PSRAM_STAT_DONE) {
      return 0;
    }
  }
  return -1;
}

static int psram_mr_write(uint32_t ma, uint32_t val) {
  PSRAM(PSRAM_CCMD_REG_OFFSET) = 0xC0u;
  PSRAM(PSRAM_ADDR_REG_OFFSET) = ma;
  PSRAM(PSRAM_DATA_REG_OFFSET) = val;  // starts the register write
  return psram_wait_done();
}

static int psram_init(const boot_image_header_t *h) {
  uint32_t ctrl = PSRAM_DEFAULT_CTRL, cmd = PSRAM_DEFAULT_CMD, wait = PSRAM_DEFAULT_WAIT;
  uint32_t mr0 = PSRAM_DEFAULT_MR0, mr4 = PSRAM_DEFAULT_MR4;
  if (h->flags & BOOT_FLAG_PSRAM_CFG_VALID) {
    ctrl = h->psram_ctrl;
    cmd = h->psram_cmd;
    wait = h->psram_wait;
    mr0 = h->psram_mr & 0xffu;
    mr4 = (h->psram_mr >> 8) & 0xffu;
  }
  // tPU: the PSRAM needs 150 us after power-up before its first command.
  while (rdcycle() < PSRAM_TPU_US * (TOP_CLK_HZ / 1000000u)) {
  }
  PSRAM(PSRAM_CTRL_REG_OFFSET) = ctrl | PSRAM_CTRL_EN | PSRAM_CTRL_CFLG;
  PSRAM(PSRAM_CMD_REG_OFFSET) = cmd;
  PSRAM(PSRAM_WAIT_REG_OFFSET) = wait;
  if (psram_mr_write(0, mr0) || psram_mr_write(4, mr4)) {
    return -1;
  }
  PSRAM(PSRAM_CTRL_REG_OFFSET) = (ctrl | PSRAM_CTRL_EN) & ~PSRAM_CTRL_CFLG;
  return 0;
}

// ---- image handling ------------------------------------------------------------------

static boot_image_header_t hdr;

static int header_ok(const boot_image_header_t *h) {
  if (h->magic != BOOT_IMAGE_MAGIC || h->version != BOOT_IMAGE_VERSION) {
    return 0;
  }
  if (crc32_update(~0u, (const uint8_t *)h, 0x3c) != ~h->header_crc32) {
    return 0;
  }
  if ((h->length & 3u) || h->length == 0) {
    return 0;
  }
  return 1;
}

static int dest_in_psram(const boot_image_header_t *h) {
  return h->load_addr >= TOP_PSRAM_BASE_ADDR && h->load_addr < TOP_PSRAM_END_ADDR;
}

static int prepare_dest(const boot_image_header_t *h) {
  if ((h->flags & BOOT_FLAG_PSRAM_INIT) || dest_in_psram(h)) {
    if (psram_init(h)) {
      uart_puts("PSRAM init failed\r\n");
      return -1;
    }
  }
  return 0;
}

static int boot_from_flash(void) {
  spi_init();
  spi_flash_read(TOP_FLASH_BOOT_OFFSET, (uint8_t *)&hdr, sizeof(hdr), 0);
  if (!header_ok(&hdr)) {
    uart_puts("no valid image in flash\r\n");
    return -1;
  }
  if (prepare_dest(&hdr)) {
    return -1;
  }
  uart_puts("load ");
  uart_puthex(hdr.length);
  uart_puts(" @ ");
  uart_puthex(hdr.load_addr);
  uart_puts("\r\n");
  uint32_t crc = ~0u;
  const uint32_t chunk = 4096;
  for (uint32_t off = 0; off < hdr.length; off += chunk) {
    uint32_t n = hdr.length - off < chunk ? hdr.length - off : chunk;
    spi_flash_read(TOP_FLASH_BOOT_OFFSET + BOOT_IMAGE_PAYLOAD_OFFSET + off, (uint8_t *)(uintptr_t)(hdr.load_addr + off),
                   n, &crc);
  }
  if (~crc != hdr.payload_crc32) {
    uart_puts("image CRC mismatch\r\n");
    return -1;
  }
  return 0;
}

static int boot_from_uart(void) {
  uart_puts("UART load: send header + payload\r\n");
  uint8_t *p = (uint8_t *)&hdr;
  for (uint32_t i = 0; i < sizeof(hdr); i++) {
    p[i] = uart_getc();
  }
  if (!header_ok(&hdr)) {
    uart_puts("bad header\r\n");
    return -1;
  }
  if (prepare_dest(&hdr)) {
    return -1;
  }
  uint32_t crc = ~0u;
  volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)hdr.load_addr;
  for (uint32_t i = 0; i < hdr.length; i++) {
    uint8_t b = uart_getc();
    dst[i] = b;
    crc = crc32_update(crc, &b, 1);
  }
  if (~crc != hdr.payload_crc32) {
    uart_puts("image CRC mismatch\r\n");
    return -1;
  }
  return 0;
}

// ---- entry points ----------------------------------------------------------------------

void rom_trap(void) {
  uint32_t mcause, mepc, mtval;
  __asm__ volatile("csrr %0, mcause" : "=r"(mcause));
  __asm__ volatile("csrr %0, mepc" : "=r"(mepc));
  __asm__ volatile("csrr %0, mtval" : "=r"(mtval));
  uart_puts("ROM trap mcause=");
  uart_puthex(mcause);
  uart_puts(" mepc=");
  uart_puthex(mepc);
  uart_puts(" mtval=");
  uart_puthex(mtval);
  uart_puts("\r\n");
}

void rom_main(void) {
  uart_init();
  uart_puts("\r\nICS55 boot ROM, chip ");
  uart_puthex(REG32(TOP_SYSCTRL_BASE_ADDR + SYSCTRL_CHIP_ID_REG_OFFSET));
  uart_puts("\r\n");

  uint32_t boot_mode = REG32(TOP_SYSCTRL_BASE_ADDR + SYSCTRL_BOOT_MODE_REG_OFFSET) & 1u;
  int err = boot_mode ? -1 : boot_from_flash();
  while (err) {
    err = boot_from_uart();
  }

  uart_puts("jump ");
  uart_puthex(hdr.entry);
  uart_puts("\r\n");
  uart_flush();
  __asm__ volatile("fence.i" ::: "memory");
  ((void (*)(void))(uintptr_t)hdr.entry)();
}
