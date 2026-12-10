// Simulation models for the Xilinx primitives that yosys' cells_sim.v lacks,
// for the gate-level (post-synthesis) simulation in sim/gls.
// The PLL's outputs are the testbench's clocks (gls_tb), so the clock ratios
// are set in main.cpp, not computed from the PLL's parameters.

module PLLE2_BASE #(
    parameter BANDWIDTH = "OPTIMIZED",
    parameter CLKFBOUT_MULT = 5, parameter CLKFBOUT_PHASE = 0.0,
    parameter CLKIN1_PERIOD = 0.0, parameter DIVCLK_DIVIDE = 1,
    parameter REF_JITTER1 = 0.0, parameter STARTUP_WAIT = "FALSE",
    parameter CLKOUT0_DIVIDE = 1, parameter CLKOUT0_DUTY_CYCLE = 0.5, parameter CLKOUT0_PHASE = 0.0,
    parameter CLKOUT1_DIVIDE = 1, parameter CLKOUT1_DUTY_CYCLE = 0.5, parameter CLKOUT1_PHASE = 0.0,
    parameter CLKOUT2_DIVIDE = 1, parameter CLKOUT2_DUTY_CYCLE = 0.5, parameter CLKOUT2_PHASE = 0.0,
    parameter CLKOUT3_DIVIDE = 1, parameter CLKOUT3_DUTY_CYCLE = 0.5, parameter CLKOUT3_PHASE = 0.0,
    parameter CLKOUT4_DIVIDE = 1, parameter CLKOUT4_DUTY_CYCLE = 0.5, parameter CLKOUT4_PHASE = 0.0,
    parameter CLKOUT5_DIVIDE = 1, parameter CLKOUT5_DUTY_CYCLE = 0.5, parameter CLKOUT5_PHASE = 0.0
) (
    output CLKFBOUT, output CLKOUT0, output CLKOUT1, output CLKOUT2,
    output CLKOUT3, output CLKOUT4, output CLKOUT5, output LOCKED,
    input CLKFBIN, input CLKIN1, input PWRDWN, input RST
);
    // CPC: PLL1 (x24) gives ck16 on CLKOUT0; PLL2 (x54) gives pix, pix_ph, tmds
    generate if (CLKFBOUT_MULT == 24) begin : p1
        assign CLKOUT0 = gls_tb.pll_clk[0];
        assign CLKOUT1 = 1'b0;
        assign CLKOUT2 = 1'b0;
        assign CLKOUT3 = 1'b0;
    end else begin : p2
        assign CLKOUT0 = gls_tb.pll_clk[1];
        assign CLKOUT1 = gls_tb.pll_clk[2];
        assign CLKOUT2 = gls_tb.pll_clk[3];
        assign CLKOUT3 = 1'b0;
    end endgenerate
    assign CLKOUT4 = 1'b0;
    assign CLKOUT5 = 1'b0;
    assign CLKFBOUT = 1'b0;
    assign LOCKED = gls_tb.pll_locked;
endmodule

// MMCM version of the above (the hardware uses MMCMs since 2026-12-09: the
// open-flow PLLE2 gives no clock on the Next). MMCM1 (x24) gives ck16 on
// CLKOUT0; MMCM2 (x54) gives pix, pix_ph, tmds.
module MMCME2_BASE #(
    parameter BANDWIDTH = "OPTIMIZED",
    parameter real CLKFBOUT_MULT_F = 5.0, parameter real CLKFBOUT_PHASE = 0.0,
    parameter real CLKIN1_PERIOD = 0.0, parameter integer DIVCLK_DIVIDE = 1,
    parameter real REF_JITTER1 = 0.0, parameter STARTUP_WAIT = "FALSE",
    parameter real CLKOUT0_DIVIDE_F = 1.0, parameter real CLKOUT0_DUTY_CYCLE = 0.5, parameter real CLKOUT0_PHASE = 0.0,
    parameter integer CLKOUT1_DIVIDE = 1, parameter real CLKOUT1_DUTY_CYCLE = 0.5, parameter real CLKOUT1_PHASE = 0.0,
    parameter integer CLKOUT2_DIVIDE = 1, parameter real CLKOUT2_DUTY_CYCLE = 0.5, parameter real CLKOUT2_PHASE = 0.0,
    parameter integer CLKOUT3_DIVIDE = 1, parameter real CLKOUT3_DUTY_CYCLE = 0.5, parameter real CLKOUT3_PHASE = 0.0,
    parameter integer CLKOUT4_DIVIDE = 1, parameter real CLKOUT4_DUTY_CYCLE = 0.5, parameter real CLKOUT4_PHASE = 0.0,
    parameter integer CLKOUT5_DIVIDE = 1, parameter real CLKOUT5_DUTY_CYCLE = 0.5, parameter real CLKOUT5_PHASE = 0.0,
    parameter integer CLKOUT6_DIVIDE = 1, parameter real CLKOUT6_DUTY_CYCLE = 0.5, parameter real CLKOUT6_PHASE = 0.0,
    parameter CLKOUT4_CASCADE = "FALSE"
) (
    output CLKFBOUT, output CLKFBOUTB, output CLKOUT0, output CLKOUT0B, output CLKOUT1, output CLKOUT1B,
    output CLKOUT2, output CLKOUT2B, output CLKOUT3, output CLKOUT3B, output CLKOUT4, output CLKOUT5,
    output CLKOUT6, output LOCKED,
    input CLKFBIN, input CLKIN1, input PWRDWN, input RST
);
    generate if (CLKFBOUT_MULT_F < 30.0) begin : m1
        assign CLKOUT0 = gls_tb.pll_clk[0];
        assign CLKOUT1 = 1'b0;
        assign CLKOUT2 = 1'b0;
    end else begin : m2
        assign CLKOUT0 = gls_tb.pll_clk[1];
        assign CLKOUT1 = gls_tb.pll_clk[2];
        assign CLKOUT2 = gls_tb.pll_clk[3];
    end endgenerate
    assign {CLKOUT0B, CLKOUT1B, CLKOUT2B, CLKOUT3, CLKOUT3B, CLKOUT4, CLKOUT5, CLKOUT6} = 8'h00;
    assign {CLKFBOUT, CLKFBOUTB} = 2'b00;
    assign LOCKED = gls_tb.pll_locked;
endmodule

// OPPOSITE_EDGE: D1 taken at the rising edge (Q while C is high),
// D2 at the falling edge (Q while C is low)
module ODDR #(
    parameter DDR_CLK_EDGE = "OPPOSITE_EDGE", parameter INIT = 1'b0, parameter SRTYPE = "SYNC"
) (output Q, input C, input CE, input D1, input D2, input R, input S);
    reg q1 = INIT, q2 = INIT;
    always @(posedge C) if (CE) q1 <= D1;
    always @(negedge C) if (CE) q2 <= D2;
    assign Q = C ? q1 : q2;
endmodule

module OBUFDS (output O, output OB, input I);
    assign O = I;
    assign OB = ~I;
endmodule

module ICAPE2 #(parameter ICAP_WIDTH = "X32", parameter DEVICE_ID = 0, parameter SIM_CFG_FILE_NAME = "NONE")
    (output [31:0] O, input CLK, input CSIB, input [31:0] I, input RDWRB);
    assign O = 32'h0;
    // a write here would reconfigure the FPGA: flag it for the testbench
    always @(posedge CLK) if (!CSIB && !RDWRB) gls_tb.icap_write = 1'b1;
endmodule

module BUFGCE (output O, input CE, input I);
    reg en = 1'b0;
    always @(negedge I) en <= CE;
    assign O = I & en;
endmodule
