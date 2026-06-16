"""
Sounds Good — vertical video generator (matches the Practical Path format).

Same pipeline as PracticalPath/scripts/generate_videos.py: each video is a set of
brand-colored slide cards (Pillow-rendered) with a free edge-tts voiceover, the
slide text burned in, and a brand mark + URL on every slide. Slides are timed to
the narration and muxed with ffmpeg. 1080x1920 (9:16) H.264 + AAC.

For each video concept in the VIDEOS pool (generate_social_calendar.py) it builds
a hook -> message -> call-to-action script and writes:

  marketing/video_assets/vid-<slug>.mp4

generate_social_calendar.py copies these into each day's video/ folder next to the
caption .txt, so the workflow matches Practical Path: open the day, post the .mp4,
paste the .txt caption.

Run:  python marketing/generate_videos.py
Then re-run generate_social_calendar.py to copy them into the day folders.
"""
from __future__ import annotations
import asyncio
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

import edge_tts
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_social_calendar import VIDEOS, ROOT  # reuse the same content pool

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

OUT = ROOT / "marketing" / "video_assets"
V_W, V_H, FPS = 1080, 1920, 30
URL_SHORT = "practicalpathpdfs.com/apps/sounds-good"
URL_SPOKEN = "practical path pdfs dot com"

VOICE = "en-US-AndrewNeural"   # free Microsoft Neural TTS (same engine as Practical Path)
SPEAKING_RATE = "+5%"

# Brand colors (Sounds Good)
BG = (16, 18, 34)          # dark content background
PURPLE = (157, 123, 255)   # brand purple #9D7BFF
PURPLE_BRIGHT = (177, 150, 255)
CREAM = (245, 243, 250)
CTA_BG = (61, 42, 140)     # deep purple for the call-to-action card
INK = (16, 18, 34)


def _font_path(names):
    d = Path("C:/Windows/Fonts")
    for n in names:
        if (d / n).exists():
            return d / n
    return None

FONT_BLACK = _font_path(["seguibl.ttf", "arialbd.ttf"])
FONT_BOLD = _font_path(["segoeuib.ttf", "arialbd.ttf"])
FONT_SEMIBOLD = _font_path(["seguisb.ttf", "arial.ttf"])


def load_font(path, size):
    return ImageFont.truetype(str(path), size) if path else ImageFont.load_default()


def wrap_to_fit(draw, text, font, max_w):
    lines = []
    for chunk in text.split("\n"):
        cur = ""
        for w in chunk.strip().split():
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


def fit_to_canvas(draw, text, font_path, initial, max_w, min_size=44, max_lines=8):
    size = initial
    while size > min_size:
        font = load_font(font_path, size)
        lines = wrap_to_fit(draw, text, font, max_w)
        widest = max((draw.textlength(ln, font=font) for ln in lines), default=0)
        if len(lines) <= max_lines and widest <= max_w:
            return font, lines
        size -= 6
    font = load_font(font_path, min_size)
    return font, wrap_to_fit(draw, text, font, max_w)


