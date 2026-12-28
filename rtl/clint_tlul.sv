// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Single-hart CLINT with the standard SiFive/RISC-V layout, so that the
// CHERIoT RTOS generic driver (sdk/include/platform/generic-riscv/
// platform-timer.hh) works unchanged:
//   0x0000 MSIP        bit 0 -> irq_software_o
//   0x4000 MTIMECMP    low word,  0x4004 high word (reset: all ones)
//   0xBFF8 MTIME       low word,  0xBFFC high word (+1 every clk_i cycle)
// irq_timer_o = (mtime >= mtimecmp).

module clint_tlul
  import tlul_pkg::*;
(
  input  logic    clk_i,
  input  logic    rst_ni,
  input  tl_h2d_t tl_i,
  output tl_d2h_t tl_o,
  output logic    irq_software_o,
  output logic    irq_timer_o
);

  localparam int RegAw = 16;
  localparam logic [RegAw-1:0] AddrMsip      = 16'h0000;
  localparam logic [RegAw-1:0] AddrMtimecmpL = 16'h4000;
  localparam logic [RegAw-1:0] AddrMtimecmpH = 16'h4004;
  localparam logic [RegAw-1:0] AddrMtimeL    = 16'hBFF8;
  localparam logic [RegAw-1:0] AddrMtimeH    = 16'hBFFC;

  logic             re, we, reg_err;
  logic [RegAw-1:0] addr;
  logic [31:0]      wdata, rdata;
  logic [3:0]       be;

  tlul_adapter_reg #(
    .CmdIntgCheck     (1),
    .EnableRspIntgGen (1),
    .EnableDataIntgGen(1),
    .RegAw            (RegAw),
    .AccessLatency    (0)
  ) u_reg_if (
    .clk_i,
    .rst_ni,
    .tl_i,
    .tl_o,
    .en_ifetch_i (prim_mubi_pkg::MuBi4False),
    .intg_error_o(),
    .re_o        (re),
    .we_o        (we),
    .addr_o      (addr),
    .wdata_o     (wdata),
    .be_o        (be),
    .busy_i      (1'b0),
    .rdata_i     (rdata),
    .error_i     (reg_err)
  );

  logic        msip_q;
  logic [63:0] mtime_q, mtimecmp_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      msip_q     <= 1'b0;
      mtime_q    <= '0;
      mtimecmp_q <= '1;
    end else begin
      if (we && addr == AddrMsip) msip_q <= wdata[0];
      if (we && addr == AddrMtimecmpL) mtimecmp_q[31:0]  <= wdata;
      if (we && addr == AddrMtimecmpH) mtimecmp_q[63:32] <= wdata;
      // A software write to MTIME takes precedence over the increment.
      if (we && addr == AddrMtimeL)      mtime_q <= {mtime_q[63:32], wdata};
      else if (we && addr == AddrMtimeH) mtime_q <= {wdata, mtime_q[31:0]};
      else                               mtime_q <= mtime_q + 64'd1;
    end
  end

  always_comb begin
    rdata   = '0;
    reg_err = 1'b0;
    unique case (addr)
      AddrMsip:      rdata = {31'b0, msip_q};
      AddrMtimecmpL: rdata = mtimecmp_q[31:0];
      AddrMtimecmpH: rdata = mtimecmp_q[63:32];
      AddrMtimeL:    rdata = mtime_q[31:0];
      AddrMtimeH:    rdata = mtime_q[63:32];
      default:       reg_err = re | we;
    endcase
  end

  // Registered compare: keeps the 64-bit comparator off the bus timing path.
  logic irq_timer_q;
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) irq_timer_q <= 1'b0;
    else         irq_timer_q <= (mtime_q >= mtimecmp_q);
  end

  assign irq_software_o = msip_q;
  assign irq_timer_o    = irq_timer_q;

  logic unused_be;
  assign unused_be = ^be;

endmodule : clint_tlul
