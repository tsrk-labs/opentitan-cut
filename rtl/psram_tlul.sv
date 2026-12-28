// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// psram_tlul: TL-UL front-end for the ECOS AXI4 PSRAM controller
// (hw/vendor/ecos_psram, `axi4_psram`, used unmodified).
//
//  * mem_tl: memory window. tlul_adapter_sram (integrity check/generation,
//    byte access) -> single-beat AXI4 master: every 32-bit TL-UL access is
//    one 64-bit (8-byte) AXI transfer at addr & ~7 with the matching byte
//    strobes; reads return the addressed half. One access at a time; writes
//    are posted (TL-UL ack on AW acceptance, the next access waits for B).
//    PSRAM byte address = TL-UL address[22:0] (8 MiB).
//  * cfg_tl: controller registers (CTRL, CMD, CCMD, WAIT, ADDR, DATA, RDAT,
//    STAT at 0x00..0x1C) through a two-phase APB4 master.
//
// The PSRAM is octal DDR (Xccela/OPI); see hw/vendor/ecos_psram/README.md.
// Software must configure and enable the controller (CTRL.EN, commands,
// latencies, PSRAM mode registers) before the first memory-window access:
// with EN=0 the controller never completes a transfer and the access stalls.

`include "axi4_define.sv"

module psram_tlul
  import tlul_pkg::*;
(
  input  logic       clk_i,
  input  logic       rst_ni,

  input  tl_h2d_t    mem_tl_i,
  output tl_d2h_t    mem_tl_o,
  input  tl_h2d_t    cfg_tl_i,
  output tl_d2h_t    cfg_tl_o,

  // Octal PSRAM pins (no tristates: *_oe_o = 1 drives the pad).
  output logic       psram_clk_o,
  output logic       psram_ce_no,
  output logic [7:0] psram_dq_o,
  output logic [7:0] psram_dq_oe_o,
  input  logic [7:0] psram_dq_i,
  output logic       psram_dqs_o,
  output logic       psram_dqs_oe_o,
  input  logic       psram_dqs_i
);

  localparam int MemAw = 21;  // 8 MiB / 4 B words

  ///////////////////////////
  // Vendor controller     //
  ///////////////////////////

  apb4_if #(.APB_ADDR_WIDTH(32), .APB_DATA_WIDTH(32)) u_apb (
    .pclk   (clk_i),
    .presetn(rst_ni)
  );
  axi4_if u_axi (
    .aclk   (clk_i),
    .aresetn(rst_ni)
  );
  psram_if u_psram ();

  axi4_psram #(
    .USR_ADDR_SIZE(64 * 1024 * 1024)
  ) u_ctrl (
    .apb4 (u_apb),
    .axi4 (u_axi),
    .psram(u_psram)
  );

  assign psram_clk_o    = u_psram.psram_sck_o;
  assign psram_ce_no    = u_psram.psram_ce_o;
  assign psram_dq_o     = u_psram.psram_io_out_o;
  assign psram_dq_oe_o  = u_psram.psram_io_en_o;
  assign psram_dqs_o    = u_psram.psram_dqs_out_o;
  assign psram_dqs_oe_o = u_psram.psram_dqs_en_o;
  assign u_psram.psram_io_in_i  = psram_dq_i;
  assign u_psram.psram_dqs_in_i = psram_dqs_i;

  ////////////////////////////////
  // Memory window: TL-UL->AXI4 //
  ////////////////////////////////

  logic             m_req, m_gnt, m_we, m_rvalid;
  logic [MemAw-1:0] m_addr;
  logic [31:0]      m_wdata, m_wmask, m_rdata;

  tlul_adapter_sram #(
    .SramAw           (MemAw),
    .SramDw           (32),
    .Outstanding      (1),
    .ByteAccess       (1),
    .CmdIntgCheck     (1),
    .EnableRspIntgGen (1),
    .EnableDataIntgGen(1)
  ) u_mem_adapter (
    .clk_i,
    .rst_ni,
    .tl_i                      (mem_tl_i),
    .tl_o                      (mem_tl_o),
    .en_ifetch_i               (prim_mubi_pkg::MuBi4True),
    .req_o                     (m_req),
    .req_type_o                (),
    .gnt_i                     (m_gnt),
    .we_o                      (m_we),
    .addr_o                    (m_addr),
    .wdata_o                   (m_wdata),
    .wmask_o                   (m_wmask),
    .intg_error_o              (),
    .user_rsvd_o               (),
    .rdata_i                   (m_rdata),
    .rvalid_i                  (m_rvalid),
    .rerror_i                  (2'b00),
    .compound_txn_in_progress_o(),
    .readback_en_i             (prim_mubi_pkg::MuBi4False),
    .readback_error_o          (),
    .wr_collision_i            (1'b0),
    .write_pending_i           (1'b0)
  );

  typedef enum logic [2:0] { MIdle, MRead, MReadData, MWrite, MWriteResp } m_state_e;
  m_state_e m_state_q, m_state_d;
  logic     m_hi_q;     // addressed word is the upper half of the 64-bit beat
  logic     m_rvalid_q;
  logic [31:0] m_rdata_q;

  logic [63:0] axi_rdata_le;   // read beat, byte-swapped (see gen_swap)
  logic [3:0] m_be;
  for (genvar b = 0; b < 4; b++) begin : gen_be
    assign m_be[b] = |m_wmask[8*b +: 8];
  end

  // Latched request (the adapter holds addr/data stable until gnt; latching
  // keeps the AXI channels stable after the grant as well).
  logic [MemAw-1:0] m_addr_q;
  logic [31:0]      m_wdata_q;
  logic [3:0]       m_be_q;

  always_comb begin
    m_state_d = m_state_q;
    m_gnt     = 1'b0;
    unique case (m_state_q)
      MIdle: begin
        if (m_req) begin
          m_gnt     = 1'b1;
          m_state_d = m_we ? MWrite : MRead;
        end
      end
      MRead:      if (u_axi.arready) m_state_d = MReadData;
      MReadData:  if (u_axi.rvalid)  m_state_d = MIdle;
      MWrite:     if (u_axi.wvalid && u_axi.wready) m_state_d = MWriteResp;
      MWriteResp: if (u_axi.bvalid)  m_state_d = MIdle;
      default:    m_state_d = MIdle;
    endcase
  end

  // AW is accepted by the vendor FSM in its IDLE state together with W; track
  // AW separately so it is presented exactly once.
  logic aw_done_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      m_state_q  <= MIdle;
      m_addr_q   <= '0;
      m_wdata_q  <= '0;
      m_be_q     <= '0;
      m_hi_q     <= 1'b0;
      m_rvalid_q <= 1'b0;
      m_rdata_q  <= '0;
      aw_done_q  <= 1'b0;
    end else begin
      m_state_q  <= m_state_d;
      m_rvalid_q <= 1'b0;
      if (m_state_q == MIdle && m_req) begin
        m_addr_q  <= m_addr;
        m_wdata_q <= m_wdata;
        m_be_q    <= m_be;
        m_hi_q    <= m_addr[0];
        aw_done_q <= 1'b0;
      end
      if (u_axi.awvalid && u_axi.awready) aw_done_q <= 1'b1;
      if (m_state_q == MReadData && u_axi.rvalid) begin
        m_rvalid_q <= 1'b1;
        m_rdata_q  <= m_hi_q ? axi_rdata_le[63:32] : axi_rdata_le[31:0];
      end
    end
  end

  assign m_rvalid = m_rvalid_q;
  assign m_rdata  = m_rdata_q;

  // Byte address of the 64-bit beat containing the word.
  logic [31:0] m_beat_addr;
  assign m_beat_addr = 32'({m_addr_q[MemAw-1:1], 3'b000});

  assign u_axi.arid     = '0;
  assign u_axi.araddr   = m_beat_addr;
  assign u_axi.arlen    = 8'd0;
  assign u_axi.arsize   = `AXI4_BURST_SIZE_8BYTES;
  assign u_axi.arburst  = `AXI4_BURST_TYPE_INCR;
  assign u_axi.arlock   = 1'b0;
  assign u_axi.arcache  = '0;
  assign u_axi.arprot   = '0;
  assign u_axi.arqos    = '0;
  assign u_axi.arregion = '0;
  assign u_axi.aruser   = '0;
  assign u_axi.arvalid  = (m_state_q == MRead);
  assign u_axi.rready   = (m_state_q == MReadData);

  assign u_axi.awid     = '0;
  assign u_axi.awaddr   = m_beat_addr;
  assign u_axi.awlen    = 8'd0;
  assign u_axi.awsize   = `AXI4_BURST_SIZE_8BYTES;
  assign u_axi.awburst  = `AXI4_BURST_TYPE_INCR;
  assign u_axi.awlock   = 1'b0;
  assign u_axi.awcache  = '0;
  assign u_axi.awprot   = '0;
  assign u_axi.awqos    = '0;
  assign u_axi.awregion = '0;
  assign u_axi.awuser   = '0;
  assign u_axi.awvalid  = (m_state_q == MWrite) && !aw_done_q;
  // The ECOS core transfers wdata[63:56] first, i.e. to the lowest PSRAM
  // address of the 8-byte beat (big-endian within the beat), and assembles
  // reads the same way. Swap bytes here so that PSRAM byte address == TL-UL
  // byte address (little-endian, as the CPU sees it).
  logic [63:0] axi_wdata_le;
  logic [7:0]  axi_wstrb_le;
  assign axi_wdata_le = {m_wdata_q, m_wdata_q};
  assign axi_wstrb_le = m_hi_q ? {m_be_q, 4'b0000} : {4'b0000, m_be_q};
  for (genvar b = 0; b < 8; b++) begin : gen_swap
    assign u_axi.wdata[8*b +: 8] = axi_wdata_le[8*(7-b) +: 8];
    assign u_axi.wstrb[b]        = axi_wstrb_le[7-b];
    assign axi_rdata_le[8*b +: 8] = u_axi.rdata[8*(7-b) +: 8];
  end
  assign u_axi.wlast    = 1'b1;
  assign u_axi.wuser    = '0;
  assign u_axi.wvalid   = (m_state_q == MWrite);
  assign u_axi.bready   = (m_state_q == MWriteResp);

  /////////////////////////////////
  // Config registers: TL-UL->APB //
  /////////////////////////////////

  logic        c_req, c_gnt, c_we, c_rvalid;
  logic [2:0]  c_addr;
  logic [31:0] c_wdata, c_rdata;

  tlul_adapter_sram #(
    .SramAw           (3),
    .SramDw           (32),
    .Outstanding      (1),
    .ByteAccess       (0),
    .CmdIntgCheck     (1),
    .EnableRspIntgGen (1),
    .EnableDataIntgGen(1)
  ) u_cfg_adapter (
    .clk_i,
    .rst_ni,
    .tl_i                      (cfg_tl_i),
    .tl_o                      (cfg_tl_o),
    .en_ifetch_i               (prim_mubi_pkg::MuBi4False),
    .req_o                     (c_req),
    .req_type_o                (),
    .gnt_i                     (c_gnt),
    .we_o                      (c_we),
    .addr_o                    (c_addr),
    .wdata_o                   (c_wdata),
    .wmask_o                   (),
    .intg_error_o              (),
    .user_rsvd_o               (),
    .rdata_i                   (c_rdata),
    .rvalid_i                  (c_rvalid),
    .rerror_i                  (2'b00),
    .compound_txn_in_progress_o(),
    .readback_en_i             (prim_mubi_pkg::MuBi4False),
    .readback_error_o          (),
    .wr_collision_i            (1'b0),
    .write_pending_i           (1'b0)
  );

  // APB: SETUP (psel) then ACCESS (psel & penable, pready is always 1 in the
  // vendor block). The adapter's request is granted in the ACCESS cycle; read
  // data is registered and returned one cycle later.
  logic c_access_q, c_rvalid_q;
  logic [31:0] c_rdata_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      c_access_q <= 1'b0;
      c_rvalid_q <= 1'b0;
      c_rdata_q  <= '0;
    end else begin
      c_rvalid_q <= 1'b0;
      if (c_access_q) begin
        c_access_q <= 1'b0;
        if (!c_we) begin
          c_rvalid_q <= 1'b1;
          c_rdata_q  <= u_apb.prdata;
        end
      end else if (c_req) begin
        c_access_q <= 1'b1;
      end
    end
  end

  assign c_gnt    = c_access_q;
  assign c_rvalid = c_rvalid_q;
  assign c_rdata  = c_rdata_q;

  assign u_apb.paddr   = 32'({c_addr, 2'b00});
  assign u_apb.pprot   = '0;
  assign u_apb.psel    = c_req;
  assign u_apb.penable = c_access_q;
  assign u_apb.pwrite  = c_we;
  assign u_apb.pwdata  = c_wdata;
  assign u_apb.pstrb   = '1;

  logic unused;
  assign unused = ^{u_axi.rresp, u_axi.rlast, u_axi.rid, u_axi.ruser, u_axi.bresp, u_axi.bid,
                    u_axi.buser, u_apb.pready, u_apb.pslverr, u_psram.irq_o, m_addr_q[0]};

endmodule : psram_tlul
