// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// ram_tlul: plain 32-bit TL-UL RAM (tlul_adapter_sram + prim_ram_1p), the
// replacement for sram_ctrl in top_ics55 (no scrambling, no key handshake).
// Bus integrity: command integrity checked, response and read-data integrity
// generated (the stored words carry no integrity bits).
//
// ZeroInit = 1: after reset the whole RAM is written with zeros before the
// first bus access is accepted (a_ready held low meanwhile). Used for the
// CHERIoT meta SRAM: the capability tags and the revocation bitmap must start
// cleared and software cannot reach the tag area (upstream relies on
// sram_ctrl's SecZeroInit for this). Depth cycles after reset.

module ram_tlul
  import tlul_pkg::*;
#(
  parameter int unsigned Depth       = 8192,
  parameter bit          ZeroInit    = 1'b0,
  parameter bit          InstrExec   = 1'b1,
  parameter              MemInitFile = "",
  localparam int unsigned Aw         = $clog2(Depth)
) (
  input  logic    clk_i,
  input  logic    rst_ni,
  input  tl_h2d_t tl_i,
  output tl_d2h_t tl_o,
  output logic    init_done_o
);

  // ---- zero fill -----------------------------------------------------------
  logic          init_busy_q;
  logic [Aw-1:0] init_addr_q;

  if (ZeroInit) begin : gen_zero_init
    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (!rst_ni) begin
        init_busy_q <= 1'b1;
        init_addr_q <= '0;
      end else if (init_busy_q) begin
        init_addr_q <= init_addr_q + 1'b1;
        if (init_addr_q == Aw'(Depth - 1)) init_busy_q <= 1'b0;
      end
    end
  end else begin : gen_no_init
    assign init_busy_q = 1'b0;
    assign init_addr_q = '0;
  end
  assign init_done_o = ~init_busy_q;

  // Hold the bus off while filling: the adapter sees no request and the host
  // sees a_ready low.
  tl_h2d_t tl_gated;
  tl_d2h_t tl_rsp;
  always_comb begin
    tl_gated = tl_i;
    if (init_busy_q) tl_gated.a_valid = 1'b0;
    tl_o = tl_rsp;
    if (init_busy_q) tl_o.a_ready = 1'b0;
  end

  // ---- adapter + RAM ---------------------------------------------------------
  logic          req, gnt, we, rvalid_q;
  logic [Aw-1:0] addr;
  logic [31:0]   wdata, wmask, rdata;

  tlul_adapter_sram #(
    .SramAw           (Aw),
    .SramDw           (32),
    .Outstanding      (2),
    .ByteAccess       (1),
    .CmdIntgCheck     (1),
    .EnableRspIntgGen (1),
    .EnableDataIntgGen(1)
  ) u_adapter (
    .clk_i,
    .rst_ni,
    .tl_i                      (tl_gated),
    .tl_o                      (tl_rsp),
    .en_ifetch_i               (InstrExec ? prim_mubi_pkg::MuBi4True : prim_mubi_pkg::MuBi4False),
    .req_o                     (req),
    .req_type_o                (),
    .gnt_i                     (gnt),
    .we_o                      (we),
    .addr_o                    (addr),
    .wdata_o                   (wdata),
    .wmask_o                   (wmask),
    .intg_error_o              (),
    .user_rsvd_o               (),
    .rdata_i                   (rdata),
    .rvalid_i                  (rvalid_q),
    .rerror_i                  (2'b00),
    .compound_txn_in_progress_o(),
    .readback_en_i             (prim_mubi_pkg::MuBi4False),
    .readback_error_o          (),
    .wr_collision_i            (1'b0),
    .write_pending_i           (1'b0)
  );

  assign gnt = req & ~init_busy_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) rvalid_q <= 1'b0;
    else         rvalid_q <= gnt & ~we;
  end

  prim_ram_1p #(
    .Width          (32),
    .Depth          (Depth),
    .DataBitsPerMask(1),
    .MemInitFile    (MemInitFile)
  ) u_ram (
    .clk_i,
    .rst_ni,
    .req_i  (init_busy_q | gnt),
    .write_i(init_busy_q | we),
    .addr_i (init_busy_q ? init_addr_q : addr),
    .wdata_i(init_busy_q ? 32'h0 : wdata),
    .wmask_i(init_busy_q ? '1 : wmask),
    .rdata_o(rdata),
    .cfg_i  (prim_ram_1p_pkg::RAM_1P_CFG_REQ_DEFAULT),
    .cfg_o  ()
  );

endmodule : ram_tlul
