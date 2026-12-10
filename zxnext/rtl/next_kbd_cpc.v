`timescale 1ns / 1ps
`default_nettype none
// ZX Spectrum Next membrane keyboard -> Amstrad CPC key matrix.
//
// Membrane: 8 rows (driven low one at a time, open drain), 7 columns (pull-ups)
//   row  col0  col1  col2  col3  col4  | col5        col6
//   0    CS    Z     X     C     V     | EXTEND      UP
//   1    A     S     D     F     G     | CAPS LOCK   GRAPH
//   2    Q     W     E     R     T     | TRUE VIDEO  INV VIDEO
//   3    1     2     3     4     5     | BREAK       EDIT
//   4    0     9     8     7     6     | ;           "
//   5    P     O     I     U     Y     | ,           .
//   6    ENTER L     K     J     H     | DELETE      RIGHT
//   7    SPACE SS    M     N     B     | LEFT        DOWN
//
// CPC mapping:
//   letters, digits, ENTER (RETURN), SPACE : same keys;  CAPS SHIFT : SHIFT
//   SYMBOL SHIFT + key : the symbol printed on the Next key (P " O ; L = K + J -
//     H ^ Z : X pound C ? V / B * N , M . R < T > Y [ U ] F { G } D \ S |,
//     1-0: ! @ # $ % & ' ( ) _)
//   cursor keys : cursor keys;  DELETE : DEL;  BREAK : ESC;  EDIT : COPY
//   CAPS LOCK : CAPS LOCK;  INV VIDEO : CONTROL;  TRUE VIDEO : TAB;  GRAPH : CLR
//   ; " , . keys : those symbols
//   EXTEND + 0-9 : f0-f9 (keypad);  EXTEND + . : f.;  EXTEND + ENTER : keypad ENTER
module next_kbd_cpc (
  input  wire       clk,              // 16 MHz
  output wire [7:0] membrane_rows_n,  // 0 = drive the row low
  input  wire [6:0] membrane_cols,
  input  wire [3:0] cpc_row,          // PPI port C: row being read
  output wire [7:0] cpc_cols          // active low
  );

  // ---- scan: 2^9 clocks per row (32 us), sampled at the end of the row time
  reg [2:0] row = 3'd0;
  reg [8:0] timer = 9'd0;
  reg [6:0] c1 = 7'h7F, c2 = 7'h7F;
  reg [6:0] zx [0:7];                 // 1 = pressed
  integer i;
  initial for (i = 0; i < 8; i = i + 1) zx[i] = 7'd0;
  always @(posedge clk) begin
    c1 <= membrane_cols;
    c2 <= c1;
    timer <= timer + 9'd1;
    if (timer == 9'h1FF) begin
      zx[row] <= ~c2;
      row <= row + 3'd1;
    end
  end
  assign membrane_rows_n = ~(8'd1 << row);

  // ---- translation (registered)
  wire cs = zx[0][0], ss = zx[7][1], ex = zx[0][5];
  reg [79:0] mv = 80'd0;              // CPC matrix, 1 = pressed, bit 8*row + column

  // symbol keys: (pressed, row, bit, needs SHIFT)
  reg [79:0] nv;
  reg need_sh, no_sh;
  always @(posedge clk) begin : xlate
    nv = 80'd0;
    need_sh = 1'b0;
    no_sh = 1'b0;
    if (ex) begin
      // EXTEND: function keys (keypad)
      if (zx[4][0]) nv[15] = 1'b1;   // 0 -> f0
      if (zx[3][0]) nv[13] = 1'b1;   // 1 -> f1
      if (zx[3][1]) nv[14] = 1'b1;   // 2 -> f2
      if (zx[3][2]) nv[5] = 1'b1;   // 3 -> f3
      if (zx[3][3]) nv[20] = 1'b1;   // 4 -> f4
      if (zx[3][4]) nv[12] = 1'b1;   // 5 -> f5
      if (zx[4][4]) nv[4] = 1'b1;   // 6 -> f6
      if (zx[4][3]) nv[10] = 1'b1;   // 7 -> f7
      if (zx[4][2]) nv[11] = 1'b1;   // 8 -> f8
      if (zx[4][1]) nv[3] = 1'b1;   // 9 -> f9
      if (zx[5][6] || zx[7][2]) nv[7] = 1'b1;   // . or M -> f.
      if (zx[6][0]) nv[6] = 1'b1;   // ENTER -> keypad ENTER
    end else if (ss) begin
      // SYMBOL SHIFT: symbols
      if (zx[3][0]) begin nv[64] = 1'b1; need_sh = 1'b1; end   // 1 !
      if (zx[3][1]) begin nv[26] = 1'b1; no_sh = 1'b1; end     // 2 @
      if (zx[3][2]) begin nv[57] = 1'b1; need_sh = 1'b1; end   // 3 #
      if (zx[3][3]) begin nv[56] = 1'b1; need_sh = 1'b1; end   // 4 $
      if (zx[3][4]) begin nv[49] = 1'b1; need_sh = 1'b1; end   // 5 %
      if (zx[4][4]) begin nv[48] = 1'b1; need_sh = 1'b1; end   // 6 &
      if (zx[4][3]) begin nv[41] = 1'b1; need_sh = 1'b1; end   // 7 '
      if (zx[4][2]) begin nv[40] = 1'b1; need_sh = 1'b1; end   // 8 (
      if (zx[4][1]) begin nv[33] = 1'b1; need_sh = 1'b1; end   // 9 )
      if (zx[4][0]) begin nv[32] = 1'b1; need_sh = 1'b1; end   // 0 _
      if (zx[5][0]) begin nv[65] = 1'b1; need_sh = 1'b1; end   // P "
      if (zx[5][1]) begin nv[28] = 1'b1; no_sh = 1'b1; end     // O ;
      if (zx[6][1]) begin nv[25] = 1'b1; need_sh = 1'b1; end   // L =
      if (zx[6][2]) begin nv[28] = 1'b1; need_sh = 1'b1; end   // K +
      if (zx[6][3]) begin nv[25] = 1'b1; no_sh = 1'b1; end     // J -
      if (zx[6][4]) begin nv[24] = 1'b1; no_sh = 1'b1; end     // H ^
      if (zx[0][1]) begin nv[29] = 1'b1; no_sh = 1'b1; end     // Z :
      if (zx[0][2]) begin nv[24] = 1'b1; need_sh = 1'b1; end   // X pound
      if (zx[0][3]) begin nv[30] = 1'b1; need_sh = 1'b1; end   // C ?
      if (zx[0][4]) begin nv[30] = 1'b1; no_sh = 1'b1; end     // V /
      if (zx[7][4]) begin nv[29] = 1'b1; need_sh = 1'b1; end   // B *
      if (zx[7][3]) begin nv[39] = 1'b1; no_sh = 1'b1; end     // N ,
      if (zx[7][2]) begin nv[31] = 1'b1; no_sh = 1'b1; end     // M .
      if (zx[2][3]) begin nv[39] = 1'b1; need_sh = 1'b1; end   // R <
      if (zx[2][4]) begin nv[31] = 1'b1; need_sh = 1'b1; end   // T >
      if (zx[5][4]) begin nv[17] = 1'b1; no_sh = 1'b1; end     // Y [
      if (zx[5][3]) begin nv[19] = 1'b1; no_sh = 1'b1; end     // U ]
      if (zx[1][3]) begin nv[17] = 1'b1; need_sh = 1'b1; end   // F {
      if (zx[1][4]) begin nv[19] = 1'b1; need_sh = 1'b1; end   // G }
      if (zx[1][2]) begin nv[22] = 1'b1; no_sh = 1'b1; end     // D backslash
      if (zx[1][1]) begin nv[26] = 1'b1; need_sh = 1'b1; end   // S |
      if (zx[6][0]) nv[18] = 1'b1;                              // ENTER
      if (zx[7][0]) nv[47] = 1'b1;                              // SPACE
    end else begin
      // plain keys
      nv[64] = zx[3][0]; nv[65] = zx[3][1]; nv[57] = zx[3][2]; nv[56] = zx[3][3]; nv[49] = zx[3][4];
      nv[32] = zx[4][0]; nv[33] = zx[4][1]; nv[40] = zx[4][2]; nv[41] = zx[4][3]; nv[48] = zx[4][4];
      nv[67] = zx[2][0]; nv[59] = zx[2][1]; nv[58] = zx[2][2]; nv[50] = zx[2][3]; nv[51] = zx[2][4];
      nv[27] = zx[5][0]; nv[34] = zx[5][1]; nv[35] = zx[5][2]; nv[42] = zx[5][3]; nv[43] = zx[5][4];
      nv[69] = zx[1][0]; nv[60] = zx[1][1]; nv[61] = zx[1][2]; nv[53] = zx[1][3]; nv[52] = zx[1][4];
      nv[18] = zx[6][0]; nv[36] = zx[6][1]; nv[37] = zx[6][2]; nv[45] = zx[6][3]; nv[44] = zx[6][4];
      nv[71] = zx[0][1]; nv[63] = zx[0][2]; nv[62] = zx[0][3]; nv[55] = zx[0][4];
      nv[47] = zx[7][0]; nv[38] = zx[7][2]; nv[46] = zx[7][3]; nv[54] = zx[7][4];
      nv[21] = cs;                                              // CAPS SHIFT -> SHIFT
    end
    // the Next's extra keys (with or without the shifts)
    if (zx[0][6]) nv[0] = 1'b1;                                // UP
    if (zx[7][6]) nv[2] = 1'b1;                                // DOWN
    if (zx[7][5]) nv[8] = 1'b1;                                // LEFT
    if (zx[6][6]) nv[1] = 1'b1;                                // RIGHT
    if (zx[6][5]) nv[79] = 1'b1;                                // DELETE -> DEL
    if (zx[3][5]) nv[66] = 1'b1;                                // BREAK -> ESC
    if (zx[3][6]) nv[9] = 1'b1;                                // EDIT -> COPY
    if (zx[1][5]) nv[70] = 1'b1;                                // CAPS LOCK
    if (zx[1][6]) nv[16] = 1'b1;                                // GRAPH -> CLR
    if (zx[2][5]) nv[68] = 1'b1;                                // TRUE VIDEO -> TAB
    if (zx[2][6]) nv[23] = 1'b1;                                // INV VIDEO -> CONTROL
    if (zx[4][5]) begin nv[28] = 1'b1; no_sh = 1'b1; end        // ;
    if (zx[4][6]) begin nv[65] = 1'b1; need_sh = 1'b1; end      // "
    if (zx[5][5]) begin nv[39] = 1'b1; no_sh = 1'b1; end        // ,
    if (zx[5][6] && !ex) begin nv[31] = 1'b1; no_sh = 1'b1; end // .
    // SHIFT: forced for shifted symbols, released for unshifted ones
    if (need_sh) nv[21] = 1'b1;
    else if (no_sh) nv[21] = 1'b0;
    mv <= nv;
  end

  assign cpc_cols = (cpc_row < 4'd10) ? ~mv[8 * cpc_row +: 8] : 8'hFF;
endmodule
