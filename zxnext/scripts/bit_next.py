"""Turn an xc7frames2bit (prjxray / openXC7) bitstream into one framed exactly
like the Vivado-built core3.bit files that the ZX Next KS3 firmware runs
(checked against the QL and C64 KS3 cores of the 26.11 distribution):

* header: field a "<design>;UserID=0XFFFFFFFF;Version=2023.2.1",
  field b "7a35tcsg324" (the firmware refuses another part as "a core for
  another board"), c/d date and time; sync word well inside the first 512 bytes
* everything around the frame data (dummy words, bus-width pattern, SPI x4
  32-bit read command, COR0 CONFIGRATE, FALL_EDGE, the start-up and DESYNC
  sequence, the NOOP tail) taken word for word from scripts/vivado_framing.txt
* the frame data from the openXC7 bitstream, unchanged
* both CRC words recomputed (scripts/xcrc.py: CRC-32C over the register writes)

    python3 scripts/bit_next.py in.bit out.bit [design_name]
"""
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import xcrc  # noqa: E402

SYNC = b"\xaa\x99\x55\x66"


def load_framing():
    lines = [l.strip() for l in open(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                                 "vivado_framing.txt")) if not l.startswith("#")]
    return int(lines[0]), bytes.fromhex(lines[1]), bytes.fromhex(lines[2])


def frame_data(d):
    """The FDRI type 2 payload of a .bit file (bytes)."""
    s = d.find(SYNC) + 4
    for p, op, reg, words in xcrc.packets(d, s):
        if op == 2 and reg == 2 and len(words) > 1000:
            return d[p + 4:p + 4 + 4 * len(words)]
    raise SystemExit("no FDRI frame data found")


def fix_crc(body):
    """Recompute the CRC register writes in body (bytes after the 'e' length)."""
    body = bytearray(body)
    s = body.find(SYNC) + 4
    crc = 0
    for p, op, reg, words in xcrc.packets(bytes(body), s):
        if op != 2:
            continue
        if reg == 0:
            body[p + 4:p + 8] = struct.pack(">I", crc)
            crc = 0
            continue
        crc = xcrc.crc_words(crc, reg, words)
        if reg == 4 and words and words[-1] == 7:
            crc = 0
    return bytes(body)


def main():
    src, dst = sys.argv[1], sys.argv[2]
    design = sys.argv[3] if len(sys.argv) > 3 else "msx2_next_top"
    nwords, pre, suf = load_framing()
    frames = frame_data(open(src, "rb").read())
    if len(frames) != 4 * nwords:
        raise SystemExit("frame data is %d words, Vivado's xc7a35t bitstream has %d" % (len(frames) // 4, nwords))
    body = fix_crc(pre + frames + suf)

    def field(key, value):
        value = value + b"\x00"
        return key + struct.pack(">H", len(value)) + value

    t = time.localtime()
    hdr = bytes.fromhex("00090ff00ff00ff00ff0000001")
    hdr += field(b"a", ("%s;UserID=0XFFFFFFFF;Version=2023.2.1" % design).encode())
    hdr += field(b"b", b"7a35tcsg324")
    hdr += field(b"c", time.strftime("%Y/%m/%d", t).encode())
    hdr += field(b"d", time.strftime("%H:%M:%S", t).encode())
    hdr += b"e" + struct.pack(">I", len(body))
    out = hdr + body
    assert 0 <= out.find(SYNC) < 512
    open(dst, "wb").write(out)
    print("%s: %d bytes, sync at %d, Vivado framing, CRCs recomputed" % (dst, len(out), out.find(SYNC)))


if __name__ == "__main__":
    main()
