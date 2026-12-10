"""Xilinx 7-series configuration CRC (UG470): CRC-32C (Castagnoli, reflected
0x82F63B78) over each register write, 37 bits LSB first: the 32 data bits,
then the 5-bit register address. Reset to 0 by CMD RCRC (7) and by a CRC
register write.

    py scripts/xcrc.py some.bit     # recomputes and checks the CRC words in a .bit
"""
import struct
import sys

POLY = 0x82F63B78
TABLE = []
for _i in range(256):
    _c = _i
    for _ in range(8):
        _c = (_c >> 1) ^ POLY if _c & 1 else _c >> 1
    TABLE.append(_c)


def crc_word(crc, reg, data):
    for k in range(4):
        crc = TABLE[(crc ^ (data >> (8 * k))) & 0xFF] ^ (crc >> 8)
    for k in range(5):
        bit = (reg >> k) & 1
        crc = (crc >> 1) ^ POLY if (crc ^ bit) & 1 else crc >> 1
    return crc


def crc_words(crc, reg, words):
    """Fast path for long FDRI runs."""
    for w in words:
        crc = crc_word(crc, reg, w)
    return crc


def packets(d, start):
    """Yield (offset, kind, reg, words) for the type 1/2 packets from start."""
    p = start
    last_reg = None
    while p + 4 <= len(d):
        w = struct.unpack(">I", d[p:p + 4])[0]
        typ = w >> 29
        if typ == 1:
            op = (w >> 27) & 3
            reg = (w >> 13) & 0x1F
            n = w & 0x7FF
            last_reg = reg
            words = struct.unpack(">%dI" % n, d[p + 4:p + 4 + 4 * n]) if op == 2 else ()
            yield p, op, reg, words
            p += 4 + (4 * n if op == 2 else 0)
        elif typ == 2:
            op = (w >> 27) & 3
            n = w & 0x7FFFFFF
            words = struct.unpack(">%dI" % n, d[p + 4:p + 4 + 4 * n])
            yield p, op, last_reg, words
            p += 4 + 4 * n
        else:
            p += 4


def check(path):
    d = open(path, "rb").read()
    s = d.find(b"\xaa\x99\x55\x66") + 4
    crc = 0
    ok = True
    for p, op, reg, words in packets(d, s):
        if op != 2:
            continue
        if reg == 0:            # CRC register: compare
            print("CRC at %d: file %08X computed %08X %s" % (p, words[0], crc, "ok" if words[0] == crc else "BAD"))
            ok &= words[0] == crc
            crc = 0
            continue
        crc = crc_words(crc, reg, words)
        if reg == 4 and words and words[-1] == 7:   # RCRC
            crc = 0
    return ok


if __name__ == "__main__":
    sys.exit(0 if all(check(p) for p in sys.argv[1:]) else 1)
