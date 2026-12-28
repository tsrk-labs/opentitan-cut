// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// trng_edn: the user's TRNG_small core (mini_trng_core_wo_debug, 512-bit
// words, SP 800-90B repetition count test) behind
//   * NumEndpoints EDN-protocol endpoints (edn_pkg::edn_req_t/edn_rsp_t, the
//     interface OTBN and rv_core_ibex use towards OpenTitan's EDN), and
//   * a TL-UL register port for software (CHERIoT RTOS entropy driver).
// It replaces entropy_src + csrng + edn in top_ics55.
//
// Data path: when the core reports a full 512-bit word (rdy) and the buffer
// is empty, the word is copied into a 16 x 32-bit buffer and the core is
// restarted (req). Each EDN ack or DATA register read pops one 32-bit word.
// Register reads have priority; EDN endpoints are served round-robin.
// edn_fips = health was OK when the word was taken. A health failure is
// sticky in the core (RCT_AUTO_RECOVER=0): no new words, consumers stall,
// STATUS.HEALTH_FAIL is set until reset.
//
// Registers (byte offsets):
//   0x00 STATUS  RO  bit0 DATA_VALID (a word is available), bit1 HEALTH_FAIL,
//                    bit2 FIPS (health OK for the buffered word)
//   0x04 DATA    RO  next 32-bit word; reading pops it (reads 0 if empty)
//   0x08 CTRL    RW  bit0 INTR_EN (intr_o = DATA_VALID & INTR_EN)

module trng_edn
  import tlul_pkg::*;
#(
  parameter int unsigned NumEndpoints = 3
) (
  input  logic    clk_i,
  input  logic    rst_ni,
  input  tl_h2d_t tl_i,
  output tl_d2h_t tl_o,
  input  edn_pkg::edn_req_t [NumEndpoints-1:0] edn_i,
  output edn_pkg::edn_rsp_t [NumEndpoints-1:0] edn_o,
  output logic    intr_o
);

  localparam int unsigned Words = 16;
  localparam int unsigned WIdxW = $clog2(Words);

  //////////
  // Core //
  //////////

