// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// cocotb test bench for top_ics55: SPI NOR model (+flash=<hex>), octal PSRAM
// model, UART receiver (characters to stdout and to uart_rx_* for cocotb),
// UART transmitter driven by cocotb (uart_host_tx), JTAG pins from cocotb.

module top_ics55_tb #(
  parameter RomInitFile = "",
  parameter int unsigned UartBitCycles = 434,  // 50 MHz / 115200 (ROM NCO)
  parameter bit EnableOtbn = 1'b1             // 0: build without OTBN
) (
  input  logic       clk_i,
  input  logic       rst_ni,
  input  logic       boot_mode_i,
  input  logic       uart_host_tx,     // host -> chip
  output logic [7:0] uart_rx_byte,     // chip -> host, decoded
  output logic       uart_rx_valid,    // one clk pulse per byte
  input  logic       jtag_tck_i,
  input  logic       jtag_tms_i,
  input  logic       jtag_tdi_i,
  input  logic       jtag_trst_ni,
  output logic       jtag_tdo_o
);

  logic       uart_tx;
  logic       spi_sck, spi_csb;
  logic [3:0] spi_sd_o, spi_sd_oe, spi_sd_i;
  logic       ck, ce_n, dqs_c, dqs_c_oe, dqs_m, dqs_m_oe, dq_m_oe;
  logic [7:0] dq_c, dq_c_oe, dq_m;
  logic       flash_so, flash_so_oe;
  logic       tdo, tdo_oe;

  top_ics55 #(
    .RomInitFile(RomInitFile),
    .EnableOtbn (EnableOtbn)
  ) u_dut (
    .clk_i,
    .rst_ni,
    .boot_mode_i,
    .uart_rx_i        (uart_host_tx),
    .uart_tx_o        (uart_tx),
    .spi_flash_sck_o  (spi_sck),
    .spi_flash_csb_o  (spi_csb),
    .spi_flash_sd_o   (spi_sd_o),
    .spi_flash_sd_oe_o(spi_sd_oe),
    .spi_flash_sd_i   (spi_sd_i),
    .psram_clk_o      (ck),
    .psram_ce_no      (ce_n),
    .psram_dq_o       (dq_c),
    .psram_dq_oe_o    (dq_c_oe),
    .psram_dq_i       (dq_m_oe ? dq_m : dq_c),
    .psram_dqs_o      (dqs_c),
    .psram_dqs_oe_o   (dqs_c_oe),
    .psram_dqs_i      (dqs_m_oe ? dqs_m : 1'b0),
    .jtag_tck_i,
    .jtag_tms_i,
    .jtag_tdi_i,
    .jtag_trst_ni,
    .jtag_tdo_o       (tdo),
    .jtag_tdo_oe_o    (tdo_oe)
  );
  assign jtag_tdo_o = tdo_oe ? tdo : 1'b1;

  // TL-UL protocol checkers (OpenTitan tlul_assert) on every crossbar port and
  // on the point-to-point TL-UL links; failures stop the simulation.
  xbar_main_bind u_xbar_main_bind ();
  top_ics55_bind u_top_ics55_bind ();

  // SPI NOR: SD0 = MOSI, SD1 = MISO (standard SPI).
  spi_nor_model u_flash (
    .sck  (spi_sck),
    .csb  (spi_csb),
    .si   (spi_sd_o[0]),
    .so   (flash_so),
    .so_oe(flash_so_oe)
  );
  assign spi_sd_i = {2'b11, flash_so_oe ? flash_so : 1'b1, spi_sd_oe[0] ? spi_sd_o[0] : 1'b1};

  psram_opi_model #(.Verbose(0)) u_psram (
    .ck, .ce_n,
    .dq_i (dq_c),
    .dqs_i(dqs_c_oe ? dqs_c : 1'b0),
    .dq_o (dq_m), .dq_oe(dq_m_oe),
    .dqs_o(dqs_m), .dqs_oe(dqs_m_oe)
  );

  // UART receiver (8N1): sample mid-bit.
  int unsigned u_cnt, u_bit;
  logic        u_busy;
  logic [7:0]  u_sh;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      u_busy <= 1'b0; u_cnt <= 0; u_bit <= 0; u_sh <= '0;
      uart_rx_valid <= 1'b0; uart_rx_byte <= '0;
    end else begin
      uart_rx_valid <= 1'b0;
      if (!u_busy) begin
        if (!uart_tx) begin
          u_busy <= 1'b1;
          u_cnt  <= UartBitCycles + UartBitCycles / 2;   // middle of bit 0
          u_bit  <= 0;
        end
      end else if (u_cnt != 0) begin
        u_cnt <= u_cnt - 1;
      end else if (u_bit < 8) begin
        u_sh  <= {uart_tx, u_sh[7:1]};
        u_bit <= u_bit + 1;
        u_cnt <= UartBitCycles - 1;
      end else begin
        // stop bit
        u_busy        <= 1'b0;
        uart_rx_valid <= 1'b1;
        uart_rx_byte  <= u_sh;
        if (u_sh != 8'h0d) $write("%c", u_sh);
        $fflush();
      end
    end
  end

endmodule : top_ics55_tb
