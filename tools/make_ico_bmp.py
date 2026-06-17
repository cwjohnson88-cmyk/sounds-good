"""Build a Windows .ico with BMP/DIB entries (NOT PNG).

The Flutter runner uses LoadIcon() and Explorer's classic shell renderer needs
BMP/DIB-format entries for the small sizes (16/24/32/48). PIL's default ICO
writer emits PNG entries, which those code paths can't render -> generic icon.
This writes every size as a 32bpp bottom-up BMP with an opaque AND mask.
"""
import struct, sys
from PIL import Image

SRC = sys.argv[1]
OUT = sys.argv[2]
SIZES = [16, 24, 32, 48, 64, 128, 256]

master = Image.open(SRC).convert("RGBA")

def dib_for(size):
    im = master.resize((size, size), Image.LANCZOS)
    px = im.load()
    # BITMAPINFOHEADER: height is doubled (XOR image + AND mask)
    hdr = struct.pack("<IiiHHIIiiII",
                      40, size, size * 2, 1, 32, 0, 0, 0, 0, 0, 0)
    # XOR (color) data: bottom-up rows, BGRA
    xor = bytearray()
    for y in range(size - 1, -1, -1):
        for x in range(size):
            r, g, b, a = px[x, y]
            xor += bytes((b, g, r, a))
    # AND mask: 1bpp, rows padded to 4 bytes, all 0 (fully opaque)
    row_bytes = ((size + 31) // 32) * 4
    andmask = bytes(row_bytes * size)
    return hdr + bytes(xor) + andmask

entries = [(s, dib_for(s)) for s in SIZES]

# ICONDIR
out = bytearray(struct.pack("<HHH", 0, 1, len(entries)))
offset = 6 + 16 * len(entries)
dirs = bytearray()
data = bytearray()
for size, dib in entries:
    w = 0 if size == 256 else size
    h = 0 if size == 256 else size
    dirs += struct.pack("<BBBBHHII", w, h, 0, 0, 1, 32, len(dib), offset)
    data += dib
    offset += len(dib)
out += dirs + data

with open(OUT, "wb") as f:
    f.write(out)

# verify
b = open(OUT, "rb").read()
n = b[4] + b[5] * 256
print(f"wrote {OUT}: {len(b)} bytes, {n} entries")
for i in range(n):
    e = 6 + i * 16
    w = b[e] or 256
    off = struct.unpack_from("<I", b, e + 12)[0]
    fmt = "PNG" if b[off] == 0x89 else "BMP/DIB"
    print(f"   {w}x{w}  {fmt}")