`ifdef VERILATOR
  // Clock for the ring-oscillator simulation model (mini_ro_trng.sv).
  always_comb trng_sim_pkg::clk = clk_i;
`endif

  logic         core_req, core_rdy, core_fail;
  logic [511:0] core_out;

  mini_trng_core_wo_debug #(
    .OUT             (512),
    .RCT_AUTO_RECOVER(1'b0)
  ) u_core (
    .req        (core_req),
    .clk        (clk_i),
    .rst_n      (rst_ni),
    .out        (core_out),
    .rdy        (core_rdy),
    .health_fail(core_fail)
  );

  ////////////
  // Buffer //
  ////////////

  logic [Words-1:0][31:0] buf_q;
  logic [WIdxW:0]         left_q;    // words left in the buffer
  logic                   fips_q;
  logic                   buf_valid;
  logic                   pop;

  assign buf_valid = (left_q != '0);
  // Refill only when empty and the core has a fresh word; the same cycle
  // restarts the core's accumulation.
  assign core_req  = !buf_valid && core_rdy;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      buf_q  <= '0;
      left_q <= '0;
      fips_q <= 1'b0;
    end else if (core_req) begin
      buf_q  <= core_out;
      left_q <= (WIdxW + 1)'(Words);
      fips_q <= !core_fail;
    end else if (pop) begin
      left_q <= left_q - 1'b1;
    end
  end

  logic [31:0] cur_word;
  assign cur_word = buf_q[left_q[WIdxW-1:0]];   // left_q==16 -> index 0

  ///////////////
  // Registers //
  ///////////////

  localparam int RegAw = 4;
  logic             re, we, reg_err;
  logic [RegAw-1:0] addr;
  logic [31:0]      wdata, rdata;
  logic [3:0]       be;

  tlul_adapter_reg #(
    .CmdIntgCheck     (1),
    .EnableRspIntgGen (1),
    .EnableDataIntgGen(1),
    .RegAw            (RegAw),
    .AccessLatency    (0)
  ) u_reg_if (
    .clk_i,
    .rst_ni,
    .tl_i,
    .tl_o,
    .en_ifetch_i (prim_mubi_pkg::MuBi4False),
    .intg_error_o(),
    .re_o        (re),
    .we_o        (we),
    .addr_o      (addr),
    .wdata_o     (wdata),
    .be_o        (be),
    .busy_i      (1'b0),
    .rdata_i     (rdata),
    .error_i     (reg_err)
  );

  logic intr_en_q;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)                   intr_en_q <= 1'b0;
    else if (we && addr == 4'h8)   intr_en_q <= wdata[0];
  end

  logic reg_pop;
  assign reg_pop = re && addr == 4'h4 && buf_valid;

  always_comb begin
    rdata   = '0;
    reg_err = 1'b0;
    unique case (addr)
      4'h0:    rdata = {29'b0, fips_q & buf_valid, core_fail, buf_valid};
      4'h4:    rdata = buf_valid ? cur_word : 32'h0;
      4'h8:    rdata = {31'b0, intr_en_q};
      default: reg_err = re | we;
    endcase
  end

  assign intr_o = buf_valid & intr_en_q;

  ///////////////////
  // EDN endpoints //
  ///////////////////

  // Round-robin grant among requesting endpoints, only when the buffer holds a
  // word and software is not reading it this cycle.
  logic [NumEndpoints-1:0] ep_req, ep_gnt;
  logic [$clog2(NumEndpoints > 1 ? NumEndpoints : 2)-1:0] rr_q;

  for (genvar i = 0; i < NumEndpoints; i++) begin : gen_req
    assign ep_req[i] = edn_i[i].edn_req;
  end

  // Fixed-priority pick over the request vector rotated to start at rr_q.
  always_comb begin
    logic found;
    ep_gnt = '0;
    found  = 1'b0;
    if (buf_valid && !reg_pop) begin
      for (int unsigned k = 0; k < NumEndpoints; k++) begin
        for (int unsigned j = 0; j < NumEndpoints; j++) begin
          if (!found && j == (int'(rr_q) + k) % NumEndpoints && ep_req[j]) begin
            ep_gnt[j] = 1'b1;
            found     = 1'b1;
          end
        end
      end
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      rr_q <= '0;
    end else if (|ep_gnt) begin
      for (int unsigned k = 0; k < NumEndpoints; k++) begin
        if (ep_gnt[k]) rr_q <= ($bits(rr_q))'((k + 1) % NumEndpoints);
      end
    end
  end

  assign pop = reg_pop || (|ep_gnt);

  // Ack + data in the grant cycle, and the data then held per endpoint until
  // its next grant: consumers (prim_edn_req -> prim_sync_reqack_data with
  // DataSrc2Dst=0) sample edn_bus a few cycles after the ack, after the
  // request/acknowledge synchroniser, as with OpenTitan's EDN
  // (assertion SyncReqAckDataHoldDst2Src*).
  logic [NumEndpoints-1:0][31:0] ep_data_q;
  logic [NumEndpoints-1:0]       ep_fips_q;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      ep_data_q <= '0;
      ep_fips_q <= '0;
    end else begin
      for (int unsigned k = 0; k < NumEndpoints; k++) begin
        if (ep_gnt[k]) begin
          ep_data_q[k] <= cur_word;
          ep_fips_q[k] <= fips_q;
        end
      end
    end
  end

  for (genvar i = 0; i < NumEndpoints; i++) begin : gen_rsp
    assign edn_o[i].edn_ack  = ep_gnt[i];
    assign edn_o[i].edn_fips = ep_gnt[i] ? fips_q : ep_fips_q[i];
    assign edn_o[i].edn_bus  = ep_gnt[i] ? cur_word : ep_data_q[i];
  end

  logic unused;
  assign unused = ^{be, wdata[31:1]};

endmodule : trng_edn
