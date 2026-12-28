// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Behavioural model of an AP Memory APS6408L(-3OBM) octal DDR (Xccela/OPI)
// PSRAM, for Verilator (--timing) simulation. Written from the datasheet
// (Rev. 3.7, sections 8.1-8.7, tables 3-6 and 16); the figures were not
// available, so the exact latency origin is an assumption (marked ASSUME).
//
// Implemented:
//   00h/20h sync read / linear burst read, 80h/A0h sync write / linear burst
//   write (no wrap: every access in this SoC is one 8-byte burst), 40h/C0h mode
//   register read/write (MR0, MR4, MR8 R/W; MR1, MR2, MR3 read-only), FFh
//   global reset.
//   Instruction: latched on the 1st CLK rising edge (2nd edge ignored).
//   Address: 3rd..6th edges (A3, A2, A1, A0), byte address.
//   Read: DQS driven low from the address phase on (preamble); after LC
//   latency clocks the data bytes come one per CLK edge, edge-aligned with
//   DQS toggling (byte 0 with the DQS rising edge). Variable latency with no
//   refresh collision (LC, never pushed out) unless RefreshEvery > 0.
//   Write: after WLC latency clocks, one byte per CLK edge; DQS/DM high masks
//   the byte. Register writes: latency 1.
//
// ASSUME: "LC latency cycles" are counted in full CLK cycles after the last
// address edge (3rd CLK falling edge): byte 0 is driven at the rising edge of
// CLK number 3 + LC (CLK 1 = instruction). The same origin is used for WLC
// (byte 0 sampled at the rising edge of CLK 3 + WLC) and register writes
// (WLC = 1). The ROM takes the controller latency settings from the flash
// header, so a different silicon origin is fixable without a ROM change.