def draw_block(draw, lines, font, fill, y_center, lh=1.16):
    line_h = int(font.size * lh)
    y = y_center - (line_h * len(lines)) // 2
    for ln in lines:
        w = draw.textlength(ln, font=font)
        draw.text(((V_W - w) // 2, y), ln, fill=fill, font=font)
        y += line_h


@dataclass
class Slide:
    text: str
    style: str = "default"  # hook | default | cta


def render_slide(slide: Slide) -> Image.Image:
    img = Image.new("RGB", (V_W, V_H), BG)
    d = ImageDraw.Draw(img)

    if slide.style == "cta":
        img = Image.new("RGB", (V_W, V_H), CTA_BG)
        d = ImageDraw.Draw(img)
        d.rectangle((0, 0, V_W, 14), fill=PURPLE_BRIGHT)
        d.text((60, 60), "SOUNDS GOOD", fill=CREAM, font=load_font(FONT_SEMIBOLD, 38))
        font, lines = fit_to_canvas(d, slide.text, FONT_BLACK, 120, V_W - 140, min_size=56, max_lines=4)
        draw_block(d, lines, font, CREAM, V_H // 2 - 120)
        d.text((((V_W - d.textlength("Customize your vibe", font=load_font(FONT_BOLD, 52))) // 2),
                V_H // 2 + 120), "Customize your vibe", fill=PURPLE_BRIGHT, font=load_font(FONT_BOLD, 52))
        uf = load_font(FONT_BLACK, 48)
        uw = d.textlength(URL_SHORT, font=uf)
        d.text(((V_W - uw) // 2, V_H - 250), URL_SHORT, fill=CREAM, font=uf)
        return img

    # top rail + brand mark
    d.rectangle((0, 0, V_W, 14), fill=PURPLE)
    d.text((60, 60), "SOUNDS GOOD", fill=PURPLE_BRIGHT, font=load_font(FONT_SEMIBOLD, 38))

    if slide.style == "hook":
        font, lines = fit_to_canvas(d, slide.text, FONT_BLACK, 128, V_W - 140, min_size=58, max_lines=6)
        draw_block(d, lines, font, CREAM, V_H // 2)
    else:  # default content
        font, lines = fit_to_canvas(d, slide.text, FONT_BOLD, 86, V_W - 150, min_size=44, max_lines=8)
        draw_block(d, lines, font, CREAM, V_H // 2)

    # footer rail: tagline + url
    d.rectangle((0, V_H - 130, V_W, V_H), fill=PURPLE)
    tf = load_font(FONT_BOLD, 40)
    tw = d.textlength("Customize your vibe", font=tf)
    d.text(((V_W - tw) // 2, V_H - 100), "Customize your vibe", fill=INK, font=tf)
    uf = load_font(FONT_SEMIBOLD, 28)
    uw = d.textlength(URL_SHORT, font=uf)
    d.text(((V_W - uw) // 2, V_H - 52), URL_SHORT, fill=INK, font=uf)
    return img


@dataclass
class Script:
    slug: str
    slides: list
    narration: list


def build_script(v: dict) -> Script:
    hook = v["hook"]
    caption = v["caption"]
    return Script(
        slug=v["slug"],
        slides=[
            Slide(hook, "hook"),
            Slide(caption, "default"),
            Slide("Coming soon to\nGoogle Play", "cta"),
        ],
        narration=[
            hook.replace("\n", " "),
            caption.replace("\n", " "),
            f"Sounds Good — customize your vibe. Find it at {URL_SPOKEN}.",
        ],
    )


async def tts(text: str, out: Path):
    await edge_tts.Communicate(text, VOICE, rate=SPEAKING_RATE).save(str(out))


def probe_dur(path: Path) -> float:
    r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                        "-of", "default=noprint_wrappers=1:nokey=1", str(path)],
                       capture_output=True, text=True)
    try:
        return float(r.stdout.strip())
    except ValueError:
        return 2.0


async def render_video(script: Script, work: Path, out_path: Path):
    # narration per slide
    audio = []
    for i, line in enumerate(script.narration):
        mp3 = work / f"a{i}.mp3"
        await tts(line, mp3)
        audio.append(mp3)
    # slides
    slide_pngs = []
    for i, s in enumerate(script.slides):
        p = work / f"s{i}.png"
        render_slide(s).save(p, "PNG")
        slide_pngs.append(p)
    durs = [probe_dur(a) + 0.5 for a in audio]  # small tail per slide

    concat = work / "v.txt"
    concat.write_text(
        "".join(f"file '{p.as_posix()}'\nduration {d:.2f}\n" for p, d in zip(slide_pngs, durs))
        + f"file '{slide_pngs[-1].as_posix()}'\n", encoding="utf-8")
    acat = work / "a.txt"
    acat.write_text("".join(f"file '{a.as_posix()}'\n" for a in audio), encoding="utf-8")

    combined_a = work / "a.mp3"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0",
                    "-i", str(acat), "-c", "copy", str(combined_a)], check=True)
    silent = work / "v.mp4"
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0",
                    "-i", str(concat), "-pix_fmt", "yuv420p", "-vf", f"scale={V_W}:{V_H},fps={FPS}",
                    str(silent)], check=True)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(silent), "-i", str(combined_a),
                    "-c:v", "libx264", "-preset", "fast", "-crf", "23", "-c:a", "aac", "-b:a", "128k",
                    "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-shortest", str(out_path)],
                   check=True)


async def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for idx, v in enumerate(VIDEOS, 1):
        script = build_script(v)
        out_path = OUT / f"vid-{v['slug']}.mp4"
        with tempfile.TemporaryDirectory(prefix="sgvid_") as tmp:
            try:
                await render_video(script, Path(tmp), out_path)
                print(f"  [{idx}/{len(VIDEOS)}] {out_path.name}")
            except Exception as exc:
                print(f"  ! [{idx}/{len(VIDEOS)}] {v['slug']} failed: {exc}", file=sys.stderr)
    print(f"Done -> {OUT}")


if __name__ == "__main__":
    asyncio.run(main())
