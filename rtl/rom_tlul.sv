// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// rom_tlul: 32-bit TL-UL boot ROM (tlul_adapter_sram, writes answered with an
// error) on prim_rom. Replaces rom_ctrl in top_ics55 (no digest check, no
// scrambling). In silicon the contents are fixed in the ROM macro; in
// simulation prim_generic's prim_rom loads MemInitFile.

module rom_tlul
  import tlul_pkg::*;
#(
  parameter int unsigned Depth       = 2048,
  parameter              MemInitFile = "",
  localparam int unsigned Aw         = $clog2(Depth)
) (
  input  logic    clk_i,
  input  logic    rst_ni,
  input  tl_h2d_t tl_i,
  output tl_d2h_t tl_o
);

  logic          req, rvalid;
  logic [Aw-1:0] addr;
  logic [31:0]   rdata;

  tlul_adapter_sram #(
    .SramAw           (Aw),
    .SramDw           (32),
    .Outstanding      (2),
    .ByteAccess       (0),
    .ErrOnWrite       (1),
    .CmdIntgCheck     (1),
    .EnableRspIntgGen (1),
    .EnableDataIntgGen(1)
  ) u_adapter (
    .clk_i,
    .rst_ni,
    .tl_i,
    .tl_o,
    .en_ifetch_i               (prim_mubi_pkg::MuBi4True),
    .req_o                     (req),
    .req_type_o                (),
    .gnt_i                     (req),
    .we_o                      (),
    .addr_o                    (addr),
    .wdata_o                   (),
    .wmask_o                   (),
    .intg_error_o              (),
    .user_rsvd_o               (),
    .rdata_i                   (rdata),
    .rvalid_i                  (rvalid),
    .rerror_i                  (2'b00),
    .compound_txn_in_progress_o(),
    .readback_en_i             (prim_mubi_pkg::MuBi4False),
    .readback_error_o          (),
    .wr_collision_i            (1'b0),
    .write_pending_i           (1'b0)
  );

  prim_rom #(
    .Width      (32),
    .Depth      (Depth),
    .MemInitFile(MemInitFile)
  ) u_rom (
    .clk_i,
    .rst_ni,
    .req_i   (req),
    .addr_i  (addr),
    .rvalid_o(rvalid),
    .rdata_o (rdata),
    .cfg_i   (prim_rom_pkg::ROM_CFG_REQ_DEFAULT),
    .cfg_o   ()
  );

endmodule : rom_tlul
