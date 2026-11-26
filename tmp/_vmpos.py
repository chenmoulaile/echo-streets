"""一次性度量：两把枪 viewmodel 的横向落位候选扫描（纯贴图几何，不碰任何素材）。

用法: python tmp/_vmpos.py
输出: 每个候选 pos.x 的 枪口屏幕 x%、中心区像素面积占比、不透明右边界%、贴图右缘%、
      准星框内像素数。
中心区口径（与 viewmodel.gd 注释同一口径）：x[40%,60%] y[35%,75%] 的像素面积占比。
准星框：Crosshair.BOX = 40x40，中心 (240,135)。
"""
from PIL import Image
import numpy as np, os

ROOT = r"D:\mygame"
VM_DIR = os.path.join(ROOT, "assets", "sprites", "viewmodel")
SCR_W, SCR_H = 480, 270
CX0, CX1 = int(SCR_W * 0.40), int(SCR_W * 0.60)
CY0, CY1 = int(SCR_H * 0.35), int(SCR_H * 0.75)
CH_X0, CH_X1, CH_Y0, CH_Y1 = 240 - 20, 240 + 20, 135 - 20, 135 + 20
ADS_SHIFT_X = -20.0

WEAPONS = [
    # (名字, idle 贴图, 贴图内枪口 x, 落位 y = 270 - 贴图高, 候选 pos.x)
    ("PISTOL", "vm_pistol_idle.png", 48.6, None, [228, 232, 234, 236, 238, 240, 242, 244]),
    ("SHOTGUN", "vm_shotgun_idle.png", 148.3, None, [116, 120, 124, 126, 128, 130, 132, 134]),
]


def measure(op, muzzle_x, posx, posy):
    h, w = op.shape
    canvas = np.zeros((SCR_H, SCR_W), dtype=bool)
    ox, oy = int(round(posx)), int(round(posy))
    sx0, sy0 = max(0, -ox), max(0, -oy)
    dx0, dy0 = max(0, ox), max(0, oy)
    cw = min(w - sx0, SCR_W - dx0)
    ch = min(h - sy0, SCR_H - dy0)
    if cw > 0 and ch > 0:
        canvas[dy0:dy0 + ch, dx0:dx0 + cw] = op[sy0:sy0 + ch, sx0:sx0 + cw]
    region_area = (CX1 - CX0) * (CY1 - CY0)
    in_region = int(canvas[CY0:CY1, CX0:CX1].sum())
    right_op = ox + int(np.nonzero(op.any(axis=0))[0].max())
    right_tex = ox + w - 1
    return ((posx + muzzle_x) / SCR_W * 100.0,
            in_region / float(region_area) * 100.0,
            right_op / SCR_W * 100.0,
            right_tex / SCR_W * 100.0,
            int(canvas[CH_Y0:CH_Y1, CH_X0:CH_X1].sum()),
            int(canvas.sum()))


for name, tex, muzzle_x, _, cands in WEAPONS:
    a = np.asarray(Image.open(os.path.join(VM_DIR, tex)).convert("RGBA"))
    op = a[:, :, 3] > 40
    h, w = op.shape
    ys, xs = np.nonzero(op)
    posy = SCR_H - h
    colors = len(np.unique(a[:, :, :3][op].reshape(-1, 3), axis=0))
    print("== %s  texture %dx%d colors=%d  opaque bbox x[%d,%d] y[%d,%d]  pos.y=%d  muzzle_local_x=%.1f" % (
        name, w, h, colors, xs.min(), xs.max(), ys.min(), ys.max(), posy, muzzle_x))
    print("pos.x  muzzle%  center%(area)  right_opaque%  right_tex%  crosshair_px  onscreen_px")
    for c in cands:
        r = measure(op, muzzle_x, c, posy)
        print("%5d  %7.2f  %13.2f  %13.2f  %10.2f  %13d  %12d" % (c, r[0], r[1], r[2], r[3], r[4], r[5]))
    print("-- ADS（共用 ADS_SHIFT.x=%.0f）--" % ADS_SHIFT_X)
    for c in cands:
        r = measure(op, muzzle_x, c + ADS_SHIFT_X, posy + 10)
        print("  pos.x %3d -> ADS %3d  ADS muzzle %5.2f%%  ADS center %5.2f%%" % (
            c, int(c + ADS_SHIFT_X), r[0], r[1]))
    print()
