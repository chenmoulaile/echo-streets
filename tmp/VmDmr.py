r"""DMR viewmodel 帧派生：AI 母图 → idle / fire1-3 / reload1-4 / draw / dry。

沿用 tmp/VmUser.py 的做法（洋红抠图 → 绕握把旋转 → 固定窗口 BOX 降采样 → 量化），
与手枪的两处差别：
  1. 母图右侧的枪身被画框切掉 → 除了向下延伸手臂，还要**向右延伸枪身**，
     否则旋转/开镜位移时右侧会露出一条竖直切边。
  2. 握把旋转轴取**深藏青手套**质心（手枪取肤色），母图里没有裸露皮肤。

窗口固定（TextureRect 是 STRETCH_SCALE，帧尺寸不一致会被拉伸变形），
平移靠移动采样窗口实现，不平移成品图 —— 成品图平移会在底边留出全透明行。

用法:
  py -3 tmp/VmDmr.py <母图路径> [crop_l crop_t crop_r crop_b]
  crop_* 是母图上要丢掉的像素（用来切掉会压住 HUD 的左下袖子）。
"""
import math
import os
import sys

import numpy as np
from PIL import Image

DST = r"D:\mygame\assets\sprites\viewmodel"
PREVIEW = r"D:\mygame\tmp\shots\vm_dmr_preview.png"
## 成品帧尺寸（像素）。300x190 与霰弹枪 316x196 同量级。
OUT_W, OUT_H = 300, 190
COLORS = 28
## 洋红判据：min(r-g, b-g) 落在 [BG_LO, BG_HI] 之间算半透明边缘
BG_HI, BG_LO = 100.0, 40.0
## 手臂向下延伸比例（相对裁切高度）
ARM_EXTEND = 0.55
## 枪身向右延伸比例（母图右侧被切）
BODY_EXTEND = 0.40
## 成品里握把到窗口上沿 / 下沿的像素。UP 要容得下瞄准镜 + 开火上跳。
UP, DOWN = 116, 74
## 裁切后前景高度映射到成品的像素数（决定缩放）
GUN_H = 152.0

## 每帧: (名字, 角度[正=枪口下压], 下移px, 右移px)。平移单位是成品像素。
FRAMES = [
    ("idle", 0.0, 0, 0),
    ("dry", 0.0, 1, -1),
    ("fire1", -3.5, -4, -1),
    ("fire2", -2.5, -3, -1),
    ("fire3", -1.0, -1, 0),
    ("reload1", 6.0, 2, 1),
    ("reload2", 15.0, 6, 2),
    ("reload3", 9.0, 3, 1),
    ("reload4", 3.0, 1, 0),
    ("draw", 0.0, 34, 0),
]


def key_magenta(im):
    """连续 alpha 抠洋红 + 用不透明邻居色修补边缘 RGB（color bleed）。"""
    a = np.asarray(im.convert("RGB")).astype(np.int32)
    r, g, b = a[:, :, 0], a[:, :, 1], a[:, :, 2]
    m = np.minimum(r - g, b - g).astype(np.float32)
    alpha = np.clip((BG_HI - m) / (BG_HI - BG_LO), 0.0, 1.0)
    alpha = (alpha * 255.0).astype(np.uint8)
    rgb = a.copy()
    solid = alpha >= 250
    edge = (alpha > 0) & ~solid
    for _ in range(6):
        if not edge.any():
            break
        acc = np.zeros_like(rgb, dtype=np.int32)
        cnt = np.zeros(alpha.shape, dtype=np.int32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            src_rgb = np.roll(np.roll(rgb, dy, axis=0), dx, axis=1)
            src_ok = np.roll(np.roll(solid, dy, axis=0), dx, axis=1)
            acc += np.where(src_ok[:, :, None], src_rgb, 0)
            cnt += src_ok.astype(np.int32)
        take = edge & (cnt > 0)
        if not take.any():
            break
        rgb[take] = (acc[take] / cnt[take][:, None]).astype(np.int32)
        solid = solid | take
        edge = (alpha > 0) & ~solid
    out = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), alpha])
    return Image.fromarray(out, "RGBA")


