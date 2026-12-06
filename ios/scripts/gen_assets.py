#!/usr/bin/env python3
"""Convert Android Miku art (drawable-nodpi) to iOS image sets."""
import json, pathlib
from PIL import Image
root = pathlib.Path(__file__).resolve().parents[2]
src = root / "app/src/main/res/drawable-nodpi"
cat = root / "ios/MikuBox/Resources/Assets.xcassets"
banners = ["home","stage","theme","author","sheet","selected","image_about","image","splash","lakeside","profile"]
chars = ["miku_v6","miku_v2","miku_v3","miku_v4","image_2"]   # cutouts (uwu_banner_miku_*)
icons = ["miku","miku_2","teto","neru","cinnamiku","sakura","cherry_pop","mesmerizer"]
def save(name, f, maxw, alpha=False):
    p = src / f
    if not p.exists(): print("skip", f); return
    im = Image.open(p)
    im = im.convert("RGBA" if alpha else "RGB")
    if im.width > maxw: im = im.resize((maxw, round(im.height * maxw / im.width)))
    d = cat / f"{name}.imageset"; d.mkdir(parents=True, exist_ok=True)
    if alpha: im.save(d / "img.png", optimize=True); fn = "img.png"
    else: im.save(d / "img.jpg", quality=82); fn = "img.jpg"
    (d / "Contents.json").write_text(json.dumps({"images":[{"idiom":"universal","filename":fn}],"info":{"author":"xcode","version":1}}))
for b in banners: save(f"banner_{b}", f"uwu_banner_{b}.webp", 1200)
for c in chars: save(f"char_{c}", f"uwu_banner_{c}.webp", 500, alpha=True)
for i in icons:
    f = f"uwu_icon_{i}.webp" if (src / f"uwu_icon_{i}.webp").exists() else f"uwu_icon_{i}.png"
    save(f"icon_{i}", f, 256, alpha=True)
