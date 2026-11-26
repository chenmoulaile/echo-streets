"""一次性勘察 3：Fire1 火球范围、Fire1/2/3 相对 idle 的枪位移、各 Draw 帧的固定图层状态。

只读 tmp/fp_png/，写到 tmp/boomsight/。
用法: python tmp/_boom_zoom3.py
"""
import os

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"
OUT = r"D:\mygame\tmp\boomsight"


def load(name):
    return np.asarray(Image.open(os.path.join(SRC, "Shotgun__Shotgun" + name + ".png")).convert("RGBA"))


def bb(mask):
    if not mask.any():
        return None
    ys, xs = np.nonzero(mask)
    return (int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max()))


idle = load("Idle")
idle_op = idle[:, :, 3] > 128

# 火球：Fire1 里不透明(alpha>200) 且落在 idle 枪身掩码(膨胀 6px)之外的像素
f1 = load("Fire1")
solid = f1[:, :, 3] > 200
dil = idle_op.copy()
for dy in range(-6, 7):
    for dx in range(-6, 7):
        dil |= np.roll(np.roll(idle_op, dy, axis=0), dx, axis=1)
flash = solid & ~dil
print("Fire1 opaque(alpha>200) bbox=%s" % (bb(solid),))
print("Fire1 flash (solid & outside idle gun+6px) px=%d bbox=%s" % (flash.sum(), bb(flash)))
low = (f1[:, :, 3] > 8) & (f1[:, :, 3] <= 200)
print("Fire1 low-alpha(8<a<=200) px=%d bbox=%s" % (low.sum(), bb(low)))


def shift_iou(a, b, dy, dx):
    bs = np.roll(np.roll(b, dy, axis=0), dx, axis=1)
    inter = (a & bs).sum()
    union = (a | bs).sum()
    return inter / float(union) if union else 0.0


# 原点核对：idle / Fire2 / Fire3 的枪身（排除火光硝烟抛壳）能否用整数平移对上
for n in ["Fire2", "Fire3", "Draw11", "Reload3", "Reload4", "Draw8"]:
    a = load(n)
    op = a[:, :, 3] > 128
    best = max(((shift_iou(idle_op, op, dy, dx), dy, dx) for dy in range(-12, 13) for dx in range(-12, 13)))
    print("%-8s vs idle: best IoU=%.3f at shift(dy=%d,dx=%d)   IoU@0=%.3f" % (
        n, best[0], best[1], best[2], shift_iou(idle_op, op, 0, 0)))

# 底边出画带（y 440..451）：前臂在画布底边的截口位置，应跨帧一致
band = slice(440, 452)
for n in ["Idle", "Fire1", "Fire2", "Fire3", "Draw11"]:
    op = load(n)[band][:, :, 3] > 128
    xs = np.nonzero(op.any(axis=0))[0]
    print("%-8s bottom band opaque x[%d,%d] px=%d" % (n, xs.min(), xs.max(), op.sum()))

# 固定图层状态
tpl = load("Reload3")[210:280, 420:645]
tpl_op = tpl[:, :, 3] > 8
for n in ["Draw2", "Draw4", "Draw5", "Draw6", "Draw7", "Draw9", "Draw10", "Reload3_a", "Reload4_a"]:
    a = load(n)[210:280, 420:645]
    op = a[:, :, 3] > 8
    same = int(((a[:, :, :3] == tpl[:, :, :3]).all(axis=2) & op & tpl_op).sum())
    print("%-10s fixed-layer identical px=%d / 3127   opaque in box=%d" % (n, same, op.sum()))


def on_magenta(name, box, scale, out):
    im = Image.open(os.path.join(SRC, "Shotgun__Shotgun" + name + ".png")).convert("RGBA").crop(box)
    bg = Image.new("RGBA", im.size, (255, 0, 255, 255))
    bg.alpha_composite(im)
    bg.resize((im.width * scale, im.height * scale), Image.NEAREST).convert("RGB").save(
        os.path.join(OUT, out))


# Draw 序列拼图（1..11），统一画布裁 (280,150)-(960,452)，缩 0.5
tiles = []
for i in range(1, 12):
    im = Image.open(os.path.join(SRC, "Shotgun__ShotgunDraw%d.png" % i)).convert("RGBA").crop((280, 150, 960, 452))
    bg = Image.new("RGBA", im.size, (255, 0, 255, 255))
    bg.alpha_composite(im)
    tiles.append(bg.resize((im.width // 2, im.height // 2), Image.NEAREST))
sheet = Image.new("RGB", (tiles[0].width * 4, tiles[0].height * 3), (40, 40, 40))
for i, t in enumerate(tiles):
    sheet.paste(t.convert("RGB"), ((i % 4) * t.width, (i // 4) * t.height))
sheet.save(os.path.join(OUT, "draw_sheet_1_to_11.png"))
print("ok")
