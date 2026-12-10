"""Generate sim/gls/bram_models.v: behavioural RAMB18E1 / RAMB36E1 models for the
gate-level simulations. yosys' cells_sim.v has only timing shells for these (their
outputs are never driven, so every block RAM reads 0 in a netlist simulation).

Covered (what the MSX2 and CPC netlists use): RAM_MODE TDP (widths 1, 2, 4, 9, 18,
and 36 on RAMB36) and SDP (36 on RAMB18, 72 on RAMB36), WRITE_FIRST / READ_FIRST /
NO_CHANGE, byte write enables, INIT_xx / INITP_xx contents, RSTRAM -> SRVAL.
Not covered: output registers (DOx_REG = 1), cascading, ECC.

    py scripts/gen_bram_models.py sim/gls/bram_models.v
"""
import sys


def model(name, n_init, n_initp, aw, dmax, wea_w, web_w):
    """aw: address bits used ([aw-1:0]), dmax: TDP data width (16 or 32)."""
    n, np_ = n_init * 256, n_initp * 256
    pmax = dmax // 8
    L = []
    a = L.append
    a(f"module {name} #(")
    a("    parameter integer DOA_REG = 0, parameter integer DOB_REG = 0,")
    for i in range(n_init):
        a(f"    parameter [255:0] INIT_{i:02X} = 256'h0,")
    for i in range(n_initp):
        a(f"    parameter [255:0] INITP_{i:02X} = 256'h0,")
    a("""    parameter [71:0] INIT_A = 72'h0, parameter [71:0] INIT_B = 72'h0,
    parameter [71:0] SRVAL_A = 72'h0, parameter [71:0] SRVAL_B = 72'h0,
    parameter RAM_EXTENSION_A = "NONE", parameter RAM_EXTENSION_B = "NONE",
    parameter RAM_MODE = "TDP",
    parameter integer READ_WIDTH_A = 0, parameter integer READ_WIDTH_B = 0,
    parameter integer WRITE_WIDTH_A = 0, parameter integer WRITE_WIDTH_B = 0,
    parameter WRITE_MODE_A = "WRITE_FIRST", parameter WRITE_MODE_B = "WRITE_FIRST",
    parameter RDADDR_COLLISION_HWCONFIG = "DELAYED_WRITE", parameter SIM_COLLISION_CHECK = "ALL",
    parameter SIM_DEVICE = "7SERIES", parameter RSTREG_PRIORITY_A = "RSTREG", parameter RSTREG_PRIORITY_B = "RSTREG",
    parameter EN_ECC_READ = "FALSE", parameter EN_ECC_WRITE = "FALSE", parameter INIT_FILE = "NONE",
    parameter [0:0] IS_CLKARDCLK_INVERTED = 1'b0, parameter [0:0] IS_CLKBWRCLK_INVERTED = 1'b0,
    parameter [0:0] IS_ENARDEN_INVERTED = 1'b0, parameter [0:0] IS_ENBWREN_INVERTED = 1'b0,
    parameter [0:0] IS_RSTRAMARSTRAM_INVERTED = 1'b0, parameter [0:0] IS_RSTRAMB_INVERTED = 1'b0,
    parameter [0:0] IS_RSTREGARSTREG_INVERTED = 1'b0, parameter [0:0] IS_RSTREGB_INVERTED = 1'b0
) (""")
    a(f"""    input CLKARDCLK, input CLKBWRCLK, input ENARDEN, input ENBWREN,
    input REGCEAREGCE, input REGCEB, input RSTRAMARSTRAM, input RSTRAMB, input RSTREGARSTREG, input RSTREGB,
    input [{13 if aw == 14 else 15}:0] ADDRARDADDR, input [{13 if aw == 14 else 15}:0] ADDRBWRADDR,
    input [{dmax - 1}:0] DIADI, input [{dmax - 1}:0] DIBDI, input [{pmax - 1}:0] DIPADIP, input [{pmax - 1}:0] DIPBDIP,
    input [{wea_w - 1}:0] WEA, input [{web_w - 1}:0] WEBWE,
    output reg [{dmax - 1}:0] DOADO, output reg [{dmax - 1}:0] DOBDO,
    output reg [{pmax - 1}:0] DOPADOP, output reg [{pmax - 1}:0] DOPBDOP""")
    if name == "RAMB36E1":
        a("""    , input CASCADEINA, input CASCADEINB, output CASCADEOUTA, output CASCADEOUTB,
    input INJECTDBITERR, input INJECTSBITERR, output DBITERR, output SBITERR,
    output [7:0] ECCPARITY, output [8:0] RDADDRECC""")
    a(");")
    if name == "RAMB36E1":
        a("    assign CASCADEOUTA = 1'b0; assign CASCADEOUTB = 1'b0; assign DBITERR = 1'b0; assign SBITERR = 1'b0;")
        a("    assign ECCPARITY = 8'h0; assign RDADDRECC = 9'h0;")
    a(f"""    localparam SDP = (RAM_MODE == "SDP");
    // data / parity bits of a word for a port width
    localparam integer RDA = SDP ? {2 * dmax} : (READ_WIDTH_A == 36 ? 32 : READ_WIDTH_A == 18 ? 16 : READ_WIDTH_A == 9 ? 8 : READ_WIDTH_A);
    localparam integer RPA = SDP ? {2 * pmax} : (READ_WIDTH_A == 36 ? 4 : READ_WIDTH_A == 18 ? 2 : READ_WIDTH_A == 9 ? 1 : 0);
    localparam integer WDA = WRITE_WIDTH_A == 36 ? 32 : WRITE_WIDTH_A == 18 ? 16 : WRITE_WIDTH_A == 9 ? 8 : WRITE_WIDTH_A;
    localparam integer WPA = WRITE_WIDTH_A == 36 ? 4 : WRITE_WIDTH_A == 18 ? 2 : WRITE_WIDTH_A == 9 ? 1 : 0;
    localparam integer RDB = READ_WIDTH_B == 36 ? 32 : READ_WIDTH_B == 18 ? 16 : READ_WIDTH_B == 9 ? 8 : READ_WIDTH_B;
    localparam integer RPB = READ_WIDTH_B == 36 ? 4 : READ_WIDTH_B == 18 ? 2 : READ_WIDTH_B == 9 ? 1 : 0;
    localparam integer WDB = SDP ? {2 * dmax} : (WRITE_WIDTH_B == 36 ? 32 : WRITE_WIDTH_B == 18 ? 16 : WRITE_WIDTH_B == 9 ? 8 : WRITE_WIDTH_B);
    localparam integer WPB = SDP ? {2 * pmax} : (WRITE_WIDTH_B == 36 ? 4 : WRITE_WIDTH_B == 18 ? 2 : WRITE_WIDTH_B == 9 ? 1 : 0);

    reg [{n - 1}:0] mem;
    reg [{np_ - 1}:0] memp;
    initial begin""")
    for i in range(n_init):
        a(f"        mem[{256 * i + 255}:{256 * i}] = INIT_{i:02X};")
    for i in range(n_initp):
        a(f"        memp[{256 * i + 255}:{256 * i}] = INITP_{i:02X};")
    a(f"""        DOADO = INIT_A[{dmax - 1}:0]; DOPADOP = 0;
        DOBDO = INIT_B[{dmax - 1}:0]; DOPBDOP = 0;
    end

    wire [{aw - 1}:0] aa = ADDRARDADDR[{aw - 1}:0];
    wire [{aw - 1}:0] ab = ADDRBWRADDR[{aw - 1}:0];
    wire [{2 * dmax - 1}:0] sdp_di = {{DIBDI, DIADI}};
    wire [{2 * pmax - 1}:0] sdp_dip = {{DIPBDIP, DIPADIP}};

    function integer lane(input integer bit_i, input integer dw);   // byte write enable of a data bit
        lane = (dw >= 8) ? bit_i / 8 : 0;
    endfunction

    // port A: TDP read/write, or the SDP read port
    integer i;
    reg [{2 * dmax - 1}:0] ra;
    reg [{2 * pmax - 1}:0] rpa;
    reg wa;
    always @(posedge CLKARDCLK) if (ENARDEN) begin
        wa = 1'b0;
        if (!SDP && WDA > 0) for (i = 0; i < WDA; i = i + 1) if (WEA[lane(i, WDA)]) wa = 1'b1;
        if (!(wa && WRITE_MODE_A == "NO_CHANGE") && RDA > 0) begin
            for (i = 0; i < {2 * dmax}; i = i + 1) ra[i] = (i < RDA) ? mem[(aa / RDA) * RDA + i] : 1'b0;
            for (i = 0; i < {2 * pmax}; i = i + 1) rpa[i] = (i < RPA) ? memp[((aa / 8) / (RPA > 0 ? RPA : 1)) * RPA + i] : 1'b0;
        end
        if (!SDP && WDA > 0) begin
            for (i = 0; i < WDA; i = i + 1) if (WEA[lane(i, WDA)]) mem[(aa / WDA) * WDA + i] = DIADI[i];
            for (i = 0; i < WPA; i = i + 1) if (WEA[i]) memp[((aa / 8) / WPA) * WPA + i] = DIPADIP[i];
            if (wa && WRITE_MODE_A == "WRITE_FIRST" && RDA > 0) begin
                for (i = 0; i < {2 * dmax}; i = i + 1) ra[i] = (i < RDA) ? mem[(aa / RDA) * RDA + i] : 1'b0;
                for (i = 0; i < {2 * pmax}; i = i + 1) rpa[i] = (i < RPA) ? memp[((aa / 8) / (RPA > 0 ? RPA : 1)) * RPA + i] : 1'b0;
            end
        end
        if (RSTRAMARSTRAM) begin
            ra = 0; rpa = 0;
        end
        if (!(wa && WRITE_MODE_A == "NO_CHANGE") && RDA > 0) begin
            if (SDP) begin
                DOADO <= ra[{dmax - 1}:0]; DOBDO <= ra[{2 * dmax - 1}:{dmax}];
                DOPADOP <= rpa[{pmax - 1}:0]; DOPBDOP <= rpa[{2 * pmax - 1}:{pmax}];
            end else begin
                DOADO <= ra[{dmax - 1}:0]; DOPADOP <= rpa[{pmax - 1}:0];
            end
        end
    end

    // port B: TDP read/write, or the SDP write port
    reg [{dmax - 1}:0] rb;
    reg [{pmax - 1}:0] rpb;
    reg wb;
    always @(posedge CLKBWRCLK) if (ENBWREN) begin
        wb = 1'b0;
        if (WDB > 0) for (i = 0; i < WDB; i = i + 1) if (WEBWE[lane(i, WDB)]) wb = 1'b1;
        if (!SDP && !(wb && WRITE_MODE_B == "NO_CHANGE") && RDB > 0) begin
            for (i = 0; i < {dmax}; i = i + 1) rb[i] = (i < RDB) ? mem[(ab / RDB) * RDB + i] : 1'b0;
            for (i = 0; i < {pmax}; i = i + 1) rpb[i] = (i < RPB) ? memp[((ab / 8) / (RPB > 0 ? RPB : 1)) * RPB + i] : 1'b0;
        end
        if (SDP) begin
            for (i = 0; i < WDB; i = i + 1) if (WEBWE[lane(i, WDB)]) mem[(ab / WDB) * WDB + i] = sdp_di[i];
            for (i = 0; i < WPB; i = i + 1) if (WEBWE[i]) memp[((ab / 8) / WPB) * WPB + i] = sdp_dip[i];
        end else if (WDB > 0) begin
            for (i = 0; i < WDB; i = i + 1) if (WEBWE[lane(i, WDB)]) mem[(ab / WDB) * WDB + i] = DIBDI[i];
            for (i = 0; i < WPB; i = i + 1) if (WEBWE[i]) memp[((ab / 8) / WPB) * WPB + i] = DIPBDIP[i];
            if (wb && WRITE_MODE_B == "WRITE_FIRST" && RDB > 0) begin
                for (i = 0; i < {dmax}; i = i + 1) rb[i] = (i < RDB) ? mem[(ab / RDB) * RDB + i] : 1'b0;
                for (i = 0; i < {pmax}; i = i + 1) rpb[i] = (i < RPB) ? memp[((ab / 8) / (RPB > 0 ? RPB : 1)) * RPB + i] : 1'b0;
            end
        end
        if (RSTRAMB) begin
            rb = 0; rpb = 0;
        end
        if (!SDP && !(wb && WRITE_MODE_B == "NO_CHANGE") && RDB > 0) begin
            DOBDO <= rb; DOPBDOP <= rpb;
        end
    end
endmodule
""")
    return "\n".join(L)


out = sys.argv[1] if len(sys.argv) > 1 else "sim/gls/bram_models.v"
with open(out, "w") as f:
    f.write("// Generated by scripts/gen_bram_models.py: behavioural block RAM models for the\n"
            "// gate-level simulation (yosys' cells_sim.v has only timing shells for these).\n\n")
    f.write(model("RAMB18E1", 64, 8, 14, 16, 2, 4))
    f.write("\n")
    f.write(model("RAMB36E1", 128, 16, 15, 32, 4, 8))
print("wrote", out)
