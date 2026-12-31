#!/usr/bin/env python3
"""hsk2.json içinde soyadı ve "variant of" türü açıklamaları asıl anlamların arkasına alır. Hiçbir veri silinmez.
Kullanım: sort-hsk.py Data/hsk2.json"""
import json, re, sys
WEAK = re.compile(r"^\(?(\w+ )?variant of|^surname |^see |^abbr\. for|^used in ", re.I)
weak = lambda text: bool(WEAK.match(text))
raw = open(sys.argv[1], encoding="utf-8").read(); words = json.loads(raw)
for word in words:
    for reading in word["readings"]: reading["meanings"].sort(key=weak)
    word["readings"].sort(key=lambda r: weak(r["meanings"][0]))
compact = '": ' not in raw[:300]
with open(sys.argv[1], "w", encoding="utf-8") as f: json.dump(words, f, ensure_ascii=False, separators=(",", ":") if compact else None)
