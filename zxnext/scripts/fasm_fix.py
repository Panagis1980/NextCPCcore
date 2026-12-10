"""Remove contradictory IOB settings from nextpnr-xilinx's FASM output.

nextpnr-xilinx sometimes writes both an output configuration (DRIVE/SLEW) and an
input-only marker (IN_ONLY) for the same IOB site, which fasm2frames rejects.
(The plain .IN bits stay: bidirectional pads such as the SRAM data bus need
both their input and output enabled.) In this design that only happens on pads the MSX does not use
(flash_sclk_o, expansion bus). The output configuration wins: the IN_ONLY
line of that site is dropped, as is PULLTYPE.NONE when the site has another
pull setting. Every removed line is printed.

    python3 scripts/fasm_fix.py in.fasm out.fasm
"""
import re
import sys

src, dst = sys.argv[1], sys.argv[2]
lines = open(src).read().splitlines()


def site(l):
    m = re.match(r"([A-Z0-9_]+\.IOB_Y\d)\.", l)
    return m.group(1) if m else None


out_sites = {site(l) for l in lines if site(l) and (".DRIVE." in l or ".SLEW." in l)}
pull = {}
for l in lines:
    s = site(l)
    if s and ".PULLTYPE." in l:
        pull.setdefault(s, set()).add(l.rsplit(".", 1)[1])

keep = []
for l in lines:
    s = site(l)
    drop = False
    if s in out_sites and l.endswith(".IN_ONLY"):
        drop = True
    if s and l.endswith(".PULLTYPE.NONE") and len(pull.get(s, ())) > 1:
        drop = True
    if drop:
        print("fasm_fix: removed " + l)
    else:
        keep.append(l)

# PLLE2 / MMCME2 RST polarity: nothing to do. nextpnr's ZINV_RST is right as
# written for a routed RST (hardware test 2026-12-09: forcing ZINV_RST on the
# CPC's second MMCM, RST = ~lock1, stopped its clock), and its packer sets it for
# a tied-off MMCM RST. (PLLE2s give no clock on the Next with this flow anyway:
# use MMCME2 pinned to the bottom clock region.)
open(dst, "w").write("\n".join(keep) + "\n")
