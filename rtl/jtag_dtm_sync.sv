// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Single-clock JTAG Debug Transport Module (RISC-V debug spec 0.13 DTM) with a
// TL-UL host port towards rv_dm's DMI window (rv_dm UseDmiInterface=1).
//
// Functionally the same as OpenTitan's tlul_jtag_dtm (PULP dmi_jtag + DMI to
// TL-UL), but the TAP is not clocked by TCK. TCK, TMS, TDI and TRST_N are
// synchronised to clk_i and the TAP advances on the detected TCK edges, so the
// whole design stays in one clock domain (ECC signs off one clock).
// Requirement: TCK <= clk_i / 8 (each TCK level must last >= 4 clk_i cycles).
//
// TAP: IR length 5. IDCODE 0x01 (selected after Test-Logic-Reset), DTMCS 0x10,
// DMIACCESS 0x11, everything else BYPASS. DR/IR capture, shift and update
// happen on the TCK rising edge in the respective state; TDO changes on the
// TCK falling edge.
//
// BscanTap = 1 (Xilinx FPGA only): the pin TAP is replaced by the FPGA's own
// TAP through two BSCANE2 user chains, USER3 = DTMCS and USER4 = DMI
// (jtag_bscan_tap_xilinx). The DTMCS/DMI registers and the TL-UL path are the
// same. The BSCANE2 signals are synchronised to clk_i like the pins; the
// FPGA TAP samples our TDO at the TCK falling edge, so TDO comes straight
// from the shift register (valid a few clk_i cycles after the rising edge).
// Requirement: TCK <= clk_i / 16. OpenOCD: irlen 6, riscv set_ir dtmcs 0x22,
// riscv set_ir dmi 0x23 (7-series).

module jtag_dtm_sync
  import tlul_pkg::*;
