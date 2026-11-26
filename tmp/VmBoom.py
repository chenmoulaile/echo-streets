r"""BOOMDoA 1.10 主武器（星野的霰弹枪）→ 480x270 像素 viewmodel 帧。

取代 tmp/VmRebuild.py + tmp/VmFrames3.py 的「换色管线」：那套把藏青手套换成裸手、
枪身换成深蓝灰，用户已作废。本脚本**保留原版配色与人物**，只做搬运所需的处理。

原始帧（tmp/fp_png/Shotgun__Shotgun*.png，由 tmp/extract_ref.py 解出）实测：
  - 全部 1100x452 同一画布，没被裁；idle 与 Fire1 的枪身逐像素同位（底带 4853 px 一致），
    Fire2 / Fire3 的枪相对 idle 右移 12 / 7 源像素 —— 那是原版后坐，不是裁切漂移。
    所以不需要配准；本脚本仍逐帧打印握把带（y>=440）核对值，漂了会显式报出来。
  - 降姿帧（Reload3/4、Draw3~8）左上那块藏青矩形 + 粉块会跟着枪平移（Draw1 以
    (dy=+94,dx=-68) 对上 0.78 IoU），是原画的一部分，保留。
  - Fire1 = idle 同位枪身 + 半透明叠加层：火球 alpha 52~77（枪口右上 150x115），
    其余「暗红底板」alpha<=8 实际不可见。原版是加色叠加，这里按 alpha*3.4 转成普通
    alpha 贴回枪口（核心不透明），贴图走 TextureRect 的普通混合。
  - 孤立杂点（如 idle (840,370) 的 1px 黑点）：小于 MIN_BLOB 源像素的连通块删掉。

像素化口径：
  1) 整数 2 倍降采样。RGB 只按 alpha 加权平均**不透明邻居**（透明像素的 RGB 不参与，
     否则边缘会拖出底色）；alpha 按 2x2 覆盖率二值化（>=50% 实心），只有原本就是半透明
     的特效像素（火球/硝烟）保留连续 alpha。
  2) 全部帧共用一张 <=32 色调色板（MEDIANCUT，无抖动）——逐帧各配一张会让枪在
     动画里变色。RGBA 不能直接 MEDIANCUT，剥 alpha 走 RGB 再贴回。
  3) 所有帧共用同一画布与锚点（CANVAS 源坐标裁切），TextureRect 是 STRETCH_SCALE，
     帧尺寸不一致会被拉伸变形。

用法: python tmp/VmBoom.py            # 写 assets/sprites/viewmodel/vm_shotgun_*.png + weapon_shotgun_hud.png
      python tmp/VmBoom.py --dry-run  # 只打印度量，不写文件
"""
import os
import shutil
import sys

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
SRC = r"D:\mygame\tmp\fp_png"
DST = r"D:\mygame\assets\sprites\viewmodel"
BACKUP = r"D:\mygame\tmp\vm_shotgun_recolor_bak"

SCALE = 2
COLORS = 32
## HUD 武器图标（WeaponData.hud_texture，PDF: 约 160x120）：idle 帧整体再除 3 后居中。
ICON_OUT = r"D:\mygame\assets\sprites\weapon_shotgun_hud.png"
ICON_SIZE = (160, 120)
ICON_SCALE = 3
## 共用画布（源坐标 x0,y0,x1,y1，右下开区间）。左到 292 容纳降姿帧伸出的左前臂，
## 右到 924 容纳 Draw6 右手入画时的右臂，上到 60 容纳 Fire1 火球。
CANVAS = (292, 60, 924, 452)
MIN_BLOB = 20
## 火球：叠加层 alpha 下限与转普通 alpha 的增益（77*3.4≈255，核心不透明，外圈渐隐）
FLASH_ALPHA_MIN = 34
FLASH_ALPHA_GAIN = 3.4
SOFT_COVER_MIN = 0.30
## 透明像素的 alpha 视为 0 的阈值
ALPHA_EPS = 8

## 成品帧 → 原始帧。fire1 的枪身取 Idle（与 Fire1 同位，避开叠加层压暗枪身）。
FRAMES = [
    ("idle", "Idle", None),
    ("fire1", "Fire1", "flash"),
    ("fire2", "Fire2", None),
    ("fire3", "Fire3", None),
    ("reload1", "Reload3", None),
    ("reload2", "Reload4", None),
    ("reload3", "Reload4_a", None),
    # 换弹收尾直接引用 draw5（同为 Draw11），不再存一份重复文件
    ("draw1", "Draw1", None),
    ("draw2", "Draw3", None),
    ("draw3", "Draw6", None),
    ("draw4", "Draw9", None),
    ("draw5", "Draw11", None),
]
## dry：BOOM 没有霰弹枪空仓帧，用 idle 整体下沉 2 个成品像素（扣扳机的「咯」一下）
DRY_SHIFT = (4, 0)   # 源像素 (dy, dx)


