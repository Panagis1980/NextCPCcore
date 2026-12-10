`timescale 1ns / 1ps
`default_nettype none
// Z80 for the CPC core: T80a (real Z80 bus timing) with a split data bus.
// Replaces the A-Z80 based wrapper (t80_wrapper.v) of the original core,
// keeping its interface and its OUT (C),0 handling (ED 71 outputs 00).
module z80 (
  input  wire        reset_n,
  input  wire        clk,
  input  wire        wait_n,
  input  wire        int_n,
  input  wire        nmi_n,
  input  wire        busrq_n,
  output wire        m1_n,
  output wire        mreq_n,
  output wire        iorq_n,
  output wire        rd_n,
  output wire        wr_n,
  output wire        rfsh_n,
  output wire        halt_n,
  output wire        busak_n,
  output wire [15:0] A,
  input  wire [7:0]  di,
  output wire [7:0]  dout
  );

  wire [7:0] cpu_do;
  wire cpu_doe;

  T80a_split cpu (
    .RESET_n(reset_n),
    .CLK_n(clk),
    .WAIT_n(wait_n),
    .INT_n(int_n),
    .NMI_n(nmi_n),
    .BUSRQ_n(busrq_n),
    .M1_n(m1_n),
    .MREQ_n(mreq_n),
    .IORQ_n(iorq_n),
    .RD_n(rd_n),
    .WR_n(wr_n),
    .RFSH_n(rfsh_n),
    .HALT_n(halt_n),
    .BUSAK_n(busak_n),
    .A(A),
    .DI((!m1_n && !iorq_n) ? 8'hFF : di),   // interrupt acknowledge reads FF (IM 1)
    .DO(cpu_do),
    .DOE(cpu_doe)
  );

  // OUT (C),0 detector (ED 71): the NMOS Z80 puts 00 on the bus
  reg [2:0] state = 3'd0;
  reg [7:0] opcode = 8'h00;
  always @(posedge clk) begin
    if (mreq_n == 1'b0 && rd_n == 1'b0 && m1_n == 1'b0)
      opcode <= di;
    if (reset_n == 1'b0)
      state <= 3'd0;
    else begin
      case (state)
        3'd0: if (mreq_n == 1'b0 && rd_n == 1'b0 && m1_n == 1'b0) state <= 3'd1;
        3'd1: if (m1_n == 1'b1) state <= (opcode == 8'hED) ? 3'd2 : 3'd0;
        3'd2: if (mreq_n == 1'b0 && rd_n == 1'b0 && m1_n == 1'b0) state <= 3'd3;
        3'd3: if (m1_n == 1'b1) state <= (opcode == 8'h71) ? 3'd4 : 3'd0;
        3'd4: if (iorq_n == 1'b0) state <= 3'd5;
        3'd5: if (iorq_n == 1'b1) state <= 3'd0;
        default: state <= 3'd0;
      endcase
    end
  end

  assign dout = (state == 3'd4 || state == 3'd5) ? 8'h00 : cpu_do;
endmodule
