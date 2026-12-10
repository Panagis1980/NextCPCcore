#!/usr/bin/env bash
# Build the CPC 6128 core for the ZX Spectrum Next (issue 5, XC7A35T) with the
# open-source toolchain: GHDL + Yosys -> nextpnr-xilinx -> prjxray.
# Toolchain in ~/openxc7 (openXC7: https://github.com/openXC7, see also scripts/install_openxc7.sh in https://github.com/Panagis1980/NextMSXcore).
# Output: build/openxc7/cpc_next.bit, copied (with a Vivado-style header) to
#         sd/machines/cpc6128/core3.bit
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="${OPENXC7:-$HOME/openxc7}"
W="$ROOT/build/openxc7"
PART=xc7a35tcsg324-1
DB="$T/nextpnr-xilinx/xilinx/external/prjxray-db/artix7"
mkdir -p "$W"
cd "$ROOT"

python3 scripts/xdc_openxc7.py constraints/zxnext_issue5.xdc "$W/top.xdc" "$DB/$PART/package_pins.csv"

VHDL="../common/T80_Pack.vhd ../common/T80_ALU.VHD ../common/T80_MCode.vhd ../common/T80_Reg.vhd ../common/T80.VHD core/t80a_split.vhd
      ../common/mc6845.vhd ../common/i8255.vhdl core/YM2149_linmix.vhd
      ext/hdmi/encoder.vhd ext/hdmi/hdmidelay.vhd ext/hdmi/hdmi.vhd ext/hdmi/hdmi_out_xilinx_a7.vhd"
VLOG="core/cpc.v core/ga.v core/memory.v core/kb_matrix.v ../common/kb_ps2.v ../common/audio_management.v
      ../common/nec765a.v ../common/fifo.v core/z80_t80a.v ext/hdmi/hdmidataencoder.v
      rtl/clock_cpc.v rtl/cpc_video.v rtl/next_kbd_cpc.v rtl/dsk_host.v rtl/cpc_next_top.v"
VLOG=$(echo $VLOG)
TOP_VHDL="T80a_split mc6845 I82C55 YM2149 hdmi hdmi_out_xilinx_a7"

if [ "${SKIP_SYNTH:-0}" != 1 ] || [ ! -f "$W/top.json" ]; then
    F=(--std=93c -fsynopsys -fexplicit -frelaxed -Wno-hide -Wno-shared -Wno-binding)
    rm -f "$W"/*.cf
    ghdl -a "${F[@]}" --workdir="$W" --work=unisim sim/unisim_stub.vhd
    ghdl -a "${F[@]}" --workdir="$W" -P"$W" $VHDL
    GP=$(ghdl --disp-config | sed -n "s/^library prefix: //p")
    GH=""
    for e in $TOP_VHDL; do GH="$GH ghdl --PREFIX=$GP ${F[*]} --workdir=$W -P$W $e;"; done
    yosys -m ghdl -l "$W/synth.log" -q -p "
      $GH
      read_verilog -DZXTRES -DA35T -I core -I ../common $VLOG;
      hierarchy -top cpc_next_top;
      synth_xilinx -flatten -nowidelut -arch xc7 -top cpc_next_top;
      tee -o $W/utilization.txt stat;
      write_json $W/top.json
    "
fi

if [ "${SKIP_PNR:-0}" != 1 ] || [ ! -f "$W/top.fasm" ]; then
    "$T/nextpnr-xilinx/build/nextpnr-xilinx" --chipdb "$T/xc7a35t.bin" --xdc "$W/top.xdc" \
        --json "$W/top.json" --write "$W/top_routed.json" --fasm "$W/top.fasm" \
        --log "$W/pnr.log" ${PNR_ARGS:-}
fi

python3 scripts/fasm_fix.py "$W/top.fasm" "$W/top_fixed.fasm"
"$T/venv/bin/python3" "$T/prjxray/utils/fasm2frames.py" --db-root "$DB" --part $PART \
    "$W/top_fixed.fasm" > "$W/top.frames"
"$T/prjxray/build/tools/xc7frames2bit" --part_file "$DB/$PART/part.yaml" --part_name $PART \
    --frm_file "$W/top.frames" --output_file "$W/cpc_next.bit"

python3 scripts/bit_next.py "$W/cpc_next.bit" sd/machines/cpc6128/core3.bit cpc6128_next_top
ls -la "$W/cpc_next.bit" sd/machines/cpc6128/core3.bit
grep -i "max frequency\|Program finished" "$W/pnr.log" | tail -12