def load(name):
    im = Image.open(os.path.join(SRC, "Shotgun__Shotgun%s.png" % name)).convert("RGBA")
    return np.asarray(im).copy()


def opaque(a, thr=ALPHA_EPS):
    return a[:, :, 3] > thr


def bbox(mask):
    if not mask.any():
        return None
    ys, xs = np.nonzero(mask)
    return (int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max()))


# ── 原点核对 ────────────────────────────────────────────────────

def check_origin(frames):
    """所有帧同画布 + 以 idle 为基准打印握把出画带（y>=440）与最佳整数平移。

    同画布不等于同原点：若某帧被单独裁过，它的握把带会和 idle 对不上，且最佳平移非 0。
    后坐/降姿帧的枪本来就在动，所以这里只报告，不平移 —— 原始动作必须原样保留。
    """
    shapes = {name: a.shape[:2] for name, a in frames.items()}
    print("[origin] canvas shapes: %s" % sorted(set(shapes.values())))
    idle = frames["Idle"]
    base = opaque(idle)[:, :]
    band = slice(440, 452)
    bx = np.nonzero(opaque(idle)[band].any(axis=0))[0]
    print("[origin] idle bottom band(y>=440) x[%d,%d] px=%d" % (
        bx.min(), bx.max(), opaque(idle)[band].sum()))
    for name, a in frames.items():
        op = opaque(a)
        b = op[band]
        xs = np.nonzero(b.any(axis=0))[0]
        best = (0.0, 0, 0)
        for dy in range(-16, 17, 2):
            for dx in range(-16, 17, 2):
                s = np.roll(np.roll(op, dy, axis=0), dx, axis=1)
                inter = int((s & base).sum())
                union = int((s | base).sum())
                iou = inter / float(union) if union else 0.0
                if iou > best[0]:
                    best = (iou, dy, dx)
        print("[origin] %-9s bottom band x[%d,%d] px=%-5d  best IoU vs idle %.3f at (dy=%+d,dx=%+d)" % (
            name, xs.min(), xs.max(), b.sum(), best[0], best[1], best[2]))
    same = int(((opaque(frames["Fire1"]) == base)).sum())
    print("[origin] Fire1 solid mask == idle solid mask: %s" % ("YES" if same == base.size else "NO"))


# ── 杂点 ────────────────────────────────────────────────────────

