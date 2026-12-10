// Disc host for the CPC FDC (core/nec765a.v) on the ZX Next.
//
// On the ZXTRES the FDC hands every seek and sector transfer to the board's
// control module, which reads .dsk files from the SD card. The Next has no such
// module, so this block plays its part from a .dsk image that the Next firmware
// loads into SRAM before the core starts (core.cfg: resource=DISKA.DSK,128,
// i.e. the upper 2 MB of the SRAM, which the CPC itself never uses).
//
// Drive A only. Standard ("MV - CPC") and extended ("EXTENDED") images. Writes
// change the image in SRAM only: they last until the core is reloaded.
//
// Protocol (see nec765a.v):
//   disk_sr[31:30] seek drive 1/0, [29:28] read ID, [27:26] write, [25:24] read
//   sector, [23] ACK (FDC has taken the answer), [22] side, [21:15] head,
//   [14:8] cylinder, [7:0] sector ID
//   disk_cr[31:24] sector ID, [15:8] head, [6:5] disc in drive 1/0, [4] done,
//   [3] error, [2] write-protect error, [1:0] seek done drive 1/0
// Sector data go to the FDC through its input FIFO (byte on disk_data_in, written
// on the falling edge of disk_data_clkin) and come back through its output FIFO
// (disk_data_out, next byte on the falling edge of disk_data_clkout).
//
// SRAM: one byte per mem_req, done when mem_ack is high at a clock edge
// (mem_rdata valid then). The top level grants only slots the CPC never uses.