def quantize(im):
    """RGBA 不能用 MEDIANCUT，剥 alpha 走 RGB 量化再贴回。"""
    alpha = im.getchannel("A")
    rgb = im.convert("RGB").quantize(colors=COLORS, method=Image.Quantize.MEDIANCUT,
                                     dither=Image.Dither.NONE).convert("RGB")
    out = rgb.convert("RGBA")
    out.putalpha(alpha)
    # 量化后仍带洋红倾向的像素直接挖掉（残留几十个粉点，在深色枪身上很显眼）
    a = np.asarray(out).astype(np.int32)
    r, g, b = a[:, :, 0], a[:, :, 1], a[:, :, 2]
    bad = (a[:, :, 3] > 0) & (np.minimum(r - g, b - g) > 70)
    a[:, :, 3] = np.where(bad, 0, a[:, :, 3])
    return Image.fromarray(a.astype(np.uint8), "RGBA")


def extend_edges(cut, down_factor, right_factor):
    """向下延伸手臂、向右延伸枪身（都必须在旋转之前做）。"""
    a = np.asarray(cut)
    h, w = a.shape[:2]
    ext_d = int(h * down_factor)
    ext_r = int(w * right_factor)
    out = np.zeros((h + ext_d, w + ext_r, 4), dtype=a.dtype)
    out[:h, :w] = a
    bottom = a[h - 1]
    mask = bottom[:, 3] > 0
    out[h:, :w][:, mask] = bottom[mask]
    right = out[:, w - 1]
    rmask = right[:, 3] > 0
    out[:, w:][rmask, :] = right[rmask][:, None, :]
    # 右下角补齐：母图的枪身是从右下角出画的，底行最右一个不透明像素往右全是空的。
    # 不补的话「拔枪」帧（窗口下移）右侧会整片透明，实机露出竖直切边。
    cols = np.nonzero(bottom[:, 3] > 0)[0]
    if len(cols):
        xr = int(cols.max())
        out[h:, xr:w] = bottom[xr]
        out[h:, w:] = bottom[xr]
    return Image.fromarray(out, "RGBA")


def glove_pivot(cut):
    """握把旋转轴：深藏青手套质心。没有足够手套像素时退化成前景质心。"""
    a = np.asarray(cut).astype(np.int32)
    r, g, b = a[:, :, 0], a[:, :, 1], a[:, :, 2]
    op = a[:, :, 3] > 40
    lum = (r * 299 + g * 587 + b * 114) // 1000
    glove = op & (lum < 95) & (b > r) & (b >= g - 4)
    mask = glove if glove.sum() > 500 else op
    ys, xs = np.nonzero(mask)
    return float(xs.mean()), float(ys.mean()), int(glove.sum())


def rot_extent(w, h, pivot, angles):
    px, py = pivot
    xs, ys = [], []
    for a in angles:
        t = math.radians(a)
        c, s = math.cos(t), math.sin(t)
        for x, y in ((0, 0), (w, 0), (w, h), (0, h)):
            dx, dy = x - px, y - py
            xs.append(dx * c + dy * s)
            ys.append(-dx * s + dy * c)
    return min(xs), max(xs), min(ys), max(ys)


def muzzle_guess(cut):
    """枪口 = 前景里最"左上"的点（枪管尖）。

    不能用"最左点"：母图左下角是前臂，最左点落在手臂上；
    也不能用"最上点"：瞄准镜比枪口高。枪身朝左上收束，所以取 -x-y 的极值点。
    """
    a = np.asarray(cut)
    op = a[:, :, 3] > 40
    ys, xs = np.nonzero(op)
    score = -(xs.astype(np.int64) + ys.astype(np.int64))
    i = int(np.argmax(score))
    # 取极值点附近 8 像素的均值，避开单像素噪点
    near = (np.abs(xs - xs[i]) <= 8) & (np.abs(ys - ys[i]) <= 8)
    return (float(xs[near].mean()), float(ys[near].mean())), (float(xs[i]), float(ys[i]))


