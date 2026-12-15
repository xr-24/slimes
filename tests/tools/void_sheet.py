"""Assemble VoidRender.luau output into a PNG contact sheet.

Usage: python3 tests/tools/void_sheet.py frames.txt out.png [scale]
"""
import sys

from PIL import Image, ImageDraw

BACKGROUND = (24, 40, 48)
SOLID = (48, 70, 83)
SOLID_EDGE = (105, 134, 148)
LEDGE = (40, 83, 90)
LEDGE_EDGE = (102, 189, 182)

# Arena colliders (left, top, right, bottom, kind) for context behind each frame.
COLLIDERS = [
    (0, 560, 1180, 586, "Solid"), (1300, 560, 1600, 586, "Solid"),
    (244, 555, 280, 560, "Solid"), (320, 520, 498, 560, "Solid"),
    (445, 475, 616, 482, "OneWay"), (628, 430, 892, 437, "OneWay"),
    (903, 475, 1046, 482, "OneWay"), (1002, 520, 1148, 560, "Solid"),
]


def frame_image(ox, oy, w, h, data):
    img = Image.new("RGBA", (w, h), BACKGROUND + (255,))
    draw = ImageDraw.Draw(img)
    for left, top, right, bottom, kind in COLLIDERS:
        fill, edge = (SOLID, SOLID_EDGE) if kind == "Solid" else (LEDGE, LEDGE_EDGE)
        box = (left - ox, top - oy, right - ox - 1, bottom - oy - 1)
        draw.rectangle(box, fill=fill)
        draw.line((box[0], box[1], box[2], box[1]), fill=edge)
    layer = Image.frombytes("RGBA", (w, h), bytes.fromhex(data))
    img.alpha_composite(layer)
    return img.convert("RGB")


def main():
    source, target = sys.argv[1], sys.argv[2]
    scale = int(sys.argv[3]) if len(sys.argv) > 3 else 3
    frames = []
    for line in open(source):
        if line.startswith("FRAME "):
            _, label, ox, oy, w, h, data = line.split()
            frames.append((label, frame_image(int(ox), int(oy), int(w), int(h), data)))
    cols = 6
    w, h = frames[0][1].size
    w, h = w * scale, h * scale
    rows = (len(frames) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * w, rows * (h + 14)), (12, 18, 22))
    draw = ImageDraw.Draw(sheet)
    for index, (label, img) in enumerate(frames):
        x, y = (index % cols) * w, (index // cols) * (h + 14)
        sheet.paste(img.resize((w, h), Image.NEAREST), (x, y + 14))
        draw.text((x + 4, y + 1), label, fill=(200, 210, 215))
    sheet.save(target)
    print(f"{len(frames)} frames -> {target}")


if __name__ == "__main__":
    main()
