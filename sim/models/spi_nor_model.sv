// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Minimal SPI NOR flash model (mode 0) for simulation: 03h READ (24-bit
// address, standard SPI) and 9Fh READ ID. Contents from a byte-per-line hex
// file (sw/tools/mkimage.py --hex), +flash=<file>; unwritten bytes read as FFh.

module spi_nor_model #(
  parameter string       InitFile  = "",
  parameter int unsigned SizeBytes = 4 * 1024 * 1024
) (
  input  logic sck,
  input  logic csb,
  input  logic si,     // SD0 (MOSI)
  output logic so,     // SD1 (MISO)
  output logic so_oe
);

  logic [7:0] mem [SizeBytes];

  // Contents: +flash=<hex file> plusarg, else the InitFile parameter.
  initial begin
    string f;
    for (int unsigned i = 0; i < SizeBytes; i++) mem[i] = 8'hFF;
    if (!$value$plusargs("flash=%s", f)) f = InitFile;
    if (f != "") begin
      $display("[spi_nor] loading %s", f);
      $readmemh(f, mem);
    end
  end

  int unsigned bit_cnt;
  logic [7:0]  cmd;
  logic [23:0] addr;
  logic [7:0]  sh;

  initial begin
    so    = 1'b0;
    so_oe = 1'b0;
  end

  always @(posedge csb) begin
    so_oe <= 1'b0;
  end

  always @(negedge csb) begin
    bit_cnt = 0;
    cmd     = '0;
    addr    = '0;
  end

  // Sample on rising SCK.
  always @(posedge sck) begin
    if (!csb) begin
      if (bit_cnt < 8) begin
        cmd = {cmd[6:0], si};
      end else if (bit_cnt < 32 && cmd == 8'h03) begin
        addr = {addr[22:0], si};
      end
      bit_cnt++;
    end
  end

  // Shift out on falling SCK.
  always @(negedge sck) begin
    if (!csb) begin
      if (cmd == 8'h03 && bit_cnt >= 32) begin
        int unsigned k;
        k = bit_cnt - 32;           // bits already sent
        if (k % 8 == 0) sh = mem[(addr + k / 8) % SizeBytes];
        so    <= sh[7 - (k % 8)];
        so_oe <= 1'b1;
      end else if (cmd == 8'h9F && bit_cnt >= 8) begin
        int unsigned k;
        k = bit_cnt - 8;
        sh = (k < 8) ? 8'hEF : (k < 16) ? 8'h40 : 8'h18;   // W25Q128-like ID
        so    <= sh[7 - (k % 8)];
        so_oe <= 1'b1;
      end
    end
  end

endmodule : spi_nor_model
