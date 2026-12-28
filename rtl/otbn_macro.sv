// OTBN as top_ics55 uses it, and as the hard macro (flow/otbn_v2). Unused inputs are tied off,
// unused outputs are left open, and the EDN and OTP clocks are the system clock.
//
// - Both TL-UL directions are registered, so the slow instruction SRAM read ends at a flop
//   inside the macro. Cost: 2 more cycles per bus access; one request at a time per register.
// - The masking accelerator (MAI) is left out (FeatStubMai): 0.08 mm2 of cells. OTBN code that
//   writes a MAI register stops with MAI_SOFTWARE_ERROR, so use code written without it.
module otbn_macro (
  input  logic                              clk_i,
  input  logic                              rst_ni,
  input  tlul_pkg::tl_h2d_t                 tl_i,
  output tlul_pkg::tl_d2h_t                 tl_o,
  output logic                              intr_done_o,
  input  prim_alert_pkg::alert_rx_t [1:0]   alert_rx_i,
  output prim_alert_pkg::alert_tx_t [1:0]   alert_tx_o,
  output edn_pkg::edn_req_t                 edn_rnd_o,
  input  edn_pkg::edn_rsp_t                 edn_rnd_i,
  output edn_pkg::edn_req_t                 edn_urnd_o,
  input  edn_pkg::edn_rsp_t                 edn_urnd_i,
  output otp_ctrl_pkg::otbn_otp_key_req_t   otbn_otp_key_o,
  input  otp_ctrl_pkg::otbn_otp_key_rsp_t   otbn_otp_key_i
);
  tlul_pkg::tl_h2d_t tl_h2d;
  tlul_pkg::tl_d2h_t tl_d2h;

  tlul_fifo_sync #(
    .ReqPass (1'b0),
    .RspPass (1'b0),
    .ReqDepth(1),
    .RspDepth(1)
  ) u_tl_reg (
    .clk_i,
    .rst_ni,
    .tl_h_i     (tl_i),
    .tl_h_o     (tl_o),
    .tl_d_o     (tl_h2d),
    .tl_d_i     (tl_d2h),
    .spare_req_i(1'b0),
    .spare_req_o(),
    .spare_rsp_i(1'b0),
    .spare_rsp_o()
  );

  otbn #(
    .FeatStubMai(1'b1)
  ) u_otbn (
    .clk_i,
    .rst_ni,
    .tl_i            (tl_h2d),
    .tl_o            (tl_d2h),
    .idle_o          (),
    .intr_done_o,
    .alert_rx_i,
    .alert_tx_o,
    .lc_escalate_en_i(lc_ctrl_pkg::Off),
    .lc_rma_req_i    (lc_ctrl_pkg::Off),
    .lc_rma_ack_o    (),
    .ram_cfg_imem_i  (prim_ram_1p_pkg::RAM_1P_CFG_REQ_DEFAULT),
    .ram_cfg_dmem_i  (prim_ram_1p_pkg::RAM_1P_CFG_REQ_DEFAULT),
    .ram_cfg_imem_o  (),
    .ram_cfg_dmem_o  (),
    .clk_edn_i       (clk_i),
    .rst_edn_ni      (rst_ni),
    .edn_rnd_o,
    .edn_rnd_i,
    .edn_urnd_o,
    .edn_urnd_i,
    .clk_otp_i       (clk_i),
    .rst_otp_ni      (rst_ni),
    .otbn_otp_key_o,
    .otbn_otp_key_i,
    .keymgr_key_i    (keymgr_dpe_pkg::WIDE_HW_KEY_REQ_DEFAULT),
    .kmac_data_o     (),
    .kmac_data_i     (kmac_pkg::APP_RSP_DEFAULT)
  );
endmodule
