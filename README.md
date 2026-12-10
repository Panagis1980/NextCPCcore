# Amstrad CPC 6128 core for the ZX Spectrum Next (KS3 / Issue 5)

This repository is a **fork of [ZXMicroJack/amstrad-cpc](https://github.com/ZXMicroJack/amstrad-cpc)**
(the Amstrad CPC 6128 core by Miguel Angel Rodriguez Jodar and ZXMicroJack). The
original project is unchanged in the top folders (see its [README.txt](README.txt)).
The folder **[`zxnext/`](zxnext/)** adds a port to the ZX Spectrum Next **Issue 5**
board (KS3, Xilinx XC7A35T, 4 MB SRAM), with HDMI and VGA output and .dsk disc images.

| CAT on the Next | Bubble Bobble from a .dsk image | The core in the Next's core menu |
|---|---|---|
| ![CAT on the CPC core](zxnext/docs/images/cpc_cat.jpg) | ![Bubble Bobble running](zxnext/docs/images/cpc_bubble_bobble.jpg) | ![Next core menu with the CPC core](zxnext/docs/images/next_core_menu_cpc.jpg) |

---

> ## Disclaimer: all credit goes to the original authors
>
> **I claim no rights to any part of this core.** All the real work (the CPC itself:
> gate array, CRTC, PPI, sound, disc controller and the Z80) was done by the people
> listed below. I only connected their pieces together for the ZX Spectrum Next and
> adapted them so they build and run on it. Every file keeps its original copyright
> header. Parts of the CPC core are marked by their author as *"all rights reserved
> for now"*; they are here as a GitHub fork of the public original repository.
> If you are one of the authors and want something changed or removed, please open
> an issue.

## Credits

| Part | Authors | Source | Licence |
|---|---|---|---|
| CPC 464 core: gate array, memory, keyboard, the whole machine | **Miguel Angel Rodriguez Jodar** (McLeod_ideafix) | ZX-UNO project | file headers: *all rights reserved for now* |
| CPC 6128 extension (128K), NEC 765 disc controller, disc emulation | **ZXMicroJack** | <https://github.com/ZXMicroJack/amstrad-cpc> | no licence file in the original repository |
| T80 Z80 CPU | **Daniel Wallner** | via the original repository | BSD-style (see headers) |
| YM2149 (AY sound), i8255 PPI | **MikeJ** (fpgaarcade) | via the original repository | BSD-style (see headers) |
| MC6845 CRTC | **Mike Stirling** | via the original repository | BSD-style (see headers) |
| HDMI encoder | **Alexey Spirkov**; serializer: **Davor Jadrijevic** | via the ZX Spectrum Next FPGA sources (<https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA>) | Spirkov: free for non-commercial use; Jadrijevic: BSD-style |
| Next pin-out | **ZX Spectrum Next FPGA team** | <https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA> | GPL v3 |
| CPC 6128 ROMs (OS, BASIC 1.1, AMSDOS) | © **Amstrad** | | see below |
| Open-source FPGA toolchain | GHDL, Yosys, ghdl-yosys-plugin, nextpnr-xilinx, Project X-Ray (openXC7) | <https://github.com/openXC7> | various open-source |
| Core menu picture (`core.nxi`) | Amstrad CPC 6128 photo by **A7N8X** | Wikimedia Commons | CC0 |

**ROMs:** *Amstrad have kindly given their permission for the redistribution of their
copyrighted material but retain that copyright.* (The statement Amstrad gave for CPC
emulators.) Disc images are **not** included: use your own .dsk files.

## Install (release zip)

1. Download `NextCPCcore-v1.0.zip` from the
   [Releases](https://github.com/Panagis1980/NextCPCcore/releases) page.
2. Copy its `machines/cpc6128` folder to `machines/cpc6128` on the Next's SD card
   (the folder name must stay `cpc6128`: the Next firmware does not handle long
   folder names).
3. Put your .dsk disc images in `machines/cpc6128/DSK`.
4. Start the Next holding **C** (or use the Cores menu) and pick *Amstrad CPC 6128*.
5. The firmware lists the files of the `DSK` folder: **ENTER** puts the selected
   disc in drive A, **SPACE** starts with no disc. The list shows short (8.3) names,
   so give your images short names or a distinct start (e.g. `1-GAME.DSK`).

`machines/cpc6128` then holds:

| File | What |
|---|---|
| `core3.bit` | the bitstream (Issue 5 boards load `core3.bit`) |
| `core.cfg` | the ROMs the Next firmware loads into SRAM, and the disc question |
| `core.nxi` | the picture in the core menu |
| `OS6128.ROM`, `BASIC1-1.ROM`, `AMSDOS.ROM` | the CPC 6128 ROMs (16 KB each) |
| `DSK/` | your .dsk images |

## Using it

* **Discs:** drive A, standard (`MV - CPC`) and extended (`EXTENDED`) .dsk images
  with 512-byte sectors. `CAT` and `RUN"name` work as on a real 6128.
  Writes go to the copy in the Next's memory only: they are lost when the core is
  reloaded. To change disc, reload the core (hold C at power-on) and pick another.
* **Keyboard:** the Next keyboard is mapped to the CPC keyboard. Letters, digits,
  ENTER, SPACE and CAPS SHIFT (= SHIFT) as printed. SYMBOL SHIFT + key types the
  symbol printed on the Next key (red symbols). EXTEND + 0-9 = the keypad
  function keys f0-f9, EXTEND + ENTER = keypad ENTER, EXTEND + . = f.
  Next extra keys: cursors, DELETE = DEL, BREAK = ESC, EDIT = COPY, GRAPH = CLR,
  TRUE VIDEO = TAB, INV VIDEO = CONTROL, CAPS LOCK.
  A PS/2 keyboard works too (the original core's Spanish layout).
* **Joystick:** left Next joystick port = CPC joystick 1.
* **Buttons:** RESET = reset the CPC; DRIVE = back to the Next (reboots the board).
  On a PS/2 keyboard Ctrl+Alt+Backspace also goes back to the Next.
* **Video:** 720x576p 50 Hz on HDMI (with sound) and on VGA at the same time. Each
  64 us CPC line is shown twice; the 27 MHz pixel clock is exactly 27/16 of the
  CPC's 16 MHz, so the picture is frame locked (no tearing).
* **Sound:** AY-3-8912 and the tape beeper, on the Next's audio out and on HDMI.

## Status

Tested on a real ZX Spectrum Next KS3 (Issue 5): BASIC, `CAT` of system discs and
games loaded from .dsk images (Bubble Bobble), sound, HDMI and VGA.
Not yet: drive B, changing discs without reloading the core, copy-protected discs.

## What the port changes

Unchanged files of the original are used from [`common/`](common/); `zxnext/core/`
holds only the changed and new ones:

| File | Change | Why |
|---|---|---|
| `core/z80_t80a.v`, `core/t80a_split.vhd` | Z80: T80a with a split data bus | instead of the original wrapper |
| `core/ga.v` | gate array registers latched on the last cycle of the I/O window | T80a's data is valid from the second cycle of the window; latching every cycle wrote a stale byte into the inks |
| `core/YM2149_linmix.vhd` | envelope restart made synchronous | the open-source synthesis turned the asynchronous load into an oscillator |
| `core/memory.v` | no ROM boot loader; the CPU data latch rebuilt from a flip-flop; a missing case in the RAM banking | the Next firmware loads the ROMs into SRAM; openXC7 does not build latches correctly |
| `core/cpc.v` | CPU and CRTC clocks re-registered on the falling edge of the 16 MHz clock; keyboard row select out; a debug log of the first opcode fetches | without it the CPU read stale SRAM data on hardware (nextpnr does not repair hold races); Next keyboard |
| `core/kb_matrix.v` | Next membrane columns ANDed into the key matrix | Next keyboard |

New for the Next (`zxnext/rtl/`): `cpc_next_top.v` (board top: clocks, reset, SRAM,
video, audio, buttons, reboot), `clock_cpc.v` (two MMCMs: 16, 27 and 135 MHz),
`cpc_video.v` (line-doubled, frame-locked 576p), `next_kbd_cpc.v` (membrane to CPC
matrix), `dsk_host.v` (answers the disc controller from the .dsk image in SRAM, in
place of the ZXTRES control module).

## Building

In WSL / Linux with the [openXC7](https://github.com/openXC7) toolchain in `~/openxc7`
(GHDL with the Yosys plugin, nextpnr-xilinx, Project X-Ray):

    cd zxnext
    bash scripts/build_openxc7.sh        # -> sd/machines/cpc6128/core3.bit
    bash sim/gls/run_sim.sh rtl 160      # RTL simulation (Verilator)
    bash sim/gls/run_sim.sh gls 60       # gate-level simulation of the netlist

`scripts/bit_next.py` gives the bitstream the Vivado-style header and framing that
the Next firmware expects.
