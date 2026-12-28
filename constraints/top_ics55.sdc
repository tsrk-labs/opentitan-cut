# Timing constraints for top_ics55 (core pins, before the pad ring). Time in ns, load in pF.
# DRAFT: the clock and the exceptions are design facts. The numbers in "IO timing" are
# placeholders until the board, the PSRAM and flash parts and the pads are fixed.

set PERIOD 20.0
create_clock -name clk -period $PERIOD [get_ports clk_i]
set_clock_uncertainty -setup 0.2 [get_clocks clk]
set_clock_uncertainty -hold  0.1 [get_clocks clk]

# ---- Asynchronous inputs: each goes to a 2-flop synchroniser (prim_flop_2sync) ----------
set_false_path -from [get_ports {rst_ni boot_mode_i uart_rx_i}]
set_false_path -from [get_ports {jtag_tck_i jtag_tms_i jtag_tdi_i jtag_trst_ni}]

# ---- TRNG ring oscillators: 7 intentional combinational loops, cut at the NAND ----------
# Ring outputs are asynchronous to clk and are sampled through a 2-flop synchroniser.
set_disable_timing -from B -to Y [get_cells -hierarchical *g_ring*u_en]
set_false_path -through [get_pins -hierarchical *g_ring*u_en/Y]

# ---- IO timing (placeholders) -----------------------------------------------------------
# Slow outputs
set_output_delay 5.0 -clock clk [get_ports {uart_tx_o jtag_tdo_o jtag_tdo_oe_o}]

# SPI flash: SCK is made from clk by a divider (clk/8 as the boot ROM sets it)
set spi_out [get_ports {spi_flash_sck_o spi_flash_csb_o spi_flash_sd_o*}]
set_output_delay -max 10.0 -clock clk $spi_out
set_output_delay -min  0.0 -clock clk $spi_out
set_input_delay  -max 10.0 -clock clk [get_ports {spi_flash_sd_i*}]
set_input_delay  -min  0.0 -clock clk [get_ports {spi_flash_sd_i*}]

# Octal DDR PSRAM: SCK is made from clk (clk/8 as the boot ROM sets it, clk/4 at most).
# DQS is sampled by clk like a data signal; it does not clock any flop.
set psram_out [get_ports {psram_clk_o psram_ce_no psram_dq_o* psram_dqs_o psram_dqs_oe_o}]
set_output_delay -max 10.0 -clock clk $psram_out
set_output_delay -min  0.0 -clock clk $psram_out
set_input_delay  -max 10.0 -clock clk [get_ports {psram_dq_i* psram_dqs_i}]
set_input_delay  -min  0.0 -clock clk [get_ports {psram_dq_i* psram_dqs_i}]

set_load 0.2 [all_outputs]