def despeckle(a, min_px=MIN_BLOB):
    """删掉小于 min_px 的 8 连通块（孤立灰尘/残余单像素）。返回新数组和被删块列表。"""
    op = opaque(a)
    h, w = op.shape
    seen = np.zeros_like(op)
    removed = []
    ys, xs = np.nonzero(op)
    for y0, x0 in zip(ys.tolist(), xs.tolist()):
        if seen[y0, x0]:
            continue
        stack = [(y0, x0)]
        seen[y0, x0] = True
        comp = []
        while stack:
            y, x = stack.pop()
            comp.append((y, x))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = y + dy, x + dx
                    if 0 <= ny < h and 0 <= nx < w and op[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
        if len(comp) < min_px:
            removed.append((len(comp), comp))
    if removed:
        a = a.copy()
        for _, comp in removed:
            for y, x in comp:
                a[y, x, 3] = 0
    return a, [(n, bbox_of(comp)) for n, comp in removed]


def bbox_of(comp):
    ys = [p[0] for p in comp]
    xs = [p[1] for p in comp]
    return (min(xs), min(ys), max(xs), max(ys))


# ── 组帧 ────────────────────────────────────────────────────────

def build_flash(fire1, idle):
    """Fire1 → 枪身取 idle + 火球叠加层（alpha 下限过滤，加色转普通 alpha）。"""
    out = idle.copy()
    src_a = fire1[:, :, 3].astype(np.int32)
    flash = (src_a >= FLASH_ALPHA_MIN) & (src_a <= 200) & ~opaque(idle)
    ys, xs = np.nonzero(flash)
    print("[flash] overlay px=%d bbox x[%d,%d] y[%d,%d] alpha[%d,%d]" % (
        flash.sum(), xs.min(), xs.max(), ys.min(), ys.max(),
        src_a[flash].min(), src_a[flash].max()))
    # 叠加层压在枪身上的部分：枪身已在 idle 里，这里只补枪身之外的火球。
    out[flash, :3] = fire1[flash, :3]
    out[flash, 3] = np.clip(np.round(src_a[flash] * FLASH_ALPHA_GAIN), 0, 255).astype(np.uint8)
    return out


def shift(a, dy, dx):
    """整数平移（源像素），画布不变。"""
    out = np.zeros_like(a)
    h, w = a.shape[:2]
    ys0, ys1 = max(0, dy), min(h, h + dy)
    xs0, xs1 = max(0, dx), min(w, w + dx)
    out[ys0:ys1, xs0:xs1] = a[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx]
    return out


def crop_canvas(a):
    x0, y0, x1, y1 = CANVAS
    op = opaque(a)
    outside = int(op.sum() - op[y0:y1, x0:x1].sum())
    if outside:
        print("  !! canvas clips %d opaque px (bbox %s)" % (outside, bbox(op)))
    return a[y0:y1, x0:x1]


def downsample(a, scale=SCALE):
    """整数倍降采样：RGB 只平均不透明邻居，alpha 按覆盖率二值化。"""
    h, w = a.shape[:2]
    h -= h % scale
    w -= w % scale
    a = a[:h, :w]
    rgb = a[:, :, :3].astype(np.float32)
    alpha = a[:, :, 3].astype(np.float32) / 255.0
    solid = (a[:, :, 3] > 200).astype(np.float32)
    rgb2 = rgb.reshape(h // scale, scale, w // scale, scale, 3)
    a2 = alpha.reshape(h // scale, scale, w // scale, scale)
    s2 = solid.reshape(h // scale, scale, w // scale, scale)
    wsum = a2.sum(axis=(1, 3))
    rgbm = (rgb2 * a2[:, :, :, :, None]).sum(axis=(1, 3)) / np.maximum(wsum, 1e-6)[:, :, None]
    cov = wsum / float(scale * scale)
    scov = s2.sum(axis=(1, 3)) / float(scale * scale)
    out_a = np.zeros_like(cov)
    out_a[scov >= 0.5] = 1.0
    soft = (scov < 0.5) & (cov >= SOFT_COVER_MIN)
    out_a[soft] = np.maximum(cov[soft], 0.25)
    out = np.dstack([np.clip(np.rint(rgbm), 0, 255), np.rint(out_a * 255.0)]).astype(np.uint8)
    out[out[:, :, 3] == 0, :3] = 0
    return out


def build_palette(frames):
    """全部帧的非透明像素 → 一张 <=COLORS 色调色板。火球像素加权，免得被枪身挤成单色。"""
    parts = []
    for name, a in frames:
        m = a[:, :, 3] > 0
        px = a[:, :, :3][m].reshape(-1, 1, 3)
        if name == "fire1":
            px = np.repeat(px, 6, axis=0)
        parts.append(px)
    allpx = np.concatenate(parts, axis=0)
    strip = Image.fromarray(allpx.reshape(-1, 1, 3), "RGB")
    pal = strip.quantize(colors=COLORS, method=Image.Quantize.MEDIANCUT,
                         dither=Image.Dither.NONE)
    print("[palette] source px=%d unique colors=%d -> %d" % (
        allpx.shape[0], len(np.unique(allpx.reshape(-1, 3), axis=0)), len(pal.getpalette()) // 3))
    return pal


def quantize(a, pal, weight=1.0):
    rgb = Image.fromarray(a[:, :, :3], "RGB")
    q = rgb.quantize(palette=pal, dither=Image.Dither.NONE).convert("RGB")
    out = np.dstack([np.asarray(q), a[:, :, 3]])
    return out


def stats(name, a):
    op = a[:, :, 3] > 0
    ys, xs = np.nonzero(op)
    top = int(ys.min())
    solid = a[:, :, 3] >= 250
    colors = len(np.unique(a[:, :, :3][op].reshape(-1, 3), axis=0))
    soft = int(((a[:, :, 3] > 0) & (a[:, :, 3] < 250)).sum())
    # 枪口：最上方实心行的中点
    sys_, sxs = np.nonzero(solid)
    stop = int(sys_.min())
    mz = (float(sxs[sys_ <= stop + 1].mean()), float(stop))
    print("[frame] %-8s %dx%d opaque=%-6d bbox x[%d,%d] y[%d,%d] colors=%d soft_px=%d muzzle=(%.1f,%.1f)" % (
        name, a.shape[1], a.shape[0], op.sum(), xs.min(), xs.max(), top, ys.max(), colors, soft, mz[0], mz[1]))
    return mz


def main():
    dry_run = "--dry-run" in sys.argv
    raw = {n: load(n) for n in sorted(set(f[1] for f in FRAMES))}
    check_origin(raw)

    built = []
    for out_name, src_name, mode in FRAMES:
        a = raw[src_name]
        if mode == "flash":
            a = build_flash(raw["Fire1"], raw["Idle"])
            a, removed = despeckle(a)
        else:
            a, removed = despeckle(a)
        if removed:
            print("[despeckle] %-9s removed %d blobs: %s" % (
                src_name, len(removed), ", ".join("%dpx@%s" % r for r in removed)))
        a = crop_canvas(a)
        built.append((out_name, downsample(a)))
    idle = [a for n, a in built if n == "idle"][0]
    # dry 的平移在源分辨率做完再降采样（成品像素平移会在底边留出透明行）
    built.append(("dry", downsample(crop_canvas(shift(despeckle(raw["Idle"])[0], *DRY_SHIFT)))))

    pal = build_palette(built)
    outs = [(name, quantize(a, pal)) for name, a in built]
    total_colors = len(np.unique(np.concatenate(
        [q[:, :, :3][q[:, :, 3] > 0].reshape(-1, 3) for _, q in outs], axis=0), axis=0))
    print("[palette] used across all frames: %d colors" % total_colors)
    for n, q in outs:
        stats(n, q)
    # 逐帧与 idle 的掩码重合度：静帧应一致，动帧报告原版位移量
    idle_op = outs[0][1][:, :, 3] > 0
    for n, q in outs:
        op = q[:, :, 3] > 0
        inter = int((op & idle_op).sum())
        union = int((op | idle_op).sum())
        print("[align] %-8s IoU vs idle=%.3f" % (n, inter / float(union)))
    if dry_run:
        print("[dry-run] no files written")
        return
    # 只在备份目录不存在时备份：重跑时 dst 里已是本管线的产物，再备份会把中间版本
    # 混进「换色成品备份」里，让人分不清哪些才是作废的那套。
    if not os.path.isdir(BACKUP):
        os.makedirs(BACKUP)
        for f in sorted(os.listdir(DST)):
            if f.startswith("vm_shotgun_") and f.endswith(".png"):
                shutil.copy2(os.path.join(DST, f), os.path.join(BACKUP, f))
        if os.path.exists(ICON_OUT):
            shutil.copy2(ICON_OUT, os.path.join(BACKUP, os.path.basename(ICON_OUT)))
        # 备份目录在项目内，不加 .gdignore 会被 --import 当成资源导进去
        open(os.path.join(BACKUP, ".gdignore"), "w").close()
    keep = set("vm_shotgun_%s.png" % n for n, _ in outs)
    for f in sorted(os.listdir(DST)):
        if not f.startswith("vm_shotgun_"):
            continue
        png = f[:-len(".import")] if f.endswith(".import") else f
        if not (png.endswith(".png") and png not in keep):
            continue
        os.remove(os.path.join(DST, f))
        print("[remove] unreferenced old file: %s" % f)
    for n, q in outs:
        Image.fromarray(q, "RGBA").save(os.path.join(DST, "vm_shotgun_%s.png" % n))
    print("[write] %d frames -> %s  size=%dx%d" % (len(outs), DST, outs[0][1].shape[1], outs[0][1].shape[0]))
    # HUD 图标：同一帧、同一调色板，与 viewmodel 配色一致
    src_idle, _ = despeckle(raw["Idle"])
    ys, xs = np.nonzero(opaque(src_idle))
    body = src_idle[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    icon_body = quantize(downsample(body, ICON_SCALE), pal)
    icon = np.zeros((ICON_SIZE[1], ICON_SIZE[0], 4), dtype=np.uint8)
    oy = (ICON_SIZE[1] - icon_body.shape[0]) // 2
    ox = (ICON_SIZE[0] - icon_body.shape[1]) // 2
    icon[oy:oy + icon_body.shape[0], ox:ox + icon_body.shape[1]] = icon_body
    Image.fromarray(icon, "RGBA").save(ICON_OUT)
    print("[write] icon %dx%d (body %dx%d at %d,%d) -> %s" % (
        ICON_SIZE[0], ICON_SIZE[1], icon_body.shape[1], icon_body.shape[0], ox, oy, ICON_OUT))


main()
