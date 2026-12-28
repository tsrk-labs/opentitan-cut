// ICS55 clock gate: the PDK integrated clock-gating cell (latch_posedge_postcontrol).
//
// Replaces prim_generic's latch + AND2. ECC's CTS (iCTS) cannot build a tree through a plain
// AND gate on the clock ("foreign_net_membership", no_clock_tree_built); it handles a
// Liberty clock_gating_integrated_cell. ICG cells are on ECC's dont-use list for inference,
// but an explicit instance survives synthesis.
// PDK v2 (default): CKGTX1_9TSVT, pins CK, E, TE (test enable), Q.
// PDK v1 (define ICS55_PDK_V1): ICGX1H7R, pins CK, E, ECK; it has no test-enable pin, so
// test_en_i is ORed into E (as in prim_generic). Avoid ICGNX3: H7CR ss_cworst_m40 Liberty
// lacks it (docs/old/plan.md §1.3).
module prim_clock_gating #(
  parameter bit NoFpgaGate = 1'b0,    // no function on ASIC
  parameter bit FpgaBufGlobal = 1'b1  // no function on ASIC
) (
  input  logic clk_i,
  input  logic en_i,
  input  logic test_en_i,
  output logic clk_o
);

`ifdef ICS55_PDK_V1
  ICGX1H7R u_icg (
    .CK (clk_i),
    .E  (en_i | test_en_i),
    .ECK(clk_o)
  );
`else
  CKGTX1_9TSVT u_icg (
    .CK(clk_i),
    .E (en_i),
    .TE(test_en_i),
    .Q (clk_o)
  );
`endif

endmodule
