"""Render the raw 30 fps output of luau tests/tools/RigRender.luau -a motion.

Usage: python tests/tools/rig_motion.py build/motion.txt build/elementals.gif
"""
from collections import defaultdict
import sys

from PIL import Image, ImageDraw, ImageFont
from void_sheet import frame_image


def main(source, target):
    tracks = defaultdict(list)
    with open(source) as stream:
        for row in stream:
            if not row.startswith("FRAME "):
                continue
            _, label, ox, oy, width, height, data = row.split()
            name, team, action, tick = label.split("_")
            tracks[name, team].append(((action, tick), frame_image(
                int(ox), int(oy), int(width), int(height), data)))
    names = ["Magma", "Ice", "Water"]
    teams = ["Red", "Blue"]
    font = ImageFont.load_default(size=15)
    frames = []
    for group in zip(*(tracks[name, team] for team in teams for name in names), strict=True):
        if len({key for key, _ in group}) != 1:
            raise ValueError("Expected synchronized tracks. Use -a motion.")
        w, h = group[0][1].size
        w, h = w * 3, h * 3
        frame = Image.new("RGB", (3 * w + 8, 2 * h + 40), (12, 21, 29))
        draw = ImageDraw.Draw(frame)
        for i, (_, sprite) in enumerate(group):
            x = i % 3 * (w + 4)
            if i < 3:
                draw.text((x + w // 2, 18), names[i].upper(), font=font,
                          anchor="mm", fill=(203, 225, 235))
            frame.paste(sprite.resize((w, h), Image.NEAREST), (x, 36 + i // 3 * (h + 4)))
        frames.append(frame)
    durations = [30, 30, 40] * ((len(frames) + 2) // 3)
    frames[0].save(target, save_all=True, append_images=frames[1:],
                   duration=durations[:len(frames)], loop=0, optimize=False)


if __name__ == "__main__":
    main(*sys.argv[1:])