module psram_opi_model #(
  parameter int unsigned SizeBytes    = 8 * 1024 * 1024,
  // Inject a refresh push-out (latency LC*2) on every Nth read; 0 = never.
  parameter int unsigned RefreshEvery = 0,
  parameter int unsigned Verbose      = 0   // 1: transactions, 2: every edge
) (
  input  logic       ck,
  input  logic       ce_n,
  input  logic [7:0] dq_i,     // from the controller (valid when it drives)
  input  logic       dqs_i,    // DM from the controller during writes
  output logic [7:0] dq_o,
  output logic       dq_oe,
  output logic       dqs_o,
  output logic       dqs_oe
);

  // ---- state -----------------------------------------------------------------
  logic [7:0] mem [int unsigned];
  logic [7:0] mr0, mr4, mr8;

  function automatic int unsigned rl_code_to_lc(logic [2:0] c);
    case (c)
      3'b000: return 3;
      3'b001: return 4;
      3'b010: return 5;
      3'b011: return 6;
      3'b100: return 7;
      default: return 5;
    endcase
  endfunction

  function automatic int unsigned wl_code_to_wlc(logic [2:0] c);
    case (c)
      3'b000: return 3;
      3'b100: return 4;
      3'b010: return 5;
      3'b110: return 6;
      3'b001: return 7;
      default: return 5;
    endcase
  endfunction

  function automatic logic [7:0] mr_read(logic [7:0] ma);
    case (ma)
      8'h00: return mr0;
      8'h01: return {1'b0, 2'b00, 5'b01101};          // vendor APM
      8'h02: return {1'b1, 2'b00, 2'b10, 3'b011};     // good die, gen 3, 64 Mb
      8'h03: return {1'b0, 1'b1, 1'b1, 5'b0};         // 3 V part, fast refresh
      8'h04: return mr4;
      8'h08: return mr8;
      default: return 8'h00;
    endcase
  endfunction

  task automatic reset_regs();
    mr0 = 8'b0000_1001;   // variable latency, LC code 010 (5), half drive
    mr4 = 8'b0100_0000;   // WLC code 010 (5)
    mr8 = 8'b0000_0000;
  endtask

  initial reset_regs();

  // ---- transaction tracking -----------------------------------------------------
  int unsigned edge_n;        // CLK edges since CE# fell (0 = 1st rising)
  logic [7:0]  inst;
  logic [31:0] addr;
  int unsigned data_start;    // first data edge
  int unsigned reads_seen;
  logic        is_read, is_write, is_mrr, is_mrw;

  initial begin
    dq_o   = '0;
    dq_oe  = 1'b0;
    dqs_o  = 1'b0;
    dqs_oe = 1'b0;
    reads_seen = 0;
  end

  always @(negedge ce_n) begin
    edge_n  = 0;
    inst    = '0;
    addr    = '0;
    is_read = 1'b0; is_write = 1'b0; is_mrr = 1'b0; is_mrw = 1'b0;
  end

  always @(posedge ce_n) begin
    dq_oe  = 1'b0;
    dqs_oe = 1'b0;
    dqs_o  = 1'b0;
    if (Verbose && edge_n != 0)
      $display("[psram] %0t end inst=%02h addr=%08h edges=%0d", $time, inst, addr, edge_n);
  end

  always @(ck) begin
    if (!ce_n) begin
      int unsigned e;
      e = edge_n;
      edge_n = edge_n + 1;
      if (Verbose > 1)
        $display("[psram] %0t edge %0d ck=%0b dq_i=%02h dqs_i=%0b", $time, e, ck, dq_i, dqs_i);
      if (e == 0) begin
        inst     = dq_i;
        is_read  = (dq_i == 8'h00) || (dq_i == 8'h20);
        is_write = (dq_i == 8'h80) || (dq_i == 8'hA0);
        is_mrr   = (dq_i == 8'h40);
        is_mrw   = (dq_i == 8'hC0);
        if (dq_i == 8'hFF) reset_regs();
      end else if (e >= 2 && e <= 5) begin
        addr = {addr[23:0], dq_i};
        if (e == 5) begin
          // ASSUME (see header): byte 0 at the rising edge of CLK 3 + L,
          // i.e. edge index 2*(2 + L) = 4 + 2*L.
          if (is_read || is_mrr) begin
            int unsigned lc;
            lc = rl_code_to_lc(mr0[4:2]);
            if (mr0[5]) lc = 2 * lc;                          // fixed latency
            else if (is_read && RefreshEvery != 0) begin
              reads_seen++;
              if (reads_seen % RefreshEvery == 0) lc = 2 * lc; // push-out
            end
            data_start = 4 + 2 * lc;
            // Preamble: DQS driven low from the next CLK rising edge.
            dqs_oe = 1'b0;
          end else if (is_write) begin
            data_start = 4 + 2 * wl_code_to_wlc(mr4[7:5]);
          end else if (is_mrw) begin
            data_start = 4 + 2 * 1;
          end
          if (Verbose)
            $display("[psram] %0t inst=%02h addr=%08h data@edge %0d", $time, inst, addr,
                     data_start);
        end
      end else if (e >= 6) begin
        if (is_read || is_mrr) begin
          if (e == 6) begin
            dqs_oe = 1'b1;
            dqs_o  = 1'b0;
          end
          if (e >= data_start) begin
            int unsigned k;
            k = e - data_start;
            dq_oe = 1'b1;
            dq_o  = is_mrr ? mr_read(addr[7:0]) :
                    (mem.exists((addr + k) % SizeBytes) ? mem[(addr + k) % SizeBytes] : 8'hXX);
            dqs_o = (k % 2 == 0);   // byte 0 with DQS rising
          end
        end else if (is_write && e >= data_start) begin
          int unsigned k;
          k = e - data_start;
          if (!dqs_i) mem[(addr + k) % SizeBytes] = dq_i;
          if (Verbose)
            $display("[psram] %0t wr[%08h] = %02h%s", $time, addr + k, dq_i,
                     dqs_i ? " (masked)" : "");
        end else if (is_mrw && e == data_start) begin
          case (addr[7:0])
            8'h00: mr0 = dq_i;
            8'h04: mr4 = dq_i;
            8'h08: mr8 = dq_i;
            default: ;
          endcase
          if (Verbose) $display("[psram] %0t MR%0d <= %02h", $time, addr[7:0], dq_i);
        end
      end
    end
  end

  // Uninitialised reads return X in Verilator as 0; make them visible instead.
  function automatic void preload(int unsigned a, logic [7:0] d);
    mem[a % SizeBytes] = d;
  endfunction

endmodule : psram_opi_model
