"""一次性勘察：把 BOOM 主武器原始帧的可疑区域裁出来放大，并打印 alpha / 颜色统计。

只读 tmp/fp_png/，写到 tmp/boomsight/（勘察图，不是成品）。
用法: python tmp/_boom_zoom.py
"""
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"
OUT = r"D:\mygame\tmp\boomsight"
os.makedirs(OUT, exist_ok=True)


def load(name):
    return Image.open(os.path.join(SRC, name)).convert("RGBA")


def alpha_hist(name):
    a = np.asarray(load(name))[:, :, 3]
    vals, cnt = np.unique(a, return_counts=True)
    # 把 alpha 分桶，避免逐值刷屏
    buckets = {}
    for v, c in zip(vals, cnt):
        b = int(v) // 26
        buckets[b] = buckets.get(b, 0) + int(c)
    print("%-30s alpha 桶(值//26 → 像素数): %s" % (name, dict(sorted(buckets.items()))))
    return a


def black_region(name):
    im = load(name)
    a = np.asarray(im).astype(np.int32)
    op = a[:, :, 3] > 8
    dark = op & (a[:, :, :3].max(axis=2) < 20)
    if dark.any():
        ys, xs = np.nonzero(dark)
        print("  %s 纯黑不透明像素=%d bbox x[%d,%d] y[%d,%d]" % (
            name, dark.sum(), xs.min(), xs.max(), ys.min(), ys.max()))


for n in ["Shotgun__ShotgunIdle.png", "Shotgun__ShotgunDraw11.png", "Shotgun__ShotgunDraw1.png",
          "Shotgun__ShotgunReload3.png", "Shotgun__ShotgunFire2.png", "Shotgun__ShotgunFire1.png"]:
    alpha_hist(n)
    black_region(n)

# 放大可疑区域：降姿帧左上的藏青矩形 + 粉块
crop = load("Shotgun__ShotgunReload3.png").crop((400, 195, 700, 300))
crop.resize((crop.width * 3, crop.height * 3), Image.NEAREST).save(os.path.join(OUT, "reload3_navy_x3.png"))

# 放大 Draw11 的黑区
crop = load("Shotgun__ShotgunDraw11.png").crop((540, 170, 820, 300))
bg = Image.new("RGBA", crop.size, (255, 0, 255, 255))
bg.alpha_composite(crop)
bg.resize((crop.width * 3, crop.height * 3), Image.NEAREST).convert("RGB").save(
    os.path.join(OUT, "draw11_black_on_magenta_x3.png"))

# idle 全帧铺洋红底放大，看边缘与杂点
im = load("Shotgun__ShotgunIdle.png").crop((400, 160, 900, 452))
bg = Image.new("RGBA", im.size, (255, 0, 255, 255))
bg.alpha_composite(im)
bg.resize((im.width * 2, im.height * 2), Image.NEAREST).convert("RGB").save(
    os.path.join(OUT, "idle_on_magenta_x2.png"))
print("zoom -> %s" % OUT)