module dsk_host (
  input  wire        clk,
  input  wire        rst_n,
  input  wire [31:0] disk_sr,
  output reg  [31:0] disk_cr = 32'd0,
  output reg  [7:0]  fdc_din = 8'd0,
  output reg         fdc_clkin = 1'b0,
  input  wire [7:0]  fdc_dout,
  output reg         fdc_clkout = 1'b0,
  output reg         mem_req = 1'b0,
  output reg         mem_we = 1'b0,
  output reg  [20:0] mem_addr = 21'd0,      // byte offset in the image
  output reg  [7:0]  mem_wdata = 8'd0,
  input  wire        mem_ack,
  input  wire [7:0]  mem_rdata,
  output reg         disk_ok = 1'b0
);

  localparam OP_RID = 2'd0, OP_RD = 2'd1, OP_WR = 2'd2;

  localparam S_INIT    = 5'd0,  S_SIG     = 5'd1,  S_SIGCHK  = 5'd2,  S_GEOM    = 5'd3,
             S_IDLE    = 5'd4,  S_TRK     = 5'd5,  S_TSTD    = 5'd6,  S_TEXT    = 5'd7,
             S_TEXTCHK = 5'd8,  S_TINFO   = 5'd9,  S_TINFO2  = 5'd10, S_SECT    = 5'd11,
             S_SECT2   = 5'd12, S_SECT3   = 5'd13, S_RDATA   = 5'd14, S_RDATA2  = 5'd15,
             S_RDATA3  = 5'd16, S_WDATA   = 5'd17, S_WDATA2  = 5'd18, S_WDATA3  = 5'd19,
             S_ANSWER  = 5'd20, S_WAITACK = 5'd21, S_MEM     = 5'd22, S_RID     = 5'd23,
             S_RID2    = 5'd24, S_GEOM2   = 5'd25, S_SECT4   = 5'd26;

  reg [4:0]  st = S_INIT, ret = S_INIT;
  reg [7:0]  rb = 8'd0;                 // byte just read
  reg [3:0]  sub = 4'd0;                // step within a multi-byte read
  reg        sig_std = 1'b1, sig_ext = 1'b1, ext = 1'b0;
  reg [7:0]  ntracks = 8'd0;
  reg [7:0]  nsides = 8'd0;
  reg [15:0] tsize = 16'd0;

  reg [1:0]  op = OP_RD;
  reg [6:0]  cyl = 7'd0, cyl0 = 7'd0;   // request cylinder, drive A head position
  reg        side = 1'b0;
  reg [7:0]  want_r = 8'd0;             // sector ID asked for
  reg [7:0]  t = 8'd0, i = 8'd0;        // track index wanted, loop index
  reg [20:0] toff = 21'd0;              // track info block
  reg [20:0] dptr = 21'd0;              // sector data
  reg [7:0]  nsec = 8'd0, tn = 8'd0, j = 8'd0, rid_next = 8'd0;
  reg [7:0]  s_h = 8'd0, s_r = 8'd0;
  reg [15:0] slen = 16'd0;
  reg [9:0]  n = 10'd0, nmax = 10'd0;
  reg        err = 1'b0;

  wire request = (disk_sr[31:24] != 8'd0) && !disk_sr[23];

  // "MV - CPC" / "EXTENDED"
  function [7:0] sig_std_b(input [2:0] k);
    case (k) 0: sig_std_b = "M"; 1: sig_std_b = "V"; 2: sig_std_b = " "; 3: sig_std_b = "-";
             4: sig_std_b = " "; 5: sig_std_b = "C"; 6: sig_std_b = "P"; default: sig_std_b = "C"; endcase
  endfunction
  function [7:0] sig_ext_b(input [2:0] k);
    case (k) 0: sig_ext_b = "E"; 1: sig_ext_b = "X"; 2: sig_ext_b = "T"; 3: sig_ext_b = "E";
             4: sig_ext_b = "N"; 5: sig_ext_b = "D"; 6: sig_ext_b = "E"; default: sig_ext_b = "D"; endcase
  endfunction

  // sector data length in a standard image: 128 << N (N > 6 taken as 6)
  wire [15:0] std_len = 16'd128 << (tn > 8'd6 ? 3'd6 : tn[2:0]);

  always @(posedge clk) begin
    fdc_clkin <= 1'b0;
    fdc_clkout <= 1'b0;
    disk_cr[5] <= disk_ok;               // disc in drive A
    disk_cr[6] <= 1'b0;                  // drive B: never

    if (!rst_n) begin
      st <= S_INIT;
      mem_req <= 1'b0;
      disk_ok <= 1'b0;
      disk_cr <= 32'd0;
    end else case (st)

      // ---------------------------------------------------------------- SRAM read/write: rb <= byte
      S_MEM:
        if (mem_ack) begin
          mem_req <= 1'b0;
          rb <= mem_rdata;
          st <= ret;
        end

      // ---------------------------------------------------------------- image header
      S_INIT: begin
        sig_std <= 1'b1; sig_ext <= 1'b1; i <= 8'd0;
        st <= S_SIG;
      end
      S_SIG: begin                       // read signature byte i
        mem_addr <= {13'd0, i}; mem_we <= 1'b0; mem_req <= 1'b1;
        ret <= S_SIGCHK; st <= S_MEM;
      end
      S_SIGCHK: begin
        if (rb != sig_std_b(i[2:0])) sig_std <= 1'b0;
        if (rb != sig_ext_b(i[2:0])) sig_ext <= 1'b0;
        i <= i + 8'd1;
        if (i == 8'd7) begin sub <= 4'd0; st <= S_GEOM; end
        else st <= S_SIG;
      end
      S_GEOM: begin                      // 0x30 tracks, 0x31 sides, 0x32/0x33 track size
        mem_addr <= 21'h30 + sub; mem_we <= 1'b0; mem_req <= 1'b1;
        ret <= S_GEOM2; st <= S_MEM;
      end
      S_GEOM2: begin
        case (sub)
          4'd0: ntracks <= rb;
          4'd1: nsides <= rb;
          4'd2: tsize[7:0] <= rb;
          default: tsize[15:8] <= rb;
        endcase
        sub <= sub + 4'd1;
        if (sub == 4'd3) begin
          ext <= sig_ext;
          disk_ok <= (sig_std || sig_ext) && ntracks != 8'd0 && (nsides == 8'd1 || nsides == 8'd2);
          st <= S_IDLE;
        end else st <= S_GEOM;
      end

      // ---------------------------------------------------------------- wait for the FDC
      S_IDLE:
        if (request) begin
          err <= 1'b0;
          side <= disk_sr[22];
          if (disk_sr[31:30] != 2'b00) begin                    // SEEK / RECALIBRATE
`ifndef SYNTHESIS
            $display("dsk_host: SEEK drive %0d cyl %0d (disc %0d)", disk_sr[31], disk_sr[14:8], disk_ok);
`endif
            if (disk_sr[30]) cyl0 <= disk_sr[14:8];
            disk_cr[1:0] <= disk_sr[31:30];
            disk_cr[3] <= disk_sr[31] || !disk_ok;
            st <= S_WAITACK;
          end else if (disk_sr[29] || disk_sr[27] || disk_sr[25] || !disk_ok) begin
            disk_cr[4:3] <= 2'b11;                              // drive B / no disc: done, error
            st <= S_WAITACK;
          end else begin
            if (disk_sr[28]) begin
              op <= OP_RID; cyl <= cyl0;
            end else begin
              op <= disk_sr[26] ? OP_WR : OP_RD;
              cyl <= disk_sr[14:8];
              cyl0 <= disk_sr[14:8];                            // the FDC moves there too
              want_r <= disk_sr[7:0];
            end
            st <= S_TRK;
          end
        end

      // ---------------------------------------------------------------- find the track
      S_TRK: begin
        t <= (nsides == 8'd2) ? {cyl, side} : {1'b0, cyl};
        toff <= 21'h100; i <= 8'd0;
        if ({1'b0, cyl} >= ntracks || (side && nsides != 8'd2)) begin
          err <= 1'b1; st <= S_ANSWER;
        end else st <= ext ? S_TEXT : S_TSTD;
      end
      S_TSTD:                            // standard: all tracks tsize bytes
        if (i == t) st <= S_TINFO;
        else begin toff <= toff + {5'd0, tsize}; i <= i + 8'd1; end
      S_TEXT: begin                      // extended: size table at 0x34, in 256-byte units
        mem_addr <= 21'h34 + {13'd0, i}; mem_we <= 1'b0; mem_req <= 1'b1;
        ret <= S_TEXTCHK; st <= S_MEM;
      end
      S_TEXTCHK:
        if (i == t) begin
          if (rb == 8'd0) begin err <= 1'b1; st <= S_ANSWER; end   // unformatted track
          else st <= S_TINFO;
        end else begin
          toff <= toff + {5'd0, rb, 8'd0}; i <= i + 8'd1;
          st <= S_TEXT;
        end

      // ---------------------------------------------------------------- track info: 0x14 N, 0x15 sectors
      S_TINFO: begin
        mem_addr <= toff + 21'h15; mem_we <= 1'b0; mem_req <= 1'b1;
        ret <= S_TINFO2; st <= S_MEM; sub <= 4'd0;
      end
      S_TINFO2:
        if (sub == 4'd0) begin
          nsec <= rb;
          sub <= 4'd1;
          mem_addr <= toff + 21'h14; mem_req <= 1'b1;
          ret <= S_TINFO2; st <= S_MEM;
        end else begin
          tn <= rb;
          dptr <= toff + 21'h100;
          j <= 8'd0;
          if (nsec == 8'd0) begin err <= 1'b1; st <= S_ANSWER; end
          else if (op == OP_RID) st <= S_RID;
          else st <= S_SECT;
        end

      // ---------------------------------------------------------------- READ ID: next sector of the track
      S_RID: begin
        if (rid_next >= nsec) rid_next <= 8'd0;
        sub <= 4'd0;
        st <= S_RID2;
      end
      S_RID2:
        case (sub)
          4'd0: begin                      // H
            mem_addr <= toff + 21'h19 + {10'd0, rid_next, 3'd0}; mem_req <= 1'b1; mem_we <= 1'b0;
            sub <= 4'd1; ret <= S_RID2; st <= S_MEM;
          end
          4'd1: begin                      // R
            s_h <= rb;
            mem_addr <= toff + 21'h1A + {10'd0, rid_next, 3'd0}; mem_req <= 1'b1;
            sub <= 4'd2; ret <= S_RID2; st <= S_MEM;
          end
          default: begin
            s_r <= rb;
            rid_next <= rid_next + 8'd1;
            st <= S_ANSWER;
          end
        endcase

      // ---------------------------------------------------------------- find sector want_r
      S_SECT:
        if (j == nsec) begin err <= 1'b1; st <= S_ANSWER; end   // no such sector
        else begin
          mem_addr <= toff + 21'h1A + {10'd0, j, 3'd0}; mem_req <= 1'b1; mem_we <= 1'b0;   // R
          ret <= S_SECT2; st <= S_MEM;
        end
      S_SECT2: begin
        s_r <= rb;
        mem_addr <= toff + 21'h19 + {10'd0, j, 3'd0}; mem_req <= 1'b1;                   // H
        ret <= S_SECT3; st <= S_MEM;
      end
      S_SECT3: begin
        s_h <= rb;
        if (ext) begin
          sub <= 4'd0;
          mem_addr <= toff + 21'h1E + {10'd0, j, 3'd0}; mem_req <= 1'b1;               // length low
          ret <= S_SECT4; st <= S_MEM;
        end else begin
          slen <= std_len;
          st <= S_SECT4; sub <= 4'd2;
        end
      end
      S_SECT4:
        if (sub == 4'd0) begin
          slen[7:0] <= rb;
          sub <= 4'd1;
          mem_addr <= toff + 21'h1F + {10'd0, j, 3'd0}; mem_req <= 1'b1;               // length high
          ret <= S_SECT4; st <= S_MEM;
        end else begin
          if (sub == 4'd1) slen[15:8] <= rb;
          sub <= 4'd3;
          if (sub == 4'd3) begin                                      // slen is complete here
            if (s_r == want_r) begin
              n <= 10'd0;
              nmax <= (slen > 16'd512) ? 10'd512 : slen[9:0];
              if (slen == 16'd0) begin err <= 1'b1; st <= S_ANSWER; end
              else st <= (op == OP_WR) ? S_WDATA : S_RDATA;
            end else begin
              dptr <= dptr + {5'd0, slen};
              j <= j + 8'd1;
              st <= S_SECT;
            end
          end
        end

      // ---------------------------------------------------------------- sector -> FDC
      S_RDATA:
        if (n == nmax) st <= S_ANSWER;
        else begin
          mem_addr <= dptr + {11'd0, n}; mem_req <= 1'b1; mem_we <= 1'b0;
          ret <= S_RDATA2; st <= S_MEM;
        end
      S_RDATA2: begin                    // FIFO writes on the falling edge of clkin
        fdc_din <= rb;
        fdc_clkin <= 1'b1;
        st <= S_RDATA3;
      end
      S_RDATA3: begin                    // clkin back to 0 (default) this clock
        n <= n + 10'd1;
        st <= S_RDATA;
      end

      // ---------------------------------------------------------------- FDC -> sector (SRAM only)
      S_WDATA:
        if (n == nmax) st <= S_ANSWER;
        else begin
          mem_addr <= dptr + {11'd0, n}; mem_wdata <= fdc_dout; mem_req <= 1'b1; mem_we <= 1'b1;
          ret <= S_WDATA2; st <= S_MEM;
        end
      S_WDATA2: begin                    // next byte on the falling edge of clkout
        mem_we <= 1'b0;
        fdc_clkout <= 1'b1;
        st <= S_WDATA3;
      end
      S_WDATA3: begin
        n <= n + 10'd1;
        st <= S_WDATA;
      end

      // ---------------------------------------------------------------- answer and handshake
      S_ANSWER: begin
`ifndef SYNTHESIS
        $display("dsk_host: %s cyl %0d side %0d R %02x -> R %02x H %02x err %0d len %0d",
                 op == OP_RID ? "READID" : op == OP_WR ? "WRITE " : "READ  ", cyl, side, want_r, s_r, s_h, err, nmax);
`endif
        disk_cr[31:24] <= s_r;
        disk_cr[15:8] <= s_h;
        disk_cr[4] <= 1'b1;
        disk_cr[3] <= err;
        st <= S_WAITACK;
      end
      S_WAITACK:                         // FDC took it (ACK), or was reset
        if (disk_sr[23] || disk_sr[31:24] == 8'd0) begin
          disk_cr[4:0] <= 5'd0;
          st <= S_IDLE;
        end

      default: st <= S_INIT;
    endcase
  end

endmodule