def build(src, crop):
    keyed = key_magenta(Image.open(src))
    if crop:
        keyed = keyed.crop(crop)
    box = keyed.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox()
    print("[key] src=%s crop=%s bbox=%s" % (src, crop, box))
    cut = keyed.crop(box)
    cw, ch = cut.size
    px, py, glove_n = glove_pivot(cut)
    print("[pivot] glove=(%.1f,%.1f) glove_px=%d cut=%dx%d" % (px, py, glove_n, cw, ch))

    long_cut = extend_edges(cut, ARM_EXTEND, BODY_EXTEND)
    lw, lh = long_cut.size
    angles = [f[1] for f in FRAMES]
    x0, x1, y0, y1 = rot_extent(lw, lh, (px, py), angles)
    cw_full = int(math.ceil(x1 - x0)) + 2
    ch_full = int(math.ceil(y1 - y0)) + 2
    pivot_canvas = (float(-x0) + 1.0, float(-y0) + 1.0)
    base = Image.new("RGBA", (cw_full, ch_full), (0, 0, 0, 0))
    base.alpha_composite(long_cut, (int(round(pivot_canvas[0] - px)),
                                    int(round(pivot_canvas[1] - py))))

    s = GUN_H / float(ch)
    wl = OUT_W // 2
    wr = OUT_W - wl
    pad_x = max([abs(f[3]) for f in FRAMES] + [0]) + 2
    need_l = min(pivot_canvas[0] - wl / s - f[3] / s for f in FRAMES)
    need_t = min(pivot_canvas[1] - UP / s - f[2] / s for f in FRAMES)
    need_r = max(pivot_canvas[0] + wr / s - f[3] / s for f in FRAMES)
    need_b = max(pivot_canvas[1] + DOWN / s - f[2] / s for f in FRAMES)
    pad_l = max(0, int(math.ceil(-need_l)) + 1)
    pad_t = max(0, int(math.ceil(-need_t)) + 1)
    pad_r = max(0, int(math.ceil(need_r - cw_full)) + 1)
    pad_b = max(0, int(math.ceil(need_b - ch_full)) + 1)
    if pad_l or pad_t or pad_r or pad_b:
        padded = Image.new("RGBA", (cw_full + pad_l + pad_r, ch_full + pad_t + pad_b),
                           (0, 0, 0, 0))
        padded.alpha_composite(base, (pad_l, pad_t))
        base = padded
        pivot_canvas = (pivot_canvas[0] + pad_l, pivot_canvas[1] + pad_t)
    print("[canvas] %dx%d pivot=(%.1f,%.1f) scale=%.4f pad l=%d t=%d r=%d b=%d"
          % (base.size[0], base.size[1], pivot_canvas[0], pivot_canvas[1], s,
             pad_l, pad_t, pad_r, pad_b))

    out = []
    for name, deg, dy, dx in FRAMES:
        if abs(deg) > 1e-6:
            rot = base.rotate(deg, resample=Image.BICUBIC, expand=False, center=pivot_canvas)
        else:
            rot = base
        box_l = pivot_canvas[0] - wl / s - dx / s
        box_t = pivot_canvas[1] - UP / s - dy / s
        box_r = pivot_canvas[0] + wr / s - dx / s
        box_b = pivot_canvas[1] + DOWN / s - dy / s
        win = rot.resize((OUT_W, OUT_H), Image.BOX, box=(box_l, box_t, box_r, box_b))
        out.append((name, quantize(win)))
    return out, cut, s, (wl, UP)


