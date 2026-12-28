// Small TRNG core without debug, should be safe to use in prod.

// !!!IMPORTANT out always exposes entropy, and technically it can be used twice in row, i.e. when new
// entropy is not accumulated yet. Module above should control when to take snapshots of out, as it
// should take less LUTs then reset here.
//
// Health: mini_health_rct (SP 800-90B Repetition Count Test) between the bank and the FIFO, with a
// build-time cutoff of 80, which should should notice stuck generator quite fast,
// i.e. there will be no outputs with bad entropy, and build-time alarm policy (RCT_AUTO_RECOVER):
//   0  sticky: on alarm no more bits enter the FIFO, rdy stays low and health_fail stays high until
//      rst_n. The bits already in the FIFO stay readable through `out`; don't use them -- check
//      health_fail together with rdy.
//   1  gated only while the stuck run lasts; health_fail is high for exactly that time.

module mini_trng_core_wo_debug #(
  parameter int       OUT              = 512,
  parameter bit       RCT_AUTO_RECOVER = 1'b0
) (
  input  logic           req, clk, rst_n,

  output logic [OUT-1:0] out,
  output logic           rdy,
  output logic           health_fail // high on error
);

  logic bit_ent, valid_ent;

  mini_entropy_bank ent_bank(
    .clk(clk), .rst_n(rst_n), .run(1'b1),
    .en('1), .sample_div(8'd1),
    .bit_out(bit_ent), .bit_valid(valid_ent)
  );

  // can put here von_neuman debias (basic xoring 2 consecutive samples is present in ent_bank)

  logic fifo_valid, fifo_bit, rct_failing;

  mini_health_rct #(
    .AUTO_RECOVER (RCT_AUTO_RECOVER),
    .CUTOFF       (80) //should notice stuck generator quite fast, i.e. there will be no outputs with bad entropy
  ) u_rct (
    .clk(clk), .rst_n(rst_n), .cutoff(8'd0),   // ignored, CUTOFF is fixed
    .in_valid(valid_ent), .in_bit(bit_ent),
    .out_valid(fifo_valid), .out_bit(fifo_bit),
    .fail(), .fail_sticky(), .failing(rct_failing), .run_len()
  );

  assign health_fail = rct_failing;

  localparam int LOG_OUT = $clog2(OUT);
  localparam int CW      = LOG_OUT + 3 + 1; // x8 overflow
  logic [CW-1:0] cnt;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)                        cnt <= '0;
    else if (req)                      cnt <= CW'(fifo_valid);
    else if (fifo_valid && !cnt[CW-1]) cnt <= cnt + 1'b1;   // saturate at OUT << 3
  end

  assign rdy = cnt[CW-1] && !rct_failing;

  logic [OUT-1:0] out_fifo;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)          out_fifo <= '0;
    else if (fifo_valid) out_fifo <= {out_fifo[OUT-2:0], out_fifo[OUT-1] ^ fifo_bit};
  end

  assign out = out_fifo;

endmodule : mini_trng_core_wo_debug
