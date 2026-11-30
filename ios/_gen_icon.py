# -*- coding: utf-8 -*-
from PIL import Image, ImageDraw, ImageFilter
import math
S = 1024
img = Image.new("RGB", (S, S))
px = img.load()
for y in range(S):
    for x in range(S):
        t = (x + y) / (2 * S)
        r = int(255 - 40 * t)
        g = int(90 - 60 * t)
        b = int(45 - 30 * t)
        px[x, y] = (max(0,r), max(0,g), max(0,b))
d = ImageDraw.Draw(img)
# fish body (ellipse)
d.ellipse([300, 360, 700, 760], fill=(255, 255, 255))
# tail
d.polygon([(620, 500), (800, 400), (800, 720)], fill=(255, 255, 255))
# eye
d.ellipse([540, 470, 585, 515], fill=(20, 20, 20))
# music note on body
d.ellipse([420, 600, 500, 680], fill=(255, 90, 31))
d.ellipse([540, 620, 620, 700], fill=(255, 90, 31))
d.rectangle([492, 420, 528, 660], fill=(255, 90, 31))
d.rectangle([612, 440, 648, 700], fill=(255, 90, 31))
d.rectangle([492, 420, 648, 456], fill=(255, 90, 31))
img.save(r"E:\deepseek工作区\服务器\yy.ytw.asia\youyou-ios\Assets.xcassets\AppIcon.appiconset\AppIcon.png")
print("icon written")
