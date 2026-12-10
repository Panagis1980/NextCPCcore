"""Make core.nxi, the picture the ZX Next's "Select Core" screen shows for a core.

core.nxi format (checked against the Amiga and X68000 cores' files): 512-byte
palette of 256 entries, 2 bytes each as nextreg 0x44 takes them (RRRGGGBB, then
0000000B), then 258 x 108 pixels at 8 bits, column by column. 28,376 bytes in all.

The menu draws with the picture's palette, so the palette follows the working
cores' layout: entries 0-15 are the menu's own colours (copied unchanged),
entry 227 is the transparent magenta, and the picture's own colours sit at
16-34 (at most 19 of them). The background uses menu entries 5 (navy) and
1 (dark blue floor), as the other cores' pictures do.

Source: photo of an Amstrad CPC 6128 by A7N8X, Wikimedia Commons, CC0 (public domain):
https://commons.wikimedia.org/wiki/File:Amstrad_CPC_6128_solo_macchina.jpg

    py scripts/make_nxi.py art/cpc6128_cc0.jpg sd/machines/cpc6128/core.nxi
"""
import sys
from PIL import Image, ImageDraw, ImageFilter

W, H = 258, 108
FLOOR_Y = 86

# Menu palette entries 0-15 as the working cores' core.nxi files hold them (raw bytes)
MENU_PAL = bytes.fromhex("0000 0100 2a01 ff01 9201 2501 7b01 e401"
                         "5900 0301 fd00 f000 fc01 b700 5500 1700".replace(" ", ""))
TRANSPARENT = (227, bytes.fromhex("e301"))
BG_TOP, BG_FLOOR = 5, 1         # menu entries used for the background
FIRST, MAX_COLOURS = 16, 19     # picture colours at 16..34

# Outline of the computer in the 2048x800 photo (top view, red cloth around it)
OUTLINE = [(98, 120), (1918, 138), (1988, 750), (40, 728)]
MACHINE_W = 250                 # width of the computer in the picture


def decode(lo, hi):
    return (lo >> 5, (lo >> 2) & 7, ((lo & 3) << 1) | (hi & 1))


def encode(r, g, b):
    return bytes([(r << 5) | (g << 2) | (b >> 1), b & 1])


def compose(path):
    src = Image.open(path).convert("RGB")
    mask = Image.new("L", src.size, 0)
    ImageDraw.Draw(mask).polygon(OUTLINE, fill=255)
    xs = [p[0] for p in OUTLINE]
    ys = [p[1] for p in OUTLINE]
    box = (min(xs), min(ys), max(xs) + 1, max(ys) + 1)
    img, mask = src.crop(box), mask.crop(box)
    w, h = MACHINE_W, round(img.height * MACHINE_W / img.width)
    img = img.resize((w, h), Image.LANCZOS)
    mask = mask.resize((w, h), Image.LANCZOS)
    # brighten the black plastic a little so it reads on the dark menu
    img = img.point(lambda v: min(255, int(v * 1.25 + 8)))
    out = Image.new("RGB", (W, H))
    alpha = Image.new("L", (W, H), 0)
    x0, y0 = (W - w) // 2, H - h - 6
    out.paste(img, (x0, y0))
    alpha.paste(mask, (x0, y0))
    return out, alpha


def machine_palette(img, alpha):
    """Median-cut the computer's pixels to at most MAX_COLOURS 9-bit colours."""
    pix = [img.getpixel((x, y)) for y in range(H) for x in range(W) if alpha.getpixel((x, y)) >= 128]
    strip = Image.new("RGB", (len(pix), 1))
    strip.putdata(pix)
    # rounding to 3 bits a channel merges many dark shades, so ask median cut for
    # more colours until MAX_COLOURS distinct 9-bit ones are left
    best = []
    for n in range(MAX_COLOURS, 256):
        q = strip.quantize(colors=n, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE)
        raw = q.getpalette()[:3 * n]
        cols = []
        for i in range(0, len(raw), 3):
            c = tuple(max(0, min(7, round(v * 7 / 255))) for v in raw[i:i + 3])
            if c not in cols:
                cols.append(c)
        if len(cols) > MAX_COLOURS:
            break
        best = cols
    return sorted(best, key=lambda c: (c[0] * 3 + c[1] * 6 + c[2], c))


def nearest(cols, rgb):
    best, bd = 0, None
    for i, c in enumerate(cols):
        d = sum((rgb[k] - c[k] * 255 / 7) ** 2 for k in range(3))
        if bd is None or d < bd:
            best, bd = i, d
    return best


def render(img, alpha, cols):
    """Index map: background menu entries, computer dithered (Floyd-Steinberg) to cols."""
    px = [[list(img.getpixel((x, y))) for x in range(W)] for y in range(H)]
    idx = [[0] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            if alpha.getpixel((x, y)) < 128:
                idx[y][x] = BG_FLOOR if y >= FLOOR_Y else BG_TOP
                continue
            old = px[y][x]
            i = nearest(cols, old)
            idx[y][x] = FIRST + i
            err = [old[k] - cols[i][k] * 255 / 7 for k in range(3)]
            for dx, dy, f in ((1, 0, 7 / 16), (-1, 1, 3 / 16), (0, 1, 5 / 16), (1, 1, 1 / 16)):
                xx, yy = x + dx, y + dy
                if 0 <= xx < W and 0 <= yy < H and alpha.getpixel((xx, yy)) >= 128:
                    for k in range(3):
                        px[yy][xx][k] += err[k] * f
    return idx


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "art/cpc6128_cc0.jpg"
    dst = sys.argv[2] if len(sys.argv) > 2 else "core.nxi"
    img, alpha = compose(src)
    cols = machine_palette(img, alpha)
    idx = render(img, alpha, cols)

    pal = bytearray(512)
    pal[0:32] = MENU_PAL
    for i, c in enumerate(cols):
        pal[2 * (FIRST + i):2 * (FIRST + i) + 2] = encode(*c)
    pal[2 * TRANSPARENT[0]:2 * TRANSPARENT[0] + 2] = TRANSPARENT[1]
    data = bytearray(pal)
    for x in range(W):
        for y in range(H):
            data.append(idx[y][x])
    assert len(data) == 28376
    open(dst, "wb").write(data)

    # preview decoded from the file itself
    rgb = [decode(data[2 * i], data[2 * i + 1]) for i in range(256)]
    prev = Image.new("RGB", (W, H))
    for x in range(W):
        for y in range(H):
            prev.putpixel((x, y), tuple(v * 255 // 7 for v in rgb[data[512 + x * H + y]]))
    prev.resize((W * 3, H * 3), Image.NEAREST).save(sys.argv[3] if len(sys.argv) > 3 else "art/core_nxi_preview.png")
    print("%s: %d picture colours at %d..%d" % (dst, len(cols), FIRST, FIRST + len(cols) - 1))


if __name__ == "__main__":
    main()
