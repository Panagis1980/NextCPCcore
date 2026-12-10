// Gate-level testbench wrapper: the CPC top (RTL or netlist)
// (build/gls/netlist.v, from build/openxc7/top.json) with its pins tied
// as on an idle Next. main.cpp drives the PLL clocks and plays the SRAM.
module gls_tb (
    input  [3:0]  pll_clk,          // master, pix, pix_ph, tmds
    input         pll_locked,
    input  [15:0] sram_q,           // SRAM model -> data pins
    input         sram_drive,
    output [20:0] ram_addr,
    output [15:0] ram_d,            // value on the data pins
    output        ram_lb_n, ram_ub_n, ram_oe_n, ram_we_n, ram_cs_n,
    output [3:0]  r, g, b,
    output        hs, vs,
    output [3:0]  hdmi_p,
    input  [6:0]  keyb_col,         // ANDed with the scripted key below
    input         key_on,           // scripted membrane key: row/column (ZX layout)
    input  [2:0]  key_r,
    input  [2:0]  key_c,
    input         key_ss,           // symbol shift held as well (row 7, column 1)
    output [7:0]  keyb_row,
    input         ps2_clk_drv0,     // 1 = the testbench pulls PS/2 clock low
    input         ps2_dat_drv0,
    output        audio_l, audio_r,
    output        icap_wr
);
    // membrane: open-drain rows (pulled up here), a pressed key joins its row to its column
    wire [7:0] krow;
    pullup (krow[0]); pullup (krow[1]); pullup (krow[2]); pullup (krow[3]);
    pullup (krow[4]); pullup (krow[5]); pullup (krow[6]); pullup (krow[7]);
    assign keyb_row = krow;
    wire [6:0] kcol = keyb_col & ~((key_on && !krow[key_r]) ? (7'd1 << key_c) : 7'd0)
                               & ~((key_ss && !krow[7]) ? 7'd2 : 7'd0);

    reg icap_write = 1'b0;
    assign icap_wr = icap_write;

`ifdef GLS_IOTRACE
    // CPU trace (RTL names): OUT writes and the first M1 fetches
    wire        t_iorq = dut.la_maquina.iorq_n;
    wire        t_wr   = dut.la_maquina.wr_n;
    wire        t_mreq = dut.la_maquina.mreq_n;
    wire        t_m1   = dut.la_maquina.m1_n;
    wire        t_rd   = dut.la_maquina.rd_n;
    wire [15:0] t_a    = dut.la_maquina.a;
    wire [7:0]  t_do   = dut.la_maquina.cpu_dout;
    wire [7:0]  t_di   = dut.la_maquina.cpu_din;
    reg t_iow_q = 1'b1, t_m1_q = 1'b1;
    reg [15:0] t_a_q = 16'h0;
    reg [7:0] t_di_q = 8'h0;
    integer n_io = 0, n_m1 = 0;
    wire [4:0] t_bord = dut.la_maquina.gate_array.bordr;
    wire [4:0] t_ink0 = dut.la_maquina.gate_array.inkr[0];
    wire [4:0] t_col = dut.la_maquina.gate_array.color;
    wire [5:0] t_rgb = {dut.la_maquina.red, dut.la_maquina.red_oe, dut.la_maquina.green, dut.la_maquina.green_oe,
                        dut.la_maquina.blue, dut.la_maquina.blue_oe};
    wire [5:0] t_vin = {dut.video.r_in, dut.video.g_in, dut.video.b_in};
    reg [4:0] t_bord_q = 5'h1f, t_ink0_q = 5'h1f;
    integer n_px = 0, n_hab = 0;
    always @(posedge pll_clk[0]) begin
        t_bord_q <= t_bord; t_ink0_q <= t_ink0;
        if (t_bord != t_bord_q || t_ink0 != t_ink0_q)
            $display("GA border %0d ink0 %0d", t_bord, t_ink0);
        n_px = n_px + 1;
        if (dut.la_maquina.gate_array.habilitacion_escritura && n_hab < 400) begin
            n_hab = n_hab + 1;
            $display("HAB st=%0d a=%04X d=%02X do=%02X iorq=%b wr=%b rd=%b m1=%b phi=%b", dut.la_maquina.gate_array.state,
                     t_a, dut.la_maquina.data_to_ga, t_do, t_iorq, t_wr, t_rd, t_m1, dut.la_maquina.phi_n);
        end
        if (n_px % 1000003 == 0)
            $display("GA col %0d rgb %b vin %b", t_col, t_rgb, t_vin);
        t_iow_q <= t_iorq | t_wr;
        t_m1_q <= t_m1 | t_mreq | t_rd;
        if (!(t_m1 | t_mreq | t_rd)) begin t_a_q <= t_a; t_di_q <= t_di; end
        if (t_iow_q && !(t_iorq | t_wr) && n_io < 3000) begin
            $display("OUT %04X,%02X", t_a, t_do);
            n_io = n_io + 1;
        end
        if (!t_m1_q && (t_m1 | t_mreq | t_rd) && n_m1 < 3000) begin
            $display("M1 %04X %02X", t_a_q, t_di_q);
            n_m1 = n_m1 + 1;
        end
    end
`endif

    wire [15:0] ram_data_io;
    assign ram_data_io = sram_drive ? sram_q : 16'bz;
    assign ram_d = ram_data_io;

    wire ps2_clk_io, ps2_data_io;
    assign ps2_clk_io = ps2_clk_drv0 ? 1'b0 : 1'bz;
    assign ps2_data_io = ps2_dat_drv0 ? 1'b0 : 1'bz;
    pullup (ps2_clk_io);
    pullup (ps2_data_io);

    wire ps2_pin6_io, ps2_pin2_io, bus_rst_n_io, bus_ramcs_io, bus_rd_n_io;
    wire i2c_scl_io, i2c_sda_io, esp_gpio0_io, esp_gpio2_io, extras_2_io, extras_3_io;
    wire [7:0] bus_data_io;
    wire [27:0] accel_io;

    cpc_next_top dut (
        .clock_50_i(1'b0), .sd_miso_i(1'b1), .flash_miso_i(1'b1),
        .joyp1_i(1'b1), .joyp2_i(1'b1), .joyp3_i(1'b1), .joyp4_i(1'b1), .joyp6_i(1'b1), .joyp9_i(1'b1),
        .ear_port_i(1'b0), .btn_divmmc_n_i(1'b1), .btn_multiface_n_i(1'b1), .btn_reset_n_i(1'b1),
        .keyb_col_i(kcol), .bus_int_in_i(1'b0), .bus_nmi_n_i(1'b1), .bus_romcs_i(1'b0),
        .bus_wait_n_i(1'b1), .bus_busreq_n_i(1'b1), .bus_iorqula_n_i(1'b1), .esp_rx_i(1'b1),
        .esp_rtr_n_i(1'b1), .XADC_VP(1'b0), .XADC_VN(1'b0), .XADC_15P(1'b0), .XADC_15N(1'b0),
        .XADC_7P(1'b0), .XADC_7N(1'b0),
        .ram_addr_o(ram_addr), .ram_data_io(ram_data_io), .ram_lb_n_o(ram_lb_n), .ram_ub_n_o(ram_ub_n),
        .ram_oe_n_o(ram_oe_n), .ram_we_n_o(ram_we_n), .ram_cs_n_o(ram_cs_n),
        .ps2_clk_io(ps2_clk_io), .ps2_data_io(ps2_data_io), .ps2_pin6_io(ps2_pin6_io), .ps2_pin2_io(ps2_pin2_io),
        .sd_cs0_n_o(), .sd_cs1_n_o(), .sd_sclk_o(), .sd_mosi_o(),
        .flash_cs_n_o(), .flash_sclk_o(), .flash_mosi_o(), .flash_wp_o(), .flash_hold_o(),
        .joyp7_o(), .joysel_o(), .audioext_l_o(audio_l), .audioext_r_o(audio_r), .audioint_o(), .mic_port_o(),
        .keyb_row_o(krow), .bus_rst_n_io(bus_rst_n_io), .bus_clk35_o(), .bus_addr_o(), .bus_data_io(bus_data_io),
        .bus_int_n_o(), .bus_ramcs_io(bus_ramcs_io), .bus_halt_n_o(), .bus_iorq_n_o(), .bus_m1_n_o(),
        .bus_mreq_n_o(), .bus_rd_n_io(bus_rd_n_io), .bus_wr_n_o(), .bus_rfsh_n_o(), .bus_busack_n_o(),
        .bus_y_o(), .bus_p3_mtr_n_o(), .bus_p3_drd_n_o(), .bus_p3_dwr_n_o(),
        .rgb_r_o(r), .rgb_g_o(g), .rgb_b_o(b), .hsync_o(hs), .vsync_o(vs), .vgaclk_o(), .vgaclkn_o(),
        .hdmi_p_o(hdmi_p), .hdmi_n_o(), .i2c_scl_io(i2c_scl_io), .i2c_sda_io(i2c_sda_io),
        .esp_gpio0_io(esp_gpio0_io), .esp_gpio2_io(esp_gpio2_io), .esp_tx_o(), .esp_cts_n_o(),
        .accel_io(accel_io), .adc_control_o(), .extras_o(), .extras_2_io(extras_2_io), .extras_3_io(extras_3_io)
    );
endmodule
