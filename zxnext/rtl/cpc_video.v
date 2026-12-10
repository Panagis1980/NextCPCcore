`timescale 1ns / 1ps
`default_nettype none
// CPC video (16 MHz, 15.625 kHz, 312 lines) -> 720x576p50 (27 MHz, CEA-861 VIC 17
// timing but 624 lines), frame locked: clk_pix is exactly 27/16 of ck16 (clock_cpc.v),
// so a CPC line (1024 ck16) lasts exactly two output lines (2 x 864 clk_pix).
//
// Write side (ck16): each CPC line from the falling edge of hsync_n is stored in a
// 4-line ring buffer, even and odd pixels in two banks.
// Read side (clk_pix): both output lines of a pair show the CPC line written two
// lines earlier, scaled 1024 -> 864 (each output pixel = 32/27 CPC pixels) with
// linear interpolation between the two nearest CPC pixels.
// Lock: the output counters are set to (H_LOCK, V_LOCK) at the CPC's vsync, if they
// are more than a few pixels away from there (so normally only once).
module cpc_video #(
  parameter integer X0_IDX = 149,     // CPC pixel (from hsync_n falling) at output x = 0
  parameter integer X0_FRAC = 9,      //   + X0_FRAC/27
  parameter integer LINE0 = 26,       // CPC line (from the first hsync after vsync) at output y = 0
  parameter integer V_TOTAL = 624     // output lines per frame (two CPC frames of 312 lines)
  ) (
  // CPC side
  input  wire       ck16,
  input  wire [1:0] r_in,             // 0 = off, 1 = half, 2 = full
  input  wire [1:0] g_in,
  input  wire [1:0] b_in,
  input  wire       hsync_n,
  input  wire       vsync_n,
  // output side
  input  wire       clk_pix,
  output reg  [7:0] r_out,
  output reg  [7:0] g_out,
  output reg  [7:0] b_out,
  output reg        hs_n,
  output reg        vs_n,
  output reg        blank,
  output wire       frame_start        // one clk_pix at the first active pixel of a frame
  );

  // CEA-861 720x576p: H 720 + 12 + 64 + 68 = 864, V 576 + 5 + 5 + 39 (38 here)
  localparam H_ACT = 720, H_SS = 732, H_SE = 796, H_TOT = 864;
  localparam V_ACT = 576, V_SS = 581, V_SE = 586;
  // where the counters are put at the CPC vsync: output line 0 shows CPC line LINE0,
  // read two lines behind the writer
  localparam integer PAIRS_BEFORE = LINE0 + 2;              // output line pairs from the lock to y = 0
  localparam integer V_LOCK = V_TOTAL - 2 * PAIRS_BEFORE;
  localparam integer H_LOCK = 8;     // (+-3 tolerated: synchroniser jitter)

  // ---------------------------------------------------------------- write side
  reg hs_q = 1'b1, vs_q = 1'b1, vs_seen = 1'b0;
  reg [9:0] wx = 10'd0;
  reg [1:0] wslot = 2'd0;
  reg vs_tog = 1'b0;
  reg [5:0] wpix = 6'd0;
  always @(posedge ck16) begin
    hs_q <= hsync_n;
    vs_q <= vsync_n;
    wpix <= {r_in, g_in, b_in};
    if (vs_q && !vsync_n) begin
      vs_seen <= 1'b1;
      vs_tog <= ~vs_tog;              // tells the read side
    end
    if (hs_q && !hsync_n) begin       // new CPC line
      wx <= 10'd0;
      if (vs_seen) begin
        wslot <= 2'd0;                // first line after vsync = slot 0
        vs_seen <= 1'b0;
      end else
        wslot <= wslot + 2'd1;
    end else if (wx != 10'd1023)
      wx <= wx + 10'd1;
  end

  reg [5:0] bank_e [0:2047];
  reg [5:0] bank_o [0:2047];
  always @(posedge ck16) begin
    if (!wx[0]) bank_e[{wslot, wx[9:1]}] <= wpix;
    else        bank_o[{wslot, wx[9:1]}] <= wpix;
  end

  // ---------------------------------------------------------------- read side
  reg [2:0] vs_sync = 3'b000;
  reg [9:0] h = 10'd0, v = 10'd0;
  reg [1:0] rslot = 2'd0;              // slot of the CPC line shown
  reg rpar = 1'b0;                     // 0 = first, 1 = second output line of the pair
  reg [10:0] idx = 11'd0;              // CPC pixel index (bit 10: past the end)
  reg [4:0] frac = 5'd0;               // 0..26 (27ths of a CPC pixel)

  wire lock_ev = vs_sync[2] ^ vs_sync[1];
  wire far = (v != V_LOCK) || (h < H_LOCK - 3) || (h > H_LOCK + 3);

  always @(posedge clk_pix) begin
    vs_sync <= {vs_sync[1:0], vs_tog};
    if (lock_ev && far) begin
      h <= H_LOCK;
      v <= V_LOCK;
      rslot <= 2'd0;                   // pair k shows slot k - 2: two CPC lines behind the writer
      rpar <= 1'b0;
    end else if (h == H_TOT - 1) begin
      h <= 10'd0;
      v <= (v == V_TOTAL - 1) ? 10'd0 : v + 10'd1;
      rpar <= ~rpar;
      if (rpar) rslot <= rslot + 2'd1;
    end else
      h <= h + 10'd1;
    // horizontal position in the CPC line: restart before x = 0
    if (h == H_TOT - 1) begin
      idx <= X0_IDX;
      frac <= X0_FRAC;
    end else if (frac >= 5'd22) begin  // + 32/27 = 1 + 5/27
      idx <= idx + 11'd2;
      frac <= frac - 5'd22;
    end else begin
      idx <= idx + 11'd1;
      frac <= frac + 5'd5;
    end
  end

  // stage 1: read the two neighbours (even and odd banks)
  wire [1:0] show_slot = rslot - 2'd2;
  wire [9:0] i0 = idx[9:0];
  wire [9:0] ie = i0[0] ? i0 + 10'd1 : i0;   // the even pixel of the pair (i0, i0+1)
  reg [5:0] pe, po;
  reg odd1, past1;
  reg [4:0] frac1;
  reg [9:0] h1, v1;
  always @(posedge clk_pix) begin
    pe <= bank_e[{show_slot, ie[9:1]}];
    po <= bank_o[{show_slot, i0[9:1]}];
    odd1 <= i0[0];
    past1 <= idx[10] || i0 == 10'd1023;
    frac1 <= frac;
    h1 <= h;
    v1 <= v;
  end

  // stage 2: interpolate p0 = pixel i0, p1 = pixel i0 + 1 with weight w = frac * 32/27
  function [7:0] level(input [1:0] l);
    level = (l == 2'd0) ? 8'd0 : (l == 2'd1) ? 8'd128 : 8'd255;
  endfunction
  function [4:0] wt(input [4:0] f);    // round(f * 32 / 27), as a table (no divider)
    case (f)
      5'd0: wt = 5'd0;    5'd1: wt = 5'd1;    5'd2: wt = 5'd2;    5'd3: wt = 5'd4;
      5'd4: wt = 5'd5;    5'd5: wt = 5'd6;    5'd6: wt = 5'd7;    5'd7: wt = 5'd8;
      5'd8: wt = 5'd9;    5'd9: wt = 5'd11;   5'd10: wt = 5'd12;  5'd11: wt = 5'd13;
      5'd12: wt = 5'd14;  5'd13: wt = 5'd15;  5'd14: wt = 5'd17;  5'd15: wt = 5'd18;
      5'd16: wt = 5'd19;  5'd17: wt = 5'd20;  5'd18: wt = 5'd21;  5'd19: wt = 5'd23;
      5'd20: wt = 5'd24;  5'd21: wt = 5'd25;  5'd22: wt = 5'd26;  5'd23: wt = 5'd27;
      5'd24: wt = 5'd28;  5'd25: wt = 5'd30;  5'd26: wt = 5'd31;  default: wt = 5'd31;
    endcase
  endfunction
  wire [5:0] p0 = odd1 ? po : pe;
  wire [5:0] p1 = odd1 ? pe : po;
  wire [5:0] w1 = past1 ? 6'd0 : {1'b0, wt(frac1)};
  wire [5:0] w0 = 6'd32 - w1;
  wire [13:0] mr = level(p0[5:4]) * w0 + level(p1[5:4]) * w1;
  wire [13:0] mg = level(p0[3:2]) * w0 + level(p1[3:2]) * w1;
  wire [13:0] mb = level(p0[1:0]) * w0 + level(p1[1:0]) * w1;
  wire act = (h1 < H_ACT) && (v1 < V_ACT);
  always @(posedge clk_pix) begin
    r_out <= act ? mr[12:5] : 8'd0;
    g_out <= act ? mg[12:5] : 8'd0;
    b_out <= act ? mb[12:5] : 8'd0;
    blank <= ~act;
    hs_n <= ~(h1 >= H_SS && h1 < H_SE);
    vs_n <= ~(v1 >= V_SS && v1 < V_SE);
  end
  assign frame_start = (h1 == 10'd0) && (v1 == 10'd0);
endmodule
