"""Build the Windows desktop icon master to match the phone icon: the lotus on a
WHITE tile with CURVED (rounded) corners (transparent outside the radius), for
cross-platform consistency. Source = the same white-tile art the phone uses."""
from PIL import Image, ImageDraw

SRC = "branding/icon_master.png"           # lotus on white tile (phone source)
OUT = "branding/icon_windows_white_round.png"
S = 256
im = Image.open(SRC).convert("RGBA").resize((S, S), Image.LANCZOS)
bg = Image.new("RGBA", (S, S), (255, 255, 255, 255))  # solid white background
bg.alpha_composite(im)
# Rounded-corner mask (~22% radius ~ a modern app-icon squircle look).
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=round(S * 0.22), fill=255)
bg.putalpha(mask)
bg.save(OUT)
print("wrote", OUT, bg.size)
