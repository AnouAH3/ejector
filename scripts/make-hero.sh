#!/usr/bin/env bash
# 由 docs/screenshots/window-{en,zh}.png 生成 README 头图 hero-{en,zh}.png。
# 需要带 Pillow 的 python3：PYTHON=/path/to/python3 bash scripts/make-hero.sh
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON="${PYTHON:-python3}"
export PYTHON

"$PYTHON" - <<'PY'
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H = 1280, 640
FONTS = "/System/Library/Fonts"
SUPP = FONTS + "/Supplemental"


def font(path, size, index=0):
    return ImageFont.truetype(path, size, index=index)


def background():
    img = Image.new("RGB", (W, H))
    top = (11, 15, 22)
    bottom = (4, 6, 10)
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / (H - 1)
        d.line(
            [(0, y), (W, y)],
            fill=tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)),
        )
    return img


def add_glow(img):
    glow = Image.new("RGB", (W, H), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([620, 40, 1300, 640], fill=(28, 68, 150))
    glow = glow.filter(ImageFilter.GaussianBlur(120))
    return Image.blend(img, Image.blend(img, glow, 0.55), 0.35)


def rounded(img, radius):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, *img.size], radius=radius, fill=255)
    out = img.convert("RGBA")
    out.putalpha(mask)
    return out


def compose(lang, subtitle, badges, window_path, out_path):
    img = add_glow(background())
    d = ImageDraw.Draw(img)

    title_font = font(f"{SUPP}/Arial Bold.ttf", 104)
    sub_font = font(f"{FONTS}/SFNS.ttf", 31)
    if lang == "zh":
        sub_font = font(f"{FONTS}/Hiragino Sans GB.ttc", 30)
        badge_font = font(f"{FONTS}/Hiragino Sans GB.ttc", 19)
    else:
        badge_font = font(f"{FONTS}/SFNS.ttf", 19)

    d.text((72, 128), "Ejector", font=title_font, fill=(255, 255, 255))
    d.multiline_text((74, 292), subtitle, font=sub_font, fill=(201, 211, 224), spacing=14)

    d.rectangle([74, 420, 374, 422], fill=(44, 58, 78))
    d.multiline_text((74, 462), badges, font=badge_font, fill=(143, 160, 181), spacing=12)

    win = Image.open(window_path).convert("RGBA")
    target_h = 520
    target_w = round(win.width * target_h / win.height)
    win = win.resize((target_w, target_h), Image.LANCZOS)
    wx = W - target_w - 52
    wy = (H - target_h) // 2
    img.paste(win, (wx, wy), win)

    img.save(out_path)
    print("wrote", out_path)


compose(
    "en",
    "See what's blocking your disk.\nThen eject it.",
    "macOS 14+   ·   Swift + AppKit   ·   under 1 MB\nno dependencies  ·  no network  ·  no helper",
    "docs/screenshots/window-en.png",
    "docs/screenshots/hero-en.png",
)
compose(
    "zh",
    "看清是谁占用了磁盘，\n然后安全推出。",
    "macOS 14+   ·   Swift + AppKit   ·   小于 1 MB\n无依赖  ·  无网络  ·  无后台服务",
    "docs/screenshots/window-zh.png",
    "docs/screenshots/hero-zh.png",
)
PY
