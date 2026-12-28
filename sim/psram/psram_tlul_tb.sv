// cocotb test bench: psram_tlul (ECOS controller) + APS6408L behavioural model.
`include "tl_port.svh"

module psram_tlul_tb (
  input  logic clk_i,
  input  logic rst_ni,
  `TL_FLAT_PORTS(mem_),
  `TL_FLAT_PORTS(cfg_)
);
  tlul_pkg::tl_h2d_t mem_h2d, cfg_h2d;
  tlul_pkg::tl_d2h_t mem_d2h, cfg_d2h;
  `TL_FLAT_CONNECT(mem_, mem_h2d, mem_d2h);
  `TL_FLAT_CONNECT(cfg_, cfg_h2d, cfg_d2h);

  logic       ck, ce_n, dqs_c, dqs_c_oe, dqs_m, dqs_m_oe, dq_m_oe;
  logic [7:0] dq_c, dq_c_oe, dq_m;

  psram_tlul u_dut (
    .clk_i, .rst_ni,
    .mem_tl_i(mem_h2d), .mem_tl_o(mem_d2h),
    .cfg_tl_i(cfg_h2d), .cfg_tl_o(cfg_d2h),
    .psram_clk_o   (ck),
    .psram_ce_no   (ce_n),
    .psram_dq_o    (dq_c),
    .psram_dq_oe_o (dq_c_oe),
    .psram_dq_i    (dq_m_oe ? dq_m : dq_c),
    .psram_dqs_o   (dqs_c),
    .psram_dqs_oe_o(dqs_c_oe),
    .psram_dqs_i   (dqs_m_oe ? dqs_m : 1'b0)
  );

  psram_opi_model #(.Verbose(0)) u_psram (
    .ck, .ce_n,
    .dq_i (dq_c),
    .dqs_i(dqs_c_oe ? dqs_c : 1'b0),
    .dq_o (dq_m), .dq_oe(dq_m_oe),
    .dqs_o(dqs_m), .dqs_oe(dqs_m_oe)
  );
endmodule
