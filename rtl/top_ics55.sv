// Copyright ot-ics55 contributors.
// SPDX-License-Identifier: Apache-2.0
//
// top_ics55: minimal CHERIoT OpenTitan-derived SoC core (doc/chip_overview.md).
// Hand-written top: tlgen crossbar (xbar_main) and ipgen rv_plic / rv_core_ibex.
//
// One clock (clk_i), one pad reset (rst_ni). Resets from sysctrl:
//   rst_por: sysctrl, JTAG DTM, rv_dm debug-module core (rst_lc_ni)
//   rst_sys: everything else; also asserted by rv_dm's ndmreset.
// All core I/O are plain unidirectional signals (pads/tristates are outside).

module top_ics55 #(
  // Simulation/FPGA only: boot ROM contents (prim_generic/prim_xilinx $readmemh).
  parameter RomInitFile = "",
  // 0: OTBN left out; its TL-UL window answers with errors. The define ICS55_NO_OTBN selects
  // this for a whole build, which then needs none of the otbn*.sv files.
`ifdef ICS55_NO_OTBN
  parameter bit EnableOtbn = 1'b0,
`else
  parameter bit EnableOtbn = 1'b1,
`endif
  // JTAG DTM front end: 0 = pin TAP (jtag_* ports), 1 = Xilinx BSCANE2 user
  // chains USER3 (DTMCS) / USER4 (DMI); the jtag_* inputs are then unused.
  parameter bit JtagBscan = 1'b0
) (
  input  logic       clk_i,
  input  logic       rst_ni,

  // Boot strap: 0 = boot from SPI NOR, 1 = UART loader.
  input  logic       boot_mode_i,

  // UART0
  input  logic       uart_rx_i,
  output logic       uart_tx_o,

  // SPI NOR flash (spi_host0)
  output logic       spi_flash_sck_o,
  output logic       spi_flash_csb_o,
  output logic [3:0] spi_flash_sd_o,
  output logic [3:0] spi_flash_sd_oe_o,
  input  logic [3:0] spi_flash_sd_i,

  // Octal DDR PSRAM
  output logic       psram_clk_o,
  output logic       psram_ce_no,
  output logic [7:0] psram_dq_o,
  output logic [7:0] psram_dq_oe_o,
  input  logic [7:0] psram_dq_i,
  output logic       psram_dqs_o,
  output logic       psram_dqs_oe_o,
  input  logic       psram_dqs_i,

  // JTAG (sampled on clk_i, TCK <= clk_i / 8)
  input  logic       jtag_tck_i,
  input  logic       jtag_tms_i,
  input  logic       jtag_tdi_i,
  input  logic       jtag_trst_ni,
  output logic       jtag_tdo_o,
  output logic       jtag_tdo_oe_o
);

  import tlul_pkg::*;
  import tl_main_pkg::*;

  ////////////////
  // Parameters //
  ////////////////

  // CHERIoT tagged window: main SRAM + PSRAM up to 0x100F_F000 (1 MiB - 4 KiB,
  // so revocation bitmap + window tags + ROM tags fill the 32 KiB meta SRAM).
  localparam logic [31:0] TaggedBase    = ADDR_SPACE_SRAM_MAIN;           // 0x1000_0000
  localparam logic [31:0] TaggedTop     = 32'h100F_F000;
  localparam int unsigned RevbmBytes    = (TaggedTop - TaggedBase) / 64;  // 16320
  localparam logic [31:0] NvmBase       = ADDR_SPACE_ROM;                 // boot ROM
  localparam logic [31:0] NvmTop        = ADDR_SPACE_ROM + ADDR_MASK_ROM + 1;
  localparam logic [31:0] BootAddr      = ADDR_SPACE_ROM;

  // Alert map (sysctrl ALERT_STATUS bit order).
  localparam int unsigned AlertIbex     = 0;   // 4: fatal_sw, recov_sw, fatal_hw, recov_hw
  localparam int unsigned AlertCheriot  = 4;
  localparam int unsigned AlertOtbn     = 5;   // 2: fatal, recov
  localparam int unsigned AlertUart     = 7;
  localparam int unsigned AlertSpiHost  = 8;
  localparam int unsigned AlertPlic     = 9;
  localparam int unsigned AlertRvDm     = 10;
  localparam int unsigned NumAlerts     = 11;

  // Interrupt IDs (rv_plic source index; 0 is reserved).
  localparam int unsigned NumIntr       = 16;

  ////////////
  // Resets //
  ////////////

  logic rst_por_n, rst_sys_n, ndmreset_req;

  /////////////
  // Signals //
  /////////////

  // Crossbar ports
  tl_h2d_t tl_corei_h2d, tl_cored_h2d, tl_tbre_h2d, tl_sba_h2d;
  tl_d2h_t tl_corei_d2h, tl_cored_d2h, tl_tbre_d2h, tl_sba_d2h;
  tl_h2d_t tl_dm_mem_h2d, tl_rom_h2d, tl_sram_h2d, tl_psram_mem_h2d, tl_revbm_h2d;
  tl_d2h_t tl_dm_mem_d2h, tl_rom_d2h, tl_sram_d2h, tl_psram_mem_d2h, tl_revbm_d2h;
  tl_h2d_t tl_uart_h2d, tl_spi_h2d, tl_sysctrl_h2d, tl_psram_cfg_h2d, tl_trng_h2d;
  tl_d2h_t tl_uart_d2h, tl_spi_d2h, tl_sysctrl_d2h, tl_psram_cfg_d2h, tl_trng_d2h;
  tl_h2d_t tl_otbn_h2d, tl_cms_regs_h2d, tl_ibex_cfg_h2d, tl_dm_regs_h2d, tl_clint_h2d;
  tl_d2h_t tl_otbn_d2h, tl_cms_regs_d2h, tl_ibex_cfg_d2h, tl_dm_regs_d2h, tl_clint_d2h;
  tl_h2d_t tl_plic_h2d;
  tl_d2h_t tl_plic_d2h;

  // Point-to-point TL-UL
  tl_h2d_t tl_ibex_cored_h2d, tl_ibex_revbm_h2d, tl_meta_h2d, tl_dbg_h2d;
  tl_d2h_t tl_ibex_cored_d2h, tl_ibex_revbm_d2h, tl_meta_d2h, tl_dbg_d2h;
  logic    cored_tag_h2d, cored_tag_d2h;

  prim_mubi_pkg::mubi4_t cheriot_ena;

  // Alerts
  prim_alert_pkg::alert_tx_t [NumAlerts-1:0] alert_tx;
  prim_alert_pkg::alert_rx_t [NumAlerts-1:0] alert_rx;

  // Interrupts
  logic [NumIntr-1:0] intr_vector;
  logic intr_uart_tx_watermark, intr_uart_tx_empty, intr_uart_rx_watermark, intr_uart_tx_done;
  logic intr_uart_rx_overflow, intr_uart_rx_frame_err, intr_uart_rx_break_err;
  logic intr_uart_rx_timeout, intr_uart_rx_parity_err;
  logic intr_spi_error, intr_spi_event, intr_otbn_done, intr_tbre_done, intr_trng;
  logic irq_external, irq_timer, irq_software, debug_req;

  // OTP keys, entropy
  otp_ctrl_pkg::otbn_otp_key_req_t otbn_otp_key_req;
  otp_ctrl_pkg::otbn_otp_key_rsp_t otbn_otp_key_rsp;
  otp_ctrl_pkg::sram_otp_key_req_t icache_otp_key_req;
  otp_ctrl_pkg::sram_otp_key_rsp_t icache_otp_key_rsp;
  edn_pkg::edn_req_t [2:0] edn_req;
  edn_pkg::edn_rsp_t [2:0] edn_rsp;

  //////////////
  // sysctrl  //
  //////////////

  sysctrl #(
    .NumAlerts(NumAlerts)
  ) u_sysctrl (
    .clk_i,
    .rst_ni,
    .rst_por_no      (rst_por_n),
    .rst_sys_no      (rst_sys_n),
    .ndmreset_req_i  (ndmreset_req),
    .boot_mode_i,
    .tl_i            (tl_sysctrl_h2d),
    .tl_o            (tl_sysctrl_d2h),
    .otbn_otp_key_i  (otbn_otp_key_req),
    .otbn_otp_key_o  (otbn_otp_key_rsp),
    .icache_otp_key_i(icache_otp_key_req),
    .icache_otp_key_o(icache_otp_key_rsp),
    .alert_tx_i      (alert_tx),
    .alert_rx_o      (alert_rx)
  );

  //////////////
  // Crossbar //
  //////////////

  xbar_main u_xbar_main (
    .clk_main_i (clk_i),
    .rst_main_ni(rst_sys_n),
    .tl_rv_core_ibex__corei_i     (tl_corei_h2d),
    .tl_rv_core_ibex__corei_o     (tl_corei_d2h),
    .tl_cheriot_mem_sys__cored_i  (tl_cored_h2d),
    .tl_cheriot_mem_sys__cored_o  (tl_cored_d2h),
    .tl_cheriot_mem_sys__tbre_i   (tl_tbre_h2d),
    .tl_cheriot_mem_sys__tbre_o   (tl_tbre_d2h),
    .tl_rv_dm__sba_i              (tl_sba_h2d),
    .tl_rv_dm__sba_o              (tl_sba_d2h),
    .tl_rv_dm__mem_o              (tl_dm_mem_h2d),
    .tl_rv_dm__mem_i              (tl_dm_mem_d2h),
    .tl_rom_o                     (tl_rom_h2d),
    .tl_rom_i                     (tl_rom_d2h),
    .tl_sram_main_o               (tl_sram_h2d),
    .tl_sram_main_i               (tl_sram_d2h),
    .tl_psram__mem_o              (tl_psram_mem_h2d),
    .tl_psram__mem_i              (tl_psram_mem_d2h),
    .tl_cheriot_mem_sys__revbm_o  (tl_revbm_h2d),
    .tl_cheriot_mem_sys__revbm_i  (tl_revbm_d2h),
    .tl_uart0_o                   (tl_uart_h2d),
    .tl_uart0_i                   (tl_uart_d2h),
    .tl_spi_host0_o               (tl_spi_h2d),
    .tl_spi_host0_i               (tl_spi_d2h),
    .tl_sysctrl_o                 (tl_sysctrl_h2d),
    .tl_sysctrl_i                 (tl_sysctrl_d2h),
    .tl_psram__cfg_o              (tl_psram_cfg_h2d),
    .tl_psram__cfg_i              (tl_psram_cfg_d2h),
    .tl_trng_o                    (tl_trng_h2d),
    .tl_trng_i                    (tl_trng_d2h),
    .tl_otbn_o                    (tl_otbn_h2d),
    .tl_otbn_i                    (tl_otbn_d2h),
    .tl_cheriot_mem_sys__regs_o   (tl_cms_regs_h2d),
    .tl_cheriot_mem_sys__regs_i   (tl_cms_regs_d2h),
    .tl_rv_core_ibex__cfg_o       (tl_ibex_cfg_h2d),
    .tl_rv_core_ibex__cfg_i       (tl_ibex_cfg_d2h),
    .tl_rv_dm__regs_o             (tl_dm_regs_h2d),
    .tl_rv_dm__regs_i             (tl_dm_regs_d2h),
    .tl_clint_o                   (tl_clint_h2d),
    .tl_clint_i                   (tl_clint_d2h),
    .tl_rv_plic_o                 (tl_plic_h2d),
    .tl_rv_plic_i                 (tl_plic_d2h),
    .scanmode_i                   (prim_mubi_pkg::MuBi4False)
  );

  /////////
  // CPU //
  /////////

  rv_core_ibex #(
    .AlertAsyncOn              ('0),
    .PMPEnable                 (1'b0),
    .MHPMCounterNum            (0),
    .CheriotRevBitmapAddrWidth ($clog2(RevbmBytes)),
    .CheriotRevBitmapBaseAddr  (ADDR_SPACE_CHERIOT_MEM_SYS__REVBM),
    .CheriotTrvkHeapBaseAddr   (TaggedBase),
    .RV32E                     (1'b0),
    .RV32M                     (ibex_pkg::RV32MFast),
    .RV32B                     (ibex_pkg::RV32BNone),
    .RV32ZC                    (ibex_pkg::RV32ZcaZcbZcmp),
    .RegFile                   (ibex_pkg::RegFileFF),
    .BranchTargetALU           (1'b0),
    .WritebackStage            (1'b1),   // required by CHERIoT (Ibex doc cheriot.rst)
    .ICache                    (1'b1),
    .ICacheECC                 (1'b0),
    .ICacheScramble            (1'b0),
    .ICacheNWays               (2),
    .BranchPredictor           (1'b0),
    .DbgTriggerEn              (1'b1),
    .DbgHwBreakNum             (2),
    .SecureIbex                (1'b0),
    .DmBaseAddr                (ADDR_SPACE_RV_DM__MEM),
    .DmAddrMask                (ADDR_MASK_RV_DM__MEM),
    .DmHaltAddr                (ADDR_SPACE_RV_DM__MEM + dm::HaltAddress[31:0]),
    .DmExceptionAddr           (ADDR_SPACE_RV_DM__MEM + dm::ExceptionAddress[31:0])
  ) u_rv_core_ibex (
    .clk_i,
    .rst_ni            (rst_sys_n),
    .clk_edn_i         (clk_i),
    .rst_edn_ni        (rst_sys_n),
    .clk_esc_i         (clk_i),
    .rst_esc_ni        (rst_sys_n),
    .rst_cpu_n_o       (),
    .ram_cfg_icache_tag_i ('{default: prim_ram_1p_pkg::RAM_1P_CFG_REQ_DEFAULT}),
    .ram_cfg_icache_tag_o (),
    .ram_cfg_icache_data_i('{default: prim_ram_1p_pkg::RAM_1P_CFG_REQ_DEFAULT}),
    .ram_cfg_icache_data_o(),
    .hart_id_i         (32'h0),
    .boot_addr_i       (BootAddr),
    .cheriot_ena_o     (cheriot_ena),
    .corei_tl_h_o      (tl_corei_h2d),
    .corei_tl_h_i      (tl_corei_d2h),
    .cored_tl_h_o      (tl_ibex_cored_h2d),
    .cored_tl_h_i      (tl_ibex_cored_d2h),
    .cored_tag_h2d_o   (cored_tag_h2d),
    .cored_tag_d2h_i   (cored_tag_d2h),
    .corerevbm_tl_o    (tl_ibex_revbm_h2d),
    .corerevbm_tl_i    (tl_ibex_revbm_d2h),
    .irq_software_i    (irq_software),
    .irq_timer_i       (irq_timer),
    .irq_external_i    (irq_external),
    .esc_tx_i          (prim_esc_pkg::ESC_TX_DEFAULT),
    .esc_rx_o          (),
    .nmi_wdog_i        (1'b0),
    .debug_req_i       (debug_req),
    .crash_dump_o      (),
    .lc_cpu_en_i       (lc_ctrl_pkg::On),
    .pwrmgr_cpu_en_i   (lc_ctrl_pkg::On),
    .pwrmgr_o          (),
    .scan_rst_ni       (1'b1),
    .scanmode_i        (prim_mubi_pkg::MuBi4False),
    .cfg_tl_d_i        (tl_ibex_cfg_h2d),
    .cfg_tl_d_o        (tl_ibex_cfg_d2h),
    .edn_o             (edn_req[2]),
    .edn_i             (edn_rsp[2]),
    .clk_otp_i         (clk_i),
    .rst_otp_ni        (rst_sys_n),
    .icache_otp_key_o  (icache_otp_key_req),
    .icache_otp_key_i  (icache_otp_key_rsp),
    .alert_rx_i        (alert_rx[AlertIbex +: 4]),
    .alert_tx_o        (alert_tx[AlertIbex +: 4])
  );

  ////////////////////////////////
  // CHERIoT memory subsystem   //
  ////////////////////////////////

  cheriot_mem_sys #(
    .AlertAsyncOn    ('0),
    .MainSramBaseAddr(TaggedBase),
    .MainSramTopAddr (TaggedTop),
    .NvmBaseAddr     (NvmBase),
    .NvmTopAddr      (NvmTop),
    .MetaSramBaseAddr(ADDR_SPACE_CHERIOT_MEM_SYS__REVBM),
    .MemSizeRevbm    (RevbmBytes)
  ) u_cheriot_mem_sys (
    .clk_i,
    .rst_ni          (rst_sys_n),
    .cheriot_ena_i   (cheriot_ena),
    .intr_tbre_done_o(intr_tbre_done),
    .alert_rx_i      (alert_rx[AlertCheriot +: 1]),
    .alert_tx_o      (alert_tx[AlertCheriot +: 1]),
    .regs_tl_d_i     (tl_cms_regs_h2d),
    .regs_tl_d_o     (tl_cms_regs_d2h),
    .cored_tl_d_i    (tl_ibex_cored_h2d),
    .cored_tag_h2d_i (cored_tag_h2d),
    .cored_tl_d_o    (tl_ibex_cored_d2h),
    .cored_tag_d2h_o (cored_tag_d2h),
    .corerevbm_tl_i  (tl_ibex_revbm_h2d),
    .corerevbm_tl_o  (tl_ibex_revbm_d2h),
    .revbm_tl_d_i    (tl_revbm_h2d),
    .revbm_tl_d_o    (tl_revbm_d2h),
    .cored_tl_h_o    (tl_cored_h2d),
    .cored_tl_h_i    (tl_cored_d2h),
    .tbre_tl_h_o     (tl_tbre_h2d),
    .tbre_tl_h_i     (tl_tbre_d2h),
    .meta_sram_tl_o  (tl_meta_h2d),
    .meta_sram_tl_i  (tl_meta_d2h)
  );

  // Meta SRAM: tags + revocation bitmap, zero-filled after reset.
  ram_tlul #(
    .Depth    (8192),
    .ZeroInit (1'b1),
    .InstrExec(1'b0)
  ) u_meta_sram (
    .clk_i,
    .rst_ni     (rst_sys_n),
    .tl_i       (tl_meta_h2d),
    .tl_o       (tl_meta_d2h),
    .init_done_o()
  );

  //////////////
  // Memories //
  //////////////

  rom_tlul #(
    .Depth      (2048),
    .MemInitFile(RomInitFile)
  ) u_rom (
    .clk_i,
    .rst_ni(rst_sys_n),
    .tl_i  (tl_rom_h2d),
    .tl_o  (tl_rom_d2h)
  );

  ram_tlul #(
    .Depth    (8192),
    .ZeroInit (1'b0),
    .InstrExec(1'b1)
  ) u_sram_main (
    .clk_i,
    .rst_ni     (rst_sys_n),
    .tl_i       (tl_sram_h2d),
    .tl_o       (tl_sram_d2h),
    .init_done_o()
  );

  psram_tlul u_psram (
    .clk_i,
    .rst_ni        (rst_sys_n),
    .mem_tl_i      (tl_psram_mem_h2d),
    .mem_tl_o      (tl_psram_mem_d2h),
    .cfg_tl_i      (tl_psram_cfg_h2d),
    .cfg_tl_o      (tl_psram_cfg_d2h),
    .psram_clk_o,
    .psram_ce_no,
    .psram_dq_o,
    .psram_dq_oe_o,
    .psram_dq_i,
    .psram_dqs_o,
    .psram_dqs_oe_o,
    .psram_dqs_i
  );

  /////////////
  // Bignum  //
  /////////////

  if (EnableOtbn) begin : gen_otbn
`ifndef ICS55_NO_OTBN
    otbn_macro u_otbn (
      .clk_i,
      .rst_ni        (rst_sys_n),
      .tl_i          (tl_otbn_h2d),
      .tl_o          (tl_otbn_d2h),
      .intr_done_o   (intr_otbn_done),
      .alert_rx_i    (alert_rx[AlertOtbn +: 2]),
      .alert_tx_o    (alert_tx[AlertOtbn +: 2]),
      .edn_rnd_o     (edn_req[0]),
      .edn_rnd_i     (edn_rsp[0]),
      .edn_urnd_o    (edn_req[1]),
      .edn_urnd_i    (edn_rsp[1]),
      .otbn_otp_key_o(otbn_otp_key_req),
      .otbn_otp_key_i(otbn_otp_key_rsp)
    );
