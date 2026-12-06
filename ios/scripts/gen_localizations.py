#!/usr/bin/env python3
"""Generate iOS Localizable.strings from the Android string resources.
Key = English text (SwiftUI Text("...") / NSLocalizedString use the English literal as key)."""
import re, sys, pathlib, xml.etree.ElementTree as ET

root = pathlib.Path(__file__).resolve().parents[2]
res = root / "app/src/main/res"
out = root / "ios/MikuBox/Resources"
langs = {"ru": "ru", "zh-rCN": "zh-Hans", "zh-rTW": "zh-Hant", "ja": "ja", "in": "id", "tr": "tr"}

def conv(s: str) -> str:
    s = re.sub(r"\s+", " ", s)
    s = s.replace("\\'", "'").replace('\\"', '"').replace("\\n", "\n").replace("\\@", "@").replace("\\?", "?")
    s = re.sub(r"%(\d+\$)?s", lambda m: "%" + (m.group(1) or "") + "@", s)
    # single positional spec -> plain spec so it matches NSLocalizedString("%d nodes")
    if len(re.findall(r"%\d+\$", s)) == 1:
        s = re.sub(r"%1\$", "%", s)
    return s

def load(path):
    d = {}
    if not path.exists(): return d
    for el in ET.parse(path).getroot().findall("string"):
        if el.get("translatable") == "false": continue
        text = "".join(el.itertext()).strip()
        if text.startswith('"') and text.endswith('"'): text = text[1:-1]
        d[el.get("name")] = conv(text)
    return d

en = load(res / "values/strings.xml")
def esc(s): return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")

for android, ios in langs.items():
    tr = load(res / f"values-{android}/strings.xml")
    d = out / f"{ios}.lproj"; d.mkdir(parents=True, exist_ok=True)
    seen = set(); lines = []
    for name, english in en.items():
        t = tr.get(name)
        if not t or t == english or english in seen or not english: continue
        seen.add(english)
        lines.append(f'"{esc(english)}" = "{esc(t)}";')
    (d / "Localizable.strings").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(ios, len(lines))
(out / "en.lproj").mkdir(exist_ok=True)
(out / "en.lproj/Localizable.strings").write_text("", encoding="utf-8")
