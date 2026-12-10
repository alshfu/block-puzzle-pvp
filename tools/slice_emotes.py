#!/usr/bin/env python3
"""slice_emotes.py — нарезка листов эмоций на кадры для Авто-шоу.

Берёт два листа-скетча (котик и альпака, 16:9), вырезает каждую эмоцию по
заданным рамкам, закрашивает попавшие в рамку подписи цветом бумаги, вписывает
кадр в квадрат и сохраняет в assets/showcase/<кто>_<эмоция>.jpg.

Рамки заданы в координатах эталонной ширины REF_W и масштабируются под
фактический размер файла, поэтому лист можно пересохранить в другом разрешении.

Запуск:
  python3 tools/slice_emotes.py <лист_котика> <лист_альпаки> [каталог_вывода]
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

REF_W = 2576  # ширина, в координатах которой заданы рамки
OUT_SIZE = 320  # сторона итогового квадратного кадра

# имя: (рамка x0,y0,x1,y1, [рамки подписей для закраски])
CAT = {
    "think": ((425, 95, 805, 525), [(455, 80, 650, 160)]),
    "happy": ((880, 120, 1295, 545), []),
    "sad": ((1405, 100, 1795, 515), [(1440, 95, 1650, 160)]),
    "cry": ((1935, 165, 2335, 525), []),
    "angry": ((375, 580, 815, 965), [(520, 585, 660, 650)]),
    "cute": ((890, 640, 1295, 965), []),
    "strong": ((1395, 595, 1795, 985), []),
    "surprised": ((1935, 600, 2320, 985), []),
    "scared": ((425, 1065, 805, 1425), []),
    "sleepy": ((865, 1075, 1345, 1405), [(960, 1070, 1165, 1140)]),
    "love": ((1405, 1100, 1795, 1435), []),
    "playful": ((1925, 1060, 2355, 1405), []),
}
ALPACA = {
    "think": ((545, 165, 945, 520), []),
    "angry": ((1105, 160, 1455, 525), []),
    "swear": ((1605, 165, 2035, 520), []),
    "silent": ((575, 600, 905, 935), []),
    "cry": ((1125, 625, 1455, 935), []),
    "happy": ((1675, 585, 2065, 990), []),
    "shout": ((535, 1035, 925, 1365), []),
    "surprised": ((1115, 1015, 1455, 1365), []),
    "sleep": ((1645, 1075, 2085, 1355), []),
}


def paper_color(img, box):
    """Цвет бумаги: медиана по углам рамки (там нет рисунка)."""
    x0, y0, x1, y1 = box
    pts = [(x0 + 3, y0 + 3), (x1 - 4, y0 + 3), (x0 + 3, y1 - 4), (x1 - 4, y1 - 4)]
    px = sorted(img.getpixel(p) for p in pts)
    return px[len(px) // 2]


def slice_sheet(path, frames, prefix, out_dir):
    img = Image.open(path).convert("RGB")
    k = img.width / REF_W
    for name, (box, labels) in frames.items():
        sb = tuple(round(v * k) for v in box)
        bg = paper_color(img, sb)
        work = img.copy()
        draw = ImageDraw.Draw(work)
        for lb in labels:
            draw.rectangle([round(v * k) for v in lb], fill=bg)
        crop = work.crop(sb)
        side = max(crop.size)
        canvas = Image.new("RGB", (side, side), bg)
        canvas.paste(crop, ((side - crop.width) // 2, (side - crop.height) // 2))
        canvas = canvas.resize((OUT_SIZE, OUT_SIZE), Image.LANCZOS)
        canvas.save(out_dir / f"{prefix}_{name}.jpg", quality=88, optimize=True)
        print(f"{prefix}_{name}.jpg  bg={bg}")


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    out_dir = Path(sys.argv[3] if len(sys.argv) > 3 else "assets/showcase")
    out_dir.mkdir(parents=True, exist_ok=True)
    slice_sheet(sys.argv[1], CAT, "cat", out_dir)
    slice_sheet(sys.argv[2], ALPACA, "alpaca", out_dir)


if __name__ == "__main__":
    main()
