// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// sysctrl: the small system-control block that replaces OpenTitan's
// rstmgr/pwrmgr/otp_ctrl/alert_handler in top_ics55 (docs/arch_spec.md §5).
//
//  * Resets: rst_por_no = pad reset, asynchronously asserted, synchronously
//    released. rst_sys_no = rst_por_no AND NOT rv_dm's ndmreset request
//    (rv_dm and the JTAG DTM stay on rst_por_no).
//  * OTP-key responders for OTBN and the Ibex ICache: ack one cycle after the
//    request with fixed key/nonce (no OTP in this build).
//  * One prim_alert_receiver per alert source; sticky W1C status bits. No
//    escalation.
//  * Registers: CHIP_ID, SCRATCH, BOOT_MODE, ALERT_STATUS, ALERT_INTEG,
//    RESET_INFO (docs/arch_spec.md §5; C offsets in sw/include/sysctrl_regs.h).

module sysctrl
  import tlul_pkg::*;
#(
  parameter int unsigned NumAlerts = 1,
  parameter logic [31:0] ChipId    = 32'h1C55_0001,
  parameter otp_ctrl_pkg::otbn_key_t   OtbnKey   = '0,
  parameter otp_ctrl_pkg::otbn_nonce_t OtbnNonce = '0,
  parameter otp_ctrl_pkg::sram_key_t   SramKey   = '0,
  parameter otp_ctrl_pkg::sram_nonce_t SramNonce = '0
) (
  input  logic clk_i,
  input  logic rst_ni,            // pad reset (asynchronous)

  output logic rst_por_no,        // synchronised pad reset
  output logic rst_sys_no,        // system reset (also asserted by ndmreset)
  input  logic ndmreset_req_i,    // rv_dm non-debug-module reset request

  input  logic boot_mode_i,       // strap pin (asynchronous)

  // Register interface
  input  tl_h2d_t tl_i,
  output tl_d2h_t tl_o,

  // OTP key responders
  input  otp_ctrl_pkg::otbn_otp_key_req_t otbn_otp_key_i,
  output otp_ctrl_pkg::otbn_otp_key_rsp_t otbn_otp_key_o,
  input  otp_ctrl_pkg::sram_otp_key_req_t icache_otp_key_i,
  output otp_ctrl_pkg::sram_otp_key_rsp_t icache_otp_key_o,

  // Alerts
  input  prim_alert_pkg::alert_tx_t [NumAlerts-1:0] alert_tx_i,
  output prim_alert_pkg::alert_rx_t [NumAlerts-1:0] alert_rx_o
);

  ////////////
  // Resets //
  ////////////

  logic rst_por_n;
  prim_flop_2sync #(
    .Width(1),
    .ResetValue(1'b0)
  ) u_por_sync (
    .clk_i,
    .rst_ni,
    .d_i(1'b1),
    .q_o(rst_por_n)
  );
  assign rst_por_no = rst_por_n;

  // The system reset follows the POR and is additionally held while rv_dm
  // requests a non-debug-module reset (a flop output: glitch-free).
  logic rst_sys_q;
  always_ff @(posedge clk_i or negedge rst_por_n) begin
    if (!rst_por_n) rst_sys_q <= 1'b0;
    else            rst_sys_q <= ~ndmreset_req_i;
  end
  assign rst_sys_no = rst_sys_q;

  ///////////////////////
  // OTP key responders //
  ///////////////////////

  logic otbn_ack_q, icache_ack_q;
  always_ff @(posedge clk_i or negedge rst_sys_q) begin
    if (!rst_sys_q) begin
      otbn_ack_q   <= 1'b0;
      icache_ack_q <= 1'b0;
    end else begin
      otbn_ack_q   <= otbn_otp_key_i.req   & ~otbn_ack_q;
      icache_ack_q <= icache_otp_key_i.req & ~icache_ack_q;
    end
  end

  assign otbn_otp_key_o = '{
    ack:        otbn_ack_q,
    key:        OtbnKey,
    nonce:      OtbnNonce,
    seed_valid: 1'b1
  };
  assign icache_otp_key_o = '{
    ack:        icache_ack_q,
    key:        SramKey,
    nonce:      SramNonce,
    seed_valid: 1'b1
  };

  ////////////
  // Alerts //
  ////////////

  logic [NumAlerts-1:0] alert_evt, integ_fail;
  for (genvar i = 0; i < NumAlerts; i++) begin : gen_alert_rx
    prim_alert_receiver #(
      .AsyncOn(1'b0)
    ) u_alert_rx (
      .clk_i,
      .rst_ni      (rst_sys_q),
      .init_trig_i (prim_mubi_pkg::MuBi4False),
      .ping_req_i  (1'b0),
      .ping_ok_o   (),
      .integ_fail_o(integ_fail[i]),
      .alert_o     (alert_evt[i]),
      .alert_rx_o  (alert_rx_o[i]),
      .alert_tx_i  (alert_tx_i[i])
    );
  end

  ///////////////
  // Registers //
  ///////////////

  localparam int RegAw = 5;
  localparam logic [RegAw-1:0] AddrChipId      = 5'h00;
  localparam logic [RegAw-1:0] AddrScratch     = 5'h04;
  localparam logic [RegAw-1:0] AddrBootMode    = 5'h08;
  localparam logic [RegAw-1:0] AddrAlertStatus = 5'h0c;
  localparam logic [RegAw-1:0] AddrAlertInteg  = 5'h10;
  localparam logic [RegAw-1:0] AddrResetInfo   = 5'h14;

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
    .rst_ni      (rst_por_n),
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

  logic boot_mode_s;
  prim_flop_2sync #(
    .Width(1)
  ) u_boot_mode_sync (
    .clk_i,
    .rst_ni(rst_por_n),
    .d_i   (boot_mode_i),
    .q_o   (boot_mode_s)
  );

  // Sticky reset cause: bit 0 = power-on/pad reset, bit 1 = ndmreset.
  logic [31:0]          scratch_q;
  logic [NumAlerts-1:0] alert_status_q, alert_integ_q;
  logic [1:0]           reset_info_q;

  always_ff @(posedge clk_i or negedge rst_por_n) begin
    if (!rst_por_n) begin
      scratch_q      <= '0;
      alert_status_q <= '0;
      alert_integ_q  <= '0;
      reset_info_q   <= 2'b01;
    end else begin
      if (we && addr == AddrScratch) scratch_q <= wdata;
      alert_status_q <= (alert_status_q &
                         ~((we && addr == AddrAlertStatus) ? wdata[NumAlerts-1:0] : '0)) |
                        alert_evt;
      alert_integ_q  <= (alert_integ_q &
                         ~((we && addr == AddrAlertInteg) ? wdata[NumAlerts-1:0] : '0)) |
                        integ_fail;
      reset_info_q   <= (reset_info_q &
                         ~((we && addr == AddrResetInfo) ? wdata[1:0] : 2'b00)) |
                        {ndmreset_req_i, 1'b0};
    end
  end

  always_comb begin
    rdata   = '0;
    reg_err = 1'b0;
    unique case (addr)
      AddrChipId:      rdata = ChipId;
      AddrScratch:     rdata = scratch_q;
      AddrBootMode:    rdata = {31'b0, boot_mode_s};
      AddrAlertStatus: rdata = 32'(alert_status_q);
      AddrAlertInteg:  rdata = 32'(alert_integ_q);
      AddrResetInfo:   rdata = {30'b0, reset_info_q};
      default:         reg_err = re | we;
    endcase
  end

  logic unused_be;
  assign unused_be = ^be;

endmodule : sysctrl
