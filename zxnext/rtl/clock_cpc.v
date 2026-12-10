`timescale 1ns / 1ps
`default_nettype none
// Clocks for the CPC on the ZX Next (two MMCMs in a chain, so that the HDMI
// pixel clock is exactly 27/16 of the CPC clock: one CPC line of 64 us is
// exactly two 576p lines of 864 pixels, and the picture is frame locked).
//   MMCM1: 50 MHz x 24 = VCO 1200 MHz -> ck16 = /75 = 16.000 MHz
//                                       -> ref  = /60 = 20.000 MHz (to MMCM2)
//   MMCM2: 20 MHz x 54 = VCO 1080 MHz -> pix  = /40 = 27.000 MHz
//                                       -> pix_ph = /40, +29.25 deg (+3.0 ns, VGA DAC)
//                                       -> tmds = /8 = 135 MHz (DDR: 270 Mb/s = 10 x pix)
// MMCMs with BUFG feedback: on the Next hardware a PLLE2 built by the
// open-source flow gives no clock, an MMCM in this form does (board test D).
// MMCM2 is held in reset until MMCM1 has locked. Its RST is a routed signal:
// nextpnr's ZINV_RST for it is right as written (hardware test 2026-12-09:
// forcing ZINV_RST on gave no clock), so scripts/fasm_fix.py leaves MMCMs alone.
module clock_cpc (
  input  wire clk50,          // from the 50 MHz pin's BUFG
  output wire ck16,
  output wire clk_pix,
  output wire clk_pix_ph,
  output wire clk_tmds,
  output wire locked,
  output wire lock1_o,
  output wire lock2_o
  );

  wire fb1_o, fb1_i, fb2_o, fb2_i, c16_u, ref_u, ref_g, pix_u, ph_u, tmds_u, lock1, lock2;

  // Both MMCMs in the bottom clock region: nextpnr-xilinx only knows the
  // dedicated MMCM -> BUFG route from there.
  (* BEL = "MMCME2_ADV_X1Y0/MMCME2_ADV" *)
  MMCME2_BASE #(
    .BANDWIDTH("OPTIMIZED"),
    .CLKIN1_PERIOD(20.0),
    .DIVCLK_DIVIDE(1),
    .CLKFBOUT_MULT_F(24.0),
    .CLKFBOUT_PHASE(0.0),
    .CLKOUT0_DIVIDE_F(75.0), .CLKOUT0_DUTY_CYCLE(0.5), .CLKOUT0_PHASE(0.0),
    .CLKOUT1_DIVIDE(60),     .CLKOUT1_DUTY_CYCLE(0.5), .CLKOUT1_PHASE(0.0),
    .REF_JITTER1(0.01),
    .STARTUP_WAIT("FALSE")
  ) mmcm1 (
    .CLKIN1(clk50), .CLKFBIN(fb1_i), .CLKFBOUT(fb1_o), .CLKFBOUTB(),
    .CLKOUT0(c16_u), .CLKOUT0B(), .CLKOUT1(ref_u), .CLKOUT1B(),
    .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
    .LOCKED(lock1), .PWRDWN(1'b0), .RST(1'b0)
  );

  BUFG bufg_fb1 (.I(fb1_o), .O(fb1_i));
  BUFG bufg_c16 (.I(c16_u), .O(ck16));
  BUFG bufg_ref (.I(ref_u), .O(ref_g));

  (* BEL = "MMCME2_ADV_X0Y0/MMCME2_ADV" *)
  MMCME2_BASE #(
    .BANDWIDTH("OPTIMIZED"),
    .CLKIN1_PERIOD(50.0),
    .DIVCLK_DIVIDE(1),
    .CLKFBOUT_MULT_F(54.0),
    .CLKFBOUT_PHASE(0.0),
    .CLKOUT0_DIVIDE_F(40.0), .CLKOUT0_DUTY_CYCLE(0.5), .CLKOUT0_PHASE(0.0),
    .CLKOUT1_DIVIDE(40),     .CLKOUT1_DUTY_CYCLE(0.5), .CLKOUT1_PHASE(29.25),
    .CLKOUT2_DIVIDE(8),      .CLKOUT2_DUTY_CYCLE(0.5), .CLKOUT2_PHASE(0.0),
    .REF_JITTER1(0.01),
    .STARTUP_WAIT("FALSE")
  ) mmcm2 (
    .CLKIN1(ref_g), .CLKFBIN(fb2_i), .CLKFBOUT(fb2_o), .CLKFBOUTB(),
    .CLKOUT0(pix_u), .CLKOUT0B(), .CLKOUT1(ph_u), .CLKOUT1B(), .CLKOUT2(tmds_u), .CLKOUT2B(),
    .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
    .LOCKED(lock2), .PWRDWN(1'b0), .RST(~lock1)
  );

  BUFG bufg_fb2 (.I(fb2_o), .O(fb2_i));
  BUFG bufg_pix (.I(pix_u), .O(clk_pix));
  BUFG bufg_ph (.I(ph_u), .O(clk_pix_ph));
  BUFG bufg_tmds (.I(tmds_u), .O(clk_tmds));

  assign locked = lock1 & lock2;
  assign lock1_o = lock1;
  assign lock2_o = lock2;
endmodule
