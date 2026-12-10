`timescale 1ns / 1ps
`default_nettype none
//////////////////////////////////////////////////////////////////////////////////
// Amstrad CPC 6128 for the ZX Spectrum Next KS3 (board issue 5, XC7A35T).
//
// CPC core: Miguel Angel Rodriguez Jodar's CPC core as extended to the 6128 by
// ZXMicroJack (github.com/ZXMicroJack/amstrad-cpc), with T80a as the CPU.
// This file: the Next board around it.
//   * ROMs: loaded into SRAM by the Next firmware (core.cfg resource= lines):
//       page 23 (0x5C000) AMSDOS.ROM, 24 (0x60000) BASIC1-1.ROM, 25 (0x64000) OS6128.ROM
//     RAM: 128K at 0x00000-0x1FFFF.  (SRAM byte address = page * 16384 + offset.)
//   * Video: 720x576p50 on HDMI (with sound) and VGA, frame locked (cpc_video.v)
//   * Keyboard: Next membrane keyboard (next_kbd_cpc.v) and a PS/2 keyboard
//   * Joystick: left Next joystick port as CPC joystick 1
//   * Buttons: RESET = reset the CPC, DRIVE = back to the Next (reboot), NMI = unused
//////////////////////////////////////////////////////////////////////////////////
module cpc_next_top (
  input  wire        clock_50_i,
  // SRAM (IS61WV204816BLL-10BLI)
  output wire [20:0] ram_addr_o,
  inout  wire [15:0] ram_data_io,
  output wire        ram_lb_n_o,
  output wire        ram_ub_n_o,
  output wire        ram_oe_n_o,
  output wire        ram_we_n_o,
  output wire        ram_cs_n_o,
  // PS/2
  inout  wire        ps2_clk_io,
  inout  wire        ps2_data_io,
  inout  wire        ps2_pin6_io,
  inout  wire        ps2_pin2_io,
  // SD
  output wire        sd_cs0_n_o,
  output wire        sd_cs1_n_o,
  output wire        sd_sclk_o,
  output wire        sd_mosi_o,
  input  wire        sd_miso_i,
  // flash
  output wire        flash_cs_n_o,
  output wire        flash_sclk_o,
  output wire        flash_mosi_o,
  input  wire        flash_miso_i,
  output wire        flash_wp_o,
  output wire        flash_hold_o,
  // joysticks
  input  wire        joyp1_i,
  input  wire        joyp2_i,
  input  wire        joyp3_i,
  input  wire        joyp4_i,
  input  wire        joyp6_i,
  output wire        joyp7_o,
  input  wire        joyp9_i,
  output wire        joysel_o,
  // audio
  output wire        audioext_l_o,
  output wire        audioext_r_o,
  output wire        audioint_o,
  // tape
  input  wire        ear_port_i,
  output wire        mic_port_o,
  // buttons
  input  wire        btn_divmmc_n_i,
  input  wire        btn_multiface_n_i,
  input  wire        btn_reset_n_i,
  // membrane keyboard
  output wire [7:0]  keyb_row_o,
  input  wire [6:0]  keyb_col_i,
  // expansion bus (parked)
  inout  wire        bus_rst_n_io,
  output wire        bus_clk35_o,
  output wire [15:0] bus_addr_o,
  inout  wire [7:0]  bus_data_io,
  output wire        bus_int_n_o,
  input  wire        bus_int_in_i,
  input  wire        bus_nmi_n_i,
  inout  wire        bus_ramcs_io,
  input  wire        bus_romcs_i,
  input  wire        bus_wait_n_i,
  output wire        bus_halt_n_o,
  output wire        bus_iorq_n_o,
  output wire        bus_m1_n_o,
  output wire        bus_mreq_n_o,
  inout  wire        bus_rd_n_io,
  output wire        bus_wr_n_o,
  output wire        bus_rfsh_n_o,
  input  wire        bus_busreq_n_i,
  output wire        bus_busack_n_o,
  input  wire        bus_iorqula_n_i,
  output wire        bus_y_o,
  output wire        bus_p3_mtr_n_o,
  output wire        bus_p3_drd_n_o,
  output wire        bus_p3_dwr_n_o,
  // VGA (ADV7125 high nibble + 74ALVC574 low nibble, DDR pins)
  output wire [3:0]  rgb_r_o,
  output wire [3:0]  rgb_g_o,
  output wire [3:0]  rgb_b_o,
  output wire        hsync_o,
  output wire        vsync_o,
  output wire        vgaclk_o,
  output wire        vgaclkn_o,
  // HDMI
  output wire [3:0]  hdmi_p_o,
  output wire [3:0]  hdmi_n_o,
  // I2C, ESP, Pi, XADC (parked)
  inout  wire        i2c_scl_io,
  inout  wire        i2c_sda_io,
  inout  wire        esp_gpio0_io,
  inout  wire        esp_gpio2_io,
  input  wire        esp_rx_i,
  output wire        esp_tx_o,
  output wire        esp_cts_n_o,
  input  wire        esp_rtr_n_i,
  inout  wire [27:0] accel_io,
  input  wire        XADC_VP,
  input  wire        XADC_VN,
  input  wire        XADC_15P,
  input  wire        XADC_15N,
  input  wire        XADC_7P,
  input  wire        XADC_7N,
  output wire        adc_control_o,
  output wire        extras_o,
  inout  wire        extras_2_io,
  inout  wire        extras_3_io
  );

  // ------------------------------------------------------------------ clocks
  wire clk50_g, ck16, clk_pix, clk_pix_ph, clk_tmds, locked, lock1, lock2;
  BUFG bufg50 (.I(clock_50_i), .O(clk50_g));
  clock_cpc clocks (
    .clk50(clk50_g), .ck16(ck16), .clk_pix(clk_pix), .clk_pix_ph(clk_pix_ph),
    .clk_tmds(clk_tmds), .locked(locked), .lock1_o(lock1), .lock2_o(lock2)
  );

  // ------------------------------------------------------------------ resets and buttons
  (* shreg_extract = "no", async_reg = "true" *) reg [2:0] lock_s = 3'b000;
  reg [15:0] por_cnt = 16'd0;           // ~4 ms after the PLLs lock
  reg por_n = 1'b0;
  always @(posedge ck16) begin
    lock_s <= {lock_s[1:0], locked};
    if (!lock_s[2]) begin
      por_cnt <= 16'd0;
      por_n <= 1'b0;
    end else if (por_cnt != 16'hFFFF)
      por_cnt <= por_cnt + 16'd1;
    else
      por_n <= 1'b1;
  end

  // debounced buttons (active high), ~16 ms
  reg [2:0] btn_s1 = 3'b000, btn_s2 = 3'b000, btn_q = 3'b000;
  reg [17:0] btn_cnt [0:2];
  integer bi;
  initial for (bi = 0; bi < 3; bi = bi + 1) btn_cnt[bi] = 18'd0;
  always @(posedge ck16) begin
    btn_s1 <= {~btn_multiface_n_i, ~btn_divmmc_n_i, ~btn_reset_n_i};
    btn_s2 <= btn_s1;
    for (bi = 0; bi < 3; bi = bi + 1) begin
      if (btn_s2[bi] != btn_q[bi]) begin
        btn_cnt[bi] <= btn_cnt[bi] + 18'd1;
        if (btn_cnt[bi] == 18'h3FFFF) btn_q[bi] <= btn_s2[bi];
      end else
        btn_cnt[bi] <= 18'd0;
    end
  end
  wire btn_reset = btn_q[0], btn_drive = btn_q[1];

  // ------------------------------------------------------------------ the CPC
  wire red, red_oe, green, green_oe, blue, blue_oe, hsync_pal, vsync_pal, csync_pal;
  wire [8:0] audio_out_left, audio_out_right;
  wire [20:0] sram_addr;
  wire [7:0] sram_data_to_chip, sram_data_from_chip;
  wire sram_we_n;
  wire [3:0] kbd_rowselect;
  wire [7:0] kbd_ext_columns;
  wire kbd_mreset, kbd_scandoubler, mono;
  wire host_rom_initialised, host_bootdata_ack;
  wire [7:0] disk_data_out;
  wire [31:0] disk_sr, debug, debug2;
  wire [95:0] dbg_m1;
  wire [31:0] disk_cr;
  wire [7:0] disk_data_in;
  wire disk_data_clkin, disk_data_clkout;
  wire [3:0] ga_seq;

  // joystick: Next port 1 (joysel_o = 0); pins are active low
  assign joysel_o = 1'b0;
  assign joyp7_o = 1'b1;
  reg [5:0] joy_s = 6'h3F;
  always @(posedge ck16) joy_s <= {joyp9_i, joyp6_i, joyp4_i, joyp3_i, joyp2_i, joyp1_i};

  // PS/2: receive only (the core never sends to the keyboard)
  assign ps2_clk_io = 1'bz;
  assign ps2_data_io = 1'bz;

  cpc la_maquina (
    .ck16(ck16),
    .pown_reset_n(por_n & ~btn_reset),
    .red(red), .red_oe(red_oe), .green(green), .green_oe(green_oe), .blue(blue), .blue_oe(blue_oe),
    .hsync_pal(hsync_pal), .vsync_pal(vsync_pal), .csync_pal(csync_pal),
    .ear(ear_port_i),
    .audio_out_left(audio_out_left), .audio_out_right(audio_out_right),
    .clkps2(ps2_clk_io), .dataps2(ps2_data_io),
    .joyup(joy_s[0]), .joydown(joy_s[1]), .joyleft(joy_s[2]), .joyright(joy_s[3]),
    .joyfire1(joy_s[4]), .joyfire2(joy_s[5]),
    .sram_addr(sram_addr),
    .sram_data_to_chip(sram_data_to_chip),
    .sram_data_from_chip(sram_data_from_chip),
    .sram_we_n(sram_we_n),
    .disk_data_in(disk_data_in), .disk_data_out(disk_data_out), .disk_sr(disk_sr), .disk_cr(disk_cr),
    .disk_data_clkout(disk_data_clkout), .disk_data_clkin(disk_data_clkin), .disk_wp(2'b00),
    .ga_seq_state(ga_seq),
    .host_bootdata(32'd0), .host_bootdata_req(1'b0), .host_bootdata_ack(host_bootdata_ack),
    .host_rom_initialised(host_rom_initialised),
    .debug(debug), .debug2(debug2), .dbg_m1(dbg_m1),
    .mono(mono),
    .kbd_mreset(kbd_mreset),
    .kbd_scandoubler(kbd_scandoubler),
    .kbd_rowselect(kbd_rowselect),
    .kbd_ext_columns(kbd_ext_columns)
  );

  // Disc host: drive A from a .dsk image the Next firmware loads into the upper
  // 2 MB of the SRAM (core.cfg resource=DISKA.DSK,128); see rtl/dsk_host.v
  wire h_req, h_we, h_ack, h_disk_ok;
  wire [20:0] h_addr;
  wire [7:0] h_wdata;
  dsk_host disc (
    .clk(ck16), .rst_n(por_n),
    .disk_sr(disk_sr), .disk_cr(disk_cr),
    .fdc_din(disk_data_in), .fdc_clkin(disk_data_clkin),
    .fdc_dout(disk_data_out), .fdc_clkout(disk_data_clkout),
    .mem_req(h_req), .mem_we(h_we), .mem_addr(h_addr), .mem_wdata(h_wdata),
    .mem_ack(h_ack), .mem_rdata(sram_data_from_chip),
    .disk_ok(h_disk_ok)
  );

  next_kbd_cpc membrane (
    .clk(ck16),
    .membrane_rows_n(keyb_row_n),
    .membrane_cols(keyb_col_i),
    .cpc_row(kbd_rowselect),
    .cpc_cols(kbd_ext_columns)
  );
  wire [7:0] keyb_row_n;
  genvar gi;
  generate for (gi = 0; gi < 8; gi = gi + 1) begin : krow
    assign keyb_row_o[gi] = keyb_row_n[gi] ? 1'bz : 1'b0;
  end endgenerate

  // ------------------------------------------------------------------ SRAM
  // The core's SRAM signals are registered on the falling edge of ck16: glitch
  // free, and the read data is still back before the core samples it (next
  // rising edge). Power-on values keep the SRAM idle until the clock runs.
  reg [20:0] ra_q = 21'd0;
  reg lb_n_q = 1'b1, ub_n_q = 1'b1, we_n_q = 1'b1, oe_n_q = 1'b1, cs_n_q = 1'b1;
  reg doe_q = 1'b0, a0_q = 1'b0;
  reg [7:0] dq_q = 8'h00;
  //
  // The disc host gets the SRAM only in GA sequencer steps the CPC never uses
  // (core/ga.v: video 0-2 and 12-14, CPU 3-8, a CPU write's data held in 9):
  // reads in 10, 11 and 15, writes in 10 (their data held in 11).
  reg host_q = 1'b0, host_wr_q = 1'b0;
  wire h_slot = h_we ? (ga_seq == 4'd10) : (ga_seq == 4'd10 || ga_seq == 4'd11 || ga_seq == 4'd15);
  wire h_grant = h_req && h_slot && sram_we_n && por_n && lock_s[2];
  assign h_ack = host_q;                // data in sram_data_from_chip at this rising edge
  always @(negedge ck16) begin
    host_q <= h_grant;
    host_wr_q <= h_grant && h_we;
    cs_n_q <= ~lock_s[2];
    if (h_grant) begin
      ra_q <= {1'b1, h_addr[20:1]};
      a0_q <= h_addr[0];
      lb_n_q <= h_addr[0];
      ub_n_q <= ~h_addr[0];
      we_n_q <= ~h_we;
      oe_n_q <= h_we;
      dq_q <= h_wdata;
      doe_q <= h_we | ~we_n_q;
    end else begin
      ra_q <= {1'b0, sram_addr[20:1]};
      a0_q <= sram_addr[0];
      lb_n_q <= sram_addr[0];
      ub_n_q <= ~sram_addr[0];
      we_n_q <= sram_we_n | ~por_n;
      oe_n_q <= ~(sram_we_n | ~por_n);
      if (!host_wr_q) dq_q <= sram_data_to_chip;    // after a host write: hold its data
      doe_q <= ~(sram_we_n | ~por_n) | ~we_n_q;       // and one clock after WE
    end
  end
  assign ram_addr_o = ra_q;
  assign ram_lb_n_o = lb_n_q;
  assign ram_ub_n_o = ub_n_q;
  assign ram_cs_n_o = cs_n_q;
  assign ram_we_n_o = we_n_q;
  assign ram_oe_n_o = oe_n_q;
  assign ram_data_io = doe_q ? {dq_q, dq_q} : 16'bz;
  assign sram_data_from_chip = a0_q ? ram_data_io[15:8] : ram_data_io[7:0];

  // ------------------------------------------------------------------ video
  wire [7:0] v_r0, v_g0, v_b0;
  wire v_hs_n, v_vs_n, v_blank, v_frame;
  cpc_video video (
    .ck16(ck16),
    .r_in(red_oe ? {red, 1'b0} : 2'd1),
    .g_in(green_oe ? {green, 1'b0} : 2'd1),
    .b_in(blue_oe ? {blue, 1'b0} : 2'd1),
    .hsync_n(hsync_pal),
    .vsync_n(vsync_pal),
    .clk_pix(clk_pix),
    .r_out(v_r0), .g_out(v_g0), .b_out(v_b0),
    .hs_n(v_hs_n), .vs_n(v_vs_n), .blank(v_blank), .frame_start(v_frame)
  );

  // ------------------------------------------------------------------ status squares
  // Hardware diagnosis (2026-12-09): a dark box at the top left with rows of
  // squares, green = 1, red = 0, most significant bit on the left.
  //   row 0: lock1 lock2 locked(sync) por_n RESET-not-pressed rom_initialised kbd_mreset SRAM-CS
  //   row 1: CPU PC (last opcode fetch address), live
  //   row 2: byte read from SRAM at the lower ROM's address 0 (OS6128: 01h) | PC moved, PC >= 0100h, GA written
  //   row 3: high byte of the last I/O address, live
  //   rows 4-7: the first four opcode fetches after reset: 16 address bits, gap, 8 data bits
  //             (OS6128 expected: 0000 01 / 0003 ED / 0004 49 / 0005 C3)
  reg [7:0] rom0 = 8'h00;
  reg pc_moved = 1'b0, pc_hi = 1'b0, ga_wr = 1'b0;
  always @(posedge ck16) begin
    if (ra_q == 21'h032000 && !a0_q && !oe_n_q && !cs_n_q) rom0 <= ram_data_io[7:0];
    if (debug2[31:16] != 16'h0000) pc_moved <= 1'b1;
    if (debug2[31:24] != 8'h00) pc_hi <= 1'b1;
    if (debug2[15:8] == 8'h7F) ga_wr <= 1'b1;
  end
  wire [7:0]  st0 = {lock1, lock2, &lock_s, por_n, ~btn_reset, host_rom_initialised, kbd_mreset, ~cs_n_q};
  wire [15:0] st1 = debug2[31:16];
  wire [10:0] st2 = {rom0, pc_moved, pc_hi, ga_wr};
  wire [7:0]  st3 = debug2[15:8];
  reg [42:0] st_a = 43'd0, st_b = 43'd0;
  reg [95:0] m1_a = 96'd0, m1_b = 96'd0;
  always @(posedge clk_pix) begin
    st_a <= {st0, st1, st2, st3};
    st_b <= st_a;
    m1_a <= dbg_m1;
    m1_b <= m1_a;
  end
  reg [9:0] ox = 10'd0, oy = 10'd0;
  reg ob_d = 1'b1;
  always @(posedge clk_pix) begin
    ob_d <= v_blank;
    if (v_blank) ox <= 10'd0; else ox <= ox + 10'd1;
    if (!v_vs_n) oy <= 10'd0;
    else if (ob_d && !v_blank) oy <= oy + 10'd1;
  end
  wire [9:0] dx = ox - 10'd16, dy = oy - 10'd16;
  wire in_box = (ox >= 10'd8) && (ox < 10'd424) && (oy >= 10'd8) && (oy < 10'd152);
  wire [4:0] col = dx[9:4];
  wire [2:0] row = dy[6:4];
  wire in_cell = (ox >= 10'd16) && (oy >= 10'd16) && (dx[3:0] < 4'd12) && (dy[3:0] < 4'd12) && (dy < 10'd128);
  reg bitv, bitok;
  always @* begin
    bitok = 1'b0; bitv = 1'b0;
    case (row)
      3'd0: if (col < 5'd8)  begin bitok = 1'b1; bitv = st_b[42 - col]; end
      3'd1: if (col < 5'd16) begin bitok = 1'b1; bitv = st_b[34 - col]; end
      3'd2: if (col < 5'd11) begin bitok = 1'b1; bitv = st_b[18 - col]; end
      3'd3: if (col < 5'd8)  begin bitok = 1'b1; bitv = st_b[7 - col]; end
      default: begin   // rows 4-7: log entry (row-4): address in cols 0-15, data in cols 17-24
        if (col < 5'd16) begin bitok = 1'b1; bitv = m1_b[95 - 24*(row-3'd4) - col]; end
        else if (col >= 5'd17 && col < 5'd25) begin bitok = 1'b1; bitv = m1_b[95 - 24*(row-3'd4) - 16 - (col-5'd17)]; end
      end
    endcase
  end
  // debug overlay off in release builds (set to 1 to show the status squares)
  localparam DEBUG_OVERLAY = 1'b0;
  wire show = DEBUG_OVERLAY && in_cell && bitok;
  wire box  = DEBUG_OVERLAY && in_box;
  wire [7:0] v_r = show ? (bitv ? 8'd0 : 8'd255) : box ? 8'd16 : v_r0;
  wire [7:0] v_g = show ? (bitv ? 8'd255 : 8'd0) : box ? 8'd16 : v_g0;
  wire [7:0] v_b = show ? 8'd0 : box ? 8'd16 : v_b0;

  // VGA: ADV7125 takes the high nibble, the 74ALVC574 the low one (DDR pins)
  reg [7:0] vga_r_q = 8'd0, vga_g_q = 8'd0, vga_b_q = 8'd0;
  reg [1:0] vga_hs_q = 2'b11, vga_vs_q = 2'b11;
  always @(posedge clk_pix) begin
    vga_hs_q <= {vga_hs_q[0], v_hs_n};
    vga_vs_q <= {vga_vs_q[0], v_vs_n};
    vga_r_q <= v_r;
    vga_g_q <= v_g;
    vga_b_q <= v_b;
  end
  ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_vgaclk
    (.Q(vgaclk_o), .C(clk_pix), .CE(1'b1), .D1(1'b1), .D2(1'b0), .R(1'b0), .S(1'b0));
  ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_vgaclkn
    (.Q(vgaclkn_o), .C(clk_pix), .CE(1'b1), .D1(1'b0), .D2(1'b1), .R(1'b0), .S(1'b0));
  ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_hs
    (.Q(hsync_o), .C(clk_pix), .CE(1'b1), .D1(vga_hs_q[1]), .D2(vga_hs_q[1]), .R(1'b0), .S(1'b0));
  ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) oddr_vs
    (.Q(vsync_o), .C(clk_pix), .CE(1'b1), .D1(vga_vs_q[1]), .D2(vga_vs_q[1]), .R(1'b0), .S(1'b0));
  generate for (gi = 0; gi < 4; gi = gi + 1) begin : vga_rgb
    ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) or_
      (.Q(rgb_r_o[gi]), .C(clk_pix_ph), .CE(1'b1), .D1(vga_r_q[gi]), .D2(vga_r_q[gi + 4]), .R(1'b0), .S(1'b0));
    ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) og_
      (.Q(rgb_g_o[gi]), .C(clk_pix_ph), .CE(1'b1), .D1(vga_g_q[gi]), .D2(vga_g_q[gi + 4]), .R(1'b0), .S(1'b0));
    ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) ob_
      (.Q(rgb_b_o[gi]), .C(clk_pix_ph), .CE(1'b1), .D1(vga_b_q[gi]), .D2(vga_b_q[gi + 4]), .R(1'b0), .S(1'b0));
  end endgenerate

  // ------------------------------------------------------------------ audio
  // the core's mixer alternates AY and beeper every clock: add each pair
  reg [8:0] al_p = 9'd0, ar_p = 9'd0;
  reg [9:0] al_sum = 10'd0, ar_sum = 10'd0;
  reg [10:0] dsm_l = 11'd0, dsm_r = 11'd0;
  always @(posedge ck16) begin
    al_p <= audio_out_left;
    ar_p <= audio_out_right;
    al_sum <= audio_out_left + al_p;
    ar_sum <= audio_out_right + ar_p;
    dsm_l <= {1'b0, dsm_l[9:0]} + {1'b0, al_sum};   // first order sigma-delta
    dsm_r <= {1'b0, dsm_r[9:0]} + {1'b0, ar_sum};
  end
  assign audioext_l_o = dsm_l[10];
  assign audioext_r_o = dsm_r[10];
  assign audioint_o = 1'b0;
  assign mic_port_o = 1'b0;

  // to the pixel clock for HDMI (16-bit signed; slow changing, two-stage sync)
  reg [9:0] pl_1 = 10'd0, pl_2 = 10'd0, pr_1 = 10'd0, pr_2 = 10'd0;
  always @(posedge clk_pix) begin
    pl_1 <= al_sum; pl_2 <= pl_1;
    pr_1 <= ar_sum; pr_2 <= pr_1;
  end
  wire [15:0] pcm_l = {1'b0, pl_2, 5'd0};
  wire [15:0] pcm_r = {1'b0, pr_2, 5'd0};

  // ------------------------------------------------------------------ HDMI
  wire [9:0] tmds_r, tmds_g, tmds_b;
  hdmi hdmi_enc (
    .I_CLK_PIXEL(clk_pix),
    .I_R(v_r), .I_G(v_g), .I_B(v_b),
    .I_BLANK(v_blank),
    .I_HSYNC(v_hs_n),
    .I_VSYNC(v_vs_n),
    .I_576P_N(1'b0),
    .I_AUDIO_ENABLE(1'b1),
    .I_AUDIO_PCM_L(pcm_l),
    .I_AUDIO_PCM_R(pcm_r),
    .O_RED(tmds_r), .O_GREEN(tmds_g), .O_BLUE(tmds_b)
  );
  hdmi_out_xilinx_a7 hdmi_ser (
    .clock_pixel_i(clk_pix),
    .clock_tdms_i(clk_tmds),
    .clock_tdms_n_i(1'b0),
    .red_i(tmds_r), .green_i(tmds_g), .blue_i(tmds_b),
    .tmds_out_p(hdmi_p_o),
    .tmds_out_n(hdmi_n_o)
  );

  // ------------------------------------------------------------------ back to the Next
  // DRIVE button (or Ctrl+Alt+Backspace on PS/2): ICAPE2 IPROG, boot address 0
  reg reboot_q = 1'b0;
  reg [3:0] icap_step = 4'd0;
  reg icap_csib = 1'b1;
  reg [31:0] icap_d = 32'hFFFFFFFF;
  wire reboot = btn_drive | ~kbd_mreset;
  function [31:0] bitswap(input [31:0] x);   // ICAP: bits of each byte reversed
    integer b, j;
    begin
      for (b = 0; b < 4; b = b + 1)
        for (j = 0; j < 8; j = j + 1)
          bitswap[8 * b + j] = x[8 * b + 7 - j];
    end
  endfunction
  reg [31:0] seq;
  always @* begin
    case (icap_step)
      4'd1: seq = 32'hFFFFFFFF;   // dummy
      4'd2: seq = 32'hAA995566;   // sync
      4'd3: seq = 32'h20000000;   // noop
      4'd4: seq = 32'h30020001;   // write WBSTAR
      4'd5: seq = 32'h00000000;   //   boot address 0 (TBBlue boot loader -> Next)
      4'd6: seq = 32'h30008001;   // write CMD
      4'd7: seq = 32'h0000000F;   //   IPROG
      default: seq = 32'h20000000;
    endcase
  end
  always @(posedge ck16) begin
    reboot_q <= reboot;
    icap_csib <= 1'b1;
    if (icap_step == 4'd0) begin
      if (reboot && !reboot_q && por_n) icap_step <= 4'd1;
    end else if (icap_step <= 4'd8) begin
      icap_csib <= 1'b0;
      icap_d <= bitswap(seq);
      icap_step <= icap_step + 4'd1;
    end
  end
  ICAPE2 #(.ICAP_WIDTH("X32")) icap (
    .CLK(ck16), .CSIB(icap_csib), .RDWRB(1'b0), .I(icap_d), .O()
  );

  // ------------------------------------------------------------------ parked I/O
  assign ps2_pin6_io = 1'bz;
  assign ps2_pin2_io = 1'bz;
  assign sd_cs0_n_o = 1'b1;
  assign sd_cs1_n_o = 1'b1;
  assign sd_sclk_o = 1'b0;
  assign sd_mosi_o = 1'b0;
  assign flash_cs_n_o = 1'b1;
  assign flash_sclk_o = 1'b0;
  assign flash_mosi_o = 1'b0;
  assign flash_wp_o = 1'b0;
  assign flash_hold_o = 1'b1;
  assign bus_rst_n_io = 1'bz;
  assign bus_clk35_o = 1'b1;
  assign bus_addr_o = 16'bz;
  assign bus_data_io = 8'bz;
  assign bus_int_n_o = 1'bz;
  assign bus_ramcs_io = 1'bz;
  assign bus_rd_n_io = 1'b1;
  assign bus_wr_n_o = 1'b1;
  assign bus_halt_n_o = 1'b1;
  assign bus_iorq_n_o = 1'b1;
  assign bus_m1_n_o = 1'b1;
  assign bus_mreq_n_o = 1'b1;
  assign bus_rfsh_n_o = 1'b1;
  assign bus_busack_n_o = 1'b1;
  assign bus_y_o = 1'b1;
  assign bus_p3_mtr_n_o = 1'b1;
  assign bus_p3_drd_n_o = 1'b1;
  assign bus_p3_dwr_n_o = 1'b1;
  assign i2c_scl_io = 1'bz;
  assign i2c_sda_io = 1'bz;
  assign esp_gpio0_io = 1'bz;
  assign esp_gpio2_io = 1'bz;
  assign esp_tx_o = 1'b1;
  assign esp_cts_n_o = 1'b1;
  assign accel_io = 28'bz;
  assign adc_control_o = 1'b0;
  assign extras_o = 1'b0;
  assign extras_2_io = 1'bz;
  assign extras_3_io = 1'bz;
endmodule
