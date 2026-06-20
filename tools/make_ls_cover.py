"""Build a SQUARE (1280x1280) Lemon Squeezy product cover from the same pieces as
the wide feature graphic: dark->purple radial gradient, the lotus+ripples mark on
top, and the 'Sounds Good' wordmark + tagline below — stacked to fit a square box
with nothing cropped."""
import numpy as np
from PIL import Image, ImageDraw, ImageFont

S = 1280
ROOT = 'C:/Users/cwjoh/Claude/sounds-good'

# --- sample the gradient endpoints from the existing banner so colors match ---
fg = Image.open(f'{ROOT}/docs/store/feature_graphic.png').convert('RGB')
inner = np.array(fg.getpixel((int(fg.width*0.52), int(fg.height*0.45))), float)  # purple glow
outer = np.array(fg.getpixel((6, 6)), float)                                     # dark corner
# a touch richer center so the square reads like the banner's glow
inner = np.clip(inner * 1.12, 0, 255)

# --- radial gradient ---
yy, xx = np.mgrid[0:S, 0:S].astype(float)
cx, cy = S * 0.5, S * 0.46
d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / (S * 0.72)
d = np.clip(d, 0, 1)
t = d * d * (3 - 2 * d)                       # smoothstep
t = t[..., None]
grad = (inner * (1 - t) + outer * t).astype(np.uint8)
img = Image.fromarray(grad, 'RGB').convert('RGBA')

# --- lotus + ripples mark (key out any near-black so it sits on the gradient) ---
lot = Image.open(f'{ROOT}/branding/lotus_mark_merch.png').convert('RGBA')
a = np.array(lot)
nearblack = (a[..., 0] < 28) & (a[..., 1] < 28) & (a[..., 2] < 28)
a[..., 3] = np.where(nearblack, 0, a[..., 3])
lot = Image.fromarray(a, 'RGBA')
lw = 600
lh = int(lot.height * lw / lot.width)
lot = lot.resize((lw, lh), Image.LANCZOS)
img.alpha_composite(lot, ((S - lw) // 2, 150))

# --- text ---
draw = ImageDraw.Draw(img)
def font(path, size):
    try: return ImageFont.truetype(path, size)
    except Exception: return ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf', size)
title_f = font('C:/Windows/Fonts/segoeuib.ttf', 150)   # Segoe UI Bold
tag_f = font('C:/Windows/Fonts/segoeui.ttf', 56)
PURPLE = (157, 123, 255, 255)
TAG = (200, 192, 224, 255)

def centered(text, f, y, fill):
    b = draw.textbbox((0, 0), text, font=f)
    w = b[2] - b[0]
    draw.text(((S - w) / 2 - b[0], y), text, font=f, fill=fill)

centered('Sounds Good', title_f, 165 + lh + 40, PURPLE)
centered('Customize your vibe', tag_f, 165 + lh + 40 + 165, TAG)

out_repo = f'{ROOT}/docs/store/lemonsqueezy_cover_square.png'
out_dl = 'C:/Users/cwjoh/Downloads/SoundsGood-LS-cover.png'
img.convert('RGB').save(out_repo)
img.convert('RGB').save(out_dl)
print('inner', inner.astype(int).tolist(), 'outer', outer.astype(int).tolist())
print('wrote', out_repo)
print('wrote', out_dl)
