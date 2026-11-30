# -*- coding: utf-8 -*-
import io, json, os, urllib.request, random
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageEnhance

ASSETS = r"E:\deepseek工作区\服务器\yy.ytw.asia\\youyou-ios\\Assets.xcassets"
W, H = 1200, 675
UA = {"User-Agent": "Mozilla/5.0"}

def get(url, timeout=40):
    req = urllib.request.Request(url, headers=UA)
    return urllib.request.urlopen(req, timeout=timeout).read()

def api(cat, amount):
    try:
        d = json.loads(get("https://nekos.best/api/v2/%s?amount=%d" % (cat, amount)).decode("utf-8"))
        return [(r["url"], r.get("artist_name", "")) for r in d.get("results", [])]
    except Exception as e:
        print("api fail", cat, e)
        return []

pool = []
pool += api("neko", 5)
pool += api("waifu", 4)
pool += api("husbando", 4)
print("pool:", len(pool))

def crop169(img):
    w, h = img.size
    target = W / H
    if w / h > target:
        nw = int(h * target)
        x = (w - nw) // 2
        img = img.crop((x, 0, x + nw, h))
    else:
        nh = int(w / target)
        y = int((h - nh) * 0.18)
        img = img.crop((0, y, w, y + nh))
    return img.resize((W, H), Image.LANCZOS)

def stylize(img, title, sub, accent):
    img = ImageEnhance.Color(img).enhance(1.05)
    img = ImageEnhance.Contrast(img).enhance(1.04)
    # 顶部/底部渐隐，保证文字可读
    grad = Image.new("L", (1, H))
    for y in range(H):
        t = y / H
        v = int(150 * max(0, t - 0.45) / 0.55) if t > 0.45 else 0
        grad.putpixel((0, y), v)
    black = Image.new("RGB", (W, H), (0, 0, 0))
    img = Image.composite(black, img, grad.resize((W, H)))
    d = ImageDraw.Draw(img, "RGBA")
    d.rectangle([0, 0, W, 90], fill=(0, 0, 0, 60))
    try:
        fb = ImageFont.truetype(r"C:\Windows\Fonts\msyhbd.ttc", 92)
        fs = ImageFont.truetype(r"C:\Windows\Fonts\msyh.ttc", 30)
    except Exception:
        fb = ImageFont.load_default(); fs = ImageFont.load_default()
    d.text((64, H - 210), title, font=fb, fill=(255, 255, 255), stroke_width=3, stroke_fill=(0, 0, 0, 120))
    d.text((68, H - 96), sub, font=fs, fill=(255, 255, 255, 220))
    d.rectangle([54, H - 222, 62, H - 96], fill=accent)

meta = [
    ("cover_sad",  "伤感夜雨", "那些听哭过的歌", (150, 130, 255)),
    ("cover_star", "星空独白", "深夜循环 · 一个人的宇宙", (120, 170, 255)),
    ("cover_girl", "女孩心事", "甜妹与晚风", (255, 120, 170)),
    ("cover_cat",  "少女与猫", "软软的午后", (255, 160, 110)),
    ("cover_boy",  "少年热血", "冲就完事", (255, 210, 120)),
    ("cover_neon", "城市霓虹", "夜行 · 霓虹与心跳", (0, 225, 255)),
]

random.seed(7)
idx = 0
used = set()
for name, title, sub, accent in meta:
    ok = False
    while idx < len(pool) and not ok:
        url, artist = pool[idx]; idx += 1
        if url in used: continue
        try:
            raw = get(url)
            img = Image.open(io.BytesIO(raw)).convert("RGB")
            if img.size[0] < 500 or img.size[1] < 400: continue
            img = crop169(img)
            stylize(img, title, sub, accent)
            iset = os.path.join(ASSETS, name + ".imageset")
            os.makedirs(iset, exist_ok=True)
            out = os.path.join(iset, name + ".jpg")
            img.save(out, "JPEG", quality=88)
            with open(os.path.join(iset, "Contents.json"), "w", encoding="utf-8") as f:
                json.dump({"images": [{"filename": name + ".jpg", "idiom": "universal"}],
                           "info": {"author": "xcode", "version": 1}}, f, ensure_ascii=False, indent=2)
            used.add(url)
            ok = True
            print("saved", name, "from", artist)
        except Exception as e:
            print("skip", name, type(e).__name__, str(e)[:80])
    if not ok:
        print("NO IMAGE for", name)