def measure_and_preview(idle, muzzle, posx):
    """按 480x270 落位量口径 + 出一张带准星框的预览图。"""
    a = np.asarray(idle.convert("RGBA"))
    op = a[:, :, 3] > 40
    h, w = op.shape
    posy = 270 - h
    canvas = np.zeros((270, 480), dtype=bool)
    ox, oy = int(posx), int(posy)
    sx0, sy0 = max(0, -ox), max(0, -oy)
    dx0, dy0 = max(0, ox), max(0, oy)
    cw = min(w - sx0, 480 - dx0)
    chh = min(h - sy0, 270 - dy0)
    if cw > 0 and chh > 0:
        canvas[dy0:dy0 + chh, dx0:dx0 + cw] = op[sy0:sy0 + chh, sx0:sx0 + cw]
    cx0, cx1, cy0, cy1 = int(480 * 0.40), int(480 * 0.60), int(270 * 0.35), int(270 * 0.75)
    center = canvas[cy0:cy1, cx0:cx1].sum() / float((cx1 - cx0) * (cy1 - cy0)) * 100.0
    cross = int(canvas[135 - 20:135 + 20, 240 - 20:240 + 20].sum())
    right_op = ox + int(np.nonzero(op.any(axis=0))[0].max())
    return {
        "muzzle_pct": (posx + muzzle[0]) / 480.0 * 100.0,
        "center_pct": center,
        "right_opaque_pct": right_op / 480.0 * 100.0,
        "right_tex_pct": (ox + w - 1) / 480.0 * 100.0,
        "crosshair_px": cross,
        "posy": posy,
    }


def main():
    src = sys.argv[1]
    crop = tuple(int(v) for v in sys.argv[2:6]) if len(sys.argv) >= 6 else None
    out, cut, s, (wl, up) = build(src, crop)
    os.makedirs(DST, exist_ok=True)
    for name, im in out:
        im.save(os.path.join(DST, "vm_dmr_%s.png" % name))
    idle = out[0][1]
    a = np.asarray(idle)
    op = a[:, :, 3] > 40
    ys, xs = np.nonzero(op)
    colors = len(np.unique(a[:, :, :3][op].reshape(-1, 3), axis=0))
    (lx, ly), (tx, ty) = muzzle_guess(cut)
    px, py, _n = glove_pivot(cut)
    # cut 坐标 → 成品帧坐标：窗口以 pivot 为锚，左上角 = pivot - (wl/s, UP/s)
    mz = ((lx - px) * s + wl, (ly - py) * s + up)
    print("[frame] %dx%d colors=%d idle_bbox x[%d,%d] y[%d,%d]"
          % (OUT_W, OUT_H, colors, xs.min(), xs.max(), ys.min(), ys.max()))
    print("[muzzle] cut 枪口=(%.1f,%.1f) 极值点=(%.1f,%.1f) → 帧内=(%.1f,%.1f)"
          % (lx, ly, tx, ty, mz[0], mz[1]))
    for posx in (170, 180, 190, 200, 210, 220):
        m = measure_and_preview(idle, mz, posx)
        print("pos.x %3d  muzzle%% %6.2f  center%% %6.2f  right_op%% %6.2f  right_tex%% %6.2f  cross_px %3d  pos.y %d"
              % (posx, m["muzzle_pct"], m["center_pct"], m["right_opaque_pct"],
                 m["right_tex_pct"], m["crosshair_px"], m["posy"]))
    # 预览：480x270 灰底 + 贴图 + 准星框 + 中心区框 + 枪口标记
    prev = Image.new("RGBA", (480, 270), (40, 42, 46, 255))
    prev.alpha_composite(idle, (200, 270 - OUT_H))
    from PIL import ImageDraw
    d = ImageDraw.Draw(prev)
    d.rectangle([240 - 20, 135 - 20, 240 + 20, 135 + 20], outline=(255, 60, 60, 255))
    d.rectangle([192, 94, 288, 202], outline=(60, 160, 255, 255))
    mx, my = 200 + mz[0], 270 - OUT_H + mz[1]
    d.ellipse([mx - 3, my - 3, mx + 3, my + 3], outline=(60, 255, 90, 255))
    prev.save(PREVIEW)
    print("[preview] %s" % PREVIEW)


main()
