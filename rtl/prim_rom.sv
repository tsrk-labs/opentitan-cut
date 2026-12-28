// Copyright lowRISC contributors (OpenTitan project).
// Copyright ot-ics55 contributors.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// ICS55 implementation of prim_rom on the ECOS ROM compiler macro. Same
// module name and ports as hw/ip/prim_generic/rtl/prim_rom.sv.
//
// The ROM contents are part of the fabricated macro: they are submitted with
// the ECOS Factory order (ROM content replacement request), not taken from
// MemInitFile. For simulation the macro's behavioural model loads
// <macro>.romcode (one binary word per line, MSB first, ascending addresses);
// scripts generate that file from the boot ROM image.

`include "prim_assert.sv"

module prim_rom import prim_rom_pkg::*; #(
  parameter  int Width       = 32,
  parameter  int Depth       = 2048, // 8kB default
  parameter      MemInitFile = "", // ignored on ICS55, see above

  localparam int Aw          = $clog2(Depth)
) (
  input  logic             clk_i,
  input  logic             rst_ni,
  input  logic             req_i,
  input  logic [Aw-1:0]    addr_i,
  output logic             rvalid_o,
  output logic [Width-1:0] rdata_o,
  input  rom_cfg_req_t     cfg_i,
  output rom_cfg_rsp_t     cfg_o
);

  logic unused_signals;
  assign unused_signals = ^{cfg_i};
  assign cfg_o          = ROM_CFG_RSP_DEFAULT;

  // Data always comes in the next cycle after a request
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rvalid_o <= 1'b0;
    end else begin
      rvalid_o <= req_i;
    end
  end

  if (Width == 32 && Depth == 2048) begin : gen_rom_8k
    ics55_ecos_rom_2048x32_m8_b1 u_rom (
      .CLK  (clk_i),
      .CEB  (~req_i),
      .A    (addr_i),
      .Q    (rdata_o),
      .MARE (1'b0),
      .MAR  (4'b0000)
    );
  end else if (Width == 32 && Depth == 1024) begin : gen_rom_4k
    ics55_ecos_rom_1024x32_m8_b1 u_rom (
      .CLK  (clk_i),
      .CEB  (~req_i),
      .A    (addr_i),
      .Q    (rdata_o),
      .MARE (1'b0),
      .MAR  (4'b0000)
    );
  end else begin : gen_unsupported
    $error("prim_rom (ICS55): no ROM macro for %0dx%0d; add one", Depth, Width);
  end

  // Control Signals should never be X
  `ASSERT(noXOnCsI, !$isunknown(req_i), clk_i, '0)
endmodule
