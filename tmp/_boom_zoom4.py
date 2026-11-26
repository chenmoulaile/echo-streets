"""一次性勘察 4：降姿帧的藏青矩形+粉块是跟着枪走，还是固定贴片？

做法：取 Reload3 在 (420..645, 210..280) 的不透明掩码当模板，在 Draw1 / Draw2 /
Draw9 / Draw11 / Idle 的更大范围里搜最佳整数平移（IoU）。模板若随枪平移后仍能高度
重合 → 它属于枪/人物（随姿态移动）；若只有原位重合 → 固定贴片。
用法: python tmp/_boom_zoom4.py
"""
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"


def load(name):
    return np.asarray(Image.open(os.path.join(SRC, "Shotgun__Shotgun" + name + ".png")).convert("RGBA"))


tpl = load("Reload3")[210:280, 420:645]
tpl_op = tpl[:, :, 3] > 8
tpl_n = int(tpl_op.sum())
tpl_rgb = tpl[:, :, :3]
# 模板的两种主色
cols, cnt = np.unique(tpl_rgb[tpl_op].reshape(-1, 3), axis=0, return_counts=True)
order = np.argsort(-cnt)[:8]
print("template dominant colors:")
for i in order:
    print("   rgb=%s px=%d" % (tuple(int(v) for v in cols[i]), cnt[i]))
# 手套藏青参考色：idle 里 (600,250) 附近的藏青
idle = load("Idle")
print("idle glove sample rgb at (620,265)=%s (600,245)=%s" % (
    tuple(int(v) for v in idle[265, 620, :3]), tuple(int(v) for v in idle[245, 600, :3])))


def search(name, rng=140):
    a = load(name)
    op = a[:, :, 3] > 8
    best = (0.0, 0, 0)
    for dy in range(-rng, rng + 1, 2):
        for dx in range(-rng, rng + 1, 2):
            y0, x0 = 210 + dy, 420 + dx
            if y0 < 0 or x0 < 0 or y0 + 70 > op.shape[0] or x0 + 225 > op.shape[1]:
                continue
            sub = op[y0:y0 + 70, x0:x0 + 225]
            inter = int((sub & tpl_op).sum())
            union = int((sub | tpl_op).sum())
            iou = inter / float(union) if union else 0.0
            if iou > best[0]:
                best = (iou, dy, dx)
    # 0 位移处的值
    sub = op[210:280, 420:645]
    i0 = (sub & tpl_op).sum() / float((sub | tpl_op).sum())
    print("%-8s best IoU=%.3f at (dy=%+d,dx=%+d)   IoU@(0,0)=%.3f   tpl_px=%d" % (
        name, best[0], best[1], best[2], i0, tpl_n))


for n in ["Reload4", "Draw3", "Draw4", "Draw8", "Draw1", "Draw2", "Draw6", "Draw9", "Draw10", "Draw11", "Idle"]:
    search(n)

# 枪口位置（每帧最上方不透明像素的中点），用来对照平移量
for n in ["Reload3", "Reload4", "Draw1", "Draw2", "Draw3", "Draw4", "Draw8", "Draw9", "Draw11", "Idle"]:
    op = load(n)[:, :, 3] > 128
    ys, xs = np.nonzero(op)
    top = ys.min()
    print("%-8s topmost opaque row y=%d  x of top rows=[%d,%d]" % (
        n, top, xs[ys <= top + 3].min(), xs[ys <= top + 3].max()))
