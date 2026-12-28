// Copyright lowRISC contributors (OpenTitan project).
// Copyright ot-ics55 contributors.
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// ICS55 implementation of prim_ram_1p (synchronous single-port RAM) on ECOS
// SRAM compiler macros (see macros/manifest.txt). Same module name and ports
// as hw/ip/prim_generic/rtl/prim_ram_1p.sv, which it replaces in file lists.
//
// Supported shapes are tiled from macros; any other shape falls back to the
// generic flop array, but only up to FallbackMaxBits so that a large memory
// can never silently turn into flops.
//
// Behavioural difference to prim_generic: the ECOS macros are write-through
// (Q shows the written word during a write), while prim_generic keeps the
// last read data across writes. OpenTitan users sample rdata_o only in the
// cycle after a read request, so this is not visible to them.
//
// Macro pins: CEB = chip enable (active low), GWEB = global write enable
// (active low), WEB = per-bit write enable (active low, bit-write macros
// only), MARE/MAR = margin adjust (MARE=0: characterised default).

`include "prim_assert.sv"

module prim_ram_1p import prim_ram_1p_pkg::*; #(
  parameter  int Width           = 32, // bit
  parameter  int Depth           = 128,
  parameter  int DataBitsPerMask = 1, // Number of data bits per bit of write mask
  parameter      MemInitFile     = "", // VMEM file to initialize the memory with

  localparam int Aw              = $clog2(Depth)  // derived parameter
) (
  input  logic             clk_i,
  input  logic             rst_ni,

  input  logic             req_i,
  input  logic             write_i,
  input  logic [Aw-1:0]    addr_i,
  input  logic [Width-1:0] wdata_i,
  input  logic [Width-1:0] wmask_i,
  output logic [Width-1:0] rdata_o, // Read data. Data is returned one cycle after req_i is high.
  input  ram_1p_cfg_req_t  cfg_i,
  output ram_1p_cfg_rsp_t  cfg_o
);

  localparam int FallbackMaxBits = 4096;

  // OTBN IMEM: 4096 x 39, whole-word writes.
  localparam bit OtbnImem = (Width == 39) && (Depth == 4096) && (DataBitsPerMask == 39);
  // OTBN DMEM: 1024 x 312 (8 x 39-bit words), 39-bit write granularity.
  localparam bit OtbnDmem = (Width == 312) && (Depth == 1024) && (DataBitsPerMask == 39);

  logic unused_cfg;
  assign unused_cfg = ^{cfg_i, rst_ni};
  assign cfg_o      = RAM_1P_CFG_RSP_DEFAULT;

  if (OtbnImem) begin : gen_otbn_imem
    // 2 x ics55_ecos_sram_2048x39_m4_ww, bank selected by the address MSB.
    logic [1:0][38:0] q;
    logic             bank_q;
    logic             unused_wmask;
    assign unused_wmask = ^wmask_i;  // whole-word writes only (word-write macro)

    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (!rst_ni)    bank_q <= 1'b0;
      else if (req_i) bank_q <= addr_i[Aw-1];
    end

    for (genvar b = 0; b < 2; b++) begin : gen_bank
      ics55_ecos_sram_2048x39_m4_ww u_mem (
        .CLK  (clk_i),
        .CEB  (~(req_i && (addr_i[Aw-1] == 1'(b)))),
        .GWEB (~write_i),
        .A    (addr_i[Aw-2:0]),
        .D    (wdata_i),
        .Q    (q[b]),
        .MARE (1'b0),
        .MAR  (4'b0000)
      );
    end
    assign rdata_o = q[bank_q];

    // A word-write macro cannot honour partial masks.
    `ASSERT(FullWordWrite_A, req_i && write_i |-> &wmask_i, clk_i, !rst_ni)

  end else if (OtbnDmem) begin : gen_otbn_dmem
    // 4 x ics55_ecos_sram_1024x80_m4_vt2 (bit write), 78 of 80 bits used each.
    for (genvar s = 0; s < 4; s++) begin : gen_slice
      logic [79:0] q;
      ics55_ecos_sram_1024x80_m4_vt2 u_mem (
        .CLK  (clk_i),
        .CEB  (~req_i),
        .GWEB (~write_i),
        .WEB  ({2'b11, ~wmask_i[s*78 +: 78]}),
        .A    (addr_i),
        .D    ({2'b00, wdata_i[s*78 +: 78]}),
        .Q    (q),
        .MARE (1'b0),
        .MAR  (4'b0000)
      );
      assign rdata_o[s*78 +: 78] = q[77:0];
      logic unused_q;
      assign unused_q = ^q[79:78];
    end

  end else if (Width == 32 && Depth == 8192) begin : gen_main_ram
    // top_ics55 main SRAM and CHERIoT meta SRAM: 1 x ics55_ecos_sram_8192x32_m16
    // (bit write; tlul_adapter_sram passes byte masks as bit masks).
    ics55_ecos_sram_8192x32_m16 u_mem (
      .CLK  (clk_i),
      .CEB  (~req_i),
      .GWEB (~write_i),
      .WEB  (~wmask_i),
      .A    (addr_i),
      .D    (wdata_i),
      .Q    (rdata_o),
      .MARE (1'b0),
      .MAR  (4'b0000)
    );

  end else if (Width == 64 && Depth == 256) begin : gen_icache_data
    // Ibex ICache data way (ICacheECC=0): ics55_ecos_sram_256x64_m4.
    ics55_ecos_sram_256x64_m4 u_mem (
      .CLK  (clk_i),
      .CEB  (~req_i),
      .GWEB (~write_i),
      .WEB  (~wmask_i),
      .A    (addr_i),
      .D    (wdata_i),
      .Q    (rdata_o),
      .MARE (1'b0),
      .MAR  (4'b0000)
    );

  end else if (Width == 22 && Depth == 256 && DataBitsPerMask == 22) begin : gen_icache_tag
    // Ibex ICache tag way (ICacheECC=0, 21-bit tag + valid):
    // ics55_ecos_sram_256x28_m4_ww, 22 of 28 bits used, whole-word writes.
    logic [27:0] q;
    logic        unused_wmask;
    assign unused_wmask = ^wmask_i;
    ics55_ecos_sram_256x28_m4_ww u_mem (
      .CLK  (clk_i),
      .CEB  (~req_i),
      .GWEB (~write_i),
      .A    (addr_i),
      .D    ({6'b0, wdata_i}),
      .Q    (q),
      .MARE (1'b0),
      .MAR  (4'b0000)
    );
    assign rdata_o = q[21:0];
    logic unused_q;
    assign unused_q = ^q[27:22];
    `ASSERT(FullWordWriteTag_A, req_i && write_i |-> &wmask_i, clk_i, !rst_ni)

  end else begin : gen_fallback
    if (Width * Depth > FallbackMaxBits) begin : gen_too_big
      $error("prim_ram_1p (ICS55): no macro mapping for %0dx%0d (DataBitsPerMask %0d); add one",
             Depth, Width, DataBitsPerMask);
    end
    // Generic flop array, as prim_generic_ram_1p.
    logic [Width-1:0] mem [Depth];
    always_ff @(posedge clk_i) begin
      if (req_i) begin
        if (write_i) begin
          for (int i = 0; i < Width; i++) begin
            if (wmask_i[i]) mem[addr_i][i] <= wdata_i[i];
          end
        end else begin
          rdata_o <= mem[addr_i];
        end
      end
    end
  end

  // Width must be fully divisible by DataBitsPerMask
  `ASSERT_INIT(DataBitsPerMaskCheck_A, (Width % DataBitsPerMask) == 0)

endmodule
