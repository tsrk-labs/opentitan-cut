// Repetition Count Test, NIST SP 800-90B (2018) 4.4.1. Adapted from ../TRNG/rtl/health_rct/health_rct.sv
// for the mini core at 125 MHz.
//
// Sits between mini_entropy_bank and the rotating XOR FIFO, i.e. on the bank's bit_out: the 2-FF
// synchronized ring XOR after the bank's s[n]^s[n-1] difference. Testing there rather than on the
// sampled ring itself catches both ways the rings can die: a stuck ring XOR (raw constant ->
// all-0 difference) and one locked to the sample clock so it toggles every sample (raw 0101.. ->
// all-1 difference). An RCT on the raw sample would miss the second.
//
// == Cutoff C ==
// 90B: C = 1 + ceil(-log2(alpha) / H), alpha per sample. At 125 MHz the per-sample alpha has to
// come from a per-lifetime false-alarm budget, not 90B's 2^-20 (C = 21 would alarm ~100x/s at
// sample_div=1). Measured on the 50 MHz sweep's x1 diff streams (exactly this bit_out stream, results/sweep/rct_run_lengths.md,
// 134 Mbit per divider): p(1) = 0.485..0.505, H_mcv 0.958..0.999, 1st-order Markov H 0.938..0.996,
// longest run 26..31. With H = 0.8 assumed and C = 80: P(run reaches C) ~ 2^-63 per bit,
// 125e6 bit/s (div=1) -> ~1 false alarm per 2700 years; a stuck source is caught after C bits
// (0.64 us at div=1 = the shipped wo_debug setting, 5.1 us at div=8). C <= 255 (8-bit counter, saturating).
//
// == Parameters (build time) ==
//   AUTO_RECOVER = 0  strict 90B: the first alarm gates out_valid until rst_n.
//   AUTO_RECOVER = 1  out_valid is gated only while the offending run lasts: from its C-th sample
//                     until the first differing sample, which is forwarded and re-arms the test.
//                     (../TRNG instead resets the test 8 clocks after an alarm; with a stuck
//                     source that re-forwards C-1 stuck samples every time. Not 90B compliant.)
//   CUTOFF > 0        C fixed at build time, the `cutoff` port is ignored (prod).
//   CUTOFF = 0        C from the `cutoff` port, registered (debug ctrl). Values < 2 act as 2.
//
// == Timing ==
// The alarm is rep_cnt >= C-1 on a repeat (== original's rep_cnt+1 >= C), with C-1 a register or
// constant, so the gating path is in_bit -> compare -> AND -> out_valid with no adder in it.
//
// == Outputs ==
// out_valid/out_bit lag in_valid/in_bit by one clock (out_valid gated as above).
// fail        pulses once per run that reaches C (also in sticky mode after the first alarm, and
//             whatever the caller does with out_valid) -- count it for statistics.
// fail_sticky any alarm since rst_n.
// failing     out_valid is being gated now: = fail_sticky (AUTO_RECOVER=0), or "the current run
//             has reached C" (AUTO_RECOVER=1).
// run_len     length of the current run, saturating at 255 (debug: longest-run tracking).

module mini_health_rct #(
  parameter bit AUTO_RECOVER = 1'b0,
  parameter int CUTOFF       = 0       // 2..255 = build-time C; 0 = use the cutoff port
) (
  input  logic       clk,
  input  logic       rst_n,
  input  logic [7:0] cutoff,
  input  logic       in_valid,
  input  logic       in_bit,
  output logic       out_valid,
  output logic       out_bit,
  output logic       fail,
  output logic       fail_sticky,
  output logic       failing,
  output logic [7:0] run_len
);

  // ---- C - 1 ------------------------------------------------------------------
  logic [7:0] lim;

  generate
    if (CUTOFF > 0) begin : g_fixed
      // C clamped to 2..255 (no elaboration-time assert, to keep Gowin's front end happy)
      localparam int LIM = (CUTOFF < 2) ? 1 : (CUTOFF > 255) ? 254 : CUTOFF - 1;
      assign lim = 8'(LIM);
    end else begin : g_port
      // Registered: cutoff comes from a ctrl register and changes rarely; one clock of the old
      // value is harmless. Reset to the most lenient limit.
      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) lim <= 8'd254;
        else        lim <= (cutoff < 8'd2) ? 8'd1 : cutoff - 8'd1;
      end
    end
  endgenerate

  // ---- run tracking -----------------------------------------------------------
  logic       have_last, last_bit, run_hit;
  logic [7:0] rep_cnt;
  logic       is_repeat, trip, gate;

  assign is_repeat = have_last && (in_bit == last_bit);
  assign trip      = is_repeat && (rep_cnt >= lim);          // this sample makes the run >= C
  assign gate      = AUTO_RECOVER ? trip : (fail_sticky || trip);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      have_last   <= 1'b0;
      last_bit    <= 1'b0;
      rep_cnt     <= 8'd1;
      run_hit     <= 1'b0;
      fail        <= 1'b0;
      fail_sticky <= 1'b0;
      out_valid   <= 1'b0;
      out_bit     <= 1'b0;
    end else begin
      fail      <= 1'b0;
      out_valid <= 1'b0;
      if (in_valid) begin
        have_last   <= 1'b1;
        last_bit    <= in_bit;
        rep_cnt     <= !is_repeat ? 8'd1 : (rep_cnt == 8'hFF) ? rep_cnt : rep_cnt + 8'd1;
        run_hit     <= trip;
        fail        <= trip && !run_hit;
        fail_sticky <= fail_sticky || trip;
        out_bit     <= in_bit;
        out_valid   <= !gate;
      end
    end
  end

  assign failing = AUTO_RECOVER ? run_hit : fail_sticky;
  assign run_len = rep_cnt;

endmodule : mini_health_rct
