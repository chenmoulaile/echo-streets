"""一次性度量：成品 fire1 火球用了哪些调色板色、各多少像素。

用法: python tmp/_boom_flash.py
"""
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"
DST = r"D:\mygame\assets\sprites\viewmodel"

f1 = np.asarray(Image.open(os.path.join(SRC, "Shotgun__ShotgunFire1.png")).convert("RGBA")).astype(np.int32)
idle = np.asarray(Image.open(os.path.join(SRC, "Shotgun__ShotgunIdle.png")).convert("RGBA"))
for lo, hi, nm in ((66, 78, "core a66-77"), (52, 66, "mid a52-65"), (34, 52, "faint a34-51")):
    m = (f1[:, :, 3] >= lo) & (f1[:, :, 3] < hi) & (idle[:, :, 3] <= 8)
    rgb = f1[:, :, :3][m]
    print("%-14s px=%-5d mean rgb=%s  p10=%s p90=%s" % (
        nm, m.sum(), rgb.mean(axis=0).round(0).tolist(),
        np.percentile(rgb, 10, axis=0).round(0).tolist(), np.percentile(rgb, 90, axis=0).round(0).tolist()))

out = np.asarray(Image.open(os.path.join(DST, "vm_shotgun_fire1.png")).convert("RGBA"))
oidle = np.asarray(Image.open(os.path.join(DST, "vm_shotgun_idle.png")).convert("RGBA"))
flash = (out[:, :, 3] > 0) & (oidle[:, :, 3] == 0)
cols, cnt = np.unique(out[:, :, :3][flash].reshape(-1, 3), axis=0, return_counts=True)
order = np.argsort(-cnt)
print("output flash colors (rgb, px, share):")
for i in order:
    print("   %s  %6d  %5.1f%%" % (tuple(int(v) for v in cols[i]), cnt[i], 100.0 * cnt[i] / flash.sum()))
a = out[:, :, 3][flash]
print("output flash alpha: min=%d max=%d mean=%.0f" % (a.min(), a.max(), a.mean()))
