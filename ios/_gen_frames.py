# -*- coding: utf-8 -*-
import os, glob, io
from PIL import Image

SRC = [
    r"C:\Users\LIU\.dsh\attachments\v1\objects\30\3040f08c2bfb48ec51e296fb5d0aab7ba76759ae4d202dc25712f743deffb470",
    r"C:\Users\LIU\.dsh\attachments\v1\objects\58\587cf4d25fbe7cf154a74629c515761c0352b38dec68372a501c2c39a24eb254",
    r"C:\Users\LIU\.dsh\attachments\v1\objects\70\70f0a94ff4d99e9786ab3e93aafdd7944f88bb7759b549e708eb27a17785ce4a",
]
ASSETS = r"E:\deepseek工作区\服务器\yy.ytw.asia\youyou-ios\Assets.xcassets"

import json
for i, src in enumerate(SRC, start=1):
    if not os.path.exists(src):
        print("missing", src); continue
    img = Image.open(src).convert("RGB")
    # 抠掉黑底：亮度越低越透明
    px = img.load()
    w, h = img.size
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    op = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b = px[x, y]
            lum = max(r, g, b)
            if lum < 46:
                continue
            a = min(255, int((lum - 46) * 255 / 90)) if lum < 136 else 255
            op[x, y] = (r, g, b, a)
    # 裁成正方形（保持中心）
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    out = out.crop((left, top, left + side, top + side)).resize((600, 600), Image.LANCZOS)
    name = "frame%d" % i
    iset = os.path.join(ASSETS, name + ".imageset")
    os.makedirs(iset, exist_ok=True)
    out.save(os.path.join(iset, name + ".png"))
    with open(os.path.join(iset, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump({"images": [{"filename": name + ".png", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}}, f, ensure_ascii=False, indent=2)
    print("saved", name, out.size)
