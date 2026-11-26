"""一次性勘察：BOOMDoA 主武器（Shotgun）原始帧的尺寸与不透明 bbox。

只读 tmp/fp_png/Shotgun__*.png，不写任何成品。
用法: py -3 tmp/_boom_probe.py
"""
import glob
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"


def bbox(path):
    im = Image.open(path)
    a = np.asarray(im.convert("RGBA"))
    op = a[:, :, 3] > 8
    if not op.any():
        return im.size, im.mode, None, 0
    ys, xs = np.nonzero(op)
    return im.size, im.mode, (int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())), int(op.sum())


files = sorted(glob.glob(os.path.join(SRC, "Shotgun__Shotgun*.png")))
print("%-34s %-11s %-5s %-22s %s" % ("file", "size", "mode", "bbox(x0,y0,x1,y1)", "opaque"))
for p in files:
    size, mode, bb, n = bbox(p)
    print("%-34s %-11s %-5s %-22s %d" % (os.path.basename(p), "%dx%d" % size, mode, bb, n))
