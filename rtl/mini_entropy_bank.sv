//  Smaller version on entropy_bank. Samples entropy and passes ahead.
//  Right now only ro's are kept, but more sources can be added as needed. 
//  MRO should be more resistant to freq attack, so maybe we can add them later. 

module mini_entropy_bank #(
  parameter int N_RO          = 7  // single rings, ro_trng prime table [0..N_RO-1]
) (
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 run,           // 0 freezes the RO/MRO rings without a full reset
  input  logic [N_RO-1:0]      en,
  input  logic [7:0]           sample_div,    // clocks per output bit
  output logic                 bit_valid,
  output logic                 bit_out
);
  // --- The ring array ------------------------------------------------------
  // Always oscillating (only reset stops it); src_en masks the XOR tree.
  logic [N_RO-1:0] ro_phase;
  logic            ro_xor;

  mini_ro_trng #(
    .NUM_RO (N_RO)
  ) u_ro (
    .run     (rst_n && run),
    .en      (en[N_RO-1:0]),
    .phase   (ro_phase),
    .xor_out (ro_xor)
  );

  logic noise;
  assign noise = ro_xor;

  // --- Sampling ------------------------------------------------------------
  // sample div is dynamic for testing, will be hardwired in prod, so synthesizer should optimize it out
  // if values of LUTs are high i would have hardwired it here, as i dont believe in GOWIN synthesizer

  localparam int CtrW = 8;
  logic [CtrW-1:0] div_lim;
  logic [CtrW-1:0] div_ctr;
  logic            tick;

  assign div_lim = (sample_div == 8'd0) ? 8'd1 : sample_div;

  // >= rather than ==: sample_div can change mid-count when the host rewrites
  // ctrl, and a counter left above the new limit must still tick.
  assign tick = (div_ctr >= div_lim - 1'b1);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)    div_ctr <= '0;
    else if (tick) div_ctr <= '0;
    else           div_ctr <= div_ctr + 1'b1;
  end

  // metastability avoidance, technically can be avoided if checked how it performs without it
  logic noise_meta, noise_sync, noise_prev;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      noise_meta <= 1'b0;
      noise_sync <= 1'b0;
    end else begin
      noise_meta <= noise;
      noise_sync <= noise_meta;
    end
  end


  // noise_sync holds a real ring sample only from the 2nd clock after reset (warm[1]). The XOR
  // debias needs two real samples, so the first tick after that only loads noise_prev (primed).
  // Without this the first bit after reset is noise_sync ^ 0, i.e. the raw sample: with run=0
  // the parked rings give a constant ro_xor = ^en (1 for en=7F), and that single 1 then
  // circulates in the core's rotating FIFO forever instead of the expected all-zero words.
  logic [1:0] warm;
  logic       primed;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) warm <= '0;
    else        warm <= {warm[0], 1'b1};
  end

  // here we have already debias as noise_prev ^ noise_sync. Technically can be avoided if we trust in our ro's.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      noise_prev <= 1'b0;
      primed     <= 1'b0;
      bit_valid  <= 1'b0;
      bit_out    <= 1'b0;
    end else begin
      bit_valid <= 1'b0;
      if (tick && warm[1]) begin
        noise_prev <= noise_sync;
        primed     <= 1'b1;
        if (primed) begin
          bit_out   <= noise_sync ^ noise_prev;
          bit_valid <= 1'b1;
        end
      end
    end
  end

endmodule : mini_entropy_bank
