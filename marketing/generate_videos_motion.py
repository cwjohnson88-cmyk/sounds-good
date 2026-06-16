"""
Sounds Good — ORIGINAL animated "motion-card" videos (kept alongside the newer
narrated Practical-Path-style ones from generate_videos.py).

1080x1920 (9:16): the lotus rises/breathes inside a glow with a slow zoom + fade,
then the hook and caption fade up, then a "Coming soon to Google Play" end card.
Silent (add trending audio on upload). Output:

  marketing/video_assets_motion/intro.mp4   (~3s brand opener)
  marketing/video_assets_motion/outro.mp4   (~3.5s end card)
  marketing/video_assets_motion/vid-<slug>.mp4   one per video concept

generate_social_calendar.py copies these into each day's video/ folder as the
"-motion" variant beside the narrated version.

Run:  python marketing/generate_videos_motion.py
"""
from __future__ import annotations
import subprocess, sys
from pathlib import Path
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_social_calendar import VIDEOS, URL, BG_TOP, BG_BOT, PURPLE, WHITE, MUTE, LOTUS, ROOT, _font

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

W, H, FPS = 1080, 1920, 24
OUT = ROOT / "marketing" / "video_assets_motion"
URL_SHORT = "practicalpathpdfs.com/apps/sounds-good"


def _make_bg() -> Image.Image:
    bg = Image.new("RGB", (W, H), BG_TOP)
    d = ImageDraw.Draw(bg)
    for y in range(H):
        t = y / H
        d.line([(0, y), (W, y)], fill=(
            int(BG_TOP[0] + (BG_BOT[0] - BG_TOP[0]) * t),
            int(BG_TOP[1] + (BG_BOT[1] - BG_TOP[1]) * t),
            int(BG_TOP[2] + (BG_BOT[2] - BG_TOP[2]) * t)))
    return bg

BG = _make_bg()
LOTUS_IMG = Image.open(LOTUS).convert("RGBA") if LOTUS.exists() else None


def _wrap(draw, text, font, max_w):
    words, lines, cur = text.split(), [], ""
    for w in words:
        test = (cur + " " + w).strip()
        if draw.textlength(test, font=font) <= max_w:
            cur = test
        else:
            if cur:
                lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def _draw_centered(d, lines, font, fill, cy, line_gap=20):
    heights = [d.textbbox((0, 0), ln, font=font)[3] - d.textbbox((0, 0), ln, font=font)[1] for ln in lines]
    total = sum(heights) + line_gap * (len(lines) - 1)
    y = cy - total / 2
    for ln, h in zip(lines, heights):
        w = d.textlength(ln, font=font)
        d.text(((W - w) / 2, y), ln, font=font, fill=fill)
        y += h + line_gap


def _lotus_at(img, size, cy):
    if LOTUS_IMG is None:
        return
    lot = LOTUS_IMG.resize((size, size))
    img.paste(lot, (int((W - size) / 2), int(cy - size / 2)), lot)


def scene(kind, text=""):
    img = BG.copy()
    d = ImageDraw.Draw(img)
    if kind == "intro":
        _lotus_at(img, 300, H * 0.40)
        _draw_centered(d, ["Sounds Good"], _font(True, 96), PURPLE, H * 0.60)
        _draw_centered(d, ["Customize your vibe"], _font(False, 48), MUTE, H * 0.66)
    elif kind == "hook":
        _lotus_at(img, 130, H * 0.20)
        lines = _wrap(d, text, _font(True, 92), W - 160)
        _draw_centered(d, lines, _font(True, 92), WHITE, H * 0.52)
    elif kind == "body":
        lines = _wrap(d, text, _font(False, 62), W - 170)
        _draw_centered(d, lines, _font(False, 62), WHITE, H * 0.50)
    elif kind == "outro":
        _lotus_at(img, 260, H * 0.33)
        _draw_centered(d, ["Sounds Good"], _font(True, 84), PURPLE, H * 0.52)
        _draw_centered(d, ["Customize your vibe"], _font(False, 46), MUTE, H * 0.58)
        _draw_centered(d, ["Coming soon to Google Play"], _font(True, 44), WHITE, H * 0.70)
        _draw_centered(d, [URL_SHORT], _font(False, 40), MUTE, H * 0.76)
    return img


def scene_frames(full, dur, fade=0.45, zoom_to=1.06):
    n = max(1, int(dur * FPS))
    fr = fade / dur
    for i in range(n):
        p = i / max(1, n - 1)
        if p < fr:
            a = p / fr
        elif p > 1 - fr:
            a = (1 - p) / fr
        else:
            a = 1.0
        a = max(0.0, min(1.0, a))
        z = 1.0 + (zoom_to - 1.0) * p
        fw, fh = int(W * z), int(H * z)
        zimg = full.resize((fw, fh), Image.BILINEAR)
        left, top = (fw - W) // 2, (fh - H) // 2
        zimg = zimg.crop((left, top, left + W, top + H))
        yield Image.blend(BG, zimg, a)


def encode(frame_iters, out_path):
    cmd = [
        "ffmpeg", "-y", "-loglevel", "error",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
        "-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=44100",
        "-shortest", "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-movflags", "+faststart", str(out_path),
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for it in frame_iters:
        for frame in it:
            proc.stdin.write(frame.tobytes())
    proc.stdin.close()
    if proc.wait() != 0:
        raise RuntimeError(f"ffmpeg failed for {out_path}")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    encode([scene_frames(scene("intro"), 3.0)], OUT / "intro.mp4")
    encode([scene_frames(scene("outro"), 3.5)], OUT / "outro.mp4")
    print("intro.mp4 + outro.mp4")
    for idx, v in enumerate(VIDEOS, 1):
        clips = [
            scene_frames(scene("intro"), 2.4),
            scene_frames(scene("hook", v["hook"]), 3.2),
            scene_frames(scene("body", v["caption"]), 4.4),
            scene_frames(scene("outro"), 3.2),
        ]
        encode(clips, OUT / f"vid-{v['slug']}.mp4")
        print(f"  [{idx}/{len(VIDEOS)}] vid-{v['slug']}.mp4")
    print(f"Done -> {OUT}")


if __name__ == "__main__":
    main()
