#!/usr/bin/env bash
# Simulation of the whole CPC core on the Next board (WSL / Linux, Verilator 5).
#   sim/gls/run_sim.sh rtl [FRAMES]   RTL (Verilog sources; the VHDL parts converted by GHDL+yosys)
#   sim/gls/run_sim.sh gls [FRAMES]   gate level: the synthesized netlist of build/openxc7/top.json
# The SRAM model is loaded with the ROMs at the pages core.cfg gives the Next firmware.
# Output: build/<mode>/frames/raw_NNN.ppm (one per 576p VGA frame)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-rtl}"
FRAMES="${2:-60}"
W="$ROOT/build/sim_$MODE"
mkdir -p "$W/frames"
cd "$ROOT"
CELLS="$PWD/build/cells_sim_nobram.v"   # yosys cells_sim.v without its empty RAMB18E1/RAMB36E1 shells
mkdir -p build
awk '/^module RAMB(18|36)E1 /{skip=1} !skip{print} skip && /^endmodule/{skip=0}' /usr/share/yosys/xilinx/cells_sim.v > "$CELLS"
VFLAGS=(--cc --exe --build -j "$(nproc)" -O2 --top-module gls_tb -Mdir "$W/obj"
        -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-MULTIDRIVEN -Wno-COMBDLY
        --x-assign 0 --x-initial 0 --converge-limit 5000 -CFLAGS "-O2" ${VEXTRA:-})

if [ "$MODE" = rtl ]; then
    F="--std=93c -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-binding"
    VHDL="../common/T80_Pack.vhd ../common/T80_ALU.VHD ../common/T80_MCode.vhd ../common/T80_Reg.vhd ../common/T80.VHD core/t80a_split.vhd
          ../common/mc6845.vhd ../common/i8255.vhdl core/YM2149_linmix.vhd
          ext/hdmi/encoder.vhd ext/hdmi/hdmidelay.vhd ext/hdmi/hdmi.vhd ext/hdmi/hdmi_out_xilinx_a7.vhd"
    NEWEST=$(ls -t $VHDL | head -1)
    if [ ! -f "$W/vhdl_conv.v" ] || [ "$NEWEST" -nt "$W/vhdl_conv.v" ]; then
        rm -f "$W"/*.cf
        ghdl -a $F --workdir="$W" --work=unisim sim/unisim_stub.vhd
        ghdl -a $F --workdir="$W" -P"$W" $VHDL
        GP=$(ghdl --disp-config | sed -n "s/^library prefix: //p")
        GH=""
        for e in T80a_split mc6845 I82C55 YM2149 hdmi hdmi_out_xilinx_a7; do
            GH="$GH ghdl --PREFIX=$GP $F --workdir=$W -P$W $e;"
        done
        yosys -m ghdl -q -l "$W/conv.log" -p "$GH proc; opt_clean; write_verilog -noattr $W/vhdl_conv.v"
        rm -rf "$W/obj"
    fi
    SRC="core/cpc.v core/ga.v core/memory.v core/kb_matrix.v ../common/kb_ps2.v ../common/audio_management.v
         ../common/nec765a.v ../common/fifo.v core/z80_t80a.v ext/hdmi/hdmidataencoder.v
         rtl/clock_cpc.v rtl/cpc_video.v rtl/next_kbd_cpc.v rtl/dsk_host.v rtl/cpc_next_top.v
         $W/vhdl_conv.v sim/gls/prims_rtl.v"
    DEFS="-DZXTRES -DA35T -Icore"
else
    if [ ! -f "$W/netlist.v" ] || [ build/openxc7/top.json -nt "$W/netlist.v" ]; then
        yosys -q -p "read_json build/openxc7/top.json; write_verilog -noattr $W/netlist.v"
        rm -rf "$W/obj"
    fi
    SRC="$CELLS sim/gls/bram_models.v $W/netlist.v"
    DEFS=""
fi

if [ ! -x "$W/obj/Vgls_tb" ] || [ -n "$(find rtl core sim/gls -newer "$W/obj/Vgls_tb" -type f 2>/dev/null | head -1)" ]; then
    verilator "${VFLAGS[@]}" $DEFS sim/gls/gls_tb.v sim/gls/prims.v $SRC "$PWD/sim/gls/main.cpp" \
        > "$W/verilator.log" 2>&1 || { grep -i "error" "$W/verilator.log" | head -30; tail -5 "$W/verilator.log"; exit 1; }
fi
P=sd/machines/cpc6128
time "$W/obj/Vgls_tb" "$FRAMES" "$W/frames" \
    resource $P/AMSDOS.ROM 23 resource $P/BASIC1-1.ROM 24 resource $P/OS6128.ROM 25 \
    ${SIM_DSK:+resource $SIM_DSK 128}
