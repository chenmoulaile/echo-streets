"""一次性目检：把成品霰弹枪帧铺在深色底上拼图放大，看边缘、漂移与配色。

读 assets/sprites/viewmodel/vm_shotgun_*.png，写 tmp/boomsight/vm_shotgun_sheet*.png。
用法: python tmp/_boom_sheet.py
"""
import glob
import os

from PIL import Image

SRC = r"D:\mygame\assets\sprites\viewmodel"
OUT = r"D:\mygame\tmp\boomsight"
ORDER = ["idle", "dry", "fire1", "fire2", "fire3", "reload1", "reload2", "reload3", "reload4",
         "draw1", "draw2", "draw3", "draw4", "draw5"]
BG = (46, 52, 60, 255)


def sheet(names, scale, out, crop=None):
    tiles = []
    for n in names:
        im = Image.open(os.path.join(SRC, "vm_shotgun_%s.png" % n)).convert("RGBA")
        if crop:
            im = im.crop(crop)
        bg = Image.new("RGBA", im.size, BG)
        bg.alpha_composite(im)
        tiles.append(bg.resize((im.width * scale, im.height * scale), Image.NEAREST))
    cols = 4 if len(tiles) > 4 else len(tiles)
    rows = (len(tiles) + cols - 1) // cols
    w, h = tiles[0].size
    out_im = Image.new("RGB", (w * cols, h * rows), (20, 20, 20))
    for i, t in enumerate(tiles):
        out_im.paste(t.convert("RGB"), ((i % cols) * w, (i // cols) * h))
    out_im.save(os.path.join(OUT, out))
    print("%s %dx%d" % (out, out_im.width, out_im.height))


sheet(ORDER, 3, "vm_shotgun_sheet_x3.png")
sheet(["idle", "fire1"], 4, "vm_shotgun_idle_fire1_x4.png")
