"""一次性勘察 5：Fire1 叠加层的 alpha 分布（暗红底板 vs 火球）与火球颜色数。

用法: python tmp/_boom_zoom5.py
"""
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"


def load(name):
    return np.asarray(Image.open(os.path.join(SRC, "Shotgun__Shotgun" + name + ".png")).convert("RGBA"))


f1 = load("Fire1").astype(np.int32)
idle = load("Idle")
gun = idle[:, :, 3] > 128
low = (f1[:, :, 3] > 8) & (f1[:, :, 3] <= 200) & ~gun
print("overlay px (not on gun) = %d" % low.sum())
backdrop = low.copy()
backdrop[:, 440:] = False          # 纯底板区：枪左侧
core = low.copy()
core[:300, :560] = False           # 火球核心：枪口右上方
core[:, 700:] = False
for nm, m in (("backdrop(x<440)", backdrop), ("core(560<=x<700,y>=300)", core)):
    a = f1[:, :, 3][m]
    h, edges = np.histogram(a, bins=[9, 26, 40, 52, 66, 78, 100, 201])
    print("%-30s px=%d  alpha hist bins %s -> %s" % (nm, a.size, edges.tolist(), h.tolist()))
    rgb = f1[:, :, :3][m]
    print("   mean rgb=%s  unique colors=%d" % (rgb.mean(axis=0).round(1).tolist(),
                                                len(np.unique(rgb, axis=0))))
# 火球整体（去掉底板）：按 alpha>=52 取，量 bbox 和颜色
fb = low & (f1[:, :, 3] >= 52)
ys, xs = np.nonzero(fb)
print("flash(alpha>=52) px=%d bbox x[%d,%d] y[%d,%d] colors=%d" % (
    fb.sum(), xs.min(), xs.max(), ys.min(), ys.max(),
    len(np.unique(f1[:, :, :3][fb], axis=0))))
# Fire2 硝烟、Fire3 抛壳的低 alpha 像素
for n in ("Fire2", "Fire3"):
    a = load(n).astype(np.int32)
    l = (a[:, :, 3] > 8) & (a[:, :, 3] <= 200)
    if l.any():
        ys, xs = np.nonzero(l)
        print("%s low-alpha px=%d bbox x[%d,%d] y[%d,%d] alpha range[%d,%d]" % (
            n, l.sum(), xs.min(), xs.max(), ys.min(), ys.max(), a[:, :, 3][l].min(), a[:, :, 3][l].max()))