#(
  parameter logic [31:0] IdcodeValue     = 32'h0000_0001,
  // DMI word-address bits (rv_dm's dbg window has 128 words).
  parameter int unsigned NumDmiWordAbits = 7,
  // 1: Xilinx BSCANE2 front end (jtag_i unused, jtag_o.tdo_oe = 0).
  parameter bit          BscanTap        = 1'b0
) (
  input  logic                clk_i,
  input  logic                rst_ni,
  input  jtag_pkg::jtag_req_t jtag_i,
  output jtag_pkg::jtag_rsp_t jtag_o,
  output tl_h2d_t             tl_h2d_o,
  input  tl_d2h_t             tl_d2h_i
);

  // Front-end outputs used by the DTM registers below.
  logic tdi_s;                          // TDI, valid with shift_dr / shift_ir
  logic capture_dr, shift_dr, update_dr, tlr;
  logic idcode_sel, dtmcs_sel, dmi_sel, bypass_sel;
  logic tck_fall;                       // pin TAP: TDO update strobe
  logic in_shift_ir;                    // pin TAP: TDO from the IR shift register
  logic ir_shift_tdo;                   // pin TAP: IR shift register LSB
  logic tdo_oe_d;                       // pin TAP: TDO driven (Shift-IR/DR)
  logic bscan_sel_dmi, bscan_tdo;       // BSCANE2: chain select, TDO to the FPGA TAP

  if (!BscanTap) begin : gen_pin_tap
    ///////////////////////////////
    // Pin synchronisation, edges //
    ///////////////////////////////

    logic tck_s, tms_s, trst_n_s;
    prim_flop_2sync #(
      .Width(4),
      .ResetValue(4'b0000)
    ) u_sync (
      .clk_i,
      .rst_ni,
      .d_i({jtag_i.tck, jtag_i.tms, jtag_i.tdi, jtag_i.trst_n}),
      .q_o({tck_s, tms_s, tdi_s, trst_n_s})
    );

    logic tck_q;
    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (!rst_ni) tck_q <= 1'b0;
      else         tck_q <= tck_s;
    end
    logic tck_rise;
    assign tck_rise = tck_s & ~tck_q;
    assign tck_fall = ~tck_s & tck_q;

    // TRST_N (optional pin): synchronous TAP reset after synchronisation.
    logic tap_rst;
    assign tap_rst = ~trst_n_s;

    ////////////////
    // TAP states //
    ////////////////

    typedef enum logic [3:0] {
      TestLogicReset, RunTestIdle,
      SelectDrScan, CaptureDr, ShiftDr, Exit1Dr, PauseDr, Exit2Dr, UpdateDr,
      SelectIrScan, CaptureIr, ShiftIr, Exit1Ir, PauseIr, Exit2Ir, UpdateIr
    } tap_state_e;

    tap_state_e tap_q, tap_d;

    always_comb begin
      tap_d = tap_q;
      unique case (tap_q)
        TestLogicReset: tap_d = tms_s ? TestLogicReset : RunTestIdle;
        RunTestIdle:    tap_d = tms_s ? SelectDrScan   : RunTestIdle;
        SelectDrScan:   tap_d = tms_s ? SelectIrScan   : CaptureDr;
        CaptureDr:      tap_d = tms_s ? Exit1Dr        : ShiftDr;
        ShiftDr:        tap_d = tms_s ? Exit1Dr        : ShiftDr;
        Exit1Dr:        tap_d = tms_s ? UpdateDr       : PauseDr;
        PauseDr:        tap_d = tms_s ? Exit2Dr        : PauseDr;
        Exit2Dr:        tap_d = tms_s ? UpdateDr       : ShiftDr;
        UpdateDr:       tap_d = tms_s ? SelectDrScan   : RunTestIdle;
        SelectIrScan:   tap_d = tms_s ? TestLogicReset : CaptureIr;
        CaptureIr:      tap_d = tms_s ? Exit1Ir        : ShiftIr;
        ShiftIr:        tap_d = tms_s ? Exit1Ir        : ShiftIr;
        Exit1Ir:        tap_d = tms_s ? UpdateIr       : PauseIr;
        PauseIr:        tap_d = tms_s ? Exit2Ir        : PauseIr;
        Exit2Ir:        tap_d = tms_s ? UpdateIr       : ShiftIr;
        UpdateIr:       tap_d = tms_s ? SelectDrScan   : RunTestIdle;
        default:        tap_d = TestLogicReset;
      endcase
    end

    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (!rst_ni)       tap_q <= TestLogicReset;
      else if (tap_rst)  tap_q <= TestLogicReset;
      else if (tck_rise) tap_q <= tap_d;
    end

    // One-cycle action strobes (at the TCK rising edge, in the current state).
    logic capture_ir, shift_ir, update_ir;
    assign capture_dr = tck_rise && tap_q == CaptureDr;
    assign shift_dr   = tck_rise && tap_q == ShiftDr;
    assign update_dr  = tck_rise && tap_q == UpdateDr;
    assign capture_ir = tck_rise && tap_q == CaptureIr;
    assign shift_ir   = tck_rise && tap_q == ShiftIr;
    assign update_ir  = tck_rise && tap_q == UpdateIr;
    assign tlr        = tap_rst || (tck_rise && tap_q == TestLogicReset);

    ////////
    // IR //
    ////////

    typedef enum logic [4:0] {
      IrIdcode    = 5'h01,
      IrDtmcs     = 5'h10,
      IrDmiAccess = 5'h11,
      IrBypass    = 5'h1f
    } ir_e;

    logic [4:0] ir_q, ir_shift_q;
    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (!rst_ni) begin
        ir_q       <= IrIdcode;
        ir_shift_q <= '0;
      end else if (tlr) begin
        ir_q       <= IrIdcode;
        ir_shift_q <= '0;
      end else begin
        if (capture_ir) ir_shift_q <= 5'b00001;
        if (shift_ir)   ir_shift_q <= {tdi_s, ir_shift_q[4:1]};
        if (update_ir)  ir_q       <= ir_shift_q;
      end
    end

    assign idcode_sel = ir_q == IrIdcode;
    assign dtmcs_sel  = ir_q == IrDtmcs;
    assign dmi_sel    = ir_q == IrDmiAccess;
    assign bypass_sel = !(idcode_sel || dtmcs_sel || dmi_sel);

    assign in_shift_ir   = tap_q == ShiftIr;
    assign ir_shift_tdo  = ir_shift_q[0];
    assign tdo_oe_d      = tap_q inside {ShiftIr, ShiftDr};
    assign bscan_sel_dmi = 1'b0;
  end else begin : gen_bscan_tap
    // BSCANE2 chains (the FPGA TAP owns the IR).
    logic b_tck, b_tdi, b_reset, b_capture, b_shift, b_update, b_sel_dtmcs, b_sel_dmi;
    jtag_bscan_tap_xilinx u_bscan (
      .tck_o      (b_tck),
      .tdi_o      (b_tdi),
      .reset_o    (b_reset),
      .capture_o  (b_capture),
      .shift_o    (b_shift),
      .update_o   (b_update),
      .sel_dtmcs_o(b_sel_dtmcs),
      .sel_dmi_o  (b_sel_dmi),
      .tdo_i      (bscan_tdo)
    );

    // Synchronise everything; act on the TCK rising edge with the values
    // sampled one clk_i cycle before it (TCK still low: state decodes, SEL
    // and TDI are stable there, they change after the rising edge or at the
    // falling edge).
    logic [7:0] b_s, b_q;
    prim_flop_2sync #(
      .Width(8),
      .ResetValue(8'b0)
    ) u_sync (
      .clk_i,
      .rst_ni,
      .d_i({b_tck, b_tdi, b_reset, b_capture, b_shift, b_update, b_sel_dtmcs, b_sel_dmi}),
      .q_o(b_s)
    );
    always_ff @(posedge clk_i or negedge rst_ni) begin
      if (!rst_ni) b_q <= '0;
      else         b_q <= b_s;
    end
    logic tck_s, tck_q, tck_rise;
    logic q_tdi, q_reset, q_capture, q_shift, q_update, q_sel_dtmcs, q_sel_dmi;
    assign tck_s = b_s[7];
    assign {tck_q, q_tdi, q_reset, q_capture, q_shift, q_update, q_sel_dtmcs, q_sel_dmi} = b_q;
    assign tck_rise = tck_s & ~tck_q;

    assign tdi_s      = q_tdi;
    assign dtmcs_sel  = q_sel_dtmcs;
    assign dmi_sel    = q_sel_dmi;
    assign idcode_sel = 1'b0;
    assign bypass_sel = !(q_sel_dtmcs || q_sel_dmi);
    assign capture_dr = tck_rise && q_capture;
    assign shift_dr   = tck_rise && q_shift;
    assign update_dr  = tck_rise && q_update;
    assign tlr        = b_s[5] || q_reset;   // Test-Logic-Reset (level)
    assign tck_fall   = 1'b0;
    assign in_shift_ir  = 1'b0;
    assign ir_shift_tdo = 1'b0;

    assign tdo_oe_d      = 1'b0;
    assign bscan_sel_dmi = q_sel_dmi;

    logic unused_bscan;
    assign unused_bscan = ^{jtag_i};
  end

  ////////////////////////////
  // DMI state and transfer //
  ////////////////////////////

  typedef enum logic [1:0] {
    DmiNoError = 2'h0, DmiReserved = 2'h1, DmiOpFailed = 2'h2, DmiBusy = 2'h3
  } dmi_error_e;

  typedef enum logic [2:0] { Idle, Read, WaitRead, Write, WaitWrite } dmi_state_e;

  localparam int unsigned DmiW = NumDmiWordAbits + 32 + 2;

  dmi_state_e  state_q, state_d;
  dmi_error_e  error_q, error_d;
  logic [NumDmiWordAbits-1:0] addr_q, addr_d;
  logic [31:0] data_q, data_d;

  // DMI shift register fields (address | data | op).
  logic [DmiW-1:0] dmi_dr_q;
  logic [NumDmiWordAbits-1:0] dr_addr;
  logic [31:0]                dr_data;
  logic [1:0]                 dr_op;
  assign {dr_addr, dr_data, dr_op} = dmi_dr_q;

  // DTMCS register.
  logic [31:0] dtmcs_q;
  logic dtmcs_dmireset, dtmcs_dmihardreset;
  assign dtmcs_dmireset     = dtmcs_q[16];
  assign dtmcs_dmihardreset = dtmcs_q[17];

  logic dmi_clear;
  assign dmi_clear = tlr || (dtmcs_sel && update_dr && dtmcs_dmihardreset);

  // TL-UL host (one request at a time).
  logic req_valid, req_ready, rsp_valid, rsp_err;
  logic [31:0] rsp_rdata;

  logic busy_now, op_failed;
  always_comb begin
    state_d   = state_q;
    error_d   = error_q;
    addr_d    = addr_q;
    data_d    = data_q;
    req_valid = 1'b0;
    busy_now  = 1'b0;
    op_failed = 1'b0;

    if (dmi_clear) begin
      state_d = Idle;
      error_d = DmiNoError;
      addr_d  = '0;
      data_d  = '0;
    end else begin
      unique case (state_q)
        Idle: begin
          if (dmi_sel && update_dr && error_q == DmiNoError) begin
            addr_d = dr_addr;
            data_d = dr_data;
            if (dr_op == 2'd1)      state_d = Read;   // DTM_READ
            else if (dr_op == 2'd2) state_d = Write;  // DTM_WRITE
          end
        end
        Read: begin
          req_valid = 1'b1;
          if (req_ready) state_d = WaitRead;
        end
        Write: begin
          req_valid = 1'b1;
          if (req_ready) state_d = WaitWrite;
        end
        WaitRead: begin
          if (rsp_valid) begin
            if (rsp_err) begin
              data_d    = 32'hDEAD_BEEF;
              op_failed = 1'b1;
            end else begin
              data_d = rsp_rdata;
            end
            state_d = Idle;
          end
        end
        WaitWrite: begin
          if (rsp_valid) begin
            op_failed = rsp_err;
            state_d   = Idle;
          end
        end
        default: state_d = Idle;
      endcase

      // A new access before the previous one finished, or a capture while a
      // read is still outstanding: sticky busy (debugger retries with more
      // Run-Test/Idle cycles after dmireset).
      if (dmi_sel && update_dr && state_q != Idle) busy_now = 1'b1;
      if (dmi_sel && capture_dr && state_q inside {Read, WaitRead}) busy_now = 1'b1;
      if (busy_now && error_q == DmiNoError) error_d = DmiBusy;
      if (op_failed && error_q == DmiNoError) error_d = DmiOpFailed;
      if (dtmcs_sel && update_dr && dtmcs_dmireset) error_d = DmiNoError;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= Idle;
      error_q <= DmiNoError;
      addr_q  <= '0;
      data_q  <= '0;
    end else begin
      state_q <= state_d;
      error_q <= error_d;
      addr_q  <= addr_d;
      data_q  <= data_d;
    end
  end

  ///////////////////////
  // Data registers    //
  ///////////////////////

  logic [31:0] idcode_q;
  logic        bypass_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      idcode_q <= IdcodeValue;
      bypass_q <= 1'b0;
      dtmcs_q  <= '0;
      dmi_dr_q <= '0;
    end else if (tlr) begin
      idcode_q <= IdcodeValue;
      bypass_q <= 1'b0;
      dtmcs_q  <= '0;
      dmi_dr_q <= '0;
    end else begin
      if (capture_dr) begin
        if (idcode_sel) idcode_q <= IdcodeValue;
        if (bypass_sel) bypass_q <= 1'b0;
        if (dtmcs_sel) begin
          dtmcs_q <= {14'b0,
                      1'b0,                      // dmihardreset
                      1'b0,                      // dmireset
                      1'b0,
                      3'd1,                      // idle: 1 cycle in Run-Test/Idle
                      error_q,                   // dmistat
                      6'(NumDmiWordAbits),       // abits
                      4'd1};                     // version 0.13
        end
        if (dmi_sel) begin
          dmi_dr_q <= {addr_q, data_q,
                       (error_q == DmiNoError && !busy_now) ? DmiNoError : DmiBusy};
        end
      end
      if (shift_dr) begin
        if (idcode_sel) idcode_q <= {tdi_s, idcode_q[31:1]};
        if (bypass_sel) bypass_q <= tdi_s;
        if (dtmcs_sel)  dtmcs_q  <= {tdi_s, dtmcs_q[31:1]};
        if (dmi_sel)    dmi_dr_q <= {tdi_s, dmi_dr_q[DmiW-1:1]};
      end
    end
  end

  ///////////
  // TDO   //
  ///////////

  logic tdo_d, tdo_q, tdo_oe_q;
  always_comb begin
    if (in_shift_ir) begin
      tdo_d = ir_shift_tdo;
    end else begin
      unique case (1'b1)
        idcode_sel: tdo_d = idcode_q[0];
        dtmcs_sel:  tdo_d = dtmcs_q[0];
        dmi_sel:    tdo_d = dmi_dr_q[0];
        default:    tdo_d = bypass_q;
      endcase
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      tdo_q    <= 1'b0;
      tdo_oe_q <= 1'b0;
    end else if (tck_fall) begin
      tdo_q    <= tdo_d;
      tdo_oe_q <= tdo_oe_d;
    end
  end

  // BSCANE2: straight from the register LSB (the FPGA TAP samples it at the
  // TCK falling edge and muxes by SEL).
  assign bscan_tdo = bscan_sel_dmi ? dmi_dr_q[0] : dtmcs_q[0];

  assign jtag_o.tdo    = BscanTap ? 1'b0 : tdo_q;
  assign jtag_o.tdo_oe = BscanTap ? 1'b0 : tdo_oe_q;

  ///////////////////////
  // DMI -> TL-UL host //
  ///////////////////////

  tlul_adapter_host #(
    .MAX_REQS(1),
    .EnableDataIntgGen(1)
  ) u_tlul_host (
    .clk_i,
    .rst_ni,
    .req_i        (req_valid),
    .gnt_o        (req_ready),
    .addr_i       (top_pkg::TL_AW'({addr_q, 2'b00})),
    .we_i         (state_q == Write),
    .wdata_i      (data_q),
    .wdata_intg_i ('0),
    .be_i         ({top_pkg::TL_DBW{1'b1}}),
    .user_rsvd_i  ('0),
    .instr_type_i (prim_mubi_pkg::MuBi4False),
    .valid_o      (rsp_valid),
    .rdata_o      (rsp_rdata),
    .rdata_intg_o (),
    .err_o        (rsp_err),
    .intg_err_o   (),
    .tl_o         (tl_h2d_o),
    .tl_i         (tl_d2h_i)
  );

endmodule : jtag_dtm_sync
