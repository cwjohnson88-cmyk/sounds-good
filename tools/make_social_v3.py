"""Export the chosen Option 3 design in three social formats:
  feed 1080x1080 (already saved as SoundsGreat-social-3.png),
  Stories 1080x1920, and Facebook-landscape 1200x630."""
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = 'C:/Users/cwjoh/Claude/sounds-good'
OUT = 'C:/Users/cwjoh/Downloads'
INNER = np.array([26, 21, 53], float)
OUTER = np.array([11, 13, 24], float)
PURPLE = (157, 123, 255, 255)
TAG = (200, 192, 224, 255)
FEAT = (170, 162, 196, 255)
SEGB = 'C:/Windows/Fonts/segoeuib.ttf'
SEG = 'C:/Windows/Fonts/segoeui.ttf'

def font(p, s):
    try: return ImageFont.truetype(p, s)
    except Exception: return ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', s)

def lotus():
    lot = Image.open(f'{ROOT}/branding/lotus_mark_merch.png').convert('RGBA')
    a = np.array(lot)
    nb = (a[..., 0] < 28) & (a[..., 1] < 28) & (a[..., 2] < 28)
    a[..., 3] = np.where(nb, 0, a[..., 3])
    return Image.fromarray(a, 'RGBA')
LOT = lotus()

def radial(W, H, cx, cy, rad):
    yy, xx = np.mgrid[0:H, 0:W].astype(float)
    d = np.clip(np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / rad, 0, 1)
    t = (d * d * (3 - 2 * d))[..., None]
    return Image.fromarray((INNER * (1 - t) + OUTER * t).astype(np.uint8), 'RGB').convert('RGBA')

def cen(draw, text, f, y, fill, W):
    b = draw.textbbox((0, 0), text, font=f); w = b[2] - b[0]
    draw.text(((W - w) / 2 - b[0], y), text, font=f, fill=fill)

def fit(draw, text, path, start, maxw):
    s = start
    while s > 16:
        f = font(path, s)
        b = draw.textbbox((0, 0), text, font=f)
        if (b[2] - b[0]) <= maxw: return f
        s -= 1
    return font(path, 16)

# ---- Stories 1080x1920 ----
W, H = 1080, 1920
img = radial(W, H, W*0.5, H*0.44, W*1.0)
lw = 600; lh = int(LOT.height * lw / LOT.width)
top = 470
img.alpha_composite(LOT.resize((lw, lh), Image.LANCZOS), ((W - lw) // 2, top))
d = ImageDraw.Draw(img)
y = top + lh + 60
cen(d, 'Sounds Great', font(SEGB, 150), y, PURPLE, W)
cen(d, 'Customize your vibe', font(SEG, 54), y + 170, TAG, W)
cen(d, '432 Hz tuning  ·  real 3D sound  ·  make your own', font(SEG, 40), y + 264, FEAT, W)
img.convert('RGB').save(f'{OUT}/SoundsGreat-social-3-story.png')

# ---- Facebook landscape 1200x630 ----
W, H = 1200, 630
img = radial(W, H, W*0.42, H*0.5, W*0.62)
lw = 360; lh = int(LOT.height * lw / LOT.width)
img.alpha_composite(LOT.resize((lw, lh), Image.LANCZOS), (95, (H - lh) // 2))
d = ImageDraw.Draw(img)
tx = 540; maxw = W - tx - 50
d.text((tx, 188), 'Sounds Great', font=font(SEGB, 92), fill=PURPLE)
d.text((tx + 3, 300), 'Customize your vibe', font=font(SEG, 40), fill=TAG)
ff = fit(d, '432 Hz tuning  ·  real 3D sound  ·  make your own', SEG, 30, maxw)
d.text((tx + 3, 362), '432 Hz tuning  ·  real 3D sound  ·  make your own', font=ff, fill=FEAT)
img.convert('RGB').save(f'{OUT}/SoundsGreat-social-3-fb.png')

print('wrote SoundsGreat-social-3-story.png (1080x1920) + SoundsGreat-social-3-fb.png (1200x630)')
print('feed square already at SoundsGreat-social-3.png (1080x1080)')
