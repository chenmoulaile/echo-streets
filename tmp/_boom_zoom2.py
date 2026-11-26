"""一次性勘察 2：开火帧叠洋红底放大 + 降姿帧的藏青矩形是否逐帧像素级重合。

只读 tmp/fp_png/，写到 tmp/boomsight/。
用法: python tmp/_boom_zoom2.py
"""
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"
OUT = r"D:\mygame\tmp\boomsight"


def load(name):
    return Image.open(os.path.join(SRC, "Shotgun__Shotgun" + name + ".png")).convert("RGBA")


def on_magenta(name, box, scale, out):
    im = load(name).crop(box)
    bg = Image.new("RGBA", im.size, (255, 0, 255, 255))
    bg.alpha_composite(im)
    bg.resize((im.width * scale, im.height * scale), Image.NEAREST).convert("RGB").save(
        os.path.join(OUT, out))


on_magenta("Fire1", (250, 20, 900, 452), 1, "fire1_on_magenta.png")
on_magenta("Fire1_a", (620, 190, 1100, 452), 2, "fire1a_on_magenta_x2.png")
on_magenta("Fire1_b", (500, 180, 980, 452), 2, "fire1b_on_magenta_x2.png")
on_magenta("Fire2", (420, 160, 900, 452), 2, "fire2_on_magenta_x2.png")

# 降姿帧的藏青矩形：以 Reload3 在 (420..645, 210..280) 内的不透明像素为模板，
# 看其它帧在同一位置是否逐像素相同（相同 = 固定位置的独立图层，不随枪动）。
tpl = np.asarray(load("Reload3"))
box = (slice(210, 280), slice(420, 645))
tpl_op = tpl[box][:, :, 3] > 8
print("Reload3 template opaque px in box: %d" % tpl_op.sum())
for n in ["Reload3", "Reload4", "Reload4_a", "Draw1", "Draw2", "Draw3", "Draw5", "Draw8", "Draw9",
          "Draw10", "Draw11", "Idle", "Fire2", "Fire3"]:
    a = np.asarray(load(n))[box]
    op = a[:, :, 3] > 8
    inter = int((op & tpl_op).sum())
    union = int((op | tpl_op).sum())
    same_rgb = int(((a[:, :, :3] == tpl[box][:, :, :3]).all(axis=2) & op & tpl_op).sum())
    print("%-10s opaque=%5d  IoU_with_Reload3=%.3f  identical_rgb_px=%d" % (
        n, op.sum(), inter / float(union) if union else 0.0, same_rgb))