`endif
  end else begin : gen_no_otbn
    tlul_err_resp u_otbn_err (
      .clk_i,
      .rst_ni(rst_sys_n),
      .tl_h_i(tl_otbn_h2d),
      .tl_h_o(tl_otbn_d2h)
    );
    assign intr_otbn_done           = 1'b0;
    assign alert_tx[AlertOtbn +: 2] = {2{prim_alert_pkg::ALERT_TX_DEFAULT}};
    assign edn_req[1:0]             = {2{edn_pkg::EDN_REQ_DEFAULT}};
    assign otbn_otp_key_req         = '0;
    logic unused_otbn;
    assign unused_otbn = ^{alert_rx[AlertOtbn +: 2], edn_rsp[1:0], otbn_otp_key_rsp};
  end

  trng_edn #(
    .NumEndpoints(3)
  ) u_trng (
    .clk_i,
    .rst_ni(rst_sys_n),
    .tl_i  (tl_trng_h2d),
    .tl_o  (tl_trng_d2h),
    .edn_i (edn_req),
    .edn_o (edn_rsp),
    .intr_o(intr_trng)
  );

  /////////////////
  // Peripherals //
  /////////////////

  uart u_uart0 (
    .clk_i,
    .rst_ni              (rst_sys_n),
    .tl_i                (tl_uart_h2d),
    .tl_o                (tl_uart_d2h),
    .alert_rx_i          (alert_rx[AlertUart +: 1]),
    .alert_tx_o          (alert_tx[AlertUart +: 1]),
    .racl_policies_i     (top_racl_pkg::RACL_POLICY_VEC_DEFAULT),
    .racl_error_o        (),
    .lsio_trigger_o      (),
    .cio_rx_i            (uart_rx_i),
    .cio_tx_o            (uart_tx_o),
    .cio_tx_en_o         (),
    .intr_tx_watermark_o (intr_uart_tx_watermark),
    .intr_tx_empty_o     (intr_uart_tx_empty),
    .intr_rx_watermark_o (intr_uart_rx_watermark),
    .intr_tx_done_o      (intr_uart_tx_done),
    .intr_rx_overflow_o  (intr_uart_rx_overflow),
    .intr_rx_frame_err_o (intr_uart_rx_frame_err),
    .intr_rx_break_err_o (intr_uart_rx_break_err),
    .intr_rx_timeout_o   (intr_uart_rx_timeout),
    .intr_rx_parity_err_o(intr_uart_rx_parity_err)
  );

  logic [3:0] spi_sd_en;
  spi_host #(
    .NumCS(1)
  ) u_spi_host0 (
    .clk_i,
    .rst_ni          (rst_sys_n),
    .tl_i            (tl_spi_h2d),
    .tl_o            (tl_spi_d2h),
    .alert_rx_i      (alert_rx[AlertSpiHost +: 1]),
    .alert_tx_o      (alert_tx[AlertSpiHost +: 1]),
    .racl_policies_i (top_racl_pkg::RACL_POLICY_VEC_DEFAULT),
    .racl_error_o    (),
    .cio_sck_o       (spi_flash_sck_o),
    .cio_sck_en_o    (),
    .cio_csb_o       (spi_flash_csb_o),
    .cio_csb_en_o    (),
    .cio_sd_o        (spi_flash_sd_o),
    .cio_sd_en_o     (spi_sd_en),
    .cio_sd_i        (spi_flash_sd_i),
    .passthrough_i   (spi_device_pkg::PASSTHROUGH_REQ_DEFAULT),
    .passthrough_o   (),
    .lsio_trigger_o  (),
    .intr_error_o    (intr_spi_error),
    .intr_spi_event_o(intr_spi_event)
  );
  assign spi_flash_sd_oe_o = spi_sd_en;

  ///////////////////////////
  // Interrupts and timer  //
  ///////////////////////////

  assign intr_vector = {
    1'b0,                    // 15 spare
    intr_trng,               // 14
    intr_tbre_done,          // 13
    intr_otbn_done,          // 12
    intr_spi_event,          // 11
    intr_spi_error,          // 10
    intr_uart_rx_parity_err, // 9
    intr_uart_rx_timeout,    // 8
    intr_uart_rx_break_err,  // 7
    intr_uart_rx_frame_err,  // 6
    intr_uart_rx_overflow,   // 5
    intr_uart_tx_done,       // 4
    intr_uart_rx_watermark,  // 3
    intr_uart_tx_empty,      // 2
    intr_uart_tx_watermark,  // 1
    1'b0                     // 0 reserved
  };

  rv_plic u_rv_plic (
    .clk_i,
    .rst_ni    (rst_sys_n),
    .tl_i      (tl_plic_h2d),
    .tl_o      (tl_plic_d2h),
    .intr_src_i(intr_vector),
    .alert_rx_i(alert_rx[AlertPlic +: 1]),
    .alert_tx_o(alert_tx[AlertPlic +: 1]),
    .irq_o     (irq_external),
    .irq_id_o  (),
    .msip_o    ()
  );

  clint_tlul u_clint (
    .clk_i,
    .rst_ni        (rst_sys_n),
    .tl_i          (tl_clint_h2d),
    .tl_o          (tl_clint_d2h),
    .irq_software_o(irq_software),
    .irq_timer_o   (irq_timer)
  );

  ///////////
  // Debug //
  ///////////

  jtag_pkg::jtag_req_t jtag_req;
  jtag_pkg::jtag_rsp_t jtag_rsp;
  assign jtag_req = '{tck: jtag_tck_i, tms: jtag_tms_i, trst_n: jtag_trst_ni, tdi: jtag_tdi_i};
  assign jtag_tdo_o    = jtag_rsp.tdo;
  assign jtag_tdo_oe_o = jtag_rsp.tdo_oe;

  jtag_dtm_sync #(
    .IdcodeValue(32'h1C55_0CDF),  // version 1, part 0xC550 (ics55), JEP106 placeholder
    .BscanTap   (JtagBscan)
  ) u_jtag_dtm (
    .clk_i,
    .rst_ni  (rst_por_n),
    .jtag_i  (jtag_req),
    .jtag_o  (jtag_rsp),
    .tl_h2d_o(tl_dbg_h2d),
    .tl_d2h_i(tl_dbg_d2h)
  );

  rv_dm #(
    .AlertAsyncOn   ('0),
    .UseDmiInterface(1'b1),
    .CheriotSupport (1'b1)
  ) u_rv_dm (
    .clk_i,
    .clk_lc_i                  (clk_i),
    .rst_ni                    (rst_sys_n),
    .rst_lc_ni                 (rst_por_n),
    .next_dm_addr_i            ('0),
    .lc_hw_debug_clr_i         (lc_ctrl_pkg::Off),
    .lc_hw_debug_en_i          (lc_ctrl_pkg::On),
    .lc_dft_en_i               (lc_ctrl_pkg::Off),
    .pinmux_hw_debug_en_i      (lc_ctrl_pkg::On),
    .lc_check_byp_en_i         (lc_ctrl_pkg::Off),
    .lc_escalate_en_i          (lc_ctrl_pkg::Off),
    .lc_init_done_i            (lc_ctrl_pkg::On),
    .strap_en_i                (1'b1),   // DMI enabled (Earl Grey: pinmux strap sample pulse)
    .strap_en_override_i       (1'b0),
    .otp_dis_rv_dm_late_debug_i(prim_mubi_pkg::MuBi8True),   // True: debug follows lc_hw_debug_en at once
    .cheriot_ena_i             (cheriot_ena),
    .scanmode_i                (prim_mubi_pkg::MuBi4False),
    .scan_rst_ni               (1'b1),
    .ndmreset_req_o            (ndmreset_req),
    .dmactive_o                (),
    .debug_req_o               (debug_req),
    .unavailable_i             (1'b0),
    .regs_tl_d_i               (tl_dm_regs_h2d),
    .regs_tl_d_o               (tl_dm_regs_d2h),
    .mem_tl_d_i                (tl_dm_mem_h2d),
    .mem_tl_d_o                (tl_dm_mem_d2h),
    .sba_tl_h_o                (tl_sba_h2d),
    .sba_tl_h_i                (tl_sba_d2h),
    .alert_rx_i                (alert_rx[AlertRvDm +: 1]),
    .alert_tx_o                (alert_tx[AlertRvDm +: 1]),
    .racl_policies_i           (top_racl_pkg::RACL_POLICY_VEC_DEFAULT),
    .racl_error_o              (),
    .jtag_i                    (jtag_pkg::JTAG_REQ_DEFAULT),
    .jtag_o                    (),
    .dbg_tl_d_i                (tl_dbg_h2d),
    .dbg_tl_d_o                (tl_dbg_d2h)
  );

endmodule : top_ics55
