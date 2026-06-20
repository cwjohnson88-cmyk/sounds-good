"""Regenerate the brand marketing images with the 'Sounds Great' name:
  - docs/store/feature_graphic.png        (1024x500 wide, Play + website)
  - docs/store/lemonsqueezy_cover_square.png (1280x1280 square, Lemon Squeezy)
Same look as before: dark navy->purple radial gradient, the lotus+ripples mark,
'Sounds Great' in brand purple, 'Customize your vibe' tagline."""
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = 'C:/Users/cwjoh/Claude/sounds-good'
INNER = np.array([26, 21, 53], float)   # purple glow (center)
OUTER = np.array([11, 13, 24], float)   # dark navy (edges)
PURPLE = (157, 123, 255, 255)
TAG = (200, 192, 224, 255)
SEGB = 'C:/Windows/Fonts/segoeuib.ttf'
SEG = 'C:/Windows/Fonts/segoeui.ttf'

def font(p, s):
    try: return ImageFont.truetype(p, s)
    except Exception: return ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', s)

def lotus():
    lot = Image.open(f'{ROOT}/branding/lotus_mark_merch.png').convert('RGBA')
    a = np.array(lot)
    nb = (a[..., 0] < 28) & (a[..., 1] < 28) & (a[..., 2] < 28)  # key out black bg
    a[..., 3] = np.where(nb, 0, a[..., 3])
    return Image.fromarray(a, 'RGBA')

def radial(W, H, cx, cy, rad):
    yy, xx = np.mgrid[0:H, 0:W].astype(float)
    d = np.clip(np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / rad, 0, 1)
    t = (d * d * (3 - 2 * d))[..., None]
    return Image.fromarray((INNER * (1 - t) + OUTER * t).astype(np.uint8), 'RGB').convert('RGBA')

LOT = lotus()

# ---- square 1280 (Lemon Squeezy) ----
S = 1280
sq = radial(S, S, S * 0.5, S * 0.46, S * 0.72)
lw = 600; lh = int(LOT.height * lw / LOT.width)
sq.alpha_composite(LOT.resize((lw, lh), Image.LANCZOS), ((S - lw) // 2, 150))
d = ImageDraw.Draw(sq)
def cen(img_draw, text, f, y, fill, W):
    b = img_draw.textbbox((0, 0), text, font=f); w = b[2] - b[0]
    img_draw.text(((W - w) / 2 - b[0], y), text, font=f, fill=fill)
cen(d, 'Sounds Great', font(SEGB, 150), 165 + lh + 40, PURPLE, S)
cen(d, 'Customize your vibe', font(SEG, 56), 165 + lh + 40 + 165, TAG, S)
sq.convert('RGB').save(f'{ROOT}/docs/store/lemonsqueezy_cover_square.png')
sq.convert('RGB').save('C:/Users/cwjoh/Downloads/SoundsGreat-LS-cover.png')

# ---- wide 1024x500 (Play feature graphic + website) ----
W, H = 1024, 500
fg = radial(W, H, W * 0.52, H * 0.46, W * 0.62)
lw2 = 300; lh2 = int(LOT.height * lw2 / LOT.width)
fg.alpha_composite(LOT.resize((lw2, lh2), Image.LANCZOS), (105, (H - lh2) // 2))
d2 = ImageDraw.Draw(fg)
tx = 440
# shrink the title until it fits the canvas with a right margin
tsize = 92
while tsize > 40:
    tf = font(SEGB, tsize)
    b = d2.textbbox((0, 0), 'Sounds Great', font=tf)
    if tx + (b[2] - b[0]) <= W - 45: break
    tsize -= 2
tg = font(SEG, 38)
d2.text((tx, 190), 'Sounds Great', font=tf, fill=PURPLE)
d2.text((tx + 4, 300), 'Customize your vibe', font=tg, fill=TAG)
fg.convert('RGB').save(f'{ROOT}/docs/store/feature_graphic.png')

print('wrote docs/store/lemonsqueezy_cover_square.png')
print('wrote Downloads/SoundsGreat-LS-cover.png')
print('wrote docs/store/feature_graphic.png')
