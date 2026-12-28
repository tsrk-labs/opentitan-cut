// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// Xilinx 7-series BSCANE2 front end for jtag_dtm_sync (BscanTap = 1):
// USER3 = DTMCS, USER4 = DMI. The FPGA's own TAP (IR length 6, USER3 = 0x22,
// USER4 = 0x23) owns the IR; CAPTURE/SHIFT/UPDATE/RESET/TCK/TDI are common
// to all chains, SEL tells which user register is selected.
//
// Only the Vivado build defines ICS55_XILINX. Elsewhere (Verilator lint and
// simulation) the outputs are tied off so the BscanTap generate branch still
// elaborates.

module jtag_bscan_tap_xilinx (
  output logic tck_o,
  output logic tdi_o,
  output logic reset_o,
  output logic capture_o,
  output logic shift_o,
  output logic update_o,
  output logic sel_dtmcs_o,
  output logic sel_dmi_o,
  input  logic tdo_i
);

`ifdef ICS55_XILINX
  BSCANE2 #(
    .JTAG_CHAIN(3)
  ) u_bscan_dtmcs (
    .CAPTURE(capture_o),
    .DRCK   (),
    .RESET  (reset_o),
    .RUNTEST(),
    .SEL    (sel_dtmcs_o),
    .SHIFT  (shift_o),
    .TCK    (tck_o),
    .TDI    (tdi_o),
    .TMS    (),
    .TDO    (tdo_i),
    .UPDATE (update_o)
  );

  BSCANE2 #(
    .JTAG_CHAIN(4)
  ) u_bscan_dmi (
    .CAPTURE(),
    .DRCK   (),
    .RESET  (),
    .RUNTEST(),
    .SEL    (sel_dmi_o),
    .SHIFT  (),
    .TCK    (),
    .TDI    (),
    .TMS    (),
    .TDO    (tdo_i),
    .UPDATE ()
  );
`else
  assign tck_o       = 1'b0;
  assign tdi_o       = 1'b0;
  assign reset_o     = 1'b0;
  assign capture_o   = 1'b0;
  assign shift_o     = 1'b0;
  assign update_o    = 1'b0;
  assign sel_dtmcs_o = 1'b0;
  assign sel_dmi_o   = 1'b0;
  logic unused_tdo;
  assign unused_tdo = tdo_i;
`endif

endmodule : jtag_bscan_tap_xilinx
