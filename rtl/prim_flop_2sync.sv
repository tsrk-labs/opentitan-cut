// ICS55 two-flop synchroniser: prim_generic's, plus a delay cell between the two flops.
//
// With nothing between the flops, data can arrive before the second flop's hold time, and ECC's
// hold repair skips some of these nets (uart -0.020 ns, OTBN -0.026 ns, docs/MIGRATION_LESSONS.md
// §9). The delay comes off the metastability settling time, a few tenths of a ns out of a cycle.
// Synthesis only: simulation uses prim_generic, which models CDC delay.
module prim_flop_2sync #(
  parameter int               Width      = 16,
  parameter logic [Width-1:0] ResetValue = '0,
  parameter bit               EnablePrimCdcRand = 1  // simulation only
) (
  input                    clk_i,
  input                    rst_ni,
  input        [Width-1:0] d_i,
  output logic [Width-1:0] q_o
);

  logic [Width-1:0] intq, intq_dly;
  logic unused_param;
  assign unused_param = EnablePrimCdcRand;

  prim_flop #(
    .Width(Width),
    .ResetValue(ResetValue)
  ) u_sync_1 (
    .clk_i,
    .rst_ni,
    .d_i(d_i),
    .q_o(intq)
  );

`ifdef ICS55_PDK_V1
  assign intq_dly = intq;
`else
  for (genvar i = 0; i < Width; i++) begin : gen_dly
    (* keep *) DEL2X0P5_9TSVT u_dly (
      .A(intq[i]),
      .Y(intq_dly[i])
    );
  end
`endif

  prim_flop #(
    .Width(Width),
    .ResetValue(ResetValue)
  ) u_sync_2 (
    .clk_i,
    .rst_ni,
    .d_i(intq_dly),
    .q_o
  );

endmodule
