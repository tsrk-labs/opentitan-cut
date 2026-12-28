// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// ICS55 replacement for TRNG_small's mini_ro_trng (same module name and
// ports, see vendor/README.md).
//
// Silicon: NUM_RO free-running rings, each a NAND2 (enable) plus an even
// number of inverters, built from directly instantiated ICS55 cells with
// `keep` so synthesis cannot collapse them (Phase 0 flow/ro_probe: the loops
// survive Yosys, P&R, STA (one disabled arc per ring), LVS and DRC). Ring
// lengths follow the original prime list {3,3,3,5,7,11,13} stages.
//
// Simulation (VERILATOR): combinational loops do not oscillate, so each ring
// is a per-ring LFSR stepped on the system clock (see the model below). This
// gives a functional stream for the downstream logic; it says nothing about
// the entropy of the real rings.
//
// Xilinx FPGA (ICS55_XILINX, Vivado build only): the same rings from LUT1
// inverters and a LUT2 NAND, DONT_TOUCH, as in ~/Projects/PUF and the
// original TRNG_small FPGA core. The XDC sets ALLOW_COMBINATORIAL_LOOPS on
// the ring nets.

module mini_ro_trng #(
  parameter int NUM_RO = 7
) (
  input  logic              run,
  input  logic [NUM_RO-1:0] en,
  output logic [NUM_RO-1:0] phase,
  output logic              xor_out
);

  localparam int NUM_INV_LIST [7] = '{3, 3, 3, 5, 7, 11, 13};

`ifdef VERILATOR
  // ---- simulation model ----------------------------------------------------
  // Combinational loops do not oscillate in simulation. Each ring is a
  // 32-bit Galois LFSR stepped on the system clock (trng_sim_pkg::clk, driven
  // by trng_edn in simulation only), a ring-specific number
  // of steps per cycle; phase = LFSR bit 0, held while run == 0. Clocked, so
  // the test bench needs no --timing. It models function, not entropy.
  for (genvar gi = 0; gi < NUM_RO; gi++) begin : g_ring
    logic [31:0] lfsr;
    initial lfsr = 32'hACE1_0000 + 32'(gi * 7919 + 1);
    always_ff @(posedge trng_sim_pkg::clk) begin
      if (run) begin
        logic [31:0] l;
        l = lfsr;
        for (int k = 0; k <= gi % 3; k++) l = {1'b0, l[31:1]} ^ (l[0] ? 32'hA300_0001 : 32'h0);
        lfsr <= l;
      end
    end
    assign phase[gi] = lfsr[0];
  end
`elsif ICS55_XILINX
  // ---- Xilinx LUT rings ----------------------------------------------------
  for (genvar gi = 0; gi < NUM_RO; gi++) begin : g_ring
    localparam int Stages = NUM_INV_LIST[gi];
    (* DONT_TOUCH = "yes" *) logic [Stages-1:0] n;
    (* DONT_TOUCH = "yes" *) LUT2 #(.INIT(4'b0111)) u_en (   // NAND
      .O(n[0]), .I0(run), .I1(n[Stages-1]));
    for (genvar gj = 1; gj < Stages; gj++) begin : g_inv
      (* DONT_TOUCH = "yes" *) LUT1 #(.INIT(2'b01)) u_inv (.O(n[gj]), .I0(n[gj-1]));
    end
    assign phase[gi] = n[Stages-1];
  end
`else
  // ---- ICS55 cells --------------------------------------------------------
  // Same functions and pins in both PDK generations; the ring frequency differs.
`ifdef ICS55_PDK_V1
  `define ICS55_RO_NAND NAND2X1H7R
  `define ICS55_RO_INV  INVX1H7R
`else
  `define ICS55_RO_NAND NAND2X1_9TSVT
  `define ICS55_RO_INV  INVX1_9TSVT
`endif
  for (genvar gi = 0; gi < NUM_RO; gi++) begin : g_ring
    // Total inverting stages = NUM_INV_LIST[gi] (odd): 1 NAND + even INVs.
    localparam int Stages = NUM_INV_LIST[gi];
    (* keep *) logic [Stages-1:0] n;
    (* keep *) `ICS55_RO_NAND u_en (.Y(n[0]), .A(run), .B(n[Stages-1]));
    for (genvar gj = 1; gj < Stages; gj++) begin : g_inv
      (* keep *) `ICS55_RO_INV u_inv (.Y(n[gj]), .A(n[gj-1]));
    end
    assign phase[gi] = n[Stages-1];
  end
  `undef ICS55_RO_NAND
  `undef ICS55_RO_INV
`endif

  assign xor_out = ^(phase & en);

endmodule : mini_ro_trng
