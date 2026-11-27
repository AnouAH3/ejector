#!/usr/bin/env bash
# 生成 Assets/AppIcon.icns（设计源在同一脚本里，1024px 主图 → 全套尺寸）。
# 需要带 Pillow 的 python3：PYTHON=/path/to/python3 bash scripts/make-icon.sh
set -euo pipefail

cd "$(dirname "$0")/.."

PYTHON="${PYTHON:-python3}"
export PYTHON
OUT="Assets"
mkdir -p "$OUT"
ICONSET="$OUT/AppIcon.iconset"

"$PYTHON" - <<'PY'
import os
from PIL import Image, ImageDraw, ImageFilter

S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
draw = ImageDraw.Draw(img)

# 圆角方形底色：上浅下深的蓝色渐变
top = (80, 160, 255)
bottom = (10, 62, 190)
grad = Image.new("RGBA", (S, S))
gdraw = ImageDraw.Draw(grad)
for y in range(S):
    t = y / (S - 1)
    gdraw.line(
        [(0, y), (S, y)],
        fill=(
            round(top[0] + (bottom[0] - top[0]) * t),
            round(top[1] + (bottom[1] - top[1]) * t),
            round(top[2] + (bottom[2] - top[2]) * t),
            255,
        ),
    )

mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=228, fill=255)
img.paste(grad, (0, 0), mask)

# 顶部高光 + 细边，让图标更像 macOS 原生
highlight = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(highlight).rounded_rectangle(
    [24, 24, S - 25, S - 25], radius=208, outline=(255, 255, 255, 46), width=3
)
img = Image.alpha_composite(img, highlight)

# Eject 符号：向上的三角形 + 底座
glyph = Image.new("RGBA", (S, S), (0, 0, 0, 0))
g = ImageDraw.Draw(glyph)
g.polygon([(512, 256), (768, 592), (256, 592)], fill=(255, 255, 255, 255))
g.rounded_rectangle([256, 640, 768, 736], radius=34, fill=(255, 255, 255, 255))
img = Image.alpha_composite(img, glyph)

# 轻微投影，避免白符号在浅色顶部发糊
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
shadow.paste(glyph, (0, 10), glyph)
shadow = shadow.filter(ImageFilter.GaussianBlur(18))
shadow.putalpha(shadow.getchannel("A").point(lambda a: int(a * 0.22)))
img = Image.alpha_composite(img, shadow)
img = Image.alpha_composite(img, glyph)

img.save("Assets/AppIcon-1024.png")
print("wrote Assets/AppIcon-1024.png")
PY

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for spec in "16 16x16" "32 16x16@2x" "32 32x32" "64 32x32@2x" "128 128x128" "256 128x128@2x" "256 256x256" "512 256x256@2x" "512 512x512" "1024 512x512@2x"; do
    size="${spec%% *}"
    name="${spec##* }"
    sips -z "$size" "$size" "$OUT/AppIcon-1024.png" --out "$ICONSET/icon_${name}.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o "$OUT/AppIcon.icns"
rm -rf "$ICONSET" "$OUT/AppIcon-1024.png"
echo "wrote $OUT/AppIcon.icns"
