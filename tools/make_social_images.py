"""Generate a few social-media option images (1080x1080) for the tester-recruit
posts, from the Sounds Great brand art. View, pick one, then re-export in
Stories (1080x1920) and FB-landscape (1200x630)."""
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = 'C:/Users/cwjoh/Claude/sounds-good'
OUT = 'C:/Users/cwjoh/Downloads'
INNER = np.array([26, 21, 53], float)
OUTER = np.array([11, 13, 24], float)
DARK = (11, 13, 24)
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

def place_lotus(img, width, top, W):
    lh = int(LOT.height * width / LOT.width)
    img.alpha_composite(LOT.resize((width, lh), Image.LANCZOS), ((W - width) // 2, top))
    return lh

# ---- Option 1: gradient glow, lotus + wordmark + tagline ----
S = 1080
o1 = radial(S, S, S*0.5, S*0.44, S*0.72)
lh = place_lotus(o1, 520, 130, S)
d = ImageDraw.Draw(o1)
cen(d, 'Sounds Great', font(SEGB, 122), 130 + lh + 36, PURPLE, S)
cen(d, 'Customize your vibe', font(SEG, 46), 130 + lh + 36 + 138, TAG, S)
o1.convert('RGB').save(f'{OUT}/SoundsGreat-social-1.png')

# ---- Option 2: minimal — near-black, centered purple lotus, small wordmark ----
o2 = Image.new('RGBA', (S, S), DARK + (255,))
lh = place_lotus(o2, 560, 210, S)
d = ImageDraw.Draw(o2)
cen(d, 'Sounds Great', font(SEGB, 78), 210 + lh + 30, PURPLE, S)
o2.convert('RGB').save(f'{OUT}/SoundsGreat-social-2.png')

# ---- Option 3: gradient + feature hook line ----
o3 = radial(S, S, S*0.5, S*0.42, S*0.72)
lh = place_lotus(o3, 470, 120, S)
d = ImageDraw.Draw(o3)
cen(d, 'Sounds Great', font(SEGB, 116), 120 + lh + 30, PURPLE, S)
cen(d, 'Customize your vibe', font(SEG, 42), 120 + lh + 30 + 130, TAG, S)
cen(d, '432 Hz tuning  ·  real 3D sound  ·  make your own', font(SEG, 33),
    120 + lh + 30 + 130 + 78, (170, 162, 196, 255), S)
o3.convert('RGB').save(f'{OUT}/SoundsGreat-social-3.png')

print('wrote SoundsGreat-social-1.png, -2.png, -3.png to Downloads')
