# -*- coding: utf-8 -*-
import os, math, json
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = r"E:\deepseek工作区\服务器\yy.ytw.asia\\youyou-ios\\Assets.xcassets"
W, H = 1200, 675

FONT_B = r"C:\Windows\Fonts\msyhbd.ttc"
FONT_R = r"C:\Windows\Fonts\msyh.ttc"

def font(path, size):
    try:
        return ImageFont.truetype(path, size)
    except Exception:
        return ImageFont.load_default()

def gradient(c1, c2):
    img = Image.new("RGB", (W, H))
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / H
        r = int(c1[0] + (c2[0] - c1[0]) * t)
        g = int(c1[1] + (c2[1] - c1[1]) * t)
        b = int(c1[2] + (c2[2] - c1[2]) * t)
        d.line([(0, y), (W, y)], fill=(r, g, b))
    return img

def glow(img, cx, cy, r, color, alpha=90):
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=color + (alpha,))
    layer = layer.filter(ImageFilter.GaussianBlur(r // 2))
    img.paste(Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB"), (0, 0))

def silhouette(img, cx, scale=1.0, color=(10, 10, 16)):
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    head_r = int(52 * scale)
    head_y = int(H * 0.52)
    d.ellipse([cx - head_r, head_y - head_r * 2, cx + head_r, head_y], fill=color + (235,))
    d.ellipse([cx - int(120 * scale), head_y + int(40 * scale), cx + int(120 * scale), head_y + int(300 * scale)], fill=color + (235,))
    layer = layer.filter(ImageFilter.GaussianBlur(1.2))
    img.paste(Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB"), (0, 0))

def stars(img, seed):
    d = ImageDraw.Draw(img)
    import random
    random.seed(seed)
    for _ in range(140):
        x = random.randint(0, W)
        y = random.randint(0, int(H * 0.8))
        r = random.choice([1, 1, 1, 2])
        a = random.randint(90, 220)
        d.ellipse([x, y, x + r, y + r], fill=(255, 255, 255))

def rain(img, seed):
    import random
    random.seed(seed)
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(220):
        x = random.randint(-60, W)
        y = random.randint(-60, H)
        ln = random.randint(18, 46)
        d.line([(x, y), (x - 8, y + ln)], fill=(230, 240, 255, random.randint(30, 90)), width=2)
    img.paste(Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB"), (0, 0))

def text_block(img, title, sub, accent):
    d = ImageDraw.Draw(img)
    f1 = font(FONT_B, 96)
    f2 = font(FONT_R, 34)
    d.text((72, H - 215), title, font=f1, fill=(255, 255, 255), stroke_width=2, stroke_fill=accent)
    d.text((76, H - 92), sub, font=f2, fill=(255, 255, 255, 200))
    d.rectangle([68, H - 228, 76, H - 108], fill=accent)

def save(img, name, title, sub, accent):
    text_block(img, title, sub, accent)
    iset = os.path.join(ROOT, name + ".imageset")
    os.makedirs(iset, exist_ok=True)
    img.save(os.path.join(iset, name + ".png"), "PNG")
    with open(os.path.join(iset, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump({"images": [{"filename": name + ".png", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}}, f, ensure_ascii=False, indent=2)
    print("saved", name)

# 1 伤感夜雨
img = gradient((16, 22, 46), (60, 40, 90)); glow(img, 900, 120, 320, (120, 90, 220), 110); rain(img, 7); silhouette(img, 380, 1.05); stars(img, 3)
save(img, "cover_sad", "伤感夜雨", "那些听哭过的歌", (140, 120, 255))

# 2 星空独白
img = gradient((8, 12, 30), (30, 40, 80)); glow(img, 300, 200, 300, (80, 120, 240), 110); stars(img, 11); silhouette(img, 820, 0.95)
save(img, "cover_star", "星空独白", "深夜循环 · 一个人的宇宙", (120, 170, 255))

# 3 女孩心事
img = gradient((255, 214, 224), (255, 176, 198)); glow(img, 840, 160, 300, (255, 255, 255), 150); glow(img, 260, 520, 240, (255, 230, 240), 130)
save(img, "cover_girl", "女孩心事", "甜妹与晚风", (235, 90, 140))

# 4 少女与猫
img = gradient((255, 236, 214), (255, 200, 168)); glow(img, 900, 420, 280, (255, 255, 255), 140)
save(img, "cover_cat", "少女与猫", "软软的午后", (240, 130, 90))

# 5 少年热血
img = gradient((255, 122, 89), (214, 60, 80)); glow(img, 200, 120, 320, (255, 220, 160), 130)
d = ImageDraw.Draw(img)
for i in range(9):
    x = 500 + i * 80
    d.line([(x, 0), (x - 200, H)], fill=(255, 255, 255, 26), width=6)
silhouette(img, 880, 1.0, (60, 10, 20))
save(img, "cover_boy", "少年热血", "冲就完事", (255, 230, 120))

# 6 城市霓虹
img = gradient((18, 12, 40), (60, 16, 70)); glow(img, 320, 520, 300, (0, 220, 255), 100); glow(img, 900, 180, 300, (255, 60, 160), 100)
d = ImageDraw.Draw(img)
for i in range(14):
    x = 40 + i * 88
    h = 120 + ((i * 97) % 260)
    d.rectangle([x, H - h, x + 66, H], fill=(12, 10, 24, 235))
silhouette(img, 620, 0.9)
save(img, "cover_neon", "城市霓虹", "夜行 · 霓虹与心跳", (0, 230, 255))
