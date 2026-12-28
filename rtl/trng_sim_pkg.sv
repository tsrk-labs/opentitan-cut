// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
// Simulation only (VERILATOR): the clock that steps the ring-oscillator model
// in mini_ro_trng.sv. Driven by trng_edn. Not used in synthesis.
package trng_sim_pkg;
`ifdef VERILATOR
  logic clk;
`endif
endpackage
