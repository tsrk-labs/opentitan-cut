// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Simulation-only TL-UL protocol checkers (OpenTitan tlul_assert) on the
// point-to-point TL-UL links of top_ics55 that do not go through the crossbar
// (the crossbar ports are covered by xbar_main_bind.sv).
// EndpointType follows tlgen's convention (the device side of each link); in
// simulation all protocol properties are checked either way.

module top_ics55_bind;
  // Ibex data port -> cheriot_mem_sys (tag sideband carried separately).
  bind top_ics55 tlul_assert #(.EndpointType("Device")) tlul_assert_ibex_cored (
    .clk_i (clk_i), .rst_ni(rst_sys_n), .h2d(tl_ibex_cored_h2d), .d2h(tl_ibex_cored_d2h));
  // Ibex TRVK revocation-bitmap reads -> cheriot_mem_sys.
  bind top_ics55 tlul_assert #(.EndpointType("Device")) tlul_assert_ibex_revbm (
    .clk_i (clk_i), .rst_ni(rst_sys_n), .h2d(tl_ibex_revbm_h2d), .d2h(tl_ibex_revbm_d2h));
  // cheriot_mem_sys -> meta SRAM.
  bind top_ics55 tlul_assert #(.EndpointType("Device")) tlul_assert_meta_sram (
    .clk_i (clk_i), .rst_ni(rst_sys_n), .h2d(tl_meta_h2d), .d2h(tl_meta_d2h));
  // JTAG DTM -> rv_dm DMI window.
  bind top_ics55 tlul_assert #(.EndpointType("Device")) tlul_assert_jtag_dmi (
    .clk_i (clk_i), .rst_ni(rst_por_n), .h2d(tl_dbg_h2d), .d2h(tl_dbg_d2h));
endmodule
