# -*- coding: utf-8 -*-
import io, json, os, subprocess, glob
from PIL import Image, ImageDraw, ImageFont, ImageEnhance

DIR = r"E:\deepseek工作区\服务器\yy.ytw.asia\\youyou-ios\\_covers_src"
ASSETS = r"E:\deepseek工作区\服务器\yy.ytw.asia\\youyou-ios\\Assets.xcassets"
W, H = 1200, 675

urls = []
for f in glob.glob(os.path.join(DIR, "*.json")):
    try:
        d = json.load(open(f, encoding="utf-8"))
        for r in d.get("results", []):
            urls.append((r["url"], r.get("artist_name", "")))
    except Exception as e:
        print("json fail", f, e)
print("urls:", len(urls))

files = []
for i, (u, a) in enumerate(urls):
    out = os.path.join(DIR, "img%02d.img" % i)
    subprocess.run(["curl.exe", "-sS", "-m", "90", "-o", out, u], check=False)
    if os.path.exists(out) and os.path.getsize(out) > 30000:
        files.append((out, a))
print("downloaded:", len(files))

def crop169(img):
    w, h = img.size
    target = W / H
    if w / h > target:
        nw = int(h * target); x = (w - nw) // 2
        img = img.crop((x, 0, x + nw, h))
    else:
        nh = int(w / target); y = int((h - nh) * 0.15)
        img = img.crop((0, y, w, y + nh))
    return img.resize((W, H), Image.LANCZOS)

def stylize(img, title, sub, accent):
    img = ImageEnhance.Color(img).enhance(1.06)
    img = ImageEnhance.Contrast(img).enhance(1.05)
    grad = Image.new("L", (1, H))
    for y in range(H):
        t = y / H
        grad.putpixel((0, y), int(165 * max(0, t - 0.42) / 0.58) if t > 0.42 else 0)
    black = Image.new("RGB", (W, H), (0, 0, 0))
    img = Image.composite(black, img, grad.resize((W, H)))
    d = ImageDraw.Draw(img, "RGBA")
    try:
        fb = ImageFont.truetype(r"C:\Windows\Fonts\msyhbd.ttc", 90)
        fs = ImageFont.truetype(r"C:\Windows\Fonts\msyh.ttc", 30)
    except Exception:
        fb = ImageFont.load_default(); fs = ImageFont.load_default()
    d.text((64, H - 205), title, font=fb, fill=(255, 255, 255), stroke_width=3, stroke_fill=(0, 0, 0, 110))
    d.text((68, H - 92), sub, font=fs, fill=(255, 255, 255, 225))
    d.rectangle([54, H - 218, 62, H - 92], fill=accent)
    return img

meta = [
    ("cover_sad",  "伤感夜雨", "那些听哭过的歌", (150, 130, 255)),
    ("cover_star", "星空独白", "深夜循环 · 一个人的宇宙", (120, 170, 255)),
    ("cover_girl", "女孩心事", "甜妹与晚风", (255, 120, 170)),
    ("cover_cat",  "少女与猫", "软软的午后", (255, 160, 110)),
    ("cover_boy",  "少年热血", "冲就完事", (255, 210, 120)),
    ("cover_neon", "城市霓虹", "夜行 · 霓虹与心跳", (0, 225, 255)),
]

if len(files) < 6:
    print("NOT ENOUGH IMAGES:", len(files))
else:
    for idx, (name, title, sub, accent) in enumerate(meta):
        src, artist = files[idx]
        img = Image.open(src).convert("RGB")
        if img.size[0] < 400 or img.size[1] < 400:
            print("too small", src); continue
        img = crop169(img)
        img = stylize(img, title, sub, accent)
        iset = os.path.join(ASSETS, name + ".imageset")
        os.makedirs(iset, exist_ok=True)
        out = os.path.join(iset, name + ".jpg")
        img.save(out, "JPEG", quality=88)
        json.dump({"images": [{"filename": name + ".jpg", "idiom": "universal"}],
                   "info": {"author": "xcode", "version": 1}},
                  open(os.path.join(iset, "Contents.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)
        print("saved", name, "by", artist)