"""HSK 3.0 kelimelerini, ünite dizinini ve eksik çizgileri uygulamanın biçimine çevirir.

Kullanım: python3 -I Tools/make-hsk3.py <liste klasörü> <ünite dizini> <graphics.txt>
"""
import json
import re
import sys
from pathlib import Path

lists, units, graphics = map(Path, sys.argv[1:])
data = Path(__file__).resolve().parents[1] / "Data"
LATE = re.compile(r"^(surname |variant of |old variant|used in |see |abbr\.|\(archaic\)|\(old\))", re.I)


def write(name, value):
    (data / name).write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")


words, seen = [], set()
# Birden çok okunuşta ders kitabındaki okunuş öne alınır: 吧 "ba", "bā" değil.
taught = {}
for item in json.loads(units.read_text(encoding="utf-8")):
    taught.setdefault(item["hanzi"], item.get("pinyin", "").replace(" ", ""))
for level in range(1, 8):
    for item in json.loads((lists / f"{level}.min.json").read_text(encoding="utf-8")):
        if item["s"] in seen:
            continue
        seen.add(item["s"])
        readings = {}
        for form in item["f"]:
            if form.get("i", {}).get("y") and form.get("m"):
                readings.setdefault(form["i"]["y"], []).extend(form["m"])
        readings = [dict(pinyin=p, meanings=sorted(dict.fromkeys(m), key=lambda x: bool(LATE.match(x)))) for p, m in readings.items()]
        # Yalnız soyadı veya eski yazım olan okunuşlar sona gider.
        readings.sort(key=lambda r: (r["pinyin"].replace(" ", "") != taught.get(item["s"]), bool(LATE.match(r["meanings"][0]))))
        words.append(dict(hanzi=item["s"], level=level, readings=readings))
write("hsk3.json", words)

lessons = {}
for item in json.loads(units.read_text(encoding="utf-8")):
    places = [(str(item["book"]), int(item["lesson"]))] + [(b, int(u)) for b, u in (x.split("-") for x in item.get("also", []))]
    if item["hanzi"] in seen:
        have = lessons.setdefault(item["hanzi"], [])
        have += [p for p in ({"book": b.upper(), "unit": u} for b, u in places) if p not in have]
write("textbook-lessons-3.json", dict(sorted(lessons.items())))

strokes = json.loads((data / "strokes.json").read_text(encoding="utf-8"))
missing = {c for w in seen for c in w} - strokes["characters"].keys()
with graphics.open(encoding="utf-8") as source:
    for line in source:
        item = json.loads(line)
        if item["character"] in missing:
            strokes["characters"][item["character"]] = {k: item[k] for k in ("strokes", "medians")}
strokes["notice"] = re.sub(r"reduced to HSK 2\.0 characters", "reduced to HSK 2.0 and 3.0 characters", strokes["notice"])
write("strokes.json", strokes)
print(len(words), "kelime,", len(lessons), "üniteli,", "çizgisi bulunamayan:", sorted(missing - strokes["characters"].keys()))
